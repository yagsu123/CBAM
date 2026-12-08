"""Extended analyses requested in peer review (run after analysis.py, from the project root).

1. Threshold test on ALL pairs of each ranking population (H2), with the general form of Eq. 9
   phi*_ij = (E_i - E_j) / (CSCF (B_i - B_j)), i.e. a swap is predicted when kappa_y = phi_y*CSCF_y crosses it.
2. Three outcome measures: total liability C (primary), per-tonne cbar (secondary), liability per euro of imports (tertiary).
3. Data-construction robustness: fallback values excluded, route-ambiguous steel bounded, minimum-tonnage threshold,
   largest partner removed, white cement, trade years.
4. Illustrative trade-reallocation scenarios (NOT forecasts).
5. Accounting decomposition details, exclusion flow, supplementary mapping and source manifest.
"""
import sys, hashlib, json
sys.path.insert(0, 'src')
from core import *

SEC4 = SECTORS[:4]
OUT_S = 'results/supplement/'; os.makedirs(OUT_S, exist_ok=True)
X = {}

main = run(2024); G = country_table(main)
main8 = run(2024, cscf_post=0.8); G8 = country_table(main8)


def kappa(y, cscf_post):
    return PHI[y] * (1.0 if y <= 2030 else cscf_post)


# ---------- 1. all-pairs threshold test ----------
def floor_flags(d):
    u = usable(d)
    f = u.assign(fb=(u.EF < u.SEFA) & (u.tonnes > 0)).groupby(['sector', 'country']).fb.any()
    return f


def all_pairs(g, d, sector, horizon, cscf_post):
    fl = floor_flags(d)
    pop = g[(g.sector == sector) & (g.year == 2026) & (g.tonnes >= MIN_T)].country.tolist()
    yrs = [y for y in YEARS if y <= horizon]
    C = g[g.sector == sector].pivot(index='country', columns='year', values='C').loc[pop, yrs]
    E = g[g.sector == sector].pivot(index='country', columns='year', values='E').loc[pop, yrs]
    B = g[g.sector == sector].pivot(index='country', columns='year', values='B').loc[pop, yrs]
    L = pd.DataFrame({y: P_CERT * (E[y] - kappa(y, cscf_post) * B[y]) for y in yrs})   # Eq. 8, unfloored
    rows = []
    for i, j in itertools.combinations(pop, 2):
        d0 = np.sign(C.loc[i, 2026] - C.loc[j, 2026])
        if d0 == 0:
            rows.append(dict(i=i, j=j, tie=True)); continue
        obs = next((y for y in yrs[1:] if np.sign(C.loc[i, y] - C.loc[j, y]) == -d0), None)
        nflips = sum(np.sign(C.loc[i, y] - C.loc[j, y]) != np.sign(C.loc[i, yp] - C.loc[j, yp])
                     for yp, y in zip(yrs[:-1], yrs[1:]))
        base_ok = np.sign(L.loc[i, 2026] - L.loc[j, 2026]) == d0
        pred = next((y for y in yrs[1:] if np.sign(L.loc[i, y] - L.loc[j, y]) == -d0), None)
        # general-form threshold evaluated with the swap-year (or horizon) E and B
        yy = obs or pred or horizon
        den = B.loc[i, yy] - B.loc[j, yy]
        cs = 1.0 if yy <= 2030 else cscf_post
        phistar = (E.loc[i, yy] - E.loc[j, yy]) / (cs * den) if den != 0 else np.nan
        if obs is None and pred is None: cls = 'TN'
        elif obs == pred: cls = 'TP'
        elif obs is None: cls = 'FP'
        elif pred is None: cls = 'FN'
        else: cls = 'wrong_year'
        # exact ties: years in which the two liabilities (or their unfloored forms) are equal to within EUR 1
        eq_C = sum(abs(C.loc[i, y] - C.loc[j, y]) < 1.0 for y in yrs[1:])
        eq_L = sum(abs(L.loc[i, y] - L.loc[j, y]) < 1.0 for y in yrs[1:])
        rows.append(dict(i=i, j=j, tie=False, observed=obs, predicted=pred, cls=cls, n_flips=int(nflips),
                         exact_tie_years_C=int(eq_C), exact_tie_years_L=int(eq_L),
                         floor_any=bool(fl.get((sector, i), False) or fl.get((sector, j), False)),
                         baseline_consistent=bool(base_ok), phistar_general=phistar))
    return pd.DataFrame(rows).assign(sector=sector, horizon=horizon, cscf_post=cscf_post)


AP = pd.concat([all_pairs(gg, dd, s, h, cs) for s in SEC4 for (gg, dd, cs) in [(G, main, 1.0), (G8, main8, 0.8)]
                for h in [2030, 2034] if not (cs == 0.8 and h == 2030)], ignore_index=True)
AP.to_csv(OUT_S + 'all_pairs_threshold_test.csv', index=False)
conf = AP[~AP.tie].groupby(['sector', 'horizon', 'cscf_post', 'cls']).size().unstack(fill_value=0)
for c in ['TP', 'TN', 'FP', 'FN', 'wrong_year']:
    if c not in conf: conf[c] = 0
conf = conf[['TP', 'TN', 'FP', 'FN', 'wrong_year']]
conf['pairs'] = conf.sum(axis=1)
conf['ties'] = AP[AP.tie].groupby(['sector', 'horizon', 'cscf_post']).size().reindex(conf.index, fill_value=0)
err = AP[~AP.tie & AP.cls.isin(['FP', 'FN', 'wrong_year'])]
conf['errors_with_floor'] = err[err.floor_any].groupby(['sector', 'horizon', 'cscf_post']).size().reindex(conf.index, fill_value=0)
conf['multi_flip_pairs'] = AP[~AP.tie & (AP.n_flips > 1)].groupby(['sector', 'horizon', 'cscf_post']).size().reindex(conf.index, fill_value=0)
conf = conf.reset_index(); conf.to_csv(OUT_T + 'threshold_confusion.csv', index=False)
# detection (does a swap occur by the horizon?) separated from timing (is the year right, given both say yes?)
nt = AP[~AP.tie].assign(obs_any=lambda d: d['observed'].notna(), pred_any=lambda d: d['predicted'].notna())
det = nt.groupby(['sector', 'horizon', 'cscf_post']).apply(lambda d: pd.Series(dict(
    pairs=len(d), det_TP=int((d.obs_any & d.pred_any).sum()), det_FP=int((~d.obs_any & d.pred_any).sum()),
    det_FN=int((d.obs_any & ~d.pred_any).sum()), det_TN=int((~d.obs_any & ~d.pred_any).sum()),
    year_correct=int(((d.obs_any & d.pred_any) & (d['observed'] == d['predicted'])).sum()),
    exact_tie_pairs=int(((d.exact_tie_years_C > 0) | (d.exact_tie_years_L > 0)).sum())))).reset_index()
det['detection_precision'] = det.det_TP / (det.det_TP + det.det_FP)
det['detection_recall'] = det.det_TP / (det.det_TP + det.det_FN)
det['year_accuracy_given_detected'] = det.year_correct / det.det_TP
det.to_csv(OUT_T + 'threshold_detection_timing.csv', index=False); print(det.round(3).to_string())
print(conf.to_string())

# ---------- 2. outcome measures ----------
OUTC = []
for col in ['C', 'cbar', 'C_per_eur']:
    for s in SEC4:
        for y1 in [2030, 2034]:
            r = rank_stats(G, s, 2026, y1, col=col)
            OUTC.append({k: v for k, v in r.items() if not k.startswith('top5_2') and k != 'top5_end'})
    # agreement between outcome rankings in 2026 (does the outcome choice change who ranks high?)
for s in SEC4:
    g = G[(G.sector == s) & (G.year == 2026) & (G.tonnes >= MIN_T)]
    for col in ['cbar', 'C_per_eur']:
        OUTC.append(dict(sector=s, y0=2026, y1=2026, n=len(g), outcome=f'C_vs_{col}',
                         spearman=spearmanr(g.C, g[col]).statistic, kendall_tau_b=kendalltau(g.C, g[col]).statistic,
                         rbo=rbo_ext(list(g.sort_values('C', ascending=False).country), list(g.sort_values(col, ascending=False).country)),
                         top5_held=len(set(g.nlargest(5, 'C').country) & set(g.nlargest(5, col).country))))
OUTC = pd.DataFrame(OUTC); OUTC.to_csv(OUT_T + 'outcome_measures.csv', index=False)
print(OUTC.round(3).to_string())


# ---------- 3. data-construction robustness ----------
def route_bounds(d, which):
    """Route-ambiguous rows: benchmark set to the max (lower liability) or min (upper) over candidate routes."""
    d = d.copy(); m = d.bm_status == 'ROUTE_UNRESOLVED'
    for idx in d.index[m]:
        code = CEMENT_TARIC.get(d.at[idx, 'code'], d.at[idx, 'code'])[:8]; y = d.at[idx, 'year']
        s = bm[bm.cn.str.startswith(code)]
        yc = '(1)' if y <= 2027 else '(2)'
        s = s[~s.routeB.str.contains(r'\((?:1|2)\)') | s.routeB.str.endswith(yc)]
        if s.empty: continue
        v = s.bmB.max() if which == 'lo' else s.bmB.min()
        d.at[idx, 'bm'] = v; d.at[idx, 'bm_status'] = 'ROUTE_MATCHED'
    cs = d.year.map(lambda y: 1.0)
    d['SEFA'] = d.year.map(PHI) * cs * d.bm
    d['q'] = np.maximum(0.0, d.EF - d.SEFA); d['c'] = d.q * P_CERT; d['C'] = d.tonnes * d.c
    d['B'] = d.tonnes * d.bm
    return d


def variant_row(name, g, sectors=SEC4, min_t=None, g_ref=G):
    out = []
    for s in sectors:
        rr = {y1: rank_stats(g, s, 2026, y1, min_t=min_t) for y1 in [2030, 2034]}
        if rr[2030] is None: continue
        a = g[(g.sector == s) & (g.year == 2026) & (g.tonnes >= (MIN_T if min_t is None else min_t))].set_index('country').C
        b = g_ref[(g_ref.sector == s) & (g_ref.year == 2026)].set_index('country').C.reindex(a.index)
        ok = b.notna()
        out.append(dict(variant=name, sector=s, n=rr[2030]['n'], rho_2030=rr[2030]['spearman'], rbo_2030=rr[2030]['rbo'],
                        top5_2030=rr[2030]['top5_held'], rho_2034=rr[2034]['spearman'], rbo_2034=rr[2034]['rbo'],
                        top5_2034=rr[2034]['top5_held'],
                        rho_2026_vs_main=spearmanr(a[ok], b[ok]).statistic if ok.sum() > 2 else np.nan,
                        top5_2026_same_as_main=len(set(a.nlargest(5).index) & set(b.dropna().nlargest(5).index))))
    return out


RB = variant_row('main', G)
RB += variant_row('no fallback values', country_table(main[main.src != 'fallback']))
RB += variant_row('white cement (A1 alt.)', country_table(run(2024, white=True)), sectors=['Cement'])
RB += variant_row('route-ambiguous steel, high BM', country_table(route_bounds(main, 'lo')), sectors=['Iron & steel'])
RB += variant_row('route-ambiguous steel, low BM', country_table(route_bounds(main, 'hi')), sectors=['Iron & steel'])
for mt in [1, 100, 10000]:
    RB += variant_row(f'min. tonnage {mt:,} t', G, min_t=mt)
big = G[G.year == 2026].sort_values('C', ascending=False).groupby('sector').head(1)[['sector', 'country']]
Gd = G.merge(big.assign(drop=1), on=['sector', 'country'], how='left'); Gd = Gd[Gd['drop'].isna()].drop(columns='drop')
RB += variant_row('largest partner removed', Gd)
for ty in [2022, 2023]:
    RB += variant_row(f'trade year {ty}', country_table(run(ty)))

# illustrative reallocation toward lower-intensity partners (volumes shift linearly 2026->2030, then constant)
def realloc(g, eta, lo=0.5, hi=2.0, rule='power', share=None):
    """Sensitivity experiment, not a forecast. 'power': w_i = clip((I_i / I_sector)^-eta, lo, hi), i.e. importers buy
    relatively more from partners whose default-based intensity I = E/M is below the sector average, with elasticity eta
    and bounded changes. 'shift': a fixed share of tonnes moves from partners above the sector median intensity to those
    below it, in proportion to their volumes. Both reach full effect in 2030 and keep each sector's tonnes constant."""
    g = g.copy()
    inten = g[g.year == 2030].set_index(['sector', 'country']).eval('E / tonnes')
    secmean = g[g.year == 2030].groupby('sector').apply(lambda x: x.E.sum() / x.tonnes.sum())
    if rule == 'power':
        w = ((inten / inten.index.get_level_values(0).map(secmean).values) ** (-eta)).clip(lo, hi)
    else:
        t = g[g.year == 2030].set_index(['sector', 'country']).tonnes
        med = inten.groupby(level=0).transform('median'); above = inten > med
        ta = t[above].groupby(level=0).sum(); tb = t[~above].groupby(level=0).sum()
        up = 1 + share * ta / tb
        w = pd.Series(np.where(above, 1 - share, up.reindex(inten.index.get_level_values(0)).values), index=inten.index)
    g['w'] = [w.get((s, c), 1.0) for s, c in zip(g.sector, g.country)]
    lam = g.year.map(lambda y: min(1.0, max(0.0, (y - 2026) / 4)))
    g['f'] = g.w ** lam
    norm = g.groupby(['sector', 'year']).apply(lambda x: (x.tonnes * x.f).sum() / x.tonnes.sum()).rename('nrm')
    g = g.merge(norm.reset_index(), on=['sector', 'year'])
    k = g.f / g.nrm
    for c in ['C', 'E', 'B', 'qM', 'EFM']: g[c] = g[c] * k
    g['tonnes_y'] = g.tonnes * k
    return g


for eta in [0.5, 1.0]:
    gr = realloc(G, eta)
    RB += variant_row(f'reallocation eta={eta} (illustrative)', gr)
    X[f'realloc_eta{eta}_total_2030_bn'] = float(gr[gr.year == 2030].C.sum() / 1e9)
X['fixed_total_2030_bn'] = float(G[G.year == 2030].C.sum() / 1e9)
RB = pd.DataFrame(RB); RB.to_csv(OUT_T + 'robustness_construction.csv', index=False)

# sensitivity of the reallocation experiment to its parameters and to the rule itself
RS_ = []
specs = [('power', e, lo, hi, None) for e in [0.5, 1.0] for (lo, hi) in [(0.67, 1.5), (0.5, 2.0), (0.25, 4.0)]]
specs += [('shift', None, None, None, sh_) for sh_ in [0.1, 0.2]]
for rule, e, lo, hi, sh_ in specs:
    gr = realloc(G, e or 0, lo or 0.5, hi or 2.0, rule=rule, share=sh_)
    name = f'power eta={e} caps=[{lo},{hi}]' if rule == 'power' else f'shift {int(sh_ * 100)}% of tonnes above-median -> below-median'
    rows_ = variant_row(name, gr)
    x = pd.DataFrame(rows_)
    RS_.append(dict(spec=name, min_rho_2030=x.rho_2030.min(), min_rbo_2030=x.rbo_2030.min(), min_top5_2030=int(x.top5_2030.min()),
                    steel_rbo_2030=float(x[x.sector == 'Iron & steel'].rbo_2030.iloc[0]),
                    steel_top5_2030=int(x[x.sector == 'Iron & steel'].top5_2030.iloc[0]),
                    total_2030_bn=float(gr[gr.year == 2030].C.sum() / 1e9)))
RS_ = pd.DataFrame(RS_); RS_.to_csv(OUT_T + 'reallocation_sensitivity.csv', index=False); print(RS_.round(3).to_string())
print(RB.round(3).to_string())

# ---------- 4. decomposition details ----------
dd = []
for s in SEC4:
    for y in [2026, 2030, 2034]:
        x = G[(G.sector == s) & (G.year == y) & (G.tonnes >= MIN_T)]
        dd.append(dict(sector=s, year=y, population=len(x), zero_C_excluded=int((x.C <= 0).sum())))
pd.DataFrame(dd).to_csv(OUT_S + 'decomposition_population.csv', index=False)

# ---------- 5. exclusion flow, mapping, manifest ----------
raw = pd.read_csv('data/raw_latest/comext_eu_imports_2020_2024_mirror.csv', dtype=str, keep_default_na=False)
raw = raw[(raw.year == '2024') & (raw.indicator == 'QUANTITY_IN_TONNES') & (raw.flow == '1')].copy()
raw['t'] = pd.to_numeric(raw.value); raw['sector'] = raw.material.map(SECTOR_OF)
agg = {'EXT_EU27_2020', 'INT_EU27_2020'}
flow = []
def stage(name, d, tcol='t'):
    for s in SECTORS:
        x = d[d.sector == s]; flow.append(dict(stage=name, sector=s, rows=len(x), tonnes=float(x[tcol].sum())))
s1 = raw[~raw.partner.isin(agg)]; stage('1 partner rows (aggregates removed)', s1)
s2 = s1[~s1.partner.isin(EXCLUDE) & ~s1.partner.str.startswith('Q')]; stage('2 extra-EU origins in scope (EU27, EEA-EFTA, CH, XC/XL, Q* removed)', s2)
s3 = s2[~s2['product'].isin(['76151010', '76151030', '76151080', '76152000', '761090'])]; stage('3 out-of-scope / double-counted codes removed', s3)
m26 = main[main.year == 2026]
stage('4 default value attached (country or fallback)', m26[m26.src.isin(['country', 'fallback'])], 'tonnes')
stage('5 benchmark resolved (usable)', usable(m26), 'tonnes')
gp = G[(G.year == 2026) & (G.tonnes >= MIN_T)]
for s in SECTORS:
    flow.append(dict(stage='6 ranking population (partner >= 1,000 t)', sector=s, rows=int((gp.sector == s).sum()),
                     tonnes=float(gp[gp.sector == s].tonnes.sum())))
pd.DataFrame(flow).to_csv(OUT_T + 'exclusion_flow_2024.csv', index=False)

mp = m26[['sector', 'country', 'partner', 'code', 'dvcode', 'src', 'tot', 'route', 'bm', 'bm_status', 'tonnes', 'value_eur']]
mp.sort_values(['sector', 'country', 'code']).to_csv(OUT_S + 'mapping_country_product_2024.csv', index=False)
pm = m26.groupby(['sector', 'code']).agg(dv_code=('dvcode', 'first'), tonnes=('tonnes', 'sum'), partners=('country', 'nunique'),
                                         bm_statuses=('bm_status', lambda x: ';'.join(sorted(set(x)))),
                                         benchmarks=('bm', lambda x: ';'.join(f'{v:.3f}' for v in sorted(set(x.dropna()))))).reset_index()
pm.to_csv(OUT_S + 'mapping_product_2024.csv', index=False)


def sha(p): return hashlib.sha256(open(p, 'rb').read()).hexdigest()


man = pd.DataFrame([
    dict(file='data/raw_latest/default_values.json', content='Default values v2 (IR 2025/2621 Annex I as corrected by IR 2026/1740)',
         official_url='https://taxation-customs.ec.europa.eu/document/download/1c05d211-80cb-4aaa-8ef0-e08005a95d7e_en',
         obtained_from='github.com/Keremozdemirra/cbam-mcp @518bdfb', retrieved='2026-09-24 (mirror retrieval of official file)',
         version='v2, 2026-08-06; official xlsx SHA-256 900583811c7e1194799eb9bdbad2d6d7e1100f5a7d80a664c1584a8fce6f9f35',
         legal_act='IR (EU) 2025/2621; IR (EU) 2026/1740', transformation='xlsx -> JSON by mirror; decimal comma kept; parsed by dvload.load_v2',
         status='Secondary-source cross-check completed; official-file comparison pending', sha256_local=sha('data/raw_latest/default_values.json')),
    dict(file='data/raw_latest/comext_eu_imports_2020_2024_mirror.csv', content='EU imports by partner x CN8 (Comext DS-045409), tonnes and EUR, 2020-2024',
         official_url='https://ec.europa.eu/eurostat/comext/newxtweb/', obtained_from='github.com/M1ck3yJ0/cbam-analysis @68fc98b',
         retrieved='2026-09', version='DS-045409 as extracted by mirror', legal_act='n/a (statistics)',
         transformation='none; filtered and pivoted in model.load_trade', status='Secondary-source cross-check completed; official-file comparison pending',
         sha256_local=sha('data/raw_latest/comext_eu_imports_2020_2024_mirror.csv')),
    dict(file='data/raw/benchmarks.xlsx', content='CBAM benchmarks, Column B', official_url='https://taxation-customs.ec.europa.eu/carbon-border-adjustment-mechanism/cbam-legislation-and-guidance_en',
         obtained_from='official DG TAXUD workbook supplied by the author', retrieved='2026', version='workbook of 6 Feb 2026',
         legal_act='IR (EU) 2025/2620 Annex', transformation='parsed by model.load_benchmarks', status='Official file used; check for later versions pending',
         sha256_local=sha('data/raw/benchmarks.xlsx')),
    dict(file='(legal text)', content='CSCF = 100 % each year 2026-2030', official_url='http://data.europa.eu/eli/dec_impl/2026/1862/oj',
         obtained_from='OJ text, ES language version (boe.es mirror of OJ)', retrieved='2026-10-12', version='OJ L 2026/1862, 24.7.2026',
         legal_act='Implementing Decision (EU) 2026/1862 Art. 1', transformation='none', status='Official legal text checked', sha256_local=''),
])
man.to_csv('results/source_manifest.csv', index=False)
json.dump(X, open('results/extended.json', 'w'), indent=1)
print(pd.DataFrame(flow).to_string()); print(X)

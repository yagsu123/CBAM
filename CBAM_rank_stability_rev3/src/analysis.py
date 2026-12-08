"""Six-sector statistical analysis. Writes results/tables and results.json. Run from the project root."""
import sys; sys.path.insert(0, 'src')
from core import *

R = {}
# ---------- main run: trade year 2024, CSCF 1 after 2030 ----------
main = run(2024)
G = country_table(main)
G.to_csv(OUT_T + 'country_year_2024.csv', index=False)
cov = main[main.year == 2026].groupby(['sector', 'bm_status']).tonnes.sum().unstack(fill_value=0)
cov['excluded_share'] = cov.get('ROUTE_UNRESOLVED', 0) / cov.sum(axis=1)
cov.to_csv(OUT_T + 'coverage_2024.csv')
src = main[main.year == 2026].groupby(['sector', 'src']).tonnes.sum().unstack(fill_value=0)
src.to_csv(OUT_T + 'default_source_2024.csv')

# sector summary
S = []
for s in SECTORS:
    g = G[G.sector == s]
    tot = g.groupby('year').agg(C=('C', 'sum'), qM=('qM', 'sum'), EFM=('EFM', 'sum'))
    g26 = g[g.year == 2026].sort_values('C', ascending=False)
    sh = g26.C / g26.C.sum() if g26.C.sum() > 0 else g26.C * 0
    S.append(dict(sector=s, partners=int((g26.tonnes > 0).sum()), partners_ranked=int((g26.tonnes >= MIN_T).sum()),
                  tonnes_kt=g26.tonnes.sum() / 1e3,
                  C2026_m=tot.C[2026] / 1e6, C2030_m=tot.C[2030] / 1e6, C2034_m=tot.C[2034] / 1e6,
                  share2026=tot.qM[2026] / tot.EFM[2026], share2030=tot.qM[2030] / tot.EFM[2030],
                  top5_share=sh.head(5).sum(), hhi=(sh ** 2).sum(),
                  top5=g26.country.head(5).tolist()))
S = pd.DataFrame(S); S.to_csv(OUT_T + 'sector_summary.csv', index=False)

# paid share and totals by year
traj = G.groupby(['sector', 'year']).agg(C=('C', 'sum'), qM=('qM', 'sum'), EFM=('EFM', 'sum'), tonnes=('tonnes', 'sum')).reset_index()
traj['share'] = traj.qM / traj.EFM; traj.to_csv(OUT_T + 'sector_trajectory.csv', index=False)

# ranking stability: base (2026 vs 2030) and scenario (2026 vs 2034), trade years 2022-2024, CSCF 1.0 and 0.8
RS = []
for ty in [2022, 2023, 2024]:
    for cs in [1.0, 0.8]:
        g = G if (ty == 2024 and cs == 1.0) else country_table(run(ty, cscf_post=cs))
        for s in SECTORS:
            for y1 in [2030, 2032, 2034]:
                if y1 != 2032 and cs != 1.0: continue      # CSCF only enters 2031-2033 (phi_2034 = 0)
                r = rank_stats(g, s, 2026, y1)
                if r: RS.append(dict(trade_year=ty, cscf_post2030=cs if y1 > 2030 else None, **r))
RS = pd.DataFrame(RS); RS.to_csv(OUT_T + 'rank_stability.csv', index=False)

# trajectory under CSCF 0.8 after 2030 (scenario)
g8 = country_table(run(2024, cscf_post=0.8))
t8 = g8.groupby(['sector', 'year']).agg(C=('C', 'sum'), qM=('qM', 'sum'), EFM=('EFM', 'sum')).reset_index()
t8['share'] = t8.qM / t8.EFM; t8.to_csv(OUT_T + 'sector_trajectory_cscf08.csv', index=False)

# RQ2 drivers: exact identity C = P * M * (EFM/M) * (qM/EFM); share of cross-country variance of ln C
DR = []
for s in SECTORS:
    for y in [2026, 2030, 2034]:
        x = G[(G.sector == s) & (G.year == y) & (G.tonnes >= MIN_T) & (G.C > 0)]
        if len(x) < 5: continue
        lc = np.log(x.C); v = lc.var()
        comp = dict(volume=np.log(x.tonnes), intensity=np.log(x.EFM / x.tonnes), paid_share=np.log(x.qM / x.EFM))
        DR.append(dict(sector=s, year=y, n=len(x), **{k: float(np.cov(lc, c)[0, 1] / v) for k, c in comp.items()}))
DR = pd.DataFrame(DR); DR.to_csv(OUT_T + 'drivers.csv', index=False)

# swaps and decomposition check
SW = pd.concat([swaps(G, s) for s in SECTORS], ignore_index=True)
SW.to_csv(OUT_T + 'swaps_2024.csv', index=False)
u = usable(main); u = u[u.year.isin(YEARS)]
dec = u.groupby(['sector', 'country', 'year']).agg(C=('C', 'sum'), E=('E', 'sum'), B=('B', 'sum')).reset_index()
dec['C_dec'] = P_CERT * (dec.E - dec.year.map(PHI) * dec.B)        # Eq. 8 with CSCF = 1
dec['resid'] = dec.C - dec.C_dec
R['decomposition_max_abs_resid_eur'] = float(dec.resid.abs().max())
R['decomposition_share_rows_floor_binding'] = float((dec.resid.abs() > 1).mean())

# H1: per-unit invariance, country-specific rows of the most-traded product per sector
H1 = []
for s in SECTORS:
    x = usable(main[(main.sector == s) & (main.src == 'country')])
    if x.empty: continue
    prod = x[x.year == 2026].groupby('code').tonnes.sum().idxmax()
    a0 = x[(x.code == prod) & (x.year == 2026)].set_index('country').c
    a1 = x[(x.code == prod) & (x.year == 2034)].set_index('country').c.reindex(a0.index)
    rt = x[(x.code == prod) & (x.year == 2026)].set_index('country').route
    H1.append(dict(sector=s, product=prod, n=len(a0), routes=','.join(sorted(set(rt.fillna('')) - {''})) or 'none',
                   spearman=spearmanr(a0, a1).statistic if len(a0) > 2 else np.nan,
                   pairs_reversed=int(sum(1 for i, j in itertools.combinations(a0.index, 2)
                                          if (a0[i] - a0[j]) * (a1[i] - a1[j]) < 0))))
H1 = pd.DataFrame(H1); H1.to_csv(OUT_T + 'h1_per_unit.csv', index=False)

# robustness: white cement (A1), certificate price levels
wc = country_table(run(2024, white=True)); wcs = wc[wc.sector == 'Cement']
R['cement_white_C2026_m'] = float(wcs[wcs.year == 2026].C.sum() / 1e6)
r = rank_stats(wc, 'Cement', 2026, 2030); R['cement_white_rbo_2030'] = r['rbo']; R['cement_white_spearman_2030'] = r['spearman']
R['price_levels_total_2026_bn'] = {str(pp): float(country_table(run(2024, p=pp)).query('year==2026').C.sum() / 1e9) for pp in [60, 75.36, 100]}
R['price_rank_check_spearman_steel_2026'] = float(spearmanr(
    country_table(run(2024, p=60)).query("year==2026 and sector=='Iron & steel'").sort_values('country').C,
    G.query("year==2026 and sector=='Iron & steel'").sort_values('country').C).statistic)
R['meta_dv'] = {k: meta[k] for k in ['filename', 'version', 'version_date', 'retrieved', 'sha256']}
R['n_trade_rows_2024'] = int(len(trade[trade.year == 2024]))
json.dump(R, open('results/results.json', 'w'), indent=1, default=str)
print(S.round(3).to_string()); print(RS.round(3).to_string()); print(H1.to_string()); print(json.dumps(R, indent=1, default=str))
print(SW.assign(match=SW.observed.fillna(0) == SW.predicted.fillna(0)).groupby('sector').match.agg(['sum', 'count']))
print(DR.round(3)); print(SW[SW.observed.fillna(0) != SW.predicted.fillna(0)]); print(cov.round(3).to_string()); print(src.round(0))

# H1 full: all (product, benchmark) groups vs pairs with different benchmarks, 2026 vs 2034
x = usable(main[main.tonnes > 0]); a0 = x[x.year == 2026]; a1 = x[x.year == 2034]
m = a0.merge(a1[['country', 'code', 'c']], on=['country', 'code'], suffixes=('', '34'))
same = diff = rev_same = rev_diff = 0
for code, grp in m.groupby('code'):
    rows = grp[['bm', 'c', 'c34']].values
    for (b1, c1, d1), (b2, c2, d2) in itertools.combinations(rows, 2):
        r = (c1 - c2) * (d1 - d2) < 0
        if abs(b1 - b2) < 1e-12: same += 1; rev_same += r
        else: diff += 1; rev_diff += r
R2 = dict(h1_pairs_same_bm=same, h1_reversals_same_bm=int(rev_same), h1_pairs_diff_bm=diff, h1_reversals_diff_bm=int(rev_diff))
uk = main[(main.country == 'United Kingdom') & (main.sector == 'Cement') & (main.year == 2026)][['code', 'tonnes', 'EF', 'SEFA', 'q']]
print(R2); print(uk)
R.update(R2); R['swap_match'] = f"{int((SW.observed.fillna(0) == SW.predicted.fillna(0)).sum())}/{len(SW)}"
json.dump(R, open('results/results.json', 'w'), indent=1, default=str)

# swap table with phi* (Eq. 9) evaluated with E, B of the swap year; ranking population only (>= 1,000 t)
rows = []
for _, r in SW[SW.observed.notna() & (SW.sector != 'Hydrogen')].iterrows():
    y = int(r.observed); g = G[(G.sector == r.sector) & (G.year == y)].set_index('country')
    i, j = r.higher, r.lower
    rows.append(dict(sector=r.sector, higher_2026=i, overtaken_by=j, phi_star=(g.E[i] - g.E[j]) / (g.B[i] - g.B[j]),
                     phi_prev=PHI[y - 1], phi_swap=PHI[y], observed=y, predicted=int(r.predicted), period='base' if y <= 2030 else 'scenario'))
pd.DataFrame(rows).to_csv(OUT_T + 'swaps_observed.csv', index=False)
print(pd.DataFrame(rows).round(3).to_string())

# top-5 partners per sector with ranks and default-value source share
TP = []
srcsh = main[main.year == 2026].assign(fb=lambda d: np.where(d.src == 'fallback', d.tonnes, 0)).groupby(['sector', 'country'])[['fb', 'tonnes']].sum()
for s in SECTORS[:4]:
    g = G[(G.sector == s) & (G.tonnes >= MIN_T)].copy()
    g['rank'] = g.groupby('year').C.rank(ascending=False, method='first')
    for c in g[g.year == 2026].nsmallest(5, 'rank').country:
        x = g[g.country == c].set_index('year')
        TP.append(dict(sector=s, country=c, kt=x.tonnes[2026] / 1e3, C2026_m=x.C[2026] / 1e6, C2030_m=x.C[2030] / 1e6,
                       cbar2026=x.cbar[2026], cbar2030=x.cbar[2030], s2026=x.share[2026], rank2030=int(x['rank'][2030]),
                       rank2034=int(x['rank'][2034]), fallback_share=srcsh.loc[(s, c)].fb / srcsh.loc[(s, c)].tonnes))
TP = pd.DataFrame(TP); TP.to_csv(OUT_T + 'top5_partners.csv', index=False); print(TP.round(3).to_string())

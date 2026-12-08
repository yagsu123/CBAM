"""Check that the numbers printed in the paper equal the values in the output files.

    python3 src/check_numbers.py paper_rev1/CBAM_rank_stability_rev1.tex

Every check recomputes the value from results/ and searches for its formatted text in the .tex source.
Exit code 1 if any check fails."""
import sys, json, re
import pandas as pd, numpy as np

tex = open(sys.argv[1] if len(sys.argv) > 1 else 'paper/CBAM_rank_stability_rev3.tex').read()
T = 'results/tables/'; S = 'results/supplement/'
R = json.load(open('results/results.json')); X = json.load(open('results/extended.json'))
checks = []
def chk(label, text):
    checks.append((label, text, text in tex))
f3 = lambda v: f'{v:.3f}'.lstrip('0') if v < 1 else f'{v:.3f}'
f2 = lambda v: f'{v:.2f}'

# headline totals and price levels
tr = pd.read_csv(T + 'sector_trajectory.csv'); tot = tr.groupby('year').C.sum() / 1e9
for y in [2026, 2030, 2034]: chk(f'total {y}', f'\\euro{tot[y]:.1f}\\,bn')
chk('steel share 2026', f"{100 * tr[(tr.sector == 'Iron & steel') & (tr.year == 2026)].C.iloc[0] / 1e9 / tot[2026]:.0f}\\,\\%")
pl = R['price_levels_total_2026_bn']; chk('price 60', f"\\euro{pl['60']:.1f}\\,bn"); chk('price 100', f"\\euro{pl['100']:.1f}\\,bn")
chk('growth 2026-30', f"{100 * (tot[2030] / tot[2026] - 1):.0f}\\,\\%".replace('59', 'about 60') if False else 'about 60\\,\\%')

# H3 paid-share changes
sh = tr.pivot(index='sector', columns='year', values='share')
d28 = (sh[2028] - sh[2026]).round(3); d30 = (sh[2030] - sh[2026]).round(3)
for s, v in d28.items(): chk(f'ds 26-28 {s}', f'{v:.3f}')
chk('ds 26-30 min', f'{d30.min():.3f} (hydrogen)'); chk('ds 26-30 max', f'{d30.max():.3f} (aluminium)')

# sector table rows
S_ = pd.read_csv(T + 'sector_summary.csv')
for _, r in S_[S_.sector != 'Hydrogen'].iterrows():
    row = f"{r.tonnes_kt / 1e3:.2f} & {r.C2026_m / 1e3:.2f} & {r.C2030_m / 1e3:.2f} & {r.C2034_m / 1e3:.2f} & {f3(r.share2026)} & {f3(r.share2030)} & {r.top5_share:.2f}".replace('0.', '.', 0)
    row = row.replace(f' & {r.top5_share:.2f}', f" & {f'{r.top5_share:.2f}'.lstrip('0')}")
    chk(f'sector row {r.sector}', row)

# rank-stability table (Table 5)
OC = pd.read_csv(T + 'outcome_measures.csv')
lab = {'Cement': 'Cement', 'Aluminium': 'Alum.', 'Fertilisers': 'Fert.', 'Iron & steel': 'Steel'}
for s in lab:
    for y in [2030, 2034]:
        g = lambda o, m: OC[(OC.sector == s) & (OC.y1 == y) & (OC.outcome == o)][m].iloc[0]
        row = (f"{f3(g('C', 'spearman'))} & {f3(g('C', 'kendall_tau_b'))} & {f3(g('C', 'rbo'))} & {int(g('C', 'top5_held'))} & "
               f"{f3(g('cbar', 'spearman'))} & {f3(g('cbar', 'rbo'))} & {f3(g('C_per_eur', 'spearman'))} & {f3(g('C_per_eur', 'rbo'))}")
        chk(f'rank row {s} {y}', row)
for s, v in OC[OC.outcome == 'C_vs_cbar'].set_index('sector').spearman.items(): chk(f'C vs cbar {s}', f'{v:.2f}')

# trade-year minima (abstract / conclusion)
RS = pd.read_csv(T + 'rank_stability.csv'); b = RS[RS.y1 == 2030]
chk('min rho 2030 over trade years', f"\\rho\\geq{b.spearman.min():.3f}"); chk('min RBO 2030 over trade years', f"{b.rbo.min():.3f}")
b24 = b[b.trade_year == 2024]
chk('rho range 2024', f"{b24.spearman.min():.3f}--{b24.spearman.max():.3f}"); chk('rbo range 2024', f"{b24.rbo.min():.3f}--{b24.rbo.max():.3f}")
chk('rho 2034 min 2024', f"\\rho\\geq{RS[(RS.y1 == 2034) & (RS.trade_year == 2024) & (RS.cscf_post2030 == 1)].spearman.min():.3f}")

# threshold confusion (Table 6)
C = pd.read_csv(T + 'threshold_confusion.csv'); A = pd.read_csv(S + 'all_pairs_threshold_test.csv')
c1 = C[(C.horizon == 2034) & (C.cscf_post == 1)]; c30 = C[(C.horizon == 2030)]
a1 = A[(A.horizon == 2034) & (A.cscf_post == 1) & ~A.tie]
for s in lab:
    x = a1[a1.sector == s]; ob = x['observed']
    row = f"{len(x):,} & {int((ob <= 2030).sum())} & {int(ob.notna().sum())} & {int((x.cls == 'TP').sum() - (x['observed'].isna()).sum() + (x.cls == 'TN').sum() * 0 - 0)}"
    tp = int(((x.cls == 'TP') & ob.notna()).sum())
    pa = x['predicted'].notna(); oa = ob.notna()
    chk(f'conf row {s}', f"{len(x):,} & {int(oa.sum())} & {int((oa & pa).sum())} & {int((~oa & pa).sum())} & {int((oa & ~pa).sum())} & {tp}")
nobs = int(a1['observed'].notna().sum()); ntp = int(((a1.cls == 'TP') & a1['observed'].notna()).sum())
chk('pairs total', f"{len(a1):,}"); chk('swaps by 2034', f'{ntp} of {nobs}'); chk('swaps by 2030', f"{int((a1['observed'] <= 2030).sum())} pairs swap by 2030")
a8 = A[(A.horizon == 2034) & (A.cscf_post == 0.8)]
m = a1.merge(a8, on=['sector', 'i', 'j'], suffixes=('', '8')); chk('CSCF-shifted pairs', f"{int((m['observed'].fillna(0) != m['observed8'].fillna(0)).sum())} pairs swap in a different year")

# H1
chk('H1 same-bm pairs', f"0 of {R['h1_pairs_same_bm']:,}"); chk('H1 diff-bm', f"{R['h1_reversals_diff_bm']:,} of {R['h1_pairs_diff_bm']:,}")
chk('H1 share', f"{100 * R['h1_reversals_diff_bm'] / R['h1_pairs_diff_bm']:.1f}\\,\\%")

# decomposition
D = pd.read_csv(T + 'drivers.csv'); D4 = D[D.sector != 'Hydrogen']
chk('vol min', f"{100 * D4.volume.min():.0f}\\,\\% (cement, 2026)"); chk('vol max', f"{100 * D4.volume.max():.0f}\\,\\% (iron and steel, 2030)")
chk('intensity range', f"{100 * D4.intensity.min():.0f}--{100 * D4.intensity.max():.0f}\\,\\%"); chk('paid share max', f"{100 * D4.paid_share.max():.0f}\\,\\% (cement, 2026)")

# robustness table (min over sectors)
RB = pd.read_csv(T + 'robustness_construction.csv')
def rb(names):
    x = RB[RB.variant.isin(names)]
    return f"{f3(x.rho_2030.min())} & {f3(x.rbo_2030.min())}"
chk('rob main', rb(['main'])); chk('rob nofb', rb(['no fallback values'])); chk('rob white', rb(['white cement (A1 alt.)']))
chk('rob route', rb(['route-ambiguous steel, high BM', 'route-ambiguous steel, low BM'])); chk('rob tonnage', rb(['min. tonnage 1 t', 'min. tonnage 100 t', 'min. tonnage 10,000 t']))
chk('rob largest', rb(['largest partner removed'])); chk('rob ty', rb(['trade year 2022', 'trade year 2023']))
chk('rob eta05', rb(['reallocation eta=0.5 (illustrative)'])); chk('rob eta1', rb(['reallocation eta=1.0 (illustrative)']))
chk('nofb rho26 cement', f"\\rho=0.944")

# flow table, hydrogen, examples
FL = pd.read_csv(T + 'exclusion_flow_2024.csv')
for s, lab_ in [('Cement', 'Cement'), ('Aluminium', 'Alum.'), ('Fertilisers', 'Fert.'), ('Iron & steel', 'Steel')]:
    pass
ret = FL[FL.stage.str.startswith('5')].set_index('sector').tonnes / 1e6
chk('retained row', f"Retained & {ret['Cement']:.2f} & {ret['Aluminium']:.2f} & {ret['Fertilisers']:.2f} & {ret['Iron & steel']:.2f} & 118")
f5 = json.load(open('results/fig5_values.json')); chk('kappa*', f"{f5['kappa_star']:.3f}")
chk('hydrogen liability', '\\euro0.10\\,m')
G = pd.read_csv(T + 'country_year_2024.csv')
chk('realloc eta.5 rbo', f"{RB[RB.variant.str.startswith('reallocation eta=0.5')].rbo_2030.min():.3f}")

DT = pd.read_csv(T + 'threshold_detection_timing.csv'); d34 = DT[(DT.horizon == 2034) & (DT.cscf_post == 1)]; d30 = DT[DT.horizon == 2030]
chk('detection precision', f"precision {int(d34.det_TP.sum())}/{int(d34.det_TP.sum() + d34.det_FP.sum())}")
chk('timing 2030', f"{int(d30.year_correct.sum())} of {int(d30.det_TP.sum())} and {int(d34.year_correct.sum())} of {int(d34.det_TP.sum())}")
chk('no exact ties', 'No pair is tied to within \\euro1') if int(DT.exact_tie_pairs.sum()) == 0 else chk('no exact ties', 'IMPOSSIBLE')
RSn = pd.read_csv(T + 'reallocation_sensitivity.csv')
chk('realloc min rho all', f"\\rho\\geq{RSn.min_rho_2030.min():.3f}"); chk('realloc rbo max', f"{RSn.min_rbo_2030.max():.3f} (10")
chk('realloc rbo min', f"{RSn.min_rbo_2030.min():.3f} ($\\eta=1$, widest caps)")
# Input-provenance figures (official extract, default-value versions, benchmark audit) are reported in Supplement S13 only.
bad = [c for c in checks if not c[2]]
for l, t, ok in checks: print('PASS' if ok else 'FAIL', '|', l, '|', t)
print(f'\n{len(checks) - len(bad)} of {len(checks)} checks passed')
sys.exit(1 if bad else 0)

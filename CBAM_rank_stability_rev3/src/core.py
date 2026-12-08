"""Shared data loading and statistics for analysis.py and extended.py."""
import json, itertools, sys
import numpy as np, pandas as pd
from scipy.stats import spearmanr, kendalltau
sys.path.insert(0, 'src')
from dvload import load_v2
from model import *
from model import _BM_CACHE

OUT_T = 'results/tables/'; MIN_T = 1000.0   # ranking population: partners with >= 1,000 t in the sector-year
import os; os.makedirs(OUT_T, exist_ok=True)
SECTORS = ['Cement', 'Aluminium', 'Fertilisers', 'Iron & steel', 'Hydrogen']

dv, meta, _ = load_v2('data/raw_latest/default_values.json')
bm = load_benchmarks('data/raw/benchmarks.xlsx')
# CBAM_TRADE lets verify_official.py re-run everything on a direct Eurostat download in the same schema
trade = load_trade(os.environ.get('CBAM_TRADE', 'data/raw_latest/comext_eu_imports_2020_2024_mirror.csv'))


def rbo_ext(l1, l2, p=0.9):
    """Extrapolated rank-biased overlap (Webber, Moffat & Zobel 2010, Eq. 32) for two full rankings."""
    k = min(len(l1), len(l2)); s1, s2 = set(), set(); A = 0.0; X = 0
    for d in range(1, k + 1):
        s1.add(l1[d - 1]); s2.add(l2[d - 1]); X = len(s1 & s2); A += (X / d) * p ** d
    return (X / k) * p ** k + (1 - p) / p * A


def run(trade_year, cscf_post=1.0, white=False, p=P_CERT):
    a = attach_defaults(trade[trade.year == trade_year], dv, bm, white=white)
    frames = []
    for y in YEARS:
        cs = 1.0 if y <= 2030 else cscf_post
        frames.append(liability(a, bm, y, cscf=cs, p=p).assign(year=y))
    return pd.concat(frames, ignore_index=True)


def usable(d):
    return d[d.bm_status.isin(['ROUTE_INDEPENDENT', 'PRODUCTION_YEAR', 'ROUTE_MATCHED']) & d.tot.notna()]


def country_table(d):
    u = usable(d)
    g = u.groupby(['sector', 'country', 'year']).agg(tonnes=('tonnes', 'sum'), C=('C', 'sum'), E=('E', 'sum'),
                                                     B=('B', 'sum'), value=('value_eur', 'sum')).reset_index()
    qm = u.assign(qM=u.q * u.tonnes, EFM=u.EF * u.tonnes).groupby(['sector', 'country', 'year'])[['qM', 'EFM']].sum().reset_index()
    g = g.merge(qm, on=['sector', 'country', 'year'])
    g['cbar'] = g.C / g.tonnes                     # Eq. 6
    g['share'] = g.qM / g.EFM                      # Eq. 7 (trade-weighted)
    g['C_per_eur'] = g.C / g.value                # liability per euro of imports (TEI-like)
    return g


def rank_stats(g, sector, y0, y1, col='C', min_t=None, g1=None):
    """Similarity of the ranking by `col` in y0 (from g) and y1 (from g1, default g). Population: tonnes >= min_t in y0."""
    min_t = MIN_T if min_t is None else min_t; g1 = g if g1 is None else g1
    a = g[(g.sector == sector) & (g.year == y0) & (g.tonnes >= min_t)].set_index('country')
    b = g1[(g1.sector == sector) & (g1.year == y1)].set_index('country').reindex(a.index)
    if len(a) < 3: return None
    r0 = list(a[col].sort_values(ascending=False).index); r1 = list(b[col].sort_values(ascending=False).index)
    return dict(sector=sector, y0=y0, y1=y1, n=len(a), outcome=col,
                spearman=spearmanr(a[col], b[col]).statistic, kendall_tau_b=kendalltau(a[col], b[col]).statistic,
                rbo=rbo_ext(r0, r1), top5_held=sum(x == z for x, z in zip(r0[:5], r1[:5])),
                top5_2026=r0[:5], top5_end=r1[:5])


def swaps(g, sector, y_end=2034, top=10):
    """Observed first swap year among the top-10 of 2026 vs the prediction from Eq. 9."""
    G = g[g.sector == sector]
    base = G[G.year == 2026].sort_values('C', ascending=False).head(top).country.tolist()
    rows = []
    for i, j in itertools.combinations(base, 2):              # i ranked above j in 2026
        obs = None
        for y in YEARS:
            if y > y_end: break
            ci = G[(G.country == i) & (G.year == y)].C.iloc[0]; cj = G[(G.country == j) & (G.year == y)].C.iloc[0]
            if cj > ci: obs = y; break
        pred = None
        for y in YEARS:
            if y > y_end: break
            r = G[G.year == y].set_index('country')
            Ei, Ej, Bi, Bj = r.E[i], r.E[j], r.B[i], r.B[j]
            if Bi != Bj:
                phi_star = (Ei - Ej) / (Bi - Bj)                  # Eq. 9
                # j overtakes i when E_j - phi*B_j > E_i - phi*B_i
                if (Ej - PHI[y] * Bj) > (Ei - PHI[y] * Bi): pred = y; break
        rows.append(dict(sector=sector, higher=i, lower=j, observed=obs, predicted=pred))
    return pd.DataFrame(rows)



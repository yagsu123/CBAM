"""Six-sector CBAM model: data preparation and liability calculation.

Equations (numbered as in the paper):
  (1) EF_y   = TOT * (1 + m_y)                       default value incl. mark-up, tCO2e/t
  (2) SEFA_y = phi_y * CSCF_y * BM                    free-allocation adjustment, tCO2e/t
  (3) q_y    = max(0, EF_y - SEFA_y)                  certificates per tonne
  (4) c_y    = q_y * P                                per-unit exposure, EUR/t
  (5) C_iy   = sum_k M_ik * c_iky                     total liability attached to imports from i, EUR
  (6) cbar_iy= C_iy / sum_k M_ik                      trade-weighted average exposure, EUR/t
  (7) s_y    = q_y / EF_y                             paid share of embedded emissions
  (8) C_iy   = P * (E_iy - phi_y*CSCF_y*B_i)          decomposition (no floor binding)
  (9) phi*_ij= (E_i - E_j) / (B_i - B_j)              swap threshold
  (10) electricity: C_el = MWh * EF_el * P            (no SEFA, no mark-up)
"""
import re, json
import numpy as np, pandas as pd, pycountry
from dvload import load_v2, markup

PHI = {2026: .975, 2027: .95, 2028: .90, 2029: .775, 2030: .515, 2031: .39, 2032: .265, 2033: .14, 2034: 0.0}
YEARS = sorted(PHI)
BASE_YEARS = [y for y in YEARS if y <= 2030]
P_CERT = 75.36            # EUR/tCO2e, Q1 2026 (DG TAXUD); cancels out of within-year rankings
SECTOR_OF = {'iron_steel': 'Iron & steel', 'aluminium': 'Aluminium', 'cement': 'Cement',
             'fertilizers': 'Fertilisers', 'hydrogen': 'Hydrogen'}
EU27 = set('AT BE BG CY CZ DE DK EE ES FI FR GR HR HU IE IT LT LU LV MT NL PL PT RO SE SI SK'.split())
EXCLUDE = EU27 | {'IS', 'LI', 'NO', 'CH', 'XC', 'XL', 'EXT_EU27_2020', 'INT_EU27_2020'}   # Annex III Reg. 2023/956; aggregates
ISO_FIX = {'BO': 'Bolivia', 'BN': 'Brunei', 'CD': 'Congo, Democratic Republic of', 'CG': 'Congo', 'CI': 'Ivory Coast',
           'KP': "North Korea (Democratic People's Republic of Korea)", 'KR': 'Korea, Republic of (South Korea)',
           'LA': 'Laos', 'NC': 'New Caledonia and dependencies', 'SY': 'Syria', 'TW': 'Taiwan', 'VE': 'Venezuela',
           'XS': 'Serbia', 'XK': 'Kosovo', 'TR': 'Türkiye', 'IR': 'Iran, Islamic Republic of', 'MD': 'Moldova, Republic of',
           'RU': 'Russian Federation', 'TZ': 'Tanzania, United Republic of', 'VN': 'Viet Nam', 'HK': 'Hong Kong',
           'MK': 'North Macedonia', 'GB': 'United Kingdom', 'US': 'United States', 'SZ': 'Eswatini', 'CW': 'Curaçao'}
FALLBACK = 'Other Countries and Territories'
# Comext CN8 cannot split grey/white (TARIC level in Annex I). ASSUMPTION A1: grey values used; tested in robustness.
CEMENT_TARIC = {'25231000': '2523100090', '25239000': '2523900090', '25070080': '2507008080'}
CEMENT_TARIC_WHITE = {'25231000': '2523100010', '25239000': '2523900010', '25070080': '2507008080'}


def iso_to_name(iso):
    if iso in ISO_FIX: return ISO_FIX[iso]
    c = pycountry.countries.get(alpha_2=iso)
    return c.name if c else iso


def load_benchmarks(path):
    b = pd.read_excel(path, sheet_name='Benchmarks', header=0)
    b.columns = ['cn', 'desc', 'bmA', 'routeA', 'bmB', 'routeB']
    b['cn'] = b.cn.fillna('').astype(str).str.replace(' ', '', regex=False)
    b['cn'] = b.cn.where(b.cn.str.match(r'^\d'), None).ffill()
    b['bmB'] = pd.to_numeric(b.bmB, errors='coerce')
    b['routeB'] = b.routeB.fillna('').astype(str).str.strip().replace({'nan': ''})
    return b.dropna(subset=['bmB'])


def benchmark(b, code, route, year):
    """Column-B benchmark. Returns (value, status). Never infers a route."""
    s = b[b.cn.str.startswith(code[:8])] if len(code) >= 8 else b[b.cn.str.startswith(code)]
    if s.empty: return np.nan, 'NO_BENCHMARK'
    rts = set(s.routeB)
    yearcodes = {'(1)', '(2)'}
    if rts <= {''}:
        return float(s.bmB.iloc[0]), 'ROUTE_INDEPENDENT'            # IR 2026/1740: no route indicated -> independent
    if rts <= yearcodes | {''}:
        h = s[s.routeB == ('(1)' if year <= 2027 else '(2)')]
        return float(h.bmB.iloc[0]), 'PRODUCTION_YEAR'
    letters = re.findall(r'\(([A-L])\)', route or '')
    if not letters:
        return np.nan, 'ROUTE_UNRESOLVED'
    yc = '(1)' if year <= 2027 else '(2)'
    vals = set()
    for l in letters:
        h = s[s.routeB == f'({l})']
        if h.empty: h = s[s.routeB == f'({l}){yc}']          # route + production-year code, e.g. (F)(1)
        if not h.empty: vals.add(float(h.bmB.iloc[0]))
    if len(vals) == 1: return vals.pop(), 'ROUTE_MATCHED'
    return np.nan, 'ROUTE_UNRESOLVED'


def load_trade(path):
    t = pd.read_csv(path, dtype=str, keep_default_na=False)
    t['value'] = pd.to_numeric(t.value); t['year'] = t.year.astype(int)
    t = t[(t.flow == '1') & ~t.partner.isin(EXCLUDE) & ~t.partner.str.startswith('Q')]
    t = t[~t['product'].isin(['76151010', '76151030', '76151080', '76152000', '761090'])]   # 7615 out of scope; 761090 = sum of its CN8 children
    w = t.pivot_table(index=['partner', 'product', 'year', 'material'], columns='indicator', values='value', aggfunc='sum').reset_index()
    w.columns.name = None
    w = w.rename(columns={'QUANTITY_IN_TONNES': 'tonnes', 'VALUE_IN_EUROS': 'value_eur', 'product': 'code'})
    w['sector'] = w.material.map(SECTOR_OF)
    w['country'] = w.partner.map(iso_to_name)
    return w


def attach_defaults(trade, dv, bm, white=False):
    """For each (country, code): default value (TOT), route, source, benchmark status."""
    tab = dv.set_index(['country', 'code'])
    cmap = CEMENT_TARIC_WHITE if white else CEMENT_TARIC
    out = []
    keys = trade[['country', 'code']].drop_duplicates()
    for ctry, code in keys.itertuples(index=False):
        dvcode = cmap.get(code, code)
        src = 'country'
        row = tab.loc[(ctry, dvcode)] if (ctry, dvcode) in tab.index else None
        if row is None or pd.isna(row.tot):
            row = tab.loc[(FALLBACK, dvcode)] if (FALLBACK, dvcode) in tab.index else None   # Annex I intro rule
            src = 'fallback'
        if row is None or pd.isna(row.tot):
            out.append(dict(country=ctry, code=code, tot=np.nan, route='', src='none')); continue
        out.append(dict(country=ctry, code=code, dvcode=dvcode, tot=float(row.tot), route=row.route, src=src))
    a = pd.DataFrame(out)
    return trade.merge(a, on=['country', 'code'], how='left')


_BM_CACHE = {}


def liability(df, bm, year, cscf=1.0, p=P_CERT):
    d = df.copy()
    codes = d.code.map(lambda c: CEMENT_TARIC.get(c, c)[:8]); routes = d.route.fillna('')
    key = id(bm); cache = _BM_CACHE.setdefault(key, {})
    res = []
    for c, r in zip(codes, routes):
        k = (c, r, year <= 2027)
        if k not in cache: cache[k] = benchmark(bm, c, r, year)
        res.append(cache[k])
    d['bm'] = [r[0] for r in res]; d['bm_status'] = [r[1] for r in res]
    d['m'] = d.sector.map(lambda s: markup(s, year))
    d['EF'] = d.tot * (1 + d.m)                                   # Eq. 1
    d['SEFA'] = PHI[year] * cscf * d.bm                           # Eq. 2
    d['q'] = np.maximum(0.0, d.EF - d.SEFA)                       # Eq. 3
    d['c'] = d.q * p                                              # Eq. 4
    d['C'] = d.tonnes * d.c                                       # Eq. 5 (summed later)
    d['E'] = d.tonnes * d.EF; d['B'] = d.tonnes * d.bm
    d['year_rules'] = year
    return d

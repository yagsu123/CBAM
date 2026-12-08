"""Input audits (run after extended.py).
1. Compare the official Eurostat Comext extraction supplied by the author (DS-045409, extraction 22085374,
12 steel CN8 codes x 19 partners x 27 reporters, 2019-2025) with the mirrored Comext file used in the analysis.
Official values are summed over the 27 EU reporters; quantity converted from 100 kg to tonnes."""
import json, hashlib
import pandas as pd, numpy as np, pycountry

OFF = 'data/raw/trade_eurostat.csv'
off = pd.read_csv(OFF)
print('reporters:', off.reporter.nunique()); print(sorted(off.reporter.unique())[:3], '...')
RULES = [('Ferro-manganese', '72021900'), ('Semi-finished products', '72071290'), ('thickness of > 15 mm', '72085120'),
         ('plated or coated with zinc', '72104900'), ('aluminium-zinc alloys', '72106100'), ('plated or coated with aluminium', '72106900'),
         ('Bars and rods of stainless steel', '72210090'), ('Wire of stainless steel', '72230091'), ('Tubes, pipes and hollow profiles', '73044100'),
         ('Flanges of stainless steel', '73072100'), ('Equipment for scaffolding', '73084000'), ('open-die forged', '73261910')]
off['cn8'] = off['product'].map(lambda p: next((c for k, c in RULES if k in p), None))
assert off.cn8.notna().all()
def iso(name):
    base = name.split(' (')[0]
    fix = {'Russian Federation': 'RU', 'Korea, Republic of': 'KR', 'Viet Nam': 'VN', 'Türkiye': 'TR', 'Turkey': 'TR',
           'United Kingdom': 'GB', 'United States': 'US', 'Taiwan': 'TW', 'Switzerland': 'CH', 'Norway': 'NO'}
    if base in fix: return fix[base]
    try: return pycountry.countries.lookup(base).alpha_2
    except LookupError: return None
off['partner_iso'] = off.partner.map(iso)
print('unmapped partners:', sorted(off[off.partner_iso.isna()].partner.unique()))
off['val'] = np.where(off.indicators == 'QUANTITY_IN_100KG', off.OBS_VALUE / 10.0, off.OBS_VALUE)
off['ind'] = off.indicators.map({'QUANTITY_IN_100KG': 'QUANTITY_IN_TONNES', 'VALUE_IN_EUROS': 'VALUE_IN_EUROS'})
o = off.groupby(['partner_iso', 'cn8', 'TIME_PERIOD', 'ind']).val.sum().rename('official')

mir = pd.read_csv('data/raw_latest/comext_eu_imports_2020_2024_mirror.csv', dtype=str, keep_default_na=False)
mir = mir[mir.flow == '1']
mir['value'] = pd.to_numeric(mir.value); mir['year'] = mir.year.astype(int)
m = mir.groupby(['partner', 'product', 'year', 'indicator']).value.sum().rename('mirror')
m.index.names = ['partner_iso', 'cn8', 'TIME_PERIOD', 'ind']

j = o.to_frame().join(m, how='outer')
yrs = j.index.get_level_values('TIME_PERIOD')
codes = set(off.cn8); parts = set(off.partner_iso.dropna())
j = j[(yrs >= 2020) & (yrs <= 2024) & j.index.get_level_values('cn8').isin(codes) & j.index.get_level_values('partner_iso').isin(parts)]
both = j.dropna()
tol = np.where(both.index.get_level_values('ind') == 'QUANTITY_IN_TONNES', 0.051, 0.5)   # official quantity has 0.01 x 100 kg precision
diff = (both.official - both.mirror).abs()
ok = diff <= np.maximum(tol, 1e-6 * both.official.abs())
res = dict(official_file=OFF, official_sha256=hashlib.sha256(open(OFF, 'rb').read()).hexdigest(),
           scope='12 steel CN8 codes x 19 partners, 2020-2024, quantity and value, summed over 27 EU reporters',
           cells_compared=int(len(both)), cells_equal=int(ok.sum()), cells_differ=int((~ok).sum()),
           only_official=int(j.mirror.isna().sum()), only_mirror=int(j.official.isna().sum()),
           max_abs_diff_tonnes=float(diff[both.index.get_level_values('ind') == 'QUANTITY_IN_TONNES'].max()),
           max_abs_diff_eur=float(diff[both.index.get_level_values('ind') == 'VALUE_IN_EUROS'].max()))
mirror_2024_t = mir[(mir.year == 2024) & (mir.indicator == 'QUANTITY_IN_TONNES') & mir.partner.isin(
    set(pd.read_csv('results/supplement/mapping_country_product_2024.csv', dtype=str, keep_default_na=False).partner))].value.sum()
cov = both.reset_index(); cov = cov[(cov.TIME_PERIOD == 2024) & (cov.ind == 'QUANTITY_IN_TONNES')].mirror.sum()
mp_ = pd.read_csv('results/supplement/mapping_product_2024.csv')
mp_ = mp_[~mp_.bm_statuses.fillna('').str.fullmatch('ROUTE_UNRESOLVED')]
res['coverage_share_of_2024_retained_tonnes'] = float(cov / 98.53e6)   # 98.53 Mt = retained 2024 tonnes, four ranked sectors (Table 3)
print(json.dumps(res, indent=1))
j[~j.index.isin(both[ok].index)].to_csv('results/supplement/official_trade_differences.csv')
json.dump(res, open('results/official_trade_check.json', 'w'), indent=1)

# 2. Product-to-benchmark assignment audit: do rows matching a code (by route class) ever carry different values?
import sys; sys.path.insert(0, 'src')
from model import load_benchmarks, CEMENT_TARIC
bm = load_benchmarks('data/raw/benchmarks.xlsx')
mp = pd.read_csv('results/supplement/mapping_product_2024.csv', dtype=str); mp['tonnes'] = mp.tonnes.astype(float)
rows = []
for _, r in mp.iterrows():
    code = CEMENT_TARIC.get(r.code, r.code)[:8]
    for rt, g in bm[bm.cn.str.startswith(code)].groupby('routeB'):
        rows.append(dict(sector=r.sector, code=r.code, route=rt or '(none)', rows=len(g), distinct_values=g.bmB.round(6).nunique(),
                         vmin=g.bmB.min(), vmax=g.bmB.max(), tonnes=r.tonnes, statuses=r.bm_statuses))
a = pd.DataFrame(rows); a.to_csv('results/supplement/benchmark_mapping_audit.csv', index=False)
print('benchmark audit: codes', a.code.nunique(), '| code-route combinations', len(a), '| ambiguous', int((a.distinct_values > 1).sum()))

"""Run on a machine with normal internet access (the analysis workspace could not reach EU servers).

    python3 src/verify_official.py

1. Downloads the official default-value Excel from DG TAXUD, records its SHA-256 and compares it with the hash
   of the file the mirror transcribed; then compares every country x product 'total emissions' value with
   data/raw_latest/default_values.json.
2. Downloads EU imports (DS-045409) for every CN code in the mirror from the Eurostat Comext SDMX API, writes them
   to data/official/comext_official.csv in the mirror's schema and compares row by row.
3. If the trade data differ, re-runs analysis.py and extended.py on the official file (CBAM_TRADE env variable)
   (mirror-based results are first copied to results_mirror/) so the two sets of headline numbers can be compared.
Everything it does is logged to results/official_check.txt. The script does not modify the input files.
NOTE: written without access to the live endpoints; if Eurostat changes the API, adjust COMEXT_URL.
"""
import hashlib, io, os, subprocess, sys, urllib.request, json
import pandas as pd, numpy as np
sys.path.insert(0, 'src')
from dvload import load_v2, load_v1, NAME_MAP

DV_URL = 'https://taxation-customs.ec.europa.eu/document/download/1c05d211-80cb-4aaa-8ef0-e08005a95d7e_en'
DV_SHA_MIRROR = '900583811c7e1194799eb9bdbad2d6d7e1100f5a7d80a664c1584a8fce6f9f35'
COMEXT_URL = ('https://ec.europa.eu/eurostat/api/comext/dissemination/sdmx/2.1/data/DS-045409/'
              'A.EU27_2020..{prod}.1.QUANTITY_IN_TONNES+VALUE_IN_EUROS?startPeriod=2020&endPeriod=2024&format=SDMX-CSV')
os.makedirs('data/official', exist_ok=True); log = open('results/official_check.txt', 'w')
def say(*a):
    print(*a); print(*a, file=log); log.flush()
def get(url):
    req = urllib.request.Request(url, headers={'User-Agent': 'Mozilla/5.0 (research reproducibility check)'})
    return urllib.request.urlopen(req, timeout=300).read()

# 1. default values
b = get(DV_URL); open('data/official/default_values_official.xlsx', 'wb').write(b)
h = hashlib.sha256(b).hexdigest()
say('DV official SHA-256:', h, '| identical to mirrored file:', h == DV_SHA_MIRROR)
off = load_v1('data/official/default_values_official.xlsx')      # same sheet layout as the Commission workbook family
off['country'] = off.country.map(lambda c: NAME_MAP.get(c, c))
mir, _, _ = load_v2('data/raw_latest/default_values.json')
m = off.groupby(['country', 'code']).tot.first().rename('official').to_frame().join(
    mir.groupby(['country', 'code']).tot.first().rename('mirror'), how='outer')
both = m.dropna()
diff = both[(both.official - both.mirror).abs() > 0.0006]
say(f'DV lines compared: {len(both)}; differing: {len(diff)}; only in official: {int(m.mirror.isna().sum())}; only in mirror: {int(m.official.isna().sum())}')
diff.to_csv('results/official_dv_differences.csv')

# 2. trade
mt = pd.read_csv('data/raw_latest/comext_eu_imports_2020_2024_mirror.csv', dtype=str, keep_default_na=False)
mat = mt.groupby('product').material.first()
rows = []
for prod in sorted(mt['product'].unique()):
    try:
        d = pd.read_csv(io.BytesIO(get(COMEXT_URL.format(prod=prod))), dtype=str, keep_default_na=False)
    except Exception as e:
        say('Comext download failed for', prod, e); continue
    d.columns = [c.lower() for c in d.columns]
    rows.append(pd.DataFrame(dict(freq='A', reporter='EU27_2020', partner=d.partner, product=prod, flow='1',
                                  indicator=d.indicators if 'indicators' in d else d.indicator,
                                  year=d.time_period, value=d.obs_value, material=mat[prod])))
off_t = pd.concat(rows, ignore_index=True); off_t.to_csv('data/official/comext_official.csv', index=False)
key = ['partner', 'product', 'indicator', 'year']
cmp_ = mt.set_index(key).value.astype(float).rename('mirror').to_frame().join(
    off_t.set_index(key).value.replace('', np.nan).astype(float).rename('official'), how='outer')
nd = cmp_.dropna(); bad = nd[(nd.mirror - nd.official).abs() > 0.5]
say(f'Trade cells compared: {len(nd)}; differing: {len(bad)}; only mirror: {cmp_.official.isna().sum()}; only official: {cmp_.mirror.isna().sum()}')
bad.to_csv('results/official_trade_differences.csv')

# 3. re-run on official trade if needed
if len(bad) or cmp_.mirror.isna().sum():
    env = dict(os.environ, CBAM_TRADE='data/official/comext_official.csv')
    import shutil; shutil.copytree('results', 'results_mirror', dirs_exist_ok=True)
    say('Differences found: mirror-based results copied to results_mirror/; re-running on official trade data into results/.')
    subprocess.run([sys.executable, 'src/analysis.py'], env=env, check=True)
    subprocess.run([sys.executable, 'src/extended.py'], env=env, check=True)
else:
    say('Official trade identical to mirror: headline results unchanged by construction.')

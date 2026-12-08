"""Loaders for the CBAM default-value tables (old workbook v1 and corrected v2 transcription)."""
import json, pandas as pd, numpy as np

def _num(s):
    s = str(s).strip()
    if s in ('', '-', 'N/A', 'nan', 'see below', '–', '_'): return np.nan
    try: return float(s.replace(',', '.'))
    except ValueError: return np.nan

def load_v2(path):
    d = json.load(open(path))
    desc = {l[0]: l[2] for l in d['lines']}
    sect = {l[0]: l[3] for l in d['lines']}
    rows = []
    for ctry, tab in d['tables'].items():
        for code, cell in tab.items():
            p = (cell.split('|') + ['', '', '', ''])[:4]
            rows.append(dict(country=ctry.strip(), code=code, desc=desc.get(code, ''), sector_wb=sect.get(code, ''),
                             dir=_num(p[0]), ind=_num(p[1]), tot=_num(p[2]), route=p[3].strip(), raw=cell))
    return pd.DataFrame(rows), d['meta'], d['other_table']

def load_v1(path):
    xl = pd.ExcelFile(path); fr = []
    for s in xl.sheet_names[2:]:
        x = pd.read_excel(xl, sheet_name=s, header=1).iloc[:, :9]
        x.columns = ['code', 'desc', 'dir', 'ind', 'tot', 'y26', 'y27', 'y28', 'route']
        x['code'] = x.code.astype(str).str.replace(' ', '', regex=False)
        x = x[x.code.str.match(r'^\d')]
        x['country'] = s.strip()
        fr.append(x)
    v = pd.concat(fr, ignore_index=True)
    for c in ['dir', 'ind', 'tot', 'y26', 'y27', 'y28']: v[c] = v[c].map(_num)
    v['route'] = v.route.fillna('').astype(str).str.strip().replace({'nan': ''})
    # map v1 cement 8-digit codes with grey/white split to v2 TARIC codes
    m = {('25231000', '(A)'): '2523100090', ('25231000', '(B)'): '2523100010',
         ('25239000', '(A)'): '2523900090', ('25239000', '(B)'): '2523900010'}
    v['code'] = [m.get((c, r), c) for c, r in zip(v.code, v.route)]
    v.loc[(v.code == '25070080'), 'code'] = '2507008080'
    # white/grey rows with no route in v1: use description
    w = v.code.isin(['25231000', '25239000'])
    v.loc[w & v.desc.str.contains('White', case=False), 'code'] = v.loc[w].code + '10'
    v.loc[w & v.desc.str.contains('Grey', case=False), 'code'] = v.loc[w].code + '90'
    return v

MARKUP = {'Fertilisers': {2026: .01, 2027: .01, 2028: .01}}
def markup(sector, year):
    if sector == 'Fertilisers': return 0.01
    return {2026: .10, 2027: .20}.get(year, .30)

NAME_MAP = {"Côte d'Ivoire": 'Ivory Coast', 'Democratic Republic of the Cong': 'Congo, Democratic Republic of',
            'Iran': 'Iran, Islamic Republic of', 'Moldova': 'Moldova, Republic of', 'Myanmar_Burma': 'Myanmar',
            'North Korea': "North Korea (Democratic People's Republic of Korea)", 'Russia': 'Russian Federation',
            'South Korea': 'Korea, Republic of (South Korea)', 'Tanzania': 'Tanzania, United Republic of',
            'Vietnam': 'Viet Nam', '_Other Countries and Territorie': 'Other Countries and Territories'}
SHORT = {v: k for k, v in NAME_MAP.items() if not k.startswith('_')}
SHORT.update({'Russian Federation': 'Russia', 'Korea, Republic of (South Korea)': 'South Korea', 'Viet Nam': 'Vietnam',
              'Other Countries and Territories': 'Other Countries and Territories'})

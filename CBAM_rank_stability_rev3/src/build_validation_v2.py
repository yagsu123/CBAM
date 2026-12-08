"""Companion validation workbook for the final analysis: sources, parameters, v1->v2 default-value diff,
trade status, coverage and known gaps. Reads only staged inputs and results/tables."""
import json, sys
import pandas as pd, numpy as np
sys.path.insert(0, 'src')
from dvload import load_v1, load_v2, NAME_MAP

v2, meta, _ = load_v2('data/raw_latest/default_values.json')
v1 = load_v1('data/raw/emissions_default_values.xlsx')
v1['country'] = v1.country.map(lambda c: NAME_MAP.get(c, c))
a = v1.groupby(['country', 'code']).agg(tot_v1=('tot', 'first'), route_v1=('route', 'first')).reset_index()
b = v2.groupby(['country', 'code']).agg(tot_v2=('tot', 'first'), route_v2=('route', 'first'), desc=('desc', 'first')).reset_index()
d = a.merge(b, on=['country', 'code'], how='outer', indicator=True)
def st(r):
    if r._merge == 'left_only': return 'only in v1'
    if r._merge == 'right_only': return 'only in v2'
    x, y = r.tot_v1, r.tot_v2
    if pd.isna(x) and pd.isna(y): return 'both empty'
    if pd.isna(x) != pd.isna(y): return 'value added/removed'
    return 'unchanged' if abs(x - y) <= 0.0006 else 'changed'
d['status'] = d.apply(st, axis=1); d = d.drop(columns='_merge')
d['abs_change'] = d.tot_v2 - d.tot_v1

# Two separate questions per input: what check has been completed, and what validation is still pending.
OT = 'Official legal text checked'; SX = 'Secondary-source cross-check completed'
sources = pd.DataFrame([
    ['Default values (total emissions, routes)', 'IR (EU) 2025/2621 Annex I as corrected by IR (EU) 2026/1740',
     f"DG TAXUD Excel '{meta['filename']}' v{meta['version']} ({meta['version_date']}), official-file SHA-256 {meta['sha256']} as recorded by the mirror; obtained via GitHub mirror Keremozdemirra/cbam-mcp commit 518bdfb",
     SX, 'Mirror reports 12,540/12,540 lines identical to OJ 32026R1740; 10/10 lines matched by hand against the OJ; of the country lines in either file, 10,897 are identical to the earlier official DG TAXUD file (default values as adopted, 4 Feb 2026, supplied by the author) and 46 differ, consistent with published correction notes.',
     'Comparison with the official v2 Excel file (hash and every value).'],
    ['Mark-ups m_y', 'IR 2025/2621 Annex I', 'OJ text of IR 2025/2621 (EUR-Lex), table headers; consolidated-text sentence quoted by the mirror',
     OT, '10/20/30 % for 2026/2027/2028+ (cement, iron and steel, aluminium, hydrogen); 1 % in every year for fertilisers; implemented in dvload.markup().', 'None.'],
    ['Benchmarks BM (Column B)', 'IR (EU) 2025/2620 Annex', 'DG TAXUD benchmark workbook of 6 Feb 2026 supplied by the author (SHA-256 b79108b0...); byte-identical to the file used',
     'Official file used', 'Product-to-benchmark assignment audited for all 254 codes and 828 code-route combinations: no case where matching rows carry different values (results/supplement/benchmark_mapping_audit.csv).',
     'Check whether a later version of the workbook has been published.'],
    ['CBAM factor phi_y', 'Directive 2003/87/EC Art. 10a(1a) as amended by Directive (EU) 2023/959', 'Values as legislated',
     SX, '.975 .95 .90 .775 .515 .39 .265 .14 0 (2026-2034); consistent with two independent secondary sources (Fastmarkets 2026; Bidinot et al. 2026).',
     'Verbatim quotation from the official text (EUR-Lex page did not return the article text).'],
    ['CSCF 2026-2030', 'Commission Implementing Decision (EU) 2026/1862 of 23 July 2026, Art. 1', 'OJ L 2026/1862 (Spanish language version via boe.es), read 2026-10-12',
     OT, '100 % for each year 2026-2030.', 'None.'],
    ['CSCF 2031-2034', 'Not set', '-', 'Scenario assumption', '1.0 and 0.8; not an EU forecast.', 'n/a'],
    ['Certificate price P', 'DG TAXUD Q1 2026 price', 'Commission and DEHSt publications', SX,
     'EUR 75.36/tCO2e; cancels out of within-year rankings; euro levels shown at 60/75.36/100.', 'None for rankings.'],
    ['EU imports by partner and CN8, 2020-2024', 'Eurostat Comext DS-045409', 'GitHub mirror M1ck3yJ0/cbam-analysis commit 68fc98b', SX,
     'Official Eurostat extraction 22085374 (supplied by the author): 418 of 418 comparable cells identical (2 CN8 codes stored at the same level in both files, 19 partners, 2020-2024, quantity and value; under 0.1 % of 2024 tonnes). The other 10 extracted codes are held only as 4- or 6-digit totals in the mirror.',
     'Full comparison with an official download for all codes and partners (verify_official.py).'],
    ['Electricity (Annex III default values)', 'IR 2025/2621 Annex III', 'Not bundled (IEA CC BY-NC-SA)', 'Not extracted',
     'Electricity treated analytically only (Eq. 10); no country results.', 'Extraction and electricity trade data.'],
], columns=['Item', 'Legal source', 'Copy used', 'Check completed', 'Evidence', 'Validation pending'])

gaps = pd.DataFrame([
    ['Fertilisers', 'Urea CN 3102 10 10 not in trade mirror', 'Fertiliser totals are a lower bound'],
    ['All non-steel', 'No 2025 trade in mirror', 'Trade years 2022-2024 used; 2024 is the main year'],
    ['Hydrogen', 'Extra-EU imports 118 t in 2024; no partner reaches 1,000 t', 'Reported descriptively; no ranking statistics'],
    ['Electricity', 'No Annex III values, no MWh trade extracted', 'Analytical section only (H4 tested analytically, not empirically)'],
    ['Iron & steel', 'Route-dependent benchmark with no route on country line (alloy steel (C)/(F))', '1.4 % of 2024 steel tonnes excluded'],
    ['Cement', 'Comext CN8 cannot split grey/white TARIC', 'Assumption A1: grey values; white-cement sensitivity reported'],
    ['All', 'Defaults applied to all imports', 'Actual-emissions reporting would lower exposure for cleaner exporters'],
], columns=['Sector', 'Gap', 'Treatment'])

T = 'results/tables/'
with pd.ExcelWriter('results/CBAM_validation_v2.xlsx') as w:
    pd.DataFrame({'Item': ['Purpose', 'Status vocabulary', 'Rule', 'Built by'],
                  'Detail': ['Validation record for the four-sector ranking analysis (trade year 2024, sensitivity 2022-2023).',
                             'Each input has two entries: the check completed (Official legal text checked / Official file used / Secondary-source cross-check completed / Scenario assumption / Not extracted) and the validation still pending.',
                             'Inputs with a completed check enter the results; results resting on secondary cross-checks are provisional until the pending official-file comparison is done. Route-unresolved rows are excluded, not inferred.',
                             'src/build_validation_v2.py']}).to_excel(w, sheet_name='README', index=False)
    sources.to_excel(w, sheet_name='sources_status', index=False)
    d.groupby('status').size().rename('lines').reset_index().to_excel(w, sheet_name='dv_diff_summary', index=False)
    d[~d.status.isin(['unchanged', 'both empty'])].sort_values(['status', 'country', 'code']).to_excel(w, sheet_name='dv_v1_vs_v2_changes', index=False)
    for f, n in [('coverage_2024.csv', 'benchmark_coverage_2024'), ('default_source_2024.csv', 'default_source_2024')]:
        pd.read_csv(T + f).to_excel(w, sheet_name=n, index=False)
    gaps.to_excel(w, sheet_name='known_gaps', index=False)
print(d.status.value_counts())

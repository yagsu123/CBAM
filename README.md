# Research reproduction packages

Three self-contained reproduction packages for work on **carbon pricing, electricity trade and hardware carbon footprints**. Every dataset needed to re-run the analyses is bundled in-repo — no external downloads, no API keys. Each project sits in its own top-level folder and can be worked on independently.

```
.
├── cbam_reproduced/            # GB electricity trade, carbon pricing, steel emission factors
├── motherboard_paper/          # Motherboard power, carbon and carbon-cost (notebook + MySQL/MariaDB DB)
├── CBAM_rank_stability_rev3/   # CBAM liability rankings under the free-allocation phase-out (rev. 3)
├── .gitignore                  # Python, Jupyter, LaTeX, OS junk
└── README.md                   # this file
```

## Quick start

```bash
git clone <this-repo-url>
cd <repo>

# Pick the project you want to work on:
cd cbam_reproduced          && pip install -r requirements.txt
#           or
cd motherboard_paper        && pip install -r requirements.txt
#           or
cd CBAM_rank_stability_rev3 && pip install -r requirements.txt
```

Each sub-folder has its own `requirements.txt`; the three environments are independent (no conflicts if you prefer to install them all).

---

## 1. `cbam_reproduced/` — GB electricity trade, carbon pricing and steel emission factors

End-to-end reproduction of six empirical claims about the EU Carbon Border Adjustment Mechanism, run from a single notebook (`cbam_r.ipynb`) against bundled public data.

### What the notebook answers

| § | Question | Data used | Method |
|---|---|---|---|
| 1 | Did GB become a net electricity exporter to the EU in 2022? | `demanddata_2020–2024.csv` | Annual aggregation of interconnector flows (`IFA`, `IFA2`, `ELECLINK`, `BRITNED`, `NEMO`, `VIKING`) |
| 2 | Yearly imports and exports | same | Bar chart, GWh/yr, 2020–2024 |
| 3 | Does a higher GB wholesale price reduce GB's net exports? | demand + `european_wholesale_electricity_price_data_daily.csv` | Daily GB–EU spread vs net export, with SARIMAX control |
| 4 | CBAM relative price adjustment (Eq. 1) | `icap-graph-price-data-*.csv` | Simulated embedded-emissions charge from EUA / UKA spot prices |
| 5 | Is the UK carbon price below the EU carbon price? | same | Mean UKA vs EUA over the sample, €/tCO₂ |
| 6 | Is Indian steel ≈ 2× as carbon-intensive as EU steel? | `iron-and-steel_emissions_sources_v5_7_0.csv` | Facility-level EEF distributions (Climate TRACE v5.7.0) |
| 7 | CBAM impact on firm prices | derived from §6 | Mixed-effects panel `log_price ~ CBAM + HEF + CBAM:HEF` (statsmodels `MixedLM`) |

Expected output is in `cbam_reproduced/cbam_reproduced_results.pdf`.

### Reproduce

```bash
cd cbam_reproduced
pip install -r requirements.txt
jupyter notebook cbam_r.ipynb           # Kernel → Restart & Run All
```

### Data sources (all included)

| File | Source | Licence |
|------|--------|---------|
| `demanddata_*.csv` | National Grid ESO — Historic Demand Data | NGESO Open Data |
| `european_wholesale_electricity_price_data_daily.csv` | Ember / Open Power System Data | CC BY 4.0 |
| `icap-graph-price-data-*.csv` | International Carbon Action Partnership | CC BY-SA 4.0 |
| `iron-and-steel_emissions_sources_v5_7_0.csv` | Climate TRACE v5.7.0 | CC BY 4.0 |

---

## 2. `motherboard_paper/` — Motherboard electricity consumption and carbon cost

Reproduction package for the paper on motherboard power and the carbon emissions associated with it. Two complementary paths:

- **Figures notebook** (`motherboard_carbon_figures.ipynb`) — reproduces every figure and headline number from CSV inputs in `data/`. Runs in under a minute, no DB.
- **MySQL / MariaDB project** (`mobo_carbon_db/`) — the paper's model end-to-end: schema, OEM / retail seed data, PSU-efficiency curves, verified CEA v22.0 grid factors, append-only stored runs, 42 regression tests and two stored procedures (`sp_run_calculation`, `sp_run_cost`).

The two paths produce identical numbers.

### What the notebook / paper covers

| § | Topic | Produces |
|---|---|---|
| 1 | Dataset — board parts and power values (boundary: `chip` / `module` / `wall_differential`) | tables used throughout |
| 2 | Board power recomputed from parts, Eqs. 2–4 (η_reg handling; design-reference rule §III-E) | reproduces stored run 1 |
| 3 | **Figure 1** — board power with public-data support interval | `figures/fig1.{pdf,png}` |
| 4 | Carbon multiplier *k* (Eqs. 6–9) with CEA v22.0 India FY2025-26 grid | k ≈ 10.95 kg CO₂ per watt |
| 5 | **Table V** — 5 GbE vs 2.5 GbE LAN interval (Eq. 5), scenarios S1–S4 | numeric table |
| 6 | **Figure 2** — extra CO₂ of 5 GbE (S1) by grid × usage | `figures/fig2.{pdf,png}` |
| 7 | **Figure 3** — *k* for every usage profile × grid | `figures/fig3.{pdf,png}` |
| 8 | Extra plot — all Table V scenarios | `figures/table5_scenarios.png` |
| 9 | Summary: the 3.6–23.0 kg CO₂ per board (5 yr, S1–S4) headline range | printed |

Manuscript corrections (design-reference bug fix, Fig. 1 caption, Data Availability wording) are tracked in `mobo_carbon_db/paper_text_fixes.md`.

### Reproduce the figures (no database)

```bash
cd motherboard_paper
pip install -r requirements.txt
jupyter notebook motherboard_carbon_figures.ipynb
```

### Reproduce the database runs

Requires **MySQL 8.0.16+ or MariaDB 10.5+** (tested on MariaDB 10.11.14).

```bash
cd motherboard_paper/mobo_carbon_db
./install_mac_linux.sh        # Mac / Linux
# or
install_windows.bat           # Windows
```

Or in MySQL Workbench: *File → Run SQL Script →* `mobo_carbon_ALL_IN_ONE.sql`, then open `07_run_cost.sql`.

Example cost run:

```sql
CALL sp_run_cost(
  'IN_CEA_WAEF_FY2526', 0, 'GOLD',
  '230V_EU_INTERNAL', 650, 130,
  'ASSUMED_8H_365', 5, 'example run');
SELECT * FROM v_cost_latest;
```

Regression tests (42 of them, including the design-reference-bug regression test):

```sql
SOURCE 09_tests.sql;
```

### Verified inputs (accessed 2 Nov 2026)

| Input | Value | Source |
|---|---|---|
| India grid, weighted-avg FY2025-26 | 0.675 kg CO₂ / kWh | CEA CO2 Baseline Database v22.0, Table B p.28 |
| India grid, weighted-avg FY2024-25 | 0.710 | same |
| 80 PLUS Gold (230 V EU internal) at 20 / 50 / 100 % | 90 / 92 / 89 % | CLEAResult |
| EU CBAM certificate, Q3 2026 | €82.32 / t | European Commission |

Full input register in `mobo_carbon_db/README.md`.

---

## 3. `CBAM_rank_stability_rev3/` — CBAM rankings under the free-allocation phase-out (rev. 3)

Full reproduction package for the paper **"CBAM liability rankings under the free-allocation phase-out" (revision 3)**: ranks EU importers by expected CBAM liability as free allocation is phased out, and measures how stable those rankings are to analytical choices (benchmark version, default-value version, trade year, reallocation rule).

### Headline outputs

- Country × sector × year rankings by expected CBAM exposure (Eqs. 1–10).
- A stability analysis: rank shifts under 7 pre-registered robustness variants and the full set of country swaps.
- An all-pairs threshold test: the free-allocation share at which each (sector, year) pair of countries swaps.
- A reallocation sensitivity analysis under alternative CBAM-reallocation rules.

### Pipeline

```bash
cd CBAM_rank_stability_rev3
pip install -r requirements.txt

python3 src/analysis.py             # Eqs. 1–10, main statistics
                                    #   → results/tables/*, results/results.json
python3 src/extended.py             # all-pairs threshold test, outcomes,
                                    #   robustness, reallocation, mapping, source manifest
python3 src/build_validation_v2.py  # → results/CBAM_validation_v2.xlsx
python3 src/audit_inputs.py         # official Eurostat spot-check +
                                    #   product-to-benchmark assignment audit
python3 src/figures.py              # all figures → results/figures/*.pdf
                                    #   (also copied to paper/figures/)
python3 src/build_supplement.py     # → paper/CBAM_supplement_rev3.tex
python3 src/check_numbers.py paper/CBAM_rank_stability_rev3.tex
                                    # verifies every printed number against results/
```

Compile the paper (TeX Live 2023+, `natbib`, `booktabs`, `xurl`, `float`, `longtable`):

```bash
cd paper
pdflatex CBAM_rank_stability_rev3
bibtex   CBAM_rank_stability_rev3
pdflatex CBAM_rank_stability_rev3
pdflatex CBAM_rank_stability_rev3
```

### Still to do before submission

```bash
python3 src/verify_official.py      # NEEDS INTERNET
```

Downloads the official DG TAXUD Excel file and the official Eurostat data, compares SHA-256 hashes and every value cell against the mirrored inputs, and re-runs the full pipeline if anything differs. Until this has been run, default values and trade data carry the status **"Secondary-source cross-check completed; official-file comparison pending"** and all empirical results are provisional.

### Data sources

- `data/raw_latest/` — **mirrored inputs** actually used by the model: default values v2 (JSON transcription of the DG TAXUD file, with hashes + `SOURCES.md`), Comext DS-045409 imports 2020–2024 (CSV). Mirror commits recorded in `MIRROR_COMMITS.txt`.
- `data/raw/` — **official files** for comparison: DG TAXUD benchmark workbook (6 Feb 2026), the earlier official default-value workbook v1, and an official Eurostat extraction 22085374 (12 steel codes, spot check only).

---

## Licences

| Project / artefact | Licence |
|---|---|
| EUR-Lex texts | CC BY 4.0 / Commission Decision 2011/833/EU |
| DG TAXUD files (benchmarks, default values) | Decision 2011/833/EU |
| Eurostat Comext | Eurostat re-use policy |
| National Grid ESO demand data | NGESO Open Data |
| Ember / Open Power System Data | CC BY 4.0 |
| ICAP ETS prices | CC BY-SA 4.0 |
| Climate TRACE v5.7.0 | CC BY 4.0 |
| CEA CO₂ Baseline Database, CLEAResult 80 PLUS | publishers' terms (attribution retained) |
| Annex III electricity values (IEA, CC BY-NC-SA) | **not included** — see paper + `SOURCES.md` for provenance |
| Code under `src/`, `mobo_carbon_db/`, notebooks | author's choice — add a `LICENSE` file (MIT or Apache-2.0 are sensible) before publishing |

## Environment

- **Python**: 3.11 (CBAM rev3 pins `requirements.txt` to `pandas==3.0.2`, `numpy==1.26.4`, `scipy==1.17.1`, `matplotlib==3.10.9`, `pycountry==26.2.16`, `openpyxl==3.1.5`). The other two projects only need mainstream packages.
- **LaTeX** (for CBAM rev3): pdfTeX 3.141592653-2.6-1.40.25 (TeX Live 2023) with `natbib`, `booktabs`, `xurl`, `float`, `longtable`.
- **Database** (for `motherboard_paper/mobo_carbon_db/`): MySQL 8.0.16+ or MariaDB 10.5+.

## What was removed from the original uploads

- `motherboard_paper/mobo_carbon_db_v3.zip` — byte-for-byte duplicate of the `mobo_carbon_db/` folder sitting next to it.
- `CBAM_rank_stability_rev3/CBAM_rev3_latex_overleaf.zip` — duplicate of the `paper/` folder (same `.tex`, same figures, same `refs.bib`, same compiled PDF).

Everything else — notebooks, source code, raw data, intermediate results, figures, LaTeX sources and output PDFs — has been kept so the work is reproducible from this repository alone.

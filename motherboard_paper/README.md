# Motherboard Carbon Paper — code, data and database

Reproduction package for the motherboard electricity-consumption and carbon-cost paper. Includes the paper's figures notebook, all input CSVs, and the full MySQL/MariaDB database (`mobo_carbon_db/`) that computes embodied + operational carbon and cost for OEM and retail board builds.

## Contents

```
motherboard_paper/
├── motherboard_carbon_figures.ipynb   # notebook that produces paper figures
├── data/                              # CSV inputs (board parts, PSU η, grid factors, …)
├── figures/                           # paper figures (fig1-3 PDF/PNG, table5_scenarios.png)
└── mobo_carbon_db/                    # MySQL/MariaDB project (schema, seed, calculations, tests)
    ├── 01_schema.sql … 10_store_run.sql
    ├── mobo_carbon_ALL_IN_ONE.sql     # single-file installer
    ├── install_mac_linux.sh / install_windows.bat
    ├── plot_fig1.py                   # redraws Fig. 1 from the stored run
    ├── README.md                      # DB docs, inputs, verified sources
    └── er_diagram.*                   # schema diagram (dot/svg/png)
```

## Reproduce the figures (no DB needed)

```bash
pip install -r requirements.txt
jupyter notebook motherboard_carbon_figures.ipynb
```

The notebook reads only from `data/` and writes to `figures/`.

## Reproduce the database runs

Requires **MySQL 8.0.16+ or MariaDB 10.5+** (tested on MariaDB 10.11.14).

Mac / Linux:
```bash
cd mobo_carbon_db
./install_mac_linux.sh
```

Windows:
```
cd mobo_carbon_db
install_windows.bat
```

Or inside MySQL Workbench: `File → Run SQL Script → mobo_carbon_ALL_IN_ONE.sql`, then open `07_run_cost.sql`.

See `mobo_carbon_db/README.md` for the full command reference, verified grid / PSU / carbon-price inputs and the regression test suite (`09_tests.sql`).

# CBAM Reproduction — UK Electricity Demand, EU/UK ETS Prices, Iron-and-Steel Emissions

Reproduction notebook that combines UK National Grid demand data (2020–2024), EU/UK wholesale electricity prices, EU/UK ETS carbon allowance prices (ICAP) and Climate TRACE iron-and-steel facility emissions to reproduce the CBAM pricing / exposure analysis.

## Contents

```
cbam_reproduced/
├── cbam_r.ipynb                                       # main notebook (run top-to-bottom)
├── cbam_reproduced_results.pdf                        # expected output (for comparison)
├── demanddata_2020.csv ... demanddata_2024.csv        # UK National Grid half-hourly demand
├── european_wholesale_electricity_price_data_daily.csv# daily wholesale electricity prices
├── icap-graph-price-data-2022-01-01-2023-12-31.csv    # ETS allowance prices (ICAP)
└── iron-and-steel_emissions_sources_v5_7_0.csv        # Climate TRACE facility emissions (v5.7.0)
```

All input CSVs are in this folder — no external downloads needed.

## Reproduce

```bash
pip install -r requirements.txt
jupyter notebook cbam_r.ipynb
# Run All → compare cell outputs against cbam_reproduced_results.pdf
```

## Data sources

| File | Source |
|------|--------|
| `demanddata_*.csv` | National Grid ESO — Historic Demand Data |
| `european_wholesale_electricity_price_data_daily.csv` | Ember / Open Power System Data |
| `icap-graph-price-data-*.csv` | ICAP Allowance Price Explorer |
| `iron-and-steel_emissions_sources_v5_7_0.csv` | Climate TRACE v5.7.0 |

Please check each source's licence before redistribution.

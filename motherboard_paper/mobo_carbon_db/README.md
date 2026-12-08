# mobo_carbon: motherboard power, carbon and carbon-cost database

MySQL 8.0.16+ or MariaDB 10.5+. Tested end to end on MariaDB 10.11.14 (2 Nov 2026).

## Install on your PC
- **Easiest (MySQL Workbench):** File → Run SQL Script → `mobo_carbon_ALL_IN_ONE.sql`. Then open and run `07_run_cost.sql`.
- **Windows:** double-click `install_windows.bat`.
- **Mac/Linux:** `./install_mac_linux.sh`

Re-running the install deletes and rebuilds the `mobo_carbon` database.

## Files
| File | What it does |
|---|---|
| 01_schema.sql | Core tables |
| 02_seed_data.sql | OEM builds (Dell/HP/Lenovo/ASUS), PCFs, first grid factors |
| 03_calculations.sql | Evidence functions + `sp_run_calculation` (embodied + operational) |
| 04_comparison_views.sql | Comparison and validation views |
| 05_run_comparison.sql | Runs the OEM comparison |
| **06_psu_usage_carbon_cost.sql** | **NEW:** verified CEA v22.0 factors, 80 PLUS table, usage profiles, carbon prices, 4 retail B860 builds, board-power table, `sp_run_cost` |
| 07_run_cost.sql | Example cost runs A–D |
| **08_component_power_model.sql** | **NEW (3 Dec 2026):** the paper's board-power model: parts, power values with boundary/evidence, eqs (2)–(4), stored append-only runs, drift check, LAN interval (eq. 5, Table V) |
| **09_tests.sql** | **NEW:** 42 tests incl. the regression test for the design-reference bug |
| **10_store_run.sql** | **NEW:** stores the corrected run (becomes stored run 1 in a fresh install) |
| **plot_fig1.py** | **NEW:** draws Fig. 1 from the latest stored run; refuses if the run is stale |

## The formula (`sp_run_cost`)
```
E_DC   = Σ (P_state × hours_per_day_state) × days / 1000           kWh/yr
E_wall = E_DC / η_PSU(load %)      (wall_differential data: no PSU division)
C      = E_wall × EF × Σ_{y=1..N} (1 − d)^(y−1)                     kg CO2
Cost   = C / 1000 × carbon price                                    INR / EUR / USD
```
`η_PSU` comes from the 80 PLUS table, linearly interpolated. Below the lowest test point it is **unknown**, never extrapolated. `d` is an optional yearly grid decline (hypothetical).

```sql
CALL sp_run_cost('IN_CEA_WAEF_FY2526', 0, 'GOLD', '230V_EU_INTERNAL', 650, 130, 'ASSUMED_8H_365', 5, 'note');
SELECT * FROM v_cost_latest;
```
Parameters: grid factor code, decline %/yr, PSU rating, voltage class, PSU rated W, whole-system DC W (sets PSU load %), usage profile, years, note.

## After you measure the boards
```sql
UPDATE board_power_measurements m JOIN hardware_configurations h USING (config_id)
   SET m.power_w = 7.4, m.uncertainty_w = 0.3, m.workload = 'Cinebench R23 multi, 10 min',
       m.scope = 'wall_differential', m.value_state = 'known',
       m.evidence_status = 'third_party_corroborated', m.measured_on = '2026-11-20'
 WHERE h.config_code = 'B860-ASUS' AND m.state = 'typical';
```
The numbers above are placeholders. Then re-run `sp_run_cost`.

## Verified inputs (accessed 2 Nov 2026)
| Input | Value | Source |
|---|---|---|
| India grid, weighted avg FY2025-26 | 0.675 kg CO2/kWh | CEA CO2 Baseline Database v22.0, Table B p.28 |
| India grid, weighted avg FY2024-25 | 0.710 | same |
| Operating margin FY2025-26 | 0.963 | same |
| Combined margin FY2025-26 | 0.705 | same |
| 80 PLUS (230V EU internal) Gold, 20/50/100% | 90/92/89 % | CLEAResult |
| EU CBAM certificate Q3 2026 | €82.32/t | European Commission |
| India CCTS official price | **none set yet** | CERC Regulations 2026; ICAP |
| India CCTS Phase 1 estimate | ₹400–900/t (unverified) | Reclimatize; crbn.credit |

Correction: an earlier secondary source gave 0.779 for FY2025-26. CEA's own guide says **0.675**.

## Key views
`v_cost_latest`, `v_cost_results`, `v_grid_factors`, `v_price_scenarios`, `v_open_gaps`, plus the earlier `v_comparison`, `v_spec_provenance` and the validation checks (expect 0 rows).

## Bug fix (3 Dec 2026): design reference must not be scaled
Paper Sec. III-E: the 6 W Intel "Chipset Base Power" is a DESIGN REFERENCE and enters the high sum unscaled.
The earlier stored run divided it by 0.80 (Fig. 1 showed 13.46 / 9.60 W). Correct values: **11.957 W** (ASRock, ASUS, GIGABYTE) and **8.10 W** (MSI).
Guards added: (1) `v_part_values` never scales a `design_reference` value, even if its part is flagged regulator-fed; (2) `ck_pv_design` allows design references only in the max state; (3) `v_model_checks` must be empty or `sp_store_model_run` refuses; (4) tests 1–5 fail if the old value returns.
The shared chipset cancels in every difference, so the Fig. 1 error did not affect Table V or k = 10.95.

**Table V update (scenario fix).** The old S3/S4 multiplied the RTL8126 by 0.90/0.80, the opposite direction to eqs. (3)/(4). They are now S5/S6 (labelled sensitivity cases: host-side loss stripped, nothing added back). New S3/S4 follow the equations (RTL8126 chip-level: max / 0.80 = 2.625 W). Union S1-S6 = [0.325, 2.625] W = 3.6-28.7 kg (5 y, base k). Tests: 42, all pass.

## Two decisions for the authors (flagged in `data_gaps`)
1. **Codec.** Table II marks the ALC897 value "chip" boundary and Sec. III-E divides chip values by eta_reg, but the published typical sums (1.25 W, 1.93 W) leave it unscaled. If scaled: 0.818 + 0.432/0.85 = 1.33 W and MSI 1.5 + 0.508 = 2.01 W. Set `board_parts.regulator_fed = 1` for CODEC to apply it, then re-run 10_store_run.sql.
2. **RTL8126 (unstated boundary).** Sec. III-E says an unknown supply rail errs high in eq. (4), which would give MSI 6 + 2.1/0.80 = 8.63 W. The paper's 8.10 W treats it as module-level (scenario S1). Pick one and state it in the text.

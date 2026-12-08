-- =====================================================================
-- 07_run_cost.sql - example cost runs (change the parameters freely)
-- sp_run_cost(grid_factor, grid_decline_%/yr, psu_rating, voltage_class,
--             psu_rated_W, system_DC_W, usage_profile, years, notes)
-- =====================================================================
USE mobo_carbon;

SELECT '== Verified grid factors ==' AS section;
SELECT * FROM v_grid_factors;

SELECT '== Carbon price scenarios ==' AS section;
SELECT * FROM v_price_scenarios;

-- Run A: latest CEA grid (0.675), 650 W Gold PSU at 230 V, system draws 130 W DC (20% load),
--        8 h/day, 5 years, grid constant.  System load of 130 W is an ASSUMPTION.
CALL sp_run_cost('IN_CEA_WAEF_FY2526', 0, 'GOLD', '230V_EU_INTERNAL', 650, 130, 'ASSUMED_8H_365', 5,
                 'Baseline: CEA FY2025-26 weighted average, Gold 230V at 20% load, 8 h/day, 5 years');
SELECT '== Run A: per 1 W and the four boards ==' AS section;
SELECT item, kwh_wall_per_year, kg_co2_year1, kg_co2_total, scenario_code, currency, cost_low, cost_high, cost_state, evidence_status
  FROM v_cost_latest ORDER BY item, scenario_code;

-- Run B: same, operating-margin factor (electricity saved displaces fossil plants)
CALL sp_run_cost('IN_CEA_OM_FY2526', 0, 'GOLD', '230V_EU_INTERNAL', 650, 130, 'ASSUMED_8H_365', 5,
                 'Sensitivity: operating margin FY2025-26');
SELECT '== Run B: per 1 W, operating margin ==' AS section;
SELECT item, kg_co2_total, scenario_code, currency, cost_low, cost_high, cost_state
  FROM v_cost_latest WHERE item='PER 1 W' ORDER BY scenario_code;

-- Run C: grid gets cleaner. 5%/yr decline is a HYPOTHETICAL scenario, not a CEA projection.
CALL sp_run_cost('IN_CEA_WAEF_FY2526', 5, 'GOLD', '230V_EU_INTERNAL', 650, 130, 'ASSUMED_8H_365', 5,
                 'Scenario: hypothetical 5%/yr grid decline');
SELECT '== Run C: per 1 W, cleaner grid ==' AS section;
SELECT item, kg_co2_total, scenario_code, cost_low, cost_high FROM v_cost_latest
 WHERE item='PER 1 W' AND scenario_code IN ('IN_CCTS_P1_EST','IN_CCTS_P2_EST');

-- Run D: idle PC (52 W) on a 650 W PSU = 8% load: below the lowest 80 PLUS test point -> UNKNOWN
CALL sp_run_cost('IN_CEA_WAEF_FY2526', 0, 'GOLD', '230V_EU_INTERNAL', 650, 52, 'ASSUMED_8H_365', 5,
                 'Demonstration: light load below 80 PLUS range gives unknown efficiency');
SELECT '== Run D: efficiency unknown at 8% load ==' AS section;
SELECT DISTINCT item, psu_load_pct, psu_eff_pct, energy_state FROM v_cost_latest WHERE item='PER 1 W';

SELECT '== Open gaps ==' AS section;
SELECT * FROM v_open_gaps;

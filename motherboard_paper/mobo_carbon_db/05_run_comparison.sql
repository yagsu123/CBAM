-- =====================================================================
-- 05_run_comparison.sql — run the calculation and print the comparison
-- Change the three parameters to test sensitivity.
-- =====================================================================
USE mobo_carbon;

-- grid factor, years of use (same for all builds), PCF region for embodied shares
CALL sp_run_calculation('IN_CEA_WAEF_FY2425', 5, 'Europe',
     'Baseline: India weighted-average grid FY2024-25, 5 years, EU PCF shares');

SELECT '== Run parameters ==' AS section;
SELECT run_id, factor_code, grid_kg_per_kwh, grid_gas_scope, years_of_use, pcf_region FROM v_latest_run;

SELECT '== Motherboard specifications ==' AS section;
SELECT * FROM v_board_specs;

SELECT '== Emission comparison ==' AS section;
SELECT * FROM v_comparison ORDER BY config_code;

SELECT '== How each number was calculated ==' AS section;
SELECT * FROM v_estimate_audit ORDER BY config_code, phase, scope;

SELECT '== Is each comparison ready? ==' AS section;
SELECT * FROM v_comparison_readiness;

SELECT '== Validation checks (expect 0 rows each) ==' AS section;
SELECT 'board fields without source' AS check_name, COUNT(*) AS violations FROM v_check_board_fields_without_source
UNION ALL SELECT 'BOM shape', COUNT(*) FROM v_check_bom_shape
UNION ALL SELECT 'anchor board not in BOM', COUNT(*) FROM v_check_anchor_in_bom;

SELECT '== Open data gaps ==' AS section;
SELECT * FROM v_open_gaps;

-- Sensitivity run (marginal-type factor) — uncomment to compare
-- CALL sp_run_calculation('IN_CEA_OM_FY2425', 5, 'Europe', 'Sensitivity: operating margin');

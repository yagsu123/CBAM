-- 10_store_run.sql: store the corrected run (this becomes "stored run 1" in a fresh install)
USE mobo_carbon;
CALL sp_store_model_run('Corrected run: 6 W PCH design reference enters the high sum unscaled (Sec. III-E)');
SELECT * FROM v_model_run_status;
SELECT config_code, parts, typ_cov, max_cov, p_low, p_typ_partial, p_high_partial, p_typ_total, p_high_total FROM v_model_latest ORDER BY config_code;
SELECT * FROM v_lan_difference;
SELECT * FROM v_lan_union;

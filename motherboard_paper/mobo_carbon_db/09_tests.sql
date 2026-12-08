-- =====================================================================
-- 09_tests.sql: tests for 08_component_power_model.sql
-- Run after 08. Prints one line per test and a PASS/FAIL total.
-- Leaves the database in its original state (test edits are reverted).
-- =====================================================================
USE mobo_carbon;

DROP TABLE IF EXISTS test_results;
CREATE TABLE test_results (id INT AUTO_INCREMENT PRIMARY KEY, name VARCHAR(160), ok TINYINT(1), detail VARCHAR(200));

DROP PROCEDURE IF EXISTS sp_assert_num;
DROP PROCEDURE IF EXISTS sp_assert_true;
DROP PROCEDURE IF EXISTS sp_run_tests;
DELIMITER //
CREATE PROCEDURE sp_assert_num(IN n VARCHAR(160), IN actual DECIMAL(14,6), IN expected DECIMAL(14,6), IN tol DECIMAL(14,6))
BEGIN
  INSERT INTO test_results (name, ok, detail)
  VALUES (n, actual IS NOT NULL AND ABS(actual - expected) <= tol, CONCAT('actual=', IFNULL(actual,'NULL'), ' expected=', expected));
END //
CREATE PROCEDURE sp_assert_true(IN n VARCHAR(160), IN cond TINYINT, IN d VARCHAR(200))
BEGIN
  INSERT INTO test_results (name, ok, detail) VALUES (n, IFNULL(cond,0), d);
END //

CREATE PROCEDURE sp_run_tests()
BEGIN
  DECLARE caught INT DEFAULT 0;
  DECLARE v_run1, v_run2 INT;
  DECLARE v_old DECIMAL(8,3);
  DECLARE CONTINUE HANDLER FOR SQLEXCEPTION SET caught = 1;

  -- A. hand-calculated values from the paper (Sec. VI-B, Table V, eq. 9)
  CALL sp_assert_num('REGRESSION ASRock high partial = 6 + 0.7/0.80 + 5.082 = 11.957 (design ref unscaled)',
      (SELECT p_high_partial FROM v_board_power_model WHERE config_code='B860-ASR'), 11.957, 0.0005);
  CALL sp_assert_num('REGRESSION MSI high partial = 6 + 2.1 = 8.10',
      (SELECT p_high_partial FROM v_board_power_model WHERE config_code='B860-MSI'), 8.100, 0.0005);
  CALL sp_assert_num('REGRESSION old buggy value 13.457 must NOT appear (ASRock)',
      (SELECT ABS(p_high_partial - 13.457) FROM v_board_power_model WHERE config_code='B860-ASR'), 1.5, 0.0005);
  CALL sp_assert_num('ASUS high partial equals ASRock (same documented parts)',
      (SELECT p_high_partial FROM v_board_power_model WHERE config_code='B860-ASUS'), 11.957, 0.0005);
  CALL sp_assert_num('GIGABYTE high partial equals ASRock',
      (SELECT p_high_partial FROM v_board_power_model WHERE config_code='B860-GB'), 11.957, 0.0005);
  CALL sp_assert_num('ASRock lower bound = codec idle 0.018',
      (SELECT p_low FROM v_board_power_model WHERE config_code='B860-ASR'), 0.018, 0.0005);
  CALL sp_assert_num('MSI lower bound = 1.5 + 0.018',
      (SELECT p_low FROM v_board_power_model WHERE config_code='B860-MSI'), 1.518, 0.0005);
  CALL sp_assert_num('ASRock typical partial = 0.818 + 0.432',
      (SELECT p_typ_partial FROM v_board_power_model WHERE config_code='B860-ASR'), 1.250, 0.0005);
  CALL sp_assert_num('MSI typical partial = 1.5 + 0.432',
      (SELECT p_typ_partial FROM v_board_power_model WHERE config_code='B860-MSI'), 1.932, 0.0005);
  CALL sp_assert_num('k = 8*365*0.675*5/(1000*0.90) = 10.95',
      (SELECT k_kg_per_watt FROM v_k_factor), 10.95, 0.0005);
  CALL sp_assert_num('Table V S1 low = 0.625', (SELECT dp_low_w FROM v_lan_difference WHERE scenario='S1'), 0.625, 0.0005);
  CALL sp_assert_num('Table V S2 low = 0.800', (SELECT dp_low_w FROM v_lan_difference WHERE scenario='S2'), 0.800, 0.0005);
  CALL sp_assert_num('Table V S3 (A chip-level) low = 0.625', (SELECT dp_low_w FROM v_lan_difference WHERE scenario='S3'), 0.625, 0.0005);
  CALL sp_assert_num('Table V S3 (A chip-level) high = 2.625 = 2.1/0.80', (SELECT dp_high_w FROM v_lan_difference WHERE scenario='S3'), 2.625, 0.0005);
  CALL sp_assert_num('Table V S4 (A chip-level, B module) low = 0.800', (SELECT dp_low_w FROM v_lan_difference WHERE scenario='S4'), 0.800, 0.0005);
  CALL sp_assert_num('Table V S5 low = 0.475', (SELECT dp_low_w FROM v_lan_difference WHERE scenario='S5'), 0.475, 0.0005);
  CALL sp_assert_num('Table V S5 high = 1.89', (SELECT dp_high_w FROM v_lan_difference WHERE scenario='S5'), 1.890, 0.0005);
  CALL sp_assert_num('Table V S6 low = 0.325', (SELECT dp_low_w FROM v_lan_difference WHERE scenario='S6'), 0.325, 0.0005);
  CALL sp_assert_num('Table V S6 high = 1.68', (SELECT dp_high_w FROM v_lan_difference WHERE scenario='S6'), 1.680, 0.0005);
  CALL sp_assert_num('Union low = 0.325 W', (SELECT dp_low_w FROM v_lan_union), 0.325, 0.0005);
  CALL sp_assert_num('Union high = 2.625 W', (SELECT dp_high_w FROM v_lan_union), 2.625, 0.0005);
  CALL sp_assert_num('Union kg low = 3.6 (3.56)', (SELECT dm_low_kg_5y FROM v_lan_union), 3.56, 0.01);
  CALL sp_assert_num('Union kg high = 28.7 (28.74)', (SELECT dm_high_kg_5y FROM v_lan_union), 28.744, 0.01);

  -- B. missing stays unknown, never zero
  CALL sp_assert_true('typical total unknown (NULL) for every board',
      (SELECT COUNT(*) = 4 AND SUM(p_typ_total IS NULL) = 4 FROM v_board_power_model), 'eq (3)');
  CALL sp_assert_true('high total unbounded (NULL) for every board',
      (SELECT COUNT(*) = 4 AND SUM(p_high_total IS NULL) = 4 FROM v_board_power_model), 'eq (4)');
  CALL sp_assert_true('coverage 8 of 21 typical, 11 of 21 maximum (Table IV)',
      (SELECT SUM(typ_cov)=8 AND SUM(max_cov)=11 AND SUM(parts)=21 FROM v_board_power_model), 'Table IV totals');
  CALL sp_assert_true('no power_values row holds a zero stand-in for a missing value',
      (SELECT COUNT(*) = 0 FROM power_values WHERE watts = 0), 'zero would hide unknowns');

  -- C. constraints reject bad input
  SET caught = 0;
  INSERT INTO power_values (model_id,state,watts,boundary,evidence_status,is_proxy,source_id)
    VALUES ((SELECT model_id FROM part_models WHERE model_name='Super I/O controller (model unknown)'),'typical',1,'chip','unverified',0,NULL);
  CALL sp_assert_true('value without a source is rejected', caught = 1, 'source_id NOT NULL');
  SET caught = 0;
  INSERT INTO power_values (model_id,state,watts,boundary,evidence_status,is_proxy,source_id)
    VALUES ((SELECT model_id FROM part_models WHERE model_name='Super I/O controller (model unknown)'),'typical',1,'design_reference','unverified',0,
            (SELECT source_id FROM data_sources WHERE source_code='INTEL_B860_SPEC'));
  CALL sp_assert_true('design reference stored as a typical value is rejected', caught = 1, 'ck_pv_design');
  SET caught = 0;
  INSERT INTO power_values (model_id,state,watts,boundary,evidence_status,is_proxy,source_id)
    VALUES ((SELECT model_id FROM part_models WHERE model_name='Super I/O controller (model unknown)'),'idle',-1,'chip','unverified',0,
            (SELECT source_id FROM data_sources WHERE source_code='INTEL_B860_SPEC'));
  CALL sp_assert_true('negative watts rejected', caught = 1, 'ck_pv_nonneg');
  SET caught = 0;
  INSERT INTO board_parts (config_id,function_code,model_id,ident_status)
    SELECT config_id,'LAN',(SELECT model_id FROM part_models LIMIT 1),'unknown' FROM hardware_configurations WHERE config_code='B860-MSI';
  CALL sp_assert_true('same function twice on one board rejected', caught = 1, 'uq_board_part');

  -- D. stored runs
  SELECT COUNT(*) INTO v_run1 FROM model_runs;
  CALL sp_store_model_run('test run A');
  SELECT MAX(run_id) INTO v_run1 FROM model_runs;
  CALL sp_assert_true('run stored with 4 result rows', (SELECT COUNT(*) = 4 FROM model_run_results WHERE run_id = v_run1), 'one row per board');
  CALL sp_assert_true('fresh run is current', (SELECT status = 'current' FROM v_model_run_status), 'no drift yet');
  CALL sp_assert_num('stored run reproduces ASRock high 11.957',
      (SELECT p_high_total_or_partial FROM (SELECT p_high_partial AS p_high_total_or_partial FROM v_model_latest WHERE config_code='B860-ASR') q), 11.957, 0.0005);
  SET caught = 0;
  UPDATE model_run_results SET p_low = 99 WHERE run_id = v_run1;
  CALL sp_assert_true('UPDATE of stored results is blocked (append-only)', caught = 1, 'trigger');
  SET caught = 0;
  UPDATE model_runs SET notes = 'x' WHERE run_id = v_run1;
  CALL sp_assert_true('UPDATE of a stored run is blocked', caught = 1, 'trigger');

  -- E. drift check: changing an input marks the latest run stale, reverting clears it
  SELECT watts INTO v_old FROM power_values WHERE model_id=(SELECT model_id FROM part_models WHERE model_name LIKE 'Realtek RTL8125BG%') AND state='max';
  UPDATE power_values SET watts = 0.6 WHERE model_id=(SELECT model_id FROM part_models WHERE model_name LIKE 'Realtek RTL8125BG%') AND state='max';
  CALL sp_assert_true('changing an input flags the latest run STALE', (SELECT status LIKE 'STALE%' FROM v_model_run_status), 'drift view');
  UPDATE power_values SET watts = v_old WHERE model_id=(SELECT model_id FROM part_models WHERE model_name LIKE 'Realtek RTL8125BG%') AND state='max';
  CALL sp_assert_true('reverting the input makes it current again', (SELECT status = 'current' FROM v_model_run_status), 'drift view');

  -- F. validation gate: a bad input must stop a run
  UPDATE power_values SET watts = 9 WHERE model_id=(SELECT model_id FROM part_models WHERE model_name LIKE 'Realtek RTL8126%') AND state='idle';
  SET caught = 0;
  CALL sp_store_model_run('should be refused');
  CALL sp_assert_true('idle above max: run refused by validation gate', caught = 1, 'v_model_checks');
  CALL sp_assert_true('refused run left nothing behind', (SELECT COUNT(*) = v_run1 FROM model_runs), 'no half-written run');
  UPDATE power_values SET watts = 1.5 WHERE model_id=(SELECT model_id FROM part_models WHERE model_name LIKE 'Realtek RTL8126%') AND state='idle';

  -- G. deleting a run removes its results
  DELETE FROM model_runs WHERE run_id = v_run1;
  CALL sp_assert_true('deleting a run removes its results', (SELECT COUNT(*) = 0 FROM model_run_results WHERE run_id = v_run1), 'ON DELETE CASCADE');

  -- H. the design-reference gate itself catches the old bug
  CALL sp_assert_true('v_model_checks is empty on clean data', (SELECT COUNT(*) = 0 FROM v_model_checks), 'no problems');
END //
DELIMITER ;

CALL sp_run_tests();
SELECT id, IF(ok,'PASS','FAIL') AS result, name, detail FROM test_results ORDER BY id;
SELECT SUM(ok) AS passed, SUM(NOT ok) AS failed, COUNT(*) AS total FROM test_results;

-- tests stored and deleted a run: reset numbering so the first real stored run is run 1
ALTER TABLE model_runs AUTO_INCREMENT = 1;

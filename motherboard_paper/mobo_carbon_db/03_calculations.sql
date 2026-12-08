-- =====================================================================
-- 03_calculations.sql — evidence helpers + calculation procedure
--
-- Formulas
--   Board embodied   (kg CO2e) = PCF manufacturing kg x board share %
--                    where manufacturing kg = stage kg, or total x stage share %
--   System embodied  (kg CO2e) = PCF manufacturing kg (reference only)
--   Operational      (kg CO2)  = annual kWh x years of use x grid factor (kg CO2/kWh)
--                    for scope = whole_system and scope = motherboard (C = E x CI)
-- Evidence of a result = the WEAKEST evidence of its inputs.
-- Missing inputs give value_state = 'unknown' (never 0).
-- =====================================================================
USE mobo_carbon;

DROP FUNCTION  IF EXISTS fn_evidence_rank;
DROP FUNCTION  IF EXISTS fn_weaker_evidence;
DROP PROCEDURE IF EXISTS sp_run_calculation;

DELIMITER //

CREATE FUNCTION fn_evidence_rank(e VARCHAR(40)) RETURNS TINYINT DETERMINISTIC
RETURN CASE e
    WHEN 'manufacturer_verified'        THEN 1
    WHEN 'third_party_corroborated'     THEN 2
    WHEN 'inferred_requires_validation' THEN 3
    WHEN 'unverified'                   THEN 4
    ELSE 0 END //

CREATE FUNCTION fn_weaker_evidence(a VARCHAR(40), b VARCHAR(40)) RETURNS VARCHAR(40) DETERMINISTIC
RETURN IF(fn_evidence_rank(a) >= fn_evidence_rank(b), a, b) //

CREATE PROCEDURE sp_run_calculation(
    IN p_grid_factor_code VARCHAR(40),
    IN p_years            DECIMAL(4,1),
    IN p_pcf_region       VARCHAR(40),
    IN p_notes            VARCHAR(500))
BEGIN
    DECLARE v_factor_id   INT UNSIGNED;
    DECLARE v_factor_val  DECIMAL(14,6);
    DECLARE v_factor_ev   VARCHAR(40);
    DECLARE v_factor_gas  VARCHAR(10);
    DECLARE v_run_id      INT UNSIGNED;

    SELECT factor_id, value, evidence_status, gas_scope
      INTO v_factor_id, v_factor_val, v_factor_ev, v_factor_gas
      FROM emission_factors
     WHERE factor_code = p_grid_factor_code AND factor_kind = 'grid_intensity'
       AND value_state = 'known';

    IF v_factor_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Grid factor not found or has no known value';
    END IF;

    INSERT INTO calculation_runs (grid_factor_id, years_of_use, pcf_region, notes)
    VALUES (v_factor_id, p_years, p_pcf_region, p_notes);
    SET v_run_id = LAST_INSERT_ID();

    -- PCF-derived quantities for the chosen region, one row per config
    DROP TEMPORARY TABLE IF EXISTS tmp_pcf;
    CREATE TEMPORARY TABLE tmp_pcf AS
    SELECT p.config_id, p.pcf_id, p.evidence_status AS pcf_ev, p.total_kg_co2e,
           COALESCE(sm.kg_co2e, p.total_kg_co2e * sm.share_pct / 100) AS manuf_kg,
           sm.kg_co2e  AS manuf_stage_kg,
           sm.share_pct AS manuf_share,
           bb.share_pct AS board_share,
           bb.part_label AS board_label,
           (SELECT SUM(share_pct) FROM pcf_manufacturing_breakdown x WHERE x.pcf_id = p.pcf_id) AS breakdown_sum,
           (SELECT SUM(share_pct) FROM pcf_stages y WHERE y.pcf_id = p.pcf_id AND y.share_pct IS NOT NULL) AS stage_share_sum
      FROM product_carbon_footprints p
      LEFT JOIN pcf_stages sm ON sm.pcf_id = p.pcf_id AND sm.stage = 'manufacturing'
      LEFT JOIN pcf_manufacturing_breakdown bb
             ON bb.pcf_id = p.pcf_id
            AND bb.category_id = (SELECT category_id FROM component_categories WHERE code = 'MOTHERBOARD')
     WHERE p.region_of_use = p_pcf_region;

    -- 1. Board embodied (derived from PCF share)
    INSERT INTO emission_estimates
      (run_id, config_id, component_id, phase, scope, kg_value, gas_scope,
       value_state, evidence_status, factor_id, pcf_id, profile_id, method)
    SELECT v_run_id, h.config_id, h.motherboard_id, 'embodied', 'motherboard',
           IF(t.manuf_kg IS NOT NULL AND t.board_share IS NOT NULL,
              ROUND(t.manuf_kg * t.board_share / 100, 3), NULL),
           'CO2e',
           IF(t.manuf_kg IS NOT NULL AND t.board_share IS NOT NULL, 'known', 'unknown'),
           CASE
             WHEN t.manuf_kg IS NULL OR t.board_share IS NULL THEN 'unverified'
             WHEN t.breakdown_sum NOT BETWEEN 95 AND 105 OR t.stage_share_sum > 105 THEN 'unverified'
             ELSE fn_weaker_evidence(t.pcf_ev, 'inferred_requires_validation')
           END,
           NULL, t.pcf_id, NULL,
           CASE
             WHEN t.pcf_id IS NULL THEN CONCAT('No PCF for region ', p_pcf_region, ' — board embodied carbon unknown')
             WHEN t.board_share IS NULL THEN 'PCF has no mainboard share — board embodied carbon unknown'
             ELSE CONCAT('manufacturing ', ROUND(t.manuf_kg,2), ' kg CO2e',
                         IF(t.manuf_stage_kg IS NULL, CONCAT(' (= total ', t.total_kg_co2e, ' x ', t.manuf_share, '%)'), ''),
                         ' x board share ', t.board_share, '% ("', t.board_label, '")',
                         IF(t.breakdown_sum NOT BETWEEN 95 AND 105,
                            CONCAT(' — WARNING: breakdown sums to ', t.breakdown_sum, '%'), ''),
                         IF(t.stage_share_sum > 105,
                            CONCAT(' — WARNING: stage shares sum to ', t.stage_share_sum, '%'), ''))
           END
      FROM hardware_configurations h
      LEFT JOIN tmp_pcf t ON t.config_id = h.config_id
     WHERE h.in_comparison;

    -- 2. Whole-system embodied (reference only — never add to board figures)
    INSERT INTO emission_estimates
      (run_id, config_id, component_id, phase, scope, kg_value, gas_scope,
       value_state, evidence_status, factor_id, pcf_id, profile_id, method)
    SELECT v_run_id, h.config_id, NULL, 'embodied', 'whole_system',
           ROUND(t.manuf_kg, 3), 'CO2e',
           IF(t.manuf_kg IS NOT NULL, 'known', 'unknown'),
           CASE WHEN t.manuf_kg IS NULL THEN 'unverified'
                WHEN t.stage_share_sum > 105 THEN 'unverified'
                ELSE t.pcf_ev END,
           NULL, t.pcf_id, NULL,
           IF(t.manuf_kg IS NULL, CONCAT('No PCF manufacturing figure for region ', p_pcf_region),
              CONCAT('PCF manufacturing stage = ', ROUND(t.manuf_kg,2), ' kg CO2e (PCF configuration may differ from reference build)'))
      FROM hardware_configurations h
      LEFT JOIN tmp_pcf t ON t.config_id = h.config_id
     WHERE h.in_comparison;

    -- 3 & 4. Operational: C = E x CI, for whole system and motherboard only
    INSERT INTO emission_estimates
      (run_id, config_id, component_id, phase, scope, kg_value, gas_scope,
       value_state, evidence_status, factor_id, pcf_id, profile_id, method)
    SELECT v_run_id, h.config_id,
           IF(e.scope = 'motherboard_only', h.motherboard_id, NULL),
           'operational',
           IF(e.scope = 'motherboard_only', 'motherboard', 'whole_system'),
           IF(e.value_state = 'known', ROUND(e.annual_kwh * p_years * v_factor_val, 3), NULL),
           v_factor_gas,
           IF(e.value_state = 'known', 'known', 'unknown'),
           IF(e.value_state = 'known',
              fn_weaker_evidence(fn_weaker_evidence(e.evidence_status, v_factor_ev),
                                 IF(e.tested_config_match = 'matches', 'manufacturer_verified', 'inferred_requires_validation')),
              'unverified'),
           v_factor_id, NULL, e.profile_id,
           IF(e.value_state = 'known',
              CONCAT(e.annual_kwh, ' kWh/yr x ', p_years, ' yr x ', ROUND(v_factor_val,3), ' kg ', v_factor_gas,
                     '/kWh (', p_grid_factor_code, '); energy basis: ', e.basis,
                     IF(e.tested_config_match <> 'matches', CONCAT(', tested config ', e.tested_config_match), '')),
              CONCAT('Annual energy (', e.scope, ') unknown — no value used'))
      FROM hardware_configurations h
      JOIN energy_profiles e ON e.config_id = h.config_id
     WHERE h.in_comparison
       -- one profile per scope: prefer measured > energy_star_tec > pcf_use_assumption > estimated
       AND e.profile_id = (
            SELECT e2.profile_id FROM energy_profiles e2
             WHERE e2.config_id = e.config_id AND e2.scope = e.scope
             ORDER BY (e2.value_state = 'known') DESC,
                      FIELD(e2.basis, 'measured','energy_star_tec','pcf_use_assumption','estimated'),
                      e2.profile_id
             LIMIT 1);

    DROP TEMPORARY TABLE IF EXISTS tmp_pcf;
    SELECT v_run_id AS run_id;
END //

DELIMITER ;

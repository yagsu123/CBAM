-- =====================================================================
-- 04_comparison_views.sql — the comparison module and validation checks
-- =====================================================================
USE mobo_carbon;

-- Latest calculation run
CREATE OR REPLACE VIEW v_latest_run AS
SELECT r.*, f.factor_code, f.value AS grid_kg_per_kwh, f.gas_scope AS grid_gas_scope
  FROM calculation_runs r
  JOIN emission_factors f ON f.factor_id = r.grid_factor_id
 WHERE r.run_id = (SELECT MAX(run_id) FROM calculation_runs);

-- Side-by-side motherboard specifications
CREATE OR REPLACE VIEW v_board_specs AS
SELECT h.config_code, m.name AS manufacturer, h.system_model,
       mb.socket, COALESCE(mb.chipset, 'UNVERIFIED') AS chipset,
       mb.memory_type, mb.dimm_slots, mb.max_memory_gb, mb.m2_storage_slots,
       mb.pcie_max_gen, mb.vpro_support, h.chassis_type
  FROM hardware_configurations h
  JOIN manufacturers m ON m.manufacturer_id = h.system_manufacturer_id
  JOIN motherboards mb ON mb.component_id = h.motherboard_id
 WHERE h.in_comparison;

-- Every spec fact with its source (for citing in the paper)
CREATE OR REPLACE VIEW v_spec_provenance AS
SELECT c.model_name, cat.code AS category, s.spec_key,
       COALESCE(CAST(s.value_num AS CHAR), s.value_text) AS value, s.unit,
       s.value_state, s.evidence_status,
       ds.publisher, ds.source_type, ds.title AS source_title, ds.url, ds.accessed_on, s.notes
  FROM component_specs s
  JOIN components c            ON c.component_id = s.component_id
  JOIN component_categories cat ON cat.category_id = c.category_id
  LEFT JOIN data_sources ds    ON ds.source_id = s.source_id;

-- Bill of materials per build
CREATE OR REPLACE VIEW v_bill_of_materials AS
SELECT h.config_code, cat.code AS category, c.model_name, cc.quantity,
       cc.inclusion, cc.in_system_boundary, cc.notes
  FROM configuration_components cc
  JOIN hardware_configurations h ON h.config_id = cc.config_id
  JOIN components c              ON c.component_id = cc.component_id
  JOIN component_categories cat  ON cat.category_id = c.category_id;

-- THE COMPARISON: one row per configuration for the latest run
CREATE OR REPLACE VIEW v_comparison AS
SELECT h.config_code,
       m.name AS manufacturer,
       MAX(CASE WHEN e.phase='embodied'    AND e.scope='motherboard'  THEN e.kg_value END)        AS board_embodied_kg_co2e,
       MAX(CASE WHEN e.phase='embodied'    AND e.scope='motherboard'  THEN e.evidence_status END) AS board_embodied_evidence,
       MAX(CASE WHEN e.phase='operational' AND e.scope='motherboard'  THEN e.kg_value END)        AS board_operational_kg_co2,
       MAX(CASE WHEN e.phase='operational' AND e.scope='motherboard'  THEN e.value_state END)     AS board_operational_state,
       MAX(CASE WHEN e.phase='embodied'    AND e.scope='whole_system' THEN e.kg_value END)        AS system_embodied_kg_co2e_ref,
       MAX(CASE WHEN e.phase='operational' AND e.scope='whole_system' THEN e.kg_value END)        AS system_operational_kg_co2,
       MAX(CASE WHEN e.phase='operational' AND e.scope='whole_system' THEN e.evidence_status END) AS system_operational_evidence,
       SUM(e.value_state = 'known')   AS results_known,
       SUM(e.value_state = 'unknown') AS results_unknown
  FROM hardware_configurations h
  JOIN manufacturers m        ON m.manufacturer_id = h.system_manufacturer_id
  JOIN emission_estimates e   ON e.config_id = h.config_id
  JOIN v_latest_run r         ON r.run_id = e.run_id
 GROUP BY h.config_code, m.name;

-- Full audit trail of every result in the latest run
CREATE OR REPLACE VIEW v_estimate_audit AS
SELECT h.config_code, e.phase, e.scope, e.kg_value, e.gas_scope,
       e.value_state, e.evidence_status, e.method
  FROM emission_estimates e
  JOIN hardware_configurations h ON h.config_id = e.config_id
  JOIN v_latest_run r            ON r.run_id = e.run_id;

-- Can each result be compared fairly across the four builds?
CREATE OR REPLACE VIEW v_comparison_readiness AS
SELECT e.phase, e.scope,
       COUNT(*)                                   AS configs,
       SUM(e.value_state = 'known')               AS known,
       SUM(e.evidence_status IN ('manufacturer_verified','third_party_corroborated')
           AND e.value_state = 'known')           AS known_and_corroborated,
       IF(SUM(e.value_state = 'known') = COUNT(*)
          AND SUM(e.evidence_status IN ('unverified')) = 0,
          'READY', 'NOT READY') AS status
  FROM emission_estimates e
  JOIN v_latest_run r ON r.run_id = e.run_id
 GROUP BY e.phase, e.scope;

-- ---------------------------------------------------------------------
-- VALIDATION CHECKS (each should return 0 rows when data is clean)
-- ---------------------------------------------------------------------

-- Motherboard columns filled without a matching sourced spec fact
CREATE OR REPLACE VIEW v_check_board_fields_without_source AS
SELECT mb.component_id, f.field
  FROM motherboards mb
  CROSS JOIN (SELECT 'chipset' field UNION ALL SELECT 'socket' UNION ALL SELECT 'memory_type'
              UNION ALL SELECT 'dimm_slots' UNION ALL SELECT 'max_memory_gb'
              UNION ALL SELECT 'm2_storage_slots' UNION ALL SELECT 'pcie_max_gen'
              UNION ALL SELECT 'vpro_support' UNION ALL SELECT 'form_factor') f
 WHERE CASE f.field
         WHEN 'chipset' THEN mb.chipset IS NOT NULL
         WHEN 'socket' THEN mb.socket IS NOT NULL
         WHEN 'memory_type' THEN mb.memory_type IS NOT NULL
         WHEN 'dimm_slots' THEN mb.dimm_slots IS NOT NULL
         WHEN 'max_memory_gb' THEN mb.max_memory_gb IS NOT NULL
         WHEN 'm2_storage_slots' THEN mb.m2_storage_slots IS NOT NULL
         WHEN 'pcie_max_gen' THEN mb.pcie_max_gen IS NOT NULL
         WHEN 'vpro_support' THEN mb.vpro_support <> 'unknown'
         WHEN 'form_factor' THEN mb.form_factor IS NOT NULL
       END
   AND NOT EXISTS (SELECT 1 FROM component_specs s
                    WHERE s.component_id = mb.component_id AND s.spec_key = f.field
                      AND s.value_state = 'known' AND s.source_id IS NOT NULL);

-- Configurations with more or fewer than one motherboard / CPU in the boundary
CREATE OR REPLACE VIEW v_check_bom_shape AS
SELECT h.config_code, cat.code, SUM(cc.quantity) AS qty
  FROM hardware_configurations h
  JOIN configuration_components cc ON cc.config_id = h.config_id AND cc.in_system_boundary
  JOIN components c ON c.component_id = cc.component_id
  JOIN component_categories cat ON cat.category_id = c.category_id
 WHERE cat.code IN ('MOTHERBOARD','CPU')
 GROUP BY h.config_code, cat.code
HAVING SUM(cc.quantity) <> 1;

-- Motherboard referenced by a configuration but not part of its BOM
CREATE OR REPLACE VIEW v_check_anchor_in_bom AS
SELECT h.config_code
  FROM hardware_configurations h
 WHERE NOT EXISTS (SELECT 1 FROM configuration_components cc
                    WHERE cc.config_id = h.config_id AND cc.component_id = h.motherboard_id);

-- Open data gaps, blocking ones first
CREATE OR REPLACE VIEW v_open_gaps AS
SELECT gap_id, entity_table, field_name, blocks_comparison, evidence_needed
  FROM data_gaps WHERE status = 'open'
 ORDER BY blocks_comparison DESC, gap_id;

-- Evidence quality profile per configuration (all spec facts of its BOM)
CREATE OR REPLACE VIEW v_evidence_profile AS
SELECT h.config_code,
       SUM(s.evidence_status = 'manufacturer_verified')        AS manufacturer_verified,
       SUM(s.evidence_status = 'third_party_corroborated')     AS third_party_corroborated,
       SUM(s.evidence_status = 'inferred_requires_validation') AS inferred,
       SUM(s.evidence_status = 'unverified')                   AS unverified
  FROM hardware_configurations h
  JOIN configuration_components cc ON cc.config_id = h.config_id
  JOIN component_specs s ON s.component_id = cc.component_id
 GROUP BY h.config_code;

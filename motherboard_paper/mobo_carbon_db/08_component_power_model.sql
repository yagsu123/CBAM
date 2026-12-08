-- =====================================================================
-- 08_component_power_model.sql
-- The paper's board-power model (Sections III-C to III-F) in SQL.
--   (2) P_L  = sum q*idle                       missing -> 0   (partial lower bound)
--   (3) P_B  = sum q*typ / eta_reg^beta         unknown if any part missing
--   (4) P_H  = sum q*max / eta_reg^beta         unbounded if any part missing
--   RULE (Sec. III-E): a DESIGN REFERENCE enters the high sum UNSCALED.
--   BUG FIXED: the earlier stored run divided the 6 W PCH design reference by 0.80.
-- Run after 01-07. MariaDB 10.5+ / MySQL 8.0.16+.
-- =====================================================================
USE mobo_carbon;

-- ---------------------------------------------------------------------
-- 1. SOURCES used by the paper's Table II (accessed dates as in the paper's references)
--    URL-NOT-RECORDED = the paper's reference gives no URL: a data gap, not a fact.
-- ---------------------------------------------------------------------
INSERT INTO data_sources (source_code, title, publisher, host, source_type, url, publication_date, accessed_on, notes) VALUES
('INTEL_B860_SPEC','Intel B860 chipset product specifications ("Chipset Base Power" 6 W)','Intel',NULL,'manufacturer_webpage',
 'https://www.intel.com/content/www/us/en/products/sku/241152/intel-b860-chipset/specifications.html',NULL,'2025-11-04','Paper ref [31]. Intel gives no definition of "Chipset Base Power": stored as DESIGN REFERENCE, not a maximum.'),
('BREJCHA_RTL8126','Full 5 Gigabit Ethernet on Raspberry Pi 5 with Iocrest Realtek RTL8126 adapter','J. Brejcha (blog)',NULL,'third_party_article',
 'https://www.jiribrejcha.net/2024/06/full-5-gigabit-ethernet-on-raspberry-pi-5-with-iocrest-realtek-rtl8126-adapter/','2024-06-14','2025-11-17','Paper ref [32]. 1.5 W idle / 2.1 W iperf3; M.2 module on a Raspberry Pi 5; instrument and measurement point not reported.'),
('LIU_CHOI_2023','A first look at Wi-Fi 6 in action: throughput, latency, energy efficiency, and security','R. Liu, N. Choi (Proc. ACM Meas. Anal. Comput. Syst. 7(1))',NULL,'peer_reviewed',
 'URL-NOT-RECORDED','2023-01-01','2025-11-04','Paper ref [17]. 0.818 W idle-listen for the Intel AX210; proxy for Wi-Fi 6E modules.'),
('ADLINK_AX210','EWK-M2-AX210 series datasheet (Intel Wireless-AX210 module)','ADLINK Technology',NULL,'manufacturer_document',
 'URL-NOT-RECORDED','2023-05-11','2025-11-04','Paper ref [33]. 3.3 V x 1.54 A = 5.082 W peak; module-level.'),
('REALTEK_ALC887_DS','ALC887 7.1+2 channel HD audio codec datasheet rev. 1.0, Table 84','Realtek Semiconductor',NULL,'manufacturer_document',
 'URL-NOT-RECORDED','2008-01-01','2025-11-04','Paper ref [34]. 0.432 W typical, 0.018 W power-down. Predecessor of ALC897: family transfer is an assumption.'),
('REALTEK_8125BG_CLAIM','Realtek RTL8125BG vendor claim "less than 0.7 W" (seen only in a search snippet)','Realtek Semiconductor',NULL,'third_party_article',
 'URL-NOT-RECORDED',NULL,'2025-11-04','Operating state not stated; level 4. Stored as a maximum only while the claim is unverified.');

INSERT INTO data_gaps (entity_table, entity_id, field_name, blocks_comparison, evidence_needed, raised_on) VALUES
 ('data_sources',NULL,'url of 4 sources (Liu, ADLINK, ALC887, 8125BG)',FALSE,'Record the exact URL or DOI and re-read each value at the original publisher','2026-12-03'),
 ('board_parts',NULL,'power: Super I/O, RGB, Wi-Fi 7 module',FALSE,'No public power figure found; values stay UNKNOWN (never 0)','2026-12-03'),
 ('board_parts',NULL,'regulator_fed (codec, RTL8126)',FALSE,'Author decision: Table II marks the codec "chip" boundary and Sec. III-E divides chip values by eta_reg, but the published 1.25 W / 1.93 W typical sums leave the codec unscaled. See README.','2026-12-03');

-- ---------------------------------------------------------------------
-- 2. MODEL PARAMETERS (assumptions, level 4)
-- ---------------------------------------------------------------------
CREATE TABLE model_params (
    param_code VARCHAR(30) PRIMARY KEY,
    value      DECIMAL(12,6) NOT NULL,
    note       VARCHAR(300) NOT NULL
) ENGINE=InnoDB;
INSERT INTO model_params VALUES
 ('ETA_REG_TYP',0.85,'Board regulator efficiency used in eq. (3). Engineering assumption, evidence level 4'),
 ('ETA_REG_MAX',0.80,'Board regulator efficiency used in eq. (4). Engineering assumption, evidence level 4'),
 ('USE_H_PER_DAY',8,'Base usage, hours per day'),
 ('USE_DAYS',365,'Days per year'),
 ('USE_YEARS',5,'Assessment period N');

DROP FUNCTION IF EXISTS fn_param;
DELIMITER //
CREATE FUNCTION fn_param(p VARCHAR(30)) RETURNS DECIMAL(12,6) READS SQL DATA
BEGIN
  DECLARE v DECIMAL(12,6);
  SELECT value INTO v FROM model_params WHERE param_code = p;
  RETURN v;
END //
DELIMITER ;

-- ---------------------------------------------------------------------
-- 3. PART MODELS, BOARD PARTS, POWER VALUES
-- ---------------------------------------------------------------------
CREATE TABLE part_models (
    model_id   INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    model_name VARCHAR(120) NOT NULL,
    CONSTRAINT uq_part_model UNIQUE (model_name)
) ENGINE=InnoDB;

CREATE TABLE board_parts (
    part_id         INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    config_id       INT UNSIGNED NOT NULL,
    function_code   ENUM('PCH','LAN','WIFI','CODEC','SUPERIO','RGB') NOT NULL,
    model_id        INT UNSIGNED NOT NULL,
    quantity        TINYINT UNSIGNED NOT NULL DEFAULT 1,
    ident_status    ENUM('confirmed','inferred','unknown') NOT NULL,   -- Table I
    regulator_fed   TINYINT(1) NOT NULL DEFAULT 0,                     -- beta_i in eqs (3)-(4)
    note            VARCHAR(300) NULL,
    CONSTRAINT uq_board_part UNIQUE (config_id, function_code),        -- a function counts once
    CONSTRAINT fk_bp_cfg   FOREIGN KEY (config_id) REFERENCES hardware_configurations(config_id) ON DELETE CASCADE,
    CONSTRAINT fk_bp_model FOREIGN KEY (model_id)  REFERENCES part_models(model_id),
    CONSTRAINT ck_bp_q CHECK (quantity > 0),
    CONSTRAINT ck_bp_beta CHECK (regulator_fed IN (0,1))
) ENGINE=InnoDB;

CREATE TABLE power_values (
    value_id        INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    model_id        INT UNSIGNED NOT NULL,
    state           ENUM('idle','typical','max') NOT NULL,
    watts           DECIMAL(8,3) NOT NULL,          -- a missing value is simply NO ROW (unknown), never 0
    boundary        ENUM('chip','module','board_input','unstated','design_reference') NOT NULL,
    evidence_status ENUM('manufacturer_verified','third_party_corroborated','inferred_requires_validation','unverified') NOT NULL,
    is_proxy        TINYINT(1) NOT NULL DEFAULT 0,
    source_id       INT UNSIGNED NOT NULL,
    note            VARCHAR(300) NULL,
    CONSTRAINT uq_power_value UNIQUE (model_id, state),
    CONSTRAINT fk_pv_model  FOREIGN KEY (model_id)  REFERENCES part_models(model_id),
    CONSTRAINT fk_pv_source FOREIGN KEY (source_id) REFERENCES data_sources(source_id),
    CONSTRAINT ck_pv_nonneg CHECK (watts >= 0),
    -- a design reference is never a typical or idle value (Sec. III-C)
    CONSTRAINT ck_pv_design CHECK (boundary <> 'design_reference' OR state = 'max')
) ENGINE=InnoDB;

-- Models (Table II)
INSERT INTO part_models (model_name) VALUES
 ('Intel B860 PCH'),('Realtek RTL8125BG 2.5GbE'),('Realtek RTL8126 5GbE'),
 ('Wi-Fi 6E module (Intel AX210 as proxy)'),('Wi-Fi 7 module (model unknown)'),
 ('Realtek ALC897 audio codec (ALC887 datasheet as proxy)'),('Super I/O controller (model unknown)'),
 ('RGB lighting controller (model unknown)');
SET @m_pch=(SELECT model_id FROM part_models WHERE model_name='Intel B860 PCH');
SET @m_8125=(SELECT model_id FROM part_models WHERE model_name LIKE 'Realtek RTL8125BG%');
SET @m_8126=(SELECT model_id FROM part_models WHERE model_name LIKE 'Realtek RTL8126%');
SET @m_wf6=(SELECT model_id FROM part_models WHERE model_name LIKE 'Wi-Fi 6E%');
SET @m_wf7=(SELECT model_id FROM part_models WHERE model_name LIKE 'Wi-Fi 7%');
SET @m_cdc=(SELECT model_id FROM part_models WHERE model_name LIKE 'Realtek ALC897%');
SET @m_sio=(SELECT model_id FROM part_models WHERE model_name LIKE 'Super I/O%');
SET @m_rgb=(SELECT model_id FROM part_models WHERE model_name LIKE 'RGB%');
SET @s_intel=(SELECT source_id FROM data_sources WHERE source_code='INTEL_B860_SPEC');
SET @s_brej=(SELECT source_id FROM data_sources WHERE source_code='BREJCHA_RTL8126');
SET @s_liu=(SELECT source_id FROM data_sources WHERE source_code='LIU_CHOI_2023');
SET @s_adl=(SELECT source_id FROM data_sources WHERE source_code='ADLINK_AX210');
SET @s_alc=(SELECT source_id FROM data_sources WHERE source_code='REALTEK_ALC887_DS');
SET @s_8125=(SELECT source_id FROM data_sources WHERE source_code='REALTEK_8125BG_CLAIM');

INSERT INTO power_values (model_id,state,watts,boundary,evidence_status,is_proxy,source_id,note) VALUES
 (@m_pch,'max',6.000,'design_reference','manufacturer_verified',0,@s_intel,'Intel "Chipset Base Power", undefined term: design reference, NOT a maximum, never scaled'),
 (@m_8125,'max',0.700,'chip','unverified',0,@s_8125,'Vendor claim "<0.7 W", state unstated; treated as a maximum only conditionally'),
 (@m_8126,'idle',1.500,'unstated','third_party_corroborated',0,@s_brej,'Idle reading on an M.2 module in a Raspberry Pi 5 at 5 GbE'),
 (@m_8126,'typical',1.500,'unstated','inferred_requires_validation',1,@s_brej,'Labelled proxy: idle reading reused as typical'),
 (@m_8126,'max',2.100,'unstated','third_party_corroborated',0,@s_brej,'iperf3 load'),
 (@m_wf6,'typical',0.818,'module','inferred_requires_validation',1,@s_liu,'Labelled proxy: AX210 idle-listen'),
 (@m_wf6,'max',5.082,'module','inferred_requires_validation',1,@s_adl,'Labelled proxy: 3.3 V x 1.54 A peak of the AX210 module'),
 (@m_cdc,'idle',0.018,'chip','inferred_requires_validation',1,@s_alc,'Labelled proxy: ALC887 power-down'),
 (@m_cdc,'typical',0.432,'chip','inferred_requires_validation',1,@s_alc,'Labelled proxy: ALC887 typical');

-- Boards (Table I). regulator_fed = 1 only for the RTL8125BG chip-level value.
INSERT INTO board_parts (config_id,function_code,model_id,ident_status,regulator_fed,note)
SELECT h.config_id, x.fn, x.mid, x.ident, x.beta, x.note
  FROM hardware_configurations h
  JOIN (
    SELECT 'B860-ASR' b,'PCH' fn,@m_pch mid,'confirmed' ident,0 beta,NULL note UNION ALL
    SELECT 'B860-ASR','LAN',@m_8125,'confirmed',1,'RTL8125BG named in ASRock manual' UNION ALL
    SELECT 'B860-ASR','WIFI',@m_wf6,'unknown',0,'Wi-Fi 6E; maker names no module' UNION ALL
    SELECT 'B860-ASR','CODEC',@m_cdc,'confirmed',0,'ALC897 named in ASRock manual; beta=0 matches published sums (see data_gaps)' UNION ALL
    SELECT 'B860-ASR','SUPERIO',@m_sio,'unknown',0,NULL UNION ALL
    SELECT 'B860-ASUS','PCH',@m_pch,'confirmed',0,NULL UNION ALL
    SELECT 'B860-ASUS','LAN',@m_8125,'inferred',1,'"Realtek 2.5Gb LAN": chip inferred from sibling boards' UNION ALL
    SELECT 'B860-ASUS','WIFI',@m_wf6,'unknown',0,NULL UNION ALL
    SELECT 'B860-ASUS','CODEC',@m_cdc,'inferred',0,'"Realtek 7.1 codec": ALC897 inferred' UNION ALL
    SELECT 'B860-ASUS','SUPERIO',@m_sio,'unknown',0,NULL UNION ALL
    SELECT 'B860-ASUS','RGB',@m_rgb,'unknown',0,'RGB header/controller; model unknown' UNION ALL
    SELECT 'B860-GB','PCH',@m_pch,'confirmed',0,NULL UNION ALL
    SELECT 'B860-GB','LAN',@m_8125,'inferred',1,'"Realtek 2.5GbE": chip inferred' UNION ALL
    SELECT 'B860-GB','WIFI',@m_wf6,'confirmed',0,'Intel AX211 (PCB rev. 1.0); AX210 value used as proxy' UNION ALL
    SELECT 'B860-GB','CODEC',@m_cdc,'inferred',0,'"Realtek audio codec": inferred' UNION ALL
    SELECT 'B860-GB','SUPERIO',@m_sio,'unknown',0,NULL UNION ALL
    SELECT 'B860-MSI','PCH',@m_pch,'confirmed',0,NULL UNION ALL
    SELECT 'B860-MSI','LAN',@m_8126,'confirmed',0,'RTL8126 named in MSI datasheet; unstated boundary treated as module-level (S1)' UNION ALL
    SELECT 'B860-MSI','WIFI',@m_wf7,'unknown',0,'Wi-Fi 7 module; no public power' UNION ALL
    SELECT 'B860-MSI','CODEC',@m_cdc,'inferred',0,NULL UNION ALL
    SELECT 'B860-MSI','SUPERIO',@m_sio,'unknown',0,NULL
  ) x ON x.b = h.config_code;

-- ---------------------------------------------------------------------
-- 4. PART-LEVEL AND BOARD-LEVEL VIEWS
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_part_values AS
SELECT bp.config_id, h.config_code, bp.part_id, bp.function_code, m.model_name, bp.quantity, bp.ident_status,
       bp.regulator_fed AS beta,
       MAX(CASE WHEN pv.state='idle'    THEN pv.watts END) AS idle_w,
       MAX(CASE WHEN pv.state='typical' THEN pv.watts END) AS typ_w,
       MAX(CASE WHEN pv.state='max'     THEN pv.watts END) AS max_w,
       MAX(CASE WHEN pv.state='max'     THEN pv.boundary END) AS max_boundary,
       -- typical: chip-level value fed by a board regulator is divided by eta_reg
       MAX(CASE WHEN pv.state='typical' THEN pv.watts / POW(fn_param('ETA_REG_TYP'), bp.regulator_fed) END) AS typ_board_w,
       -- high: a DESIGN REFERENCE is NEVER scaled (Sec. III-E); other values by beta
       MAX(CASE WHEN pv.state='max' THEN pv.watts /
                 POW(fn_param('ETA_REG_MAX'), IF(pv.boundary='design_reference', 0, bp.regulator_fed)) END) AS max_board_w,
       MAX(fn_evidence_rank(pv.evidence_status)) AS worst_evidence_rank
  FROM board_parts bp
  JOIN hardware_configurations h ON h.config_id = bp.config_id
  JOIN part_models m ON m.model_id = bp.model_id
  LEFT JOIN power_values pv ON pv.model_id = bp.model_id
 GROUP BY bp.config_id, h.config_code, bp.part_id, bp.function_code, m.model_name, bp.quantity, bp.ident_status, bp.regulator_fed;

CREATE OR REPLACE VIEW v_board_power_model AS
SELECT config_id, config_code,
       COUNT(*)                                   AS parts,
       SUM(idle_w IS NOT NULL)                    AS idle_cov,
       SUM(typ_w  IS NOT NULL)                    AS typ_cov,
       SUM(max_w  IS NOT NULL)                    AS max_cov,
       SUM(quantity * COALESCE(idle_w, 0))        AS p_low,                -- eq (2): missing -> 0
       SUM(quantity * COALESCE(typ_board_w, 0))   AS p_typ_partial,
       SUM(quantity * COALESCE(max_board_w, 0))   AS p_high_partial,
       IF(SUM(typ_w IS NULL) = 0, SUM(quantity * typ_board_w), NULL) AS p_typ_total,   -- eq (3): unknown
       IF(SUM(max_w IS NULL) = 0, SUM(quantity * max_board_w), NULL) AS p_high_total,  -- eq (4): unbounded
       MAX(max_boundary = 'design_reference')     AS high_includes_design_reference,
       fn_rank_to_evidence(MAX(worst_evidence_rank)) AS weakest_evidence
  FROM v_part_values
 GROUP BY config_id, config_code;

-- Rows that must be empty before a run may be stored
CREATE OR REPLACE VIEW v_model_checks AS
SELECT 'idle or typical above max of same model' AS problem, m.model_name
  FROM power_values lo JOIN power_values hi ON hi.model_id = lo.model_id AND hi.state = 'max'
  JOIN part_models m ON m.model_id = lo.model_id
 WHERE lo.state IN ('idle','typical') AND lo.watts > hi.watts
UNION ALL
SELECT 'design reference scaled by a regulator', model_name
  FROM v_part_values
 WHERE max_boundary = 'design_reference' AND ABS(max_board_w - max_w) > 0.0000001
UNION ALL
SELECT 'function counted twice on one board', CONCAT(config_id, ':', function_code)
  FROM board_parts GROUP BY config_id, function_code HAVING COUNT(*) > 1;

-- ---------------------------------------------------------------------
-- 5. STORED RUNS: append-only, drift-checked
-- ---------------------------------------------------------------------
CREATE TABLE model_runs (
    run_id        INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    created_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    input_fp      VARCHAR(64) NOT NULL,       -- fingerprint of all inputs at run time
    eta_reg_typ   DECIMAL(6,3) NOT NULL,
    eta_reg_max   DECIMAL(6,3) NOT NULL,
    notes         VARCHAR(300) NULL
) ENGINE=InnoDB;

CREATE TABLE model_run_results (
    run_id          INT UNSIGNED NOT NULL,
    config_id       INT UNSIGNED NOT NULL,
    parts           TINYINT UNSIGNED NOT NULL,
    typ_cov         TINYINT UNSIGNED NOT NULL,
    max_cov         TINYINT UNSIGNED NOT NULL,
    p_low           DECIMAL(10,4) NOT NULL,
    p_typ_partial   DECIMAL(10,4) NOT NULL,
    p_high_partial  DECIMAL(10,4) NOT NULL,
    p_typ_total     DECIMAL(10,4) NULL,       -- NULL = unknown
    p_high_total    DECIMAL(10,4) NULL,       -- NULL = unbounded
    weakest_evidence VARCHAR(40) NOT NULL,
    PRIMARY KEY (run_id, config_id),
    CONSTRAINT fk_mrr_run FOREIGN KEY (run_id) REFERENCES model_runs(run_id) ON DELETE CASCADE,
    CONSTRAINT fk_mrr_cfg FOREIGN KEY (config_id) REFERENCES hardware_configurations(config_id)
) ENGINE=InnoDB;

DROP TRIGGER IF EXISTS trg_mrr_no_update;
DROP TRIGGER IF EXISTS trg_mr_no_update;
DELIMITER //
CREATE TRIGGER trg_mrr_no_update BEFORE UPDATE ON model_run_results FOR EACH ROW
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'model_run_results is append-only' //
CREATE TRIGGER trg_mr_no_update BEFORE UPDATE ON model_runs FOR EACH ROW
  SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'model_runs is append-only' //
DELIMITER ;

-- Order-independent fingerprint of every input that feeds the model
CREATE OR REPLACE VIEW v_input_fingerprint AS
SELECT SHA2(CONCAT_WS('#',
   (SELECT COALESCE(SUM(CRC32(CONCAT_WS('|',model_id,state,watts,boundary,evidence_status,is_proxy,source_id))),0) FROM power_values),
   (SELECT COALESCE(SUM(CRC32(CONCAT_WS('|',config_id,function_code,model_id,quantity,regulator_fed,ident_status))),0) FROM board_parts),
   (SELECT COALESCE(SUM(CRC32(CONCAT_WS('|',param_code,value))),0) FROM model_params)), 256) AS fp;

DROP PROCEDURE IF EXISTS sp_store_model_run;
DELIMITER //
CREATE PROCEDURE sp_store_model_run(IN p_notes VARCHAR(300))
BEGIN
  DECLARE v_run INT UNSIGNED;
  IF EXISTS (SELECT 1 FROM v_model_checks) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Validation view v_model_checks is not empty: run refused';
  END IF;
  START TRANSACTION;
  INSERT INTO model_runs (input_fp, eta_reg_typ, eta_reg_max, notes)
    SELECT fp, fn_param('ETA_REG_TYP'), fn_param('ETA_REG_MAX'), p_notes FROM v_input_fingerprint;
  SET v_run = LAST_INSERT_ID();
  INSERT INTO model_run_results
    SELECT v_run, config_id, parts, typ_cov, max_cov, p_low, p_typ_partial, p_high_partial,
           p_typ_total, p_high_total, weakest_evidence
      FROM v_board_power_model;
  COMMIT;
  SELECT v_run AS stored_run_id;
END //
DELIMITER ;

CREATE OR REPLACE VIEW v_model_run_status AS
SELECT r.run_id, r.created_at, r.notes,
       IF(r.input_fp = f.fp, 'current', 'STALE: inputs changed since this run') AS status
  FROM model_runs r CROSS JOIN v_input_fingerprint f
 WHERE r.run_id = (SELECT MAX(run_id) FROM model_runs);

CREATE OR REPLACE VIEW v_model_latest AS
SELECT h.config_code, x.*
  FROM model_run_results x JOIN hardware_configurations h ON h.config_id = x.config_id
 WHERE x.run_id = (SELECT MAX(run_id) FROM model_runs);

-- ---------------------------------------------------------------------
-- 6. PER-WATT FACTOR k AND THE LAN DIFFERENCE (eq. 5, Table V)
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_k_factor AS
SELECT fn_param('USE_H_PER_DAY') * fn_param('USE_DAYS') * ef.value * fn_param('USE_YEARS')
       / (1000 * (pe.efficiency_pct / 100)) AS k_kg_per_watt,
       ef.value AS grid_kg_per_kwh, pe.efficiency_pct AS psu_eff_pct
  FROM emission_factors ef, psu_efficiency pe
 WHERE ef.factor_code = 'IN_CEA_WAEF_FY2526'
   AND pe.rating = 'GOLD' AND pe.voltage_class = '230V_EU_INTERNAL' AND pe.load_pct = 20;

CREATE TABLE lan_boundary_scenarios (
    scenario VARCHAR(4) PRIMARY KEY,
    a_idle_mult DECIMAL(6,3) NOT NULL,  -- multiplies the RTL8126 (A) idle value (low end; eq. 2 has no regulator term)
    a_max_mult  DECIMAL(6,3) NOT NULL,  -- multiplies the RTL8126 (A) max value (high end; 1.25 = divide by eta_reg 0.80)
    b_divisor DECIMAL(6,3) NOT NULL,    -- divides the RTL8125BG (B) value
    meaning  VARCHAR(200) NOT NULL
) ENGINE=InnoDB;
INSERT INTO lan_boundary_scenarios VALUES
 ('S1',1.00,1.00,0.80,'A module-level; B chip-level (divided by eta_reg 0.80)'),
 ('S2',1.00,1.00,1.00,'A module-level; B already includes its own regulator'),
 ('S3',1.00,1.25,0.80,'A chip-level (max divided by eta_reg 0.80); B chip-level (divided by 0.80)'),
 ('S4',1.00,1.25,1.00,'A chip-level (max divided by eta_reg 0.80); B module-level'),
 ('S5',0.90,0.90,0.80,'sensitivity: host-side 0.90 conversion loss stripped from A, nothing added back'),
 ('S6',0.80,0.80,0.80,'sensitivity: host-side 0.80 conversion loss stripped from A, nothing added back');

-- dP = [ A.idle*a_idle - B.max/b , A.max*a_max - 0 ]   (B has no known idle: its low end is 0)
CREATE OR REPLACE VIEW v_lan_difference AS
SELECT s.scenario, s.meaning,
       ROUND(a.idle_w * s.a_idle_mult - b.max_w / s.b_divisor, 4) AS dp_low_w,
       ROUND(a.max_w  * s.a_max_mult, 4)                          AS dp_high_w,
       ROUND((a.idle_w * s.a_idle_mult - b.max_w / s.b_divisor) * k.k_kg_per_watt, 2) AS dm_low_kg_5y,
       ROUND(a.max_w * s.a_max_mult * k.k_kg_per_watt, 2)         AS dm_high_kg_5y
  FROM lan_boundary_scenarios s
  CROSS JOIN v_k_factor k
  JOIN (SELECT idle_w, max_w FROM v_part_values WHERE config_code='B860-MSI' AND function_code='LAN') a
  JOIN (SELECT max_w FROM v_part_values WHERE config_code='B860-ASR' AND function_code='LAN') b;

CREATE OR REPLACE VIEW v_lan_union AS
SELECT MIN(dp_low_w) AS dp_low_w, MAX(dp_high_w) AS dp_high_w,
       MIN(dm_low_kg_5y) AS dm_low_kg_5y, MAX(dm_high_kg_5y) AS dm_high_kg_5y,
       IF(MIN(dp_low_w) > 0, 'rankable under every boundary (conditional on <0.7 W being a maximum)', 'not rankable') AS ranking,
       'S7: if <0.7 W is a typical value, B has no maximum and the low end is unbounded: not rankable' AS s5
  FROM v_lan_difference;

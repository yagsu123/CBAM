-- =====================================================================
-- 06_psu_usage_carbon_cost.sql
-- Adds: verified grid factors (CEA v22.0), 80 PLUS PSU efficiency,
--       usage profiles, board power measurements (empty until measured),
--       carbon price scenarios, the four retail B860 builds, and
--       sp_run_cost (energy -> PSU loss -> CO2 -> future carbon cost).
-- Run after 01-05. MySQL 8.0.16+ / MariaDB 10.5+.
--
-- Evidence rule for non-product data: 'manufacturer_verified' means the
-- value was read at the ORIGINAL publisher (CEA, CLEAResult, European
-- Commission). A missing value is 'unknown' (NULL), never 0.
-- =====================================================================
USE mobo_carbon;

-- ---------------------------------------------------------------------
-- 1. NEW SOURCES (all accessed 2026-11-02)
-- ---------------------------------------------------------------------
INSERT INTO data_sources (source_code, title, publisher, host, source_type, url, publication_date, accessed_on, notes) VALUES
('CEA_V22_PDF','CO2 Baseline Database for the Indian Power Sector, User Guide Version 22.0 (FY2025-26)','Central Electricity Authority, Govt. of India',NULL,'government_database',
 'https://cea.nic.in/api/cdm-report-version/view-pdf/en/82','2026-08-01','2026-11-02','Appendix C Table B p.28: weighted average, OM, BM, CM FY2021-22 to FY2025-26, adjusted for cross-border transfers. Publication month Aug 2026 (day not stated).'),
('CLEARESULT_80P','What do the different PSU ratings mean? (80 PLUS efficiency tables)','CLEAResult (80 PLUS program administrator)',NULL,'certification_database',
 'https://www.clearesult.com/80plus/80plus-psu-ratings-explained',NULL,'2026-11-02','115V internal and 230V EU internal non-redundant tables, 10/20/50/100% load. Values are MINIMUM requirements, not measured efficiency.'),
('WIKI_80P','80 Plus (Wikipedia)','Wikipedia contributors',NULL,'third_party_article',
 'https://en.wikipedia.org/wiki/80_Plus',NULL,'2026-11-02','Same tables as CLEAResult; used only as cross-check.'),
('EC_CBAM_PRICE','Price of CBAM certificates','European Commission, DG TAXUD',NULL,'government_database',
 'https://taxation-customs.ec.europa.eu/carbon-border-adjustment-mechanism/price-cbam-certificates_en',NULL,'2026-11-02','Volume-weighted average of EU ETS auction clearing prices; quarterly in 2026.'),
('CERC_CCC_2026','CERC (Terms and Conditions for Purchase and Sale of Carbon Credit Certificates) Regulations, 2026, No. RA-14026(13)/1/2024-CERC','Central Electricity Regulatory Commission','layspmwrahwdsssufvsf.supabase.co (third-party mirror)','government_database',
 'https://layspmwrahwdsssufvsf.supabase.co/storage/v1/object/public/tracker-pdfs/Central%20Electricity%20Regulatory%20Commission%20(Terms%20and%20Conditions%20for%20Purchase%20and%20Sale%20of%20Carbon%20Credit%20Certificates)%20Regulations,%202026.pdf','2026-02-27','2026-11-02','Floor and forbearance price to be approved by CERC on BEE proposal; no rupee values in the regulation. Re-download from cercind.gov.in.'),
('ICAP_INDIA','Indian Carbon Credit Trading Scheme (ETS factsheet)','International Carbon Action Partnership',NULL,'third_party_database',
 'https://icapcarbonaction.com/en/ets_system/125',NULL,'2026-11-02','Covered sectors, intensity targets; no price data; data current Feb 2026.'),
('CLIMDEC_CCTS','CBAM Has Three Prices, India''s CCTS None','Climate Decode',NULL,'third_party_article',
 'https://climate-decode.com/insights/india-ccts-series/cbam-q3-2026-certificate-price','2026-10-20','2026-11-02','States no CCC had traded by early Oct 2026 and floor/ceiling not set.'),
('CRBN_CCTS','India Carbon Credit Trading Opens: CCTS Guide','crbn.credit',NULL,'third_party_article',
 'https://crbn.credit/post/india-carbon-credit-certificate-trading-october-2026','2026-10-03','2026-11-02','Repeats unnamed analysis: Rs 400-900/t for first phase.'),
('RECLIM_CCC','India''s Carbon Credit Certificate Market: CCC trading and October opening price','Reclimatize',NULL,'third_party_article',
 'https://reclimatize.in/india-ccc-carbon-credit-market-iex-trading-price-formation/','2026-09-21','2026-11-02','Phase 1 Rs 400-900 (likely 400-600); Phase 2 Rs 800-2,000. Analyst estimates.'),
('SAUR_CCC','India''s Carbon Market Edges Toward Its First Trade','Saur Energy',NULL,'third_party_article',
 'https://www.saurenergy.com/solar-energy-news/indias-carbon-market-edges-toward-its-first-trade-12482615','2026-09-02','2026-11-02','Unattributed "early estimates" Rs 250-1,500/t.'),
('GMK_EUETS','European carbon prices rose to EUR 88/t in October','GMK Center',NULL,'third_party_article',
 'https://gmk.center/en/news/european-carbon-prices-rose-to-e88-t-in-october/','2026-10-12','2026-11-02','EUA Dec futures EUR 88.3/t (ICE data).'),
('IISD_HLCCP','Economists call for strong carbon price to deliver on Paris climate goals (High-Level Commission on Carbon Prices)','IISD SDG Knowledge Hub',NULL,'third_party_article',
 'https://sdg.iisd.org/news/economists-call-for-strong-carbon-price-to-deliver-on-paris-climate-goals-sdgs/','2017-05-29','2026-11-02','Quote: US$40-80 per tCO2e by 2020 and US$50-100 by 2030. Full report: https://scnat.ch/en/id/UCFxs'),
('ASUS_B860_TS','ASUS PRIME B860-PLUS WIFI - Tech Specs','ASUS',NULL,'manufacturer_webpage',
 'https://www.asus.com/cz/motherboards-components/motherboards/prime/prime-b860-plus-wifi/techspec/',NULL,'2026-11-02',NULL),
('MSI_B860_DS','MSI PRO B860-P WIFI datasheet','MSI',NULL,'manufacturer_document',
 'https://storage-asset.msi.com/datasheet/mb/my/PRO-B860-P-WIFI.pdf',NULL,'2026-11-02',NULL),
('GB_B860_SP','GIGABYTE B860 EAGLE WIFI6E - Specification','GIGABYTE',NULL,'manufacturer_webpage',
 'https://www.gigabyte.com/Motherboard/B860-EAGLE-WIFI6E/sp',NULL,'2026-11-02',NULL),
('ASR_B860_MAN','ASRock B860 Pro RS / B860 Pro RS WiFi User Manual','ASRock','media.ldlc.com (reseller-hosted copy)','manufacturer_document',
 'https://media.ldlc.com/bo/file/fiches/pdf/manuel/ASRock/asrock_b860_pro_rs_wifi_french_english.pdf',NULL,'2026-11-02','Re-download from asrock.com to remove reseller host.'),
('SAMSUNG_990EP','Samsung 990 EVO Plus 1TB specifications','Samsung',NULL,'manufacturer_webpage',
 'https://www.samsung.com/sg/memory-storage/nvme-ssd/990-evo-plus-1tb-mz-v9s1t0bw/',NULL,'2026-11-02',NULL),
('KINGSTON_KVR','Kingston KVR56U46BS8-16 datasheet','Kingston',NULL,'manufacturer_document',
 'https://www.kingston.com/datasheets/KVR56U46BS8-16.pdf',NULL,'2026-11-02','No power in watts published.');

-- ---------------------------------------------------------------------
-- 2. GRID FACTORS: verified at CEA v22.0, Appendix C Table B p.28
--    CORRECTION: FY2025-26 is 0.675, not 0.779 (earlier secondary source was wrong)
-- ---------------------------------------------------------------------
SET @src_cea = (SELECT source_id FROM data_sources WHERE source_code='CEA_V22_PDF');

UPDATE emission_factors SET value=0.675, evidence_status='manufacturer_verified', source_id=@src_cea,
       notes='CEA v22.0 Table B p.28 (adjusted for cross-border). CORRECTED from 0.779 given by a secondary source.'
 WHERE factor_code='IN_CEA_WAEF_FY2526';
UPDATE emission_factors SET evidence_status='manufacturer_verified', source_id=@src_cea,
       notes='CEA v22.0 Table B p.28 (adjusted for cross-border)'
 WHERE factor_code IN ('IN_CEA_WAEF_FY2425','IN_CEA_OM_FY2425');

INSERT INTO emission_factors (factor_code, factor_kind, value, unit, gas_scope, method, geography, reference_period, value_state, evidence_status, source_id, notes) VALUES
 ('IN_CEA_WAEF_FY2122','grid_intensity',0.711,'kg CO2/kWh','CO2','weighted_average','India (all-India grid)','FY2021-22','known','manufacturer_verified',@src_cea,'Table B p.28; Figure 3 p.15 shows 0.712 (unexplained difference)'),
 ('IN_CEA_WAEF_FY2223','grid_intensity',0.716,'kg CO2/kWh','CO2','weighted_average','India (all-India grid)','FY2022-23','known','manufacturer_verified',@src_cea,'Table B p.28'),
 ('IN_CEA_WAEF_FY2324','grid_intensity',0.727,'kg CO2/kWh','CO2','weighted_average','India (all-India grid)','FY2023-24','known','manufacturer_verified',@src_cea,'Table B p.28'),
 ('IN_CEA_BM_FY2425','grid_intensity',0.512,'kg CO2/kWh','CO2','build_margin','India (all-India grid)','FY2024-25','known','manufacturer_verified',@src_cea,'Table B p.28'),
 ('IN_CEA_CM_FY2425','grid_intensity',0.736,'kg CO2/kWh','CO2','combined_margin_50_50','India (all-India grid)','FY2024-25','known','manufacturer_verified',@src_cea,'Table B p.28'),
 ('IN_CEA_OM_FY2526','grid_intensity',0.963,'kg CO2/kWh','CO2','simple_operating_margin','India (all-India grid)','FY2025-26','known','manufacturer_verified',@src_cea,'Table B p.28; plants most likely to reduce output when consumption falls (p.7)'),
 ('IN_CEA_BM_FY2526','grid_intensity',0.446,'kg CO2/kWh','CO2','build_margin','India (all-India grid)','FY2025-26','known','manufacturer_verified',@src_cea,'Table B p.28'),
 ('IN_CEA_CM_FY2526','grid_intensity',0.705,'kg CO2/kWh','CO2','combined_margin_50_50','India (all-India grid)','FY2025-26','known','manufacturer_verified',@src_cea,'Table B p.28; 50:50 default weights (p.8)');

UPDATE data_gaps SET status='resolved', resolved_on='2026-11-02'
 WHERE entity_table='emission_factors' AND field_name='IN_CEA_WAEF_FY2425';

-- ---------------------------------------------------------------------
-- 3. PSU EFFICIENCY (80 PLUS minimum requirements)
-- ---------------------------------------------------------------------
CREATE TABLE psu_efficiency (
    psu_eff_id      INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    rating          ENUM('80PLUS','BRONZE','SILVER','GOLD','PLATINUM','TITANIUM','RUBY') NOT NULL,
    voltage_class   ENUM('115V_INTERNAL','230V_EU_INTERNAL') NOT NULL,
    load_pct        TINYINT UNSIGNED NOT NULL,
    efficiency_pct  DECIMAL(5,2) NULL,
    value_state     ENUM('known','zero','not_applicable','unknown') NOT NULL,
    evidence_status ENUM('manufacturer_verified','third_party_corroborated','inferred_requires_validation','unverified','not_applicable') NOT NULL,
    source_id       INT UNSIGNED NULL,
    notes           VARCHAR(300) NULL,
    CONSTRAINT uq_psu_eff UNIQUE (rating, voltage_class, load_pct),
    CONSTRAINT fk_psu_eff_src FOREIGN KEY (source_id) REFERENCES data_sources(source_id),
    CONSTRAINT ck_psu_eff_known CHECK (value_state <> 'known' OR (efficiency_pct IS NOT NULL AND source_id IS NOT NULL)),
    CONSTRAINT ck_psu_eff_unknown CHECK (value_state = 'known' OR efficiency_pct IS NULL),
    CONSTRAINT ck_psu_eff_range CHECK (efficiency_pct IS NULL OR (efficiency_pct > 0 AND efficiency_pct <= 100))
) ENGINE=InnoDB;

SET @src_80p = (SELECT source_id FROM data_sources WHERE source_code='CLEARESULT_80P');

-- helper: insert one row of four load points (NULL = no requirement at that load)
DROP PROCEDURE IF EXISTS sp_add_psu_row;
DELIMITER //
CREATE PROCEDURE sp_add_psu_row(IN p_rating VARCHAR(20), IN p_class VARCHAR(20),
                                IN e10 DECIMAL(5,2), IN e20 DECIMAL(5,2), IN e50 DECIMAL(5,2), IN e100 DECIMAL(5,2))
BEGIN
  INSERT INTO psu_efficiency (rating, voltage_class, load_pct, efficiency_pct, value_state, evidence_status, source_id, notes) VALUES
   (p_rating,p_class,10, e10, IF(e10 IS NULL,'unknown','known'), IF(e10 IS NULL,'not_applicable','manufacturer_verified'), IF(e10 IS NULL,NULL,@src_80p), IF(e10 IS NULL,'No 80 PLUS requirement at 10% load; real efficiency unknown',NULL)),
   (p_rating,p_class,20, e20, 'known','manufacturer_verified',@src_80p,NULL),
   (p_rating,p_class,50, e50, 'known','manufacturer_verified',@src_80p,NULL),
   (p_rating,p_class,100,e100,'known','manufacturer_verified',@src_80p,NULL);
END //
DELIMITER ;

CALL sp_add_psu_row('80PLUS',  '115V_INTERNAL',   NULL,80,80,80);
CALL sp_add_psu_row('BRONZE',  '115V_INTERNAL',   NULL,82,85,82);
CALL sp_add_psu_row('SILVER',  '115V_INTERNAL',   NULL,85,88,85);
CALL sp_add_psu_row('GOLD',    '115V_INTERNAL',   NULL,87,90,87);
CALL sp_add_psu_row('PLATINUM','115V_INTERNAL',   NULL,90,92,89);
CALL sp_add_psu_row('TITANIUM','115V_INTERNAL',   90,  92,94,90);
CALL sp_add_psu_row('RUBY',    '115V_INTERNAL',   91,  93,95,91);
CALL sp_add_psu_row('80PLUS',  '230V_EU_INTERNAL',NULL,82,85,82);
CALL sp_add_psu_row('BRONZE',  '230V_EU_INTERNAL',NULL,85,88,85);
CALL sp_add_psu_row('SILVER',  '230V_EU_INTERNAL',NULL,87,90,87);
CALL sp_add_psu_row('GOLD',    '230V_EU_INTERNAL',NULL,90,92,89);
CALL sp_add_psu_row('PLATINUM','230V_EU_INTERNAL',NULL,92,94,90);
CALL sp_add_psu_row('TITANIUM','230V_EU_INTERNAL',90,  93,95,91);
CALL sp_add_psu_row('RUBY',    '230V_EU_INTERNAL',91,  94,96,92);
DROP PROCEDURE sp_add_psu_row;

-- ---------------------------------------------------------------------
-- 4. USAGE PROFILES (assumptions - replace with your own)
-- ---------------------------------------------------------------------
CREATE TABLE usage_profiles (
    usage_profile_id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    profile_code     VARCHAR(40) NOT NULL,
    description      VARCHAR(300) NOT NULL,
    idle_h_per_day    DECIMAL(4,2) NOT NULL,
    typical_h_per_day DECIMAL(4,2) NOT NULL,
    load_h_per_day    DECIMAL(4,2) NOT NULL,
    days_per_year     SMALLINT UNSIGNED NOT NULL,
    evidence_status  ENUM('manufacturer_verified','third_party_corroborated','inferred_requires_validation','unverified','not_applicable') NOT NULL,
    source_id        INT UNSIGNED NULL,
    CONSTRAINT uq_usage_code UNIQUE (profile_code),
    CONSTRAINT fk_usage_src FOREIGN KEY (source_id) REFERENCES data_sources(source_id),
    CONSTRAINT ck_usage_hours CHECK (idle_h_per_day + typical_h_per_day + load_h_per_day <= 24),
    CONSTRAINT ck_usage_days CHECK (days_per_year BETWEEN 1 AND 366)
) ENGINE=InnoDB;

INSERT INTO usage_profiles (profile_code, description, idle_h_per_day, typical_h_per_day, load_h_per_day, days_per_year, evidence_status, source_id) VALUES
 ('ASSUMED_8H_365','Assumption: 8 h/day in one (typical) state, every day. Used for the per-watt example.',0,8,0,365,'inferred_requires_validation',NULL),
 ('ASSUMED_24H_365','Assumption: always on, upper bound.',0,24,0,365,'inferred_requires_validation',NULL);

-- ---------------------------------------------------------------------
-- 5. CARBON PRICE SCENARIOS
-- ---------------------------------------------------------------------
CREATE TABLE carbon_price_scenarios (
    scenario_id     INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    scenario_code   VARCHAR(40) NOT NULL,
    jurisdiction    VARCHAR(60) NOT NULL,
    period          VARCHAR(40) NOT NULL,
    price_low       DECIMAL(12,2) NULL,
    price_high      DECIMAL(12,2) NULL,
    currency        CHAR(3) NOT NULL,
    unit            VARCHAR(20) NOT NULL DEFAULT 'per tCO2e',
    price_kind      ENUM('official_published','official_framework_no_price','market_quote','analyst_estimate','policy_recommendation') NOT NULL,
    value_state     ENUM('known','zero','not_applicable','unknown') NOT NULL,
    evidence_status ENUM('manufacturer_verified','third_party_corroborated','inferred_requires_validation','unverified','not_applicable') NOT NULL,
    source_id       INT UNSIGNED NULL,
    applies_to_households BOOLEAN NOT NULL DEFAULT FALSE,
    notes           VARCHAR(500) NULL,
    CONSTRAINT uq_scenario UNIQUE (scenario_code),
    CONSTRAINT fk_cps_src FOREIGN KEY (source_id) REFERENCES data_sources(source_id),
    CONSTRAINT ck_cps_known CHECK (value_state <> 'known' OR (price_low IS NOT NULL AND price_high IS NOT NULL AND source_id IS NOT NULL)),
    CONSTRAINT ck_cps_unknown CHECK (value_state = 'known' OR (price_low IS NULL AND price_high IS NULL)),
    CONSTRAINT ck_cps_order CHECK (price_low IS NULL OR price_high >= price_low)
) ENGINE=InnoDB;

INSERT INTO carbon_price_scenarios (scenario_code, jurisdiction, period, price_low, price_high, currency, price_kind, value_state, evidence_status, source_id, notes) VALUES
 ('IN_CCTS_OFFICIAL','India CCTS','2026',NULL,NULL,'INR','official_framework_no_price','unknown','not_applicable',
   (SELECT source_id FROM data_sources WHERE source_code='CERC_CCC_2026'),'Floor/forbearance price to be approved by CERC; none published; no CCC traded by early Oct 2026 (Climate Decode, crbn.credit).'),
 ('IN_CCTS_P1_EST','India CCTS','Phase 1 (2026-27)',400,900,'INR','analyst_estimate','known','unverified',
   (SELECT source_id FROM data_sources WHERE source_code='RECLIM_CCC'),'Analyst estimate (likely 400-600); repeated by crbn.credit as unnamed analysis.'),
 ('IN_CCTS_WIDE_EST','India CCTS','Early trading',250,1500,'INR','analyst_estimate','known','unverified',
   (SELECT source_id FROM data_sources WHERE source_code='SAUR_CCC'),'Unattributed "early estimates".'),
 ('IN_CCTS_P2_EST','India CCTS','Phase 2 (FY2027-28+)',800,2000,'INR','analyst_estimate','known','unverified',
   (SELECT source_id FROM data_sources WHERE source_code='RECLIM_CCC'),'Analyst estimate.'),
 ('EU_CBAM_Q1_2026','EU (CBAM)','Q1 2026',75.36,75.36,'EUR','official_published','known','manufacturer_verified',
   (SELECT source_id FROM data_sources WHERE source_code='EC_CBAM_PRICE'),'Published 7 Apr 2026. Applies to imports of steel, aluminium, cement etc., not to PC electricity.'),
 ('EU_CBAM_Q2_2026','EU (CBAM)','Q2 2026',75.28,75.28,'EUR','official_published','known','manufacturer_verified',
   (SELECT source_id FROM data_sources WHERE source_code='EC_CBAM_PRICE'),'Published 6 Jul 2026.'),
 ('EU_CBAM_Q3_2026','EU (CBAM)','Q3 2026',82.32,82.32,'EUR','official_published','known','manufacturer_verified',
   (SELECT source_id FROM data_sources WHERE source_code='EC_CBAM_PRICE'),'Published 5 Oct 2026. Weighted average of EU ETS auction prices.'),
 ('EU_ETS_OCT2026','EU ETS','12 Oct 2026',88.30,88.30,'EUR','market_quote','known','unverified',
   (SELECT source_id FROM data_sources WHERE source_code='GMK_EUETS'),'Dec-2026 EUA futures per GMK Center citing ICE; single secondary source.'),
 ('HLCCP_2020','Global (Paris-aligned)','by 2020',40,80,'USD','policy_recommendation','known','third_party_corroborated',
   (SELECT source_id FROM data_sources WHERE source_code='IISD_HLCCP'),'High-Level Commission on Carbon Prices (Stiglitz-Stern), 2017.'),
 ('HLCCP_2030','Global (Paris-aligned)','by 2030',50,100,'USD','policy_recommendation','known','third_party_corroborated',
   (SELECT source_id FROM data_sources WHERE source_code='IISD_HLCCP'),'High-Level Commission on Carbon Prices (Stiglitz-Stern), 2017.');

-- ---------------------------------------------------------------------
-- 6. FOUR RETAIL B860 BUILDS (same CPU; board is the only intended change)
-- ---------------------------------------------------------------------
INSERT INTO manufacturers (name, website) VALUES
 ('GIGABYTE','https://www.gigabyte.com'), ('ASRock','https://www.asrock.com'),
 ('Kingston','https://www.kingston.com'), ('Samsung','https://www.samsung.com');

SET @c_mb  = (SELECT category_id FROM component_categories WHERE code='MOTHERBOARD');
SET @c_cpu = (SELECT category_id FROM component_categories WHERE code='CPU');
SET @c_ram = (SELECT category_id FROM component_categories WHERE code='RAM');
SET @c_ssd = (SELECT category_id FROM component_categories WHERE code='SSD');
SET @c_psu = (SELECT category_id FROM component_categories WHERE code='PSU');
SET @c_igp = (SELECT category_id FROM component_categories WHERE code='GPU_INTEGRATED');
SET @m_asus = (SELECT manufacturer_id FROM manufacturers WHERE name='ASUS');
SET @m_msi  = (SELECT manufacturer_id FROM manufacturers WHERE name='MSI');
SET @m_gb   = (SELECT manufacturer_id FROM manufacturers WHERE name='GIGABYTE');
SET @m_asr  = (SELECT manufacturer_id FROM manufacturers WHERE name='ASRock');
SET @m_kin  = (SELECT manufacturer_id FROM manufacturers WHERE name='Kingston');
SET @m_sam  = (SELECT manufacturer_id FROM manufacturers WHERE name='Samsung');
SET @cpu  = (SELECT component_id FROM components WHERE model_name='Intel Core Ultra 7 Processor 265');
SET @igpu = (SELECT component_id FROM components WHERE model_name='Intel Graphics (integrated in Core Ultra 7 265)');

INSERT INTO components (category_id, manufacturer_id, model_name, lifecycle_status) VALUES (@c_mb,@m_asus,'ASUS PRIME B860-PLUS WIFI','active'); SET @b_asus=LAST_INSERT_ID();
INSERT INTO components (category_id, manufacturer_id, model_name, lifecycle_status) VALUES (@c_mb,@m_msi,'MSI PRO B860-P WIFI','active');        SET @b_msi=LAST_INSERT_ID();
INSERT INTO components (category_id, manufacturer_id, model_name, lifecycle_status, notes) VALUES (@c_mb,@m_gb,'GIGABYTE B860 EAGLE WIFI6E','active','Wi-Fi module is Intel AX211 or Realtek RTL8852CE depending on PCB revision - record which one is tested'); SET @b_gb=LAST_INSERT_ID();
INSERT INTO components (category_id, manufacturer_id, model_name, lifecycle_status) VALUES (@c_mb,@m_asr,'ASRock B860 Pro RS WiFi','active');    SET @b_asr=LAST_INSERT_ID();
INSERT INTO components (category_id, manufacturer_id, model_name, part_number, lifecycle_status) VALUES (@c_ram,@m_kin,'Kingston ValueRAM 16 GB DDR5-5600','KVR56U46BS8-16','active'); SET @ram2=LAST_INSERT_ID();
INSERT INTO components (category_id, manufacturer_id, model_name, part_number, lifecycle_status) VALUES (@c_ssd,@m_sam,'Samsung 990 EVO Plus 1 TB','MZ-V9S1T0BW','active'); SET @ssd2=LAST_INSERT_ID();
INSERT INTO components (category_id, manufacturer_id, model_name, lifecycle_status, notes) VALUES (@c_psu,NULL,'Reference ATX PSU for B860 test bench (model not yet chosen)','unknown','Same PSU must be used for all four boards'); SET @psu2=LAST_INSERT_ID();

-- Structured fields: only what the official documents state; the rest stays NULL
INSERT INTO motherboards (component_id, socket, chipset, form_factor, memory_type, dimm_slots, max_memory_gb, m2_storage_slots, pcie_max_gen, vpro_support) VALUES
 (@b_asus,'LGA1851','B860','ATX','DDR5',4,256,2,NULL,'unknown'),
 (@b_msi, 'LGA1851','B860',NULL, 'DDR5',4,NULL,3,NULL,'unknown'),
 (@b_gb,  'LGA1851','B860','ATX','DDR5',4,256,3,NULL,'unknown'),
 (@b_asr, 'LGA1851','B860','ATX','DDR5',4,256,3,NULL,'unknown');

-- sp_add_spec(component, key, num, text, unit, state, evidence, source_code, notes)
CALL sp_add_spec(@b_asus,'socket',NULL,'LGA1851',NULL,'known','manufacturer_verified','ASUS_B860_TS',NULL);
CALL sp_add_spec(@b_asus,'chipset',NULL,'B860',NULL,'known','manufacturer_verified','ASUS_B860_TS',NULL);
CALL sp_add_spec(@b_asus,'form_factor',NULL,'ATX',NULL,'known','manufacturer_verified','ASUS_B860_TS',NULL);
CALL sp_add_spec(@b_asus,'memory_type',NULL,'DDR5',NULL,'known','manufacturer_verified','ASUS_B860_TS',NULL);
CALL sp_add_spec(@b_asus,'dimm_slots',4,NULL,'slots','known','manufacturer_verified','ASUS_B860_TS',NULL);
CALL sp_add_spec(@b_asus,'max_memory_gb',256,NULL,'GB','known','manufacturer_verified','ASUS_B860_TS',NULL);
CALL sp_add_spec(@b_asus,'m2_storage_slots',2,NULL,'slots','known','manufacturer_verified','ASUS_B860_TS',NULL);
CALL sp_add_spec(@b_asus,'onboard_lan',NULL,'Realtek 2.5Gb',NULL,'known','manufacturer_verified','ASUS_B860_TS',NULL);
CALL sp_add_spec(@b_asus,'wireless',NULL,'Wi-Fi 6E + BT 5.3',NULL,'known','manufacturer_verified','ASUS_B860_TS',NULL);
CALL sp_add_spec(@b_asus,'cpu_power_connectors',NULL,'1 x 8-pin',NULL,'known','manufacturer_verified','ASUS_B860_TS',NULL);
CALL sp_add_spec(@b_asus,'board_power',NULL,NULL,'W','unknown','not_applicable',NULL,'Not published by ASUS - must be measured');

CALL sp_add_spec(@b_msi,'socket',NULL,'LGA1851',NULL,'known','manufacturer_verified','MSI_B860_DS',NULL);
CALL sp_add_spec(@b_msi,'chipset',NULL,'B860',NULL,'known','manufacturer_verified','MSI_B860_DS',NULL);
CALL sp_add_spec(@b_msi,'memory_type',NULL,'DDR5',NULL,'known','manufacturer_verified','MSI_B860_DS',NULL);
CALL sp_add_spec(@b_msi,'dimm_slots',4,NULL,'slots','known','manufacturer_verified','MSI_B860_DS',NULL);
CALL sp_add_spec(@b_msi,'m2_storage_slots',3,NULL,'slots','known','manufacturer_verified','MSI_B860_DS',NULL);
CALL sp_add_spec(@b_msi,'onboard_lan',NULL,'Realtek 8126 5G',NULL,'known','manufacturer_verified','MSI_B860_DS',NULL);
CALL sp_add_spec(@b_msi,'wireless',NULL,'Intel Wi-Fi 7 + BT 5.4',NULL,'known','manufacturer_verified','MSI_B860_DS',NULL);
CALL sp_add_spec(@b_msi,'thunderbolt',NULL,'Thunderbolt 4',NULL,'known','manufacturer_verified','MSI_B860_DS','Extra controller vs other three boards - possible extra power');
CALL sp_add_spec(@b_msi,'board_power',NULL,NULL,'W','unknown','not_applicable',NULL,'Not published by MSI - must be measured');

CALL sp_add_spec(@b_gb,'socket',NULL,'LGA1851',NULL,'known','manufacturer_verified','GB_B860_SP',NULL);
CALL sp_add_spec(@b_gb,'chipset',NULL,'B860',NULL,'known','manufacturer_verified','GB_B860_SP',NULL);
CALL sp_add_spec(@b_gb,'form_factor',NULL,'ATX',NULL,'known','manufacturer_verified','GB_B860_SP',NULL);
CALL sp_add_spec(@b_gb,'memory_type',NULL,'DDR5',NULL,'known','manufacturer_verified','GB_B860_SP',NULL);
CALL sp_add_spec(@b_gb,'dimm_slots',4,NULL,'slots','known','manufacturer_verified','GB_B860_SP',NULL);
CALL sp_add_spec(@b_gb,'max_memory_gb',256,NULL,'GB','known','manufacturer_verified','GB_B860_SP',NULL);
CALL sp_add_spec(@b_gb,'m2_storage_slots',3,NULL,'slots','known','manufacturer_verified','GB_B860_SP',NULL);
CALL sp_add_spec(@b_gb,'onboard_lan',NULL,'Realtek 2.5GbE',NULL,'known','manufacturer_verified','GB_B860_SP',NULL);
CALL sp_add_spec(@b_gb,'wireless',NULL,'Wi-Fi 6E (Intel AX211 or Realtek RTL8852CE) + BT 5.3',NULL,'known','manufacturer_verified','GB_B860_SP',NULL);
CALL sp_add_spec(@b_gb,'cpu_power_connectors',NULL,'1 x 8-pin',NULL,'known','manufacturer_verified','GB_B860_SP',NULL);
CALL sp_add_spec(@b_gb,'board_power',NULL,NULL,'W','unknown','not_applicable',NULL,'Not published by GIGABYTE - must be measured');

CALL sp_add_spec(@b_asr,'socket',NULL,'LGA1851',NULL,'known','manufacturer_verified','ASR_B860_MAN',NULL);
CALL sp_add_spec(@b_asr,'chipset',NULL,'B860',NULL,'known','manufacturer_verified','ASR_B860_MAN',NULL);
CALL sp_add_spec(@b_asr,'form_factor',NULL,'ATX',NULL,'known','manufacturer_verified','ASR_B860_MAN',NULL);
CALL sp_add_spec(@b_asr,'memory_type',NULL,'DDR5',NULL,'known','manufacturer_verified','ASR_B860_MAN',NULL);
CALL sp_add_spec(@b_asr,'dimm_slots',4,NULL,'slots','known','manufacturer_verified','ASR_B860_MAN',NULL);
CALL sp_add_spec(@b_asr,'max_memory_gb',256,NULL,'GB','known','manufacturer_verified','ASR_B860_MAN',NULL);
CALL sp_add_spec(@b_asr,'m2_storage_slots',3,NULL,'slots','known','manufacturer_verified','ASR_B860_MAN',NULL);
CALL sp_add_spec(@b_asr,'onboard_lan',NULL,'Realtek RTL8125BG 2.5G',NULL,'known','manufacturer_verified','ASR_B860_MAN',NULL);
CALL sp_add_spec(@b_asr,'audio_codec',NULL,'Realtek ALC897',NULL,'known','manufacturer_verified','ASR_B860_MAN',NULL);
CALL sp_add_spec(@b_asr,'cpu_power_connectors',NULL,'2 x 8-pin',NULL,'known','manufacturer_verified','ASR_B860_MAN',NULL);
CALL sp_add_spec(@b_asr,'fan_header_max_power',36,NULL,'W','known','manufacturer_verified','ASR_B860_MAN','CPU_FAN2/CHA_FAN1~4/AIO_PUMP: max 3A (36W) each. MAXIMUM rating, NOT board consumption.');
CALL sp_add_spec(@b_asr,'board_power',NULL,NULL,'W','unknown','not_applicable',NULL,'Not published by ASRock - must be measured');

CALL sp_add_spec(@ssd2,'power_idle',0.06,NULL,'W','known','manufacturer_verified','SAMSUNG_990EP','Idle typical 60 mW');
CALL sp_add_spec(@ssd2,'power_active_avg',4.3,NULL,'W','known','manufacturer_verified','SAMSUNG_990EP','Read; write 4.2 W');
CALL sp_add_spec(@ram2,'voltage',1.1,NULL,'V','known','manufacturer_verified','KINGSTON_KVR',NULL);
CALL sp_add_spec(@ram2,'power',NULL,NULL,'W','unknown','not_applicable',NULL,'Not published by Kingston');

INSERT INTO hardware_configurations (config_code, system_manufacturer_id, system_model, motherboard_id, chassis_type, in_comparison, selection_rationale) VALUES
 ('B860-ASUS',@m_asus,'Test bench: ASUS PRIME B860-PLUS WIFI',@b_asus,'Open bench',TRUE,'Largest board shipper; official spec page'),
 ('B860-MSI', @m_msi, 'Test bench: MSI PRO B860-P WIFI',     @b_msi, 'Open bench',TRUE,'Official datasheet; has extra 5G LAN / Wi-Fi 7 / TB4'),
 ('B860-GB',  @m_gb,  'Test bench: GIGABYTE B860 EAGLE WIFI6E',@b_gb, 'Open bench',TRUE,'Official spec page; GIGABYTE also publishes board environmental reports'),
 ('B860-ASR', @m_asr, 'Test bench: ASRock B860 Pro RS WiFi', @b_asr, 'Open bench',TRUE,'Official manual');

INSERT INTO configuration_components (config_id, component_id, quantity, inclusion, in_system_boundary, notes)
SELECT h.config_id, x.component_id, 1, x.inclusion, x.in_b, x.note
  FROM hardware_configurations h
  CROSS JOIN (SELECT NULL AS component_id, 'standard' AS inclusion, TRUE AS in_b, NULL AS note FROM DUAL WHERE FALSE
              UNION ALL SELECT @cpu,'standard',TRUE,NULL
              UNION ALL SELECT @igpu,'integrated',FALSE,'Inside CPU package'
              UNION ALL SELECT @ram2,'standard',TRUE,NULL
              UNION ALL SELECT @ssd2,'standard',TRUE,NULL
              UNION ALL SELECT @psu2,'standard',TRUE,'Same PSU unit for every board') x
 WHERE h.config_code LIKE 'B860-%';
INSERT INTO configuration_components (config_id, component_id, quantity, inclusion, in_system_boundary)
SELECT config_id, motherboard_id, 1, 'standard', TRUE FROM hardware_configurations WHERE config_code LIKE 'B860-%';

-- ---------------------------------------------------------------------
-- 7. BOARD POWER (filled after measurement; unknown until then)
-- ---------------------------------------------------------------------
CREATE TABLE board_power_measurements (
    measurement_id  INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    config_id       INT UNSIGNED NOT NULL,
    state           ENUM('idle','typical','load') NOT NULL,
    workload        VARCHAR(150) NULL,
    scope           ENUM('dc_board_resident','wall_differential') NOT NULL,
    power_w         DECIMAL(8,3) NULL,
    uncertainty_w   DECIMAL(8,3) NULL,
    value_state     ENUM('known','zero','not_applicable','unknown') NOT NULL,
    evidence_status ENUM('manufacturer_verified','third_party_corroborated','inferred_requires_validation','unverified','not_applicable') NOT NULL,
    source_id       INT UNSIGNED NULL,
    measured_on     DATE NULL,
    notes           VARCHAR(500) NULL,
    CONSTRAINT uq_bpm UNIQUE (config_id, state),
    CONSTRAINT fk_bpm_cfg FOREIGN KEY (config_id) REFERENCES hardware_configurations(config_id) ON DELETE CASCADE,
    CONSTRAINT fk_bpm_src FOREIGN KEY (source_id) REFERENCES data_sources(source_id),
    CONSTRAINT ck_bpm_known CHECK (value_state <> 'known' OR power_w IS NOT NULL),
    CONSTRAINT ck_bpm_unknown CHECK (value_state = 'known' OR value_state = 'zero' OR power_w IS NULL)
) ENGINE=InnoDB;
-- scope: dc_board_resident = DC power dissipated on the board (PSU loss added by the procedure)
--        wall_differential = wall power with this board minus a reference (PSU loss already included)

INSERT INTO board_power_measurements (config_id, state, scope, power_w, value_state, evidence_status, notes)
SELECT h.config_id, s.state, 'dc_board_resident', NULL, 'unknown', 'not_applicable', 'Awaiting measurement'
  FROM hardware_configurations h
  CROSS JOIN (SELECT 'idle' state UNION ALL SELECT 'typical' UNION ALL SELECT 'load') s
 WHERE h.config_code LIKE 'B860-%';

INSERT INTO data_gaps (entity_table, entity_id, field_name, blocks_comparison, evidence_needed, raised_on)
SELECT 'board_power_measurements', config_id, 'power_w (idle/typical/load)', TRUE,
       CONCAT('Measure ', config_code, ': same CPU/RAM/SSD/PSU, identical workload, wall meter or DC rail logging'), '2026-11-02'
  FROM hardware_configurations WHERE config_code LIKE 'B860-%';
INSERT INTO data_gaps (entity_table, entity_id, field_name, blocks_comparison, evidence_needed, raised_on) VALUES
 ('components',@psu2,'PSU model / rating',TRUE,'Choose one PSU (record model, wattage, 80 PLUS level) and use it for all four boards','2026-11-02'),
 ('carbon_price_scenarios',NULL,'IN_CCTS_OFFICIAL',FALSE,'Add CERC-approved floor/forbearance price and first discovered CCC price (IEX/PXIL/HPX) when published','2026-11-02'),
 ('data_sources',NULL,'CERC_CCC_2026',FALSE,'Re-download CERC regulation from cercind.gov.in (current copy is a third-party mirror)','2026-11-02');

INSERT INTO assumptions (applies_to, statement, source_id) VALUES
 ('psu_efficiency','80 PLUS values are certification minimums; a real PSU may be more efficient. Using them gives an upper estimate of wall energy.',@src_80p),
 ('psu_efficiency','Between test points efficiency is linearly interpolated; below the lowest defined load (10% or 20%) it is UNKNOWN, never extrapolated.',NULL),
 ('carbon_cost','India CCTS covers industrial entities, not households. Carbon cost of a PC is a "what if electricity were priced" scenario, not a real bill.',(SELECT source_id FROM data_sources WHERE source_code='ICAP_INDIA')),
 ('carbon_cost','Prices are kept in their own currency (INR, EUR, USD); no exchange rate is applied.',NULL),
 ('grid_factor','Baseline grid factor is the latest CEA weighted average (FY2025-26, 0.675 kg CO2/kWh); OM 0.963 is the sensitivity for "electricity saved".',@src_cea);

-- ---------------------------------------------------------------------
-- 8. FUNCTIONS
-- ---------------------------------------------------------------------
DROP FUNCTION IF EXISTS fn_rank_to_evidence;
DROP FUNCTION IF EXISTS fn_psu_efficiency;
DELIMITER //
CREATE FUNCTION fn_rank_to_evidence(r INT) RETURNS VARCHAR(40) DETERMINISTIC
RETURN CASE r WHEN 1 THEN 'manufacturer_verified' WHEN 2 THEN 'third_party_corroborated'
              WHEN 3 THEN 'inferred_requires_validation' WHEN 4 THEN 'unverified' ELSE 'not_applicable' END //

-- Linear interpolation between 80 PLUS test points. NULL = unknown (outside defined range).
CREATE FUNCTION fn_psu_efficiency(p_rating VARCHAR(20), p_class VARCHAR(20), p_load DECIMAL(6,2))
RETURNS DECIMAL(6,3) READS SQL DATA
BEGIN
  DECLARE lo_l, hi_l DECIMAL(6,2);
  DECLARE lo_e, hi_e DECIMAL(6,3);
  SELECT load_pct, efficiency_pct INTO lo_l, lo_e FROM psu_efficiency
   WHERE rating=p_rating AND voltage_class=p_class AND value_state='known' AND load_pct <= p_load
   ORDER BY load_pct DESC LIMIT 1;
  SELECT load_pct, efficiency_pct INTO hi_l, hi_e FROM psu_efficiency
   WHERE rating=p_rating AND voltage_class=p_class AND value_state='known' AND load_pct >= p_load
   ORDER BY load_pct ASC LIMIT 1;
  IF lo_l IS NULL OR hi_l IS NULL THEN RETURN NULL; END IF;
  IF hi_l = lo_l THEN RETURN lo_e; END IF;
  RETURN lo_e + (hi_e - lo_e) * (p_load - lo_l) / (hi_l - lo_l);
END //
DELIMITER ;

-- ---------------------------------------------------------------------
-- 9. COST RUNS AND RESULTS
-- ---------------------------------------------------------------------
CREATE TABLE cost_runs (
    cost_run_id      INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    created_at       TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    grid_factor_id   INT UNSIGNED NOT NULL,
    grid_decline_pct_per_year DECIMAL(5,2) NOT NULL DEFAULT 0,
    psu_rating       VARCHAR(20) NOT NULL,
    voltage_class    VARCHAR(20) NOT NULL,
    psu_rated_w      DECIMAL(8,2) NOT NULL,
    system_dc_w      DECIMAL(8,2) NOT NULL,
    psu_load_pct     DECIMAL(6,2) NOT NULL,
    psu_eff_pct      DECIMAL(6,3) NULL,
    usage_profile_id INT UNSIGNED NOT NULL,
    years            TINYINT UNSIGNED NOT NULL,
    run_evidence     VARCHAR(40) NOT NULL,
    notes            VARCHAR(500) NULL,
    CONSTRAINT fk_cr_ef FOREIGN KEY (grid_factor_id) REFERENCES emission_factors(factor_id),
    CONSTRAINT fk_cr_up FOREIGN KEY (usage_profile_id) REFERENCES usage_profiles(usage_profile_id)
) ENGINE=InnoDB;

CREATE TABLE cost_estimates (
    cost_estimate_id INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    cost_run_id      INT UNSIGNED NOT NULL,
    config_id        INT UNSIGNED NULL,            -- NULL = per-watt sensitivity row
    basis            ENUM('measured_board_power','per_watt_sensitivity') NOT NULL,
    scenario_id      INT UNSIGNED NOT NULL,
    kwh_dc_per_year  DECIMAL(14,4) NULL,
    kwh_wall_per_year DECIMAL(14,4) NULL,
    kg_co2_year1     DECIMAL(14,4) NULL,
    kg_co2_total     DECIMAL(14,4) NULL,
    energy_state     ENUM('known','unknown') NOT NULL,
    cost_low         DECIMAL(14,4) NULL,
    cost_high        DECIMAL(14,4) NULL,
    currency         CHAR(3) NOT NULL,
    cost_state       ENUM('known','unknown') NOT NULL,
    evidence_status  VARCHAR(40) NOT NULL,
    CONSTRAINT fk_ce_run FOREIGN KEY (cost_run_id) REFERENCES cost_runs(cost_run_id) ON DELETE CASCADE,
    CONSTRAINT fk_ce_cfg FOREIGN KEY (config_id) REFERENCES hardware_configurations(config_id),
    CONSTRAINT fk_ce_sc  FOREIGN KEY (scenario_id) REFERENCES carbon_price_scenarios(scenario_id)
) ENGINE=InnoDB;

DROP PROCEDURE IF EXISTS sp_run_cost;
DELIMITER //
-- Formula (per year):
--   E_DC   = SUM_states P_s x h_s x days / 1000                       (kWh)
--   E_wall = E_DC / eta_PSU(load%)   [dc_board_resident]  or E_DC [wall_differential]
--   C_y    = E_wall x EF x (1 - d)^(y-1)                              (kg CO2)
--   Cost   = SUM_y C_y / 1000 x price                                  (currency)
CREATE PROCEDURE sp_run_cost(
    IN p_grid_factor_code VARCHAR(40), IN p_decline_pct DECIMAL(5,2),
    IN p_psu_rating VARCHAR(20), IN p_voltage_class VARCHAR(20),
    IN p_psu_rated_w DECIMAL(8,2), IN p_system_dc_w DECIMAL(8,2),
    IN p_usage_code VARCHAR(40), IN p_years TINYINT UNSIGNED, IN p_notes VARCHAR(500))
BEGIN
  DECLARE v_fid, v_upid, v_run INT UNSIGNED;
  DECLARE v_ef DECIMAL(14,6);
  DECLARE v_ef_ev, v_up_ev, v_run_ev VARCHAR(40);
  DECLARE v_load, v_eff DECIMAL(8,3);
  DECLARE v_idle, v_typ, v_ld DECIMAL(4,2);
  DECLARE v_days SMALLINT;
  DECLARE v_d, v_sum DECIMAL(14,8);

  SELECT factor_id, value, evidence_status INTO v_fid, v_ef, v_ef_ev
    FROM emission_factors WHERE factor_code = p_grid_factor_code AND value_state='known';
  SELECT usage_profile_id, idle_h_per_day, typical_h_per_day, load_h_per_day, days_per_year, evidence_status
    INTO v_upid, v_idle, v_typ, v_ld, v_days, v_up_ev
    FROM usage_profiles WHERE profile_code = p_usage_code;
  IF v_fid IS NULL OR v_upid IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Unknown grid factor or usage profile code';
  END IF;

  SET v_load = p_system_dc_w / p_psu_rated_w * 100;
  SET v_eff  = fn_psu_efficiency(p_psu_rating, p_voltage_class, v_load);
  SET v_d    = p_decline_pct / 100;
  SET v_sum  = IF(v_d = 0, p_years, (1 - POW(1 - v_d, p_years)) / v_d);   -- sum of (1-d)^(y-1)
  -- PSU value is a certification minimum and usage is an assumption -> at best inferred
  SET v_run_ev = fn_weaker_evidence(fn_weaker_evidence(v_ef_ev, v_up_ev), 'inferred_requires_validation');
  IF p_decline_pct <> 0 THEN SET v_run_ev = fn_weaker_evidence(v_run_ev,'inferred_requires_validation'); END IF;

  INSERT INTO cost_runs (grid_factor_id, grid_decline_pct_per_year, psu_rating, voltage_class, psu_rated_w, system_dc_w,
                         psu_load_pct, psu_eff_pct, usage_profile_id, years, run_evidence, notes)
  VALUES (v_fid, p_decline_pct, p_psu_rating, p_voltage_class, p_psu_rated_w, p_system_dc_w,
          v_load, v_eff, v_upid, p_years, v_run_ev, p_notes);
  SET v_run = LAST_INSERT_ID();

  -- (a) per-watt sensitivity: 1 W of board power in every used hour
  INSERT INTO cost_estimates (cost_run_id, config_id, basis, scenario_id, kwh_dc_per_year, kwh_wall_per_year,
                              kg_co2_year1, kg_co2_total, energy_state, cost_low, cost_high, currency, cost_state, evidence_status)
  SELECT v_run, NULL, 'per_watt_sensitivity', s.scenario_id,
         e.kwh_dc, e.kwh_wall, e.kwh_wall * v_ef, e.kwh_wall * v_ef * v_sum,
         IF(e.kwh_wall IS NULL,'unknown','known'),
         e.kwh_wall * v_ef * v_sum / 1000 * s.price_low,
         e.kwh_wall * v_ef * v_sum / 1000 * s.price_high,
         s.currency,
         IF(e.kwh_wall IS NULL OR s.value_state <> 'known','unknown','known'),
         fn_weaker_evidence(v_run_ev, s.evidence_status)
    FROM carbon_price_scenarios s
    CROSS JOIN (SELECT 1 * (v_idle + v_typ + v_ld) * v_days / 1000 AS kwh_dc,
                       1 * (v_idle + v_typ + v_ld) * v_days / 1000 / (v_eff / 100) AS kwh_wall) e;

  -- (b) measured board power per configuration
  INSERT INTO cost_estimates (cost_run_id, config_id, basis, scenario_id, kwh_dc_per_year, kwh_wall_per_year,
                              kg_co2_year1, kg_co2_total, energy_state, cost_low, cost_high, currency, cost_state, evidence_status)
  SELECT v_run, b.config_id, 'measured_board_power', s.scenario_id,
         IF(b.ok, b.kwh_dc, NULL), IF(b.ok, b.kwh_wall, NULL),
         IF(b.ok, b.kwh_wall * v_ef, NULL), IF(b.ok, b.kwh_wall * v_ef * v_sum, NULL),
         IF(b.ok,'known','unknown'),
         IF(b.ok, b.kwh_wall * v_ef * v_sum / 1000 * s.price_low, NULL),
         IF(b.ok, b.kwh_wall * v_ef * v_sum / 1000 * s.price_high, NULL),
         s.currency,
         IF(b.ok AND s.value_state='known','known','unknown'),
         IF(b.ok, fn_weaker_evidence(fn_weaker_evidence(v_run_ev, b.ev), s.evidence_status), 'not_applicable')
    FROM carbon_price_scenarios s
    CROSS JOIN (
      SELECT m.config_id,
             -- every state with hours > 0 must be known (and PSU efficiency known for DC values)
             SUM(x.h > 0 AND NOT (m.value_state IN ('known','zero')
                                  AND (m.scope='wall_differential' OR v_eff IS NOT NULL))) = 0
               AND COUNT(CASE WHEN x.h > 0 THEN 1 END) = (v_idle>0)+(v_typ>0)+(v_ld>0) AS ok,
             SUM(COALESCE(m.power_w,0) * x.h * v_days / 1000) AS kwh_dc,
             SUM(COALESCE(m.power_w,0) * x.h * v_days / 1000
                 / IF(m.scope='dc_board_resident', v_eff/100, 1)) AS kwh_wall,
             fn_rank_to_evidence(MAX(CASE WHEN x.h > 0 THEN fn_evidence_rank(m.evidence_status) END)) AS ev
        FROM board_power_measurements m
        JOIN (SELECT 'idle' st, v_idle h UNION ALL SELECT 'typical', v_typ UNION ALL SELECT 'load', v_ld) x
          ON x.st = m.state
       GROUP BY m.config_id) b;

  SELECT v_run AS cost_run_id, v_load AS psu_load_pct, v_eff AS psu_eff_pct, v_run_ev AS run_evidence;
END //
DELIMITER ;

-- ---------------------------------------------------------------------
-- 10. VIEWS
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_cost_results AS
SELECT ce.cost_run_id, COALESCE(h.config_code,'PER 1 W') AS item, ce.basis,
       ef.factor_code, ef.value AS grid_kg_per_kwh, cr.grid_decline_pct_per_year AS decline_pct,
       cr.psu_rating, cr.psu_load_pct, cr.psu_eff_pct, up.profile_code, cr.years,
       ce.kwh_dc_per_year, ce.kwh_wall_per_year, ce.kg_co2_year1, ce.kg_co2_total, ce.energy_state,
       s.scenario_code, s.price_low, s.price_high, ce.currency, ce.cost_low, ce.cost_high, ce.cost_state,
       ce.evidence_status
  FROM cost_estimates ce
  JOIN cost_runs cr ON cr.cost_run_id = ce.cost_run_id
  JOIN emission_factors ef ON ef.factor_id = cr.grid_factor_id
  JOIN usage_profiles up ON up.usage_profile_id = cr.usage_profile_id
  JOIN carbon_price_scenarios s ON s.scenario_id = ce.scenario_id
  LEFT JOIN hardware_configurations h ON h.config_id = ce.config_id;

CREATE OR REPLACE VIEW v_cost_latest AS
SELECT * FROM v_cost_results WHERE cost_run_id = (SELECT MAX(cost_run_id) FROM cost_runs);

CREATE OR REPLACE VIEW v_price_scenarios AS
SELECT s.scenario_code, s.jurisdiction, s.period, s.price_low, s.price_high, s.currency, s.price_kind,
       s.value_state, s.evidence_status, d.publisher, d.url, s.notes
  FROM carbon_price_scenarios s LEFT JOIN data_sources d ON d.source_id = s.source_id;

CREATE OR REPLACE VIEW v_grid_factors AS
SELECT ef.factor_code, ef.method, ef.reference_period, ef.value, ef.unit, ef.gas_scope,
       ef.evidence_status, d.publisher, d.url, ef.notes
  FROM emission_factors ef LEFT JOIN data_sources d ON d.source_id = ef.source_id
 WHERE ef.factor_kind = 'grid_intensity'
 ORDER BY ef.method, ef.reference_period;

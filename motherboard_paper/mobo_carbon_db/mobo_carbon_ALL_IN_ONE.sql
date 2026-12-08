-- mobo_carbon ALL-IN-ONE (v3, 8 Dec 2026): files 01,02,03,04,06,08,09,10 in install order.
-- Run in MySQL Workbench (File > Run SQL Script) or: mysql -u root -p < mobo_carbon_ALL_IN_ONE.sql

-- ===== 01_schema.sql =====
-- =====================================================================
-- Motherboard Carbon Comparison Database  —  01_schema.sql
-- Target: MySQL 8.0.16+ (CHECK constraints) or MariaDB 10.5+
-- Tested on MariaDB 10.11.14
--
-- Design rules
--   * Every fact carries a source_id and an evidence_status.
--   * "Unknown", "zero" and "not applicable" are different states
--     (value_state); NULL is never silently treated as 0.
--   * Whole-device carbon footprints (PCFs) are stored separately from
--     component-level estimates, so they cannot be double counted.
--   * Results are produced by a stored procedure into emission_estimates,
--     one calculation_run at a time, so every number is reproducible.
-- =====================================================================

DROP DATABASE IF EXISTS mobo_carbon;
CREATE DATABASE mobo_carbon CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE mobo_carbon;

-- ---------------------------------------------------------------------
-- 1. MANUFACTURERS
-- ---------------------------------------------------------------------
CREATE TABLE manufacturers (
    manufacturer_id   INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    name              VARCHAR(100) NOT NULL,
    website           VARCHAR(255) NULL,
    CONSTRAINT uq_manufacturer_name UNIQUE (name)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 2. DATA_SOURCES  (every URL / document a value came from)
-- ---------------------------------------------------------------------
CREATE TABLE data_sources (
    source_id         INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    source_code       VARCHAR(40)  NOT NULL,           -- short key used in seed scripts
    title             VARCHAR(300) NOT NULL,
    publisher         VARCHAR(150) NOT NULL,           -- who authored the content
    host              VARCHAR(150) NULL,               -- who hosts the copy, if different
    source_type       ENUM('manufacturer_document','manufacturer_webpage',
                           'certification_database','government_database',
                           'peer_reviewed','third_party_database',
                           'third_party_article','reseller') NOT NULL,
    url               VARCHAR(1000) NOT NULL,
    publication_date  DATE NULL,
    accessed_on       DATE NOT NULL,
    notes             VARCHAR(1000) NULL,
    CONSTRAINT uq_source_code UNIQUE (source_code)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 3. COMPONENT_CATEGORIES
-- ---------------------------------------------------------------------
CREATE TABLE component_categories (
    category_id       SMALLINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    code              VARCHAR(30)  NOT NULL,   -- MOTHERBOARD, CPU, RAM, SSD, PSU ...
    name              VARCHAR(80)  NOT NULL,
    description       VARCHAR(300) NULL,
    CONSTRAINT uq_category_code UNIQUE (code)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 4. COMPONENTS  (one row per distinct part model; shared across builds)
-- ---------------------------------------------------------------------
CREATE TABLE components (
    component_id      INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    category_id       SMALLINT UNSIGNED NOT NULL,
    manufacturer_id   INT UNSIGNED NULL,            -- NULL = generic / unspecified vendor
    model_name        VARCHAR(200) NOT NULL,
    part_number       VARCHAR(80)  NULL,
    revision          VARCHAR(40)  NOT NULL DEFAULT '',
    lifecycle_status  ENUM('active','discontinued','unknown') NOT NULL DEFAULT 'unknown',
    notes             VARCHAR(500) NULL,
    CONSTRAINT fk_comp_category     FOREIGN KEY (category_id)     REFERENCES component_categories(category_id),
    CONSTRAINT fk_comp_manufacturer FOREIGN KEY (manufacturer_id) REFERENCES manufacturers(manufacturer_id),
    CONSTRAINT uq_component UNIQUE (category_id, manufacturer_id, model_name, revision)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 5. MOTHERBOARDS  (1:1 extension of components for board-level fields)
--    Every non-NULL column here must also appear in component_specs with
--    its source (checked by v_check_board_fields_without_source).
-- ---------------------------------------------------------------------
CREATE TABLE motherboards (
    component_id         INT UNSIGNED PRIMARY KEY,
    socket               VARCHAR(30)  NULL,
    chipset              VARCHAR(30)  NULL,            -- NULL while unverified
    form_factor          VARCHAR(40)  NULL,            -- OEM proprietary for system boards
    memory_type          VARCHAR(20)  NULL,
    dimm_slots           TINYINT UNSIGNED NULL,
    max_memory_gb        SMALLINT UNSIGNED NULL,
    m2_storage_slots     TINYINT UNSIGNED NULL,
    pcie_max_gen         TINYINT UNSIGNED NULL,
    vpro_support         ENUM('yes','no','config_dependent','unknown') NOT NULL DEFAULT 'unknown',
    CONSTRAINT fk_mb_component FOREIGN KEY (component_id) REFERENCES components(component_id) ON DELETE CASCADE,
    CONSTRAINT ck_mb_dimm CHECK (dimm_slots IS NULL OR dimm_slots BETWEEN 1 AND 16)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 6. COMPONENT_SPECS  (every specification fact with provenance)
-- ---------------------------------------------------------------------
CREATE TABLE component_specs (
    spec_id           INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    component_id      INT UNSIGNED NOT NULL,
    spec_key          VARCHAR(60)  NOT NULL,     -- e.g. chipset, dimm_slots, base_power
    value_num         DECIMAL(14,4) NULL,
    value_text        VARCHAR(300)  NULL,
    unit              VARCHAR(30)   NULL,
    value_state       ENUM('known','zero','not_applicable','unknown') NOT NULL,
    evidence_status   ENUM('manufacturer_verified','third_party_corroborated',
                           'inferred_requires_validation','unverified','not_applicable') NOT NULL,
    source_id         INT UNSIGNED NULL,
    notes             VARCHAR(500) NULL,
    CONSTRAINT fk_spec_component FOREIGN KEY (component_id) REFERENCES components(component_id) ON DELETE CASCADE,
    CONSTRAINT fk_spec_source    FOREIGN KEY (source_id)    REFERENCES data_sources(source_id),
    CONSTRAINT uq_spec UNIQUE (component_id, spec_key, source_id),
    -- a known value must have a value and a source; unknown must have no value
    CONSTRAINT ck_spec_known   CHECK (value_state <> 'known'   OR ((value_num IS NOT NULL OR value_text IS NOT NULL) AND source_id IS NOT NULL)),
    CONSTRAINT ck_spec_unknown CHECK (value_state <> 'unknown' OR (value_num IS NULL AND value_text IS NULL))
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 7. HARDWARE_CONFIGURATIONS  (one build per motherboard / desktop system)
-- ---------------------------------------------------------------------
CREATE TABLE hardware_configurations (
    config_id               INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    config_code             VARCHAR(30)  NOT NULL,
    system_manufacturer_id  INT UNSIGNED NOT NULL,
    system_model            VARCHAR(150) NOT NULL,
    motherboard_id          INT UNSIGNED NOT NULL,          -- "anchors"
    chassis_type            VARCHAR(40)  NULL,
    in_comparison           BOOLEAN NOT NULL DEFAULT TRUE,  -- FALSE = reserve candidate
    selection_rationale     VARCHAR(500) NULL,
    CONSTRAINT uq_config_code UNIQUE (config_code),
    CONSTRAINT fk_cfg_manufacturer FOREIGN KEY (system_manufacturer_id) REFERENCES manufacturers(manufacturer_id),
    CONSTRAINT fk_cfg_motherboard  FOREIGN KEY (motherboard_id)         REFERENCES motherboards(component_id)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 8. CONFIGURATION_COMPONENTS  (bill of materials per build)
-- ---------------------------------------------------------------------
CREATE TABLE configuration_components (
    config_id           INT UNSIGNED NOT NULL,
    component_id        INT UNSIGNED NOT NULL,
    quantity            SMALLINT UNSIGNED NOT NULL DEFAULT 1,
    inclusion           ENUM('standard','optional','integrated') NOT NULL,
    in_system_boundary  BOOLEAN NOT NULL,     -- FALSE e.g. iGPU already inside the CPU
    notes               VARCHAR(300) NULL,
    PRIMARY KEY (config_id, component_id),
    CONSTRAINT fk_cc_config    FOREIGN KEY (config_id)    REFERENCES hardware_configurations(config_id) ON DELETE CASCADE,
    CONSTRAINT fk_cc_component FOREIGN KEY (component_id) REFERENCES components(component_id),
    CONSTRAINT ck_cc_qty CHECK (quantity > 0)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 9. EMISSION_FACTORS  (grid intensities, per-unit embodied factors)
-- ---------------------------------------------------------------------
CREATE TABLE emission_factors (
    factor_id         INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    factor_code       VARCHAR(40)  NOT NULL,
    factor_kind       ENUM('grid_intensity','embodied_per_unit') NOT NULL,
    applies_to_category_id SMALLINT UNSIGNED NULL,   -- for embodied_per_unit
    value             DECIMAL(14,6) NULL,
    unit              VARCHAR(30)  NOT NULL,          -- kg CO2/kWh, kg CO2e/unit
    gas_scope         ENUM('CO2','CO2e') NOT NULL,
    method            VARCHAR(60)  NULL,              -- weighted_average, operating_margin ...
    geography         VARCHAR(60)  NOT NULL,
    reference_period  VARCHAR(20)  NOT NULL,          -- FY2024-25
    value_state       ENUM('known','zero','not_applicable','unknown') NOT NULL,
    evidence_status   ENUM('manufacturer_verified','third_party_corroborated',
                           'inferred_requires_validation','unverified','not_applicable') NOT NULL,
    source_id         INT UNSIGNED NULL,
    notes             VARCHAR(500) NULL,
    CONSTRAINT uq_factor_code UNIQUE (factor_code),
    CONSTRAINT fk_ef_source   FOREIGN KEY (source_id) REFERENCES data_sources(source_id),
    CONSTRAINT fk_ef_category FOREIGN KEY (applies_to_category_id) REFERENCES component_categories(category_id),
    CONSTRAINT ck_ef_known CHECK (value_state <> 'known' OR (value IS NOT NULL AND source_id IS NOT NULL)),
    CONSTRAINT ck_ef_nonneg CHECK (value IS NULL OR value >= 0)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 10. PRODUCT_CARBON_FOOTPRINTS  (whole-device PCFs — reference only)
--     Kept apart from component estimates to prevent double counting.
-- ---------------------------------------------------------------------
CREATE TABLE product_carbon_footprints (
    pcf_id               INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    config_id            INT UNSIGNED NOT NULL,
    region_of_use        VARCHAR(40)  NOT NULL,
    pcf_config_text      VARCHAR(300) NOT NULL,        -- configuration the PCF was modelled on
    config_match         ENUM('matches','differs','unknown') NOT NULL,
    lifetime_years       DECIMAL(4,1) NULL,
    annual_energy_kwh    DECIMAL(10,2) NULL,
    total_kg_co2e        DECIMAL(10,2) NULL,
    total_includes_credits ENUM('yes','no','unknown') NOT NULL DEFAULT 'unknown',
    evidence_status      ENUM('manufacturer_verified','third_party_corroborated',
                              'inferred_requires_validation','unverified','not_applicable') NOT NULL,
    source_id            INT UNSIGNED NOT NULL,
    notes                VARCHAR(500) NULL,
    CONSTRAINT fk_pcf_config FOREIGN KEY (config_id) REFERENCES hardware_configurations(config_id) ON DELETE CASCADE,
    CONSTRAINT fk_pcf_source FOREIGN KEY (source_id) REFERENCES data_sources(source_id),
    CONSTRAINT uq_pcf UNIQUE (config_id, region_of_use, source_id)
) ENGINE=InnoDB;

CREATE TABLE pcf_stages (
    pcf_id        INT UNSIGNED NOT NULL,
    stage         ENUM('manufacturing','use','distribution','end_of_life','credits') NOT NULL,
    kg_co2e       DECIMAL(10,2) NULL,
    share_pct     DECIMAL(5,2)  NULL,
    PRIMARY KEY (pcf_id, stage),
    CONSTRAINT fk_stage_pcf FOREIGN KEY (pcf_id) REFERENCES product_carbon_footprints(pcf_id) ON DELETE CASCADE,
    CONSTRAINT ck_stage_value CHECK (kg_co2e IS NOT NULL OR share_pct IS NOT NULL)
) ENGINE=InnoDB;

-- Manufacturing-phase breakdown by part (e.g. HP "Main board and other boards 51%")
CREATE TABLE pcf_manufacturing_breakdown (
    pcf_id        INT UNSIGNED NOT NULL,
    part_label    VARCHAR(60) NOT NULL,          -- label exactly as in the report
    category_id   SMALLINT UNSIGNED NULL,        -- mapped category, if any
    share_pct     DECIMAL(5,2) NOT NULL,
    PRIMARY KEY (pcf_id, part_label),
    CONSTRAINT fk_brk_pcf      FOREIGN KEY (pcf_id)      REFERENCES product_carbon_footprints(pcf_id) ON DELETE CASCADE,
    CONSTRAINT fk_brk_category FOREIGN KEY (category_id) REFERENCES component_categories(category_id),
    CONSTRAINT ck_brk_share CHECK (share_pct BETWEEN 0 AND 100)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 11. ENERGY_PROFILES  (annual electricity use; system or board scope)
-- ---------------------------------------------------------------------
CREATE TABLE energy_profiles (
    profile_id        INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    config_id         INT UNSIGNED NOT NULL,
    scope             ENUM('whole_system','motherboard_only') NOT NULL,
    basis             ENUM('measured','energy_star_tec','pcf_use_assumption','estimated') NULL,
    annual_kwh        DECIMAL(10,2) NULL,
    tested_config_match ENUM('matches','differs','unknown') NOT NULL DEFAULT 'unknown',
    value_state       ENUM('known','zero','not_applicable','unknown') NOT NULL,
    evidence_status   ENUM('manufacturer_verified','third_party_corroborated',
                           'inferred_requires_validation','unverified','not_applicable') NOT NULL,
    source_id         INT UNSIGNED NULL,
    notes             VARCHAR(500) NULL,
    CONSTRAINT fk_ep_config FOREIGN KEY (config_id) REFERENCES hardware_configurations(config_id) ON DELETE CASCADE,
    CONSTRAINT fk_ep_source FOREIGN KEY (source_id) REFERENCES data_sources(source_id),
    CONSTRAINT uq_ep UNIQUE (config_id, scope, basis),
    CONSTRAINT ck_ep_known   CHECK (value_state <> 'known'   OR (annual_kwh IS NOT NULL AND source_id IS NOT NULL)),
    CONSTRAINT ck_ep_unknown CHECK (value_state <> 'unknown' OR annual_kwh IS NULL)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 12. CALCULATION_RUNS + EMISSION_ESTIMATES  (results, reproducible)
-- ---------------------------------------------------------------------
CREATE TABLE calculation_runs (
    run_id            INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    run_at            TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    grid_factor_id    INT UNSIGNED NOT NULL,
    years_of_use      DECIMAL(4,1) NOT NULL,
    pcf_region        VARCHAR(40)  NOT NULL,        -- which PCF region to derive embodied from
    notes             VARCHAR(500) NULL,
    CONSTRAINT fk_run_factor FOREIGN KEY (grid_factor_id) REFERENCES emission_factors(factor_id),
    CONSTRAINT ck_run_years CHECK (years_of_use > 0)
) ENGINE=InnoDB;

CREATE TABLE emission_estimates (
    estimate_id       INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    run_id            INT UNSIGNED NOT NULL,
    config_id         INT UNSIGNED NOT NULL,
    component_id      INT UNSIGNED NULL,            -- NULL = whole-system scope
    phase             ENUM('embodied','operational') NOT NULL,
    scope             ENUM('motherboard','whole_system') NOT NULL,
    kg_value          DECIMAL(12,3) NULL,
    gas_scope         ENUM('CO2','CO2e') NOT NULL,
    value_state       ENUM('known','zero','not_applicable','unknown') NOT NULL,
    evidence_status   ENUM('manufacturer_verified','third_party_corroborated',
                           'inferred_requires_validation','unverified','not_applicable') NOT NULL,
    factor_id         INT UNSIGNED NULL,           -- "used_for"
    pcf_id            INT UNSIGNED NULL,
    profile_id        INT UNSIGNED NULL,
    method            VARCHAR(600) NOT NULL,       -- the formula with the numbers used
    CONSTRAINT fk_est_run       FOREIGN KEY (run_id)       REFERENCES calculation_runs(run_id) ON DELETE CASCADE,
    CONSTRAINT fk_est_config    FOREIGN KEY (config_id)    REFERENCES hardware_configurations(config_id),
    CONSTRAINT fk_est_component FOREIGN KEY (component_id) REFERENCES components(component_id),
    CONSTRAINT fk_est_factor    FOREIGN KEY (factor_id)    REFERENCES emission_factors(factor_id),
    CONSTRAINT fk_est_pcf       FOREIGN KEY (pcf_id)       REFERENCES product_carbon_footprints(pcf_id),
    CONSTRAINT fk_est_profile   FOREIGN KEY (profile_id)   REFERENCES energy_profiles(profile_id),
    CONSTRAINT uq_est UNIQUE (run_id, config_id, phase, scope),
    CONSTRAINT ck_est_known   CHECK (value_state <> 'known'   OR kg_value IS NOT NULL),
    CONSTRAINT ck_est_unknown CHECK (value_state <> 'unknown' OR kg_value IS NULL)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- 13. ASSUMPTIONS + DATA_GAPS  (documentation that lives with the data)
-- ---------------------------------------------------------------------
CREATE TABLE assumptions (
    assumption_id     INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    applies_to        VARCHAR(60)  NOT NULL,       -- 'global' or table:id
    statement         VARCHAR(800) NOT NULL,
    source_id         INT UNSIGNED NULL,
    CONSTRAINT fk_asm_source FOREIGN KEY (source_id) REFERENCES data_sources(source_id)
) ENGINE=InnoDB;

CREATE TABLE data_gaps (
    gap_id            INT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    entity_table      VARCHAR(60)  NOT NULL,
    entity_id         INT UNSIGNED NULL,
    field_name        VARCHAR(60)  NOT NULL,
    status            ENUM('open','resolved') NOT NULL DEFAULT 'open',
    blocks_comparison BOOLEAN NOT NULL DEFAULT FALSE,
    evidence_needed   VARCHAR(600) NOT NULL,
    raised_on         DATE NOT NULL,
    resolved_on       DATE NULL
) ENGINE=InnoDB;

DELIMITER ;

-- ===== 02_seed_data.sql =====
-- =====================================================================
-- 02_seed_data.sql — Phase 1 data with provenance
-- Every value below was retrieved 28–29 Oct 2026. Evidence statuses:
--   manufacturer_verified        = read on the maker's own page/document
--   third_party_corroborated     = maker's data via a third party, or 2+ secondary sources
--   inferred_requires_validation = our own technical inference
--   unverified                   = single secondary source or internally inconsistent
-- =====================================================================
USE mobo_carbon;

-- ---------------------------------------------------------------------
-- Helper procedure: add one specification fact with its source
-- ---------------------------------------------------------------------
DELIMITER //
CREATE PROCEDURE sp_add_spec(
    IN p_component_id INT UNSIGNED, IN p_key VARCHAR(60),
    IN p_num DECIMAL(14,4), IN p_text VARCHAR(300), IN p_unit VARCHAR(30),
    IN p_state VARCHAR(20), IN p_evidence VARCHAR(40),
    IN p_source_code VARCHAR(40), IN p_notes VARCHAR(500))
BEGIN
    INSERT INTO component_specs
        (component_id, spec_key, value_num, value_text, unit, value_state,
         evidence_status, source_id, notes)
    VALUES
        (p_component_id, p_key, p_num, p_text, p_unit, p_state, p_evidence,
         (SELECT source_id FROM data_sources WHERE source_code = p_source_code),
         p_notes);
END //
DELIMITER ;

-- ---------------------------------------------------------------------
-- MANUFACTURERS
-- ---------------------------------------------------------------------
INSERT INTO manufacturers (name, website) VALUES
 ('Dell',   'https://www.dell.com'),
 ('HP',     'https://www.hp.com'),
 ('Lenovo', 'https://www.lenovo.com'),
 ('ASUS',   'https://www.asus.com'),
 ('MSI',    'https://www.msi.com'),
 ('Intel',  'https://www.intel.com');

-- ---------------------------------------------------------------------
-- DATA SOURCES
-- ---------------------------------------------------------------------
INSERT INTO data_sources (source_code, title, publisher, host, source_type, url, publication_date, accessed_on, notes) VALUES
-- Dell
('DELL_MAN_CHIPSET','Dell Pro Tower Plus QBT1250 Owner''s Manual — Chipset','Dell',NULL,'manufacturer_document',
 'https://www.dell.com/support/manuals/en-us/dell-pro-qbt1250-plus-desktop/dell-pro-tower-plus-qbt1250-owners-manual/chipset?guid=guid-642dc450-441c-4a82-894b-f0e48e84c89b&lang=en-us',NULL,'2026-10-29',NULL),
('DELL_MAN_MEMORY','Dell Pro Tower Plus QBT1250 Owner''s Manual — Memory','Dell',NULL,'manufacturer_document',
 'https://www.dell.com/support/manuals/en-us/dell-pro-qbt1250-plus-desktop/dell-pro-tower-plus-qbt1250-owners-manual/memory?guid=guid-e9d2ea83-38a4-431d-803c-96d63c1dbc34&lang=en-us',NULL,'2026-10-29',NULL),
('DELL_MAN_POWER','Dell Pro Tower Plus QBT1250 Owner''s Manual — Power ratings','Dell',NULL,'manufacturer_document',
 'https://www.dell.com/support/manuals/en-us/dell-pro-qbt1250-plus-desktop/dell-pro-tower-plus-qbt1250-owners-manual/power-ratings?guid=guid-75256e01-d28f-4ceb-8cf9-c6a6870a7aab&lang=en-us',NULL,'2026-10-29',NULL),
('DELL_MAN_SPECS','Dell Pro Tower Plus QBT1250 Owner''s Manual — table of contents (M.2 slot 0/1/2 sections)','Dell',NULL,'manufacturer_document',
 'https://www.dell.com/support/manuals/en-us/dell-pro-qbt1250-plus-desktop/dell-pro-tower-plus-qbt1250-owners-manual/specifications-of-dell-pro-tower-plus-qbt1250?guid=guid-7c9f07ce-626e-44ca-be3a-a1fb036413f9&lang=en-us',NULL,'2026-10-29','Slot count inferred from section names, not from a spec table'),
('DELL_STORE','Dell Pro Tower Plus Desktop — Dell US store tech specs','Dell',NULL,'manufacturer_webpage',
 'https://www.dell.com/en-us/shop/desktop-computers/spd/dellprotowerplusqbt1250',NULL,'2026-10-29','One configuration lists "Intel vPro Management Disabled"'),
('DELL_PCF_EU','Dell Pro Tower Plus QBT1250 PCF — Europe (Dell self-reported, via Climatiq)','Dell','Climatiq','third_party_database',
 'https://www.climatiq.io/data/product/dell-technologies-inc-dell-pro-tower-plus-qbt1250-europe-b56f8929-f865-4130-b692-e5efa31cd5aa',NULL,'2026-10-28','Original Dell PCF PDF pending manual download from Dell Product Carbon Footprints portal'),
('DELL_PCF_US','Dell Pro Tower Plus QBT1250 PCF — USA (Dell self-reported, via Climatiq)','Dell','Climatiq','third_party_database',
 'https://www.climatiq.io/data/product/dell-technologies-inc-dell-pro-tower-plus-qbt1250-usa-a4deb757-5a2d-4118-a4e5-645844c3fc31',NULL,'2026-10-28',NULL),
('DELL_PCF_PORTAL','Dell Product Carbon Footprints portal','Dell',NULL,'manufacturer_webpage',
 'https://www.dell.com/en-in/learn/corporate-impact/lp/product-carbon-footprints',NULL,'2026-10-29','Portal identified; product PDF not yet downloaded'),
-- HP
('HP_DS_HPCOM','Datasheet HP EliteDesk 8 Tower G1i Desktop AI PC (c09121525)','HP',NULL,'manufacturer_document',
 'https://h20195.www2.hp.com/v2/GetDocument.aspx?docname=c09121525',NULL,'2026-10-29','Automated fetch blocked by robots.txt; values read from search-index extract of the HP PDF'),
('HP_DS_COPY','Datasheet HP EliteDesk 8 Tower G1i Desktop AI PC (reseller-hosted copy)','HP','iceshop','manufacturer_document',
 'https://cdn.iceshop.nl/objects/mmo_134811070_1759415951_1264_1422832.pdf',NULL,'2026-10-29','HP document hosted by a third party; re-download from hp.com'),
('HP_MSG','Maintenance and Service Guide — HP EliteDesk 8 Tower G1i Desktop AI PC','HP',NULL,'manufacturer_document',
 'https://kaas.hpcloud.hp.com/pdf-public/pdf_12022729_en-US-1.pdf',NULL,'2026-10-29',NULL),
('HP_PCF','Product carbon footprint — HP EliteDesk 8 Tower G1i (07-Apr-2025)','HP','Bechtle','manufacturer_document',
 'https://media.bechtle.com/asrc/180712/1c4b3d4ee288fc9434f5175bf56070570/c3/-/7b76623dc69248f59952adb7687de5a6/hp-elitedesk-8-tower-g1i-u7-16-512gb-co2-information','2025-04-07','2026-10-28','HP document hosted by reseller; extracted percentages are internally inconsistent (see data_gaps)'),
-- Lenovo
('LEN_DS','Lenovo ThinkCentre M90t Gen 6 (12YS000XGE) datasheet','Lenovo','office-discount.de','manufacturer_document',
 'https://assets.office-discount.de/img/21/20/i1569460.pdf',NULL,'2026-10-29','Links to Lenovo PSREF https://psref.lenovo.com/Detail/2590?M=12YS000XGE'),
('ESTAR_LEN','ENERGY STAR certified computers — Lenovo ThinkCentre M90t Gen 6 : 12YR (ID 3999742)','U.S. EPA ENERGY STAR',NULL,'certification_database',
 'https://www.energystar.gov/productfinder/product/certified-computers/details/3999742',NULL,'2026-10-28','Tested config: Core Ultra 9 285, 128 GB'),
-- ASUS
('ASUS_TS','ASUS ExpertCenter B900 Mini Tower (B900MF) — Tech Specs','ASUS',NULL,'manufacturer_webpage',
 'https://www.asus.com/displays-desktops/tower-pcs/expertcenter/asus-expertcenter-b900-mini-tower-b900mf/techspec/',NULL,'2026-10-29','Chipset not listed on this page'),
('ASUS_MANUAL','ASUS B900MF support page / user manual (English, 8 Apr 2025)','ASUS',NULL,'manufacturer_document',
 'https://www.asus.com/displays-desktops/tower-pcs/expertcenter/asus-expertcenter-b900-mini-tower-b900mf/helpdesk_manual?model2Name=B900MF',NULL,'2026-10-29','Located; chipset statement not yet verified in its contents'),
-- Intel
('INTEL_265','Intel Core Ultra 7 Processor 265 — specifications','Intel',NULL,'manufacturer_webpage',
 'https://www.intel.com/content/www/us/en/products/sku/241068/intel-core-ultra-7-processor-265-30m-cache-up-to-5-30-ghz/specifications.html',NULL,'2026-10-29','Checked by researcher on intel.com'),
-- Grid factors
('GEF_RECLIM','India''s Grid Emission Factor: CEA calculation, current values (reclimatize.in)','Reclimatize',NULL,'third_party_article',
 'https://reclimatize.in/india-grid-emission-factor-cea-ccts/',NULL,'2026-10-29','Cites CEA CO2 Baseline Database v21.0'),
('GEF_ZEROCARBON','India Grid Emission Factor 2026 (zerocarbon.org.in)','ZeroCarbon',NULL,'third_party_article',
 'https://zerocarbon.org.in/india-grid-emission-factor',NULL,'2026-10-29','Cites CEA v21.0 and v22.0'),
('CEA_V22_GUIDE','CO2 Baseline Database for the Indian Power Sector — User Guide v22.0','Central Electricity Authority, Govt. of India',NULL,'government_database',
 'https://cea.nic.in/wp-content/uploads/baseline/2026/09/User_Guide__Version_22.0.pdf',NULL,'2026-10-28','Primary source for grid factors; tables not yet extracted'),
('CLIMATIQ_CEA_V20','Climatiq — CEA v20.0 India grid emission factors (data-quality flag)','Central Electricity Authority, Govt. of India','Climatiq','third_party_database',
 'https://www.climatiq.io/data/emission-factor/fdbf66d3-bc22-8f90-a711-799352cec2bb',NULL,'2026-10-24','States CEA factors cover CO2 only (no CH4/N2O)');

-- ---------------------------------------------------------------------
-- COMPONENT CATEGORIES
-- ---------------------------------------------------------------------
INSERT INTO component_categories (code, name, description) VALUES
 ('MOTHERBOARD','Motherboard / system board','OEM system board inside a desktop'),
 ('CPU','Processor',NULL),
 ('RAM','Memory module',NULL),
 ('SSD','Solid-state drive',NULL),
 ('PSU','Power supply unit',NULL),
 ('GPU_INTEGRATED','Integrated graphics','Part of the CPU package — never counted separately'),
 ('GPU_DISCRETE','Discrete graphics card','Not in the Phase 1 reference build');

-- ---------------------------------------------------------------------
-- COMPONENTS
-- ---------------------------------------------------------------------
SET @c_mb  = (SELECT category_id FROM component_categories WHERE code='MOTHERBOARD');
SET @c_cpu = (SELECT category_id FROM component_categories WHERE code='CPU');
SET @c_ram = (SELECT category_id FROM component_categories WHERE code='RAM');
SET @c_ssd = (SELECT category_id FROM component_categories WHERE code='SSD');
SET @c_psu = (SELECT category_id FROM component_categories WHERE code='PSU');
SET @c_igp = (SELECT category_id FROM component_categories WHERE code='GPU_INTEGRATED');
SET @m_dell  = (SELECT manufacturer_id FROM manufacturers WHERE name='Dell');
SET @m_hp    = (SELECT manufacturer_id FROM manufacturers WHERE name='HP');
SET @m_len   = (SELECT manufacturer_id FROM manufacturers WHERE name='Lenovo');
SET @m_asus  = (SELECT manufacturer_id FROM manufacturers WHERE name='ASUS');
SET @m_intel = (SELECT manufacturer_id FROM manufacturers WHERE name='Intel');

INSERT INTO components (category_id, manufacturer_id, model_name, lifecycle_status) VALUES (@c_mb, @m_dell, 'Dell Pro Tower Plus QBT1250 system board', 'active');  SET @mb_dell = LAST_INSERT_ID();
INSERT INTO components (category_id, manufacturer_id, model_name, lifecycle_status) VALUES (@c_mb, @m_hp,   'HP EliteDesk 8 Tower G1i system board', 'active');       SET @mb_hp   = LAST_INSERT_ID();
INSERT INTO components (category_id, manufacturer_id, model_name, lifecycle_status) VALUES (@c_mb, @m_len,  'Lenovo ThinkCentre M90t Gen 6 system board', 'active');  SET @mb_len  = LAST_INSERT_ID();
INSERT INTO components (category_id, manufacturer_id, model_name, lifecycle_status) VALUES (@c_mb, @m_asus, 'ASUS ExpertCenter B900MF system board', 'active');       SET @mb_asus = LAST_INSERT_ID();

INSERT INTO components (category_id, manufacturer_id, model_name, lifecycle_status) VALUES (@c_cpu, @m_intel, 'Intel Core Ultra 7 Processor 265', 'active'); SET @cpu = LAST_INSERT_ID();
INSERT INTO components (category_id, manufacturer_id, model_name, lifecycle_status) VALUES (@c_igp, @m_intel, 'Intel Graphics (integrated in Core Ultra 7 265)', 'active'); SET @igpu = LAST_INSERT_ID();
INSERT INTO components (category_id, manufacturer_id, model_name, lifecycle_status, notes) VALUES (@c_ram, NULL, '16 GB DDR5-5600 UDIMM (1 x 16 GB)', 'unknown', 'Reference spec; module vendor varies by build'); SET @ram = LAST_INSERT_ID();
INSERT INTO components (category_id, manufacturer_id, model_name, lifecycle_status, notes) VALUES (@c_ssd, NULL, '512 GB M.2 2280 NVMe PCIe 4.0 SSD', 'unknown', 'Reference spec; drive vendor varies by build'); SET @ssd = LAST_INSERT_ID();
INSERT INTO components (category_id, manufacturer_id, model_name, lifecycle_status) VALUES (@c_psu, @m_dell, 'Dell 260 W Bronze internal PSU', 'active'); SET @psu_dell = LAST_INSERT_ID();
INSERT INTO components (category_id, manufacturer_id, model_name, lifecycle_status) VALUES (@c_psu, @m_hp,   'HP 280 W internal PSU (up to 92% efficiency)', 'active'); SET @psu_hp = LAST_INSERT_ID();
INSERT INTO components (category_id, manufacturer_id, model_name, lifecycle_status, notes) VALUES (@c_psu, @m_len,  'Lenovo M90t Gen 6 internal PSU (rating not yet verified)', 'unknown', 'Placeholder until PSREF is checked'); SET @psu_len = LAST_INSERT_ID();
INSERT INTO components (category_id, manufacturer_id, model_name, lifecycle_status, notes) VALUES (@c_psu, @m_asus, 'ASUS B900MF internal PSU (option not yet selected)', 'unknown', 'Options: 180 W Bronze / 330 W Platinum / 500 W Platinum'); SET @psu_asus = LAST_INSERT_ID();

-- ---------------------------------------------------------------------
-- MOTHERBOARD STRUCTURED FIELDS (each backed by component_specs below)
-- ---------------------------------------------------------------------
INSERT INTO motherboards (component_id, socket, chipset, form_factor, memory_type, dimm_slots, max_memory_gb, m2_storage_slots, pcie_max_gen, vpro_support) VALUES
 (@mb_dell, 'LGA1851', 'Q870', 'OEM proprietary', 'DDR5', 4, 128, 3,    NULL, 'config_dependent'),
 (@mb_hp,   'LGA1851', 'Q870', 'OEM proprietary', 'DDR5', 4, 128, 3,    5,    'yes'),
 (@mb_len,  'LGA1851', 'Q870', 'OEM proprietary', 'DDR5', 4, 128, 3,    NULL, 'yes'),
 (@mb_asus, 'LGA1851', NULL,   'OEM proprietary', 'DDR5', 4, 128, 2,    4,    'yes');

-- ---------------------------------------------------------------------
-- SPECIFICATION FACTS WITH PROVENANCE
-- sp_add_spec(component, key, num, text, unit, state, evidence, source_code, notes)
-- ---------------------------------------------------------------------
-- Dell board
CALL sp_add_spec(@mb_dell,'chipset',NULL,'Intel Q870',NULL,'known','manufacturer_verified','DELL_MAN_CHIPSET',NULL);
CALL sp_add_spec(@mb_dell,'chipset_pcie_max_gen',4,NULL,'gen','known','manufacturer_verified','DELL_MAN_CHIPSET','"PCIe bus: Up to Gen4" in chipset table; slot generation not stated');
CALL sp_add_spec(@mb_dell,'socket',NULL,'LGA1851',NULL,'known','inferred_requires_validation','INTEL_265','Inferred: manual lists Core Ultra 5/7/9 support; Intel states FCLGA1851');
CALL sp_add_spec(@mb_dell,'memory_type',NULL,'DDR5',NULL,'known','manufacturer_verified','DELL_MAN_MEMORY',NULL);
CALL sp_add_spec(@mb_dell,'dimm_slots',4,NULL,'slots','known','manufacturer_verified','DELL_MAN_MEMORY','Four UDIMM slots');
CALL sp_add_spec(@mb_dell,'max_memory_gb',128,NULL,'GB','known','manufacturer_verified','DELL_MAN_MEMORY',NULL);
CALL sp_add_spec(@mb_dell,'max_memory_speed',5600,NULL,'MT/s','known','manufacturer_verified','DELL_MAN_MEMORY','4400 MT/s with 4 x 32 GB');
CALL sp_add_spec(@mb_dell,'m2_storage_slots',3,NULL,'slots','known','inferred_requires_validation','DELL_MAN_SPECS','Manual has M.2 slot 0, 1, 2 sections; slot 1 is 2230 only');
CALL sp_add_spec(@mb_dell,'vpro_support',NULL,'config_dependent',NULL,'known','manufacturer_verified','DELL_STORE','A Dell store config shows "Intel vPro Management Disabled"');
CALL sp_add_spec(@mb_dell,'form_factor',NULL,'OEM proprietary',NULL,'known','inferred_requires_validation','DELL_MAN_SPECS','OEM system board; not sold separately');
CALL sp_add_spec(@mb_dell,'psu_options',NULL,'260 W Bronze; 360 W Platinum; 500 W Platinum',NULL,'known','manufacturer_verified','DELL_MAN_POWER',NULL);

-- HP board
CALL sp_add_spec(@mb_hp,'chipset',NULL,'Intel Q870 (vPro)',NULL,'known','third_party_corroborated','HP_DS_COPY','HP datasheet, reseller-hosted copy');
CALL sp_add_spec(@mb_hp,'socket',NULL,'LGA1851',NULL,'known','inferred_requires_validation','INTEL_265','Inferred from Core Ultra Series 2 support');
CALL sp_add_spec(@mb_hp,'memory_type',NULL,'DDR5',NULL,'known','manufacturer_verified','HP_MSG',NULL);
CALL sp_add_spec(@mb_hp,'dimm_slots',4,NULL,'slots','known','manufacturer_verified','HP_MSG','Four memory sockets, two per channel');
CALL sp_add_spec(@mb_hp,'dimm_slots',4,NULL,'slots','known','manufacturer_verified','HP_DS_HPCOM','Corroboration');
CALL sp_add_spec(@mb_hp,'max_memory_gb',128,NULL,'GB','known','manufacturer_verified','HP_MSG',NULL);
CALL sp_add_spec(@mb_hp,'m2_storage_slots',3,NULL,'slots','known','third_party_corroborated','HP_DS_COPY','3 M.2 2280 storage + 1 M.2 2230 WLAN');
CALL sp_add_spec(@mb_hp,'pcie_max_gen',5,NULL,'gen','known','third_party_corroborated','HP_DS_COPY','1 PCIe 5 x16 slot listed');
CALL sp_add_spec(@mb_hp,'vpro_support',NULL,'yes',NULL,'known','third_party_corroborated','HP_DS_COPY','Chipset listed as "Intel Q870 (vPro)"');
CALL sp_add_spec(@mb_hp,'form_factor',NULL,'OEM proprietary',NULL,'known','inferred_requires_validation','HP_MSG','OEM system board');
CALL sp_add_spec(@mb_hp,'psu_options',NULL,'280 W; 400 W; 500 W internal, up to 92% efficiency',NULL,'known','manufacturer_verified','HP_MSG',NULL);

-- Lenovo board
CALL sp_add_spec(@mb_len,'chipset',NULL,'Intel Q870',NULL,'known','third_party_corroborated','LEN_DS','Lenovo datasheet via reseller host; verify on PSREF');
CALL sp_add_spec(@mb_len,'socket',NULL,'LGA1851',NULL,'known','inferred_requires_validation','INTEL_265','Inferred from Core Ultra 7 265 option');
CALL sp_add_spec(@mb_len,'memory_type',NULL,'DDR5',NULL,'known','third_party_corroborated','LEN_DS',NULL);
CALL sp_add_spec(@mb_len,'dimm_slots',4,NULL,'slots','known','third_party_corroborated','LEN_DS','Four DDR5 UDIMM slots, dual-channel');
CALL sp_add_spec(@mb_len,'max_memory_gb',128,NULL,'GB','known','third_party_corroborated','LEN_DS',NULL);
CALL sp_add_spec(@mb_len,'m2_storage_slots',3,NULL,'slots','known','third_party_corroborated','LEN_DS','Up to six drives incl. 3x M.2 SSD');
CALL sp_add_spec(@mb_len,'vpro_support',NULL,'yes',NULL,'known','third_party_corroborated','LEN_DS','Config 12YS000XGE');
CALL sp_add_spec(@mb_len,'form_factor',NULL,'OEM proprietary',NULL,'known','inferred_requires_validation','LEN_DS','OEM system board');

-- ASUS board
CALL sp_add_spec(@mb_asus,'chipset',NULL,NULL,NULL,'unknown','unverified',NULL,'Not on ASUS tech-spec page; do NOT infer from vPro or from B900SF');
CALL sp_add_spec(@mb_asus,'socket',NULL,'LGA1851',NULL,'known','inferred_requires_validation','INTEL_265','Inferred from Core Ultra 7 265 option');
CALL sp_add_spec(@mb_asus,'memory_type',NULL,'DDR5',NULL,'known','manufacturer_verified','ASUS_TS',NULL);
CALL sp_add_spec(@mb_asus,'dimm_slots',4,NULL,'slots','known','manufacturer_verified','ASUS_TS','4x DDR5 U-DIMM');
CALL sp_add_spec(@mb_asus,'max_memory_gb',128,NULL,'GB','known','manufacturer_verified','ASUS_TS',NULL);
CALL sp_add_spec(@mb_asus,'m2_storage_slots',2,NULL,'slots','known','manufacturer_verified','ASUS_TS','2x M.2 2280 storage + 1x M.2 WiFi');
CALL sp_add_spec(@mb_asus,'pcie_max_gen',4,NULL,'gen','known','manufacturer_verified','ASUS_TS','1x PCIe 4.0 x16, 2x PCIe 3.0 x1');
CALL sp_add_spec(@mb_asus,'vpro_support',NULL,'yes',NULL,'known','manufacturer_verified','ASUS_TS','vPro listed on every CPU option');
CALL sp_add_spec(@mb_asus,'form_factor',NULL,'OEM proprietary',NULL,'known','inferred_requires_validation','ASUS_TS','OEM system board in 15 L mini tower');
CALL sp_add_spec(@mb_asus,'psu_options',NULL,'180 W Bronze; 330 W Platinum; 500 W Platinum',NULL,'known','manufacturer_verified','ASUS_TS',NULL);

-- CPU (shared by all four builds)
CALL sp_add_spec(@cpu,'socket',NULL,'FCLGA1851',NULL,'known','manufacturer_verified','INTEL_265',NULL);
CALL sp_add_spec(@cpu,'base_power',65,NULL,'W','known','manufacturer_verified','INTEL_265','Processor Base Power');
CALL sp_add_spec(@cpu,'max_turbo_power',182,NULL,'W','known','manufacturer_verified','INTEL_265',NULL);
CALL sp_add_spec(@cpu,'cores',20,NULL,'cores','known','manufacturer_verified','INTEL_265',NULL);
CALL sp_add_spec(@cpu,'threads',20,NULL,'threads','known','manufacturer_verified','INTEL_265',NULL);
CALL sp_add_spec(@cpu,'max_turbo_frequency',5.3,NULL,'GHz','known','manufacturer_verified','INTEL_265',NULL);
CALL sp_add_spec(@cpu,'vpro_eligibility',NULL,'Intel vPro Enterprise',NULL,'known','manufacturer_verified','INTEL_265',NULL);

-- PSUs
CALL sp_add_spec(@psu_dell,'rated_output',260,NULL,'W','known','manufacturer_verified','DELL_MAN_POWER','Type: 260 W, Bronze');
CALL sp_add_spec(@psu_hp,'rated_output',280,NULL,'W','known','manufacturer_verified','HP_MSG',NULL);
CALL sp_add_spec(@psu_hp,'efficiency_max_pct',92,NULL,'%','known','manufacturer_verified','HP_DS_HPCOM','"up to 92% efficiency"; Platinum rating for 280 W not confirmed');
CALL sp_add_spec(@psu_len,'rated_output',NULL,NULL,'W','unknown','unverified',NULL,'Check Lenovo PSREF');
CALL sp_add_spec(@psu_asus,'rated_output',NULL,NULL,'W','unknown','unverified',NULL,'Reference PSU option not chosen');

-- ---------------------------------------------------------------------
-- HARDWARE CONFIGURATIONS (reference build: Core Ultra 7 265, 16 GB, 512 GB, iGPU)
-- ---------------------------------------------------------------------
INSERT INTO hardware_configurations (config_code, system_manufacturer_id, system_model, motherboard_id, chassis_type, in_comparison, selection_rationale) VALUES
 ('DELL-QBT1250', @m_dell, 'Dell Pro Tower Plus QBT1250',   @mb_dell, 'Tower',      TRUE, 'Q870 business tower, Core Ultra 7 265 option'),
 ('HP-ED8-G1I',   @m_hp,   'HP EliteDesk 8 Tower G1i',      @mb_hp,   'Tower',      TRUE, 'Q870 business tower, Core Ultra 7 265 option'),
 ('LEN-M90T-G6',  @m_len,  'Lenovo ThinkCentre M90t Gen 6', @mb_len,  'Tower',      TRUE, 'Q870 business tower, Core Ultra 7 265 option'),
 ('ASUS-B900MF',  @m_asus, 'ASUS ExpertCenter B900MF',      @mb_asus, 'Mini tower', TRUE, 'Business mini tower with vPro Core Ultra 7 265; chipset unverified');

SET @cf_dell = (SELECT config_id FROM hardware_configurations WHERE config_code='DELL-QBT1250');
SET @cf_hp   = (SELECT config_id FROM hardware_configurations WHERE config_code='HP-ED8-G1I');
SET @cf_len  = (SELECT config_id FROM hardware_configurations WHERE config_code='LEN-M90T-G6');
SET @cf_asus = (SELECT config_id FROM hardware_configurations WHERE config_code='ASUS-B900MF');

-- Bill of materials (identical reference build; boards and PSUs differ)
INSERT INTO configuration_components (config_id, component_id, quantity, inclusion, in_system_boundary, notes) VALUES
 (@cf_dell, @mb_dell, 1,'standard',TRUE,NULL),(@cf_dell, @cpu,1,'standard',TRUE,NULL),(@cf_dell, @ram,1,'standard',TRUE,NULL),
 (@cf_dell, @ssd,1,'standard',TRUE,NULL),(@cf_dell, @psu_dell,1,'standard',TRUE,'Base PSU option'),
 (@cf_dell, @igpu,1,'integrated',FALSE,'Inside CPU package — counting it would double count'),
 (@cf_hp, @mb_hp,1,'standard',TRUE,NULL),(@cf_hp, @cpu,1,'standard',TRUE,NULL),(@cf_hp, @ram,1,'standard',TRUE,NULL),
 (@cf_hp, @ssd,1,'standard',TRUE,NULL),(@cf_hp, @psu_hp,1,'standard',TRUE,'Smallest PSU option'),
 (@cf_hp, @igpu,1,'integrated',FALSE,'Inside CPU package'),
 (@cf_len, @mb_len,1,'standard',TRUE,NULL),(@cf_len, @cpu,1,'standard',TRUE,NULL),(@cf_len, @ram,1,'standard',TRUE,NULL),
 (@cf_len, @ssd,1,'standard',TRUE,NULL),(@cf_len, @psu_len,1,'standard',TRUE,'Rating unverified'),
 (@cf_len, @igpu,1,'integrated',FALSE,'Inside CPU package'),
 (@cf_asus, @mb_asus,1,'standard',TRUE,NULL),(@cf_asus, @cpu,1,'standard',TRUE,NULL),(@cf_asus, @ram,1,'standard',TRUE,NULL),
 (@cf_asus, @ssd,1,'standard',TRUE,NULL),(@cf_asus, @psu_asus,1,'standard',TRUE,'Option not chosen'),
 (@cf_asus, @igpu,1,'integrated',FALSE,'Inside CPU package');

-- ---------------------------------------------------------------------
-- EMISSION FACTORS (grid, India). CEA factors are CO2-only.
-- ---------------------------------------------------------------------
INSERT INTO emission_factors (factor_code, factor_kind, value, unit, gas_scope, method, geography, reference_period, value_state, evidence_status, source_id, notes) VALUES
 ('IN_CEA_WAEF_FY2425','grid_intensity',0.710,'kg CO2/kWh','CO2','weighted_average','India (all-India grid)','FY2024-25','known','third_party_corroborated',
   (SELECT source_id FROM data_sources WHERE source_code='GEF_RECLIM'),'CEA v21.0 value; corroborated by zerocarbon.org.in; verify in CEA user guide'),
 ('IN_CEA_WAEF_FY2526','grid_intensity',0.779,'kg CO2/kWh','CO2','weighted_average','India (all-India grid)','FY2025-26','known','unverified',
   (SELECT source_id FROM data_sources WHERE source_code='GEF_ZEROCARBON'),'CEA v22.0 per a single secondary source'),
 ('IN_CEA_OM_FY2425','grid_intensity',0.961,'kg CO2/kWh','CO2','simple_operating_margin','India (all-India grid)','FY2024-25','known','unverified',
   (SELECT source_id FROM data_sources WHERE source_code='GEF_ZEROCARBON'),'Marginal-type factor; for sensitivity only');

-- ---------------------------------------------------------------------
-- WHOLE-DEVICE PRODUCT CARBON FOOTPRINTS (reference only)
-- ---------------------------------------------------------------------
INSERT INTO product_carbon_footprints (config_id, region_of_use, pcf_config_text, config_match, lifetime_years, annual_energy_kwh, total_kg_co2e, total_includes_credits, evidence_status, source_id, notes) VALUES
 (@cf_dell,'Europe','Core Ultra 5 225, 8 GB DRAM, 256 GB SSD, 5.73 kg','differs',4,43.2,184,'no','third_party_corroborated',
   (SELECT source_id FROM data_sources WHERE source_code='DELL_PCF_EU'),'184 = 109+57+11+7; credits of -17 reported separately'),
 (@cf_dell,'USA','Core Ultra 5 225, 8 GB DRAM, 256 GB SSD, 5.73 kg','differs',4,43.2,207,'no','third_party_corroborated',
   (SELECT source_id FROM data_sources WHERE source_code='DELL_PCF_US'),NULL),
 (@cf_hp,'Europe','Most common configuration; 1x16 GB, 512 GB','unknown',5,78.1,186,'unknown','third_party_corroborated',
   (SELECT source_id FROM data_sources WHERE source_code='HP_PCF'),'Estimated range 160–210'),
 (@cf_hp,'North America','Most common configuration; 1x16 GB, 512 GB','unknown',5,78.1,205,'unknown','third_party_corroborated',
   (SELECT source_id FROM data_sources WHERE source_code='HP_PCF'),'Estimated range 169–253'),
 (@cf_hp,'Asia Pacific','Most common configuration; 1x16 GB, 512 GB','unknown',5,78.1,248,'unknown','third_party_corroborated',
   (SELECT source_id FROM data_sources WHERE source_code='HP_PCF'),'Estimated range 220–280');

-- Stages
INSERT INTO pcf_stages (pcf_id, stage, kg_co2e, share_pct)
SELECT p.pcf_id, s.stage, s.kg, s.pct
FROM product_carbon_footprints p
JOIN (
  SELECT 'DELL-QBT1250' cc,'Europe' rg,'manufacturing' stage,109 kg,59.24 pct UNION ALL
  SELECT 'DELL-QBT1250','Europe','use',57,30.98 UNION ALL
  SELECT 'DELL-QBT1250','Europe','distribution',11,5.98 UNION ALL
  SELECT 'DELL-QBT1250','Europe','end_of_life',7,3.80 UNION ALL
  SELECT 'DELL-QBT1250','Europe','credits',-17,NULL UNION ALL
  SELECT 'DELL-QBT1250','USA','manufacturing',109,52.66 UNION ALL
  SELECT 'DELL-QBT1250','USA','use',83,40.10 UNION ALL
  SELECT 'DELL-QBT1250','USA','distribution',8,3.86 UNION ALL
  SELECT 'DELL-QBT1250','USA','end_of_life',7,3.38 UNION ALL
  SELECT 'DELL-QBT1250','USA','credits',-17,NULL UNION ALL
  SELECT 'HP-ED8-G1I','Europe','manufacturing',NULL,66 UNION ALL
  SELECT 'HP-ED8-G1I','Europe','use',NULL,24 UNION ALL
  SELECT 'HP-ED8-G1I','North America','manufacturing',NULL,66 UNION ALL
  SELECT 'HP-ED8-G1I','North America','use',NULL,32 UNION ALL
  SELECT 'HP-ED8-G1I','Asia Pacific','manufacturing',NULL,66 UNION ALL
  SELECT 'HP-ED8-G1I','Asia Pacific','use',NULL,54
) s ON s.rg = p.region_of_use
JOIN hardware_configurations h ON h.config_id = p.config_id AND h.config_code = s.cc;

-- HP manufacturing breakdown (identical across regions in the report)
INSERT INTO pcf_manufacturing_breakdown (pcf_id, part_label, category_id, share_pct)
SELECT p.pcf_id, b.lbl, (SELECT category_id FROM component_categories WHERE code = b.cat), b.pct
FROM product_carbon_footprints p
JOIN hardware_configurations h ON h.config_id = p.config_id AND h.config_code = 'HP-ED8-G1I'
CROSS JOIN (
  SELECT 'Main board and other boards' lbl,'MOTHERBOARD' cat,51 pct UNION ALL
  SELECT 'Solid state drive (SSD)','SSD',43 UNION ALL
  SELECT 'Power supply unit & external cables','PSU',10 UNION ALL
  SELECT 'Batteries',NULL,6 UNION ALL
  SELECT 'Chassis',NULL,3 UNION ALL
  SELECT 'Packaging',NULL,2
) b;

-- ---------------------------------------------------------------------
-- ENERGY PROFILES
-- ---------------------------------------------------------------------
INSERT INTO energy_profiles (config_id, scope, basis, annual_kwh, tested_config_match, value_state, evidence_status, source_id, notes) VALUES
 (@cf_dell,'whole_system','pcf_use_assumption',43.2,'differs','known','third_party_corroborated',(SELECT source_id FROM data_sources WHERE source_code='DELL_PCF_EU'),'Dell PCF modelling assumption (Core Ultra 5 225 config)'),
 (@cf_hp,  'whole_system','pcf_use_assumption',78.1,'unknown','known','third_party_corroborated',(SELECT source_id FROM data_sources WHERE source_code='HP_PCF'),'HP PCF modelling assumption'),
 (@cf_len, 'whole_system','energy_star_tec',100.2,'differs','known','manufacturer_verified',(SELECT source_id FROM data_sources WHERE source_code='ESTAR_LEN'),'ENERGY STAR TEC; tested Core Ultra 9 285, 128 GB'),
 (@cf_asus,'whole_system',NULL,NULL,'unknown','unknown','unverified',NULL,'No ENERGY STAR record or PCF found yet'),
 (@cf_dell,'motherboard_only',NULL,NULL,'unknown','unknown','unverified',NULL,'Not published; requires measurement'),
 (@cf_hp,  'motherboard_only',NULL,NULL,'unknown','unknown','unverified',NULL,'Not published; requires measurement'),
 (@cf_len, 'motherboard_only',NULL,NULL,'unknown','unknown','unverified',NULL,'Not published; requires measurement'),
 (@cf_asus,'motherboard_only',NULL,NULL,'unknown','unknown','unverified',NULL,'Not published; requires measurement');

-- ---------------------------------------------------------------------
-- ASSUMPTIONS
-- ---------------------------------------------------------------------
INSERT INTO assumptions (applies_to, statement, source_id) VALUES
 ('global','Comparison unit: one desktop system built around each OEM motherboard; the motherboard is a recorded component of that system.',NULL),
 ('global','Reference build: Intel Core Ultra 7 265, 1 x 16 GB DDR5-5600, 512 GB NVMe SSD, integrated graphics, no discrete GPU.',NULL),
 ('global','Integrated graphics is part of the CPU package and is excluded from the boundary to avoid double counting.',NULL),
 ('global','Whole-device PCFs are reference data only and are never added to component-level estimates.',NULL),
 ('global','Operational results using CEA factors are kg CO2 (not CO2e) because CEA factors exclude CH4 and N2O.',(SELECT source_id FROM data_sources WHERE source_code='CLIMATIQ_CEA_V20')),
 ('global','Board embodied carbon derived from a PCF uses the label "Main board and other boards", so it is an upper bound for the motherboard alone.',(SELECT source_id FROM data_sources WHERE source_code='HP_PCF')),
 ('global','The same years of use is applied to every configuration in a calculation run, instead of each PCF''s own lifetime.',NULL);

-- ---------------------------------------------------------------------
-- DATA GAPS
-- ---------------------------------------------------------------------
INSERT INTO data_gaps (entity_table, entity_id, field_name, blocks_comparison, evidence_needed, raised_on) VALUES
 ('motherboards',@mb_asus,'chipset',TRUE,'Explicit chipset statement in ASUS B900MF manual/service documentation or from ASUS','2026-10-29'),
 ('pcf_manufacturing_breakdown',NULL,'HP share_pct',TRUE,'HP PCF breakdown sums to 115% as extracted; open the HP PDF and re-read the percentages','2026-10-29'),
 ('pcf_stages',NULL,'HP share_pct',FALSE,'HP stage shares inconsistent (APAC 66% + 54% > 100%); re-read original PDF','2026-10-29'),
 ('product_carbon_footprints',NULL,'Dell PCF original',FALSE,'Download original Dell PCF PDF from Dell Product Carbon Footprints portal and record boundary, functional unit, year','2026-10-29'),
 ('product_carbon_footprints',NULL,'Dell board share',TRUE,'Dell PCF manufacturing breakdown by part (mainboard share) needed for board embodied carbon','2026-10-29'),
 ('product_carbon_footprints',NULL,'Lenovo PCF',TRUE,'Lenovo PCF for M90t Gen 6 with mainboard share','2026-10-29'),
 ('product_carbon_footprints',NULL,'ASUS PCF',TRUE,'ASUS PCF / LCA for B900MF with mainboard share','2026-10-29'),
 ('energy_profiles',NULL,'ASUS whole_system',TRUE,'ENERGY STAR record or ASUS PCF energy demand for B900MF','2026-10-29'),
 ('energy_profiles',NULL,'motherboard_only (all)',TRUE,'Motherboard-only electricity: requires measurement (see literature review, Direction B)','2026-10-29'),
 ('emission_factors',NULL,'IN_CEA_WAEF_FY2425',FALSE,'Confirm 0.710 in CEA CO2 Baseline Database v21.0/v22.0 user guide tables','2026-10-29'),
 ('components',@psu_len,'rated_output',FALSE,'Lenovo PSREF PSU rating for reference config','2026-10-29'),
 ('components',@psu_asus,'rated_output',FALSE,'Choose ASUS reference PSU option (180/330/500 W)','2026-10-29'),
 ('motherboards',NULL,'socket (all)',FALSE,'OEM documents do not state the socket; currently inferred from CPU support','2026-10-29'),
 ('motherboards',@mb_dell,'m2_storage_slots',FALSE,'Confirm M.2 count from Dell manual Internal slots table','2026-10-29'),
 ('data_sources',NULL,'HP datasheet',FALSE,'Re-download HP datasheet from hp.com (current copy is reseller-hosted)','2026-10-29'),
 ('data_sources',NULL,'Lenovo PSREF',FALSE,'Verify Lenovo specs on psref.lenovo.com','2026-10-29');

DELIMITER ;

-- ===== 03_calculations.sql =====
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

DELIMITER ;

-- ===== 04_comparison_views.sql =====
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

DELIMITER ;

-- ===== 06_psu_usage_carbon_cost.sql =====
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

DELIMITER ;

-- ===== 08_component_power_model.sql =====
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

DELIMITER ;

-- ===== 09_tests.sql =====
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

DELIMITER ;

-- ===== 10_store_run.sql =====
-- 10_store_run.sql: store the corrected run (this becomes "stored run 1" in a fresh install)
USE mobo_carbon;
CALL sp_store_model_run('Corrected run: 6 W PCH design reference enters the high sum unscaled (Sec. III-E)');
SELECT * FROM v_model_run_status;
SELECT config_code, parts, typ_cov, max_cov, p_low, p_typ_partial, p_high_partial, p_typ_total, p_high_total FROM v_model_latest ORDER BY config_code;
SELECT * FROM v_lan_difference;
SELECT * FROM v_lan_union;

DELIMITER ;

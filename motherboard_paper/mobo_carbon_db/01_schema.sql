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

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

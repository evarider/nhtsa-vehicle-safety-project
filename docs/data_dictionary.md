# Data Dictionary: NHTSA Vehicle Complaints and Recalls (database `adbms_nhtsa`)

**Sources:** `FLAT_CMPL.txt` (complaints, 51 tab-separated fields, 2,277,123 rows, received 1995-01-01 to 2026-12-10) and
`FLAT_RCL_POST_2010.txt` (recalls, 29 tab-separated fields, 249,324 rows, 15,483 campaigns, 2010-01-01 to 2026-12-10),
both from the NHTSA data downloads page. Field meanings come from NHTSA's `CMPL.txt` and `RCL.txt` layout files.
All dates in the source are `YYYYMMDD` text.

**Layers:** `stg` (raw text, never altered) -> `nhtsa` (clean, normalised). Row counts reconcile at every step
(see `stg.load_log`). Every cleaning rule is recorded in `nhtsa.transformation_log`.

## 1. Tables in schema `nhtsa`

| Table | Rows | Purpose |
|---|---|---|
| `complaint` | 2,277,123 | One row per consumer complaint (main fact table) |
| `complaint_narrative` | 2,277,084 | Free-text description, split out to keep `complaint` narrow |
| `complaint_tire` | 41,763 | Tire details (only tire complaints) |
| `complaint_child_seat` | 15,476 | Child-seat details (only child-restraint complaints) |
| `recall_campaign` | 15,483 | One row per NHTSA recall campaign |
| `recall_affected` | 116,216 | Campaign x vehicle model x component (duplicates collapsed) |
| `vehicle_model` | 67,200 | Distinct make + model + model year (links complaints to recalls) |
| `make` | 3,084 | Vehicle/equipment makes |
| `manufacturer` | 2,925 | Manufacturers named in either file |
| `component` | 914 | Component hierarchy (system > sub-system > part), self-referencing |
| `us_state` | 59 | Valid state/territory/military codes |
| `cmpl_source` | 15 | Complaint source codes and meanings |
| `complaint_audit` | grows | Audit trail written by trigger (script 09) |
| `transformation_log` | 20 | Every cleaning rule with rows affected |
| `mv_make_year_summary` (materialized view) | 10,890 | Pre-aggregated complaints per make and year |
| `v_complaint_detail`, `v_make_year_summary`, `v_recall_coverage` (views) | - | Convenience views used by the queries |

## 2. Column dictionary

### `complaint`
| Column | Type | Null? | Source field | Description / rule |
|---|---|---|---|---|
| `cmplid` | INTEGER, PK | no | CMPLID (1) | NHTSA complaint number |
| `odino` | VARCHAR(9) | yes | ODINO (2) | NHTSA reference number, may repeat |
| `model_id` | INTEGER, FK | no | MAKETXT, MODELTXT, YEARTXT (4-6) | Vehicle make/model/year -> `vehicle_model` |
| `manufacturer_id` | INTEGER, FK | yes | MFR_NAME (3) | -> `manufacturer` |
| `component_id` | INTEGER, FK | yes | COMPDESC (12) | Failed component -> `component` (leaf of the path) |
| `source_code` | VARCHAR(4), FK | yes | CMPL_TYPE (21) | How the complaint reached NHTSA -> `cmpl_source`; unknown codes -> NULL |
| `prod_type` | CHAR(1) | yes | PROD_TYPE (46) | V vehicle, T tire, E equipment, C child restraint |
| `consumer_state` | CHAR(2), FK | yes | STATE (14) | Consumer's state; invalid codes -> NULL |
| `city` | VARCHAR(30) | yes | CITY (13) | Consumer's city (free text) |
| `fail_date` | DATE | yes | FAILDATE (8) | Incident date; NULL if blank, before 1950, or after received date |
| `received_date` | DATE | no | LDATE (17) | Date NHTSA received the complaint |
| `date_added` | DATE | yes | DATEA (16) | Date added to NHTSA's file |
| `crash` | BOOLEAN | no | CRASH (7) | Vehicle involved in a crash (blank = false) |
| `fire` | BOOLEAN | no | FIRE (9) | Vehicle involved in a fire (blank = false) |
| `medical_attn` | BOOLEAN | no | MEDICAL_ATTN (48) | Medical attention required |
| `vehicle_towed` | BOOLEAN | no | VEHICLES_TOWED_YN (49) | Vehicle was towed |
| `injured` | SMALLINT | yes | INJURED (10) | People injured; values of 90+ (placeholders, 99 = field maximum) -> NULL |
| `deaths` | SMALLINT | yes | DEATHS (11) | People killed; values of 40+ (placeholders) -> NULL |
| `miles` | INTEGER | yes | MILES (18) | Mileage at failure; 0, non-numeric or above 500,000 -> NULL |
| `occurrences` | SMALLINT | yes | OCCURENCES (19) | Number of occurrences |
| `vin` | VARCHAR(11) | yes | VIN (15) | Partial VIN (first 11 characters) |
| `num_cyls` | SMALLINT | yes | NUM_CYLS (27) | Number of cylinders |
| `drive_train` | VARCHAR(4) | yes | DRIVE_TRAIN (28) | AWD, 4WD, FWD, RWD |
| `fuel_type` | VARCHAR(4) | yes | FUEL_TYPE (30) | BF bifuel, CN CNG/LPG, DS diesel, GS gas, HE hybrid electric |
| `trans_type` | VARCHAR(4) | yes | TRANS_TYPE (31) | AUTO, MAN |
| `veh_speed` | SMALLINT | yes | VEH_SPEED (32) | Vehicle speed at incident |

### `complaint_narrative`
| Column | Type | Description |
|---|---|---|
| `cmplid` | INTEGER, PK/FK | Complaint (CDESCR, field 20); only non-blank descriptions stored |
| `description` | TEXT | Free-text description written by the consumer or NHTSA staff |

### `complaint_tire`
| Column | Type | Source | Description |
|---|---|---|---|
| `cmplid` | INTEGER, PK/FK | - | Complaint |
| `dot_code` | VARCHAR(20) | DOT (33) | DOT tire identifier |
| `tire_size` | VARCHAR(30) | TIRE_SIZE (34) | Tire size |
| `tire_location` | VARCHAR(4) | LOC_OF_TIRE (35) | FSW driver front, DSR driver rear, FTR passenger front, PSR passenger rear, SPR spare |
| `failure_type` | VARCHAR(4) | TIRE_FAIL_TYPE (36) | BST blister, BLW blowout, TTL crack, OFR out of round, TSW puncture, TTR road hazard, TSP tread separation |
| `repaired` | BOOLEAN | REPAIRED_YN (47) | Defective tire was repaired |

### `complaint_child_seat`
| Column | Type | Source | Description |
|---|---|---|---|
| `cmplid` | INTEGER, PK/FK | - | Complaint |
| `seat_type` | VARCHAR(4) | SEAT_TYPE (39) | B booster, C convertible, I infant, IN integrated, TD toddler |
| `restraint_type` | VARCHAR(4) | RESTRAINT_TYPE (40) | A vehicle safety belt, B LATCH system |

### `vehicle_model`, `make`, `manufacturer`
| Table.Column | Type | Description |
|---|---|---|
| `make.make_id` / `make_name` | SERIAL PK / VARCHAR(50) UNIQUE | Make, trimmed and upper-cased (blank -> `UNKNOWN`) |
| `manufacturer.manufacturer_id` / `manufacturer_name` | SERIAL PK / VARCHAR(100) UNIQUE | Manufacturer name, trimmed and upper-cased. Complaints use MFR_NAME; recalls use MFGNAME (the company that filed the report) |
| `vehicle_model.model_id` | SERIAL PK | Surrogate key |
| `vehicle_model.make_id` | INTEGER FK | -> `make` |
| `vehicle_model.model_name` | VARCHAR(256) | Model, trimmed and upper-cased (blank -> `UNKNOWN`) |
| `vehicle_model.model_year` | SMALLINT | 1950-2027; NULL when unknown (`9999`) or invalid. Unique on (make, model, COALESCE(year,0)) |

### `component`
| Column | Type | Description |
|---|---|---|
| `component_id` | SERIAL PK | |
| `parent_id` | INTEGER FK (self) | Parent node; NULL for top-level systems |
| `component_name` | VARCHAR(256) | Last segment of the path, e.g. `RADIATOR ASSEMBLY` |
| `full_path` | VARCHAR(600) UNIQUE | Colon-separated path, e.g. `ENGINE AND ENGINE COOLING:COOLING SYSTEM:RADIATOR ASSEMBLY` (deliberate denormalisation for fast lookups) |
| `depth` | SMALLINT | 1 = system, 2 = sub-system, 3 = part (also denormalised) |

### `recall_campaign`
| Column | Type | Source | Description |
|---|---|---|---|
| `campno` | VARCHAR(12) PK | CAMPNO (2) | NHTSA recall number |
| `manufacturer_id` | INTEGER FK | MFGNAME (8) | Manufacturer that filed the report |
| `mfg_campaign_no` | VARCHAR(20) | MFGCAMPNO (6) | Manufacturer's own campaign number |
| `report_received_date` | DATE | RCDATE (16) | Date NHTSA received the report |
| `owner_notified_date` | DATE | ODATE (13) | Date manufacturer notified owners |
| `recall_type` | VARCHAR(4) | RCLTYPECD (11) | V vehicle, E equipment, C child restraint, T tire |
| `influenced_by` | VARCHAR(36) | INFLUENCED_BY (14) | Who initiated: MFR, OVSC or ODI |
| `potential_units` | INTEGER | POTAFF (12) | Potential units affected (maximum over the campaign's rows: documented assumption) |
| `fmvss` | VARCHAR(3) | FMVSS (19) | Federal Motor Vehicle Safety Standard number |
| `defect_summary` | TEXT | DESC_DEFECT (20) | Defect description |
| `consequence_summary` | TEXT | CONEQUENCE_DEFECT (21) | Consequence of the defect |
| `corrective_action` | TEXT | CORRECTIVE_ACTION (22) | Remedy |
| `notes` | TEXT | NOTES (23) | Recall notes |
| `do_not_drive` | BOOLEAN | DO_NOT_DRIVE (28) | Consumer advisory: do not drive (Yes/No) |
| `park_outside` | BOOLEAN | PARK_OUTSIDE (29) | Consumer advisory: park outside (Yes/No) |

### `recall_affected`
| Column | Type | Source | Description |
|---|---|---|---|
| `recall_item_id` | SERIAL PK | - | Surrogate key |
| `campno` | VARCHAR(12) FK | CAMPNO (2) | -> `recall_campaign` |
| `model_id` | INTEGER FK | MAKETXT, MODELTXT, YEARTXT (3-5) | -> `vehicle_model` |
| `component_id` | INTEGER FK | COMPNAME (7) | -> `component` |
| `rcl_cmpt_id` | VARCHAR(27) | RCL_CMPT_ID (24) | NHTSA's unique id for the recalled component |
| `begin_mfg`, `end_mfg` | DATE | BGMAN, ENDMAN (9, 10) | Manufacturing window; both NULL when begin > end (228 rows) |

### Support tables
| Table | Columns | Purpose |
|---|---|---|
| `cmpl_source` | `source_code` PK, `description` | Complaint source codes: CAG consumer action group, CON congressional office, DP defect petition, EVOQ hotline, EWR early warning, INS insurance, IVOQ NHTSA website, LETR letter, MAVQ/MIVQ mobile app, MVOQ optical VOQ, RC recall complaint, RP recall petition, SVOQ PDF form, VOQ owners questionnaire |
| `us_state` | `state_code` PK | 50 states, DC, PR, VI, GU, AS, MP, AA, AE, AP |
| `complaint_audit` | `audit_id`, `cmplid`, `operation` (U/D), `changed_at`, `changed_by`, `old_row`, `new_row` (JSONB) | Written by trigger `trg_complaint_audit` |
| `transformation_log` | `entity`, `problem`, `rule_applied`, `rows_affected`, `reason`, `logged_at` | Evidence for every cleaning rule |

## 3. Source fields deliberately not carried into `nhtsa`

| File | Fields | Reason |
|---|---|---|
| Complaints | DEALER_NAME, DEALER_TEL, DEALER_CITY, DEALER_STATE, DEALER_ZIP (41-45), VEHICLE_OPERATOR (51) | Personal / identifying data, mostly blank; privacy |
| Complaints | STATE_OF_INCIDENT (50) | Added in April 2026, only populated for new records |
| Complaints | POLICE_RPT_YN, PURCH_DT, ORIG_OWNER_YN, ANTI_BRAKES_YN, CRUISE_CONT_YN, FUEL_SYS, ORIG_EQUIP_YN, MANUF_DT (22-26, 29, 37-38) | Sparse and not needed for the business questions; kept in `stg.cmpl` |
| Recalls | MFGTXT (15), RPNO (18), MFR_COMP_NAME, MFR_COMP_DESC, MFR_COMP_PTNO (25-27), DATEA (17) | Duplicate of other fields, or manufacturer-supplied free text; kept in `stg.rcl` |

## 4. Cleaning rules (full list in `nhtsa.transformation_log`)

| Field | Problem | Rule | Rows |
|---|---|---|---|
| model year | placeholder 9999 | NULL | 82,814 |
| model year | malformed / out of range | NULL | 29 |
| `fail_date` | blank | NULL | 110,144 |
| `fail_date` | before 1950 | NULL | 5,743 |
| `fail_date` | after received date | NULL | 579 |
| `miles` | zero (blank became 0 in May 2021) | NULL | 13,789 |
| `miles` | above 500,000 | NULL | 2,754 |
| `miles` | not numeric | NULL | 6 |
| state | not a 2-letter code | NULL | 5,257 |
| state | 2 letters but not a real code | NULL | 2,751 |
| `source_code` | not in lookup | NULL | 46 |
| `deaths` | 40-99 in one complaint (99 = field maximum) | NULL | 27 |
| `injured` | 90-99 in one complaint (99 = field maximum) | NULL | 32 |
| recall dates | begin after end | both NULL | 228 |
| recall rows | exact duplicates | collapsed | 133,108 |
| recall model year | 9999 or invalid | NULL | 24,703 |
| make / model | spelling and case variants | trim, collapse spaces, upper-case | 1 / 9 merged |

## 5. Known data limitations
- Complaints start in 1995 but the recall file only starts in 2010, so older vehicles show no recalls.
- Complaints are voluntary reports and are not confirmed defects; there are no sales or registration figures.
- After cleaning, 51.0% of complaints have no mileage, 5.1% no incident date and 3.6% no model year.
- Death counts of 10-18 in one complaint (51 rows) were kept but are unverified.
- NHTSA changed its complaint system in May 2021, so counts before and after are not perfectly comparable.

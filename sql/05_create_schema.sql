-- 05_create_schema.sql  (Task 2: normalised schema, target of the ETL)
-- Run: psql -U postgres -d adbms_nhtsa -f sql\05_create_schema.sql
-- Design notes
--  * 3NF: manufacturer, make, vehicle_model, component, us_state, cmpl_source are
--    lookup/dimension tables; complaints and recalls reference them by key.
--  * vehicle_model (make + model + year) is the shared key that joins complaints
--    to recalls (the "integration" of the two raw files).
--  * component is a self-referencing hierarchy built from 'A:B:C' paths
--    (use a recursive CTE on it in Task 4).
--  * Sparse/subtype fields are split out (tire, child seat); the long free-text
--    narrative is split out so scans of complaint stay narrow.
--  * Fields intentionally NOT carried over: dealer name/phone/city/state/zip and
--    vehicle_operator (personal data, mostly blank; discussed in ethics section).
--  * Indexes beyond PK/UNIQUE are created AFTER the load (script 07) so the load
--    is fast and Task 5 can show before/after plans.

CREATE SCHEMA IF NOT EXISTS nhtsa;
SET search_path = nhtsa;

DROP TABLE IF EXISTS recall_affected, recall_campaign, complaint_child_seat,
  complaint_tire, complaint_narrative, complaint, component, vehicle_model,
  make, manufacturer, us_state, cmpl_source CASCADE;

-- ---------- lookup / dimension tables ----------
CREATE TABLE manufacturer (
  manufacturer_id   SERIAL PRIMARY KEY,
  manufacturer_name VARCHAR(100) NOT NULL UNIQUE
);

CREATE TABLE make (
  make_id   SERIAL PRIMARY KEY,
  make_name VARCHAR(50) NOT NULL UNIQUE
);

CREATE TABLE vehicle_model (
  model_id   SERIAL PRIMARY KEY,
  make_id    INTEGER NOT NULL REFERENCES make(make_id),
  model_name VARCHAR(256) NOT NULL,
  model_year SMALLINT,                       -- NULL = unknown (9999 in source)
  CONSTRAINT ck_model_year CHECK (model_year IS NULL OR model_year BETWEEN 1900 AND 2100)
);
CREATE UNIQUE INDEX uq_vehicle_model
  ON vehicle_model (make_id, model_name, COALESCE(model_year, 0));

CREATE TABLE component (
  component_id   SERIAL PRIMARY KEY,
  parent_id      INTEGER REFERENCES component(component_id),
  component_name VARCHAR(256) NOT NULL,      -- last segment of the path
  full_path      VARCHAR(600) NOT NULL UNIQUE,
  depth          SMALLINT NOT NULL CHECK (depth >= 1)
);

CREATE TABLE us_state (
  state_code CHAR(2) PRIMARY KEY
);

CREATE TABLE cmpl_source (
  source_code VARCHAR(4) PRIMARY KEY,
  description VARCHAR(80) NOT NULL
);
INSERT INTO cmpl_source VALUES
 ('CAG','Consumer action group'),
 ('CON','Forwarded from a congressional office'),
 ('DP','Defect petition'),
 ('EVOQ','Hotline VOQ'),
 ('EWR','Early warning reporting'),
 ('INS','Insurance company'),
 ('IVOQ','NHTSA web site'),
 ('LETR','Consumer letter'),
 ('MAVQ','NHTSA mobile app'),
 ('MIVQ','NHTSA mobile app'),
 ('MVOQ','Optical marked VOQ'),
 ('RC','Recall complaint (recall investigation)'),
 ('RP','Recall petition'),
 ('SVOQ','Portable safety complaint form (PDF)'),
 ('VOQ','NHTSA vehicle owners questionnaire');

-- ---------- complaints ----------
CREATE TABLE complaint (
  cmplid          INTEGER PRIMARY KEY,
  odino           VARCHAR(9),
  model_id        INTEGER NOT NULL REFERENCES vehicle_model(model_id),
  manufacturer_id INTEGER REFERENCES manufacturer(manufacturer_id),
  component_id    INTEGER REFERENCES component(component_id),
  source_code     VARCHAR(4) REFERENCES cmpl_source(source_code),
  prod_type       CHAR(1) CHECK (prod_type IN ('V','T','E','C')),
  consumer_state  CHAR(2) REFERENCES us_state(state_code),
  city            VARCHAR(30),
  fail_date       DATE,                      -- NULL when missing/invalid
  received_date   DATE NOT NULL,
  date_added      DATE,
  crash           BOOLEAN NOT NULL DEFAULT FALSE,
  fire            BOOLEAN NOT NULL DEFAULT FALSE,
  medical_attn    BOOLEAN NOT NULL DEFAULT FALSE,
  vehicle_towed   BOOLEAN NOT NULL DEFAULT FALSE,
  injured         SMALLINT NOT NULL DEFAULT 0 CHECK (injured >= 0),
  deaths          SMALLINT NOT NULL DEFAULT 0 CHECK (deaths >= 0),
  miles           INTEGER CHECK (miles >= 0),
  occurrences     SMALLINT CHECK (occurrences >= 0),
  vin             VARCHAR(11),
  num_cyls        SMALLINT CHECK (num_cyls >= 0),
  drive_train     VARCHAR(4) CHECK (drive_train IN ('AWD','4WD','FWD','RWD')),
  fuel_type       VARCHAR(4) CHECK (fuel_type IN ('BF','CN','DS','GS','HE')),
  trans_type      VARCHAR(4) CHECK (trans_type IN ('AUTO','MAN')),
  veh_speed       SMALLINT CHECK (veh_speed >= 0)
);

CREATE TABLE complaint_narrative (          -- vertical split: wide text kept apart
  cmplid      INTEGER PRIMARY KEY REFERENCES complaint(cmplid) ON DELETE CASCADE,
  description TEXT
);

CREATE TABLE complaint_tire (               -- subtype: only tire complaints
  cmplid         INTEGER PRIMARY KEY REFERENCES complaint(cmplid) ON DELETE CASCADE,
  dot_code       VARCHAR(20),
  tire_size      VARCHAR(30),
  tire_location  VARCHAR(4) CHECK (tire_location IN ('FSW','DSR','FTR','PSR','SPR')),
  failure_type   VARCHAR(4) CHECK (failure_type IN ('BST','BLW','TTL','OFR','TSW','TTR','TSP')),
  repaired       BOOLEAN
);

CREATE TABLE complaint_child_seat (         -- subtype: only child restraint complaints
  cmplid        INTEGER PRIMARY KEY REFERENCES complaint(cmplid) ON DELETE CASCADE,
  seat_type     VARCHAR(4) CHECK (seat_type IN ('B','C','I','IN','TD')),
  restraint_type VARCHAR(4) CHECK (restraint_type IN ('A','B'))
);

-- ---------- recalls ----------
CREATE TABLE recall_campaign (              -- one row per NHTSA campaign number
  campno               VARCHAR(12) PRIMARY KEY,
  manufacturer_id      INTEGER REFERENCES manufacturer(manufacturer_id),
  mfg_campaign_no      VARCHAR(20),
  report_received_date DATE,
  owner_notified_date  DATE,
  recall_type          VARCHAR(4),            -- V / E / C / T
  influenced_by        VARCHAR(36),           -- MFR / OVSC / ODI
  potential_units      INTEGER CHECK (potential_units >= 0),
  fmvss                VARCHAR(3),
  defect_summary       TEXT,
  consequence_summary  TEXT,
  corrective_action    TEXT,
  notes                TEXT,
  do_not_drive         BOOLEAN,
  park_outside         BOOLEAN
);

CREATE TABLE recall_affected (              -- campaign x model x component
  recall_item_id SERIAL PRIMARY KEY,
  campno         VARCHAR(12) NOT NULL REFERENCES recall_campaign(campno),
  model_id       INTEGER NOT NULL REFERENCES vehicle_model(model_id),
  component_id   INTEGER REFERENCES component(component_id),
  rcl_cmpt_id    VARCHAR(27),
  begin_mfg      DATE,
  end_mfg        DATE,
  CONSTRAINT ck_mfg_dates CHECK (begin_mfg IS NULL OR end_mfg IS NULL OR begin_mfg <= end_mfg)
);

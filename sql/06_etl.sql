-- 06_etl.sql  (Task 3: staging -> clean, normalised tables)
-- Run: psql -U postgres -d adbms_nhtsa -f sql\06_etl.sql      (re-runnable; takes several minutes)
-- Order: helper functions -> cleaned staging copies -> dimensions -> facts -> log & reconciliation.
-- Principle: raw text is NEVER altered in stg.*; every rule is applied on the way to nhtsa.*
-- and every rule is counted in nhtsa.transformation_log.

\timing on
SET search_path = nhtsa, public;

-- ============ 0. helper functions ============
CREATE OR REPLACE FUNCTION nhtsa.to_int(t text) RETURNS bigint
LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN trim(t) ~ '^[0-9]{1,15}$' THEN trim(t)::bigint END $$;

CREATE OR REPLACE FUNCTION nhtsa.to_smallint(t text) RETURNS smallint
LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN nhtsa.to_int(t) BETWEEN 0 AND 32767 THEN nhtsa.to_int(t)::smallint END $$;

-- YYYYMMDD -> date, NULL if not a real calendar date (e.g. 20240230)
CREATE OR REPLACE FUNCTION nhtsa.parse_yyyymmdd(t text) RETURNS date
LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN trim(t) ~ '^(19|20)[0-9]{2}(0[1-9]|1[0-2])(0[1-9]|[12][0-9]|3[01])$' THEN
           CASE WHEN EXTRACT(MONTH FROM (make_date(left(trim(t),4)::int, substr(trim(t),5,2)::int, 1)
                                         + (substr(trim(t),7,2)::int - 1)))::int = substr(trim(t),5,2)::int
                THEN make_date(left(trim(t),4)::int, substr(trim(t),5,2)::int, 1) + (substr(trim(t),7,2)::int - 1)
           END
         END $$;

-- model year: 4 digits between 1950 and 2027, else NULL (9999 = unknown in source)
CREATE OR REPLACE FUNCTION nhtsa.clean_year(t text) RETURNS smallint
LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN length(trim(t)) = 4 AND nhtsa.to_int(t) BETWEEN 1950 AND 2027
              THEN nhtsa.to_int(t)::smallint END $$;

-- upper-case, trim, collapse repeated spaces
CREATE OR REPLACE FUNCTION nhtsa.norm_text(t text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
  SELECT upper(trim(regexp_replace(coalesce(t,''), '\s+', ' ', 'g'))) $$;

-- component path 'A : B:C' -> 'A:B:C' (NULL when blank)
CREATE OR REPLACE FUNCTION nhtsa.norm_path(t text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
  SELECT NULLIF(array_to_string(regexp_split_to_array(nhtsa.norm_text(t), '\s*:\s*'), ':'), '') $$;

CREATE OR REPLACE FUNCTION nhtsa.yn_bool(t text) RETURNS boolean
LANGUAGE sql IMMUTABLE AS $$ SELECT upper(trim(coalesce(t,''))) = 'Y' $$;

CREATE OR REPLACE FUNCTION nhtsa.yes_no_bool(t text) RETURNS boolean   -- recalls use Yes/No
LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE upper(trim(coalesce(t,''))) WHEN 'YES' THEN TRUE WHEN 'NO' THEN FALSE END $$;

-- ============ 1. log table + empty the targets ============
CREATE TABLE IF NOT EXISTS nhtsa.transformation_log (
  log_id        SERIAL PRIMARY KEY,
  entity        VARCHAR(30)  NOT NULL,
  problem       TEXT NOT NULL,
  rule_applied  TEXT NOT NULL,
  rows_affected BIGINT NOT NULL,
  reason        TEXT NOT NULL,
  logged_at     TIMESTAMP DEFAULT now()
);

TRUNCATE nhtsa.recall_affected, nhtsa.recall_campaign, nhtsa.complaint_child_seat,
         nhtsa.complaint_tire, nhtsa.complaint_narrative, nhtsa.complaint, nhtsa.component,
         nhtsa.vehicle_model, nhtsa.make, nhtsa.manufacturer, nhtsa.us_state,
         nhtsa.transformation_log RESTART IDENTITY CASCADE;
DELETE FROM stg.load_log WHERE stage = 'final';

-- ============ 2. cleaned copy of complaints (all row-level rules live here) ============
DROP TABLE IF EXISTS stg.cmpl_clean;
CREATE TABLE stg.cmpl_clean AS
WITH p AS (
  SELECT raw_id,
    nhtsa.to_int(cmplid)::int                                        AS cmplid,
    NULLIF(trim(odino),'')                                           AS odino,
    NULLIF(nhtsa.norm_text(mfr_name),'')                             AS mfr_name,
    COALESCE(NULLIF(nhtsa.norm_text(maketxt),''),'UNKNOWN')          AS make_name,
    COALESCE(NULLIF(nhtsa.norm_text(modeltxt),''),'UNKNOWN')         AS model_name,
    nhtsa.clean_year(yeartxt)                                        AS model_year,
    nhtsa.parse_yyyymmdd(faildate)                                   AS fd,
    COALESCE(nhtsa.parse_yyyymmdd(ldate), nhtsa.parse_yyyymmdd(datea)) AS received_date,
    nhtsa.parse_yyyymmdd(datea)                                      AS date_added,
    upper(trim(cmpl_type))                                           AS cmpl_type_u,
    CASE WHEN upper(trim(prod_type)) IN ('V','T','E','C') THEN upper(trim(prod_type)) END AS prod_type,
    CASE WHEN upper(trim(state)) ~ '^[A-Z]{2}$' THEN upper(trim(state)) END              AS state,
    NULLIF(trim(city),'')                                            AS city,
    nhtsa.yn_bool(crash) AS crash, nhtsa.yn_bool(fire) AS fire,
    nhtsa.yn_bool(medical_attn) AS medical_attn, nhtsa.yn_bool(vehicles_towed_yn) AS vehicle_towed,
    COALESCE(nhtsa.to_smallint(injured),0) AS injured,
    COALESCE(nhtsa.to_smallint(deaths),0)  AS deaths,
    CASE WHEN nhtsa.to_int(miles) BETWEEN 1 AND 500000 THEN nhtsa.to_int(miles)::int END AS miles,
    nhtsa.to_smallint(occurences)  AS occurrences,
    NULLIF(trim(vin),'')           AS vin,
    nhtsa.to_smallint(num_cyls)    AS num_cyls,
    CASE WHEN upper(trim(drive_train)) IN ('AWD','4WD','FWD','RWD') THEN upper(trim(drive_train)) END AS drive_train,
    CASE WHEN upper(trim(fuel_type)) IN ('BF','CN','DS','GS','HE') THEN upper(trim(fuel_type)) END AS fuel_type,
    CASE WHEN upper(trim(trans_type)) IN ('AUTO','MAN') THEN upper(trim(trans_type)) END AS trans_type,
    nhtsa.to_smallint(veh_speed)   AS veh_speed,
    nhtsa.norm_path(compdesc)      AS comp_path,
    NULLIF(trim(dot),'')           AS dot_code,
    NULLIF(trim(tire_size),'')     AS tire_size,
    CASE WHEN upper(trim(loc_of_tire)) IN ('FSW','DSR','FTR','PSR','SPR') THEN upper(trim(loc_of_tire)) END AS tire_location,
    CASE WHEN upper(trim(tire_fail_type)) IN ('BST','BLW','TTL','OFR','TSW','TTR','TSP') THEN upper(trim(tire_fail_type)) END AS failure_type,
    CASE upper(trim(repaired_yn)) WHEN 'Y' THEN TRUE WHEN 'N' THEN FALSE END AS repaired,
    CASE WHEN upper(trim(seat_type)) IN ('B','C','I','IN','TD') THEN upper(trim(seat_type)) END AS seat_type,
    CASE WHEN upper(trim(restraint_type)) IN ('A','B') THEN upper(trim(restraint_type)) END AS restraint_type
  FROM stg.cmpl
)
SELECT p.raw_id, p.cmplid, p.odino, p.mfr_name, p.make_name, p.model_name, p.model_year,
       CASE WHEN p.fd >= DATE '1950-01-01' AND p.fd <= p.received_date THEN p.fd END AS fail_date,
       p.received_date, p.date_added, cs.source_code, p.prod_type, p.state, p.city,
       p.crash, p.fire, p.medical_attn, p.vehicle_towed, p.injured, p.deaths, p.miles,
       p.occurrences, p.vin, p.num_cyls, p.drive_train, p.fuel_type, p.trans_type, p.veh_speed,
       p.comp_path, p.dot_code, p.tire_size, p.tire_location, p.failure_type, p.repaired,
       p.seat_type, p.restraint_type
FROM p LEFT JOIN nhtsa.cmpl_source cs ON cs.source_code = p.cmpl_type_u;

-- ============ 3. cleaned copy of recalls ============
DROP TABLE IF EXISTS stg.rcl_clean;
CREATE TABLE stg.rcl_clean AS
WITH p AS (
  SELECT raw_id,
    NULLIF(trim(campno),'')                                   AS campno,
    COALESCE(NULLIF(nhtsa.norm_text(maketxt),''),'UNKNOWN')   AS make_name,
    COALESCE(NULLIF(nhtsa.norm_text(modeltxt),''),'UNKNOWN')  AS model_name,
    nhtsa.clean_year(yeartxt)                                 AS model_year,
    nhtsa.norm_path(compname)                                 AS comp_path,
    NULLIF(nhtsa.norm_text(mfgname),'')                       AS mfg_name,
    NULLIF(trim(mfgcampno),'')                                AS mfg_campaign_no,
    nhtsa.parse_yyyymmdd(bgman)                               AS bg,
    nhtsa.parse_yyyymmdd(endman)                              AS en,
    NULLIF(trim(rcltypecd),'')                                AS recall_type,
    nhtsa.to_int(potaff)                                      AS potaff,
    nhtsa.parse_yyyymmdd(odate)                               AS owner_notified_date,
    NULLIF(trim(influenced_by),'')                            AS influenced_by,
    nhtsa.parse_yyyymmdd(rcdate)                              AS report_received_date,
    NULLIF(trim(fmvss),'')                                    AS fmvss,
    NULLIF(trim(rcl_cmpt_id),'')                              AS rcl_cmpt_id,
    nhtsa.yes_no_bool(do_not_drive)                           AS do_not_drive,
    nhtsa.yes_no_bool(park_outside)                           AS park_outside
  FROM stg.rcl
)
SELECT raw_id, campno, make_name, model_name, model_year, comp_path, mfg_name, mfg_campaign_no,
       CASE WHEN bg IS NULL OR en IS NULL OR bg <= en THEN bg END AS begin_mfg,
       CASE WHEN bg IS NULL OR en IS NULL OR bg <= en THEN en END AS end_mfg,
       recall_type, CASE WHEN potaff <= 2000000000 THEN potaff::int END AS potaff,
       owner_notified_date, influenced_by, report_received_date, fmvss, rcl_cmpt_id,
       do_not_drive, park_outside
FROM p;

-- ============ 4. dimensions ============
INSERT INTO nhtsa.manufacturer (manufacturer_name)
SELECT mfr_name FROM stg.cmpl_clean WHERE mfr_name IS NOT NULL
UNION
SELECT mfg_name FROM stg.rcl_clean WHERE mfg_name IS NOT NULL
ORDER BY 1;

INSERT INTO nhtsa.make (make_name)
SELECT make_name FROM stg.cmpl_clean UNION SELECT make_name FROM stg.rcl_clean ORDER BY 1;

INSERT INTO nhtsa.vehicle_model (make_id, model_name, model_year)
SELECT mk.make_id, v.model_name, v.model_year
FROM (SELECT make_name, model_name, model_year FROM stg.cmpl_clean
      UNION
      SELECT make_name, model_name, model_year FROM stg.rcl_clean) v
JOIN nhtsa.make mk ON mk.make_name = v.make_name;

INSERT INTO nhtsa.us_state (state_code)
SELECT DISTINCT state FROM stg.cmpl_clean WHERE state IS NOT NULL ORDER BY 1;

-- component hierarchy: every prefix of every path becomes a node
INSERT INTO nhtsa.component (component_name, full_path, depth)
WITH paths AS (
  SELECT DISTINCT comp_path AS p FROM stg.cmpl_clean WHERE comp_path IS NOT NULL
  UNION
  SELECT DISTINCT comp_path FROM stg.rcl_clean WHERE comp_path IS NOT NULL
), arr AS (SELECT string_to_array(p, ':') AS a FROM paths)
SELECT DISTINCT a[n], array_to_string(a[1:n], ':'), n::smallint
FROM arr, LATERAL generate_series(1, array_length(a,1)) AS n
ORDER BY 3, 2;

UPDATE nhtsa.component c
SET parent_id = p.component_id
FROM nhtsa.component p
WHERE c.depth > 1
  AND p.full_path = left(c.full_path, length(c.full_path) - length(c.component_name) - 1);

-- ============ 5. complaints ============
INSERT INTO nhtsa.complaint
 (cmplid, odino, model_id, manufacturer_id, component_id, source_code, prod_type, consumer_state,
  city, fail_date, received_date, date_added, crash, fire, medical_attn, vehicle_towed, injured,
  deaths, miles, occurrences, vin, num_cyls, drive_train, fuel_type, trans_type, veh_speed)
SELECT c.cmplid, c.odino, vm.model_id, m.manufacturer_id, comp.component_id, c.source_code,
       c.prod_type, c.state, c.city, c.fail_date, c.received_date, c.date_added, c.crash, c.fire,
       c.medical_attn, c.vehicle_towed, c.injured, c.deaths, c.miles, c.occurrences, c.vin,
       c.num_cyls, c.drive_train, c.fuel_type, c.trans_type, c.veh_speed
FROM stg.cmpl_clean c
JOIN nhtsa.make mk          ON mk.make_name = c.make_name
JOIN nhtsa.vehicle_model vm ON vm.make_id = mk.make_id AND vm.model_name = c.model_name
                           AND COALESCE(vm.model_year,0) = COALESCE(c.model_year,0)
LEFT JOIN nhtsa.manufacturer m ON m.manufacturer_name = c.mfr_name
LEFT JOIN nhtsa.component comp ON comp.full_path = c.comp_path
WHERE c.cmplid IS NOT NULL AND c.received_date IS NOT NULL;

INSERT INTO nhtsa.complaint_narrative (cmplid, description)
SELECT c.cmplid, trim(s.cdescr)
FROM stg.cmpl s JOIN nhtsa.complaint c ON c.cmplid = nhtsa.to_int(s.cmplid)
WHERE NULLIF(trim(s.cdescr),'') IS NOT NULL;

INSERT INTO nhtsa.complaint_tire (cmplid, dot_code, tire_size, tire_location, failure_type, repaired)
SELECT c.cmplid, c.dot_code, c.tire_size, c.tire_location, c.failure_type, c.repaired
FROM stg.cmpl_clean c JOIN nhtsa.complaint f ON f.cmplid = c.cmplid
WHERE c.prod_type = 'T' OR c.dot_code IS NOT NULL OR c.tire_size IS NOT NULL
   OR c.tire_location IS NOT NULL OR c.failure_type IS NOT NULL;

INSERT INTO nhtsa.complaint_child_seat (cmplid, seat_type, restraint_type)
SELECT c.cmplid, c.seat_type, c.restraint_type
FROM stg.cmpl_clean c JOIN nhtsa.complaint f ON f.cmplid = c.cmplid
WHERE c.prod_type = 'C' OR c.seat_type IS NOT NULL OR c.restraint_type IS NOT NULL;

-- ============ 6. recalls ============
INSERT INTO nhtsa.recall_campaign
 (campno, manufacturer_id, mfg_campaign_no, report_received_date, owner_notified_date, recall_type,
  influenced_by, potential_units, fmvss, defect_summary, consequence_summary, corrective_action,
  notes, do_not_drive, park_outside)
SELECT DISTINCT ON (r.campno)
       r.campno, m.manufacturer_id, r.mfg_campaign_no, r.report_received_date, r.owner_notified_date,
       r.recall_type, r.influenced_by,
       MAX(r.potaff) OVER (PARTITION BY r.campno),      -- campaign-level figure = max over its rows
       r.fmvss, NULLIF(trim(s.desc_defect),''), NULLIF(trim(s.conequence_defect),''),
       NULLIF(trim(s.corrective_action),''), NULLIF(trim(s.notes),''), r.do_not_drive, r.park_outside
FROM stg.rcl_clean r
JOIN stg.rcl s ON s.raw_id = r.raw_id
LEFT JOIN nhtsa.manufacturer m ON m.manufacturer_name = r.mfg_name
WHERE r.campno IS NOT NULL
ORDER BY r.campno, r.raw_id;

INSERT INTO nhtsa.recall_affected (campno, model_id, component_id, rcl_cmpt_id, begin_mfg, end_mfg)
SELECT DISTINCT r.campno, vm.model_id, comp.component_id, r.rcl_cmpt_id, r.begin_mfg, r.end_mfg
FROM stg.rcl_clean r
JOIN nhtsa.make mk          ON mk.make_name = r.make_name
JOIN nhtsa.vehicle_model vm ON vm.make_id = mk.make_id AND vm.model_name = r.model_name
                           AND COALESCE(vm.model_year,0) = COALESCE(r.model_year,0)
LEFT JOIN nhtsa.component comp ON comp.full_path = r.comp_path
WHERE r.campno IS NOT NULL;

-- ============ 7. transformation log (problem, rule, rows affected, reason) ============
INSERT INTO nhtsa.transformation_log (entity, problem, rule_applied, rows_affected, reason) VALUES
('complaint','Model year is the placeholder 9999 (unknown)','model_year set to NULL',
  (SELECT count(*) FROM stg.cmpl WHERE trim(yeartxt)='9999'),'9999 is not a real year; NULL keeps "unknown" honest'),
('complaint','Model year malformed or outside 1950-2027 (excluding 9999)','model_year set to NULL',
  (SELECT count(*) FROM stg.cmpl WHERE nhtsa.clean_year(yeartxt) IS NULL AND trim(yeartxt) <> '9999'),'Cannot be trusted; raw value kept in staging'),
('complaint','Incident date blank','fail_date left NULL',
  (SELECT count(*) FROM stg.cmpl WHERE coalesce(trim(faildate),'')=''),'Missing is not guessed; reported as a data-quality chart'),
('complaint','Incident date before 1950 (placeholder-like)','fail_date set to NULL',
  (SELECT count(*) FROM stg.cmpl WHERE nhtsa.parse_yyyymmdd(faildate) < DATE '1950-01-01'),'Implausible for complaints received since 1995'),
('complaint','Incident date after the date NHTSA received the complaint','fail_date set to NULL',
  (SELECT count(*) FROM stg.cmpl WHERE nhtsa.parse_yyyymmdd(faildate) >= DATE '1950-01-01'
      AND nhtsa.parse_yyyymmdd(faildate) > COALESCE(nhtsa.parse_yyyymmdd(ldate), nhtsa.parse_yyyymmdd(datea))),'An incident cannot happen after it is reported'),
('complaint','Mileage zero (blank values became 0 after the May 2021 NHTSA system change)','miles set to NULL',
  (SELECT count(*) FROM stg.cmpl WHERE nhtsa.to_int(miles) = 0),'0 cannot be told apart from "unknown"'),
('complaint','Mileage above 500,000 (outlier / typo)','miles set to NULL',
  (SELECT count(*) FROM stg.cmpl WHERE nhtsa.to_int(miles) > 500000),'Implausible; avoids distorting averages'),
('complaint','Mileage not numeric','miles set to NULL',
  (SELECT count(*) FROM stg.cmpl WHERE coalesce(trim(miles),'') <> '' AND nhtsa.to_int(miles) IS NULL),'Cannot be converted'),
('complaint','State code not a 2-letter code','consumer_state set to NULL',
  (SELECT count(*) FROM stg.cmpl WHERE upper(trim(state)) !~ '^[A-Z]{2}$' OR state IS NULL),'Invalid codes would break geographic grouping'),
('complaint','Complaint source code not in the documented list','source_code set to NULL',
  (SELECT count(*) FROM stg.cmpl s WHERE upper(trim(cmpl_type)) NOT IN (SELECT source_code FROM nhtsa.cmpl_source) OR cmpl_type IS NULL),'Foreign key needs a documented code'),
('complaint','Inconsistent spelling/case of make names','trim, collapse spaces, upper-case; distinct values merged',
  (SELECT count(DISTINCT maketxt) - count(DISTINCT nhtsa.norm_text(maketxt)) FROM stg.cmpl),'Value shows how many variants were merged into another'),
('complaint','Inconsistent spelling/case of model names','trim, collapse spaces, upper-case; distinct values merged',
  (SELECT count(DISTINCT modeltxt) - count(DISTINCT nhtsa.norm_text(modeltxt)) FROM stg.cmpl),'Same vehicle was counted as different models'),
('complaint','Inconsistent spelling/case of manufacturer names','trim, collapse spaces, upper-case; distinct values merged',
  (SELECT count(DISTINCT mfr_name) - count(DISTINCT nhtsa.norm_text(mfr_name)) FROM stg.cmpl),'Same manufacturer was counted as different companies'),
('complaint','Complaint has no valid received date','row rejected (not loaded)',
  (SELECT count(*) FROM stg.cmpl_clean WHERE cmplid IS NULL OR received_date IS NULL),'received_date is mandatory; 0 means nothing was lost'),
('recall','Manufacturing begin date after end date','both dates set to NULL',
  (SELECT count(*) FROM stg.rcl WHERE nhtsa.parse_yyyymmdd(bgman) > nhtsa.parse_yyyymmdd(endman)),'Cannot tell which date is wrong'),
('recall','Exact duplicate campaign/vehicle/component rows','duplicates collapsed with DISTINCT',
  (SELECT count(*) FROM stg.rcl_clean WHERE campno IS NOT NULL) - (SELECT count(*) FROM nhtsa.recall_affected),'Same fact stored several times in the flat file'),
('recall','Model year 9999 or invalid','model_year set to NULL',
  (SELECT count(*) FROM stg.rcl WHERE nhtsa.clean_year(yeartxt) IS NULL),'Placeholder, not a real year');

-- ============ 8. reconciliation: raw -> staging -> final ============
INSERT INTO stg.load_log(stage, table_name, row_count, note)
SELECT 'final', 'nhtsa.complaint', count(*), 'cleaned complaints loaded' FROM nhtsa.complaint;
INSERT INTO stg.load_log(stage, table_name, row_count, note)
SELECT 'final', 'nhtsa.recall_campaign', count(*), 'one row per campaign' FROM nhtsa.recall_campaign;
INSERT INTO stg.load_log(stage, table_name, row_count, note)
SELECT 'final', 'nhtsa.recall_affected', count(*), 'distinct campaign x model x component' FROM nhtsa.recall_affected;

SELECT 'complaints' AS entity,
       (SELECT count(*) FROM stg.cmpl_raw)   AS raw_rows,
       (SELECT count(*) FROM stg.cmpl)       AS staging_rows,
       (SELECT count(*) FROM nhtsa.complaint) AS final_rows,
       (SELECT count(*) FROM stg.cmpl) - (SELECT count(*) FROM nhtsa.complaint) AS rejected
UNION ALL
SELECT 'recall rows -> recall_affected',
       (SELECT count(*) FROM stg.rcl_raw), (SELECT count(*) FROM stg.rcl), (SELECT count(*) FROM nhtsa.recall_affected),
       (SELECT count(*) FROM stg.rcl) - (SELECT count(*) FROM nhtsa.recall_affected)
UNION ALL
SELECT 'recall campaigns (distinct campno)', NULL, (SELECT count(DISTINCT campno) FROM stg.rcl), (SELECT count(*) FROM nhtsa.recall_campaign), NULL;

SELECT entity, problem, rows_affected FROM nhtsa.transformation_log ORDER BY log_id;
SELECT 'make' t, count(*) FROM nhtsa.make UNION ALL SELECT 'vehicle_model', count(*) FROM nhtsa.vehicle_model
UNION ALL SELECT 'manufacturer', count(*) FROM nhtsa.manufacturer UNION ALL SELECT 'component', count(*) FROM nhtsa.component
UNION ALL SELECT 'us_state', count(*) FROM nhtsa.us_state UNION ALL SELECT 'complaint_tire', count(*) FROM nhtsa.complaint_tire
UNION ALL SELECT 'complaint_narrative', count(*) FROM nhtsa.complaint_narrative;

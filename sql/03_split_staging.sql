-- 03_split_staging.sql
-- Split raw lines into the 51 complaint fields and 29 recall fields (per CMPL.txt / RCL.txt).
-- Everything stays TEXT here: staging must not reject or alter anything.
-- Missing trailing fields (old rows) simply become NULL.

DROP TABLE IF EXISTS stg.cmpl;
CREATE TABLE stg.cmpl AS
SELECT raw_id,
  a[1]  AS cmplid,        a[2]  AS odino,          a[3]  AS mfr_name,      a[4]  AS maketxt,
  a[5]  AS modeltxt,      a[6]  AS yeartxt,        a[7]  AS crash,         a[8]  AS faildate,
  a[9]  AS fire,          a[10] AS injured,        a[11] AS deaths,        a[12] AS compdesc,
  a[13] AS city,          a[14] AS state,          a[15] AS vin,           a[16] AS datea,
  a[17] AS ldate,         a[18] AS miles,          a[19] AS occurences,    a[20] AS cdescr,
  a[21] AS cmpl_type,     a[22] AS police_rpt_yn,  a[23] AS purch_dt,      a[24] AS orig_owner_yn,
  a[25] AS anti_brakes_yn,a[26] AS cruise_cont_yn, a[27] AS num_cyls,      a[28] AS drive_train,
  a[29] AS fuel_sys,      a[30] AS fuel_type,      a[31] AS trans_type,    a[32] AS veh_speed,
  a[33] AS dot,           a[34] AS tire_size,      a[35] AS loc_of_tire,   a[36] AS tire_fail_type,
  a[37] AS orig_equip_yn, a[38] AS manuf_dt,       a[39] AS seat_type,     a[40] AS restraint_type,
  a[41] AS dealer_name,   a[42] AS dealer_tel,     a[43] AS dealer_city,   a[44] AS dealer_state,
  a[45] AS dealer_zip,    a[46] AS prod_type,      a[47] AS repaired_yn,   a[48] AS medical_attn,
  a[49] AS vehicles_towed_yn, a[50] AS state_of_incident, a[51] AS vehicle_operator
FROM (SELECT raw_id, string_to_array(line, E'\t') AS a FROM stg.cmpl_raw) s;

DROP TABLE IF EXISTS stg.rcl;
CREATE TABLE stg.rcl AS
SELECT raw_id,
  a[1]  AS record_id,     a[2]  AS campno,         a[3]  AS maketxt,       a[4]  AS modeltxt,
  a[5]  AS yeartxt,       a[6]  AS mfgcampno,      a[7]  AS compname,      a[8]  AS mfgname,
  a[9]  AS bgman,         a[10] AS endman,         a[11] AS rcltypecd,     a[12] AS potaff,
  a[13] AS odate,         a[14] AS influenced_by,  a[15] AS mfgtxt,        a[16] AS rcdate,
  a[17] AS datea,         a[18] AS rpno,           a[19] AS fmvss,         a[20] AS desc_defect,
  a[21] AS conequence_defect, a[22] AS corrective_action, a[23] AS notes,  a[24] AS rcl_cmpt_id,
  a[25] AS mfr_comp_name, a[26] AS mfr_comp_desc,  a[27] AS mfr_comp_ptno, a[28] AS do_not_drive,
  a[29] AS park_outside
FROM (SELECT raw_id, string_to_array(line, E'\t') AS a FROM stg.rcl_raw) s;

INSERT INTO stg.load_log(stage, table_name, row_count, note)
SELECT 'staging', 'stg.cmpl', count(*), 'split into 51 fields' FROM stg.cmpl;
INSERT INTO stg.load_log(stage, table_name, row_count, note)
SELECT 'staging', 'stg.rcl', count(*), 'split into 29 fields' FROM stg.rcl;

SELECT * FROM stg.load_log ORDER BY log_id;

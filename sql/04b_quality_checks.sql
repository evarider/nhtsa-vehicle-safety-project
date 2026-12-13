-- 04b_quality_checks.sql  (Task 1 / Task 3 input: which problems really exist?)
SELECT 'faildate not YYYYMMDD (non-blank)' AS issue, count(*) AS rows FROM stg.cmpl
  WHERE coalesce(trim(faildate),'') <> '' AND faildate !~ '^\d{8}$'
UNION ALL SELECT 'faildate blank', count(*) FROM stg.cmpl WHERE coalesce(trim(faildate),'') = ''
UNION ALL SELECT 'faildate after received date', count(*) FROM stg.cmpl
  WHERE faildate ~ '^\d{8}$' AND ldate ~ '^\d{8}$' AND faildate > ldate
UNION ALL SELECT 'faildate before 1950 or year not plausible', count(*) FROM stg.cmpl
  WHERE faildate ~ '^\d{8}$' AND faildate < '19500101'
UNION ALL SELECT 'impossible calendar date (faildate)', count(*) FROM stg.cmpl
  WHERE faildate ~ '^\d{8}$' AND (substr(faildate,5,2) NOT BETWEEN '01' AND '12' OR substr(faildate,7,2) NOT BETWEEN '01' AND '31')
UNION ALL SELECT 'ldate not YYYYMMDD', count(*) FROM stg.cmpl WHERE ldate !~ '^\d{8}$' OR ldate IS NULL
UNION ALL SELECT 'model year 9999 (unknown)', count(*) FROM stg.cmpl WHERE yeartxt = '9999'
UNION ALL SELECT 'model year not 4 digits', count(*) FROM stg.cmpl WHERE yeartxt !~ '^\d{4}$' OR yeartxt IS NULL
UNION ALL SELECT 'model year outside 1950..2027 (excl 9999)', count(*) FROM stg.cmpl
  WHERE yeartxt ~ '^\d{4}$' AND yeartxt <> '9999' AND (yeartxt::int < 1950 OR yeartxt::int > 2027)
UNION ALL SELECT 'state not 2 uppercase letters', count(*) FROM stg.cmpl WHERE state !~ '^[A-Z]{2}$' OR state IS NULL
UNION ALL SELECT 'miles not numeric', count(*) FROM stg.cmpl WHERE miles !~ '^\d+$' AND coalesce(trim(miles),'') <> ''
UNION ALL SELECT 'miles = 0 (was blank before 2021)', count(*) FROM stg.cmpl WHERE miles = '0'
UNION ALL SELECT 'miles > 500000', count(*) FROM stg.cmpl WHERE miles ~ '^\d+$' AND miles::int > 500000
UNION ALL SELECT 'injured not numeric', count(*) FROM stg.cmpl WHERE injured !~ '^\d+$'
UNION ALL SELECT 'deaths not numeric', count(*) FROM stg.cmpl WHERE deaths !~ '^\d+$'
UNION ALL SELECT 'cmpl_type not in lookup', count(*) FROM stg.cmpl
  WHERE cmpl_type NOT IN ('CAG','CON','DP','EVOQ','EWR','INS','IVOQ','LETR','MAVQ','MIVQ','MVOQ','RC','RP','SVOQ','VOQ') OR cmpl_type IS NULL
UNION ALL SELECT 'cmplid not numeric', count(*) FROM stg.cmpl WHERE cmplid !~ '^\d+$'
UNION ALL SELECT 'recall: rcdate not YYYYMMDD', count(*) FROM stg.rcl WHERE rcdate !~ '^\d{8}$' OR rcdate IS NULL
UNION ALL SELECT 'recall: begin mfg after end mfg', count(*) FROM stg.rcl
  WHERE bgman ~ '^\d{8}$' AND endman ~ '^\d{8}$' AND bgman > endman
UNION ALL SELECT 'recall: duplicate full rows', count(*) - count(DISTINCT (campno, maketxt, modeltxt, yeartxt, compname, rcl_cmpt_id)) FROM stg.rcl;

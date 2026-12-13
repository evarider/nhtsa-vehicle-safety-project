-- 04_profile_checks.sql  (Task 1 starting point)

-- A. Field-count check: tells us if the layout matches the file.
--    Complaints should be mostly 49 or 51 fields; recalls 29 (older may be fewer).
SELECT array_length(string_to_array(line, E'\t'),1) AS n_fields, count(*) AS rows
FROM stg.cmpl_raw GROUP BY 1 ORDER BY 2 DESC;

SELECT array_length(string_to_array(line, E'\t'),1) AS n_fields, count(*) AS rows
FROM stg.rcl_raw GROUP BY 1 ORDER BY 2 DESC;

-- B. Row counts, date range, duplicates (complaints)
SELECT count(*)                          AS total_rows,
       count(DISTINCT cmplid)            AS distinct_cmplid,
       min(ldate) FILTER (WHERE ldate ~ '^\d{8}$') AS first_received,
       max(ldate) FILTER (WHERE ldate ~ '^\d{8}$') AS last_received
FROM stg.cmpl;

-- C. NULL / blank percentage per column (complaints, key columns)
SELECT 'maketxt' AS col, round(100.0*count(*) FILTER (WHERE coalesce(trim(maketxt),'')='')/count(*),2) AS pct_blank FROM stg.cmpl
UNION ALL SELECT 'yeartxt', round(100.0*count(*) FILTER (WHERE coalesce(trim(yeartxt),'')='')/count(*),2) FROM stg.cmpl
UNION ALL SELECT 'faildate', round(100.0*count(*) FILTER (WHERE coalesce(trim(faildate),'')='')/count(*),2) FROM stg.cmpl
UNION ALL SELECT 'state', round(100.0*count(*) FILTER (WHERE coalesce(trim(state),'')='')/count(*),2) FROM stg.cmpl
UNION ALL SELECT 'compdesc', round(100.0*count(*) FILTER (WHERE coalesce(trim(compdesc),'')='')/count(*),2) FROM stg.cmpl;

-- D. Recalls: rows, distinct recall numbers, date range
SELECT count(*) AS total_rows, count(DISTINCT campno) AS distinct_campaigns,
       min(rcdate) FILTER (WHERE rcdate ~ '^\d{8}$') AS first_report,
       max(rcdate) FILTER (WHERE rcdate ~ '^\d{8}$') AS last_report
FROM stg.rcl;

-- E. Sanity sample: top makes in both tables (should look like car brands)
SELECT maketxt, count(*) FROM stg.cmpl GROUP BY 1 ORDER BY 2 DESC LIMIT 10;
SELECT maketxt, count(*) FROM stg.rcl  GROUP BY 1 ORDER BY 2 DESC LIMIT 10;

-- 06c_fix_implausible_deaths.sql  (run after 06 and 06b; part of the rebuild order)
-- Problem found while checking chart 9: 27 complaints report 40-99 deaths each (17 are exactly 99,
-- the maximum of the source NUMBER(2) field). Values 19..39 do not occur, so there is a clear gap:
-- 40+ is treated as a placeholder/typo -> unknown (NULL). 10-18 deaths (51 rows) are kept but
-- flagged in the report as unverified. The raw value is still in stg.cmpl.deaths.
-- The audit trigger (script 09) records each of the 27 changes in complaint_audit.
SET search_path = nhtsa, public;

-- the audit trigger function must not depend on the caller's search_path (bug found while testing)
ALTER FUNCTION fn_complaint_audit() SET search_path = nhtsa, public;

\echo '== BEFORE: rows that will change (evidence for the report)'
SELECT deaths, count(*) AS complaints, sum(deaths) AS deaths_total
FROM complaint WHERE deaths >= 40 GROUP BY 1 ORDER BY 1 DESC;
SELECT sum(deaths) AS total_deaths_before FROM complaint;

ALTER TABLE complaint ALTER COLUMN deaths DROP NOT NULL;      -- allow "unknown"

DELETE FROM transformation_log WHERE problem LIKE 'Implausible death count%';   -- re-runnable
INSERT INTO transformation_log (entity, problem, rule_applied, rows_affected, reason)
SELECT 'complaint', 'Implausible death count (40-99 deaths in one complaint; 99 = field maximum)',
       'deaths set to NULL', count(*),
       'Gap in values between 19 and 39 shows these are placeholders/typos; removed ' || coalesce(sum(deaths),0)
       || ' deaths from totals'
FROM complaint WHERE deaths >= 40;

UPDATE complaint SET deaths = NULL WHERE deaths >= 40;

REFRESH MATERIALIZED VIEW mv_make_year_summary;     -- summary table must not keep the old totals
ANALYZE complaint;

\echo '== AFTER: totals'
SELECT sum(deaths) AS total_deaths, count(*) FILTER (WHERE deaths IS NULL) AS deaths_unknown,
       max(deaths) AS max_deaths FROM complaint;

\echo '== AFTER: deaths by year 2019-2026'
SELECT EXTRACT(YEAR FROM received_date)::int AS year, sum(deaths) AS deaths
FROM complaint WHERE received_date >= DATE '2019-01-01' GROUP BY 1 ORDER BY 1;

\echo '== AFTER: top systems by deaths (recursive roll-up)'
WITH RECURSIVE tree AS (
  SELECT component_id, full_path AS system FROM component WHERE parent_id IS NULL
  UNION ALL
  SELECT c.component_id, t.system FROM component c JOIN tree t ON c.parent_id = t.component_id)
SELECT t.system, count(*) AS complaints, sum(f.deaths) AS deaths,
       round(1000.0 * sum(f.deaths) / count(*), 1) AS deaths_per_1000_complaints
FROM complaint f JOIN tree t ON t.component_id = f.component_id
GROUP BY t.system ORDER BY deaths DESC NULLS LAST LIMIT 10;

\echo '== check injuries for the same problem (99 = field maximum)'
SELECT injured, count(*) AS complaints FROM complaint WHERE injured >= 30 GROUP BY 1 ORDER BY 1 DESC;

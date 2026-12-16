-- 06d_fix_implausible_injuries.sql  (run after 06c; same reasoning as deaths)
-- Found by the injuries check at the end of 06c: 31 complaints report exactly 99 injured (the NUMBER(2)
-- field maximum) plus one at 96. Values between 66 and 95 do not occur, so 90+ is treated as a
-- placeholder/typo -> unknown (NULL). 30-65 injured (a bus-crash-sized event) is kept but flagged.
-- Raw values stay in stg.cmpl.injured; the audit trigger records every changed row.
SET search_path = nhtsa, public;

\echo '== BEFORE: rows that will change'
SELECT injured, count(*) AS complaints, sum(injured) AS injured_total
FROM complaint WHERE injured >= 90 GROUP BY 1 ORDER BY 1 DESC;
SELECT sum(injured) AS total_injured_before FROM complaint;

ALTER TABLE complaint ALTER COLUMN injured DROP NOT NULL;

DELETE FROM transformation_log WHERE problem LIKE 'Implausible injury count%';
INSERT INTO transformation_log (entity, problem, rule_applied, rows_affected, reason)
SELECT 'complaint', 'Implausible injury count (90-99 injured in one complaint; 99 = field maximum)',
       'injured set to NULL', count(*),
       'Gap in values between 66 and 95 shows these are placeholders/typos; removed ' || coalesce(sum(injured),0)
       || ' injuries from totals'
FROM complaint WHERE injured >= 90;

UPDATE complaint SET injured = NULL WHERE injured >= 90;

REFRESH MATERIALIZED VIEW mv_make_year_summary;
ANALYZE complaint;

\echo '== AFTER: totals'
SELECT sum(injured) AS total_injured, count(*) FILTER (WHERE injured IS NULL) AS injured_unknown,
       max(injured) AS max_injured FROM complaint;

\echo '== AFTER: injuries by year 2019-2026'
SELECT EXTRACT(YEAR FROM received_date)::int AS year, sum(injured) AS injured
FROM complaint WHERE received_date >= DATE '2019-01-01' GROUP BY 1 ORDER BY 1;

\echo '== all fixes so far in the transformation log'
SELECT log_id, left(problem, 70) AS problem, rows_affected FROM transformation_log ORDER BY log_id;

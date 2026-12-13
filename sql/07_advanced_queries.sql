-- 07_advanced_queries.sql  (Task 4: 11 queries + 3 views)
-- Run: psql -U postgres -d adbms_nhtsa -f sql\07_advanced_queries.sql > results_07.txt
-- Before any extra indexes exist, so slow ones here feed Task 5 (EXPLAIN comparisons).
\timing on
SET search_path = nhtsa, public;

-- ===================== VIEWS =====================
CREATE OR REPLACE VIEW v_complaint_detail AS
SELECT c.cmplid, c.received_date, c.fail_date, mk.make_name, vm.model_name, vm.model_year,
       comp.full_path AS component, c.source_code, c.prod_type, c.consumer_state,
       c.crash, c.fire, c.injured, c.deaths, c.miles
FROM complaint c
JOIN vehicle_model vm ON vm.model_id = c.model_id
JOIN make mk          ON mk.make_id  = vm.make_id
LEFT JOIN component comp ON comp.component_id = c.component_id;

CREATE OR REPLACE VIEW v_make_year_summary AS
SELECT mk.make_name, EXTRACT(YEAR FROM c.received_date)::int AS received_year,
       count(*) AS complaints, sum(c.injured) AS injured, sum(c.deaths) AS deaths,
       count(*) FILTER (WHERE c.fire)  AS fires,
       count(*) FILTER (WHERE c.crash) AS crashes
FROM complaint c
JOIN vehicle_model vm ON vm.model_id = c.model_id
JOIN make mk          ON mk.make_id  = vm.make_id
GROUP BY mk.make_name, EXTRACT(YEAR FROM c.received_date);

CREATE OR REPLACE VIEW v_recall_coverage AS
SELECT vm.model_id, mk.make_name, vm.model_name, vm.model_year,
       COALESCE(cc.complaints,0) AS complaints, COALESCE(cc.deaths,0) AS deaths,
       COALESCE(rc.recalls,0) AS recall_campaigns
FROM vehicle_model vm
JOIN make mk ON mk.make_id = vm.make_id
LEFT JOIN (SELECT model_id, count(*) AS complaints, sum(deaths) AS deaths FROM complaint GROUP BY model_id) cc
       ON cc.model_id = vm.model_id
LEFT JOIN (SELECT model_id, count(DISTINCT campno) AS recalls FROM recall_affected GROUP BY model_id) rc
       ON rc.model_id = vm.model_id;

-- ===================== Q1  window: RANK  (top 3 makes per year) =====================
WITH yearly AS (
  SELECT make_name, received_year AS yr, complaints FROM v_make_year_summary
), ranked AS (
  SELECT *, RANK() OVER (PARTITION BY yr ORDER BY complaints DESC) AS rnk FROM yearly
)
SELECT yr, rnk, make_name, complaints FROM ranked WHERE rnk <= 3 AND yr >= 2015 ORDER BY yr, rnk;

-- ===================== Q2  window: LAG  (year-over-year change, 5 biggest makes) =====================
WITH top5 AS (
  SELECT make_name FROM v_make_year_summary GROUP BY make_name ORDER BY sum(complaints) DESC LIMIT 5
), x AS (
  SELECT s.make_name, s.received_year AS yr, s.complaints,
         LAG(s.complaints) OVER (PARTITION BY s.make_name ORDER BY s.received_year) AS prev_year
  FROM v_make_year_summary s WHERE s.make_name IN (SELECT make_name FROM top5)
)
SELECT make_name, yr, complaints, prev_year,
       round(100.0 * (complaints - prev_year) / NULLIF(prev_year,0), 1) AS pct_change
FROM x WHERE yr >= 2015 ORDER BY make_name, yr;

-- ===================== Q3  window: running total  (cumulative deaths and injuries) =====================
SELECT received_year, sum(deaths) AS deaths, sum(injured) AS injured,
       sum(sum(deaths)) OVER (ORDER BY received_year) AS cumulative_deaths
FROM v_make_year_summary GROUP BY received_year ORDER BY received_year;

-- ===================== Q4  RECURSIVE CTE  (roll complaints up the component hierarchy) =====================
WITH RECURSIVE tree AS (
  SELECT component_id, component_id AS root_id, full_path AS system
  FROM component WHERE parent_id IS NULL
  UNION ALL
  SELECT c.component_id, t.root_id, t.system
  FROM component c JOIN tree t ON c.parent_id = t.component_id
)
SELECT t.system, count(*) AS complaints, sum(f.deaths) AS deaths,
       round(100.0 * count(*) FILTER (WHERE f.fire) / count(*), 2) AS pct_fire
FROM complaint f JOIN tree t ON t.component_id = f.component_id
GROUP BY t.system ORDER BY complaints DESC LIMIT 15;

-- ===================== Q5  ROLLUP  (make > model year subtotals) =====================
SELECT mk.make_name, vm.model_year, count(*) AS complaints
FROM complaint c JOIN vehicle_model vm ON vm.model_id = c.model_id JOIN make mk ON mk.make_id = vm.make_id
WHERE mk.make_name IN ('FORD','TOYOTA','HONDA') AND vm.model_year >= 2018
GROUP BY ROLLUP (mk.make_name, vm.model_year) ORDER BY mk.make_name NULLS LAST, vm.model_year NULLS LAST;

-- ===================== Q6  GROUPING SETS  (product type x complaint source) =====================
SELECT CASE WHEN GROUPING(c.prod_type) = 1 THEN 'ALL TYPES' ELSE COALESCE(c.prod_type,'?') END AS prod_type,
       CASE WHEN GROUPING(c.source_code) = 1 THEN 'ALL SOURCES' ELSE COALESCE(c.source_code,'?') END AS source,
       count(*) AS complaints, sum(c.deaths) AS deaths
FROM complaint c
GROUP BY GROUPING SETS ((c.prod_type, c.source_code), (c.prod_type), (c.source_code), ())
ORDER BY GROUPING(c.prod_type), GROUPING(c.source_code), complaints DESC;

-- ===================== Q7  CTE + joins across both datasets  (complaints vs recalls per model) =====================
SELECT make_name, model_name, model_year, complaints, deaths, recall_campaigns,
       round(complaints::numeric / NULLIF(recall_campaigns,0), 1) AS complaints_per_recall
FROM v_recall_coverage
WHERE model_year IS NOT NULL
ORDER BY complaints DESC LIMIT 20;

-- ===================== Q8  scalar subquery  (models with above-average deaths per complaint) =====================
SELECT make_name, model_name, model_year, complaints, deaths,
       round(100.0 * deaths / complaints, 2) AS deaths_per_100_complaints
FROM v_recall_coverage
WHERE complaints >= 500
  AND deaths::numeric / complaints > (SELECT sum(deaths)::numeric / count(*) FROM complaint)
ORDER BY deaths_per_100_complaints DESC LIMIT 15;

-- ===================== Q9a  EXCEPT  (makes with >=1000 complaints but NO recall rows) =====================
SELECT mk.make_name FROM complaint c JOIN vehicle_model vm ON vm.model_id = c.model_id JOIN make mk ON mk.make_id = vm.make_id
GROUP BY mk.make_name HAVING count(*) >= 1000
EXCEPT
SELECT mk.make_name FROM recall_affected r JOIN vehicle_model vm ON vm.model_id = r.model_id JOIN make mk ON mk.make_id = vm.make_id
ORDER BY 1;

-- ===================== Q9b  INTERSECT  (makes present in both datasets, count only) =====================
SELECT count(*) AS makes_in_both FROM (
  SELECT mk.make_name FROM complaint c JOIN vehicle_model vm ON vm.model_id = c.model_id JOIN make mk ON mk.make_id = vm.make_id
  INTERSECT
  SELECT mk.make_name FROM recall_affected r JOIN vehicle_model vm ON vm.model_id = r.model_id JOIN make mk ON mk.make_id = vm.make_id
) x;

-- ===================== Q10 TEMPORAL: monthly trend with 12-month moving average =====================
WITH m AS (
  SELECT date_trunc('month', received_date)::date AS month, count(*) AS n
  FROM complaint WHERE received_date >= DATE '2015-01-01' GROUP BY 1
)
SELECT month, n,
       round(avg(n) OVER (ORDER BY month ROWS BETWEEN 11 PRECEDING AND CURRENT ROW), 0) AS moving_avg_12m
FROM m ORDER BY month;

-- ===================== Q11 temporal: reporting delay (days from incident to report) by source =====================
SELECT source_code, count(*) AS complaints,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY received_date - fail_date) AS median_days_to_report,
       percentile_cont(0.9) WITHIN GROUP (ORDER BY received_date - fail_date) AS p90_days_to_report
FROM complaint WHERE fail_date IS NOT NULL AND received_date >= fail_date
GROUP BY source_code HAVING count(*) >= 1000 ORDER BY complaints DESC;

-- 08_performance.sql  (Task 5: before/after EXPLAIN ANALYZE, 3 techniques)
-- Run TWICE (second run has a warm cache) and keep the second output:
--   psql -U postgres -d adbms_nhtsa -f sql\08_performance.sql > results_08.txt
--   Select-String -Path results_08.txt -Pattern '^== |Execution Time'
-- Re-runnable: it drops its own indexes/views first so BEFORE is always un-indexed.
\pset pager off
SET search_path = nhtsa, public;

DROP INDEX IF EXISTS nhtsa.idx_complaint_model_id;
DROP INDEX IF EXISTS nhtsa.idx_complaint_received_date;
DROP INDEX IF EXISTS nhtsa.idx_complaint_state_date;
DROP INDEX IF EXISTS nhtsa.idx_complaint_fire_date;
DROP INDEX IF EXISTS nhtsa.idx_recall_affected_model_id;
DROP MATERIALIZED VIEW IF EXISTS nhtsa.mv_make_year_summary;
ANALYZE;

-- ======================= BEFORE (no extra indexes) =======================
\echo '== W1 BEFORE: one vehicle (Toyota Camry 2018) -> its complaints'
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*), sum(c.deaths)
FROM complaint c JOIN vehicle_model vm ON vm.model_id = c.model_id JOIN make mk ON mk.make_id = vm.make_id
WHERE mk.make_name = 'TOYOTA' AND vm.model_name = 'CAMRY' AND vm.model_year = 2018;

\echo '== W2 BEFORE: fire complaints in one quarter'
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*) FROM complaint
WHERE received_date BETWEEN DATE '2024-01-01' AND DATE '2024-03-31' AND fire;

\echo '== W3 BEFORE: California complaints since 2023'
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*), sum(injured) FROM complaint
WHERE consumer_state = 'CA' AND received_date >= DATE '2023-01-01';

\echo '== W4 BEFORE: yearly deaths with running total (full-table aggregate = Q3)'
EXPLAIN (ANALYZE, BUFFERS)
SELECT received_year, sum(deaths) AS deaths, sum(sum(deaths)) OVER (ORDER BY received_year) AS cumulative_deaths
FROM v_make_year_summary GROUP BY received_year ORDER BY received_year;

-- ======================= TECHNIQUE 1: B-tree indexes =======================
CREATE INDEX idx_complaint_model_id      ON complaint (model_id);
CREATE INDEX idx_complaint_received_date ON complaint (received_date);
CREATE INDEX idx_complaint_state_date    ON complaint (consumer_state, received_date);   -- composite
CREATE INDEX idx_recall_affected_model_id ON recall_affected (model_id);
ANALYZE complaint;
ANALYZE recall_affected;

\echo '== W1 AFTER B-tree on model_id'
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*), sum(c.deaths)
FROM complaint c JOIN vehicle_model vm ON vm.model_id = c.model_id JOIN make mk ON mk.make_id = vm.make_id
WHERE mk.make_name = 'TOYOTA' AND vm.model_name = 'CAMRY' AND vm.model_year = 2018;

\echo '== W2 AFTER B-tree on received_date'
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*) FROM complaint
WHERE received_date BETWEEN DATE '2024-01-01' AND DATE '2024-03-31' AND fire;

\echo '== W3 AFTER composite (consumer_state, received_date)'
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*), sum(injured) FROM complaint
WHERE consumer_state = 'CA' AND received_date >= DATE '2023-01-01';

\echo '== W4 AFTER B-tree indexes (expected: NO real help, still scans everything)'
EXPLAIN (ANALYZE, BUFFERS)
SELECT received_year, sum(deaths) AS deaths, sum(sum(deaths)) OVER (ORDER BY received_year) AS cumulative_deaths
FROM v_make_year_summary GROUP BY received_year ORDER BY received_year;

-- ======================= TECHNIQUE 2: partial index =======================
CREATE INDEX idx_complaint_fire_date ON complaint (received_date) WHERE fire;
ANALYZE complaint;

\echo '== W2 AFTER partial index (received_date WHERE fire)'
EXPLAIN (ANALYZE, BUFFERS)
SELECT count(*) FROM complaint
WHERE received_date BETWEEN DATE '2024-01-01' AND DATE '2024-03-31' AND fire;

\echo '== index sizes (cost of indexing)'
SELECT indexrelname AS index_name, pg_size_pretty(pg_relation_size(indexrelid)) AS size
FROM pg_stat_user_indexes WHERE schemaname = 'nhtsa' AND indexrelname LIKE 'idx_%' ORDER BY 1;
SELECT pg_size_pretty(pg_relation_size('nhtsa.complaint')) AS complaint_table_size;

-- ======================= TECHNIQUE 3: materialized view (denormalised summary) =======================
CREATE MATERIALIZED VIEW mv_make_year_summary AS SELECT * FROM v_make_year_summary;
CREATE INDEX ON mv_make_year_summary (received_year);
ANALYZE mv_make_year_summary;

\echo '== W4 AFTER materialized view'
EXPLAIN (ANALYZE, BUFFERS)
SELECT received_year, sum(deaths) AS deaths, sum(sum(deaths)) OVER (ORDER BY received_year) AS cumulative_deaths
FROM mv_make_year_summary GROUP BY received_year ORDER BY received_year;

-- ======================= OPTIONAL: text search (takes several minutes to build) =======================
-- Uncomment to show a B-tree CANNOT help LIKE '%x%' but a trigram GIN index can.
-- CREATE EXTENSION IF NOT EXISTS pg_trgm;
-- \echo '== W5 BEFORE: narrative search'
-- EXPLAIN (ANALYZE, BUFFERS) SELECT count(*) FROM complaint_narrative WHERE description ILIKE '%airbag%';
-- CREATE INDEX idx_narr_trgm ON complaint_narrative USING gin (description gin_trgm_ops);
-- ANALYZE complaint_narrative;
-- \echo '== W5 AFTER trigram GIN'
-- EXPLAIN (ANALYZE, BUFFERS) SELECT count(*) FROM complaint_narrative WHERE description ILIKE '%airbag%';

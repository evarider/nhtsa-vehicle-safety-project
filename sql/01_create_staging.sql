-- 01_create_staging.sql
-- Run from W:\Projects\ADBMS against database adbms_nhtsa.
-- Strategy: load every raw line untouched into a one-column table, then split
-- on TAB in SQL. This never fails on short/long rows (older rows have fewer
-- fields) and keeps the pipeline 100% SQL and reproducible.

CREATE SCHEMA IF NOT EXISTS stg;

DROP TABLE IF EXISTS stg.cmpl_raw CASCADE;
DROP TABLE IF EXISTS stg.rcl_raw  CASCADE;

CREATE TABLE stg.cmpl_raw (raw_id BIGSERIAL PRIMARY KEY, line TEXT);
CREATE TABLE stg.rcl_raw  (raw_id BIGSERIAL PRIMARY KEY, line TEXT);

-- Reconciliation log used later for raw -> staging -> final row counts
CREATE TABLE IF NOT EXISTS stg.load_log (
    log_id      SERIAL PRIMARY KEY,
    stage       TEXT NOT NULL,
    table_name  TEXT NOT NULL,
    row_count   BIGINT NOT NULL,
    note        TEXT,
    logged_at   TIMESTAMP DEFAULT now()
);

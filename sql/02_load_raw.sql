-- 02_load_raw.sql
-- Run with psql from W:\Projects\ADBMS (paths are relative to that folder).
-- \copy runs client-side, so no server file-permission problems on Windows.
-- Delimiter/quote are rarely-used control characters so every line lands intact
-- in one column. LATIN1 accepts any byte (no encoding errors).
-- Safe to re-run: it empties the raw tables and the log first.

TRUNCATE stg.cmpl_raw, stg.rcl_raw RESTART IDENTITY;
TRUNCATE stg.load_log RESTART IDENTITY;

\copy stg.cmpl_raw (line) FROM 'raw/FLAT_CMPL.txt' WITH (FORMAT csv, DELIMITER E'\x1f', QUOTE E'\x1e', ESCAPE E'\x1e', ENCODING 'LATIN1')

\copy stg.rcl_raw (line) FROM 'raw/FLAT_RCL_POST_2010.txt' WITH (FORMAT csv, DELIMITER E'\x1f', QUOTE E'\x1e', ESCAPE E'\x1e', ENCODING 'LATIN1')

INSERT INTO stg.load_log(stage, table_name, row_count, note)
SELECT 'raw', 'stg.cmpl_raw', count(*), 'FLAT_CMPL.txt' FROM stg.cmpl_raw;
INSERT INTO stg.load_log(stage, table_name, row_count, note)
SELECT 'raw', 'stg.rcl_raw', count(*), 'FLAT_RCL_POST_2010.txt' FROM stg.rcl_raw;

SELECT * FROM stg.load_log;

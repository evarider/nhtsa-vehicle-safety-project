-- 10_concurrency_demo.sql  (Task 6b: concurrency, needs TWO sessions)
-- Use two pgAdmin Query Tool tabs (or two psql windows) on adbms_nhtsa. Run the SETUP once, then
-- follow each demo step by step: lines marked [A] go to session A, lines marked [B] to session B.
-- Take a screenshot / copy the output of each demo for the report.

-- ============ SETUP (either session, once) ============
SET search_path = nhtsa, public;
DROP TABLE IF EXISTS cc_demo;
CREATE TABLE cc_demo (id INT PRIMARY KEY, value INT NOT NULL);
INSERT INTO cc_demo VALUES (1, 100), (2, 200);

-- ============ DEMO 1: row lock - the second writer waits ============
-- [A] BEGIN;
-- [A] UPDATE nhtsa.cc_demo SET value = value + 1 WHERE id = 1;          -- do NOT commit yet
-- [B] UPDATE nhtsa.cc_demo SET value = value + 10 WHERE id = 1;         -- hangs (waiting for A)
-- [C or any] SELECT pid, state, wait_event_type, wait_event, left(query,50) AS query
--            FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock';
-- [A] COMMIT;                                                            -- B finishes immediately
-- [B] SELECT * FROM nhtsa.cc_demo;                                       -- id 1 = 111 (no lost update)

-- ============ DEMO 2: READ COMMITTED vs REPEATABLE READ (non-repeatable read) ============
-- [A] BEGIN;                                                             -- default READ COMMITTED
-- [A] SELECT value FROM nhtsa.cc_demo WHERE id = 2;                      -- 200
-- [B] UPDATE nhtsa.cc_demo SET value = 999 WHERE id = 2;                 -- autocommits
-- [A] SELECT value FROM nhtsa.cc_demo WHERE id = 2;                      -- 999  (value changed inside A's transaction)
-- [A] COMMIT;
--  ...now repeat with REPEATABLE READ:
-- [B] UPDATE nhtsa.cc_demo SET value = 200 WHERE id = 2;                 -- reset
-- [A] BEGIN ISOLATION LEVEL REPEATABLE READ;
-- [A] SELECT value FROM nhtsa.cc_demo WHERE id = 2;                      -- 200
-- [B] UPDATE nhtsa.cc_demo SET value = 999 WHERE id = 2;
-- [A] SELECT value FROM nhtsa.cc_demo WHERE id = 2;                      -- still 200 (snapshot)
-- [A] COMMIT;

-- ============ DEMO 3: write conflict under REPEATABLE READ ============
-- [B] UPDATE nhtsa.cc_demo SET value = 200 WHERE id = 2;                 -- reset
-- [A] BEGIN ISOLATION LEVEL REPEATABLE READ;
-- [A] SELECT value FROM nhtsa.cc_demo WHERE id = 2;
-- [B] UPDATE nhtsa.cc_demo SET value = 555 WHERE id = 2;                 -- commits
-- [A] UPDATE nhtsa.cc_demo SET value = value + 1 WHERE id = 2;
--      -> ERROR: could not serialize access due to concurrent update    (expected; application must retry)
-- [A] ROLLBACK;

-- ============ DEMO 4: deadlock (PostgreSQL detects it and aborts one session) ============
-- [A] BEGIN;  UPDATE nhtsa.cc_demo SET value = value + 1 WHERE id = 1;
-- [B] BEGIN;  UPDATE nhtsa.cc_demo SET value = value + 1 WHERE id = 2;
-- [A] UPDATE nhtsa.cc_demo SET value = value + 1 WHERE id = 2;           -- waits for B
-- [B] UPDATE nhtsa.cc_demo SET value = value + 1 WHERE id = 1;           -- circular wait
--      -> after ~1 s one session gets: ERROR: deadlock detected
-- [A] ROLLBACK;   [B] ROLLBACK;

-- ============ CLEAN UP ============
-- DROP TABLE nhtsa.cc_demo;

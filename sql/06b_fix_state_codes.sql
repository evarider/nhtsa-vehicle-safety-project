-- 06b_fix_state_codes.sql  (run once after 06_etl.sql; part of the rebuild order)
-- Problem: 06 accepted any 2-letter code, so us_state held ~20 junk codes (typos/placeholders).
-- Rule: keep only the 50 states, DC, US territories and military mail codes; others -> NULL.
SET search_path = nhtsa, public;

CREATE TEMP TABLE valid_state (code CHAR(2) PRIMARY KEY);
INSERT INTO valid_state VALUES
 ('AL'),('AK'),('AZ'),('AR'),('CA'),('CO'),('CT'),('DE'),('FL'),('GA'),('HI'),('ID'),('IL'),('IN'),
 ('IA'),('KS'),('KY'),('LA'),('ME'),('MD'),('MA'),('MI'),('MN'),('MS'),('MO'),('MT'),('NE'),('NV'),
 ('NH'),('NJ'),('NM'),('NY'),('NC'),('ND'),('OH'),('OK'),('OR'),('PA'),('RI'),('SC'),('SD'),('TN'),
 ('TX'),('UT'),('VT'),('VA'),('WA'),('WV'),('WI'),('WY'),
 ('DC'),('PR'),('VI'),('GU'),('AS'),('MP'),('AA'),('AE'),('AP');

-- 1) what will be removed (paste this output to your notes / report)
SELECT consumer_state AS removed_code, count(*) AS complaints
FROM complaint WHERE consumer_state NOT IN (SELECT code FROM valid_state)
GROUP BY 1 ORDER BY 2 DESC;

-- 2) log, then fix
INSERT INTO transformation_log (entity, problem, rule_applied, rows_affected, reason)
SELECT 'complaint', '2-letter state code that is not a real state/territory/military code',
       'consumer_state set to NULL; code removed from us_state', count(*),
       'Typos and placeholders would pollute geographic charts'
FROM complaint WHERE consumer_state NOT IN (SELECT code FROM valid_state);

UPDATE complaint SET consumer_state = NULL
WHERE consumer_state NOT IN (SELECT code FROM valid_state);

DELETE FROM us_state WHERE state_code NOT IN (SELECT code FROM valid_state);

SELECT count(*) AS us_state_rows_now FROM us_state;

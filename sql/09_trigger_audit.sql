-- 09_trigger_audit.sql  (Task 6a: two triggers + demo)
-- Run: psql -U postgres -d adbms_nhtsa -f sql\09_trigger_audit.sql > results_09.txt
--  1) validation trigger: blocks a complaint whose incident date is after its received date
--  2) audit trigger: records old/new row (as JSON) whenever a complaint is updated or deleted
SET search_path = nhtsa, public;

DROP TRIGGER IF EXISTS trg_complaint_validate ON complaint;
DROP TRIGGER IF EXISTS trg_complaint_audit    ON complaint;
DROP TABLE   IF EXISTS complaint_audit;

CREATE TABLE complaint_audit (
  audit_id   BIGSERIAL PRIMARY KEY,
  cmplid     INTEGER     NOT NULL,
  operation  CHAR(1)     NOT NULL CHECK (operation IN ('U','D')),
  changed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  changed_by TEXT        NOT NULL DEFAULT current_user,
  old_row    JSONB,
  new_row    JSONB
);

CREATE OR REPLACE FUNCTION fn_complaint_validate() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.fail_date IS NOT NULL AND NEW.fail_date > NEW.received_date THEN
    RAISE EXCEPTION 'complaint %: incident date (%) is after received date (%)',
                    NEW.cmplid, NEW.fail_date, NEW.received_date
          USING ERRCODE = 'check_violation';
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER trg_complaint_validate
BEFORE INSERT OR UPDATE ON complaint
FOR EACH ROW EXECUTE FUNCTION fn_complaint_validate();

CREATE OR REPLACE FUNCTION fn_complaint_audit() RETURNS trigger
LANGUAGE plpgsql SET search_path = nhtsa, public AS $$   -- pinned: works from any session
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF to_jsonb(OLD) IS DISTINCT FROM to_jsonb(NEW) THEN
      INSERT INTO complaint_audit (cmplid, operation, old_row, new_row)
      VALUES (OLD.cmplid, 'U', to_jsonb(OLD), to_jsonb(NEW));
    END IF;
    RETURN NEW;
  ELSE
    INSERT INTO complaint_audit (cmplid, operation, old_row, new_row)
    VALUES (OLD.cmplid, 'D', to_jsonb(OLD), NULL);
    RETURN OLD;
  END IF;
END $$;

CREATE TRIGGER trg_complaint_audit
AFTER UPDATE OR DELETE ON complaint
FOR EACH ROW EXECUTE FUNCTION fn_complaint_audit();

-- ---------------- DEMO (all inside a transaction that is rolled back) ----------------
\echo '== DEMO 1: audit trigger records an update'
BEGIN;
UPDATE complaint SET injured = injured + 1 WHERE cmplid = 1;
SELECT audit_id, cmplid, operation,
       old_row->>'injured' AS old_injured, new_row->>'injured' AS new_injured, changed_by
FROM complaint_audit ORDER BY audit_id DESC LIMIT 3;

\echo '== DEMO 2: validation trigger blocks a bad update (an ERROR below is the expected result)'
UPDATE complaint SET fail_date = received_date + 10 WHERE cmplid = 2;
ROLLBACK;

\echo '== after ROLLBACK the audit table is unchanged (expect 0 rows):'
SELECT count(*) AS audit_rows FROM complaint_audit;

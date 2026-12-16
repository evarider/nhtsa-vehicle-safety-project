# NHTSA Vehicle Complaints and Recalls: Advanced DBMS Semester Project

Advanced Database Management Systems, Complex Computing Problem (Dataset 5, Section A).
Team: Abdulrahman (4458), Vadud Bangash (4551), Ali Raza (4560). Individual contributions: see Appendix B in the report.

We load two public NHTSA files into PostgreSQL, clean them with documented SQL rules, normalise them to about 3NF,
link complaints to recalls through make + model + model year, and analyse them with advanced SQL, indexing,
triggers and charts.

| File | Rows | Period |
|---|---|---|
| `FLAT_CMPL.txt` (consumer complaints, 51 fields) | 2,277,123 | 1995-01-01 to 2026-12-10 |
| `FLAT_RCL_POST_2010.txt` (recalls, 29 fields) | 249,324 (15,483 campaigns) | 2010-01-01 to 2026-12-10 |

Source: NHTSA data downloads page (nhtsa.gov, "Data sets and APIs"). Files were marked updated 12 Dec 2026 and loaded on 13 Dec 2026.
NHTSA is a US federal agency and publishes these files for public use; check the terms on the download page before reuse.

## Repository layout
```
sql/       numbered SQL scripts (run in the order below)
python/    11_charts.py (plots only; all numbers come from SQL)
charts/    the 9 PNG charts and findings.txt
docs/      data_dictionary.md, ER diagram, ethics_and_limitations.md, screenshots
results_*.txt   saved output of the scripts (evidence)
raw/       NOT in git: put the two NHTSA data files here
```

## Requirements
PostgreSQL 15 or newer, `psql` on the PATH, Python 3 with `pandas`, `matplotlib`, `psycopg2-binary`. About 3 GB free disk.

## Rebuild from scratch
1. Download `FLAT_CMPL.zip` and `FLAT_RCL_POST_2010.zip` from the NHTSA page, unzip into `raw/`
   so that `raw/FLAT_CMPL.txt` and `raw/FLAT_RCL_POST_2010.txt` exist.
2. Create the database, then run the scripts **from the repository root** in this order:

```powershell
$env:PGPASSWORD = "your_password"
psql -U postgres -c "CREATE DATABASE adbms_nhtsa;"
foreach ($f in "01_create_staging","02_load_raw","03_split_staging","04_profile_checks","04b_quality_checks",
                "05_create_schema","06_etl","06b_fix_state_codes","06c_fix_implausible_deaths",
                "06d_fix_implausible_injuries","07_advanced_queries","08_performance","09_trigger_audit") {
  psql -U postgres -d adbms_nhtsa -f "sql\$f.sql" -o "results_$f.txt"
}
python python\11_charts.py
```

| Script | Task | What it does | Approx. time |
|---|---|---|---|
| `01_create_staging` | ETL | Schema `stg`, raw tables, load log | seconds |
| `02_load_raw` | ETL | Loads every raw line untouched (LATIN1) | 1 min |
| `03_split_staging` | ETL | Splits lines on tabs into 51 and 29 text columns | about 14 min |
| `04_profile_checks`, `04b_quality_checks` | Profiling | Field counts, NULL %, anomalies | seconds |
| `05_create_schema` | Schema | 12 normalised tables with keys and CHECKs, schema `nhtsa` | seconds |
| `06_etl` | ETL | Cleaning rules, dimensions, facts, `transformation_log`, row-count reconciliation | about 11 min |
| `06b`, `06c`, `06d` | ETL | Fix invalid state codes, placeholder death counts (40+), placeholder injury counts (90+) | seconds |
| `07_advanced_queries` | Advanced SQL | 11 queries and 3 views | about 20 s |
| `08_performance` | Performance | Before/after `EXPLAIN ANALYZE`: B-tree, composite, partial index, materialized view | a few min |
| `09_trigger_audit` | Triggers | Validation trigger and audit trigger with demo | seconds |
| `10_concurrency_demo` | Concurrency | **Manual**: needs two sessions, see the comments in the file | 10 min |
| `python/11_charts.py` | EDA | 9 charts and `charts/findings.txt` | 1-2 min |

Expected checkpoints: `stg.cmpl_raw` = 2,277,123 and `stg.rcl_raw` = 249,324; `nhtsa.complaint` = 2,277,123 (0 rejected);
`nhtsa.recall_campaign` = 15,483; `nhtsa.recall_affected` = 116,216 (133,108 exact duplicates collapsed);
`nhtsa.us_state` = 59. `psql` prints the reconciliation table at the end of `06_etl`.

## Key design decisions
- Raw text is never altered; every cleaning rule is applied on the way to `nhtsa.*` and logged in `nhtsa.transformation_log`.
- Unknown or implausible values become NULL instead of being guessed.
- Dealer and operator names (personal data) are not carried into `nhtsa.*`.
- Deliberate denormalisation: `component.full_path` and `depth`, the materialized view `mv_make_year_summary`, and `city` kept as text.

## Known limitations
Recalls start in 2010 but complaints in 1995; complaints are voluntary reports, not confirmed defects; there are no sales
figures, so failure rates cannot be computed. See `docs/ethics_and_limitations.md`.

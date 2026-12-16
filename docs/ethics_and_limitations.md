# Critical Evaluation, Ethics and Limitations (Task 8)

## 1. What the data can and cannot support
| We can say | We cannot say |
|---|---|
| How many complaints were filed per make, system, state and year | That one make or model is more defective than another (no sales or registration counts, so no failure rates) |
| Which systems are most often linked to fires or deaths in complaints | That a complaint means a defect exists (complaints are voluntary, unverified reports) |
| Whether heavily complained-about vehicles also have recall campaigns in our data | That complaints cause recalls, or that a missing recall means NHTSA ignored a problem (recall file starts in 2010) |
| That reporting volume has risen recently (12-month average about 8,200 to 9,450 a month, Jan 2025 to Mar 2026) | That vehicles became less safe; reporting also depends on awareness, channels and NHTSA's own systems |

## 2. Bias and data-quality risks
- **Reporting bias:** only people who notice, care and know how to report appear. News coverage and recalls can trigger waves of complaints.
- **Exposure bias:** Ford, Chevrolet and Dodge lead because they sold more vehicles. Counts are not rates.
- **Time-window mismatch:** complaints start in 1995, recalls in 2010. Older models show zero recalls partly for this reason, and some discontinued brands appear as "complaints but no recalls".
- **Name-based matching:** complaints and recalls are joined on make + model + year after trimming and upper-casing. Spelling differences between the files (for example "F-150" and "F150") can hide a match.
- **System change:** NHTSA changed its complaint system in May 2021; blank numeric values became 0 and some names were revised, so before/after comparisons are not perfectly clean.
- **Missing data:** after cleaning, 51.0% of complaints have no mileage, 5.1% no incident date, 3.6% no model year. Averages use only the complaints that report a value, which may not be typical.
- **Placeholders and test records:** we found 27 complaints with 40-99 deaths and 32 with 90-99 injured (99 is the field maximum, nothing between 19-39 and 66-95), plus test-like rows (`TBD_TEST`, `UNKNOWN1`). The extreme values were set to NULL. We kept 51 complaints with 10-18 deaths and some with 30-65 injured: rare but possible, and unverified. Our thresholds are judgement calls.
- **Cleaning choices:** upper-casing merges variants but cannot fix genuine misspellings. Duplicate recall rows were collapsed by exact match only. Potential units per recall use the maximum over a campaign's rows, which is an assumption.

## 3. Privacy
- **Excluded on purpose:** dealer name, phone, city, state and ZIP, and the vehicle operator's name were not loaded into `nhtsa.*`.
- **Still present:** consumer city, state, the first 11 characters of the VIN, and free-text narratives. The narratives are written by people and may contain names, phone numbers or other details. We did not read all 2.3 million descriptions, so we treat them as potentially personal and do not publish them in the report or slides.
- **Raw files** stay in `raw/` and are excluded from the GitHub repository. Only code, documents and aggregate results are shared.
- **Audit trail:** the audit table stores old and new row values (including city and VIN) as JSON, so it needs the same access protection as the main table.

## 4. Licensing and source
The data is published by NHTSA, a US federal agency, on its public data downloads page. We cite the source and file dates in the README (files marked updated 12 Dec 2026, loaded 13 Dec 2026). The reuse terms should be checked on the NHTSA page before any redistribution. Our own SQL and Python code is original coursework.

## 5. Responsible use
Complaint counts could unfairly damage a manufacturer's reputation or give consumers false confidence if misread as safety rankings. Any published result should state that it counts reports, not defects, and should show the limitations above. Results about deaths and injuries should be described as "reported in complaints".

## 6. Competing requirements and how we resolved them
| Tension | Our decision | Evidence |
|---|---|---|
| Integrity vs speed | Foreign keys, CHECK constraints and two triggers, accepting slower writes; speed recovered with targeted indexes | Scripts 05, 09; index sizes in `results_08.txt` |
| Fidelity vs cleanliness | Raw text kept in `stg.*`; bad values become NULL, not guesses; test-like rows left visible | `transformation_log` (20 rules) |
| Storage vs performance | 5 indexes and a materialized view traded disk and refresh effort for speed; one index (state + date) did not help and costs 49 MB | `results_08.txt` (W3) |
| Depth vs clarity | 9 charts with one-sentence findings; details left in the appendix and repository | Report, slides |
| Speed vs reproducibility | Everything is numbered, re-runnable SQL (about 40 minutes end to end) instead of manual one-off fixes | README rebuild steps |

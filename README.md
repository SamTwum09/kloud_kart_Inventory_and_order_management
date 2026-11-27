# Kloud Kart SQL lab

Diagnosis, solution and write-up for Kloud Kart Ltd.'s database: stop overselling, make the Monday spending report fast, show low stock through the category tree, and keep a trail of every stock movement.

## Start here

| If you want to see... | Open |
|---|---|
| What I would tell Nana (one page) | `client_memo.md` |
| Every data problem, how I found it, what it costs, ranked | `data_findings.md` |
| Why I built it this way, and what I rejected | `decisions/` and `decision_notes.md` |
| Every change made to the schema | `schema_changes.md` |
| The timings, before and after | `measurement_report.md` |
| The extra feature beyond the brief | `improvement.md` |
| The SQL | `sql/` |
| The proof (build output, race test, comparisons) | `evidence/` |

## What is in the repository

```
client_memo.md            One-page memo to Nana
data_findings.md          Diagnosis: 9 ranked findings, reconciliation, what is not wrong, what could not be verified
decision_notes.md         31 judgement calls the brief left open, with the cost if wrong
schema_changes.md         Every change made to the existing schema, with why and how to undo it
measurement_report.md     Timings, before and after, with caveats
improvement.md            Days of stock cover and a restock list ranked by sales value
decisions/                ADR-001 to ADR-006 (one decision per file)
sql/                      All SQL, plus race_test.py exactly as shipped
evidence/                 Output of a full build and race test; clean_room_*.txt come from running the submission's own
                          files against an empty database; naive_comparison/ holds a deliberately naive order function
                          and its failing test runs; rollup_comparison/ holds the rollup before/after test;
                          atomicity_test/ holds the rolled-back order test;
                          final_rerun/   holds the re-run of the final build on the real data
requirements.txt          The one Python dependency for race_test.py
.gitignore                Keeps data files and credentials out of the repository
```

## Results at a glance

| What Nana asked for | Result |
|---|---|
| No overselling | Two buyers for the last unit: exactly one wins (25 of 25 rounds, passed on every run). 400 buyers for 50 units: exactly 50 sold, 350 refused, 0 errors, about 2 to 4 seconds. `race_test.py` passes unmodified. A naive version without the lock failed every run (400 sold for 50 units, stock −350) |
| Fast Monday report | All customers, with total, order count, 12-month spend, running total and top 100: about 90 to 150 ms, down from an estimated 28 to 37 minutes (extrapolated from a sample). Totals match the order reconciliation exactly |
| Low stock through the category tree | Whole tree (4 levels, 91 categories) in about 5 to 10 ms, with no fixed depth and a guard against the loop in the data |
| A trail of every stock movement | Sales, restocks and physical counts are all logged; a running-balance view lets an auditor walk one product's history |

Key findings: 144 products whose stock count disagrees with the movement trail (14 below zero), 15 spellings for 5 order statuses (a naive filter loses 80% of completed orders), a loop in the category tree, and order totals that disagree with their lines on 2,398 orders. Full list and costing in `data_findings.md`.

Amounts are in the currency of the order totals; the data does not name one.

### Two worked examples

**One customer's year (the running total Adwoa used to track by hand).** Customer 134846, the busiest, from `mv_customer_monthly`; the running total on the last row equals the customer's 12-month spend, and the check that this holds for all 38,581 customers found 0 mismatches.

| Month | Spend | Running total |
|---|---|---|
| 2025-09 | 0 | 0 |
| 2025-10 | 0 | 0 |
| 2025-11 | 0 | 0 |
| 2025-12 | 2,023.44 | 2,023.44 |
| 2026-01 | 0 | 2,023.44 |
| 2026-02 | 0 | 2,023.44 |
| 2026-03 | 0 | 2,023.44 |
| 2026-04 | 3,938.65 | 5,962.09 |
| 2026-05 | 0 | 5,962.09 |
| 2026-06 | 4,452.08 | 10,414.17 |
| 2026-07 | 57.51 | 10,471.68 |
| 2026-08 | 966.18 | 11,437.86 |

**One product's trail after a physical count.** Product 7667 had 220 in stock but a trail adding up to 276 (a gap of −56). A count of 200 was recorded through `correct_stock` (the test was rolled back afterwards):

| Reason | Change | Running balance | Note |
|---|---|---|---|
| sale | −2 | 277 | |
| sale | −1 | 276 | |
| correction | −76 | 200 | physical count 200; stock was 220, trail was 276, gap was −56 |

The correction is the count minus what the trail already held, so the trail and the stock agree again and the old gap is written into the note.

## Tested with

| Component | Version |
|---|---|
| PostgreSQL | 18.7 (Docker image `postgres:18.7`) |
| Docker | 29.9.2 |
| Python | 3.15.2 |
| psycopg2-binary | 2.9.13 (see `requirements.txt`) |
| Operating system | Windows with PowerShell 5.1 (bash equivalents below) |

## How to run it

You need Docker and Python 3.

1. Put the bundle's `data` folder (the CSV files) inside `sql/`, next to `schema.sql` and `load.sql`. The CSVs are not stored in this repository.
2. Choose a password for the local test container (it is not stored anywhere in the repository), then start PostgreSQL 18 with a raised connection limit, from inside `sql/`.

   PowerShell:
   ```powershell
   $env:KK_PASSWORD = "choose-a-local-test-password"
   docker run -d --name kloudkart -e POSTGRES_PASSWORD=$env:KK_PASSWORD -p 127.0.0.1:5432:5432 -v "${PWD}:/lab" postgres:18.7 -c max_connections=500
   ```
   bash:
   ```bash
   export KK_PASSWORD="choose-a-local-test-password"
   docker run -d --name kloudkart -e POSTGRES_PASSWORD="$KK_PASSWORD" -p 127.0.0.1:5432:5432 -v "$PWD:/lab" postgres:18.7 -c max_connections=500
   ```
3. Load the data, then run the whole build (about a minute; it includes the slow "before" report on a sample). These commands are the same in PowerShell and bash:
   ```
   docker exec -w /lab -i kloudkart psql -U postgres -v ON_ERROR_STOP=1 -f schema.sql
   docker exec -w /lab -i kloudkart psql -U postgres -v ON_ERROR_STOP=1 -f load.sql
   docker exec -w /lab -i kloudkart psql -U postgres -f run_all.sql
   ```
4. Run the concurrency test, unmodified, from `sql/`.

   PowerShell:
   ```powershell
   pip install -r ../requirements.txt
   $env:DATABASE_URL = "postgresql://postgres:$($env:KK_PASSWORD)@127.0.0.1:5432/postgres"
   python race_test.py
   ```
   bash:
   ```bash
   pip install -r ../requirements.txt
   export DATABASE_URL="postgresql://postgres:${KK_PASSWORD}@127.0.0.1:5432/postgres"
   python race_test.py
   ```

Expected result: `run_all.sql` finishes with "DONE" and no `ERROR` line (on a fresh load and on any later re-run), and `race_test.py` ends with "PASSED". The container port is bound to `127.0.0.1` only, so the test database is not reachable from the network. The saved copies are in `evidence/clean_room_run_all.txt` and `evidence/clean_room_race_test.txt`.

## Script map (run order)

`run_all.sql` runs these in order. There is no `06_` file: stage 6 was the performance work, which lives in `before_report.sql` and `after_report.sql`.

| Stage | Script | What it does | Changes data or schema? |
|---|---|---|---|
| Setup | `schema.sql`, `load.sql` | Shipped with the bundle: create the six tables and load the CSVs | Creates tables |
| 1 Diagnosis | `integrity_checks.sql`, `contract_checks.sql`, `costing_queries.sql`, `gap_queries.sql`, `waterfall.sql` | 24 integrity checks, 10 null/range contract checks, costing of each fault, the stock-gap analysis, the order reconciliation | No (read-only) |
| 2 Fixes | `02_fixes.sql` | Clean status column, quarantine tables, rules for new rows, stock reconciliation view | Yes (additive) |
| 3 Overselling | `03_place_order.sql` | Number sequences, non-negative stock rule, `place_order` | Yes (additive) |
| 4 Report | `before_report.sql`, `after_report.sql`, `04_monday_report.sql` | Slow "before" on a sample, one-pass "after", then the stored report, top 100 and running totals | Yes: adds the lookup shortcut and stored reports |
| 5 Rollup | `05_category_rollup.sql` | Recursive category walk, low-stock rollup, loop report | Yes (views) |
| 7 Audit trail | `07_audit_trail.sql` | `restock_product`, `correct_stock`, `stock_trail` view; its tests are rolled back | Yes (additive) |
| Improvement | `08_improvement.sql`, `08b_improvement_value.sql` | Days of stock cover, restock list ranked by sales value | Yes (views) |
| Permissions | `09_permissions.sql` | Application role that can read everything but change stock only through the routines | Yes (role and grants) |
| Not in the build | `verify_claims.sql`, `costing_money.sql` | Re-check the figures quoted in `data_findings.md`, and put a rough money value on the findings that had only a count | No (read-only) |

Two comparison scripts sit with their evidence instead of in `sql/`, because they are not part of the solution: `evidence/naive_comparison/naive_place_order.sql` (a deliberately naive order function) and `evidence/rollup_comparison/rollup_before_after.sql`.

## Keeping the report fresh

The stored reports are only as fresh as their last refresh. One call refreshes both, in the right order, without blocking readers:

```sql
SELECT * FROM refresh_reports();
```

Run it before each Monday reading: from the application's job runner, from Windows Task Scheduler or cron with `psql -c "SELECT * FROM refresh_reports();"`, or with the pg_cron extension where it is installed.

## Connecting the application

`09_permissions.sql` creates the role `kloudkart_app`. Give the application its own login inside that role (`CREATE ROLE shop_app LOGIN PASSWORD '...' IN ROLE kloudkart_app;`, with the password chosen at deployment and never stored here). That login can read every table and report, but it cannot edit stock, orders or the trail directly. It can only call `place_order`, `restock_product`, `correct_stock` and `refresh_reports`. `race_test.py` connects as the database owner, so it is unaffected.

## Data and privacy

- The CSVs hold customer names, emails and phone numbers (lab data). They are not in this repository, and `.gitignore` excludes them.
- No credentials are stored here. The test container's password comes from an environment variable you set.
- The `top_100_customers` view shows names and emails for the top 100 customers, because Adwoa needs to know who they are. Drop those two columns from the view if the report is shared more widely. The saved build logs in `evidence/` show the same top-10 table (check C5) with names and emails masked; they were masked after the run, and no figure was changed.
- Bad rows are copied to `quarantine_*` tables, never deleted (ADR-005). The quarantine tables are a snapshot of the load; later faults are caught by the rules and counted by `integrity_checks.sql`.

## Things to know

- The overselling guarantee holds only if every sale goes through `place_order`. For the application this is now enforced: its role cannot edit stock directly (`09_permissions.sql`). The database owner still can, so manual edits should not be made as the owner.
- Stock counts are never overwritten; the 144 mismatched products are listed for a physical count (ADR-005).
- The 12-month report window ends on 31 August 2026, the last day of real data, and is a setting (ADR-006). The diagnosis and benchmark scripts use the same dates as fixed values, so their results stay reproducible.
- The "before" report time is extrapolated from 200 and 400 customers, not run in full.
- The flash-sale test is a simulation on one laptop, not a real sale.

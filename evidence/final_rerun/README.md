# Re-run of the final build on the real extract (27 Nov 2026)

The fixed build, run against the bundle's six CSVs (`M03_Resources`, row counts 94 / 4,023 / 40,420 / 159,384 / 336,559 / 282,352) on **PostgreSQL 16.15, Linux, C collation**: a different server and OS from the original evidence (PostgreSQL 18.7 on Windows). Timings here are not comparable with `measurement_report.md` and are not used anywhere.

| File | What it shows |
|---|---|
| `run_all.txt` | Full build of the fixed code: 0 errors, all 10 contract checks return 0. Customer names and emails are masked |
| `old_vs_fixed_build.diff` | Old build against fixed build on the same data, timings and plan costs stripped. The only differences are the environment stamp, the new contract checks, the new schema rules, the refresh function's output, the permission checks, the corrected A2 comment, extra notices, plan `Heap Fetches` counters, and the row order of a few lists that now sort the same way on every server. **No data result changed** |
| `race_test.txt` | `race_test.py`, unmodified, against the fixed build: PASSED |
| `verify_claims_results.txt` | First saved output of `verify_claims.sql`. Every figure matches `data_findings.md` |
| `costing_money_results.txt` | Byte-identical to `../costing_money_results.txt` |

The original build (`../clean_room_run_all.txt`) also reproduces exactly. The one visible difference, the row order of the gap buckets in I1, comes from the collation; the numbers are the same.

# Re-run of the final build on the real extract (27 Nov 2026)

The final build, run against the bundle's six CSVs (`M03_Resources`, row counts 94 / 4,023 / 40,420 / 159,384 / 336,559 / 282,352) on **PostgreSQL 16.15, Linux, C collation**: a different server and OS from the main evidence (PostgreSQL 18.7 on Windows). Timings here are not comparable with `measurement_report.md` and are not used anywhere (see the top-level README, "Evidence: two separate sets").

| File | What it shows |
|---|---|
| `run_all.txt` | Full build of the final code (`run_all.sql`, default build): 0 errors. The 10 null and range contract checks return 0; the 2 duplicate checks return the counts reported in `data_findings.md` (533 and 616). Customer names and emails are masked |
| `old_vs_fixed_build.diff` | Old build against final build (run with `-v benchmarks=1`) on the same data, timings and plan costs stripped. The differences are the renamed scripts, the environment stamp, the new contract checks, the new schema rules, the refresh function's output, the permission checks, the masked top-10 table, the extra columns in the contract checks, the corrected A2 comment, extra notices, plan `Heap Fetches` counters, and the row order of a few lists that now sort the same way on every server. **No data result changed** |
| `race_test.txt` | `race_test.py`, unmodified, against the final build: PASSED |
| `verify_claims_results.txt` | Output of `10_verify_claims.sql`. Every figure matches `data_findings.md` |
| `costing_money_results.txt` | Output of `10_costing_money.sql`. Same values as `../costing_money_results.txt`; M4 also reports, in two extra columns, the impossible lines left out of its value (0 here) |

The original build (`../clean_room_run_all.txt`) also reproduces exactly. The one visible difference, the row order of the gap buckets in I1, comes from the collation; the numbers are the same.

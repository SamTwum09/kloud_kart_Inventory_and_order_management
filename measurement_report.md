# Performance report

## Target

- **Monday customer-spending report:** all customers, in seconds on an ordinary laptop (brief). Baseline: about 40 minutes, sometimes unfinished.
- **Low-stock rollup through the category tree:** in a couple of seconds (brief).
- **Flash sale:** about 400 orders in ten seconds on one product, exactly one winner per unit, no errors (brief and `race_test.py`).

## Method

- **Hardware / container spec:** Windows laptop, PostgreSQL 18.7 in a Docker container, default settings except `max_connections = 500`. Hardware: Intel Core i7-10510U (4 cores / 8 threads), 32 GB RAM, with Docker allowed 8 CPUs and 15.5 GB.
- **What was timed, from which event to which event:** The report and rollup are timed from sending the query to the last row returned (psql `\timing`). The flash-sale test is the wall-clock time `race_test.py` prints for 400 simultaneous buyers.
- **Runs, warm or cold, and which figure is reported:** Report: two runs per case (the first right after loading, the second warm); the "before" report was run on a sample of 200 and 400 customers on two separate occasions and scaled up (extrapolated, not run in full). The warm figure is reported. Flash sale: 4 runs before the lookup shortcut was added and 7 after (the last two on a separate, freshly started container); the median is reported. The same test was also run 3 times against a deliberately naive order function (no lock) for comparison.
- **How to reproduce:** From a fresh load, run `psql -v benchmarks=1 -f run_all.sql`: the flag adds stage 6 (`06_before_report.sql` and `06_after_report.sql`) to the build, which leaves it out by default because the slow "before" report takes about 30 seconds. Then run `python race_test.py` for the flash-sale figures. The rollup comparison is `rollup_before_after.sql` (output in `evidence/rollup_comparison/`).

## Results

| Scenario | Runs | Median | p95 | Worst | Target met? |
|---|---|---|---|---|---|
| Whole report, one pass, no new shortcut | 4 | 153 ms | n/a (4 runs) | 161 ms | Yes |
| Whole report, one pass, with shortcut | 4 | 87 ms | n/a | 112 ms | Yes |
| Stored report refresh (both tables, non-blocking) | 2 | 4.6 s | n/a | 4.9 s | Yes |
| Read the top 100 / one customer's year from the stored report | 4 | 0.4 ms | n/a | 0.5 ms | Yes |
| Low-stock rollup, whole tree (91 categories) | 2 | 5.4 ms | n/a | 6.3 ms | Yes |
| Low-stock rollup, delivered build (one walk, then a join), two comparison runs | 6 | 5.5 ms | n/a | 10.7 ms | Yes |
| Low-stock rollup, brute force (a separate walk for every category) | 4 | 35.9 ms | n/a | 67.2 ms | Yes, same answer, about 6 times slower |
| Low-stock rollup, textbook walk with no loop guard | 1 | did not finish | n/a | stopped at 3 s | No |
| Look up one customer's totals, no shortcut | 2 | 19.6 ms | n/a | 24.7 ms | n/a |
| Look up one customer's totals, with shortcut | 2 | 0.06 ms | n/a | 0.06 ms | n/a |
| Flash sale, 400 buyers for 50 units, before the shortcut | 4 | 2.02 s | n/a | 2.15 s | Yes (50 sold, 350 refused, 0 errors) |
| Flash sale, 400 buyers for 50 units, after the shortcut | 7 | 2.60 s | n/a | 3.01 s | Yes (50 sold, 350 refused, 0 errors) |
| Two buyers, one unit (25 rounds) | 9 | 25/25 each run | n/a | n/a | Yes |
| Naive build (no lock), 400 buyers for 50 units | 3 | 3.22 s | n/a | 3.38 s | No: 400 sold, stock −350, no errors |
| Naive build (no lock), two buyers, one unit | 3 | 0/25 correct each run | n/a | n/a | No: both buyers got the unit every round |

## Before / after

| Query / stage | Before | After | Change |
|---|---|---|---|
| Whole spending report (3 figures) | about 28 to 37 minutes (extrapolated from 8.7 s / 10.9 s per 200 customers and 16.7 s / 21.7 s per 400) | 153 ms with the rewrite alone; 87 ms with the shortcut | about 11,000 to 14,000 times faster (rewrite only) |
| One customer's lookup | 14.4 ms and 24.7 ms (full scan of the orders table) | 0.064 ms and 0.053 ms | about 225 to 465 times faster |
| Reading the top 100 | not available (recomputed each time) | 0.4 ms from the stored report | n/a |
| Low-stock rollup | 27 to 67 ms, median 35.9 ms (a separate walk for every category) | 3.5 to 10.7 ms, median 5.5 ms (one walk, then a join) | about 6 times faster by median; both within budget |
| Flash sale wall clock | 1.96 to 2.15 s (median 2.02 s) | 2.18 to 3.01 s (median 2.60 s) | about 30% slower by median; correctness unchanged |

## Caveats

- **The "before" is extrapolated.** I timed 200 and 400 customers and scaled to 40,420, assuming straight-line growth, which the two sample sizes support (twice the customers took about twice as long). Adwoa's real report has more figures than my three, so her 40 minutes is consistent with this but I did not reproduce it.
- **One laptop, one run at a time.** The flash-sale test is simulated on the same machine as the database; a real flash sale comes from many network clients. One of the slower runs came right after a large build and may reflect background work, not the code.
- **The shortcut's cost on writes is not cleanly measured.** The flash-sale times rose from 1.96 to 2.15 s before it was added to 2.18 to 3.01 s after, and every later run was slower than every earlier one, so I treat a write cost of roughly 20 to 30% in this test as likely real. Runs were not randomised and several were on freshly started containers, so some of the gap may be noise.
- **I predicted the shortcut would barely help the whole report; it about halved it.** The rewrite did the real work.
- **Stored results are as old as their last refresh.**
- **The rollup comparison is on a small tree** (94 categories). Both working builds are fast at this size, so the speed gain is real but small in absolute terms. The larger cost of the naive builds is wrong or missing answers: the walk with no loop guard never finishes, a walk from the top-level categories alone misses 18 of the 1,949 low-stock products, and joins written for three levels would miss the 906 products (454 low on stock) that sit four levels deep.
- **The naive build is a deliberate simplification** (read, check, update, no lock). It fails every run because the test starts both buyers at the same moment; real traffic would hit the gap less often, which is why Nana saw it twice in a month, but a flash sale would hit it constantly.
- **Re-run on the final build (27 Nov 2026).** After the final review changes, two runs of the 400-buyer test on this laptop took 4.27 s and 4.02 s, still correct every time (50 sold, 350 refused, 0 errors) and inside the 10-second target. On a separate server, the final code ran no slower than the version before the final review changes (1.66 s and 1.69 s), so the extra time is most likely this laptop's state on the day, not the code. The figures above are the original measured runs.
- **Timings from different sessions vary by 10 to 25%** (the same slow report took 8.7 s then 10.9 s for 200 customers).

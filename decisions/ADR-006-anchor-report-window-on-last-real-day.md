# ADR-006: Anchor the trailing 12 months on 31 August 2026, the last day of real data, as a setting

- **Status:** Accepted
- **Date:** 2026-11-24
- **Decision owner:** Samuel Twum

## Context

The brief asks for monthly spend for the trailing 12 months. Today is 24 November 2026, but orders run continuously only to 31 August 2026. After that there are 24 orders dated between 6 September 2026 and 20 August 2027 (16 of them later than today), and nothing in between: 6 September has one order, then nothing until the stray dates. The brief says about 4,000 orders a day, but August 2026 averaged 1,173 a day with a peak of 2,274.

## Decision

The window ends on a date held in one setting (`report_settings.as_of_date`), currently 31 August 2026, and runs back 12 calendar months to 1 September 2025. The 24 later orders are excluded and listed in a quarantine table. The low-stock and days-of-cover figures use the same date.

## Alternatives considered

### Alternative A: Anchor on today's date

- **How it would work:** Trailing 12 months ends on the day the report runs.
- **Why it is attractive:** It is what "trailing" normally means.
- **Why rejected:** The last three months (September to November) would be empty, so every customer's 12-month spend would be understated and the window would silently cut the busiest part of the real data.

### Alternative B: Anchor on the latest order date in the table

- **How it would work:** Use the maximum `order_date`.
- **Why it is attractive:** No hard-coded date.
- **Why rejected:** The maximum is 20 August 2027, a stray value. It would anchor the window a year in the future.

### Alternative C: Anchor on the latest date before the gap, found automatically

- **How it would work:** Detect the last continuous day by rule.
- **Why it is attractive:** Self-adjusting.
- **Why rejected:** It adds logic that guesses; with one clear cut-off in this data, a visible setting is simpler and cannot silently pick the wrong date.

## Consequences

- **What this buys:** Every figure uses the same, visible window; moving it is a one-line change followed by a refresh. The reconciliation shows the 19 counted-status orders removed by the date rule.
- **What this costs:** Someone must move the date when new data arrives, or the report will not advance.
- **What it costs the client if I am wrong:** If the data was cut on 31 August by accident and the live system holds orders after it, the report is three months stale. I could not check this; it needs a look at the live system for 1 September to 24 November.
- **What would make me revisit this:** Fresh data past 31 August, or an answer on whether the business paused or the extract was cut.

## What this survives

- Re-running the report at any time: the figures do not drift with the clock.
- It does not survive: new data arriving without the date being moved.

# ADR-005: Fix faults by adding rules and quarantining bad rows, never by deleting or overwriting

- **Status:** Accepted
- **Date:** 2026-11-24
- **Decision owner:** Samuel Twum

## Context

The data holds orphans (210 orders for customers that do not exist, 692 order lines for missing orders, 120 stock movements for missing products), 306 impossible order lines, 24 orders dated after the data stops, 15 spellings of 5 order statuses, 535 probable duplicate customers, and 144 products whose stock count disagrees with the stock trail (14 below zero). The brief says schema changes are fine if documented, and that not everything that looks wrong is wrong. Nana's team lives with whatever I leave.

## Decision

New rules (foreign keys, non-negative stock, sane quantity, positive price) are added as `NOT VALID`, so they protect every new row while existing bad rows stay visible. Bad rows are copied to `quarantine_*` tables and excluded from reports with the counts shown. The status is cleaned by a computed `status_clean` column; the original is kept. Duplicate customers are flagged, not merged. Stock counts are not overwritten; a `stock_reconciliation` view lists the 144 products for a physical count.

## Alternatives considered

### Alternative A: Delete the bad rows

- **How it would work:** Remove orphans, impossible lines and future-dated orders.
- **Why it is attractive:** A clean database, and every rule can be enforced at once.
- **Why rejected:** Deleting destroys evidence. Some of these rows may be real sales whose customer record was lost, and nobody can ask. The quarantine tables are kept so a later decision can restore or fix them.

### Alternative B: Overwrite stock with the movement trail

- **How it would work:** Set every product's stock to the sum of its movements.
- **Why it is attractive:** One statement, and the gap disappears.
- **Why rejected:** The data cannot say which side is right. Of the 144 gaps, 40 carry a note "recount, not applied" (0 of the 3,879 matching products do), so for those the count may be the truth and the trail the stale side. Overwriting would erase the one clue.

### Alternative C: Merge duplicate customers by email

- **How it would work:** Treat accounts with the same email (ignoring capitals) as one person.
- **Why it is attractive:** Fixes the customer count (38,581 accounts against 38,095 distinct emails) and spend totals.
- **Why rejected:** Same email with a different phone could be two people sharing an address. Merging changes only one place in the top 100, so the benefit is small against the risk of joining two real customers.

### Alternative D: Enforce every rule immediately (validated constraints)

- **How it would work:** Add the foreign keys and checks without `NOT VALID`.
- **Why it is attractive:** Full guarantee.
- **Why rejected:** It would fail at once because of the existing bad rows, so I would have to delete or edit them first (see A).

## Consequences

- **What this buys:** Verified: clean status counts of 12,697 / 111,351 / 16,009 / 6,479 / 12,848; quarantine tables of 210 / 692 / 120 / 306 / 24 rows; the reconciliation view listing 144 products with a net gap of −2,375; the order-placement test still passing after every change.
- **What this costs:** Existing bad rows still sit in the main tables, and the rules say nothing about them until someone resolves them. Reports must exclude them on purpose, and every report states the counts it excluded.
- **What it costs the client if I am wrong:** If some quarantined orders are genuine sales, customer spend is understated by up to the quarantined value (0.67M for the 210 orders without customers, of which 0.43M would be counted). If the physical count shows the trail was wrong, nothing has been damaged.
- **What would make me revisit this:** A physical count of a sample of the 144, an answer on whose the orphan orders are, or a decision to merge duplicates.

## What this survives

- A repeat of the same data entering through the checkout: new rows with missing customers, impossible quantities or negative stock are refused.
- Rebuilding from a fresh load: the whole build runs top to bottom with no errors.
- It does not survive: anyone with full database rights editing stock by hand (the application's role cannot), which bypasses the logged routines (only the non-negative rule would catch it).

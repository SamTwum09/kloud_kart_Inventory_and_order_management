# Data findings — Kloud Kart Ltd.

## Summary

I loaded Kloud Kart's extract into a clean PostgreSQL 18 database (94 categories, 4,023 products, 40,420 customers, 159,384 orders, 336,559 order lines, 282,352 stock movements) and ran 24 integrity checks (`01_integrity_checks.sql`), then costed each fault against the figures Nana reads: the Monday spending report, the low-stock rollup, and the stock counts he no longer trusts.

Nine faults are worth acting on. In order of danger:

1. **Stock counts do not match the stock movement trail** for 144 products (2,553 units out in total), and 14 products are below zero. The below-zero products are the overselling Nana already knows about, and the trail recorded them faithfully.
2. **Order status has 15 spellings for 5 real states.** A filter written the obvious way loses 80% of completed orders (22,091 found, 111,351 real).
3. **The category tree contains a loop** (two categories are each other's parent). A rollup that walks the tree never ends unless it is guarded.
4. **Order totals disagree with their own order lines** on 2,398 orders, and some lines carry impossible quantities or zero/missing prices.
5. **535 customers are probably duplicates**, splitting 4,240 orders (12.9M) across two accounts.
6. **210 orders belong to customers who do not exist** (0.67M).
7. **692 order lines belong to orders that do not exist.**
8. **24 orders are dated after the data stops** (31 Aug 2026), and the data holds about 1,173 orders a day, not the 4,000 in the brief.
9. **120 stock movements belong to products that do not exist.**

Money at risk is modest compared with total sales (487M), but the faults that touch stock counts (1) and the report's filter (2) can each change a decision Nana makes. Several things that look wrong are not wrong; they are listed separately so nobody "fixes" them.

All counts below were produced by queries in this repository and can be re-run with `01_integrity_checks.sql`, `01_costing_queries.sql`, `01_gap_queries.sql` and `01_waterfall.sql`.

**How the findings are ranked and written.** Ranked by what each fault does to a number Nana uses, with the stock fault first because the first flash sales are coming and an oversell there cannot be undone. Each finding says what I did about today's data and what stops it happening again. Amounts are in the currency of the order totals; the data does not name one.

**Rough cost of each problem.** One worked guess per finding, so the problems can be compared in money. Stock is valued at list price (what customers pay), which overstates what Kloud Kart paid for it. The order is by what cannot wait, not by the size of the number: the stock fault ranks first because the first flash sales are coming and an oversell cannot be undone, even though the status fault is the larger number and is cheap to fix.

| Rank | Finding | Rough cost if left | How I got it |
|---|---|---|---|
| 1 | F-01 Stock counts and the trail disagree | 3.87M of stock in question (144 products, 2,553 units). The 14 below-zero products are 27 units sold that did not exist: 20,628 in refunds at list price, about 764 a unit. A flash-sale oversell of 350 units at that price would be about 267,000 in refunds, before the apologies and reviews | `10_costing_money.sql` M1 and M2; the 350 units come from the naive-build test, priced at the average above (a worked guess) |
| 2 | F-02 Status spelled 15 ways | A report that filters on "completed" understates sales by 273.1M (66.5M found against 339.6M real, 80%) | `10_costing_money.sql` M6, `01_costing_queries.sql` B |
| 3 | F-03 Category loop | 1.70M of stock (6 products, 440 units) with no place in the tree, so it is missing from the low-stock figure | `10_costing_money.sql` M3 |
| 4 | F-04 Totals disagree with lines | 2.56M across 1,860 counted orders cannot be reconciled (5.2M across all 2,398); summing the lines instead would add about 3.07M of impossible value | `01_waterfall.sql` W2, `01_costing_queries.sql` F1 and F3 |
| 5 | F-05 Duplicate customers | 12.9M of spend split across two accounts (4,240 orders); the top 100 changes by one customer | `01_costing_queries.sql` D1 and D2 |
| 6 | F-06 Orders for missing customers | 0.67M across 210 orders (0.43M of it in counted statuses) | `01_costing_queries.sql` C, `01_waterfall.sql` W |
| 7 | F-07 Lines for missing orders | 0.83M on 692 lines, with no effect on the customer report | `10_costing_money.sql` M4 |
| 8 | F-08 Dates after the data stops | 68,040 across 24 orders; the real risk is a wrong 12-month window | `01_costing_queries.sql` G1 |
| 9 | F-09 Movements for missing products | No money effect (120 units in 120 movements); an auditor would find rows with nothing to attach to | `10_costing_money.sql` M5 |

## Reconciliation

How the 159,384 loaded orders become the orders the Monday report should count. Rule used (decision, see ADR on what counts as spend): completed and shipped orders count; cancelled, refunded and pending do not.

| Stage | Rows | Delta | Reason |
|---|---|---|---|
| 1. All orders loaded | 159,384 | — | Matches the source file (159,385 lines less header) |
| 2. Keep completed and shipped | 124,199 | −35,185 | Cancelled 12,697 + refunded 6,479 + pending 16,009 |
| 3. Keep orders whose customer exists | 124,044 | −155 | Customer ids that are not in the customer table |
| 4. Keep orders dated up to 2026-08-31 | 124,025 | −19 | Dates after the data stops |

Value follows the same path: 487,063,960 → 380,566,271 → 380,138,602 → 380,090,163.

Of the 124,025 orders that survive, 1,860 (1.5%) have a stored total that disagrees with their order lines (gross difference 2.56M, about 0.7% of 380.1M; see F-04). Customers who would appear on the report: 38,581 account rows, 38,095 distinct email addresses (see F-05).

## Findings, ranked by risk

Ranked by what each fault does to a number Nana uses, not by row count.

### F-01: Stock counts disagree with the stock trail; products below zero — Severity: High

- **What it is:** `products.stock_quantity` is meant to equal the sum of every movement in `inventory_log`. For 144 of 4,023 products it does not. 14 products have negative stock. Nothing in the schema prevents either (no `CHECK (stock_quantity >= 0)`, and stock is a stored number that any writer can change without leaving a trail).
- **How I detected it:** Compared `stock_quantity` with `sum(change_qty)` per product (`01_integrity_checks.sql`, `01_gap_queries.sql`). Tested whether duplicate or late-dated trail rows explained the gap (they do not; see "Looked wrong, is not wrong").
- **Scale:** 144 products mismatched. Net −2,375 units, gross 2,553 units. By size: 64 products short by 1–20 units (−307), 31 short by 21–40 (−930), 27 short by 41–56 (−1,227), and 22 over by a total of 89. 14 products sit below zero (−1 to −4 units). For 13 of the 14 the trail adds up exactly to the negative number, meaning the trail recorded the oversell.
- **Effect on the client's number:** The stock figure Nana sees is wrong for 3.6% of products, mostly too low (he thinks he has less than the trail says). The below-zero products are the overselling he reported: customers paid for units that were not there. The low-stock rollup would also list these products incorrectly.
- **What I did about it:** **Today:** I did not overwrite any stock figure, because the data cannot tell which side is right. `stock_reconciliation` lists the 144 products for a physical count (verified: 144 listed, net −2,375). 40 of them carry the note "recount, not applied" (0 of the 3,879 matching products do), so at least that part is a count that was written down and never applied. 60 gaps equal the size of one restock and 31 equal the size of one sale, consistent with a missed restock or a double-counted sale, but a fit, not proof. **Going forward:** a non-negative stock rule applies to every new write (the 14 existing negatives are left in place and listed), every sale goes through `place_order`, and every restock or physical count through `restock_product` / `correct_stock`, each writing a stock-trail row. A test count on product 7667 removed it from the list and wrote the old stock, trail and gap into the trail note; the test was rolled back.
- **Residual risk:** Cause of the other 104 gaps is unknown. Until a sample is physically counted, nobody can say whether the stock figure or the trail is correct for those products.

### F-02: Order status has 15 spellings for 5 states — Severity: High

- **What it is:** `orders.status` is free text. Spellings differ by capitals, by "canceled"/"cancelled", by "complete"/"completed", and one has a leading space. Cleaned, there are 5 states: completed, shipped, pending, refunded, cancelled. A `CHECK` or lookup table would have prevented it.
- **How I detected it:** `count(DISTINCT status)` returned 15; after lower-casing, trimming and merging the two spelling pairs, 5.
- **Scale:** Every order is affected. Completed alone appears as 5 spellings.
- **Effect on the client's number:** Filtering `status = 'completed'` finds 22,091 orders (66.5M). The true completed count is 111,351 orders (339.6M). The Monday report would understate completed revenue by 80% — and it would be wrong in a way that looks plausible. The same applies to excluding cancelled orders: 12,697 orders (38.2M) split across 5 spellings, so a naive exclusion leaves most of them in.
- **What I did about it:** **Today:** a computed `status_clean` column maps all 15 spellings to the 5 states (the original `status` is kept) and every report reads it (verified: 12,697 cancelled / 111,351 completed / 16,009 pending / 6,479 refunded / 12,848 shipped). **Going forward:** a `CHECK` limits `status_clean` to the five values, so a new unknown state is refused.
- **Residual risk:** Low once the constraint exists. The business decision on which statuses count as spend is a separate assumption (see ADR).

### F-03: Category tree contains a loop and a missing parent — Severity: High (for the rollup)

- **What it is:** `categories.parent_id` has no foreign key and nothing forbids a loop. Category 9001 (Seasonal Promotions) has parent 9002 and 9002 (Promotions) has parent 9001, so neither is reachable from a top-level category. Category 9003 (Clearance) points at parent 8999, which does not exist.
- **How I detected it:** A guarded recursive walk from every category looking for one that returns to itself (2 found); an anti-join for parents that do not exist (1 found).
- **Scale:** 2 categories in the loop, 1 with a missing parent. Category 9001 holds 6 products (440 units of stock); 9002 and 9003 hold none. Categories 9004/9005 (Flash Sale Items, Back to School) are a valid separate branch with no products.
- **Effect on the client's number:** A rollup written the usual way never finishes on the loop. A rollup that avoids the loop by starting at top-level categories silently leaves out those 6 products, so the low-stock figure for them appears nowhere.
- **What I did about it:** **Today:** `category_problems` lists categories 9001, 9002 and 9003, with the 6 products in 9001 (3 low on stock). I did not guess which category is the real parent. Verified: top-level roll-ups (1,931) + broken branch (3) + uncategorised (15) = 1,949 low-stock products, nothing counted twice. **Going forward:** the rollup (`category_closure`, `low_stock_by_category`) walks the tree with no fixed depth and loop detection, so a new loop or a deeper level is reported, not hidden.
- **Residual risk:** Until someone repairs the two links, the 6 products have no place in the tree.

### F-04: Order totals disagree with their order lines; impossible line values — Severity: Medium

- **What it is:** `orders.total_amount` is written by the application at checkout, and nothing checks it against the order lines. Separately, order lines accept impossible values.
- **How I detected it:** Compared `total_amount` with `sum(quantity × unit_price)` per order; counted lines with quantity of 999 or more, and with null or zero price.
- **Scale:** 2,398 orders disagree by more than 0.01 (about 5.2M gross, around 1% of all order value). 274 of those contain an obviously bad line; 2,124 do not. Bad lines: 6 with quantity 999 or 9,999, 148 with no price, 152 with price zero. 28 orders have no usable line total at all. In the 6 absurd-quantity orders the stored total looks sensible while the lines add up to about 3.07M of impossible value.
- **Effect on the client's number:** If the report summed order lines it would be wrong in two directions (inflated by absurd quantities, lowered by zero prices). If it uses the stored total, it is internally sensible but 1,860 of the 124,025 counted orders (2.56M, 0.7%) cannot be reconciled to their lines.
- **What I did about it:** **Today:** the report uses `total_amount` (what the customer was charged), not the line sum, and the 306 bad lines are copied to `quarantine_bad_lines`, not deleted. **Going forward:** a quantity limit of 1 to 99 and a positive-price rule apply to new order lines (existing rows untouched).
- **Residual risk:** I cannot tell whether the stored total or the lines are right for the 2,124 orders with no obvious bad line. See "Could not verify".

### F-05: Duplicate customers — Severity: Medium

- **What it is:** `customers.email` is not unique. 533 email addresses (compared ignoring capitals and spaces) are used on more than one customer row, 1,068 rows in total; 535 rows are extras. 128 of the groups differ only in capitals, and in all 533 groups the phone number differs between the rows. 1,314 emails also carry stray spaces at the start or end: matching emails exactly finds only 299 of the 533 groups, trimming spaces finds 406, and trimming and ignoring capitals finds all 533.
- **How I detected it:** `GROUP BY lower(btrim(email)) HAVING count(*) > 1`.
- **Scale:** 1,068 rows (2.6% of customers) carrying 4,240 orders worth 12.9M (2.6% of order value).
- **Effect on the client's number:** The Monday report would show 38,581 customers where there are about 38,095 people (486 too many, 1.3%), and spend for those people is split across two rows. Merging changes the top-100 by only one customer (1 enters, 1 leaves), so the ranking risk is smaller than first expected.
- **What I did about it:** **Today:** I did not merge. Same email with a different phone (true of all 533 groups) and often a different city could be two people sharing an address, so the report shows the raw account and a `shares_email` flag; merging is left for a reviewed decision. None of the top 100 customers shares an email with another account. **Going forward:** the flag is refreshed with every report run, so new duplicates show up; no rule yet prevents them, because adding one needs the merge decision first.
- **Residual risk:** If these are the same people, customer counts are overstated by 1.3% and some spend totals are understated.

### F-06: Orders for customers that do not exist — Severity: Medium-Low

- **What it is:** `orders.customer_id` has no foreign key. 210 orders point at 190 customer ids (all in the 999xxx range) that are not in the customer table. This is an orphan, not a missing value (no order has a null customer).
- **How I detected it:** Anti-join orders → customers.
- **Scale:** 210 orders, 0.67M (0.14% of value); 155 of them are completed or shipped.
- **Effect on the client's number:** They vanish from any report that joins to customers, so spend is short by up to 0.43M on the counted population.
- **What I did about it:** **Today:** the 210 orders are copied to `quarantine_orders_no_customer` and excluded from the customer report, with the count shown in the reconciliation. **Going forward:** a foreign key on `orders.customer_id` applies to new orders (existing orphans untouched).
- **Residual risk:** Cannot know whose they are.

### F-07: Order lines for orders that do not exist — Severity: Low

- **What it is:** `order_items.order_id` has no foreign key. 692 lines point at missing orders (968 units).
- **How I detected it:** Anti-join order_items → orders.
- **Scale:** 692 lines, about 0.2% of lines.
- **Effect on the client's number:** None on the customer report (the orders are not there). Items would be counted in any product-level sales figure that does not join to orders.
- **What I did about it:** **Today:** the 692 lines are copied to `quarantine_items_no_order` and excluded from reports. **Going forward:** a foreign key now applies to new lines.
- **Residual risk:** Low.

### F-08: Dates after the data stops; order volume lower than the brief — Severity: Low (money), but it affects the report window

- **What it is:** Orders and the stock trail run continuously to 31 Aug 2026, then 24 orders and 40 trail rows are dated between 6 Sep 2026 and Aug 2027. `order_date` has no range check and no time zone.
- **How I detected it:** Counted orders and trail rows on or after 2026-09-01; looked at daily volume around the cutoff.
- **Scale:** 24 orders (68,040 in value); 16 of them are even later than today (24 Nov 2026). August 2026 averaged 1,173 orders a day; the busiest day ever was 2,274.
- **Effect on the client's number:** A "trailing 12 months" report anchored on today's date would show the last three months as empty and cut the window wrongly. The brief's figure of about 4,000 orders a day is not what the data shows.
- **What I did about it:** **Today:** the 24 orders are copied to `quarantine_future_orders` and excluded, and the 12-month window is anchored on 31 Aug 2026 (the last day of genuine data). **Going forward:** the window is a setting (`report_settings.as_of_date`); no rule yet rejects future-dated orders.
- **Residual risk:** I cannot tell whether the extract was cut on 31 Aug or the business paused.

### F-09: Stock movements for products that do not exist — Severity: Low

- **What it is:** `inventory_log.product_id` has no foreign key. 120 sale movements point at 111 product ids (all in the 99xxx range) that are not in the product table.
- **How I detected it:** Anti-join inventory_log → products.
- **Scale:** 120 rows of 282,352.
- **Effect on the client's number:** None on stock counts of real products; an auditor walking the trail would find movements with nothing to attach to.
- **What I did about it:** **Today:** the 120 rows are copied to `quarantine_log_no_product` and excluded from the reconciliation. **Going forward:** a foreign key now applies to new movements.
- **Residual risk:** Low.

## Looked wrong, is not wrong

| Apparent problem | Why it looks wrong | Why it is actually fine |
|---|---|---|
| Negative numbers in `change_qty` | A quantity below zero looks like an error | The brief's schema records outward movement as negative; all 262,088 sale rows are negative and 18,857 restocks positive |
| 519 repeated stock movement rows (same product, quantity, reason, time) | Looks like duplicate loading | Removing them makes the stock mismatch jump from 144 to 514 products, so they are real movements that the stock figure includes |
| 40 stock movements dated after 31 Aug | Dates after the data stops | Their quantities are included in the stock figures (removing them makes 549 products mismatch); only the date is suspect |
| 37 products with no category | A missing category looks like a gap | May be deliberately uncategorised; none has a wrong category (0 point at a missing one). Left alone |
| 90 stock-take rows with a change of 0 | A movement of nothing | A recount that found no difference; harmless |
| Same product twice in one order (616 order-and-product pairs) | Looks like duplicated lines | Plausible as two separate order lines; not a fault without evidence |
| Order line price different from list price (3,964 lines) | Looks like wrong prices | Prices change over time; the order line keeps the price paid |
| 40,420 customers with only a small set of repeated names | Looks like duplicate people | Names are not identity; a shared name is not a duplicate, and I only treat same-email rows as candidates |
| City written as Accra / accra / ACCRA; phone numbers in five formats | Inconsistent text | Does not feed any figure Nana reads |
| Stray spaces around 1,153 customer names and 2,613 cities | Looks like dirty text | Does not feed any figure Nana reads; the only place it matters is matching emails, which already trims (see F-05) |
| Categories 9004 and 9005 (Flash Sale Items, Back to School) | Ids far from the rest | A valid branch with no loop and a real parent; has no products yet |

## Could not verify

- **Which total is right for the 2,124 orders where the stored total and the lines disagree.** The differences cluster at ratios of 0.75, 0.9, 1.1, 1.25 and 0.5 of the line total (1,720 of the 2,124 orders, 81%, verified by query), which looks deliberate (discounts, fees or edits), but in both directions. Only the application that wrote the total can say. I used the stored total.
- **What caused the 104 stock gaps with no explanation,** and whether stock or trail is right. Settled only by a physical count of a sample.
- **Whether the data stops on 31 Aug 2026 because the extract was cut or the business stopped.** Settled by checking the live system for 1 Sep to 24 Nov.
- **The brief's 4,000 orders a day.** The data shows 1,173 on average in August 2026 and 2,274 at the peak.
- **Whether same-email customers are the same people.** Settled by contacting a sample.
- **Whether `order_date` is local (Ghana) time or another time zone,** since it carries no zone. Matters only for orders near midnight.

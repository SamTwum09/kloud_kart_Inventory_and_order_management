# ADR-002: Make the Monday report fast by rewriting it as one pass and storing the result, not by buying a bigger server

- **Status:** Accepted
- **Date:** 2026-11-24
- **Decision owner:** Samuel Twum

## Context

Adwoa's weekly customer-spending report takes about 40 minutes and sometimes does not finish. Someone priced a bigger server. The brief wants, for every customer, total spent, order count, monthly spend for the trailing 12 months, a running per-customer total and a top-100 ranking, in seconds on an ordinary laptop. The only index on `orders` was the primary key. I measured the slow shape first (one correlated subquery per figure per customer): 200 customers took 8.7 s and 10.9 s on two separate runs, 400 customers took 16.7 s and 21.7 s, so cost grows in a straight line with the number of customers, at roughly 44 to 54 ms per customer. For all 40,420 customers that extrapolates to about 28 to 37 minutes for a three-figure version of the report (extrapolated, not run in full). The plan for 20 customers showed a full scan of all 159,381 other order rows for every customer (`Seq Scan on orders`, `loops=20`).

## Decision

The report reads the orders table once and groups by customer (one pass), the 12-month monthly figures and running totals are calculated with window functions, and both results are kept as stored tables (`mv_customer_spend`, `mv_customer_monthly`) that are refreshed on demand without blocking readers. One index on `orders (customer_id, order_date)` carrying `total_amount` and `status_clean` is added.

## Alternatives considered

### Alternative A: A bigger server

- **How it would work:** More CPU and memory, same queries.
- **Why it is attractive:** No code changes; it was already priced.
- **Why rejected:** The measured cause is wasted work, one full table scan per customer, not a shortage of hardware. A faster machine would run the same scan faster but still do it 40,420 times per figure. The rewrite made the same answer about 11,000 to 14,000 times faster on this laptop with no spend.

### Alternative B: Add the index only and keep the per-customer subqueries

- **How it would work:** Give each correlated subquery an index to find its customer's orders.
- **Why it is attractive:** Smallest change to Adwoa's existing query.
- **Why rejected:** It would help each lookup (one customer's lookup fell from 14 to 25 ms to about 0.05 ms) but still runs the report as thousands of separate small queries, and it cannot produce the running total or the ranking without more subqueries. I did not time it for the whole report, so I make no claim about how fast it would be.

### Alternative C: A plain view that runs the one-pass query each time

- **How it would work:** The same logic, no stored result.
- **Why it is attractive:** Always current, nothing to refresh, no stale data.
- **Why rejected:** The one-pass query alone takes about 90 to 160 ms, which is fine for one reader, but the monthly table with running totals took about 1 to 1.4 s to build and reading the stored copy takes under 1 ms. Storing it makes the top 100 and any customer's year instant for every reader, and a refresh takes about 4 to 5 seconds.

### Alternative D: Precompute with a scheduled job writing into ordinary tables

- **How it would work:** A nightly job fills report tables.
- **Why it is attractive:** Familiar pattern.
- **Why rejected:** It needs a scheduler and custom refresh logic; the built-in stored result does the same with one command and supports non-blocking refresh.

## Consequences

- **What this buys:** Measured: whole report from about 28 to 37 minutes (extrapolated) to about 150 ms with the rewrite alone and about 87 ms with the index; building both stored tables about 1.8 to 2 s; refreshing them about 4 to 5 s; reading the top 100 or one customer's year about 0.4 ms. The totals match the order reconciliation exactly (38,581 customers, 124,025 orders, 380,090,162.62), and every customer's running total ends at their 12-month spend (0 mismatches).
- **What this costs:** The stored report is only as fresh as its last refresh. The index uses 8.8 MB on an 11 to 12 MB table and adds a small cost to every new order; the 400-buyer flash-sale test took 1.96 to 2.15 s before the index (median 2.02 s) and 2.18 to 3.01 s after (median 2.60 s, 7 runs), and still sold exactly 50 with no errors every time. Every later run was slower than every earlier one, so I treat a write cost of roughly 20 to 30% in this test as likely real, though runs were not randomised and several were on freshly started containers. I predicted the index would barely help the whole report; it roughly halved it, so I was wrong there.
- **What it costs the client if I am wrong:** If Nana reads the report without refreshing it, he sees old numbers. The refresh must be run before Monday's reading (a scheduled refresh is the next step). If order volume grows many times over, the one-pass cost grows with it, but it would take a very large increase to reach the old 40 minutes.
- **What would make me revisit this:** Refresh time over about a minute, order volume ten times today's, or a request for same-minute figures, in which case I would refresh more often or keep a running total updated per order.

## What this survives

- Today's volume (159,384 orders, 40,420 customers): the whole report in well under a second, stored results read in under a millisecond.
- Refreshing while someone is reading: readers are not blocked.
- It does not survive: reading without refreshing when fresh figures are needed.
- **What a naive build would have cost later:** the per-customer version searched all 159,381 other order rows once for every customer and every figure (seen in the plan), so its time grows with the number of customers and with the number of orders, and each extra figure on the report adds another search per customer. It already takes an estimated 28 to 37 minutes for three figures (extrapolated), so more customers or more orders would push it further past the point where anyone waits for it, which is why Nana stopped using it.

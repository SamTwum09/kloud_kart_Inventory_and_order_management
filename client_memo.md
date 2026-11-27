# Memo to Nana

**From:** Samuel Twum
**Date:** 24 November 2026
**Subject:** Overselling fixed, Monday report now instant, and what still needs a human check

## What I found

- **Stock counts are wrong for 144 products** (about 3.9 million of goods at list price). Fourteen are below zero; for 13 the stock record agrees, so those are sales of stock you did not have. For 40, a recount was written down but never applied.
- **Order status is spelled 15 ways for 5 meanings.** Searching for "completed" the obvious way finds one order in five and understates sales by about 80% (273 million).
- **Two categories point at each other,** leaving six products with no place in the tree.
- **Triggers alone would not have stopped the overselling.** Two orders arriving together each run their own copy and neither sees the other, so both think the last unit is free. What stops it is making buyers of one product take turns, which the new order routine does, at the cost of a short queue.
- **A bigger server would not have fixed the report.** It would repeat the same wasteful search faster; I removed the repetition. The cost: the report is a stored copy, only as fresh as its last refresh.
- **Smaller:** 535 probable duplicate customers (not merged), 210 orders for customers who do not exist, 24 dated after your data stops. You average 1,173 orders a day, not 4,000.

## What I built

| What you asked for | Status | Evidence |
|---|---|---|
| No overselling | Done | Two buyers, one unit: exactly one wins, every time. 400 buyers, 50 units: exactly 50 sales, no errors, 2 to 4 seconds |
| Fast Monday report | Done | All customers, 12 months, running totals, top 100: under a second, from an estimated half an hour |
| Low stock by category | Done | Whole tree in about a hundredth of a second or less |
| Proof of every stock movement | Done | Every sale, restock and recount recorded and readable line by line |
| Extra: what to reorder first | Done | 591 products are sold out yet still selling; 50 of them hold 70% of that sales value |

## What I recommend

1. Count a sample of the 144 products by hand, starting with the 40 marked "recount, not applied".
2. Keep every sale and stock change on the new routines. The shop's own system can no longer edit stock directly; only someone with full database access could, so keep that access to a few people.
3. Reorder the sold-out products in the order on the new list.
4. Tell me which linked category is the real parent, and whether refunded and pending orders count as sales.
5. Refresh the report before each Monday reading. If you need fresher figures, or flash sales far bigger than 400 orders, tell me and I will re-test.

## What I could not stand behind

- Whether the count or the record is right for most of the 144; only a physical count settles it.
- Which order total is right for about 2,100 orders where total and items disagree; I used the amount charged.
- Whether sales really stopped on 31 August, or the file was cut.
- The flash-sale result is a simulation on one laptop, and the protection only works if every sale uses the new routine.

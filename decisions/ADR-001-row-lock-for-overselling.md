# ADR-001: Stop overselling by locking the product row inside one order-placement function

- **Status:** Accepted
- **Date:** 2026-11-24
- **Decision owner:** Samuel Twum

## Context

Last month two orders arrived at the same moment, both read a stock level of 1, and both sold it. Under PostgreSQL's default isolation (Read Committed) each transaction sees the stock as it was when its statement started, so neither can see the other's unfinished work. The data confirms the problem is live: 14 products are below zero, and for 13 of them the stock trail adds up exactly to the negative number (F-01 in `data_findings.md`). Nana was also told that "triggers" might fix it. The fix must pass `race_test.py` unmodified (two buyers for the last unit, 25 rounds; 400 buyers for 50 units; an oversell attempt; an intact trail) and must survive the coming flash sales (about 400 orders in ten seconds on one product).

## Decision

`place_order(customer, product, quantity)` is one database function that first takes a row lock on the product (`SELECT ... FOR UPDATE`), then checks stock, then decrements stock and writes the order, the order line and the stock-trail row in the same transaction. A buyer who arrives second waits, re-reads the new stock level, and is told "Out of stock" if it is gone. A `CHECK (stock_quantity >= 0)` rule sits underneath as a safety net.

## Alternatives considered

### Alternative A: A trigger alone

- **How it would work:** A trigger on the products table checks stock and refuses or corrects the change.
- **Why it is attractive:** It runs for every writer, and nobody can forget to call it. It is the answer Nana was given.
- **Why rejected:** A trigger runs inside each buyer's own transaction. Two simultaneous buyers each fire their own trigger, and neither can see the other's unfinished work, so both still believe the last unit is available. A trigger does not make buyers take turns. It is a good fit for the audit-trail row, not for this problem.

### Alternative B: A stricter isolation level (Repeatable Read or Serializable) with retries

- **How it would work:** Run the purchase at a stricter level, so PostgreSQL aborts one of two conflicting buyers, and retry the aborted one.
- **Why it is attractive:** It needs no explicit lock and also protects against anomalies I have not thought of.
- **Why rejected:** It turns the clash into an error that must be caught and retried somewhere, and the race test counts any error reaching the caller as a failure. I did not measure this variant; under 400 buyers on one row I would expect most attempts to abort and be retried, so the work done grows with the crowd. The row lock makes buyers queue instead of fail, which is cheaper and simpler to explain.

### Alternative C: One atomic UPDATE with a stock condition

- **How it would work:** `UPDATE products SET stock_quantity = stock_quantity - q WHERE product_id = p AND stock_quantity >= q`, then check whether a row changed.
- **Why it is attractive:** It is short and also safe, because the condition is evaluated again after any waiting.
- **Why rejected:** This is a close call. It would also pass the test. I chose the explicit lock because it lets the function read the price and the stock level in the same step and give the customer an exact message ("3 left, 5 requested"), and because the intent is visible to whoever maintains it.

### Alternative D: Row lock with NOWAIT or SKIP LOCKED

- **How it would work:** Do not wait for a locked row: fail fast (NOWAIT) or behave as if the row were not there (SKIP LOCKED).
- **Why it is attractive:** No waiting, no queue.
- **Why rejected:** NOWAIT would turn contention into errors the test counts as failures. SKIP LOCKED would treat a busy product as non-existent, which for stock means selling something that was never accounted for.

## Consequences

- **What this buys:** Measured on this database: the two-buyers test passed 25 of 25 rounds on each of three consecutive runs (75 of 75 rounds). In the flash-sale test, 400 simultaneous buyers for 50 units produced exactly 50 sales, 350 "out of stock" refusals and 0 errors, in 1.96 to 2.15 seconds on the three runs (2.18 to 3.01 seconds across 7 later runs, after the extra lookup shortcut described in ADR-002 was added; see `measurement_report.md`). An order placed inside a transaction and then rolled back left stock (90 before and after), orders and the trail unchanged (`evidence/atomicity_test/`).
- **What this costs:** Buyers of the same product queue behind each other, so the 400th buyer waits for the 399 in front. On this laptop that was about 2 to 3 seconds for 400. Anything added inside the locked window (for example, extra checks) is paid by every buyer in the queue, so the function does the minimum while holding the lock. The function has no timeout of its own, so a very long queue means a long wait; the application should set a limit and tell the customer to try again.
- **What it costs the client if I am wrong:** The guarantee only holds when every change to stock goes through `place_order`. For the application this is enforced: its role (`kloudkart_app`, `09_permissions.sql`) cannot update stock directly and can only call the routines. A person with full database rights running a manual stock update in a terminal still bypasses the lock (only the non-negative rule would still catch a change below zero). A flash sale heavier than tested, or a slower server, lengthens the queue; the effect is delay, not overselling.
- **What would make me revisit this:** Orders with several products (this version places one product per order, as the test requires). They would need locks taken in ascending product order to avoid two orders blocking each other forever. I would also revisit if flash-sale waits measured on the real server exceed what customers will accept, in which case I would look at splitting stock across several rows or queueing requests in the application.

## What this survives

- Two buyers, one unit: exactly one wins, every time (75 of 75 rounds in three runs).
- 400 simultaneous buyers on one product with 50 units: exactly 50 win, none oversold, no errors (simulated on one laptop, not a real flash sale).
- An order that is rolled back leaves nothing behind (stock, order and trail all return to how they were). A failure part-way through the routine is covered by the same transaction, but I did not inject one.
- It does not survive: a writer with full database rights who bypasses the function (the application's own role cannot, see `09_permissions.sql`), or multi-product orders without a locking order.
- **What a naive build would have cost (measured):** I ran the same test against a deliberately naive version that reads the stock, checks it, then updates it, with no lock. It failed all 3 runs. In the two-buyers test both buyers got the last unit in all 25 rounds (stock ended at −1 each time). In the flash-sale test all 400 buyers succeeded for 50 units, so 350 units were sold that did not exist, in 3.1 to 3.4 seconds, with no error raised, so nothing would have warned anyone. The stock simply went negative, as it has for the 14 products in Nana's data. It would have looked correct on quiet traffic and failed on the first flash sale, with about 350 refunds and apologies instead of 50 sales. Evidence is in `evidence/naive_comparison/`.

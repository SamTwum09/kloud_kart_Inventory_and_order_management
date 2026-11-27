# ADR-003: Count completed and shipped orders as spend, using the total the customer was charged

- **Status:** Accepted
- **Date:** 2026-11-24
- **Decision owner:** Samuel Twum

## Context

The brief asks for "total spent" per customer but does not say which orders count or which figure to add up. Order status has 15 spellings for 5 real states (F-02), and 2,398 orders have a stored total that disagrees with the sum of their lines (F-04). Six lines carry quantities of 999 or 9,999, 148 have no price and 152 have a price of zero. Whatever I choose changes every figure on the report. Nana is not available to ask.

## Decision

A customer's spend is the sum of `total_amount` on orders that are completed or shipped (read from the cleaned status), dated up to the last day of real data, for customers that exist. Cancelled, refunded and pending orders are excluded. The order lines are not summed.

## Alternatives considered

### Alternative A: Count every order that is not cancelled

- **How it would work:** Exclude only cancelled orders.
- **Why it is attractive:** Simple, and the one exclusion the course material says Nana confirmed.
- **Why rejected:** It would count 6,479 refunded orders (19.8M) as money earned and 16,009 pending orders (48.5M) that may never be paid. The report would be overstated by about 68M on a base of 380M.

### Alternative B: Add up the order lines (quantity times price)

- **How it would work:** Ignore the stored total and rebuild it from the lines.
- **Why it is attractive:** The lines are the detail; a total can be edited.
- **Why rejected:** The lines are the less reliable side. In the six absurd-quantity orders the stored total looks sensible while the lines add up to about 3.07M of impossible value, and 28 orders have no usable line total at all because every price is missing. Summing lines would inflate some customers and understate others.

### Alternative C: Subtract refunds from completed spend (net spend)

- **How it would work:** Count completed and shipped, then subtract refunded amounts.
- **Why it is attractive:** Closer to what the business actually kept.
- **Why rejected:** I cannot tell from the data whether a refund covers a whole order or part of one, or whether the refunded orders are separate from the completed ones. Excluding them is the cautious reading and is easy to change.

## Consequences

- **What this buys:** 124,025 orders worth 380,090,163 are counted, a reconciliation that can be re-run (159,384 loaded, minus 35,185 not completed or shipped, minus 155 for customers that do not exist, minus 19 dated after the data stops). The report reads what the customer was charged.
- **What this costs:** 1,860 of the counted orders (2.56M, about 0.7%) have a stored total that cannot be reconciled to their lines. They are counted at the stored total anyway. Pending orders do not appear until they complete.
- **What it costs the client if I am wrong:** If refunds should be netted off, spend is overstated by up to the refunded amount for customers who were refunded. If the lines are right and the totals wrong for the 2,124 unexplained orders, some customers are over- or under-stated; the differences run in both directions, so the total effect is likely smaller than the customer-level effect.
- **What would make me revisit this:** An answer from whoever owns the checkout on how totals are built (discounts, fees), or a decision by Nana that pending or refunded orders should count.

## What this survives

- Changing the rule: the statuses that count are in one place in each report query.
- Spelling variants: the report reads the cleaned status, so all 15 spellings are handled.
- It does not survive: a change in how the checkout writes totals, without someone re-checking the 1,860 unreconciled orders.

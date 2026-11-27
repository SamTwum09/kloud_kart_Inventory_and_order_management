# Improvement beyond the brief: Days of stock cover and a restock list ranked by sales value

## The problem it solves

The brief asks for low-stock visibility "at a glance". A flat rule (fewer than 10 units) flags 1,949 of 4,023 products (48%), which is too many to act on, and it ignores how fast each product sells: five units of a slow product and fifty units of a product selling forty a day look the same or the wrong way round. Nana needs to know what to reorder first and how much.

## What I built

Three views in `08_improvement.sql` and `08b_improvement_value.sql`, all reading existing data:

- `product_cover`: for every product, units sold in the 30 days to 31 August 2026, the daily rate, days of cover (stock divided by the daily rate), a status (sold out, urgent under 7 days, low under 14 days, ok) and a suggested reorder quantity that would bring cover to 30 days.
- `restock_priority_by_value`: products that are sold out, urgent or low, ordered by status and then by sales value per day (daily rate times price), so the most expensive gap comes first.
- `at_risk_by_category`: the same counts rolled up through the category tree.

All thresholds (30-day window, 7 and 14 days, 30-day target) are settings in one table. The views change no data and suggest quantities only.

## What it is worth to Nana

- **Where the money is.** 591 products (15% of the catalogue) are at zero stock while still selling. At their last-30-day pace they represent about 386,857 in sales value per day (in the currency of the order totals; the data does not name one), and the top 50 of them hold 70.3% of that. If Nana reorders only those 50 first, he addresses most of the value in one purchase round. This is an upper estimate: it assumes demand continues while the product is out of stock and that buyers do not switch to another product.
- **What it does not do, which I want to be clear about.** It does not shorten the list. The days-of-cover rule flags 1,969 products against the flat rule's 1,949, and the two rules disagree on only 152 products (66 flagged only by the flat rule, 86 only by cover). About half the catalogue would run out within two weeks at current sales speed; that is a business fact, not a defect in the rule. What the view adds is the order to act in and a quantity for each product.
- **For Adwoa.** The same list gives her a ready, ranked answer to "what should we order this week" with the sales behind it, in about 60 ms.

## What it cost

- Three views and a few settings; no new tables, no new tools, and no data changed.
- Queries run in about 50 to 100 ms; the whole list returns in about 60 ms.
- Assumptions to confirm with Nana: the 7 / 14 / 30-day thresholds are my starting guesses, the 30-day window ends on 31 August 2026 (the last day of real data), and "sales" means stock-trail sale rows, which do not cover every order line (about 262,000 sale rows against 336,559 order lines). If the trail under-records sales, true cover is shorter than shown.
- Maintenance: the window date must move when new data arrives (the same setting as the report).

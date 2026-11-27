# ADR-004: Roll stock up the category tree with a recursive walk that has no fixed depth and a loop guard

- **Status:** Accepted
- **Date:** 2026-11-24
- **Decision owner:** Samuel Twum

## Context

Nana wants low stock rolled up through the nested categories (Electronics, Phones, Phone Accessories, Cases) in a couple of seconds. The brief says not to hard-code how deep the tree goes, and marketing keeps adding subcategories. The data holds a loop: category 9001 has parent 9002 and 9002 has parent 9001, so neither can be reached from a top-level category. Category 9003 points at a parent (8999) that does not exist. Category 9001 holds 6 products (3 of them low on stock). The brief does not define "low stock".

## Decision

A recursive walk builds, once, every category paired with every ancestor and its distance (`category_closure`), using PostgreSQL's cycle detection to stop a loop instead of following it. The roll-up is then an ordinary join and count over that. The tree is shown top-down by a second recursive walk (`low_stock_by_category`). Categories that cannot be reached from a top-level category are listed in `category_problems`, and I do not guess where they belong. "Low stock" means fewer than 10 units, held as a setting.

## Alternatives considered

### Alternative A: Joins written for a fixed number of levels

- **How it would work:** Join the categories table to itself three or four times.
- **Why it is attractive:** Easy to read, fast.
- **Why rejected:** It breaks the day marketing adds a fifth level, which the brief says will happen, and it would silently drop everything below the last join.

### Alternative B: A stored path or tree-type column on each category

- **How it would work:** Keep each category's full path in a column and match by prefix.
- **Why it is attractive:** Fast lookups and no recursion at query time.
- **Why rejected:** It adds a column that someone must keep correct whenever a category moves, and it does nothing to detect the existing loop. The tree is small (94 categories), so the extra machinery buys nothing measurable.

### Alternative C: A recursive query with no loop guard

- **How it would work:** The textbook recursive walk from the top-level categories.
- **Why it is attractive:** Shortest code; it would run on this data, because it starts at the roots and never reaches the loop.
- **Why rejected:** That is the danger: it runs, but silently leaves out the 6 products in category 9001, so Nana would never see them. A walk that starts anywhere else (from each category upward) would never finish on the loop.

### Alternative D: Repair the loop in the data

- **How it would work:** Change one parent so the tree is clean.
- **Why it is attractive:** The rollup then needs no special handling.
- **Why rejected:** I cannot tell which of the two links is wrong, so any repair is a guess about the business. I report the three problem categories and leave the decision to Nana.

## Consequences

- **What this buys:** Measured: the tree has 4 levels and 91 reachable categories; the full roll-up ran in 4.4 ms and 6.3 ms on two runs against a target of a couple of seconds. The numbers add up with nothing counted twice: top-level roll-ups total 1,931 low-stock products, plus 3 in the broken branch, plus 15 uncategorised, equals the 1,949 low-stock products overall. The brief's example path (Electronics, Phones, Phone Accessories, Cases) shows 71 products, 42 of them low.
- **What this costs:** Anyone changing the closure view must understand the loop guard. A product in two places would be counted in both branches; today every product has at most one category.
- **What it costs the client if I am wrong:** Until the two links are repaired, 6 products have no home in the tree. The threshold of 10 is my guess: at 10, 1,949 of 4,023 products (48%) are flagged, which is too many to act on. A threshold that is too high creates noise Nana will ignore; too low, and real shortages are missed.
- **What would make me revisit this:** A tree far larger than a few hundred categories, products placed in several categories, or Nana choosing a different meaning for "low" (see the days-of-cover improvement).

## What this survives

- A fifth, sixth or tenth level added by marketing: no change needed.
- Loops: reported, never followed.
- It does not survive: a product assigned to two categories without a rule for how to count it.
- **What a naive build would have cost (measured):** I ran three naive versions against the same data (`rollup_before_after.sql`, output in `evidence/rollup_comparison/`). A textbook walk with no loop guard, started at category 9001, did not finish and was stopped after 3 seconds. A walk from the top-level categories alone ran fine but saw 3,980 of 4,023 products and only 1,931 of the 1,949 low-stock ones, so the 6 products in the loop and the 37 uncategorised ones would have vanished from the figure with no warning. Joins written for three levels would have missed the 906 products (454 low on stock) at the fourth level, which is where the brief's own example (Cases) sits. A separate walk for every category gave the same totals as the delivered build (6,253 summed over all 94 categories) but took 27 to 67 ms (median 35.9 ms over 4 runs) against 3.5 to 10.7 ms (median 5.5 ms over 6 runs), about 6 times slower by median; both are far inside a couple of seconds at this size. The saved output is the second of two comparison runs.

# Schema changes

The brief says schema changes are fine if documented, because Kloud Kart's team lives with them. This is the complete list. Everything is added to the existing PostgreSQL database: no new database, no extension, no new server. No original column or row is removed or changed.

## Changes to the six original tables

| Table | Change | Added in | Why |
|---|---|---|---|
| `orders` | New column `status_clean`, computed from the original `status` (the original is kept) | `02_fixes.sql` | 15 spellings for 5 statuses (F-02) |
| `orders` | Rule `orders_status_clean_valid`: `status_clean` must be one of completed, shipped, pending, refunded, cancelled | `02_fixes.sql` | Stops new spellings from creating new states |
| `orders` | Rule `orders_status_not_null`: `status` must be present (`NOT VALID`) | `02_fixes.sql` | The status rule above lets a NULL through, because a CHECK on NULL is not false (final review) |
| `orders` | Rule `orders_customer_fk`: `customer_id` must exist in `customers` (`NOT VALID`) | `02_fixes.sql` | 210 orders for missing customers (F-06) |
| `orders` | Automatic numbering for `order_id` from sequence `orders_order_id_seq` | `03_place_order.sql` | The table had no numbering |
| `orders` | Lookup shortcut `orders_customer_date_idx` on `(customer_id, order_date)`, carrying `total_amount` and `status_clean` | `04_monday_report.sql` | One customer's lookup 14 to 25 ms to 0.06 ms; whole report about 150 to 87 ms (ADR-002) |
| `order_items` | Rules `order_items_order_fk` and `order_items_product_fk` (`NOT VALID`) | `02_fixes.sql` | 692 lines for missing orders (F-07) |
| `order_items` | Rules `order_items_quantity_sane` (1 to 99) and `order_items_price_positive` (`NOT VALID`) | `02_fixes.sql` | Quantities of 999 and 9,999, null and zero prices (F-04) |
| `order_items` | Automatic numbering for `order_item_id` from `order_items_order_item_id_seq` | `03_place_order.sql` | No numbering |
| `inventory_log` | Rule `inventory_log_product_fk` (`NOT VALID`) | `02_fixes.sql` | 120 movements for missing products (F-09) |
| `inventory_log` | Rule `inventory_log_reason_known`: `reason` must be one of sale, restock, return, correction, damage, stock_take (`NOT VALID`) | `02_fixes.sql` | `reason` was free text; every existing row already uses one of the six, and this keeps new rows to them (final review) |
| `inventory_log` | Automatic numbering for `log_id` from `inventory_log_log_id_seq` | `03_place_order.sql` | No numbering |
| `products` | Rule `products_stock_nonnegative`: stock cannot be below zero (`NOT VALID`) | `03_place_order.sql` | Safety net under the order routine (ADR-001) |
| `products` | Rule `products_category_fk` (`NOT VALID`) | `02_fixes.sql` | Category links must exist |
| `products` | `stock_quantity` and `price` made `NOT NULL`; rule `products_price_positive` (validated) | `03_place_order.sql` | A blank stock level let an order through without limit, and a blank price made the order routine fail. Every existing row passes (final review) |
| `categories` | None | | The loop and the missing parent are reported, not repaired (ADR-004) |
| `customers` | No `UNIQUE` rule on `email`, on purpose. The 533 shared-email groups are kept and flagged in the report (`shares_email`) | | Decision: keep every account, flag, do not merge (decision 17, ADR-005). The same email with a different phone may be two people, so a `UNIQUE` rule needs the merge decision first. `01_contract_checks.sql` counts the groups on every run |

**What `NOT VALID` means.** The rule is enforced on every new row and every update, but the rows already in the table are not checked, so the known bad rows do not block the change. They are listed in the quarantine tables below. After they are resolved, `ALTER TABLE <table> VALIDATE CONSTRAINT <rule>;` makes the rule apply to everything.

**One behaviour to know about.** Because the non-negative rule checks every update, the 14 products that are already below zero can only be updated to a figure of zero or more. A restock of a few units that still leaves them negative would be refused; a larger restock or a physical count (`correct_stock`) works. This follows from how the rule works; I did not run that case in the tests.

## New tables

| Table | Holds | Added in |
|---|---|---|
| `quarantine_orders_no_customer` | Copy of the 210 orders for missing customers | `02_fixes.sql` |
| `quarantine_items_no_order` | Copy of the 692 lines for missing orders | `02_fixes.sql` |
| `quarantine_log_no_product` | Copy of the 120 movements for missing products | `02_fixes.sql` |
| `quarantine_bad_lines` | Copy of the 306 impossible order lines | `02_fixes.sql` |
| `quarantine_future_orders` | Copy of the 24 orders dated after 31 Aug 2026 | `02_fixes.sql` |
| `report_settings` | One row of settings: report end date (31 Aug 2026), low-stock threshold (10), sales window (30 days), urgent (7 days), low (14 days) and target (30 days) cover | `04_monday_report.sql`, `05_category_rollup.sql`, `08_improvement.sql` |

The quarantine tables are copies. The original rows are still in the main tables.

## New sequences

`orders_order_id_seq`, `order_items_order_item_id_seq`, `inventory_log_log_id_seq`. Each starts above the highest existing id. Gaps in the numbers are normal (a rolled-back order uses a number).

## Shared function

| Function | Does | Added in |
|---|---|---|
| `clean_status(text)` | Maps the 15 raw status spellings to the 5 states. The only place this mapping is defined; the `status_clean` column and every diagnosis script use it | `00_helpers.sql` |

## New routines (the only supported ways to change stock)

| Routine | Does |
|---|---|
| `place_order(customer, product, quantity)` | Locks the product, refuses with "Out of stock" if short, otherwise reduces stock and writes the order, the line and the stock-trail row in one step |
| `restock_product(product, quantity, note)` | Adds stock and records a restock |
| `refresh_reports()` | Refreshes both stored reports in order, without blocking readers |
| `correct_stock(product, counted, note)` | Sets stock to a physical count and records the correction, including the old stock, trail and gap |

## Role and permissions

| Object | Does | Added in |
|---|---|---|
| Role `kloudkart_app` (no login of its own) | Reads every table, view and stored report. Cannot insert, update or delete in `products`, `orders`, `order_items` or `inventory_log`. Can call the four routines | `09_permissions.sql` |
| `SECURITY DEFINER SET search_path = public, pg_temp` on the routines | They run with their owner's rights, so the application changes stock only through them, and a planted object in another schema cannot hijack them | `03_place_order.sql`, `07_audit_trail.sql`, `04_monday_report.sql` |

## Stored reports (refresh before each Monday reading)

| Object | Holds |
|---|---|
| `mv_customer_spend` | One row per customer: total spent, orders, 12-month spend, rank, shared-email flag |
| `mv_customer_monthly` | 12 months per customer with a running total |

Refresh both, in the right order and without blocking readers, with one call (`refresh_reports()`, added in `04_monday_report.sql`):
```sql
SELECT * FROM refresh_reports();
```
Both have unique lookup shortcuts (`mv_customer_spend_pk`, `mv_customer_monthly_pk`) and `mv_customer_spend_rank`, which the non-blocking refresh needs. To move the report window, change `report_settings.as_of_date`, then refresh.

## New views (read-only, change no data)

`report_window`, `top_100_customers` (masked: initials and masked email), `top_100_customers_with_contact` (full names and emails), `category_closure`, `low_stock_rollup`, `low_stock_by_category`, `category_problems`, `stock_reconciliation`, `stock_trail`, `product_cover`, `cover_status_priority` (the order in which cover statuses need action), `restock_priority`, `restock_priority_by_value`, `at_risk_by_category`.

## What this does not do

- It does not delete or overwrite any original data, including stock counts.
- It does not stop a person with full database rights from editing stock by hand in a terminal; the application's own role cannot (`09_permissions.sql`). Only the non-negative rule would catch a bad result (ADR-001).
- It does not repair the category loop or merge duplicate customers; both are decisions for Nana.

## How to remove it

Everything above is additive. To undo it, drop the role `kloudkart_app` (after `REASSIGN`/`DROP OWNED` if logins were added), the views, stored reports, routines, quarantine tables and `report_settings`; then drop the rules, the numbering defaults, the sequences, the lookup shortcut, the `status_clean` column, the `NOT NULL` settings on `products`, and `products_price_positive`; drop the `clean_status` function last, because the `status_clean` column uses it. No original column or row is touched.

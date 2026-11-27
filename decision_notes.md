# Decision notes: where the brief left something open

Each line: what was open, what I decided, why, and what it costs Nana if I am wrong. Bigger decisions have their own record in `decisions/`.

| # | Open point | Decision | Why | Cost if wrong |
|---|---|---|---|---|
| 1 | How to stop overselling | Lock the product row inside one order function (ADR-001) | Makes buyers queue; passes the test with no errors | Only holds if every sale goes through the function |
| 2 | Would triggers alone fix it | No | Two buyers each run their own trigger without seeing the other's work | Nana keeps overselling if told triggers are enough |
| 3 | Function or procedure for placing an order | Function | The test calls it with a plain query, which a procedure cannot answer | None; it must be a function to pass |
| 4 | Timeout inside the order function | None; the application sets its own | A timeout would turn some waits into errors, and the test requires exactly 50 sales and no errors | A very long queue means a long wait |
| 5 | Orders with several products | One product per order | The test and brief place one product; several would need a locking order | Multi-item orders need more work before use |
| 6 | Status of a new order | `pending` | Stock is held at checkout; payment is confirmed later | If payment is already taken at checkout, new orders do not show in spend until their status is changed |
| 7 | Allowed order quantity | 1 to 99 | Real data tops out at 10; the corrupt rows are 999 and 9,999 | A genuine bulk order over 99 is refused |
| 8 | Price on a new order | The product's current list price at that moment | The list price is the only price available | Discounts are not applied |
| 9 | Ids for new rows | New number sequences starting above the highest existing id | The tables had no numbering | None known |
| 10 | Existing negative stock | Left as is, listed; new writes cannot go below zero (rule added `NOT VALID`) | I cannot tell if stock or trail is right (ADR-005) | 14 products stay negative until counted |
| 11 | 144 stock gaps | Not overwritten; listed in a reconciliation view; count-correction routine closes a gap and records the old figures | The data cannot say which side is right | Stock figures for those products stay wrong until counted |
| 12 | Which statuses count as spend | Completed and shipped (ADR-003) | Cancelled never counts (confirmed); refunded and pending are not earned money | Spend over- or understated by refunded or pending amounts |
| 13 | Which total to add up | Stored `total_amount`, not line sums (ADR-003) | The lines contain impossible quantities and missing prices | 1,860 counted orders (2.56M) are unreconciled |
| 14 | End of the 12-month window | 31 August 2026, a setting (ADR-006) | Data stops there; today would leave the window empty | Three months stale if the extract was cut by accident |
| 15 | The 24 later-dated orders | Excluded and listed | Dates after the data stops are suspect | 68,040 in value left out |
| 16 | Orders for customers that do not exist | Excluded, listed | Cannot know whose they are | Up to 0.43M of counted spend missing |
| 17 | Duplicate customers | Not merged; flagged | Same email may be two people | Customer count overstated by up to 1.3% |
| 18 | Ranking function | `RANK` | Ties share a place; all three functions returned exactly 100 rows today | None today |
| 19 | Running total frame | Rows from the start of the window to the current month | Gives a straight running figure with no ties among months | None |
| 20 | Months with no spend | Shown as zero | Charts have no gaps | None |
| 21 | Stored vs live report | Stored, refreshed on demand without blocking readers (ADR-002) | Reading is instant | Stale until refreshed |
| 22 | Shortcut on the orders table | Added | One customer's lookup went from about 20 ms to 0.06 ms; whole report about 150 to 87 ms | A possible small slowdown on writes, not distinguishable from noise |
| 23 | Category loop and missing parent | Reported, not repaired (ADR-004) | I cannot tell which link is wrong | 6 products have no place in the tree |
| 24 | Meaning of "low stock" | Under 10 units, a setting | The brief gives no number | At 10, 48% of products are flagged |
| 25 | Cover thresholds | Urgent under 7 days, low under 14, reorder to 30 days of cover | Starting guesses | Reorder advice may be too cautious or too late |
| 26 | Timing of new rows | Local time without a time zone | The existing data has no zone | Orders near midnight may land on the wrong day |
| 27 | "4,000 orders a day" in the brief | Not used; the data shows 1,173 a day in August 2026, peak 2,274 | Build is sized to the flash-sale test instead | If real volume is higher, the report and the queue need re-measuring |
| 28 | Who may change stock | The application gets its own role (`kloudkart_app`) that can read everything but change stock, orders and the trail only through `place_order`, `restock_product` and `correct_stock` (`09_permissions.sql`) | Turns "every sale must go through the routine" from a promise into a rule; a forgotten manual update can no longer oversell or skip the trail | Any other tool that writes stock directly (an import script, a back-office screen) is refused until it is given its own grant or moved onto the routines. The database owner can still edit by hand |
| 29 | Products with no stock figure or no price | Not allowed: stock and price are required and price must be above zero; the order routine refuses such a product with a clear message | A missing stock figure let an order through with no limit, and a missing price made the routine fail instead of answering. Every existing product already has both | A new product cannot be loaded until it has a price and a counted stock figure, so a catalogue import with gaps is refused rather than half-loaded |
| 30 | Sold-out products with no sales in the last 30 days | Listed as "sold out" on the restock list, not as "no recent sales" | A product sold out for a month cannot sell, so its silence says nothing about demand; hiding it would drop it from reordering exactly when it matters | Discontinued products stay on the restock list until someone marks them; none are affected today |
| 31 | Order of the stock trail | By the date of each movement, not by its row number | Row numbers in the loaded data are not in time order (29,405 rows run backwards), so ordering by them would scramble the trail | The 40 sales dated after 31 August sort after any correction made today, so on those 40 products the running balance on a new correction row looks wrong until those dates are resolved (F-08) |

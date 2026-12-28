# Resources implementation guide

**Goal.** A storekeeper records a movement once, knows what can be allocated
and can send a reconciled period report without rebuilding it in a spreadsheet.

Start with [current behaviour](README.md) and the [suite guide](../PLANNING-SUITE.md).
The [agreed design and answers](../../RESOURCES-PLAN.md#the-owners-answers-15-dec-2026)
govern implementation. Steps 1–3 cover the movement ledger,
stock, stocktakes, Overview, equipment, upkeep and capacity. Step 4 (16 Dec 2026)
covers [period closing with Planner](README.md#periods): the plan file's products and
calendar followed, checks before closing, signed report (version 2) and capacity files,
and quotas shown against capacity and stock. Step 5 (16 Dec 2026) covers
[requests to Council](README.md#requests): signed requests, Council's signed decisions
matched to them, and receipts recorded against them.
Unchecked enhancements below are proposals. Corrected exports referencing
the closing and transfer reconciliation remain open.

## 1. Equipment and capacity

Keep [equipment.vala](src/equipment.vala) and the [existing capacity rules](README.md#equipment)
as the baseline. The council states capacity. A difference of more than 10%
from the equipment estimate requires an explanation.

- [ ] Extend equipment records with hourly rates, energy requirements and shared
  equipment reservations. Preserve historical IDs and old files.
- [ ] Model overlapping downtime and prevent double-booking shared hours.
- [ ] Distinguish theoretical, operational and sustainable capacity. Show material
  and aggregate labour limits where known. Keep approved targets separate.

**Check:** a mill rated at 2 t/hour over 40 hours with 8 hours of maintenance
offers 64 t. Overlapping downtime counts once. A confirmed 55 t with a material
shortage explanation survives reopening and is the figure sent to Planner.

## 2. Stock available for allocation

- [x] Keep physical stock derived from movements. Represent reservations as
  commitments. Separate reserved, emergency, quarantined and damaged quantities
  without overlapping deductions. A loss already removed from stock cannot
  also count as damaged stock on hand.
  *28 Dec 2026. [Commitments](src/commitments.vala) and partial releases
  restrict availability by item and place. The [unit tests](test/unit.vala)
  cover overlapping holds, failed counts, upkeep and corrections. The
  [Ashford exercise](../exchange/ashford.vala) checks the physical, reserved and available quantities in the signed report.*
- [ ] Show confirmed incoming and in-transit goods separately. Give transfers
  stable references with dispatch, partial receipt, discrepancy and completion.
  Only accepted quantities enter the receiving store. Replayed receipts add nothing.
  [Local transfers](README.md#goods-in-transit) now use sealed dispatch numbers and
  unique delivery references. Cross-file dispatch matching remains open.
- [ ] In [window.vala](src/window.vala), preview balances before recording.
  Add repeat-as-draft, batch entry and movement templates. Validate every line
  against the running balance before committing a batch. Support location-based
  counts with reasons for substantial discrepancies in [stocktake.vala](src/stocktake.vala).
- [ ] Display average use, estimated reserve breach and exhaustion dates,
  scheduled receipts and surpluses. Explain the time window and assumptions.
  Distinguish no usage history from zero consumption. Consider barcode lookup
  after IDs and units are stable.
  [Stock trends](README.md#review-stock-trends) project both dates under steady
  use. Scheduled arrivals are outside that forecast.

**Check:** run the [Ashford exercise](../PLANNING-SUITE.md#ashford-acceptance-exercise).
A reservation changes availability without changing physical stock. Cancelling
a batch leaves all balances unchanged. Corrections retain both movements.

## 3. Period closing and requests

- [x] Read Planner's product definitions and calendar with an import preview.
  Keep the existing standalone calendar usable. Resolve mismatches explicitly.
  Never rewrite sealed movements to shift historical period boundaries.
  *28 Dec 2026. [The preview](src/imports.vala) lists changed dates, product
  links, cover and units. [Tests](test/unit.vala) cover conflicts, missing
  dates, unchanged sealed movements and all-or-nothing quota replacements.*
- [ ] Preview each linked product's totals and unlinked items. Use the
  [movement mapping](README.md#recording). Keep production inputs, transfers,
  losses, count corrections and final distribution distinct. Do not count a
  receipt or a reservation as production.
- [ ] Implement the [signed files](../../RESOURCES-PLAN.md#files-exchanged)
  with Planner. Export stock and capacity separately. Verify round trips,
  reference the closing revision and retain corrected exports. Display received
  quotas against capacity without creating movements.
  *17 Dec 2026: the report, capacity and needs files are signed at each close,
  and quotas are shown against capacity (`periods`, `needs_file`,
  `apps/exchange/test.sh`). Still to do: corrected exports and a reference to
  the closing revision.*
- [ ] Submit a shortage or equipment request to Council with quantity, unit,
  reason, due period and supporting references. Match the returned decision.
  Approval authorises action. Only a recorded receipt changes physical stock.
  (Step 5 does all of this except supporting references. It asks for a due date,
  and the record carries the period the request was made in.)
- [ ] Reconcile produced, dispatched, received, lost and still outstanding.
  Carry unresolved transfers forward by ID. Preserve closed-period evidence.

Extend [unit tests](test/unit.vala) and [Ashford](src/example.vala). Use group
handlers, exclude personal notes from reports and prohibit totals by handler.
Check legacy files, reversals, fractional units, interrupted saves, duplicates
and tamper detection. Keep the workflow usable without network or AI.

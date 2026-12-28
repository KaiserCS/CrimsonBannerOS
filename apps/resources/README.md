# Resources

[Implementation guide](PLAN.md) · [Shared planning workflow](../PLANNING-SUITE.md)

What a council has to plan with: what it holds (raw materials, finished goods, spare parts, consumables), where it's
kept, and every movement in and out. One of Planner's sister apps; the design, and what comes next, is in
[RESOURCES-PLAN.md](../../RESOURCES-PLAN.md). Vala and GTK 4 on Crimson Banner's GTK theme (`crimson-gtk/`).
GPL-3.0-or-later. It works offline, and nothing goes over the network.

Built so far (steps 1 to 5 of the plan): the file, items, places, Record, Stock, History, the stocktake, the
Overview, equipment, upkeep and capacity, periods closed for Planner with signed files, Planner's quotas, requests to
Council with its signed decisions, and the example.

## What it keeps

- **Items:** name, unit, kind (raw material, finished goods, spare part, consumable), the Planner product it counts
  towards (by Planner's product id: `produce`, `steel`…), how many periods of use to hold (Planner's stock cover),
  and a floor below which it's short. Items are never deleted, only put away, so old movements keep their meaning.
- **Places:** stores, warehouses, workplaces and canteens.
- **Handlers:** who handles logistics, as the organisation names them (its logistics team, a store, or the
  organisation itself). Each movement names one. Use group labels and keep personal details
  out of notes. The ledger saves these entries even though Resources never totals them by
  handler. Review the file before sharing it under the [worker privacy rules](../../PRINCIPLES.md#12-a-workers-record-is-their-own).
- **Periods:** Planner's calendar, taken from the plan file (Periods → "Follow a plan file…"), so every council's
  period 5 is the same weeks. A movement's period comes from its date, so the calendar can be followed after
  movements are recorded; but not one that would move a period already closed.
- **Movements,** the ledger. Stock is never typed in: it's the sum of the movements.
- **Requests:** what was asked of the council's Council, and its decision as it came back (see Requests).

## Recording

The Record page asks "What happened?" in a storekeeper's words:

| Shown as | Kind | Stock | In Planner's report |
| --- | --- | --- | --- |
| Something came in | `received` | + at a place | not counted |
| We made it | `made` | + at a place | produced |
| Used to make something | `used` | − | not counted (Planner's input–output table holds inputs) |
| Handed out | `handed-out` | − | depleted |
| Sent to another council | `sent` | − | not counted |
| Moved between our places | `moved` | − here, + there | nothing |
| Lost, spoilt or broken | `lost`, with the reason | − | lost |
| Counted it | `counted`, more or fewer | ± | nothing |

Enter records it and clears the amount for the next one; Ctrl+R comes to Record from any page. Nothing more can be
taken from a place than is there. A movement is never changed or deleted: Undo, or "Put right…" in History, records
a correction going the other way, with the reason, and both stay in the history. Each movement is sealed to the one
before it with SHA-256, as Planner's ledger and Council's history are, so a movement changed or removed later shows.

## Overview

The first page says how the council stands in a sentence ("Ashford holds 12 kinds of things. 2 are short and 1 is
more than it needs."), where it is in the period ("Period 6 · 11 days left · last counted 21 days ago"), and what
needs attention, each line with its next step: a ledger changed after it was recorded (See the history), what's
short (See it, Record what came in), equipment out of service or needing repair (Back in service), upkeep due
(Record upkeep), capacity stated above what the working equipment can make (State the capacity), a period over and
ready to close (Close period N…), a quota from Planner above what the council can make (See the quotas), a stocktake due
because nothing was counted this period (Count the stock), and what's more than needed. When nothing does: "Nothing needs attention. Stock was counted 3 days ago."

## Goods in transit

For a delayed transfer within this file, select **Record → Dispatched**, enter
the amount and source, and choose the local destination. The dispatch number
is the movement number. Stock leaves the source immediately. Open the item
to see amounts sent, accepted and still in transit. Closing a period reports
outstanding dispatches in its checks. Goods in transit are excluded from
both stores until received. An immediate move still uses **Moved between our places**.

For each delivery use **Something came in**, the same item, destination, dispatch
number and a unique delivery reference without colons. Leave the external request
blank. Record only the amount accepted. A short delivery remains outstanding.
Reverse a mistaken receipt and give the replacement a fresh reference. Reverse
all receipts before reversing a dispatch. Ordinary external shipments and
external request receipts keep their separate workflows.

## Stocktake

"Count the stock…" (on Overview and Stock): choose the places (the stores holding anything are chosen to start
with), then count from the sheet, place by place and item by item, in the order you'd walk it. What's recorded is
hidden unless you show it, so the count isn't steered by it; a line left empty isn't counted, and Enter goes down
the sheet. "Save the sheet to print" writes it as CSV beside the file. Checking the counts lists each difference,
which needs its reason; they're recorded together as `counted` movements, so stock then matches what was found, and
the stocktake itself is kept (when, where, how many lines, how many differed) even when everything matched. If
anything was recorded at a place after the sheet was made, the count is refused and the sheet made again.

## Equipment

A machine is kept at a place and may make an item, so much a period at full use. Its condition is working, needs
repair, or out of service since a day, with what's wrong. Its upkeep falls due every so many days, or every so many
hours of running where it has a counter (read with "Counter…"). "Record upkeep…" says what was done, the counter's
reading, and the parts used: each part is a `used` movement in the ledger, for the machine's workplace, and the
machine's log links to them. Upkeep is due on a machine, not on a person: nothing names who did the work.

**Capacity for Planner** (on the same page): the council states what it can make in a period, product by product,
from the current period on, until it states another. Beside it is the equipment's figure, as a guide: each working
machine's output less the share of the period its upkeep takes (the days an upkeep takes over the days between
upkeeps; by hours of running, as if it ran around the clock), summed over the machines making items linked to the
product. A machine out of service counts nothing; one needing repair still counts. A stated figure more than a tenth
from the equipment's needs its reason (the harvest, a season, a skill), and the Overview says when the stated figure
is above what the working equipment can make.

## Periods

**Following the plan:** "Follow a plan file…" reads a Planner plan file (`NAME.plan.json`) for its products (by id,
name and unit, with their stock cover, which linked items then hold), its period calendar (enough periods to cover
today and the next), and the council's region. [Review import](../exchange/README.md#review-an-import)
shows dates, linked items, changes to cover and items without a link. Resolve
an ambiguous product, missing link or conflicting unit first. An incoming plan
without dates leaves the local calendar in place. A calendar may cover
movements that had no period. It cannot move an existing movement from
one period to another or change a closed period. The sealed ledger stays intact.
Find accepted records under **Periods → Import history**.

**Closing a period:** once a period is over, the Periods page shows what goes to Planner: per product, what was made,
handed out, held on its last day and lost, and what the council can make. Checks come first: a period still running,
an earlier period not closed, a ledger that doesn't hold together, or no item linked to the plan keeps it open; a
period with no stocktake, products the plan doesn't have, or no capacity are worth knowing. "Close period N…" asks
who is closing it, then fixes the figures, writes two files to `~/Documents/Resources/To Planner/`, and signs each
with the person's own OpenPGP key (GnuPG, `FILE.asc` beside it):

```
ashford-period-5.report.csv     council,period,product,produced,depleted,stock,lost     (Planner's report, version 2)
ashford-period-5.capacity.csv   council,period,product,capacity,basis,note              (stated, or from the equipment)
ashford-period-5.needs.csv      council,period,request,product,unit,amount,due,delivered,cancelled   (when Council agreed any)
```

**Needs to Planner:** the needs file has a line for each request Council agreed by the period's end whose item counts
towards a Planner product, so the planners plan for it. The amount is what Council agreed. It's due in the period of
the day it's needed by, or the next period if no day was given. Delivered is what came in against it by the period's
end. Once a request has been sent, its amount and due period stay as they were first sent, which is how Planner holds
it. If Council later cuts the amount or withdraws the request, whatever hasn't come in is sent as cancelled. The
request's reason isn't sent: it's for Council, and it could name people. A request for an item that isn't linked to
a Planner product is mentioned before closing the period it was agreed in, and isn't sent. The Periods page lists the
requests going to Planner.

Nothing more can be recorded in a closed period: what turns up later is recorded with its own date and a note. If
there's no key, or GnuPG can't sign, the files are kept unsigned and the page says so; "Write and sign the files
again" tries once more. The closing keeps the files' text exactly as sent. Planner takes them in by dropping them on
its window (see its README).

**Quotas in.** "Take in a quota file…" reads Planner's allocation CSV
(`region,council,product,unit,quota`) and keeps this council's lines. Both
`quotas-period-6.csv` and `quotas-period-6-Ashford.csv` apply to period 6.
Without a period in the filename the review suggests the current period.
Confirm the period with the planners before applying the file.
Ask for [fresh exports](../exchange/README.md#return-enacted-allocations-to-resources)
if the files predate this naming convention.

Resources checks the unit against the plan product and every linked stock item.
A blank or conflicting unit, unknown product, omitted existing quota or
conflicting quantity for this council stops the whole replacement.
Older files without a unit column use the local unit. Each quota is shown against
capacity and stock. Raise any marked shortfall with the planners.

## Requests

A request asks the council's Council for more of something. It records:

- the item and the amount;
- the day it's needed by;
- the workplace it's for;
- the reason, which goes to Council exactly as written, so say what it's for, not who asked.

Requests are numbered by year (R-2026-001). "Ask for more…" beside a shortage on the Overview starts one for that
item. **Send to Council…** signs it with your OpenPGP key and writes `~/Documents/Resources/To Council/NUMBER.request`.
Council takes it in as a motion and decides it under its adopted rules; Resources decides nothing.

**Take in Council's decision…** checks the signed `.decision` file before review.
New requests keep the exact period used when signing, including zero if there was
no calendar. Older records use the request date and local calendar. Resources
refuses a decision if any of these checks fail.

- The council, period and reference match a request this file sent.
- The item, quantity and unit match the request and stock records.
- The decision is new. A correction names the decision it replaces.
- The signature matches one of **The council's keys** when any are listed.

An agreement changes no stock. What comes in is recorded with **Something came in**, choosing the request under
**Against request**. What's still to come is worked out from those receipts, less any that were put right, and
the request is met once everything agreed has come in. The Overview shows agreed requests with something still to
come, and requests not sent yet.

## Stock

Each item shows the physical quantity on hand by place. The Overview and Stock
pages use the available quantity to estimate how long the stock will last,
based on use and handouts over the last three complete periods. Stock counts
use physical quantities. Split reports send the available balance to Planner
alongside physical stock and reservations. See the [exchange format](../exchange/README.md#stock-and-availability).

Open an item and choose the place under **Available to allocate**. Select
**Reserved**, **Emergency**, **Quarantined** or **Damaged**, enter the amount
and choose **Set aside**. These categories share the same available balance.
Setting aside 10 t out of 35 t leaves 25 t available. No movement is recorded.

To return all or part to availability, enter the amount beside the commitment
and choose **Release**. For goods actually used, transferred or lost, release
the corresponding amount first, then record the movement once. A loss already
recorded has already left the store. Only mark damaged goods still on hand.
**Commitment history** keeps the original quantities and dated releases.

Resources checks withdrawals and reversals against the balance at that place,
including the effect on later days. If a count or equipment service would use
committed stock, none of its lines are posted. Reconcile the commitment and
record the operation again.

### Review stock trends

Open **Stock**, choose an item and expand **Review stock trends** under **By period**.
The forecast assumes steady use with no arrivals or releases. It shows the
first day below the reserve target and the day available stock runs out.
No positive net use means there is no projected exhaustion date.

The newest finished period appears first. Periods before the first movement and
the period still in progress are excluded. The figures reflect the ledger as
it stands today, so corrections to open periods can change the result.

Available stock at each period end excludes commitments still in effect then.
The target is the higher of today's floor and today's cover multiplied by average
use over the last three observed periods ending there, or fewer when starting out.
Use includes production inputs and handouts, including recorded reversals.
A period with no use after the first movement contributes zero. A surplus requires
positive cover and use, the floor met and stock above both three times cover and
two periods of use. Net count change sums signed count adjustments and reversals.
A zero net change can include offsetting corrections. Inspect movements for detail.

## The file

If another window changed the file, [review both versions](../PLANNING-SUITE.md#when-another-window-changes-a-file).
After a failed save or crash, [recover a separate copy](../PLANNING-SUITE.md#recover-an-interrupted-save).

Each council keeps one JSON file at `~/Documents/Resources/NAME.resources.json`.
Files without a version marker open as version 1. Resources checks any
commitment history and its final reference even when the version is missing.
Files without commitments stay at version 1 as in the example below.
**The first commitment saves the local file as version 2.** Older Resources
versions refuse to open it. Update all copies used for the council before
setting stock aside. Version 2 retains a separate chain of commitments and
releases, including after every commitment has been released. Its final
reference is stored in `commitment-head`. Existing movement seals and the
formats exchanged with Planner and Council stay unchanged.

```json
{
  "format": "crimson-resources", "version": 1,
  "council": "Ashford", "region": "Northern Region", "plan-file": "",
  "handlers": ["Logistics team", "Main store", "The organisation"],
  "periods": [{ "number": 1, "start": "2026-07-01", "end": "2026-07-30" }],
  "places": [{ "id": "L1", "name": "Main store", "kind": "store", "away": false }],
  "items": [{ "id": "I3", "name": "Steel", "unit": "t", "kind": "goods", "product": "steel", "cover": 0.5, "floor": 0, "notes": "", "away": false }],
  "stocktakes": [{ "date": "2026-11-25", "places": ["L1", "L2"], "lines": 12, "differences": 2, "handler": "Main store", "first": 411, "last": 412 }],
  "equipment": [{ "id": "E6", "name": "Rolling mill 2", "kind": "Rolling mill", "place": "L5", "makes": "I3", "output": 260,
                  "condition": "out", "since": "2026-12-02", "every-days": 60, "every-hours": 0, "takes-days": 2,
                  "last-upkeep": "2026-10-20", "hours": -1, "hours-at-upkeep": 0, "away": false,
                  "log": [{ "date": "2026-12-02", "kind": "out", "what": "Gearbox cracked", "hours": -1, "parts": [] }] }],
  "capacity": [{ "product": "steel", "period": 1, "amount": 760, "reason": "", "date": "2026-07-01" }],
  "plan-products": [{ "id": "steel", "name": "Steel", "unit": "t", "cover": 0.5 }],
  "closings": [{ "period": 4, "date": "2026-10-29", "handler": "Logistics team", "report": "council,period,…",
                 "capacity": "council,period,…", "signer": "", "folder": "" }],
  "quotas": [{ "period": 6, "product": "steel", "name": "Steel", "unit": "t", "amount": 610, "source": "quotas-period-6.csv" }],
  "requests": [{ "number": "R-2026-001", "date": "2026-11-03", "item": "I13", "quantity": 40, "needed-by": "2026-11-30",
                 "workplace": "L6", "reason": "…", "state": "agreed", "reference": "…", "sent-on": "2026-11-03",
                 "decision": "…", "signer": "…", "motion": "P-2026-014", "decision-id": "D-2026-009", "agreed": 30,
                 "how": "vote", "decided-on": "2026-11-10" }],
  "council-keys": [],
  "movements": [{ "number": 1, "date": "2026-07-01", "kind": "received", "item": "I9", "quantity": 12000,
                  "from": "", "to": "L1", "workplace": "", "purpose": "", "handler": "Main store", "period": 1,
                  "note": "Opening stock", "reverses": 0, "previous": "", "hash": "…" }]
}
```

A movement's seal is the SHA-256 of its fields, one a line in this order: number, date, kind, item, quantity (six
decimals), from, to, workplace, purpose, handler, period, note, reverses, previous. The period sealed is the one the
calendar gave when it was recorded; totals take the period from the date, by the calendar as it is now.

## Building

```bash
apps/resources/build.sh
apps/resources/build/crimson-resources --example
meson test -C apps/resources/build
```

`--example` opens Ashford, from Planner's example economy, with five and a half periods of movements, a mistake put
right, losses, a stocktake's differences, diesel below its floor and seed potatoes running short, periods 1 to 4
closed and period 5 ready to close, and Planner's quotas for period 6; nothing is saved or signed.
`--page overview|stock|item|record|count|count-sheet|count-check|equipment|equipment-upkeep|equipment-capacity|periods|periods-close|periods-closed|history|setup|councils`,
`--screenshot FILE` and `--light` are for CI's pictures (`count-check` fills the sheet with two differences;
`equipment-upkeep` opens Spinning frame 2's upkeep with a part).

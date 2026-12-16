# Resources

What a council has to plan with: what it holds (raw materials, finished goods, spare parts, consumables), where it's
kept, and every movement in and out. One of Planner's sister apps; the design, and what comes next, is in
[RESOURCES-PLAN.md](../../RESOURCES-PLAN.md). Vala and GTK 4 on Crimson Banner's GTK theme (`crimson-gtk/`).
GPL-3.0-or-later. It works offline, and nothing goes over the network.

Built so far (steps 1 and 2 of the plan): the file, items, places, Record, Stock, History, the stocktake, the
Overview, and the example. Equipment and capacity, closing a period for Planner, and requests come next.

## What it keeps

- **Items:** name, unit, kind (raw material, finished goods, spare part, consumable), the Planner product it counts
  towards (by Planner's product id: `produce`, `steel`…), how many periods of use to hold (Planner's stock cover),
  and a floor below which it's short. Items are never deleted, only put away, so old movements keep their meaning.
- **Places:** stores, warehouses, workplaces and canteens.
- **Handlers:** who handles logistics, as the organisation names them (its logistics team, a store, or the
  organisation itself). Each movement names one. Nothing is ever added up by handler (PRINCIPLES.md, 12).
- **Periods:** Planner's calendar, so every council's period 5 is the same weeks. Until Planner's plan file carries
  its calendar, the same one is set here, before the first movement.
- **Movements,** the ledger. Stock is never typed in: it's the sum of the movements.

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
short (See it, Record what came in), a stocktake due because nothing was counted this period (Count the stock), and
what's more than needed. When nothing does: "Nothing needs attention. Stock was counted 3 days ago."

## Stocktake

"Count the stock…" (on Overview and Stock): choose the places (the stores holding anything are chosen to start
with), then count from the sheet, place by place and item by item, in the order you'd walk it. What's recorded is
hidden unless you show it, so the count isn't steered by it; a line left empty isn't counted, and Enter goes down
the sheet. "Save the sheet to print" writes it as CSV beside the file. Checking the counts lists each difference,
which needs its reason; they're recorded together as `counted` movements, so stock then matches what was found, and
the stocktake itself is kept (when, where, how many lines, how many differed) even when everything matched. If
anything was recorded at a place after the sheet was made, the count is refused and the sheet made again.

## Stock

Each item: how much is on hand and where, how long it lasts at the rate it was used and handed out over the last
three periods ("about half a period"), and whether it's short (below its floor, or lasting less than it should hold)
or more than it needs (over three times what it should hold). An item's own page shows it by place, by period, and
its movements.

## The file

One file per council, `~/Documents/Resources/NAME.resources.json`: open JSON, format `crimson-resources`, version 1.

```json
{
  "format": "crimson-resources", "version": 1,
  "council": "Ashford", "region": "Northern Region", "plan-file": "",
  "handlers": ["Logistics team", "Main store", "The organisation"],
  "periods": [{ "number": 1, "start": "2026-07-01", "end": "2026-07-30" }],
  "places": [{ "id": "L1", "name": "Main store", "kind": "store", "away": false }],
  "items": [{ "id": "I3", "name": "Steel", "unit": "t", "kind": "goods", "product": "steel", "cover": 0.5, "floor": 0, "notes": "", "away": false }],
  "stocktakes": [{ "date": "2026-11-25", "places": ["L1", "L2"], "lines": 12, "differences": 2, "handler": "Main store", "first": 411, "last": 412 }],
  "movements": [{ "number": 1, "date": "2026-07-01", "kind": "received", "item": "I9", "quantity": 12000,
                  "from": "", "to": "L1", "workplace": "", "purpose": "", "handler": "Main store", "period": 1,
                  "note": "Opening stock", "reverses": 0, "previous": "", "hash": "…" }]
}
```

A movement's seal is the SHA-256 of its fields, one a line in this order: number, date, kind, item, quantity (six
decimals), from, to, workplace, purpose, handler, period, note, reverses, previous.

## Building

```bash
apps/resources/build.sh
apps/resources/build/crimson-resources --example
meson test -C apps/resources/build
```

`--example` opens Ashford, from Planner's example economy, with five and a half periods of movements, a mistake put
right, losses, a stocktake's differences, diesel below its floor and seed potatoes running short; nothing is saved.
`--page overview|stock|item|record|count|count-sheet|count-check|history|setup|councils`, `--screenshot FILE` and
`--light` are for CI's pictures (`count-check` fills the sheet with two differences).

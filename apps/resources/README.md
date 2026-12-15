# Resources

What a council has to plan with: what it holds (raw materials, finished goods, spare parts, consumables), where it's
kept, and every movement in and out. One of Planner's sister apps; the design, and what comes next, is in
[RESOURCES-PLAN.md](../../RESOURCES-PLAN.md). Vala and GTK 4 on Crimson Banner's GTK theme (`crimson-gtk/`).
GPL-3.0-or-later. It works offline, and nothing goes over the network.

This is step 1 of the plan: the file, items, places, Record and Stock, History, and the example. Stocktakes, the
Overview, equipment and capacity, closing a period for Planner, and requests come next.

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
`--page stock|item|record|history|setup|councils`, `--screenshot FILE` and `--light` are for CI's pictures.

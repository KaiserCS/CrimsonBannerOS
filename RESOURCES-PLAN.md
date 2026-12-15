# Resources (design, 15 Dec 2026)

The second of Planner's sister apps (ROADMAP, 3b): **what there is to plan with.** A council keeps in Resources what it
holds (raw materials, finished goods, spare parts), where it's kept, what comes in and goes out, the equipment its
workplaces make things with and how that equipment is kept up, and what it has asked for. At the end of each period
Resources hands Planner the figures Planner now gets by hand: the council's report (made, handed out, left in stock)
and its capacity. Nothing here is built yet; the open questions at the end are the owner's to answer before step 1.

Resources records and adds up. It doesn't decide: who gets a surplus, or whether a request is met, is decided as the
organisation's rules say (in Council), and Resources keeps the decision's reference.

## The rules it's built to

- **Things, never people** (PRINCIPLES.md, 12). Every record says what moved, how much, between which places and for
  which workplace or purpose. No record names who took something, and no figure is worked out per person. Upkeep
  is due on a machine, not on a mechanic; who does the job belongs to the workplace (and, later, Labor's totals).
- **A ledger, not a spreadsheet.** Stock is never typed in. It's the sum of the movements, and a movement is never
  changed or deleted: a mistake is put right by a new movement that reverses it, with the reason. Each movement is
  sealed to the one before it with SHA-256, as Planner's report ledger and Council's history are, so a changed or
  missing entry shows.
- **Plain files, signed when they leave.** One file per council (open JSON); what goes to Planner or Council is a
  plain CSV or record file with a detached OpenPGP signature, as Planner's quota exchange already does
  (`apps/exchange`). Readable in any spreadsheet, without Resources.
- **Offline, ours, nothing new.** Vala and GTK 4 on `crimson-gtk`, GPL-3.0-or-later, published to Software like
  Planner (`apps/resources`, `crimson-resources`). It uses GLib, GTK 4, json-glib and GnuPG, all already accepted in
  PRINCIPLES.md: no new dependency, so no new row. Nothing goes over the network; Messenger can carry the files.
- **No money.** Prices, costs and budgets are Accounts' (ROADMAP, 3b), kept apart because they measure something
  else. Resources counts things in their own units.

## What a person should be able to do

1. **See what there is,** in one sentence and then in detail: "Ashford holds 42 kinds of things. 3 are running
   short and 1 is more than it needs. Upkeep is due on 2 machines." Each item shows how much is where, and how many
   periods it lasts at the rate it's being used.
2. **Record what comes in and goes out,** in words a storekeeper uses (below), in a few seconds, from the keyboard.
3. **Count the stores** (a stocktake): a list to count from, the counts typed in, and every difference recorded
   with its reason ("spoilt", "miscounted before").
4. **Keep the equipment:** what each machine makes and how much in a period, whether it's working, when its upkeep is
   due, and what was done to it. A machine out of service lowers the capacity at once.
5. **Ask for more:** a request says what, how much, by when, for which workplace and why. It's decided as the
   organisation's rules say, and its state (asked, agreed, refused, met) is kept with it.
6. **See surpluses and shortages** against how much each thing should hold (Planner's stock cover), so a surplus
   can be offered and a shortage asked for before it stops work.
7. **Close a period and send it to Planner:** the council's report and capacity, checked, signed and saved, ready
   for Planner to take in. And **take in Planner's quotas**, to see what the coming period needs (until Production
   carries them into schedules).

## Words: movements in a storekeeper's language

The Record window asks "What happened?" and offers these, each with its own short form:

| Shown as | Kind | Stock | In Planner's report |
| --- | --- | --- | --- |
| Something came in | `received` (from another council, a delivery) | + at a place | not counted (made elsewhere) |
| We made it | `made` | + at a place | **produced** |
| Used to make something | `used` (an input consumed at a workplace) | − | not counted (Planner's input–output table already holds it) |
| Handed out | `handed-out` (to people, a shop, a canteen) | − | **depleted** |
| Sent to another council | `sent` | − | not counted (the other council records it coming in) |
| Moved between our places | `moved` (from, to) | − here, + there | nothing |
| Lost, spoilt or broken | `lost`, with a reason | − | see question 5 |
| Counted it | `counted` (a stocktake's difference) | ± | nothing |

**Why "used" and "handed out" are apart.** Planner's `depleted` is final demand: what people took. Inputs used up
inside production are already in Planner's input–output table (A); counting them as depleted would count them
twice and inflate the plan. So Resources keeps the two apart from the first movement, and the form says which is
which in a line: "Handed out: to people, a shop or a canteen. Used: to make something here."

## What it keeps

One council's file: `~/Documents/Resources/NAME.resources.json` (format `crimson-resources`, version 1).

- **Council:** its name as Planner knows it (so reports match without guessing), its region, and its periods: when
  period 1 began and how long a period is (question 3), numbered as Planner numbers them.
- **Items** (the catalogue): name, unit, kind (material, goods, part, consumable), the Planner product it counts
  towards (by Planner's product id, optional: a part needn't be in the plan), how many periods of use to hold (taken
  from Planner's stock cover when linked), a floor below which it's short, notes. Items are never deleted, only put
  away, so old movements keep their meaning.
- **Places:** stores, warehouses, workplaces, a canteen; each a name and a kind. Workplaces are where things are
  made and used; they're also what a request or a use is "for".
- **Movements** (the ledger): number, date, kind, item, quantity in the item's unit, from and to places, the workplace
  or purpose, the period, a note, and a reversal's reference; then `previous` and `hash`. No person.
- **Equipment:** name, kind, place, what it makes (item and amount per period at full use), condition (working,
  needs repair, out of service since…), upkeep (every N days, or N hours of running where it has a counter; last
  done), and its service log (date, what was done, parts used: those are `used` movements, linked).
- **Requests:** number (R-2026-001, as Council numbers proposals), item, quantity, needed by, for (workplace), reason,
  state, and the decision's reference (a Council motion number, or the authority's note).
- **Settings:** the GnuPG key that signs exports, and the fingerprints of the Planner and Council keys it accepts.

Stock at a place is the sum of the movements there; "lasts" is stock ÷ the item's use over the last three periods
(used plus handed out), shown as "about 2 periods" and never to more precision than the data has.

## Capacity

Planner needs, for each product, how much the council's workplaces can make in a period. Resources works out a
figure and shows its working, and the council states the capacity it reports (question 4):

- **From the equipment:** each working machine's output per period, less the share of the period its planned upkeep
  takes, summed by product. A machine out of service counts nothing until it's back.
- **Stated:** many limits aren't machines (land, a season, a skill). The council can state the capacity with a
  reason, and the equipment's figure stays beside it: "Stated 2,400 t (the harvest); the equipment could make
  3,100 t."

## Screens

The sidebar: **Overview, Stock, Record, Equipment, Requests, Periods**, and at the bottom **Places and items** (the
setup) and **History** (the ledger). One filled accent per screen: the action that matters there.

```
┌ Resources · Ashford ───────────────────────────────────────────────────────────┐
│ Overview      │  3 things are running short                                    │
│ Stock         │  Period 5 · 12 days left · last stocktake 3 days ago            │
│ Record        │  ┌ ITEMS ─┐ ┌ SHORT ┐ ┌ UPKEEP DUE ┐ ┌ REQUESTS WAITING ┐       │
│ Equipment     │  │   42   │ │   3   │ │     2      │ │        1         │       │
│ Requests      │  └────────┘ └───────┘ └────────────┘ └──────────────────┘       │
│ Periods       │  NEEDS ATTENTION                                               │
│               │  ▲ Steel plate        180 t     lasts about half a period [Ask]│
│               │  ▲ Diesel             2,100 l   below its floor of 3,000 l [Ask]│
│               │  ▲ Seed potatoes      4 t       lasts about 1 period      [Ask]│
│               │  ◆ Spinning frame 2   upkeep due today                  [Done…]│
│               │  ● Fabric             more than 3 periods' worth      [Offer…] │
│ Places & items│                                                                │
│ History       │  [ Record ]   Close period 5…                                  │
└───────────────┴────────────────────────────────────────────────────────────────┘
```

- **Overview:** the headline sentence; the figures in the LCD readout; "Needs attention", each line with its own
  next step. When nothing does: "Nothing needs attention. Stock was counted 3 days ago."
- **Stock:** a table (item, on hand, lasts, where, state), searchable, filtered by kind or place; an item opens its
  movements and a small chart of its stock over the periods (`dataviz` rules: one series, the floor as a rule).
- **Record:** "What happened?" (the table above) then a short form: item (type to find), amount and unit, place,
  for which workplace, note. Enter records it and clears the form for the next; the last ten are listed beneath
  with Undo, which records a reversal, not a deletion. A paper-like mode for a delivery note: several lines, one
  Record.
- **Stocktake** (from Stock): choose places, print or show the count sheet in store order, type the counts; the
  differences are listed, each needing a reason, then recorded together as `counted` movements.
- **Equipment:** a card per machine: what it makes, its condition as a word and a badge, next upkeep ("in 6 days"),
  and "Record upkeep…". Out of service asks "since when?" and shows the capacity it takes away.
- **Requests:** asked, agreed, refused, met; "Ask for more…" pre-filled from a shortage; "Send to Council" makes a
  signed record Council takes in as a proposal (as Planner's quotas do).
- **Periods:** each period's figures as Planner will see them. **Close period 5…** checks first, in words ("Stock
  hasn't been counted this period"; "2 movements after the period's end are in period 6"), shows the report and
  the capacity line by line, then signs and saves. A closed period is sealed: later corrections go in the next one,
  as a stock count would.

Empty states invite the first step: a new file opens on Places and items ("Add the places you keep things, then
the things you keep"), with "Start from Planner's products" to take the catalogue from a plan file.

## Files exchanged

| File | From → to | Contents |
| --- | --- | --- |
| `ashford-period-5.report.csv` + `.asc` | Resources → Planner | `council,period,product,produced,depleted,stock`, exactly Planner's report format, one line per linked product |
| `ashford-period-5.capacity.csv` + `.asc` | Resources → Planner | `council,period,product,capacity,basis` (`equipment` or `stated`, and the reason). **Planner needs an import for this** (today capacity is typed in) |
| Planner's quota CSV | Planner → Resources | `region,council,product,unit,quota`, as Planner already exports; shown against stock and capacity |
| `R-2026-004.request` + signature | Resources → Council | a request as a proposal, like `apps/exchange`'s `.quota` record |
| `ashford.items.csv` | either way | the catalogue, so councils in a region can share item names and units |

Planner checks the signature against a key it trusts, as Council does for quotas; an unsigned report still opens in
Planner (as hand-made CSVs do today), marked as unsigned.

## How it's built

- `apps/resources/src/store.vala` (no GTK, unit-tested): items, places, movements, stock by place and period,
  reversals, the ledger chain, and the file.
- `src/period.vala`: a period's figures, Planner's report and capacity lines, closing and sealing.
- `src/equipment.vala`: condition, upkeep due, capacity from equipment.
- `src/exchange.vala`: CSVs in and out; signing and checking through `gpg` (as `apps/exchange/quota.vala`).
- `src/example.vala`: Ashford, from Planner's example economy (its five products, its capacity), with a few
  periods of movements, a machine out of service and one shortage, so the two apps can be shown together.
- `src/window.vala` and the pages; `--example`, `--page NAME` and `--screenshot FILE` as Planner has them.
- Tests: stock and reversals; the chain catching a changed movement; "used" never reaching `depleted`; a period's
  report equal, line by line, to Planner's example report for Ashford; capacity with a machine out of service; the
  round trip Resources → Planner (the report imports into the example plan and its ledger checks out).

## Order of work

1. The file, items, places, Record and Stock, History (the ledger); the example.
2. Stocktake; the Overview.
3. Equipment, upkeep and capacity.
4. Periods: closing, Planner's report and capacity, signed; Planner's capacity import; quotas in.
5. Requests, and sending one to Council.
6. Later: Production takes quotas and stock from here; Atlas's layer shows where resources are (ROADMAP, 3b).

## Open questions for the owner

1. **Who is recorded on a movement?** Recommended: nobody. The place and the workplace or purpose only, with a free
   note. Naming who took stock out would let the ledger be read as a record of a person's use (PRINCIPLES.md, 12).
   The alternative is a role ("store", "canteen"), never a name.
2. **One file per council, or one per organisation with several councils?** Recommended: per council, matching
   Planner's reports; a region's are combined in Planner, as now.
3. **Periods:** set per council (start and length), or one calendar for the whole plan, carried in Planner's plan
   file? Recommended: from the plan, so every council's period 5 is the same weeks.
4. **Capacity:** reported from equipment, or stated by the council with the equipment's figure beside it?
   Recommended: stated, defaulting to the equipment's figure, with the reason kept when they differ.
5. **Losses** (spoilt, broken, stolen): leave them out of Planner's report, or add a `lost` column (Planner's report
   format version 2)? Recommended: add it. Planner then sees waste and can plan for it, rather than it looking like
   lower demand.
6. **Requests:** always a Council proposal, or may a named authority in Resources agree small ones? Recommended:
   as the organisation's adopted rules in Council say, with Resources only carrying the record (it adds no rules of
   its own, as Council doesn't).
7. **Several people keeping one council's stores:** one file on one computer, with signed exports between
   councils (as Council works), or shared editing later? Recommended: one file now; nothing that needs a server.

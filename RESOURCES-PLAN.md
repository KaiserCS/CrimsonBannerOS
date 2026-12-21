# Resources (design, 15 Dec 2026)

The second of Planner's sister apps ([ROADMAP-ARCHIVE](ROADMAP-ARCHIVE.md), 3b): **what there is to plan with.** A council keeps in Resources what it
holds (raw materials, finished goods, spare parts), where it's kept, what comes in and goes out, the equipment its
workplaces make things with and how that equipment is kept up, and what it has asked for. At the end of each period
Resources hands Planner the figures Planner now gets by hand: the council's report (made, handed out, left in stock)
and its capacity. The owner answered the open questions on 15 Dec 2026 (the end of this page); the plan below
follows those answers.

**Status (15 Dec 2026):** step 1 is built in [`apps/resources`](apps/resources/README.md): the file, items, places,
handlers, Record, Stock (with an item's own page), History (the sealed ledger, corrections by reversal) and the
Ashford example, with unit tests. Until Planner's plan file carries the period calendar (step 4), the same calendar
is set in Resources before the first movement. Step 2 followed on 16 Dec 2026: the stocktake (a blind count sheet,
differences with their reasons recorded together, the stocktake kept) and the Overview (the summary, the period
line, and what needs attention with its next step). Step 3 the same day: equipment (condition, upkeep by days or
by hours of running, a service log whose parts are `used` movements) and capacity (stated by the council from a
period on, with the working equipment's figure as the guide). Step 4 the same day: Planner's plan file carries the
period calendar and Resources follows it (products, calendar, region); a period closes with Planner's report
(version 2, with losses) and the council's capacity written as files and signed with GnuPG; Planner checks the
signatures (against its trusted keys, if it lists any), takes in capacity files, and plans for expected losses;
Planner's quotas come back into Resources, set against capacity and stock. Two things are simpler than designed
here: the calendar is equal periods only (not each period's own dates), and Resources reads the plan file again
when asked ("Follow the plan file again"), not on its own when the file changes. Step 5 the same day: requests
(R-2026-001) signed for Council, which takes them in as motions, amended by amount and decided under its own rules,
and signs its decision back. Resources matches the decision to the exact request, and only receipts recorded
against the request change stock; what's still to come is worked out from them. Council also signs decisions back to
Planner, which keeps them beside the proposal; the planners record them, each council one vote, under the plan's own
quorum ([exchange](apps/exchange/README.md#send-a-decision-back)).

Resources records and adds up. It doesn't decide: who gets a surplus, or whether a request is met, is decided as the
organisation's rules say (in Council), and Resources keeps the decision's reference.

## The rules it's built to

- **Things, not people** (PRINCIPLES.md, 12). Every record says what moved, how much, between which places and for
  which workplace or purpose, and who handled it: **whoever handles logistics for the organisation** (answer 1), as
  the organisation names them in its setup (its logistics team, a store, or the organisation itself). Nothing is
  ever added up by handler: no figure, list or report per handler, which keeps a named handler from becoming a
  person's score. Upkeep is due on a machine, not on a mechanic.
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
- **No money.** Prices, costs and budgets are Accounts' ([ROADMAP-ARCHIVE](ROADMAP-ARCHIVE.md), 3b), kept apart because they measure something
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
| Lost, spoilt or broken | `lost`, with a reason | − | **lost** (Planner's report version 2, answer 5) |
| Counted it | `counted` (a stocktake's difference) | ± | nothing |

**Why "used" and "handed out" are apart.** Planner's `depleted` is final demand: what people took. Inputs used up
inside production are already in Planner's input–output table (A); counting them as depleted would count them
twice and inflate the plan. So Resources keeps the two apart from the first movement, and the form says which is
which in a line: "Handed out: to people, a shop or a canteen. Used: to make something here."

## What it keeps

One council's file: `~/Documents/Resources/NAME.resources.json` (format `crimson-resources`, version 1).

- **Council:** its name as Planner knows it (so reports match without guessing), its region, and the plan it reports
  to: the Planner plan file (answer 3) whose period calendar it follows. Periods aren't set in Resources.
- **Handlers:** who handles logistics, as the organisation names them (answer 1); each movement names one. The
  organisation's own file, so it chooses the names; Resources offers "the organisation" as the default.
- **Items** (the catalogue): name, unit, kind (material, goods, part, consumable), the Planner product it counts
  towards (by Planner's product id, optional: a part needn't be in the plan), how many periods of use to hold (taken
  from Planner's stock cover when linked), a floor below which it's short, notes. Items are never deleted, only put
  away, so old movements keep their meaning.
- **Places:** stores, warehouses, workplaces, a canteen; each a name and a kind. Workplaces are where things are
  made and used; they're also what a request or a use is "for".
- **Movements** (the ledger): number, date, kind, item, quantity in the item's unit, from and to places, the workplace
  or purpose, the handler, the period, a note, and a reversal's reference; then `previous` and `hash`. Records
  are searched by item, place, workplace and period, never totalled by handler.
- **Equipment:** name, kind, place, what it makes (item and amount per period at full use), condition (working,
  needs repair, out of service since…), upkeep (every N days, or N hours of running where it has a counter; last
  done), and its service log (date, what was done, parts used: those are `used` movements, linked).
- **Requests:** number (R-2026-001, as Council numbers proposals), item, quantity, needed by, for (workplace), reason,
  state, and the decision's reference (a Council motion number, or the authority's note).
- **Settings:** the GnuPG key that signs exports, and the fingerprints of the Planner and Council keys it accepts.

Stock at a place is the sum of the movements there; "lasts" is stock ÷ the item's use over the last three periods
(used plus handed out), shown as "about 2 periods" and never to more precision than the data has.

## Periods

Periods come from **Planner's plan file** (answer 3), so every council's period 5 is the same weeks. Planner's plan
gains a period calendar (when period 1 begins, and each period's length, or each period's dates where they differ),
set in Planner and kept in the plan file. Resources is pointed at that plan file once; it reads the calendar and
the products from it, and reads it again when asked (**Follow the plan file again**). Where the plan file lives on another computer, the
planner sends it (or a signed copy of its calendar), and Resources takes the new one in. Until a plan file is
chosen, Resources records movements with their dates and puts them in periods once it has the calendar.

## Capacity

Planner needs, for each product, how much the council's workplaces can make in a period. **The council states it**
(answer 4); Resources works out a figure from the equipment as a guide, and shows its working:

- **Stated:** the capacity the council reports, with its reason when it differs from the equipment's. Many limits
  aren't machines (land, a season, a skill): "Stated 2,400 t (the harvest); the equipment could make 3,100 t."
  A new period starts with the last period's statement, so nothing has to be retyped.
- **From the equipment, as a guide:** each working machine's output per period, less the share of the period its
  planned upkeep takes, summed by product. A machine out of service counts nothing until it's back, and the
  Overview says when the stated capacity is above what the working equipment can make.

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
- **Requests:** asked, sent, agreed, refused, met; "Ask for more…" pre-filled from a shortage. A request is decided
  as the Council's adopted rules say (answer 6): "Send to Council" makes a signed record Council takes in as a
  proposal (as Planner's quotas do), and Council's rules decide it, by a named authority or by vote. Resources
  adds no rules of its own and doesn't decide requests itself; it records the decision with its reference
  (Council's motion number) when it comes back.
- **Periods:** each period's figures as Planner will see them. **Close period 5…** checks first, in words ("Stock
  hasn't been counted this period"; "2 movements after the period's end are in period 6"), shows the report and
  the capacity line by line, then signs and saves. A closed period is sealed: later corrections go in the next one,
  as a stock count would.

Empty states invite the first step: a new file opens on Places and items ("Add the places you keep things, then
the things you keep"), with "Start from Planner's products" to take the catalogue from a plan file.

## Files exchanged

| File | From → to | Contents |
| --- | --- | --- |
| `ashford-period-5.report.csv` + `.asc` | Resources → Planner | `council,period,product,produced,depleted,stock,lost`: Planner's report format version 2 (below), one line per linked product |
| `ashford-period-5.capacity.csv` + `.asc` | Resources → Planner | `council,period,product,capacity,basis,note` (`equipment` or `stated`, and the reason). Planner takes it in as it takes reports (built in step 4) |
| `ashford-period-5.needs.csv` + `.asc` | Resources → Planner | `council,period,request,product,unit,amount,due,delivered,cancelled[,kind,note]`, delivered and cancelled as totals to date (needs file version 1). Resources writes it when it closes a period, with each request Council agreed for an item linked to a Planner product |
| Planner's quota CSV | Planner → Resources | `region,council,product,unit,quota`, as Planner already exports; shown against stock and capacity |
| `R-2026-004.request` + signature | Resources → Council | a request as a proposal, like `apps/exchange`'s `.quota` record |
| `ashford.items.csv` | either way | the catalogue, so councils in a region can share item names and units |

Planner checks the signature against a key it trusts, as Council does for quotas; an unsigned report still opens in
Planner (as hand-made CSVs do today), marked as unsigned.

**Planner's report, version 2** (answer 5): an optional seventh column, `lost`: what was lost, spoilt or broken in
the period. Version 1 files (six columns) still open, with nothing lost. In Planner, losses are smoothed like
demand and added to what's needed, so a product that's often spoilt is planned with that in mind instead of
looking like lower demand; the Plan page shows them as their own line ("expected losses"). The ledger seals the
new column with the rest, and version 1 reports already in a ledger still check out. Planner's `engine.vala`
changes need their own worked example in its tests before they're used.

## How it's built

- `apps/resources/src/store.vala` (no GTK, unit-tested): items, places, movements, stock by place and period,
  reversals, the ledger chain, and the file.
- `src/period.vala`: following the plan file, a period's checks, Planner's report and capacity lines, closing, and
  quotas in.
- `src/equipment.vala`: condition, upkeep due, capacity from equipment.
- `apps/exchange/signed.vala`: detached signatures through `gpg`, shared by Resources (signing) and Planner
  (checking), as `apps/exchange/quota.vala` is shared by Planner and Council.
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
4. Periods: closing, Planner's report and capacity, signed; quotas in. In Planner: the period calendar in the
   plan file, the capacity import, and report version 2 with losses.
5. Requests: sending one to Council, and its decision back.
6. Later: Production takes quotas and stock from here; Atlas's layer shows where resources are ([ROADMAP-ARCHIVE](ROADMAP-ARCHIVE.md), 3b).

## The owner's answers (15 Dec 2026)

1. **Who is recorded on a movement?** Whoever handles logistics: the organisation in question names them. A movement
   names its handler, from the organisation's own list, defaulting to the organisation; nothing is ever totalled
   by handler (PRINCIPLES.md, 12).
2. **One file per council, or per organisation?** Per council, so it fits Planner's reports without joining.
3. **Periods?** From Planner's plan file: Planner's plan gains the period calendar, and Resources follows it.
4. **Capacity?** Stated by the council, with the equipment's figure shown as a guide.
5. **Losses?** Yes: a `lost` column, Planner's report format version 2, and Planner plans for expected losses.
6. **Requests?** Decided as the Councils' adopted rules say, through Council; Resources only carries the record.
7. **Several people?** One file per council works; nothing that needs a server.

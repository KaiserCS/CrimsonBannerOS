# Planner

[Implementation guide](PLAN.md) · [Shared planning workflow](../PLANNING-SUITE.md)

Crimson Banner OS's planning app, in Software's Crimson Banner tab (`crimson-planner`). It's an advisory **Economic
Planning Algorithm**, after *The Economic Structure*. It proposes quotas from what local councils report, and councils
decide. Every figure is plain arithmetic that a council can trace back to the reports. Nothing goes over the network.

[Exchange a signed quota proposal between Planner and Council](../exchange/README.md).

## Simple and advanced views

Planner opens in its **simple view**, for anyone. One page, "This period", goes through a period in the order it
happens: hand in the councils' reports, check what stands out, decide each product (agree, change or reject Planner's
figure), send each council its share, and close the period. A closed period shows what was reported and decided,
with nothing left to change; correcting it is done in the advanced view. "How it works" explains the process without the arithmetic. The
**advanced view** has every figure, table and setting described below. The switch is at the bottom of the sidebar,
and Planner remembers the choice (`~/.config/crimson-planner/view`). Decisions made in either view are the same
decisions.

## How a plan is worked out

The three steps follow the document's computational logging, sorting and execution.

**1. Logging.** Each local council reports, per product, what was made, what people took out of stock (sold or handed
out: the period's final demand) and what's left in stock. A report is a CSV file
(`council,period,product,produced,depleted,stock`, `lost` in version 2 and [split stock](../exchange/README.md#stock-and-availability) in version 3); one file can
hold a whole region's. Every report is sealed in the
**verification ledger** as it's taken in: a SHA-256 of its figures, chained to the entry before it. A report changed
later no longer matches its entry, and an entry changed or removed breaks the chain. A version 2 report's losses are
sealed only where there are any, so version 1 reports already in a ledger still check out.

**2. Sorting.** For each product, across all councils:

- **Turnover** = depleted ÷ the average stock held. Against its target (1 ÷ the periods of stock to hold), it's the
  product's shadow price: *running short* above the target band, *overstocked* below it.
- **Expected demand** is depletion smoothed with the periods before (exponential smoothing,
  `E = α·depleted + (1 − α)·E_previous`): the document's "inference from previous entries".
- **Final demand** = expected demand + (the stock to hold − the stock left) ÷ the correction periods. That's what's
  needed next period, with short stock made up and surplus run down. **Expected losses** (what was lost, spoilt or
  broken, smoothed the same way) are added to it: what's lost has to be made as well. The Plan page shows them under
  expected demand. **Outstanding needs** (below) are added after that, once.

**Needs.** The Needs page keeps what councils have asked for, by request: its reference, council, product, amount,
the period it's due and its kind (essential, recurring, replacement, maintenance, reserve, expansion or seasonal),
with what's been delivered and cancelled against it to the end of each period. What's still owed is the amount less
both. A need counts in the plan for period t + 1 when it's known by the end of period t, due by t + 1 and still owed,
and isn't ticked **In usual use** (part of what people already take out, which expected demand counts). Delivered and
cancelled are running totals, so taking the same file in again changes nothing: 1,000 asked for and 700 delivered
adds 300, never 1,300. "How was this calculated?" shows it as its own step.

**Planned against actual.** Open **Advanced → Results** and select a period. Planner
lists missing councils and essential shortages first. Each comparison uses one
product's unit. The difference is actual minus planned.

| View | Planned | Actual |
| --- | --- | --- |
| Production | The quota in force for this period | What councils made. Quota met is made divided by a positive quota. |
| Handouts | Expected final use saved at the previous close | Reported final use. Shortages can limit what people receive. |
| Extra requests | The outstanding balance due by this period at the previous close | Requests on record due by this period, less earlier deliveries and all cancellations through this period. |

Extra requests exclude those marked **In usual use**. For example, 75 t requested
with 60 t delivered before this period leaves 15 t planned. If 3 t are cancelled
and another 7 t requested for this period, the requirement is 19 t. Deliveries
during this period help meet those 19 t. The table below shows deliveries, losses,
current capacity and outstanding quantities. A capacity gap leaves the quota in force.

While councils are still reporting, Planner labels partial production and handouts
and withholds differences and percentages. A dash indicates an unavailable figure
or a reason that does not apply. A zero quota allows a difference but no percentage.
If the unit has changed since the close, check the product before comparing it.

For a nonzero difference, choose a **Reason** only when the cause is known.
Reasons describe conditions such as equipment availability or changes in requests.
Planner accepts no names or free text here. The selection applies to one product,
measure, period and pair of figures. A corrected quantity needs a fresh review.
Choose **No reason recorded** to clear the selection before closing.

Open explanations live in the plan's optional `varianceReasons` list. Closing moves
them into the sealed figures alongside the forecast for the next period and the
current extra requirement. Corrections follow the usual reopening procedure.
Changing the smoothing setting later leaves the saved forecast intact. Older
closings without a saved forecast show a dash. Their seals and the exchange files
are unchanged. Older versions of Planner may discard reasons for open periods
when saving the plan.

**Closing a period.** At the bottom of the Results page, a period whose councils have all reported is closed by
the council or committee named. Periods close in order. Closing seals the period's figures as they stand: each
council's report, every product's quota that stood and the one decided for the next period, and every need's
delivered and cancelled. After that, a recount, a decision or a need's figures for the period are refused, and the
period picker marks it closed. Products left undecided keep their last enacted quota, which the page mentions
first. A council with reports in a closed period can't be renamed. To correct a close, the latest closed period is
reopened by a named group, saying what's being corrected. Closing it again records that correction and every figure
that changed ("Steel, made: 75 → 79"), and the earlier closing stays on record. Closings and reopenings are kept in
order in the plan file (`"closings"`), each sealed with the one before, as the ledger is. A record changed afterwards,
or a report that got into the ledger for a closed period, is shown on the page. Figures that can still change after a
close, such as capacity, are listed against what they were at the close.

**3. Execution.**

- **Need:** Leontief's input–output model, `x = (I − A)⁻¹ d`. A says how much of each product making one unit of
  another uses up, so x is what every sector must make to meet final demand *and* each other's inputs. The economy
  must be productive: A's largest eigenvalue under 1.
- **Labour per unit:** `v = l (I − A)⁻¹`, the hours each product takes, directly and through its inputs (labour-time
  accounting).
- **What fits:** a product over its councils' combined capacity has its own final demand cut until it fits. If labour
  falls short, the whole plan is scaled to the hours there are. The proposal is what fits, and the rest shows as a
  shortfall.
- **Recounts:** a council's report far from its own history (three periods at least) or from its peers that period
  (four councils at least) is flagged for a recount. "Far" is robust deviations, using the median and the median
  absolute deviation, with a floor of 10% of the median, so ordinary growth isn't flagged. A report that no longer
  matches the ledger is flagged too.
- **Advisory, not authority:** every quota is a proposal until a council **ratifies**, **amends** or **rejects** it
  (rejected: the last enacted quota stands). A **major shift** needs a quorum of votes in favour. That's a change from
  the last quota enacted beyond the threshold (10% by default), or a first quota.
- **Down to councils:** enacted quotas are shared among the local councils in proportion to their capacity, region by
  region. They're exported as one CSV per council, ready for its workplaces.

**How was this calculated?** Every product, in the simple view and on the Plan page (**How?**), opens a window that
explains its proposal from its own figures: first in a few sentences, then step by step (what was reported, what
people will need, what has to be made, what fits, and the change from the last enacted quota), each figure with the
sum that gives it, and each council's report it was added up from. Nothing is guessed. A capacity or an earlier
quota nobody gave is "not known", never 0, and where the figures can't say why a proposal is below what fits, the
explanation says so rather than naming a cause. It reads the plan and changes nothing, and closes when the figures it
explains change (`src/trace.vala`, `src/explain.vala`; the `/explain` test).

**Explain locally** is a pilot of the [Local AI plan](../../LOCAL-AI-PLAN.md), at the foot of that window. With
[Models](../models/README.md), llama.cpp and a model installed, a model on this computer puts the same figures in its
own words, on Models' answer sheet in a serif. It's given the step-by-step figures by name and three yes or no facts
(**What the model is given** lists them), never the product's name, its unit or the councils, and it sends nothing
anywhere. Where it refers to a figure, Planner puts in its own; a finished answer that refers to a figure it wasn't
given, or writes a number of its own, is set aside and Planner's explanation shown in its place. A reference that
checks out doesn't make the sentence true, so the sheet says to check it against the steps. It works on any plan
where Models keeps the model in its sandbox, with no network and none of your files (bubblewrap); without the
sandbox, only on the example economy, unchanged, and it says why. Without Models it says how to get it, and nothing
else changes. Closing the window stops the model (`src/local.vala`, `src/local-panel.vala`, `../models/client/`; the
`/explain-locally` test and the helper client's test, against [a stand-in helper](test/fake-helper.py)).

**Copilot** (advanced view) is the same model as an optional hands-on planner and advisor, under the same rules
([Local AI plan](../../LOCAL-AI-PLAN.md#planners-copilot)). It reads this period's figures for the whole plan: each
product's name, unit and figures, and the plan's settings, never the councils' names, their reports or the ledger
(**What the model is given** shows it all). **Ask about this plan** answers a question, or says what needs attention,
with Planner's figures put in where it refers to them; an answer that refers to anything else or writes a number of
its own is set aside. A further question carries on from the answers before it, until **Start again** or a change to
the plan. **Draft a note** writes a short note on the period's proposals for the councils, under the same check; the
planner edits it and copies or saves it as text. Planner sends it nowhere, and it's no part of a signed proposal. **Suggest changes** drafts up to five changes to the plan's own planning choices: a product's
stock cover, the smoothing, the normal turnover band and the correction periods. It can't draft anything the
councils state (capacity, labour, what each product takes), their reports, the rules they decide by (major shift,
quorum), decisions, signatures or the ledger. Planner checks each draft (a product it was given, a value it takes, a
real change, a reason that refers only to figures it was given), works out on a copy of the plan what it would do to
this period's proposals, and shows that beside it. The planner applies a draft or dismisses it, one at a time, and can
undo what they applied; an applied change is the planner's own, as one made by hand is. Answers and drafts are marked
out of date when the plan or the period changes some other way. Without Models, a model, llama.cpp or the sandbox,
the page says what's missing (`src/copilot.vala`, `src/copilot-page.vala`; the `/copilot` test; CI draws
`planner-copilot.png`, `planner-copilot-note.png` and `planner-copilot-drafts.png` with the stand-in helper).

Where the document speaks of A.I., Planner uses these transparent methods instead, so that every quota can be
explained to the council deciding it. Encrypting plan files is left for a later version.

### Compare a planning scenario

In **Advanced → Results**, choose the reporting period and expand **Compare a
planning scenario**. Try 150% to increase every product’s reserve cover by half.
Enter available labour hours, including zero, or clear the field to remove the
labour limit. Select **Compare** to recalculate the next period’s proposals.

Both runs use private copies of the current plan, including the current capacity
estimates. Even when viewing a closed period, this compares calculations under
today’s settings. The original decision remains in Results. Compare the hours,
binding limits, target stock, gross output required, proposed output and remaining
production gap for each product in its own unit. The gap includes intermediate
inputs and cannot measure undelivered essential requests on its own.
Select a product and set an optional ceiling on its gross output. Zero
simulates an outage. A ceiling can tighten a reported limit but cannot increase
it. Use an energy product for energy constraints. Additional demand is a
one-period increment in the product’s unit. Essential coverage is the amount
of outstanding essential requests due by the next period that could be met
after inputs for the fitted output, expected losses and target reserves. Other
competing uses may reduce it. No delivery or priority decision is recorded.

Name the trial and choose **Save comparison**. Reopen the text file from the
same reporting period and exact original plan using **Open saved comparison**.
The original plan is still required. Planner reads the assumptions and recalculates
the figures. Keep a copy of the source revision. For Council, use **Sign for Council**
and review the [signed comparison](../exchange/README.md#scenario-evidence).

### Review closed periods

Under Results expand **Review closed periods and persistent needs**. The comparison
uses standing, intact closes with matching units, recorded quotas and production.
It lists reported capacity issues, recorded reasons, council responses and the next
period’s gap when comparable. A change in the gap alone cannot establish cause.
Repeated outstanding balances are shown by council and product without summing the
same request across periods.

## Files

If another window changed the file, [review both versions](../PLANNING-SUITE.md#when-another-window-changes-a-file).
After a failed save or crash, [recover a separate copy](../PLANNING-SUITE.md#recover-an-interrupted-save).

- Planner still opens older C# and Vala plans with a `products` array and
  no header. The next save adds `"format": "crimson-planner"` and `"version": 1`.
  The header stays outside the data used to identify saved scenarios. Planner
  and Resources both reject incomplete headers and unsupported versions.
- If the plan named on the command line cannot be opened, Planner stops before
  importing reports. With no filename, Planner tries the newest plan. If that
  file is unreadable, Planner shows a warning and an example that stays unsaved
  until edited. With `--take-in`, Planner stops instead so the reports cannot
  be applied to the fallback example.
- Plans are saved after every change to `~/Documents/Plans/NAME.plan.json`: the one file every report is compiled
  into, with the ledger, the decisions, the proposals exported (`exports`) and the councils' decisions taken in
  (`answers`).
- Reports can be dropped on the window, chosen with "Choose report files", or put in `~/Documents/Plans/Reports`. Reports → "Write a blank
  report form" writes one to fill in.
- [Review import](../exchange/README.md#review-an-import) shows the incoming figures,
  what they replace and the recalculated proposals for the selected and latest
  periods and any open proposals already sent. **Apply changes** saves the file
  as a whole. Existing decisions stay in force. **Reports → Import history**
  shows the sources and references. An identical report adds no ledger entry.
- **Capacity** files from Resources (`council,period,product,capacity[,basis,note]`) are taken in the same ways: each
  council's latest line per product becomes its capacity (Councils). The plan saves the imported period in
  `capacityPeriods`. Older lines and conflicting figures for the same period are flagged. Identical repeats
  do nothing. Clearing a capacity in Councils also clears its imported period. Older plans start tracking
  periods on the next import.
- **Signatures:** a file with a signature beside it (`FILE.asc`, as Resources writes) is checked with GnuPG before it's
  taken in, and a file changed after signing is refused. Economy → Trusted keys lists the fingerprints that may sign;
  with any listed, unsigned files and other signers are refused. Each report shows who signed it, if anyone.
- **Periods:** Economy → "Period 1 begins" and "Days in a period" give the plan a calendar (`"calendar": {"start",
  "days"}` in the file), so every council's period N is the same weeks. Resources follows it from the plan file.
- **Councils' decisions:** "Export for Council…" writes a signed `.quota` file, and the plan keeps its reference.
  When a council sends back its signed decision (`.decision`, from Council), dropping it on the window checks it.
  The decision is kept beside the proposal in Plan only if it's for this plan and answers a proposal the plan
  exported. Its unit must match the current product. It's refused if it's been taken in before,
  if a trusted key didn't sign it, or if it's a second decision
  from the same council that doesn't name the first. It enacts nothing. "Record the councils' decision" records the
  amount most councils adopted, each council one vote, and the plan's quorum still applies to a major shift.
  Only replies to the latest distinct proposal exported for that product and period count. Earlier replies
  stay in the file. Sending an identical proposal again leaves the tally unchanged.
- **Needs** files (`council,period,request,product,unit,amount,due,delivered,cancelled[,kind,note]`, version 1;
  delivered and cancelled are totals to date) are taken in the same ways, after a preview. A line is refused, with the
  reason, if its council or product isn't in the plan, its unit isn't the product's, more is delivered and cancelled
  than asked for, its kind isn't known, its amount, product or due period changed (a changed request needs a new
  reference), it gives other figures for a period already held, or a running total falls. Lines already held are
  duplicates, and a snapshot older than one held is obsolete; neither changes anything. Needs are kept in the plan
  file (`"needs"`), with where each figure came from. A reference is the council's own: two councils can each have
  an R-2026-001. Resources writes this file when a council closes a period (see its README).
- `crimson-planner --take-in FILE` takes in a report, capacity, needs or decision file as dropping it on the window does.
- Quotas are exported to `~/Documents/Plans/Quotas/PLAN/for-period-N/`, where N is the period the
  target applies to. A decision in period 2 produces `quotas-period-3.csv` and council files such as
  `Northern Region/quotas-period-3-Ashford.csv`. Keep the period in the filename for Resources.
  [Re-export older allocations](../exchange/README.md#return-enacted-allocations-to-resources)
  before distribution.

An example economy is included, with five sectors, two regions and four periods. The last period has one report
deliberately out of line, to show a recount.

## Building

Planner 2.0 is written in Vala and GTK 4, on Crimson Banner's GTK theme (`crimson-gtk/`). Version 1 was C# and
Avalonia. Plans made with version 1 open, and their ledgers still check out.

- `src/plan.vala`: the plan and its file.
- `src/ledger.vala`: the ledger.
- `src/engine.vala`: the arithmetic.
- `src/decisions.vala`: the councils' decisions.
- `src/csv.vala`: the files councils send and receive.
- `src/example.vala`: the example economy.
- `src/window.vala` and `src/simple.vala`: the window.

`test/unit.vala` checks the arithmetic against examples worked by hand. It also tests the ledger, the decisions and
the files, and opens a plan written by version 1.

```bash
sudo pacman -S --needed vala gtk4 json-glib meson ninja gnupg
apps/planner/build.sh && apps/planner/build/crimson-planner --example   # the example; nothing saved
meson test -C apps/planner/build                                        # the engine's tests
tools/publish-app.sh apps/planner                                       # build, sign and publish it to Software
```

`--page NAME` (and `--period N`) starts on a page, `--explain PRODUCT` opens "How was this calculated?" for a
product (by its ID), `--explain-locally` with it asks the first local model at once (`CRIMSON_MODELS_HELPER` names a
stand-in helper), and `--screenshot FILE` draws the window (or that one) to a PNG, for CI.

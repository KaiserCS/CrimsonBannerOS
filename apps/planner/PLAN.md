# Planner implementation guide

**Goal.** A planner can see what is missing, trace a proposed quantity to its
inputs, compare alternatives and determine whether the enacted plan met needs.

Read the [suite guide](../PLANNING-SUITE.md), [current behaviour](README.md)
and [signed proposal contract](../exchange/README.md). Planner already calculates
requirements, records decisions and exports proposals. Unchecked items below are
proposed work. Preserve both simple and advanced views.

## 1. Start with the period and next action

- [x] Add a period calendar to [plan.vala](src/plan.vala): when period 1 begins and
  one length for every period. (16 Dec 2026, the `/calendar` test.)
- [ ] Preview dates before applying them to a legacy plan. Add calendar revisions,
  stable product mappings and periods of different lengths. Test boundary dates,
  renamed products and reopening old files.
- [ ] In [simple.vala](src/simple.vala) show the organisation, period, expected
  versus received reports, outstanding decisions and a **Continue planning**
  action. Link every warning to its source. Distinguish missing, stale, disputed
  and explicitly zero reports. Show provisional calculations as provisional.
- [ ] Derive the period stage from underlying records. Progress from draft through
  collection, calculation, review, decision, execution, reconciliation and closure.
  Flag incomplete or superseded revisions separately. Keep each product's state
  distinct when only some proposals have decisions.
- [ ] Guide setup through catalogue mapping, participating councils, calendar,
  opening stock, capacity and needs. Save drafts. Permit manual use without
  Resources and Council installed.

**Check:** opening a partially reported period identifies the missing council
and next action without requiring the advanced view. A missing report cannot
silently reduce an estimate to zero.

## 2. Make needs and supply comparable

- [x] In [csv.vala](src/csv.vala) and [ledger.vala](src/ledger.vala), accept
  [version 2 reports and capacity](../../RESOURCES-PLAN.md#files-exchanged).
  Six-column reports keep their original hashes and default losses to zero.
  Preserve clearly marked unsigned manual imports. A bad signature must never
  fall back to unsigned acceptance.
  (16 Dec 2026, the `/losses` and `/capacity-import` tests and `apps/exchange/test.sh`.)
- [ ] Add **Needs** with request ID, amount, unit, period due, accepted deliveries,
  cancellations, outstanding balance, stockout duration and source. Separate
  essential needs, recurring use, replacement, maintenance, reserves, expansion
  and seasonal estimates from intermediate requirements.
  *17 Dec 2026: done apart from stockout duration ([needs.vala](src/needs.vala),
  the Needs page, the `/needs` test). Needs are final demand only; intermediate
  requirements stay with the input–output step.*
- [ ] Show how consumption, requests and forecasts overlap. Let users confirm
  whether an outstanding request is already included before carrying it forward.
  *17 Dec 2026: the confirmation is the Needs page's "In usual use"; the overlap
  isn't shown yet, and overrides keep no baseline.*
  Smooth losses separately and add them once. Preserve the baseline forecast
  and the reason for each override.
- [x] Preview changed stock, confirmed capacity and affected proposals before
  committing imports. A new report makes dependent calculations stale.
  *28 Dec 2026. [Import reviews](src/imports.vala) compare a private copy with
  the current plan. The [tests](test/unit.vala) cover conflicting rows, stale
  reviews, failed writes and replays after reopening.*

**Check:** 1,000 requested and 700 delivered leaves 300 outstanding even if
inventory was exhausted. Reimporting the request cannot raise demand to 1,300.

## 3. Explain the calculation before asking for approval

- [x] Expose a calculation trace from [engine.vala](src/engine.vala). Reuse it in
  [window.vala](src/window.vala) for **How was this calculated?** Show source
  reports, expected demand, reserve correction, expected losses, intermediate
  inputs, gross need, available capacity, labour adjustment and proposed target.
  Include units, rounding and the mathematical details on demand.
  (16 Dec 2026: [trace.vala](src/trace.vala) and [explain.vala](src/explain.vala),
  from the simple view and the Plan page; the `/explain` test covers the
  LOCAL-AI-PLAN worked example, unknown capacity, labour scaling and the
  example's sums. CI draws it as `planner-explain.png`. Its foot holds the
  [local AI pilot](../../LOCAL-AI-PLAN.md#3-pilot-planner-with-example-data),
  **Explain locally**, for any plan when Models can make its sandbox and for the
  example economy otherwise: [local.vala](src/local.vala),
  [local-panel.vala](src/local-panel.vala), drawn as `planner-explain-locally.png`.)
- [x] An optional copilot, adopted by the owner on 16 Dec 2026: a model on this
  computer answers questions about the plan and drafts changes to its own settings
  (stock cover, smoothing, turnover band, correction periods), each checked,
  previewed and applied or dismissed by the planner. Since 23 Dec 2026 it takes follow-up
  questions and drafts a note to the councils for the planner to edit. See the
  [Local AI plan](../../LOCAL-AI-PLAN.md#planners-copilot). ([copilot.vala](src/copilot.vala),
  [copilot-page.vala](src/copilot-page.vala), the `/copilot` test; CI draws
  `planner-copilot.png` and `planner-copilot-drafts.png`.)
- [ ] Call turnover relative to its target **relative scarcity**. Reserve
  **shadow price** for a marginal value from an actual optimisation model.
- [ ] Under **Constraints**, show required, available and missing quantities,
  affected products and feasible actions. Show every evidenced constraint.
  Never infer the cause of an unexplained residual from one capacity figure.
- [x] Compare with the last enacted target. In [decisions.vala](src/decisions.vala)
  match a returned decision to the exact proposal. Recalculate amendments and
  check the existing major-shift quorum separately. Rejection retains the last
  enacted quota where one exists. No signed decision can silently rewrite a plan.
  The `/council-answers` test covers `take_answer` and `from_answers`. The
  [offline exercise](../exchange/ashford.vala) checks the 5 t gap, a second vote
  and the reviewed revision to 80 t.

**Check:** cover the 90 → 85 t amendment and 80 t constraint in the
[Ashford exercise](../PLANNING-SUITE.md#ashford-acceptance-exercise).
Add worked arithmetic cases in [unit.vala](test/unit.vala) before changing the engine.

## 4. Compare alternatives and close the period

- [ ] Fork a scenario from a named revision. Adjust supply, labour, reserve,
  delivery dates or production methods without writing to the official ledger.
  Compare shortages, essential coverage, labour hours, energy and reserves.
  Preserve assumptions when exporting a scenario for Council review.
  [Comparisons](README.md#compare-a-planning-scenario) now save assumptions for
  an exact source revision, vary labour, reserve cover, demand and a product
  ceiling, and sign the result for Council. Energy can be a product. Separate
  delivery calendars and alternative production methods remain open.
- [x] Show approved, produced, accepted, required, lost and outstanding by product.
  Record reasons for variances and compare forecasts with actual requirements.
  *28 Dec 2026. [Results](src/results.vala) compares production with the enacted
  quota, handouts with expected use and additional requests with the balance
  planned at the previous close. Essential shortages remain separate. The
  [tests](test/unit.vala) cover missing data, separate units, old closings,
  corrections and recorded reasons (`/variances`, `/ashford`).*
- [x] Carry unresolved requests once into the next period. Keep closed plans
  inspectable. Require a linked correction and review before revising a close.
  *17 Dec 2026: done: carrying once (`/needs`, `/ashford`); closing a period,
  sealed and inspectable, and revising a close by reopening it with a named
  correction, then recording what changed (`src/closing.vala`, `/closing`).
  The review is the list of changes shown before closing again, not a separate
  sign-off.*

**Later.** Trial alternative recipes manually before introducing optimisation.
Model yield, recycling, quality, equipment, lead times, maintenance and investment.
Compare results against fixed examples. Require explicit human approval of priority
weights. Follow the [local AI pilot](../../LOCAL-AI-PLAN.md) only after deterministic
explanations work. Planner must remain fully usable without Models.

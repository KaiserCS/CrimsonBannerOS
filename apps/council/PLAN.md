# Council implementation guide

**Goal.** A participant can understand a proposal, consider alternatives under
the organisation's adopted rules and return an exact, verifiable outcome
without retyping quantities or disclosing ballots.

Read [current behaviour](README.md), the [suite guide](../PLANNING-SUITE.md)
and [version 1 quota exchange](../exchange/README.md). Council already imports
signed proposals, records amendments and decisions and produces minutes.
Since 16 Dec 2026 it also takes in signed Resources requests, amends imported
motions by amount, and returns signed decisions to Planner and Resources. Their
return paths are in the [exchange guide](../exchange/README.md#send-a-decision-back).
The work below extends the existing process.

## 1. Make proposals readable before submission

- [x] In [window.vala](src/window.vala) show origin, period, product, unit,
  proposed target and verification details together. Link to the original
  record. Let the secretary cancel or review before creating a motion.
  *28 Dec 2026. [Signed import reviews](src/imports.vala) show related motions
  and key changes. New imports retain the signed original for rechecking.
  [The exchange tests](../exchange/test.vala) cover reopening and duplicates.*
- [ ] When supplied, show the previous target, absolute and percentage changes,
  reason, material, energy and labour requirements, shortages, alternatives and
  consequences of rejection. Mark absent evidence as unavailable. A zero
  baseline has no percentage change.
- [ ] The current eight-line quota record lacks most supporting detail.
  Show separately supplied material with its own provenance. For new signed
  fields design a versioned extension with Planner. Keep old records readable.
- [ ] Group pending items by period and origin. Highlight revised, deferred,
  contested and unanswered items. Show the responsible next action and deadline.
  Avoid turning a missing report or unverified attachment into an endorsement.

**Check:** importing a valid old proposal shows only known facts. An unfamiliar
signer, mismatched period or obsolete revision requires review. Cancelling
leaves no motion. Reimport after reopening creates no duplicate.

## 2. Preserve adopted rules and record the exact resolution

- [ ] Reuse [rules.vala](src/rules.vala), [model.vala](src/model.vala) and
  [organization.vala](src/organization.vala). Keep the adopted rule version
  and electorate snapshot. Preserve proxy, abstention, tie and quorum behaviour.
  A named authority's decision must never be described as a member vote.
- [x] Compare original and amended terms side by side. Record quantity changes
  as structured values with units as well as the resolution text. Never infer a
  binding amount from free text. Decide amendments before the main motion.
  (16 Dec 2026: an imported motion's page shows "Proposed" and "Stands at", and
  `amend_amount` keeps the figure; see the `/figures-back` test.)
- [ ] Distinguish adoption, rejection, withdrawal, deferral and referral for
  information. A missing quorum or unresolved challenge cannot generate a final
  approval. Preserve recounts, challenges and superseding revisions.
- [ ] Keep minutes and exchange evidence aligned through [minutes.vala](src/minutes.vala).
  Preserve revisions. Do not introduce new thresholds, voting rights or a
  requirement for minutes approval without an adopted rule.

**Check:** for a proposed 90 t amended to 85 t, passing the amendment alone
does not adopt 85 t. Exercise both voting and named-authority paths.
Test rejection, deferral and a recount changing the outcome.

## 3. Return a signed decision

- [x] Define a decision record in [exchange](../exchange/README.md) with the
  receiving app. Bind it to the original signed proposal's digest, issuer,
  intended recipient, motion ID, period, product, unit, final terms, outcome,
  decision method, rule version and revision. Reference the prior outcome
  when superseding it. Specify exactly which bytes are signed and hashed.
  (16 Dec 2026: [the decision record](../exchange/README.md#send-a-decision-back),
  `apps/exchange/records.vala`.)
- [x] Preview the minimum necessary information before signing. Keep original
  signed files. Exclude ballots, attendance lists, contact information, private
  discussion and unrelated attachments. A signature does not encrypt content.
  (16 Dec 2026: "Sign the decision for…" previews the decision in words, and the
  `/figures-back` test checks that no names reach the record.)
- [ ] Ensure Planner accepts each effective outcome once. **One council's member
  vote is never a count of multiple councils.** Planner applies its own quorum
  and recalculates feasibility. Display a returned constraint for reconsideration
  without silently editing adopted terms. (16 Dec 2026: Planner takes each decision
  in once, counts each council as one vote and applies its own quorum. Showing a
  returned constraint is still to do.)
- [ ] Reuse this process for Resources requests. Match the request ID, quantity,
  unit and period. Keep approval separate from actual procurement or delivery.
  Retain a manual route if the other application is unavailable. (16 Dec 2026:
  requests are matched by reference, which binds number, quantity, unit and period,
  and only receipts change stock. Recording a decision by hand in Resources is still
  to do.)

Extend [Council tests](test/unit.vala) and the [exchange harness](../exchange/test.sh).
Run the [Ashford exercise](../PLANNING-SUITE.md#ashford-acceptance-exercise) with
a changed digest, wrong recipient, stale decision, repeat import and cancelled
export. Reopen the files and verify the history and effective decision. Inspect
exports for unintended personal data.

## 4. Optional help from a local model

- [x] Explain a motion in plain words, and draft agenda items from chosen proposals, as the
  owner asked on 23 Dec 2026. The [local AI plan](../../LOCAL-AI-PLAN.md#council) sets what a
  model is given and may do. ([local.vala](src/local.vala), [local-panel.vala](src/local-panel.vala), the `/local-given`,
  `/local-explained` and `/local-agenda` tests; CI draws `council-explain-motion.png` and `council-draft-agenda.png`.)
- [ ] Check it with Orca and in small windows, and ask volunteers whether an explanation helped
  or misled them. Collect no automatic usage data.

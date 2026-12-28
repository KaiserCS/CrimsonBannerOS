# Planning suite implementation guide

**The three apps now exercise a complete offline period together.** Start with
[Planner](planner/PLAN.md), [Resources](resources/PLAN.md)
or [Council](council/PLAN.md) for app-specific tasks. This page owns shared
terminology, handoffs and acceptance tests. Read [agent guidance](../AGENTS.md)
and the [roadmap](../ROADMAP.md) first. Preserve the decisions in
[Resources' design](../RESOURCES-PLAN.md) and the [existing exchange format](exchange/README.md).
Raise conflicts for review before changing a format or governance rule.

## One cycle, three independent applications

| User question | Authority | Next action |
| --- | --- | --- |
| What do we have and what can we make? | Resources records movements and confirmed capacity | Reconcile stock and submit the period report |
| What do we need? | Planner collects reported needs and forecasts | Resolve missing data and outstanding requests |
| What can we supply? | Planner calculates requirements and constraints | Compare alternatives and submit a proposal |
| What did we decide? | Council applies its adopted rules | Send the outcome to the originating application |
| What target applies? | Planner checks the plan's separate decision requirements | Issue enacted allocations to councils |
| What happened? | Resources records actual production, loss and dispatch | Confirm receipt and reconcile against the plan in Planner |

The apps have independent files. Signed quota proposals travel from Planner to Council and
[signed decisions travel back](exchange/README.md#send-a-decision-back). Resources sends Planner signed
[period reports and capacity](resources/README.md#periods), and sends Council signed requests.
Open work is in the [roadmap](../ROADMAP.md#p2--connect-resources-planner-and-council) and each app's plan.
Keep standalone use and offline exchange by file or removable drive throughout.

The three apps use [crimson-core](../crimson-core/README.md) for private working
files, text validation and preferences. Run `./check.sh --app core --strict`
for storage changes and `./check.sh --app exchange --strict` for the
[round trips and rejected inputs](exchange/test.vala) across all three apps.

## Reopen a recent document

In Council or Resources choose **Open or new…**. In Planner choose
**Advanced → Overview** and scroll to **Plans**. **Recent documents** shows
up to eight local paths, including files outside the usual folder. The current
file is dimmed. Reconnect a missing drive and revisit the page to see its files.

**Clear history** forgets those paths for this app. Council and Resources also
forget which file to reopen at startup. Documents, recovery copies and the
ordinary folder listing stay intact. Planner still opens the newest plan in
its plans folder. The example mode hides recent documents.

## When another window changes a file

If the original changed, disappeared or became read-only, choose **Save a copy**.
The app saves your edits in a new private file in its normal documents folder.
Further edits go to that copy. Compare the two records before sharing any figures
or decisions. **Retry save** checks the original again and cannot force an overwrite.

If you want your edits to replace a changed working file, choose **Review
changes…**. Compare the document names, counts and list of changed sections.
These are summaries. Use **Save a copy** to examine both complete records
before deciding which to keep.

Choose **Replace file…** and confirm **Replace file** to keep this window's
version at the original path. Cancel is the default. The app checks both
versions again and stops if either changed. Missing, read-only, linked and
unrecognised files cannot be replaced through this review.

The previous version is kept beside the document as `Before replacement … .bak`.
This private file contains the full previous record. To restore it, copy it
under a fresh name with the original app's extension (`.plan.json`,
`.resources.json` or `.council.json`) and open that copy. Keep the backup
until you have verified the restored record.

When importing into a changed document, reopen the current file and review
the import again. The app checks edits made before and during review.

## Recover an interrupted save

If a save fails, keep the window open, correct the problem and choose **Retry
save**. The warning tells you whether the app kept a recovery copy.

After an interruption, start the app normally without a filename or command
options. If a recovery copy is available, check its document name and time.

- **Recover a copy** opens a new file named `Recovered …` in the app's
  documents folder. Compare the records before continuing work. The original
  stays in place.
- **Later** or Escape keeps the snapshot for the next ordinary launch.
- **Discard…** requires confirmation. It deletes only that snapshot.

If the app cannot read the snapshot, choose **Later** to keep it. Check for
an update if the app reports a newer version. [Storage and limits](../crimson-core/README.md#interrupted-saves)
explain which changes can be recovered and where private copies are kept.

## Order of work

Keep the [Ashford exercise](#ashford-acceptance-exercise) passing as the three apps change.
Planner's [Results page](planner/README.md#how-a-plan-is-worked-out) now compares
actual quantities with the previous close and records reasons for differences.
The [variance test](planner/test/unit.vala) covers corrections and older plans.

All three apps now [review files before importing](exchange/README.md#review-an-import).
The reviews compare individual records and identify repeats and known earlier
figures. The current signed proposals do not carry a revision sequence. Review
related motions with the sender before submitting another one.

Pilot with volunteers before optimising production or extending
[optional AI](../LOCAL-AI-PLAN.md) beyond what the owner has asked for there.

For each handoff, agree the smallest example and rejection cases first. Change
the reader and its tests before enabling the writer. Document version, units,
trust assumptions and migration in [exchange](exchange/README.md). Share code
only where consumers agree on semantics. Avoid a central database or required service.

## Common language and interaction

- Planner owns the calendar and plan product IDs. Resources owns its items and
  their mappings. Council owns its membership and rules. Introduce stable IDs for
  organisations and periods without assuming old display names are unique.
  Preserve aliases and retired IDs. Preview collisions and require explicit mapping.
- Record period dates and calendar revision. Define boundaries once, including
  the last day and the first day of the next period. Reject silent reassignment
  of historical transactions after calendar edits.
- Store a base unit per product. Convert compatible units explicitly, preserve
  precision and show rounding. A tonne is 1,000 kg. Reject adding tonnes to litres.
  Keep missing, estimated, reported and calculated values visibly distinct.
- Label a proposal **Proposed target** until enacted. **Produced** means made,
  **delivered** means accepted by the recipient, **depleted** means final use or
  distribution. Production inputs and transfers are separate movements.
- Show organisation, period and current revision in the same place. Use common
  Overview, Reports, Exchange and History actions where applicable. Follow
  [Design](../DESIGN.md) and [Accessibility](../ACCESSIBILITY.md). Test keyboard
  navigation, small windows, both themes and error messages without colour.
- Let new users resume setup, import a catalogue or open an isolated example.
  Keep example files separate from real records. Reuse known data, preview changes
  and take users from a warning directly to the record they can correct.

## Exchange and trust

Keep the signed version 1 quota unchanged. For new records define the issuer,
recipient, version, period, product, unit, revision and reference to the exact
prior record where applicable. Bind these fields to the signed content. Follow
[Resources' file designs](../RESOURCES-PLAN.md#files-exchanged) for CSV layouts.
If a field is absent, require a reviewed mapping or versioned companion record.

Show incoming and outgoing queues with distinct exported, delivered, verified,
accepted and superseded states. An export alone proves no delivery. Preview
changes per record, including batch imports. Check signatures, trusted identity,
authority, freshness, unit compatibility and replay separately. Signed files
are readable. Respect [worker privacy](../PRINCIPLES.md#12-a-workers-record-is-their-own)
and keep private ballots, names and unnecessary notes out of exchanges.

Cancel or reject without mutation. Preserve signed originals, corrections and
superseded revisions. A failed write must leave the previous file usable.
Reopening and importing the same file again must never duplicate an effect.

## Ashford acceptance exercise

Use these **synthetic values** in a dedicated test case alongside the existing
Ashford examples. They are independent of the examples' generated quantities.
Use product `steel`, tonnes and two consecutive reporting periods. Follow the enacted
target into the third period, when it applies.

1. Resources opens with 40 t. Make 80, use 20 as an input, hand out 60 and lose
   5. Closing physical stock is **35 t**. Moving 10 between stores changes no
   council total. Reserve 10 of the remaining 35, leaving **25 t available**.
2. Export produced 80, depleted 60, available stock 25, lost 5, physical 35
   and reserved 10. Check that Planner counts
   neither inputs as final use nor reservations as a second withdrawal.
3. In the next period, record a requirement for 75 t against 60 t fulfilled
   for that request. Carry **15 t outstanding** once. Test a duplicate import,
   a conflicting unit and a missing capacity report.
4. Use a separate controlled proposal of 90 t. Council amends it to 85 t.
   First verify the amendment alone leaves the main motion undecided. Adopt the
   amended motion, then check Planner's required council approvals and feasibility.
   If capacity is 80 t, show the 5 t gap without rewriting the decision.
5. Resolve the gap in a new reviewed revision. Reopen all files, replay the old
   decision and verify the effective revision remains unchanged. Repeat with
   cancellation, a broken signature and a corrected stocktake.

**Verified offline on 28 Dec 2026.** Run `sh apps/exchange/test.sh` from the
repository root. The [three-app exercise](exchange/ashford.vala) uses the actual
models, a temporary keyring and synthetic records. Planner's [arithmetic test](planner/test/unit.vala)
also covers the gap and a later delivery separately.

Three members vote by secret ballot. Their decision counts as one council approval.
The example sets a one-council quorum at the start. A copy requiring two councils
refuses the same decision. The original close records 85 t. Reopening it for the
capacity shortfall, voting again and reviewing the change yields a linked 80 t
revision. Both quota filenames identify period 3, when Resources records 80 t made.

A recount cancels the remaining 15 t and preserves the 60 t received. Planner
shows 15 t planned and 0 t required, and the cancellation reason survives closing
and reopening the file. A new count
corrects 175 t to 173 t without changing the previous period's report. After all
three files reopen, the test checks the histories and refuses both superseded
outcomes. The 10 t moved in step 1 is also [reserved](resources/README.md#stock)
at its destination. Availability is 25 t after that reservation and 163 t
after the final count. The [volunteer pilot](PLANNING-PILOT.md) remains open.

Extend this example with delayed deliveries, breakdowns, poor harvests and
surpluses only as the corresponding features land. Keep routine tests small.

## Agent handoff

Run commands from the repository root, replacing `planner` as appropriate.
Use a separate model build directory for each app. Configure it once.

```sh
app=planner
meson setup "apps/$app/build-model" "apps/$app" -Dapp=false
meson test -C "apps/$app/build-model" --print-errorlogs
```

For UI work run the app's `build.sh` and exercise the affected workflow.
For signed changes extend and run `sh apps/exchange/test.sh` with its disposable
keyring. Record changed files, migration effects, checks run and unresolved risks.
Update the affected README when behaviour ships. Check off work only with evidence.

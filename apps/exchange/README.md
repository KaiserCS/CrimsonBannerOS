# Signed records between Planner, Council and Resources

Each record is a short list of text lines with a detached OpenPGP signature, checked locally with GnuPG.
Nothing goes over the network: send the files over a channel the councils trust.

## Protect working records

Planner, Council and Resources save the full working JSON files with owner-only
permissions (`0600`) and create new record directories with `0700` where the
filesystem supports Unix permissions. Saving an older record replaces it with
an owner-only file, including in a shared folder. Existing directories, earlier
copies and exports retain their own permissions. Use separate accounts and
share the intended exports. Anyone who can read a working file can read its
contents, including internal notes. Use disk encryption for protection if a
drive is lost.

If **Changes not saved** appears, keep the file open, check available space
and folder permissions, then choose **Retry save**. The changes are still in
memory. Opening another record or closing the app can lose them.

## Plan catalogues

Planner and Resources use the [same reader](imports.vala) for a plan's
header and product list. See the [working file versions](../../crimson-core/README.md#reading-older-documents).
A catalogue from an unsupported version cannot change the calendar or product
links. The header does not change signed reports, proposals or decisions.

## Review an import

Each file opens a review before it changes the working document. In Planner,
several selected files appear in order. Each review starts from the result of
the previous choice. Escape or **Cancel** leaves that file out. A rejected file
shows the problems and offers only **Close**. Fix the source and review it
again. A failed import save leaves the previous document in place. If another
window saves the file during review, reopen the document and review it again.

| Where | What to check before accepting |
| --- | --- |
| Planner → Reports | Check each council and period, the old and new figures, outstanding requests and the effect on proposals. A change to a closed period needs a correction first. |
| Resources → Periods | Check product links, units, date boundaries, quotas, capacity and stock. A calendar cannot shift movements to a different period. |
| Council → Proposals | Check the submitting organisation, terms, key and any related motion. A different proposal for the same period needs checking with the sender. |
| Planner or Resources → returned decisions | Check the recipient, original proposal or request, period, unit and any decision being replaced. |

**Import history** on Reports, Periods or Proposals lists accepted records
newest first. Each entry keeps the filename, file and record digests, time,
sender or council, the period and format version when known, and the verified
fingerprint or an unsigned label. A replacement names the earlier record where
known. These local references do not add signed fields to the exchange. The
optional JSON list is called `imports`. Older documents open without it.

The apps recognise repeated figures even if CSV rows move or the file is
renamed. Conflicting quantities in one file, incomplete replacements and
ambiguous columns stop that import. Known superseded report or allocation
figures cannot silently replace the current ones. An unseen file without a
signed revision sequence may still be out of date. Confirm it with the sender.
Keep copies of the signed files in a protected place.

## Send a proposed quota to Council

Use one signed file per product so the council can decide each motion under its own rules.
The file is readable by anyone who receives it. Share it over an appropriate channel.

1. The planner needs a default GnuPG signing key. The secretary needs the corresponding
   public key in their local GnuPG keyring. Agree on the full signing fingerprint through
   a separate trusted channel. For a signing subkey, compare the subkey fingerprint
   shown by `gpg --list-keys --with-subkey-fingerprint`. Keep private keys private.
2. In Planner's advanced view, open **Plan**, find the undecided product and choose
   **Export for Council**. Review the exact amount and unit, sign and choose a new
   filename. Planner checks the report ledger and leaves the decision open.
3. In Council, open **Proposals** and choose **Import from Planner or Resources**. Select the
   `.quota` file. Council verifies the signature locally. Check the full signing
   fingerprint against the agreed one and the figures against the current plan.
   Cancel if the key is unfamiliar, the proposal is obsolete or the plan is unclear.
4. **Submit motion** creates a pending motion. Council records the fingerprint,
   ledger reference and SHA-256 digest of the proposal. New imports also keep
   the signed original in the private organisation file. **Check signed original**
   verifies that file again and compares the figures with the motion's source.
5. Use Council's usual meeting or authority process. A quota from Planner is amended by
   its amount (the motion's page asks for the figure), never by rewording it, so the
   decision goes back as a number. Council member votes and Planner's council quorum are
   different counts. See [Send a decision back](#send-a-decision-back).

The version 1 record has eight newline-terminated UTF-8 lines. They hold the format
identifier, plan name, period, product ID, product name, unit, quantity and report
ledger hash. An ASCII-armoured detached OpenPGP signature follows in the same file.
The ledger hash identifies the report chain. It does not certify the calculation,
prove freshness or give the signer authority. Council rejects the same record a
second time, even after reopening the organisation. A revised record needs fresh review.

## Send a decision back

When a motion that came from Planner or Resources is adopted, rejected or withdrawn, its page
in Council offers **Sign the decision for Planner** (or **for Resources**). Council shows the
decision in words, signs it with the secretary's default GnuPG key and saves a `.decision`
file. Send it to whoever sent the motion. The motion keeps the decision's reference. Council
can sign the same decision again for a lost file. If the decision changes later, the new
record names the reference of the one it replaces.

- **Planner:** drop the file on the window, or run `crimson-planner --take-in FILE`. Planner
  checks the signature and asks before keeping the decision. A decision is refused if it's
  meant for another plan, if it doesn't answer a proposal this plan exported, or if it's been
  taken in already. It's also refused if it's signed by a key that isn't trusted, or if it's a
  second decision from the same council that doesn't name the first. The decision changes no
  quota. It appears beside the proposal in **Plan**. **Record the councils' decision** then
  records what the councils decided. Each council counts as one vote, however its members
  voted. Only replies to the latest distinct proposal exported for that product and
  period count. Replies to earlier versions stay on file. That record still has to
  meet the plan's own quorum for a major shift.
- **Resources:** on **Requests**, choose **Take in Council's decision…**. The same checks
  apply, against the requests this council sent. Keys listed under **The council's keys** are
  the only ones accepted. With none listed, any valid signature is accepted and its key is
  shown. An agreement changes no stock.

Both apps check the unit on a returned decision against the current product or item.
If the unit changed while the proposal was with Council, reconcile the records
before proceeding. Neither app converts the signed quantity.

The decision record (`Crimson Council decision 1`) has 18 newline-terminated UTF-8 lines:

1. the format identifier;
2. the organisation that decided;
3. what it answers (`planner-quota` or `resources-request`);
4. who it's for (the plan's name, or the council keeping the Resources file);
5. the SHA-256 reference of the signed record it answers;
6. Council's motion and decision numbers (two lines);
7. the period;
8. the product or item ID, its name and its unit (three lines);
9. the outcome (`adopted`, `rejected` or `withdrawn`);
10. the amount decided, and the amount proposed (two lines);
11. how it was decided (`vote` or `authority`), and the rules version (two lines);
12. the reference of an earlier decision it replaces, or an empty line;
13. the date.

The record carries no names, ballots or attendance. Its reference is the SHA-256 of those lines
(`records.vala`).

## Ask Council for more from Resources

On **Requests**, **Ask** writes a request down: the item, the amount, the day it's needed by,
the workplace it's for and the reason. The reason goes to Council exactly as written, so say
what the item is for, not who asked. **Send to Council…** signs the request with your default
GnuPG key and writes it to `~/Documents/Resources/To Council/R-2026-001.request`. In Council,
**Import from Planner or Resources…** opens it for review. **Submit motion**
puts it before the council under its own adopted rules. A request is amended
by its amount, as a quota is.

Once the decision comes back, receipts are recorded against the request with **Something came
in**, **Against request**. Whatever is still to come is worked out from those receipts. Only a
receipt changes stock. The request record (`Crimson Resources request 1`) has 13 lines:

1. the format identifier;
2. the council;
3. the request number;
4. the period;
5. the item ID, its name and its unit (three lines);
6. the quantity;
7. the day it's needed by;
8. the workplace;
9. the reason;
10. the linked Planner product;
11. the date.

The signed quota record (version 1) is unchanged.

## Send a closed period's report and capacity to Planner

When a period closes, Resources writes `NAME-period-N.report.csv` and
`NAME-period-N.capacity.csv`. It adds `NAME-period-N.needs.csv` when there are
requests to report. Resources signs each file with the logistics team's default
GnuPG key. Send each CSV and its detached `.asc` signature together.
Planner checks each signature before it takes the file in, and refuses a file changed after
signing. If the planners list fingerprints under Economy → Trusted keys, only those keys are
taken, and unsigned files are refused; with none listed, any file is taken and shows who signed
it, if anyone. Agree on the fingerprint through a separate trusted channel, as for quotas.

## Stock and availability

Version 3 appends `physical,reserved` to the version 2 report when linked stock
is set aside. The `stock` field carries **available** quantity. For example,
`Ashford,1,steel,80,60,25,5,35,10` reports 35 physical tonnes including 10
reserved. Reserved includes emergency, quarantine and damaged holds. Releases
count from their effective dates. A transfer in transit is absent from on-hand
inventory until accepted.

Planner checks that available plus reserved equals physical, preserves the
split in the report ledger and uses availability for turnover and planning.
Earlier reports keep their original stock and ledger interpretation. A combined
Planner export uses `unknown,unknown` for older rows without split information.
Older readers that ignore extra columns receive the available amount but cannot
verify or preserve split evidence. Use an updated Planner for plans containing
split reports and keep the original signed files.

## Scenario evidence

A local comparison is UTF-8 text with the name, source revision, period, inputs,
current and alternative results and baseline quota references. **Sign for Council**
appends one OpenPGP signature to the reviewed text in a `.scenario` file.
The comparison contains aggregate quantities and can identify missing councils.
Check names and quantities for sensitive information before sharing. A signature
provides no encryption. Keep local drafts separate from signed copies.

Council verifies the signature and shows the key and evidence digest. An open
Planner quota also requires its exact reference and the original signing key.
Confirm key ownership separately. Council retains the explanation and digest.
Keep the original signed file for rechecking. Ordinary draft explanations remain
editable. An alternative requires a separate amendment or proposal and vote.

## Return enacted allocations to Resources

The signed proposal and decision name the period in which the council decides.
The allocation CSV names the period in which the workplaces will produce the goods.
For a decision in period 2, Planner exports `quotas-period-3.csv` and files such as
`quotas-period-3-Ashford.csv`. The columns remain `region,council,product,unit,quota`.
These CSVs are unsigned. Keep the filenames intact and check the period and sender
before importing. Earlier exports used the decision period in the combined filename
and omitted it in council filenames. Regenerate those files from the original plan
before distributing them. Existing saved records are unchanged.

## Run the offline exercise

Run `sh apps/exchange/test.sh` at the repository root with the apps' build dependencies
and GnuPG installed. The test uses one temporary signing key for synthetic data.
It checks the file exchanges and the models. Independently confirming each real
organisation's key remains the councils' responsibility.

- a quota sent to Council, amended from 90 t to 85 t and adopted, with the decision signed and
  taken in by Planner;
- a Resources request decided and taken in by Resources, with 600 of 750 t received;
- refusals for a replay, another recipient, a changed record and a decision for a proposal
  that was never sent;
- the [Ashford exercise](../PLANNING-SUITE.md#ashford-acceptance-exercise), including
  separate amendment and main votes, quorum, a capacity shortfall, a new vote,
  cancellation, a stock correction and replay after reopening the three working files.

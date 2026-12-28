# Council

[Implementation guide](PLAN.md) · [Shared planning workflow](../PLANNING-SUITE.md)

Meetings and decisions for an organisation, as the organisation's own adopted rules say. Council facilitates the
discussion, records what's decided, and enforces the rules the organisation has formally adopted. It adds no
political or constitutional rules of its own. Vala and GTK 4 on Crimson Banner's GTK theme (`crimson-gtk/`).
GPL-3.0-or-later. It works offline, and nothing goes over the network.

[Exchange signed quotas, requests and decisions with Planner and Resources](../exchange/README.md).

## What it keeps

- **Members.** The organisation's own register: pending, active, inactive, suspended or former. Active members take
  part in meetings. The vote is a separate permission. Guests and observers are recorded but never vote. Every change
  goes into the history.
- **Rules.** Rules are adopted as numbered versions, and each version records how it was adopted. A version is one of two kinds:
  - *a named authority decides*: proposals and discussion are recorded, and the decision is documented as that
    authority's. No member vote is claimed. This is how Crimson Banner's own Digital Infrastructure Committee works
    for now (PRINCIPLES.md, 8).
  - *decided by vote*: the rules set who may vote; the quorum (none, a number present or a share of the electorate); a simple,
    absolute or supermajority threshold; whether abstentions count toward the total; whether secret ballots and proxies are
    allowed; and what a tie does (it fails unless the rules say the chair's casting vote decides, or that it's voted again).

  Meetings, votes and decisions keep the version they were held under.
- **Meetings.** A meeting goes in order:
  1. Open it, recording the chair and the secretary.
  2. Take attendance and check quorum.
  3. Review the previous minutes: approve them, approve them with corrections, or don't approve them.
  4. Work through the agenda. Each item can carry background, attachments, a proposal, discussion notes and an outcome.
  5. Assign responsibilities and deadlines.
  6. Close the meeting. Closing writes the minutes.
- **Proposals.** Each proposal has a number (P-2026-001) and an author. It records the exact resolution, the explanation,
  documents and status. The status is draft, submitted, under discussion, amended, adopted, rejected, withdrawn or deferred. Amendments are recorded on their own, linked to the motion, and are decided first, each with its own outcome.
- **Motions from Planner and Resources.** **Import from Planner or Resources…** opens a signed quota (`.quota`) or
  request (`.request`) and checks its signature. [Review the terms](../exchange/README.md#review-an-import)
  and compare the full fingerprint with the sender. A related motion stays
  separate. **Submit motion** keeps the signed file with the new motion.
  **Check signed original** rechecks the signature and figures. **Import history**
  is on Proposals. The motion keeps its figures including the
  period, the product or item, its unit, the amount proposed and who signed it. It's amended by its amount, never by
  rewording, and decided under the rules like any other motion. Once it's adopted, rejected or withdrawn, **Sign the
  decision for Planner** (or Resources) writes a signed `.decision` file. That file carries the outcome as figures,
  with no names, ballots or attendance.
- **Votes.** Every member chooses For, Against or Abstain. An open ballot keeps each voter's choice. A secret ballot keeps only
  the count and the number of ballots given out. When a vote begins, it fixes its electorate, its rules and who is present. Without quorum, a vote decides
  nothing. Recounts and challenges are recorded with the vote.
- **Minutes.** The minutes record:
  - the date and times, who attended, and the chair and secretary;
  - the agenda and its discussion;
  - the exact wording of every motion and amendment;
  - the vote totals, and each voter's choice on an open ballot;
  - the decisions;
  - the tasks, with who is responsible and the deadline.

  The minutes are approved at the next meeting. A correction makes a new revision and keeps the old one.
- **Help from a local model, if you want it.** With [Models](../models/README.md), llama.cpp and a model installed, a
  model on this computer can **Explain this motion** on a proposal's page: what it would do, what each amendment would change
  and what the text leaves open. In an open meeting it can **Draft items** for the agenda from proposals you choose, for you
  to edit and add. It's given the motion's text alone, with registered members' full names taken out, and never who moved it, a
  vote or the discussion; **What the model is given** shows it all. It has no part in a decision, doesn't say how to vote, and
  changes nothing until you add an item. It needs the sandbox Models makes with bubblewrap. Without any of these, Council says
  what's missing and works as before ([Local AI plan](../../LOCAL-AI-PLAN.md#council); `src/local.vala`, `src/local-panel.vala`).
- **History.** Every action is recorded, and each entry is sealed to the one before it with SHA-256. An entry changed or removed later
  breaks the chain, and Council shows where.

## Compare alternatives

Under **Proposals** add a [signed scenario](../exchange/README.md#scenario-evidence)
to a draft explanation, or open an imported Planner quota and attach a comparison
matching its signing key and exact reference. Review the current proposal, the
alternative and the target that would stand after rejection. Recheck the figures
after an amendment. Attaching evidence leaves the motion and vote unchanged.

## Files

If another window changed the file, [review both versions](../PLANNING-SUITE.md#when-another-window-changes-a-file).
After a failed save or crash, [recover a separate copy](../PLANNING-SUITE.md#recover-an-interrupted-save).

Each organisation is a file, `~/Documents/Council/NAME.council.json` (format `crimson-council`, open JSON).
Council reads files without `format_version` as version 1 and records it on the
next save. Newer file versions require an update. File versions are independent
of the rules adopted for each meeting and vote.

Exports go to
`~/Documents/Council/Exports/`: minutes as Markdown or PDF, and a meeting's records as JSON
(`crimson-council-meeting`).

## Running and building

```bash
sudo pacman -S --needed vala gtk4 json-glib meson ninja gnupg
apps/council/build.sh && apps/council/build/crimson-council --example   # a made-up tenants' association; nothing saved
meson test -C apps/council/build                                        # the rules, votes, minutes and audit tests
```

`crimson-council FILE` opens an organisation. With no argument, it opens the last one. `--page NAME` starts on a page, and
`--screenshot FILE` draws the window to a PNG and closes, for CI.

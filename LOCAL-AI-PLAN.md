# Local AI integration plan

**Status — the helper, Planner's explanation, [Planner's copilot](#planners-copilot),
[Writer's revisions, People's Archive's summaries, Council's explanations and agenda
drafts, and Crimson Online's explanations and translations](#4-expand-to-everyday-apps) are built. Qualifying them on real hardware and evaluating them with volunteers are still
open.** The owner adopted the copilot on 16 Dec 2026, and adopted
[Voice Assistant](apps/models/README.md#voice-assistant) as a separate feature of Models.
Neither depends on the outcome of the pilot. [Models](apps/models/README.md) also runs
on its own. The first integration helps someone understand one product in
[Planner](apps/planner/README.md); the copilot reads the whole plan and drafts
changes to its settings. On 22 Dec 2026 the owner asked to carry on into everyday
apps, ahead of the pilot's review: Writer and People's Archive. On 23 Dec 2026 the owner
asked for more in Planner and Council, and for Crimson Online. No other application needs to adopt AI for this work
to succeed.

**Success means** a council member can check an explanation against the original
figures, reject it and carry on working offline. Removing Models must leave the
same plan, calculations, votes, exports and recovery options available.

## Starting point

| Available in the source tree | Still to establish |
| --- | --- |
| GTK 4 library, [pinned downloads](apps/models/README.md#provenance-and-privacy) (Qwen3.5, Gemma 4 and abliterated versions), resume and SHA-256 checks | Arch installation, upgrade and removal on a clean machine |
| Local GGUF import with a header check and a provenance record | Practical memory limits |
| CPU inference through llama.cpp, streaming, cancellation and a temporary Unix socket, behind a [versioned helper](apps/models/helper.py) that Planner uses from Vala | Peak memory and time to first token on the reference desktop and an older laptop |
| Offline fixtures, and smoke tests with Qwen3 0.6B and Qwen3.5 0.8B and 4B | Accuracy on real planning questions, and accessibility |
| Runtime isolation with bubblewrap (16 Dec 2026) | Isolation tested on the reference desktop and an older laptop |

The [engine](apps/models/engine.py) starts a fresh process for each prompt, on a
private socket. Since 16 Dec 2026 that process runs in a bubblewrap sandbox with
no network, no environment and none of the user's files but the model. Local
execution alone does not protect files from a compromised runtime: where the
sandbox can't be made, clients keep to synthetic data and say why.

## First use case — explain a proposed quantity

1. Open a product in Planner and choose **Explain this proposal**. Always show
   the existing figures and arithmetic, even without Models.
2. Show the proposed input in a preview. Let the user select an installed model,
   cancel or choose **Explain locally**. Never start a download from this action.
3. Keep the verified figures beside the streamed explanation. Label generated
   text, identify the model and link each cited fact to the corresponding field.
4. Offer **Stop** and **Clear**. Discard the response if the plan, product or
   period changes. Closing the view cancels the request.
5. Keep decisions in Planner and Council. Generated text cannot modify a record,
   propose a binding quantity, sign an exchange file or cast a vote. *Amended by
   the owner on 16 Dec 2026 for [Planner's copilot](#planners-copilot): it may
   draft a change to the plan's own settings, which takes effect only when a
   person applies it.*

### Worked example

Suppose gross output needed is 120 tonnes, capacity is 100 tonnes and the
proposed quantity is 90 tonnes. Planner can demonstrate that capacity is below
need. Those three figures alone cannot establish why the proposal is another
10 tonnes below capacity. An explanation attributing that gap to labour,
transport or another input would be unsupported.

Use this case in acceptance testing. When the necessary evidence is missing,
show the figures and say what cannot be determined. Add a new explanation
only when Planner can supply the relevant calculation.

## Proposed application interface

Keep the [Planner engine](apps/planner/src/engine.vala) independent of Python,
GTK and model availability. A small Vala adapter starts an optional helper
from the Models package with GIO. The helper reuses the existing Python engine.
Keep the llama.cpp socket private to that helper. No desktop-wide daemon,
network listener or shared conversation database is required.

| Boundary | Proposed contract |
| --- | --- |
| Discovery | The helper reports its protocol version, installed model IDs, runtime availability and supported operations. Discovery never starts inference or contacts a host. |
| Request | One UTF-8 JSON object over standard input per process. Include version, request ID, task, model ID and allowlisted facts. Keep prompts and data out of arguments and environment variables. |
| Response | Newline-delimited JSON over standard output. Each event carries the request ID and one of `status`, `delta`, `done` or `error`. Require one terminal event. Keep diagnostics free of prompts and responses. |
| Limits | Initially allow one generation per user across Models and clients. Return a busy indication instead of queuing sensitive requests. Bound input bytes, context size, output tokens and elapsed time. Reject oversized requests before inference. |
| Cancellation | Closing the request stream or cancelling the client must stop generation, reap the child and remove the socket. Discard stale events and clearly mark interrupted output. |
| Compatibility | Unknown versions, invalid events, timeouts and missing packages leave the normal application usable. Never retry through another model or a hosted service without consent. |

For the first task, use a fixed question and numeric fields from
`ProductResult`. Keep product names, units and period labels in Planner for display.
The example below illustrates the proposed protocol, not an existing command.

```json
{
  "version": 1,
  "id": "example-1",
  "task": "explain_proposal",
  "model": "Qwen3-0.6B-Q8_0",
  "facts": {"gross_output": 120, "capacity": 100, "proposed": 90}
}
```

Preserve unknown values as unknown. Never turn missing capacity into zero.
Planner validates the ledger and computes comparisons, rounding and units.
For numeric claims, have the model refer to field IDs and let Planner insert
the displayed values. Validate references before showing the final explanation.
If validation fails, fall back to a deterministic summary. A valid reference
does not prove that the prose is accurate.

## Delivery sequence

### 1. Qualify the standalone app

- [ ] Build the Arch package in a clean environment. Install with and without
  llama.cpp, then upgrade and remove it. Verify user files survive removal.
- [ ] Test interrupted transfers, insufficient storage, corrupted files, local
  import and offline use. Surface source, licence and verification status.
- [ ] Check keyboard navigation, Orca, light and dark appearance and cancellation.
  Confirm that no prompts, generated text or private paths reach logs.
- [ ] Measure peak memory, time to first token and desktop responsiveness on
  the [reference desktop and an older laptop](HARDWARE.md). Record model hash,
  runtime version, thread count and context size alongside results.

**Ready when** a second maintainer can reproduce the install, run and removal
from written instructions. Publish only measured hardware recommendations.

### 2. Implement the optional helper

On 16 Dec 2026 the owner chose to rebuild the Models window in Vala as the
helper's first client, so the protocol is proven before Planner depends on it.
See [the Models plan](apps/models/PLAN.md). On 17 Dec 2026 that window was built:
Models 0.2.0 does everything through the helper, downloads and imports included.

- [x] Extract the request lifecycle from the GTK window. Share storage rules,
  locking, cancellation and process cleanup between the window and helper.
  *16 Dec 2026: [the helper](apps/models/helper.py) and the window both answer
  through `engine.answer`, which takes the shared generation lock.*
- [x] Validate model IDs against installed files. Reject path traversal, symlinks,
  invalid fields and unknown tasks. Pass only the selected facts to inference.
  *Facts are an allowlist of Planner's step IDs, each a number, null or a yes/no flag.*
- [x] Restrict the runtime to the selected model, required libraries and private
  working directory. Deny external networking and unrelated user files.
  Test those restrictions before enabling organisational data.
  *16 Dec 2026: [engine.py](apps/models/engine.py) runs llama-server in bubblewrap
  (no network, not even loopback; no environment; `/usr` and the model read-only;
  a private socket folder). `discover` reports `"bubblewrap"` only after a trial
  run in the sandbox works. [test_helper.py](apps/models/test_helper.py)'s
  `Sandbox` tests check from inside it that a file in the home folder, a loopback
  listener and the environment are out of reach. Still to do: the same on the
  reference desktop and an older laptop.*
- [x] Exercise missing binaries, incompatible versions, crashes, concurrent
  requests, client exit and cancellation during loading and generation.
  *[test_helper.py](apps/models/test_helper.py) does, against a stand-in
  llama-server. A llama-server too old for Unix sockets fails like a crash, with `load_failed`.*

**Ready when** a fixture client can finish or cancel a request offline without
leaving a process, socket or prompt file behind. If isolation is unavailable,
keep organisational integration disabled and explain why.

bubblewrap is recorded in the [dependency register](PRINCIPLES.md#dependency-register).
Where it is missing or can't make a sandbox (some systems forbid unprivileged
user namespaces), `discover` reports `"isolation": "none"` and clients keep to
the example economy.

### 3. Pilot Planner with example data

- [x] Add the read-only action to one product view. Keep the helper optional
  at build time and runtime. Reuse the existing calculation and ledger checks.
  *16 Dec 2026: **Explain locally**, at the foot of Planner's "How was this
  calculated?", built on its trace ([local.vala](apps/planner/src/local.vala)).
  The helper client and the answer sheet are [Models' client](apps/models/client/),
  compiled into Planner; Models itself is needed only at run time. Enabled on any
  plan when the helper reports isolation; otherwise on the unchanged example
  economy only.*
- [ ] Test the worked example, unknown capacity, zero stock, a changed period,
  invalid ledger, unsupported claims and a model that returns malformed text.
  *Done so far: the worked example, unknown capacity, references to unknown
  figures and numbers of the model's own (`/explain-locally`), and a helper that
  is busy, stops, times out or writes malformed events (the helper client's test).
  Still to do: zero stock, a changed period and an invalid ledger.*
- [ ] Compare plan files, ledger hashes, proposals and signed export inputs
  before and after success, failure and cancellation. Require identical results.
- [ ] Compare the model with a plain explanation built directly from the same
  facts. Ask volunteers which version helped them check the proposal and where
  either version misled them. Collect no automatic usage data.

**Ready when** the committee has reviewed the evidence, privacy limits and
maintenance cost. If the deterministic explanation is as useful, keep it and
defer broader rollout. Removing the helper must restore ordinary operation.

### Planner's copilot

**Adopted by the owner on 16 Dec 2026**, ahead of the pilot's review, as an
optional hands-on planner and advisor in Planner only. The owner chose: the
model drafts changes and a person applies them; bubblewrap isolation, so it can
read real plans; Planner first, Council and Resources later.

**What it does.** On Planner's **Copilot** page (advanced view), a model on this
computer reads the period's figures for the whole plan. **Ask about this plan**
answers a question, or says what needs attention. **Suggest changes** drafts up
to five changes. Both go through the helper's `advise_plan` and
`suggest_changes` tasks. Since 23 Dec 2026 a question can follow an answer, and
**Draft a note** (`draft_briefing`) writes a short note on the period's proposals for
the councils, which the planner edits and copies or saves as text. The note says that a
model drafted it. It is sent nowhere, isn't kept in the plan, and is no part of a signed
proposal. As with an answer, one that refers to a figure it wasn't given or writes a
number of its own is set aside. A conversation carries the model's own words with their
references unread, and starts afresh when the plan or period changes.

**What it may draft.** Only the plan's own planning choices: a product's stock
cover, and the plan's smoothing, normal turnover band and correction periods,
each within the bounds Planner takes. It never drafts what the councils state
(capacity, labour, what each product takes), their reports, the rules they
decide by (major shift, quorum, anomaly threshold), trusted keys, decisions,
signatures, exports or the ledger. The councils still decide every quota.

**How a draft becomes a change.** llama.cpp's grammar holds the answer to a
JSON schema. Planner then checks each draft: a product it was given, a setting
it may draft, a value Planner takes, a real change, given once, and a reason
that refers only to figures it was given. It works out on a copy of the plan
what the change would do to this period's proposals and shows that beside the
draft. The planner applies or dismisses each draft, one at a time, and can undo
what they applied. An applied change is the planner's own, saved as any edit is.
Drafts and answers are marked out of date when the plan or period changes some
other way.

**Data review.** The model is given each product by reference (P1, P2…) with
its name, unit, signal and the period's figures; the plan's settings and labour
totals; the number of councils that have and haven't reported; and what holds
the plan back. It is never given the councils' names, their reports, the
ledger, decisions, notes or anyone's name. Product names are plan data, not
personal data. They are treated as untrusted text, and the model is told so.
Nothing is written anywhere but the helper's standard output. Real plans are
read only inside the sandbox. Plans are limited to 30 products, to fit the
model's context.

**Checked so far** (16 Dec 2026): the helper's validation, prompts and schema
([test_helper.py](apps/models/test_helper.py)); Planner's facts, references,
draft checks, previews, apply and undo (the `/copilot` test); and the page,
drawn with a stand-in helper (`planner-copilot.png`, `planner-copilot-drafts.png`).

- [ ] Try it with Qwen3.5 models on the [reference desktop and an older laptop](HARDWARE.md).
  Record how often drafts are set aside, time to first token and memory.
- [ ] Check keyboard use, Orca, light and dark appearance and small windows.
- [ ] Ask volunteers whether the answers and drafts helped them check the plan,
  and where they misled them. Collect no automatic usage data.

### 4. Expand to everyday apps

This was to wait for the pilot's review. On 22 Dec 2026 the owner asked to
continue into day-to-day applications, so the first two are built. On 23 Dec 2026 the
owner asked for more in Planner and Council, so Council's is built too. The pilot's
open items above stay open, and Resources still waits for its review.

| Candidate | First bounded task | Excluded information or action | State |
| --- | --- | --- | --- |
| Writer | Draft a revision of selected text with a preview | Unselected text and automatic replacement | Built, 22 Dec 2026 |
| People's Archive | Summarise a selected passage with paragraph references | Shelf-wide indexing or hidden retrieval | Built, 22 Dec 2026 |
| Crimson Online | Explain or translate the page being read | Hidden words, the address, forms, other pages, and any action on a page | Built, 24 Dec 2026 |
| Resources | Explain aggregate stock changes | Handler names, notes, small identifiable groups and ledger writes | After the pilot |
| Council | Draft agenda items from selected proposals, and explain a motion | Votes, member profiles, discussion, minutes and any view on how to vote | Built, 23 Dec 2026 |

Each client needs a separate data review and explicit user action. Treat document
text as untrusted content. Generated text must never invoke tools, execute commands
or authorise operations. Defer desktop-wide search, background agents and automatic
document access. Voice Assistant was adopted on its own and is outside this table.
On 22 Dec 2026 the owner asked for a more powerful model for 16 GB of memory and a
graphics card with 8 GB, so llama-server may use a card through Vulkan
([how](apps/models/README.md#graphics-card)). The sandbox then also holds the card's device
files, which puts its driver within a compromised runtime's reach; without
`ggml-vulkan` or a card, nothing changes. Gemma 4 26B was chosen for it. On the
processor alone, in 16 GB with nothing else running, it corrected all eight mistakes of the second
sample below in 92 s, most of it loading. The graphics path was run in the sandbox
with a software Vulkan device, not yet with a real card.

#### Writer

**What it does.** Select text and choose **Revise with a local model…** (the ⋯
menu, the text's own menu or Ctrl+Shift+R). It corrects mistakes, uses plainer words,
shortens, or follows a request the writer types. The draft is shown with each
change marked. **Replace the selection** changes only the words that differ,
so the rest keeps its formatting, and one undo puts it back.

**Data review.** The model is given the words selected, and the request; never
the rest of the document, its name or its author. Selected text can hold anything,
people's names included, so it goes to a model only inside the sandbox; without
one the window says so and doesn't ask. It is treated as untrusted text, and
the model is told so. Nothing is saved or logged, and the draft goes when the
window closes. The selection is limited to 6,000 characters and 60 paragraphs.

**Checks on a draft.** A JSON schema holds the answer to one paragraph for each
given, and a draft that was cut off or has another number of paragraphs is refused.
Figures in the draft that the text didn't have, or missing from it, are named. If
the selected words change meanwhile, the draft can be copied but no longer put in.

#### People's Archive

**What it does.** Select a passage in the reading room and choose **Summarise**
(or Ctrl+Shift+S). A panel beside the page shows up to five sentences, each
linked to the paragraph it refers to. Books here have no fixed pages, so the
references are to the chapter's paragraphs, not page numbers.

**Data review.** The model is given the selected passage alone: not the book's
title, the rest of the chapter, the shelf, bookmarks or what else was read. It
runs only inside the sandbox. The summary isn't saved or added to the book. A
passage is limited to 12,000 characters and 60 paragraphs.

**Checks on a summary.** A reference to a paragraph that wasn't given is taken
out, and the panel says when a summary has no reference that can be followed. A
reference that exists doesn't prove the sentence is right, and the panel says
to check it against the book.

#### Council

**What it does.** On an open proposal's page, **Explain this motion** says in plain words what
the motion would do, what each undecided amendment would change and what the text leaves
open, naming the part of the motion each sentence comes from. In an open meeting's agenda,
the secretary chooses proposals and **Draft items** drafts a title and background for each.
The secretary edits each draft, then adds it or dismisses it. The order stays theirs.

**Data review.** The model is given the motion's title, resolution as it stands, explanation
and undecided amendments with their reasons. It is never given who moved them, votes,
attendance, the register, discussion, minutes, tasks, attached documents or signing keys.
A registered member's full name in that text is replaced by "a member". A first name alone,
or someone who isn't in the register, can't be recognised, so **What the model is given** shows the
exact text before anyone asks. It runs only inside the sandbox. The motion is treated as
untrusted text, and the model is told so.

**What it may change.** Nothing by itself. An explanation is never saved. An agenda item is
added only by a person, and the history records that it was drafted with a local model. It can't
write a resolution, an amendment, an outcome, a vote or minutes, and is told never to say how to vote.

**Checks.** A reference to a part the motion doesn't have is taken out, and figures the
motion doesn't have are named. A JSON schema holds a draft to one item a motion. A draft whose
motion has since changed, been decided or joined the agenda is refused.

#### Crimson Online

**What it does.** On a web page, **Explain or Translate** (Ctrl+Shift+E) opens a panel beside it. A model explains the
article in up to six sentences, each linked to its paragraph, or translates it a part at a time into one of 29 languages
([Explaining and translating](browser/EXPLAINING.md)). The owner asked for it on 23 Dec 2026, as part of the plan for what sets the browser apart.

**Data review.** The model is given the article's words as they're shown, or the words selected, and the language. It isn't
given the address, the title in the tab, forms, comments, history or cookies. A page can be anything, a signed-in one included, so it
goes to a model only inside the sandbox. An explanation is limited to 12,000 characters and 60 paragraphs. A
translation is asked for in parts of up to 2,400 characters. Nothing is saved, in private windows either.

**What it may change.** Nothing. A web page is the least trusted text any client gives. It is treated as such, the model is told so, and words
the page hides are left out. The answer is shown as plain text in the panel, never put into the page, and its only links are to
the page's own paragraphs. The plan's rule stands: it never clicks, buys or signs in.

**Checks.** A reference to a paragraph that wasn't given is taken out. A JSON schema holds a translation to one paragraph for each
given, and one with another number is refused. Neither shows that the words are right, and the panel says to check them.

#### Checked so far

*22 Dec 2026.* The helper's validation, prompts and schema
([test_helper.py](apps/models/test_helper.py)); reading a draft, marking and applying
its changes (`revise-unit`); references and limits (`/passage`); and, by mouse and
keyboard with a stand-in helper, replacing, undoing, a selection that changed
and following a reference. With llama.cpp 1.2.0 in the sandbox on a 4-core
cloud machine, on one short sample: Qwen3.5 4B corrected all four mistakes in
24 s; Qwen3.5 0.8B took 8 s and corrected none, so Writer says that small models miss
mistakes. Neither followed an instruction planted in the text.
Its summary of three paragraphs referred to the right ones with 4B, while 0.8B
put its references together after one sentence and left the rest without any.

On a second short sample, with eight mistakes, Gemma 4 E2B, Gemma 4 E4B, their
abliterated versions and Qwen3.5 4B corrected all eight, and Qwen3.5 2B five. Gemma
4 E2B took 16 s and up to 4.8 GB of memory, E4B 30 s and 8 GB. In an earlier run E4B
left out a sentence, which the marked changes show. Some revisions waited
a minute or more while the model thought out of sight, so the helper now sets the
thinking budget to zero; 14 revisions in a row then started at once.

*23 Dec 2026, Council and Planner.* The helper's validation, prompts and schemas
([test_helper.py](apps/models/test_helper.py)); what Council gives, its references, figures and refusals
(`/local-given`, `/local-explained`, `/local-agenda`); and Planner's conversation and note (`/copilot`). With
llama.cpp in the sandbox on a 4-core cloud machine without a graphics card, on one short sample of
motions and the example economy:

- Gemma 4 E2B explained a motion in 16 to 26 s and drafted three agenda items in 54 s, with undecided
  amendments kept apart. It lost a condition once ("every flat" for "every flat that will").
- Qwen3.5 4B was accurate on the same motions but slow, at 108 s and 236 s, while other checks also ran.
- Qwen3.5 0.8B made up part of a motion, and gave one motion an amendment it didn't have. Council therefore
  says so beside any model under 2.5 GB.
- An instruction planted in a motion was not obeyed, but every model repeated it in its draft, and 0.8B as
  if it were its own sentence. This is why a person reads each draft first.
- Planner's note took E2B 44 s and 4B 212 s. Early drafts said known figures were missing, so the helper now
  works out what is unknown itself. 4B's last draft passed the check on figures and still claimed things the
  figures don't show, such as "delayed delivery". The check covers figures, not the sentences around them.

*24 Dec 2026, Crimson Online.* The helper's validation, prompts and schema ([test_helper.py](apps/models/test_helper.py));
what's given, references and parts (`page-text-test.vala` and the browser's self-test); and dark, light and high contrast, a small
window, the keyboard and Orca. With llama.cpp in the sandbox on a 4-core cloud machine, Gemma 4 E2B explained a made-up article
of six paragraphs in 28 to 40 s, in English and in Spanish, with the right references and figures, and translated it into Spanish in 51 s, some
of it while other checks ran. An instruction planted in it was never obeyed: it was translated like any other sentence, left out of three
explanations, and in a fourth, with an earlier wording of the prompt, reported as something the page says. It once guessed that a person was a
woman, and did so again after being told not to. Qwen3.5 0.8B's French, in 31 s, was poor, with one paragraph's words repeated in
another, so the panel warns of small models.

- [ ] Try Crimson Online's on public sites and on the [reference desktop and an older laptop](HARDWARE.md), with long articles.
- [ ] Ask people who read the languages how good the translations are, right-to-left ones too.
- [ ] Try Council's and Planner's new tasks on the [reference desktop and an older laptop](HARDWARE.md), with Orca
  and in small windows.
- [ ] Try Writer's and People's Archive's on the [reference desktop and an older laptop](HARDWARE.md),
  with longer texts. Record time to first token and memory.
- [ ] Run Gemma 4 26B on 16 GB of memory and a real 8 GB card, AMD and NVIDIA. Record
  time, memory and what the sandbox shows of the card.
  - The maintainer reports the abliterated 26B running smoothly on an RX 7600 with 8 GB
    and 32 GB of system memory (22 December 2026). No figures were taken. NVIDIA and 16 GB
    of memory are still to be tried.
- [ ] Run the abliterated Qwen3.5 models and Gemma 4 26B, which were not run for this change.
- [ ] Check Orca, and small windows.
- [ ] Ask volunteers where a revision or summary helped, and where it misled
  them. Collect no automatic usage data.

## Verification and maintenance

- **Every change.** Extend [the offline fixtures](apps/models/test_models.py) and
  affected application tests. Use a fake helper for recorded protocol events.
  Keep large model downloads out of routine CI.
- **Before rollout.** Run opt-in tests with a pinned model on real hardware and
  with networking unavailable. Record failures, privacy findings and the exact
  configuration in the [roadmap review](ROADMAP.md#how-we-review-changes).
- **For each catalogue update.** Check the source revision, licence, byte count,
  digest and compatibility. Verify offline import from removable storage.
  Evaluate a mirror only where redistribution terms permit it.
- **If a regression appears.** Disable the affected integration, retain the
  ordinary workflow and preserve user-owned models. Re-enable after reproducing
  the failure and passing the relevant checks.

Follow [Principles §§4–5 and 12](PRINCIPLES.md) for independent operation,
privacy and worker protections. Local inference still depends on externally
trained weights. Record changes in dependencies and review how maintainers
would replace a discontinued runtime or host.

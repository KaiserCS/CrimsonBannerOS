# Local AI integration plan

**Status — proposed.** [Models](apps/models/README.md) runs independently today.
The first integration will help someone understand one product in
[Planner](apps/planner/README.md). No other application needs to adopt AI for
this work to succeed.

**Success means** a council member can check an explanation against the original
figures, reject it and carry on working offline. Removing Models must leave the
same plan, calculations, votes, exports and recovery options available.

## Starting point

| Available in the source tree | Still to establish |
| --- | --- |
| GTK 4 library, three pinned Qwen3 downloads, resume and SHA-256 checks | Arch installation, upgrade and removal on a clean machine |
| Local GGUF import with a header check | Provenance for imported files, practical memory limits and runtime isolation |
| CPU inference through llama.cpp, streaming, cancellation and a temporary Unix socket | A versioned interface usable by Vala applications |
| Offline fixtures and a successful local Qwen3 0.6B smoke test | Accuracy on real planning questions, accessibility and older hardware performance |

The [engine](apps/models/engine.py) starts a fresh process for each prompt.
The socket is private, but the process runs with the user's privileges. Local
execution alone does not protect files from a compromised runtime. Use synthetic
data until the isolation and privacy checks below pass.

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
   propose a binding quantity, sign an exchange file or cast a vote.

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
See [the Models plan](apps/models/PLAN.md).

- [x] Extract the request lifecycle from the GTK window. Share storage rules,
  locking, cancellation and process cleanup between the window and helper.
  *16 Dec 2026: [the helper](apps/models/helper.py) and the window both answer
  through `engine.answer`, which takes the shared generation lock.*
- [x] Validate model IDs against installed files. Reject path traversal, symlinks,
  invalid fields and unknown tasks. Pass only the selected facts to inference.
  *Facts are an allowlist of Planner's step IDs, each a number, null or a yes/no flag.*
- [ ] Restrict the runtime to the selected model, required libraries and private
  working directory. Deny external networking and unrelated user files.
  Test those restrictions before enabling organisational data.
- [x] Exercise missing binaries, incompatible versions, crashes, concurrent
  requests, client exit and cancellation during loading and generation.
  *[test_helper.py](apps/models/test_helper.py) does, against a stand-in
  llama-server. A llama-server too old for Unix sockets fails like a crash, with `load_failed`.*

**Ready when** a fixture client can finish or cancel a request offline without
leaving a process, socket or prompt file behind. If isolation is unavailable,
keep organisational integration disabled and explain why.

Runtime isolation is not built yet: it needs a sandbox such as bubblewrap,
a new dependency to record under the principles first. Until then the helper's
`discover` reports `"isolation": "none"`, and clients use example data only.

### 3. Pilot Planner with example data

- [x] Add the read-only action to one product view. Keep the helper optional
  at build time and runtime. Reuse the existing calculation and ledger checks.
  *16 Dec 2026: **Explain locally**, at the foot of Planner's "How was this
  calculated?", built on its trace ([local.vala](apps/planner/src/local.vala)).
  The helper client and the answer sheet are [Models' client](apps/models/client/),
  compiled into Planner; Models itself is needed only at run time. Enabled only on
  the unchanged example economy while the helper reports no isolation.*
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

### 4. Expand only after the pilot

| Candidate | First bounded task | Excluded information or action |
| --- | --- | --- |
| Writer | Draft a revision of selected text with a preview | Unselected text and automatic replacement |
| People's Archive | Summarise a selected passage with page references | Shelf-wide indexing or hidden retrieval |
| Resources | Explain aggregate stock changes | Handler names, notes, small identifiable groups and ledger writes |
| Council | Draft an agenda from selected public proposals | Private votes, member profiles and official minutes without review |

Each client needs a separate data review and explicit user action. Treat document
text as untrusted content. Generated text must never invoke tools, execute commands
or authorise operations. Defer desktop-wide search, background agents and automatic
document access. Consider Vulkan only after CPU measurements identify a need.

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

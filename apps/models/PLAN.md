# Models implementation guide

**Goal.** Someone with no background in AI can see which models are on their
computer and where each came from, get one safely, ask it a question, and
always tell the model's words from their own and from the figures they rely on.

**Status (17 Dec 2026) — built, awaiting desktop checks.** The owner chose to
rebuild the window in Vala over a Python helper (option B below) on 16 Dec 2026,
and answered the design's two questions the same day: the window keeps its
answers until it closes, and a download carries on after the window closes
([the answers](#the-owners-answers-16-dec-2026)). On 17 Dec 2026 the owner asked
for it to be built: the Vala window replaced the PyGObject one in `models.py`
(version 0.2.0), and the [README](README.md) describes it. What's left is
checked on real hardware: the notifications, Orca, and an upgrade on Arch. The [Local AI plan](../../LOCAL-AI-PLAN.md) governs privacy, the
helper's protocol and the Planner pilot; this page governs the Models app.
Treat unchecked items as proposals.

## Why it changes

The engine is sound: pinned downloads with SHA-256 checks, resume, header-checked
imports and a private Unix socket. The window around it isn't:

- **One model, two names.** A download appears under "On this computer" by its
  file name (`Qwen3-0.6B-Q8_0`) and again under "Available" as "Qwen3 0.6B ·
  Installed".
- **Provenance is invisible.** An installed model shows only its size; an import
  is marked only by a `Local - ` prefix in its file name. LOCAL-AI-PLAN step 1
  asks for source, licence and verification status.
- **Work locks the window.** A download greys out the library and disables the
  tabs, so nothing else can be done; progress is a bare percentage at the foot of
  the window, not on the model.
- **Off the design.** Every installed model has a filled accent button; the
  theme is copied in part (no popovers or surfaces), so the tabs and drop-down
  don't match the other apps; the prompt's focus ring is a square inside a round
  panel; the button order is reversed; Stop is far from the action it stops.
- **Generated text isn't marked.** Nothing names the model that wrote an answer,
  an interrupted answer looks finished, and there's no Copy.
- **Hard to reach.** Repeated "Use" and "Remove…" buttons have no accessible
  context, the progress bar has no name, and each refresh rebuilds the library,
  losing focus and scroll position.
- **The wrong toolkit for a desktop app.** [AGENTS.md](../../AGENTS.md) asks for
  Vala, GTK 4 and GLib/GIO; the Planner adapter the Local AI plan proposes needs a
  helper that isn't tied to a window anyway.

## Architecture (option B)

```
crimson-models (Vala, GTK 4)          Planner, later (Vala)
        │  one JSON request on stdin, events as JSON lines on stdout
        ▼
crimson-models-helper (Python standard library, engine.py)
        │  private Unix socket in a temporary directory
        ▼
llama-server (llama.cpp, separately installed)
```

- **One engine, two clients.** The helper owns storage, verification, locking,
  downloads, imports and inference, so the window and Planner follow the same
  rules. The window draws; it never touches model files itself.
- **Protocol version 1**, as the [Local AI plan's interface](../../LOCAL-AI-PLAN.md#proposed-application-interface)
  describes. One process per request. Tasks: `discover`, `ask`, `download`,
  `import`, `remove` and `check` (hash an installed file again), and Planner's
  `explain_proposal`. Events: `status`,
  `progress` (bytes done, bytes in all, bytes a second), `delta`, `done` and
  `error` (a code and a sentence for the person). Every request ends in exactly
  one `done` or `error`. Prompts and answers never reach stderr or a log.
- **Locks.** Writing to the library takes the library lock per file. Asking takes
  a separate generation lock: a second `ask`, from Models or Planner, gets a
  `busy` error at once, never a queue. Downloading and asking can run together.
  A held lock is a message, never a traceback.
- **Cancellation.** The client closes the helper's stdin, then sends SIGTERM
  after two seconds; the helper kills llama-server, removes the socket and exits.
  A download keeps its `.part` file, so cancelling it is pausing it.
- **Closing the window.** Asking stops, as now. A download carries on: Models
  holds its application open while a download helper runs, with no window, and
  quits when the last download finishes, fails or is paused. Opening Models
  again shows the same window, with the download on its row. Logging out or
  shutting down ends it like a pause, keeping the `.part` file for **Resume**.
- **Provenance index.** `library.json` beside the models records, per file: its
  source (`qwen` or `your-file`), SHA-256, whether that matched a publisher's
  digest, the date added and, for your own files, the original base name (never
  a path). An older library has no index: a file with a catalogue name and its
  catalogue size counts as a verified download, since downloads were checked
  before being renamed; a `Local - ` file counts as your own, unverified. **Check
  again** rehashes a file and updates the index.
- **Nothing else moves.** The app ID `org.crimsonbanner.Models`, the package
  `crimson-models`, its desktop file and the library in
  `$XDG_DATA_HOME/crimson-models` stay. The package keeps `python` for the helper
  and drops `python-gobject`; Meson builds the window like the other apps, on
  `crimson-gtk/theme.vala`.
- **Sources.** `src/library.vala` (the library and its states, no GTK, unit
  tested), `client/helper.vala` and `client/answer.vala` (the helper client and
  the answer view, written to be compiled into Planner too, as `apps/exchange` is),
  `src/library-page.vala`, `src/ask-page.vala`, `src/window.vala`, `src/main.vala`;
  `helper.py` beside `engine.py`.

## Design

This is the original design. The window has since gained a fourth page, **Assistant**, and opens on
it. The [README](README.md) describes the app as it is now.

DESIGN.md is the brief: graphite, one accent, crimson-gtk's classes and tokens
only, plain words. The window is built like the planning suite's (Planner,
Resources, Council): a sidebar with the app's name and three pages, **Library**,
**Ask** and **How it works**, and the page beside it, left-aligned.

**The one distinctive thing: the model's words are set in a serif.** Answers
appear in Noto Serif on a sunk *answer sheet*; everything a person types, and
every figure the app itself states, is in the interface's sans. DESIGN.md
already keeps the serif for long reading. Here it also says, at a glance and
without a label to read, *these words came from a model*. Planner's **Explain
this proposal** will use the same sheet beside its own figures, so the
distinction holds across the suite. Everything else stays quiet so that this
reads.

Mockups below are drawn with GTK on crimson-gtk, at 1040 by 760, with sample
data. They show the layout and the words, not finished code.

### Library

![The library: two models on this computer, one paused and one downloading from Qwen](design/library.png)

- **Each model once,** in one of two panels: *On this computer* and *Download
  from Qwen*. A model moves from the second to the first when it's ready.
- **A row says what it is in a sentence,** not a string of tags: "From Qwen, and
  matches the SHA-256 they published. Apache 2.0 licence, Q8_0." / "Added from your
  own file on 16 December 2026. No publisher's digest to check it against, so
  only use it if you trust where it came from." The catalogue's own sentence
  replaces the positional "Smallest / Mid-size / Largest" labels.
- **States are badges** (VERIFIED, YOUR FILE, PAUSED, DOWNLOADING); none is
  filled with the accent. The only filled accent is **Ask** on the model used
  last. Remove, Check again and Details (address, revision, digest, licence)
  are in each row's **⋯** menu, named "More for Qwen3 0.6B" for a screen reader.
- **Progress lives on the row:** a bar and "1.1 GB of 2.5 GB · 4.2 MB a second ·
  about 6 minutes left", with Pause beside it. The rest of the window stays usable.
- **Downloads carry on in the background.** Closing the window during a download
  sends a notification at once, so background network use is never silent:
  "Qwen3 4B is still downloading. 1.1 GB of 2.5 GB. Models keeps going after you
  close it." with **Pause** and **Open Models**. When it ends: "Qwen3 4B is ready
  to ask." with **Ask**, or what went wrong and **Try again**. Nothing else is
  sent while it runs; a single notification is updated, not repeated.
- **Figures in the LCD:** free space on the drive, models in the library, and the
  computer's memory, as facts. The app doesn't judge whether a model fits;
  the Local AI plan publishes only measured recommendations. The caption under
  the list says what to do instead.
- **Add a model file…** is the page's action; a `.gguf` dropped on the window does
  the same, as Planner takes dropped reports. The import still asks first.
- **Empty:** the empty-state component, "No models yet", with the smallest
  download offered first.

The same page in light, and with no models yet:

![The library in light](design/library-light.png)
![The library with no models](design/empty.png)

### Ask

![The same question answered by two models, kept one above the other](design/ask.png)

- **Top:** the page title, the model drop-down and an answer-length drop-down
  (Short, Medium or Long: 256, 512 or 1,024 tokens). Threads move to a settings
  popover with a sentence ("Use up to 2 of this computer's 8 cores"), out of the
  way of a first question.
- **The answer sheet** names who wrote it and when, before the answer: "Written by
  Qwen3 0.6B on this computer at 4:52 AM. Check it against the figures before you
  rely on it." Then the question that produced it, in the sans, then the answer in
  the serif. Below, in a caption: "64 words in 14 seconds · 6.1 tokens a second",
  and **Copy**. The figures are shown, never recorded.
- **Conversations are in tabs** (asked for by the owner on 23 Dec 2026, on Assistant
  too): a row under the title, each tab named after its first question, with its own
  answers, half-typed question and model. `src/conversations.vala`.
- **Answers are kept until their tab or the window closes,** each on its own sheet, oldest at
  the top and the newest beside the question field. Ask the same question of two
  models and their sheets sit one above the other to compare, each naming its
  model. They're held in memory only: never written to disk, a cache or the
  clipboard unless **Copy** is pressed. A tab keeps the last 50; when one
  drops off the top, a caption says so. **Clear conversation** clears them at once.
- **A question goes with what was said before it in its tab** (since 23 Dec 2026;
  until then each was asked on its own): the finished answers and their questions,
  the newest 12,000 bytes, never the desktop's replies or another tab. The caption
  says so. To ask two models the same thing without one reading the other's
  answer, ask in two tabs.
- **Your question** sits at the bottom, as in a conversation. The field empties when
  it's sent, and gets the question back if nothing came of it.
- **Asking turns Ask into Stop** in the same place, the one filled accent.
  **Escape** stops too. While it writes, the sheet says "Qwen3 0.6B is writing on
  this computer…" and counts words; loading first says "Loading Qwen3 0.6B… The
  first answer takes longest."
- **Stopped is marked:** an INCOMPLETE badge, the text ends in "…", and the caption
  says "You stopped this answer after 58 words. What's there is unfinished." A
  failure is said the same way, with what to do.

![A stopped answer, marked incomplete](design/ask-stopped.png)

- **Without llama.cpp,** the sheet is the empty state, "llama.cpp isn't
  installed", with **Open Software** (`crimson-software --search llama-cpp`), and
  no question field until there is something to ask with. With no model, the same
  place offers the Library.

![Ask without llama.cpp](design/ask-missing.png)

### How it works

One panel of five short paragraphs: everything runs on this computer; downloads
happen only when chosen, and what Hugging Face sees; a download carries on after
the window closes, with a notification, until it finishes or is paused;
answers stay only until their tab or the window closes; your own files are copied,
not checked; answers can be wrong, and why they're set in a different typeface.
Then where the library is kept, and that a file can be copied to another
computer. The sidebar's foot keeps one line: "Runs on this computer. Nothing
leaves it unless you download a model."

### Keyboard and screen reader

- Tab order follows reading order; **F6** moves between the sidebar and the page,
  as in Settings and Software. **Ctrl+Enter** asks, **Escape** stops.
- Every repeated control is named for its model ("Ask Qwen3 0.6B", "More for
  mistral-7b-instruct"); the progress bar is named for the download.
- Answers are announced when finished, not token by token: a screen reader hears
  "Answer from Qwen3 0.6B, 64 words", then reads the sheet on request.
- Refreshing updates rows in place; focus stays on the control that was used.

## Delivery

### 1. The helper and its protocol

- [x] Add `helper.py` with protocol version 1 over `engine.py`, and the
  provenance index with the migration above. Split the request lifecycle out of
  the window as LOCAL-AI-PLAN step 2 asks, keeping `models.py` working meanwhile.
  *16 Dec 2026: `helper.py` speaks version 1 for `discover`, `ask` and
  `explain_proposal`, over the same `engine.answer` as `models.py`. Still to
  come: `download`, `import`, `remove`, `check`, `progress` and `library.json`;
  `discover` meanwhile tells a download from your own file by catalogue name and size.
  17 Dec 2026: all of those, with the catalogue, free space, memory and cores in
  `discover`, and a lock per library file (`engine.library_lock`).*
- [x] The generation lock and `busy`; held locks as messages; nothing from a
  prompt or answer in stderr. *`engine.generation_lock` is shared by both windows
  and the helper; `test_helper.py` holds it and gets `busy`, and checks stderr.*
- [x] Tests with a fake `llama-server` and recorded events: finish, cancel while
  loading and while writing, crash, busy, unknown version, oversized request,
  path traversal and symlinks in model IDs, a library from before the index.
  *All in `test_helper.py`; the library's tasks run in its process with the
  network replaced (`Library`): download, pause and resume, busy, import, remove,
  check, a changed file, and a library from before the index.*

**Check:** a fixture client finishes and cancels an `ask` offline, leaving no
process, socket or temporary file; a second `ask` meanwhile gets `busy`.

### 2. The Library in Vala

- [x] Meson build, the sidebar window and the Library page as designed, on the
  helper; `src/library.vala` unit tested without GTK (`test/unit.vala`).
- [x] Downloads on their rows with figures, pause and resume, discard, import by
  choosing or dropping, remove, check again, details.
- [x] Headless pictures in `check.sh` and CI (library, downloading, empty, light).
  *`tools/ci-part.sh models`, with `test/fake-helper.py` describing the library.*
- [x] Downloads after the window closes: the application held open, the
  notification sent at once and updated, Pause and Open Models from it, quitting
  when the last download ends, and logging out treated as a pause.
  *17 Dec 2026: built (`src/downloads.vala`, `ModelsApp`); not yet seen on a
  desktop session, where the notification server is.*

**Check:** a download paused and resumed across a restart arrives verified; the
window stays usable throughout; closing the window mid-download keeps it going,
notifies once, and leaves no process once it's done; a library made by the
Python window opens with the right provenance.

### 3. Ask and the answer sheet

- [x] `client/answer.vala`, the sheet, independent of Models' window so Planner
  can use it; the Ask page around it.
  *16 Dec 2026: [client/answer.vala](client/answer.vala) and the protocol client
  [client/helper.vala](client/helper.vala) exist, used first by Planner's
  **Explain locally**; the Ask page is still to come. 17 Dec 2026: `src/ask-page.vala`.*
- [x] Stop in place, Escape, Ctrl+Enter, incomplete and failure states, the
  no-runtime and no-model states, Copy.
- [x] Answers kept in memory until the window closes, at most 50, with Forget
  answers; each question sent on its own. *Since 23 Dec 2026 a tab keeps its own
  answers, and they're sent with the next question.*
- [ ] Pictures of an answer, a stopped answer and a missing runtime; Orca hears
  the model's name before its answer. *The pictures are drawn (`models-ask`,
  `models-ask-stopped`, `models-ask-missing`, and `models-asking` through the real
  helper); the announcement is made with `Gtk.Accessible.announce`, still to be
  heard with Orca.*

**Check:** stopping mid-answer marks it incomplete and leaves no process; closing
the window while it writes stops it; after asking, forgetting and closing,
nothing of any question or answer remains on disk.

### 4. Retire the Python window

- [x] Remove `models.py`; PKGBUILD installs the Vala window and the helper and
  drops `python-gobject`; Meson, `app.json`, the README and `screenshot-1.png`
  follow; `check.sh` and CI build and draw it.
- [ ] Clean install, upgrade from the Python window and removal on Arch, with
  and without llama.cpp; models survive removal (LOCAL-AI-PLAN step 1).
  *CI's Arch packages job installs 0.2.0 without llama.cpp, asks its helper, and
  checks a model survives removal. The upgrade from 0.1.0 and a run with
  llama.cpp are still to be done on a real install.*

**Check:** a second maintainer installs, uses and removes it from the README alone.

Then LOCAL-AI-PLAN step 3, the Planner pilot, reuses `client/helper.vala` and
`client/answer.vala` unchanged.

## The owner's answers (16 Dec 2026)

1. **Answers are kept in memory until the window closes,** so two models' answers
   to the same question can be compared. Never written to disk.
2. **A download carries on in the background** after the window closes, with a
   notification as soon as it does and when it ends.

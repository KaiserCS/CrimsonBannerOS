# Models

Models is an optional app for keeping single-file GGUF language models on this
computer and asking them questions there. Its window is Vala and GTK 4 on
crimson-gtk; everything it does to the files is done by its helper,
`crimson-models-helper` (Python's standard library over [engine.py](engine.py)),
which Planner's **Explain locally** and **Copilot** use too. The design and its
reasons are in [PLAN.md](PLAN.md).

![The library: two models on this computer, one paused download and one to download](screenshot-1.png)

See the [Local AI integration plan](../../LOCAL-AI-PLAN.md) for how Planner uses a model.

## Build and run from the checkout

On Arch or CachyOS, from the source root:

```sh
sudo pacman -S --needed vala gtk4 json-glib meson ninja python bubblewrap llama-cpp
apps/models/build.sh
CRIMSON_MODELS_HELPER="$PWD/apps/models/helper.py" apps/models/build/crimson-models
```

`CRIMSON_MODELS_HELPER` points the window at the helper in the tree; an installed
Models finds `crimson-models-helper` on PATH. The library works without llama.cpp;
asking needs a current
[llama-server](https://github.com/ggml-org/llama.cpp/tree/master/tools/server)
on PATH with Unix socket and offline support. No system service is required.
The package is built with `CRIMSON_TREE="$PWD/../.." makepkg` inside `apps/models`,
and published to Software's Crimson Banner tab with `tools/publish-app.sh apps/models`
([app packaging](../README.md)).

## Use a model

1. **Library** lists each model once: under *On this computer* when it's ready,
   under *Download from Qwen* until then. A row says where the model came from,
   with a badge: VERIFIED (matches the SHA-256 Qwen published), YOUR FILE, or
   DOESN'T MATCH (a download that has changed since; remove it and download it again).
2. **Download** contacts Hugging Face and its delivery hosts, only when you
   choose it. They see your IP address and the file. Progress is on the row,
   and the rest of the window stays usable. **Pause** keeps the partial file;
   **Resume** carries on from it, after a restart too, and **Discard…** deletes it.
   A server without range support restarts the transfer.
3. Closing the window during a download doesn't stop it: Models stays running
   without a window, says so at once in a notification with **Pause** and
   **Open Models**, and tells you again when the model is ready or the download
   failed. Opening Models again shows the download on its row. Logging out pauses it.
4. **Add a model file…**, or dropping a `.gguf` on the window, copies a file of
   your own into the library after asking. Only the header is checked: nothing
   can establish where it came from. Choose files you trust.
5. Each row's **⋯** menu has **Check again** (hash the file again and record
   the result), **Details** (address, revision, digests, licence) and
   **Remove…** (delete the library's copy; an original you added is untouched).
6. **Ask** asks the chosen model. **Ctrl+Enter** asks too; **Ask** turns into
   **Stop** while it writes, and **Escape** stops. Each question is asked on its
   own, with a fresh CPU process and a 4,096-token context. The answer length
   (Short, Medium or Long: 256, 512 or 1,024 tokens) and the cores it may use
   (the settings button) suit it to your computer. A model's file size isn't
   the memory it needs: start small.
7. Every answer sits on its own sheet, in a serif, naming the model that wrote it
   and when. A stopped answer is marked INCOMPLETE and ends in "…". **Copy** puts
   it on the clipboard. Answers are kept, at most 50, until the window closes or
   **Forget answers**; they're never written to disk.
8. **How it works** says all this in five short paragraphs, and where the library is.

**F6** moves between the sidebar and the page. Repeated controls carry their
model's name for a screen reader ("Ask Qwen3 0.6B", "More for Qwen3 0.6B"), and
an answer is announced when it's finished, with its model's name first.

Models keeps files in `$XDG_DATA_HOME/crimson-models`, normally
`~/.local/share/crimson-models`, with `library.json` beside them recording each
file's source, SHA-256, whether it matched the publisher's digest, the day it
was added and, for your own files, the original file name (never its folder).
A library from before `library.json` is read as it was: a file with a catalogue
name and size is a verified download, anything else is your own file. Removing
the package leaves the folder. Copy a complete GGUF to another computer to add
it there. Keep enough free space for the file plus a 64 MiB reserve. The only
other thing Models writes is the name of the model asked last, in
`~/.config/crimson-models/last-model`, so its **Ask** stays the highlighted one.

## Provenance and privacy

[The bundled catalogue](catalog.json) pins the official Qwen3 GGUF repositories
by revision, filename, byte count and SHA-256. The selected weights are labelled
Apache-2.0 by Qwen. Review the model cards and licence before redistribution.

- [0.6B Q8_0](https://huggingface.co/Qwen/Qwen3-0.6B-GGUF)
- [1.7B Q8_0](https://huggingface.co/Qwen/Qwen3-1.7B-GGUF)
- [4B Q4_K_M](https://huggingface.co/Qwen/Qwen3-4B-GGUF)

The app verifies downloads against the installed catalogue before renaming a
partial file. Trust depends on the source of the app and catalogue. Weights
are downloaded separately. No model is executed automatically.

The question goes to a private Unix socket in a temporary directory. The helper
requests offline inference, opens no TCP listener and saves no chat history.
With [bubblewrap](https://github.com/containers/bubblewrap) installed (a
dependency of the package), llama-server runs in a sandbox: no network, not even
loopback; no environment; and of your files only the one model, read-only, and
a private folder for its socket. The system's programs and libraries are visible
read-only. Without bubblewrap, or where it can't make a sandbox, llama-server runs
with your user privileges, and the helper says so. Use a trusted runtime and
model. Check generated text against original sources.

## The helper

`crimson-models-helper` is how other apps use a model: Planner's **Explain
locally** and its **Copilot** are its clients. It reads one JSON request on standard input
and writes events as JSON lines on standard output, as the [Local AI plan's
interface](../../LOCAL-AI-PLAN.md#proposed-application-interface) describes;
[helper.py](helper.py) lists its tasks and error codes: `discover`, `ask` and
Planner's tasks, and the library's own, `download`, `import`, `remove` and
`check`, which report `progress` events. Models' window is a client like
Planner, and only one answer is written at a time between them: a second request
gets `busy` rather than waiting. Writing a library file takes that file's lock,
so the same download can't run twice. A client keeps standard input
open while it waits; closing it stops the answer. The helper contacts no host and
writes nothing of a request to standard error. `discover` reports
`"isolation": "bubblewrap"` when llama-server will run in the sandbox above (it
tries the sandbox once with `true`, never a model), and `"none"` otherwise;
clients give a model a real plan's figures only in the sandbox.
`CRIMSON_MODELS_SANDBOX=off` turns the sandbox off, for diagnosis, and
`discover` then says `"none"`.

## Verify

`./check.sh --app models` builds the window, runs its tests and draws it, or
from the repository root: `meson test -C apps/models/build --print-errorlogs`,
which runs the library's Vala tests (`test/unit.vala`, no GTK),
`test_models.py` and `test_helper.py`. They use memory fixtures, temporary
directories and a stand-in llama-server, without a model or network.
`test/fake-helper.py` stands in for the helper when the window is drawn
(`tools/ci-part.sh models` draws every page). Where bubblewrap can
make a sandbox, a stand-in also checks from inside it that it can't reach a file
in your home, a listener on the loopback, your environment or anything but its
model; elsewhere those tests are skipped.
For a manual check: start a download, close the window and check the
notification, pause it from there, open Models and resume; ask the model offline,
stop an answer, then close the window and confirm no `llama-server` or helper is left.

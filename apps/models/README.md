# Models

Models is an optional GTK 4 app for managing single-file GGUF models and running
individual prompts locally. It works independently of Planner and has no access
to Planner through an application integration.

![The model library with three Qwen downloads](screenshot-1.png)

See the [Local AI integration plan](../../LOCAL-AI-PLAN.md) for the proposed Planner pilot.
The window is being rebuilt in Vala over a helper process; see [the design and steps](PLAN.md).

## Run from the checkout

On an up-to-date Arch installation with the extra repository enabled, run
these commands from the source root.

```sh
sudo pacman -S --needed gtk4 python python-gobject ca-certificates llama-cpp
python3 -B apps/models/models.py
```

The library works without llama.cpp. **Ask locally** requires a current
[llama-server](https://github.com/ggml-org/llama.cpp/tree/master/tools/server)
on PATH with Unix socket and offline support. No system service is required.
To build the optional Arch package, run `CRIMSON_TREE="$PWD/../.." makepkg`
inside `apps/models`. Distribution through Software requires separate publication.

## Use a model

1. Choose **Download** or **Import GGUF…**. Downloads contact Hugging Face and
   its delivery hosts only on request. They can see your IP address and selected
   file. **Pause** keeps the partial file. Resume after a restart, or discard
   the partial file to free space. A server without range support restarts the
   transfer. A blocked network read can delay cancellation until timeout.
2. For import, choose a trusted, local, single-file GGUF v2 or v3 model. The
   app copies it and checks its header. This cannot establish authenticity or
   runtime compatibility. Verify its origin and digest separately.
3. Choose **Use**, enter a prompt, then **Generate**. Each request starts a
   fresh CPU process with a 4,096-token context. Limit threads and output tokens
   to suit your machine. Model file size excludes runtime memory. Start small.
4. **Stop** ends generation. **Clear** clears the visible prompt and response.
   **Remove** deletes the library copy after confirmation. Imported originals
   are unaffected.

Models keeps files in `$XDG_DATA_HOME/crimson-models`, normally
`~/.local/share/crimson-models`. Copy a complete GGUF to another computer for
offline import. Keep enough free space for the file plus a 64 MiB reserve.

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

The prompt goes to a private Unix socket in a temporary directory. The app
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
[helper.py](helper.py) lists its tasks and error codes. It answers with the same
engine as the window, and only one answer is written at a time between them:
a second request gets `busy` rather than waiting. A client keeps standard input
open while it waits; closing it stops the answer. The helper contacts no host and
writes nothing of a request to standard error. `discover` reports
`"isolation": "bubblewrap"` when llama-server will run in the sandbox above (it
tries the sandbox once with `true`, never a model), and `"none"` otherwise;
clients give a model a real plan's figures only in the sandbox.
`CRIMSON_MODELS_SANDBOX=off` turns the sandbox off, for diagnosis, and
`discover` then says `"none"`.

## Verify

Run `python3 -B apps/models/test_models.py` and `python3 -B apps/models/test_helper.py`
from the repository root. The tests use memory fixtures, temporary directories
and a stand-in llama-server, without a model or network. Where bubblewrap can
make a sandbox, a stand-in also checks from inside it that it can't reach a file
in your home, a listener on the loopback, your environment or anything but its
model; elsewhere those tests are skipped.
For a manual check, interrupt and resume a download, launch the installed
model offline, stop a response, then close the app and confirm the child exits.

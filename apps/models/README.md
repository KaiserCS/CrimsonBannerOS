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

## Voice Assistant

Models opens on **Assistant** by default. You can also open **Voice Assistant**
from Start or run
`crimson-models --page assistant`. The shortcut works when Models is already
open. Type a question and press **Enter**, or use **Talk** and **Finish**.
**Ctrl+Space** toggles recording while on this page. The microphone is off on
startup.

### Wake word

In **Voice setup** → **Wake word**, enter a word or phrase such as **Hey Crimson** and choose
**Save**. Save a blank field to remove it. If you say just the phrase, wait for
the prompt, then start speaking within eight seconds.

**From the desktop, with Models closed.** Tick **Listen from the desktop, even
with Models closed** in the same place, or **Listen for Voice Assistant’s wake
word** in Settings → Taskbar, or choose **Listen for “Hey Crimson”** in the
taskbar’s right-click menu. It is off until you turn it on, and the choice is
kept when you sign out. Say “Hey Crimson, open Paint” at any time: the taskbar’s
Voice Assistant opens with the answer, listens again, and closes itself after
half a minute unless you use it.

- The taskbar’s microphone lights up red while the desktop listens, and is shown
  then even if you have hidden it.
- The microphone stays on while you’re signed in. It is off on the lock screen,
  while the assistant answers and while Models itself is listening or answering.
- Whisper runs each time someone near the computer stops speaking, so talk, music
  or a film in the room uses the processor. Turn it off where that matters.

**From the Assistant page only.** With the desktop not listening, **Listen for
wake word** on the page waits for one request.

The microphone stays on while the page waits, and the red ring shows it.
The page’s listening ends after one request, when you choose **Stop**, or when
you switch away.

Either way, Voice Assistant keeps only what is being said now and up to four earlier phrases in
memory, checks each one locally with Whisper once the speaker pauses, and
discards unrelated speech. A request is heard whole for up to 12 seconds.
Anyone within microphone range can trigger a request, and so can a recording.
The phrase can't start with a command word such as Open or What.
**Talk** and the taskbar microphone still work with or without the phrase.

### Personality

Every local model is asked to be a loyal, helpful comrade: honest and practical,
never flattering. It advises on economic matters, from a household budget to a
workplace or a plan, by explaining the choices, who gains, who pays and what is
uncertain. It also helps with day-to-day tasks. Check important advice yourself.

Say **Hello** or ask **What are your values?** to meet the assistant.
These replies work without a language model. **Preview voice** plays the same
greeting. Both the Assistant page and the taskbar use this personality.

Every run also starts with the same short statement of socialist values:
solidarity, workers' dignity and democratic control of shared resources. It
applies to every model and to Assistant, **Ask model** and Planner alike, and
is written once, as `VALUES` in [helper.py](helper.py). Values guide advice.
They never replace facts, and Planner's rules about figures still come first.

Assistant also asks for short spoken answers. Try **How can we share weekend
shifts fairly?** It might suggest asking everyone about their needs and
agreeing on a rotation together. Everyday questions should get a direct
answer. Results depend on the model.

### Project policy and Marxist literature

Ask directly in **Assistant** or through the taskbar microphone. For example,
try “What did Marx mean by surplus value?”, “How does Lenin describe
imperialism?” or “How do we handle a team falling behind?” You can also ask
how a reading relates to project policy. No mode switch or prefix is required.

For every question sent to the Assistant’s local model, the helper checks
[Principles](../../PRINCIPLES.md) and the reading notes below. It selects
relevant passages by title, author and topic. Only Principles establishes
project policy. The assistant asks the model to distinguish the authors’
views from project decisions. Expand **Sources** below an answer to see which
references the model received. Check the original sources before relying on a summary.

Policy sections are used only when a question is about this project or how its
people work together, so everyday questions get no sources. General and historical
questions can use a reading without naming an author: try “What is alienation?”
or “How did the Soviet Union approach planning?” The model is told to treat a
note as one author's argument, add general knowledge and say when it is unsure.
When a question names Marx, Engels, Lenin, Luxemburg, Mao or Stalin and no
reading covers it, the answer says that it comes from the model's memory. Desktop commands still run
locally before model inference. No archive connection is needed. Do not paste
personal or workplace records. **Ask model** and Planner don't use these sources.

#### Reading list

The [offline catalogue](guide_readings.py) contains short paraphrases.
Each link opens the cited text at the [Marxists Internet Archive](https://www.marxists.org/).
Dates identify the works and can differ from the dates of publication or translation.

- [Karl Marx, Economic and Philosophic Manuscripts (1844), first manuscript, “Estranged Labour”](https://www.marxists.org/archive/marx/works/1844/manuscripts/labour.htm)
- [Karl Marx, Theses on Feuerbach (1845), II, III and XI](https://www.marxists.org/archive/marx/works/1845/theses/theses.htm)
- [Friedrich Engels, The Principles of Communism (1847), questions 1–3](https://www.marxists.org/archive/marx/works/1847/11/prin-com.htm)
- [Karl Marx, Wage Labour and Capital (1847), “Relation of Wage-Labour to Capital”](https://www.marxists.org/archive/marx/works/1847/wage-labour/ch06.htm)
- [Karl Marx and Friedrich Engels, Manifesto of the Communist Party (1848), chapter I](https://www.marxists.org/archive/marx/works/1848/communist-manifesto/ch01.htm)
- [Karl Marx, A Contribution to the Critique of Political Economy (1859), preface](https://www.marxists.org/archive/marx/works/1859/critique-pol-economy/preface.htm)
- [Karl Marx, Value, Price and Profit (1865), sections VII–IX](https://www.marxists.org/archive/marx/works/1865/value-price-profit/ch02.htm)
- [Karl Marx, Capital, Volume I (1867), chapter 1, sections 1 and 4](https://www.marxists.org/archive/marx/works/1867-c1/ch01.htm)
- [Karl Marx, The Civil War in France (1871), third address, “The Paris Commune”](https://www.marxists.org/archive/marx/works/1871/civil-war-france/ch05.htm)
- [Karl Marx, Critique of the Gotha Programme (1875), part I, point 3](https://www.marxists.org/archive/marx/works/1875/gotha/ch01.htm)
- [Friedrich Engels, Socialism: Utopian and Scientific (1880), chapter III](https://www.marxists.org/archive/marx/works/1880/soc-utop/ch03.htm)
- [Friedrich Engels, The Origin of the Family, Private Property and the State (1884), chapter II, part 3, “The Pairing Family”](https://www.marxists.org/archive/marx/works/1884/origin-family/ch02c.htm)
- [Rosa Luxemburg, Reform or Revolution (1899), chapter VIII](https://www.marxists.org/archive/luxemburg/1900/reform-revolution/ch08.htm)
- [V. I. Lenin, What Is to Be Done? (1902), chapter IV, section C](https://www.marxists.org/archive/lenin/works/1901/witbd/iv.htm)
- [V. I. Lenin, The Three Sources and Three Component Parts of Marxism (1913), introduction and I–III](https://www.marxists.org/archive/lenin/works/1913/mar/x01.htm)
- [V. I. Lenin, Imperialism, the Highest Stage of Capitalism (1916), chapter VII](https://www.marxists.org/archive/lenin/works/1916/imp-hsc/ch07.htm)
- [V. I. Lenin, The State and Revolution (1917), chapter I, sections 1–2](https://www.marxists.org/archive/lenin/works/1917/staterev/ch01.htm)
- [Mao Zedong, On Practice (1937), paragraphs 5–8 and conclusion](https://www.marxists.org/reference/archive/mao/selected-works/volume-1/mswv1_16.htm)
- [Mao Zedong, On Contradiction (1937), section IV](https://www.marxists.org/reference/archive/mao/selected-works/volume-1/mswv1_17.htm)
- [Mao Zedong, Some Questions Concerning Methods of Leadership (1943), points 2 and 4](https://www.marxists.org/reference/archive/mao/selected-works/volume-3/mswv3_13.htm)
- [J. V. Stalin, Economic Problems of Socialism in the USSR (1951), remarks, section 3](https://www.marxists.org/reference/archive/stalin/works/1951/economic-problems/ch04.htm)

To add a reading, check the cited section, write an original summary and
record the author, work, date, section, path from the site root and topic phrases
in `guide_readings.py`. List a topic that is also an everyday phrase in
`EVERYDAY` in `project_guide.py`, so it needs an author or a theoretical or
historical question. Add a representative question to `test_helper.py`. Run `python3 -B test_helper.py -k guide` from this directory. The tests run
offline, so check links and summaries against the archive separately.

### Taskbar microphone

Select the microphone next to **Task View** to open the popup and start
one recording immediately. Press **Finish** or **Ctrl+Space** to submit it.
The recording ends after 30 seconds at most. **Cancel**, **Escape**, clicking
outside the popup or locking the screen discards the turn. Select **Talk**
to ask again. If speech input isn't ready, the popup explains what's missing.
**Voice setup** opens Assistant in Models, where you can choose a speech
model and reply voice. The popup uses the last model asked in Models, or the
first one in the library if that model is unavailable. **Speak voice replies**
applies to both interfaces.

Right-click the taskbar and choose **Hide the Voice Assistant button** or
**Show the Voice Assistant button**. You can also change this in **Settings**
→ **Taskbar**. The setting applies to every display and survives
sign-out. Hiding the button leaves the Start shortcut available.

### Enable English speech on Arch

1. Install the optional tools with
   `sudo pacman -S --needed ffmpeg whisper-cpp libpulse python-pip`. Recording uses the
   default PulseAudio input, including PipeWire's PulseAudio compatibility
   service. The text field works without any of these programs.
2. If you see **Set up input**, select it to see what is missing. For speech
   recognition, use **Download Whisper Base English** to open
   [ggml-base.en.bin](https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-base.en.bin)
   on Hugging Face in your browser (148 MB). Save it somewhere permanent.
   Under **Voice setup** → **Input** → **Choose speech model**, select that file or a
   trusted English whisper.cpp model you already have. **Talk** appears
   when all three requirements are met. The microphone stays off until
   you press **Talk**, **Ctrl+Space** or **Listen for wake word**, or have the
   desktop [listen for the wake word](#wake-word).
   The app remembers the path in `$XDG_CONFIG_HOME/crimson-models/whisper-model`
   (normally under `~/.config`). With no selection it looks in
   `$XDG_DATA_HOME/crimson-models/ggml-base.en.bin`.
3. For general questions, install `llama-cpp`, add a GGUF in **Library** and
   choose it in **Assistant**. This is separate from the speech model.
   Assistant uses the existing Models helper and its generation lock. Each
   request includes the question, the model's earlier answers
   [in the same tab](#conversations-in-tabs) and a short instruction for
   spoken answers. The page flags an unavailable sandbox. Keep sensitive
   information out of the question, especially when isolation is unavailable.

Press **Finish** to transcribe and submit, or wait for the 30-second limit.
**Escape** cancels recording, transcription, generation or playback. Leaving
the page also stops a turn. Changing windows while recording cancels capture.
The app passes audio in memory to `whisper-cli`, which runs as your user.
**Clear** empties the conversation in front.
Under **Voice setup** → **Reply voice**, **Speak voice replies** controls
automatic playback for spoken questions.
**Read aloud** also works after a typed question. Recognition and generated
answers can be wrong.

### Conversations in tabs

**Assistant** and **Ask model** each keep conversations in tabs. **+** or
**Ctrl+T** starts one, **×**, a middle click or **Ctrl+W** closes one, and
**Ctrl+Tab** or **Ctrl+Page Up** and **Page Down** move between them. A tab is
named after its first question and keeps its answers, what you were typing and
the model you chose.

Ask a follow-up and the model is sent the earlier questions with its answers from
that tab, newest first up to 12,000 bytes, about 2,000 words. Older ones stay on
the page, but the model no longer sees them. Replies from the desktop (the
weather, headlines, your calendar) are never sent to a model, nor are stopped
answers or anything from another tab. One answer is written at a time across all tabs.
A long conversation takes longer to answer, because the model reads it again each time.

Conversations are held in memory only. Closing the tab or the window forgets
them. The taskbar's pop-up answers one request at a time without a history.

### Desktop requests

On the Assistant page and in the taskbar popup, these requests work without
a GGUF or llama.cpp. App data stays on this computer and is kept out of the
model prompt. Generated text never runs commands.

- **Open Paint**, **Launch Weather** or **Start Firefox** looks up the visible
  installed app by name. Use its full name from Start. The assistant opens
  a single match immediately for spoken and typed requests. If several apps
  share the name, none opens.
- **What's the weather?** and **Will it rain tomorrow?** use Weather's saved
  forecast for the last place shown, in your chosen units. With no selection,
  the assistant uses the most recent saved forecast. Open Weather and refresh
  if the forecast is missing or at least 24 hours old.
- **Any weather alerts?** reads the official alerts Weather last kept for the same
  place: up to four by name, the gravest first, with when they're in force and when
  Weather checked. Open Weather for what to do. After an hour the assistant no longer
  says there are none, and after 24 hours it doesn't use them. Weather has official
  alerts only for the United States and its territories, and the reply says when it
  has none to read. It then gives what the saved forecast itself shows for today and
  tomorrow: thunderstorms, heavy or freezing rain, heavy snow or showers, freezing
  fog, 50 mm of rain or snow, wind of 62 km/h, heat of 35 °C or cold of −15 °C.
- **Read the headlines** or **What's the news?** gives the five newest unread
  headlines saved by News, with their sources and when News last checked. It
  fetches nothing and marks nothing as read. Open News to add feeds or check them.
- **What's next on my calendar?** reads the next saved event from Calendar.
  **What's on my calendar today?** lists what is left of today.
- **How much free space do I have?** checks the drive holding your home folder.
  **What time is it?** and **What's today's date?** use the local clock.

### System controls

Choose **What can you control?** on the Assistant page for examples. These
commands also work from the taskbar microphone and with a saved wake word.
They take effect immediately. Anyone within microphone range can use them
while you are listening.

| Try saying | What happens |
| --- | --- |
| “What's my battery level?” or “Network status” | Reports the battery percentage or connection type from the desktop panel. |
| “How many unread notifications do I have?” | Reports the count without opening notifications or marking them read. |
| “Turn on Do Not Disturb” or “Turn off Night Light” | Sets the requested switch. Ask “Is Night Light on?” or “Is Do Not Disturb on?” to check. Night Light keeps its existing schedule. |
| “Switch to dark mode” or “Switch to light mode” | Changes the desktop theme in Settings. |
| “Show Task View” or “Lock my screen” | Calls the same desktop controls as the shell. Unlocking still uses the lock screen. |
| “Open Wi-Fi settings” | Opens the relevant Settings page. Also try sound, display, Bluetooth, accessibility, appearance, power, keyboard, mouse or update settings. |
| “What's the volume?” or “Set volume to 40 percent” | Reads or sets the default output level. Use a number from 0 to 100. |
| “Volume up”, “Volume down”, “Mute sound” or “Unmute sound” | Adjusts the volume by five percentage points or changes mute independently. |

Panel status, desktop switches, Task View and locking require the running
Crimson Banner OS shell. Sound commands use `pactl` from `libpulse`. The
assistant only sends predefined requests to the desktop. It cannot unlock
the screen, restart the computer or run arbitrary commands.

These are specific requests. Opening an app gives the assistant no additional
access to its contents. Other questions go to the selected local model as usual.

For a manual check, start Models on Library, use the Start shortcut and ask
a question using the microphone. Check that the transcript and selected model
appear and the microphone is off before speech plays. Cancel a second recording
and switch pages during a third. Neither should submit a question. Test
**Open Paint** in both interfaces. Paint should open without a second click.

### Reply voices

Assistant and the taskbar default to **Echo** (`am_echo`), a male American
English voice from Kokoro. If you already chose **Michael** or **Heart**,
that choice stays in effect. To switch, open **Voice setup** → **Reply voice**
and choose **Echo**. Press **Preview voice** to hear it without recording anything.
Models remembers the choice in `$XDG_CONFIG_HOME/crimson-models/reply-voice`.

The existing Kokoro download includes all three voices. If Kokoro is absent,
Assistant uses eSpeak NG when available. Typed replies and speech recognition
work independently of speech playback.

Run `crimson-models-voice --install` as your own user, or
`python3 apps/models/voice.py --install` from the checkout. Kokoro 0.6.1
needs Python 3.11–3.13 with venv and ensurepip. If your system uses Python
3.14 or newer, keep it and install Python 3.12 alongside it. The installer
looks for a compatible interpreter on PATH. You can also run
`python3.12 "$(command -v crimson-models-voice)" --install` explicitly.
Keep that interpreter installed for playback.

If an earlier attempt left a Python 3.14 environment, rerun the updated
installer. It replaces that environment after finding a compatible Python,
restores it if setup fails and reuses verified voice files.
It contacts the configured Python package
index (normally PyPI) for the packages in [voice-requirements.txt](voice-requirements.txt),
each pinned by version and SHA-256, then GitHub for
[the two Kokoro 1.0 data files](https://github.com/thewh1teagle/kokoro-onnx/releases/tag/model-files-v1.0)
(354 MB total). It verifies the pinned sizes and SHA-256 digests before replacing
either file, then tests synthesis. A compatible binary wheel is required for
each dependency. Reopen Models after installation.

All voice files and the isolated Python environment stay in
`$XDG_DATA_HOME/crimson-models/voice` (normally
`~/.local/share/crimson-models/voice`). Move that folder aside to revert to
eSpeak NG. The synthesiser runs locally on the CPU and streams audio to
`paplay` without saving the reply or making a network request. **Escape** stops
both synthesis and playback.

## Use a model

1. **Library** lists each model once: under *Installed* when it's ready,
   under *Available to download* or *Abliterated versions* until then. A row says
   who published the model, with a badge: VERIFIED (matches the SHA-256 they
   published), YOUR FILE, or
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
5. **Use model** selects a model and opens Assistant. The highlighted
   **Assistant** button opens the current selection. Each installed model’s
   **⋮** menu includes **Ask model directly**, **Check again** (hash the file again and record
   the result), **Details** (address, revision, digests, licence) and
   **Remove…** (delete the library's copy; an original you added is untouched).
6. On **Ask model**, **Ask** sends the prompt directly to the chosen model
   without Assistant commands or reading notes. The shared values still apply. **Ctrl+Enter** asks too; **Ask** turns into
   **Stop** while it writes, and **Escape** stops. A follow-up goes with what was
   said earlier [in the same tab](#conversations-in-tabs). Each question starts a
   fresh process, with a 4,096-token context, or 8,192 in a conversation. The answer length
   (Short, Medium or Long: 256, 512 or 1,024 tokens) and the cores it may use
   (the settings button) suit it to your computer. A model's file size isn't
   the memory it needs: start small.
7. Every answer sits on its own sheet, in a serif, naming the model that wrote it
   and when. A stopped answer is marked INCOMPLETE and ends in "…". **Copy** puts
   it on the clipboard. A tab keeps its last 50 answers until it or the window closes, or
   **Clear conversation**; they're never written to disk.
8. **How it works** explains the library and local inference. For speech, see [Voice Assistant](#voice-assistant).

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
it there. Keep enough free space for the file plus a 64 MiB reserve. Models
remembers the name of the last model asked in `~/.config/crimson-models/last-model`
and restores it on startup. The optional speech model path is stored separately.

## Provenance and privacy

[The bundled catalogue](catalog.json) pins each download by revision, filename,
byte count and SHA-256. The weights are Qwen's and Google's, labelled Apache-2.0.
Google publishes its own GGUF files. Qwen publishes none of these models, so those
files are others' conversions. Review the model cards and licence before redistribution.

| Model | File from | Abliterated version |
| --- | --- | --- |
| Qwen3.5 0.8B, Q8_0 | [ggml-org](https://huggingface.co/ggml-org/Qwen3.5-0.8B-GGUF) | [mradermacher](https://huggingface.co/mradermacher/Huihui-Qwen3.5-0.8B-abliterated-GGUF) |
| Qwen3.5 2B, Q8_0 | [unsloth](https://huggingface.co/unsloth/Qwen3.5-2B-GGUF) | [mradermacher](https://huggingface.co/mradermacher/Huihui-Qwen3.5-2B-abliterated-GGUF) |
| Qwen3.5 4B, Q4_K_M | [ggml-org](https://huggingface.co/ggml-org/Qwen3.5-4B-GGUF) | [mradermacher](https://huggingface.co/mradermacher/Huihui-Qwen3.5-4B-abliterated-GGUF) |
| Gemma 4 E2B, Q4_0 | [google](https://huggingface.co/google/gemma-4-E2B-it-qat-q4_0-gguf) | [huihui-ai](https://huggingface.co/huihui-ai/Huihui-gemma-4-E2B-it-qat-q4_0-unquantized-abliterated-GGUF) |
| Gemma 4 E4B, Q4_0 | [google](https://huggingface.co/google/gemma-4-E4B-it-qat-q4_0-gguf) | [huihui-ai](https://huggingface.co/huihui-ai/Huihui-gemma-4-E4B-it-qat-q4_0-unquantized-abliterated-GGUF) |
| Gemma 4 26B, Q4_0 | [google](https://huggingface.co/google/gemma-4-26B-A4B-it-qat-q4_0-gguf) | [huihui-ai](https://huggingface.co/huihui-ai/Huihui-gemma-4-26B-A4B-it-qat-q4_0-unquantized-abliterated-GGUF) |

An abliterated model is one changed after training so that it seldom refuses.
huihui-ai made these, not Qwen or Google. They're in a section of their own with a warning,
and an app never starts with one while another model is installed. The sandbox and
the checks on what a model writes are the same for them.

The Qwen3 models offered before (0.6B, 1.7B and 4B) are no longer listed. Copies
already here stay, still verified, and a paused download of one can be finished.

The app verifies downloads against the installed catalogue before renaming a
partial file. Trust depends on the source of the app and catalogue. Weights
are downloaded separately. No model is executed automatically.

The question goes to a private Unix socket in a temporary directory. The helper
requests offline inference, opens no TCP listener and saves no chat history.
With [bubblewrap](https://github.com/containers/bubblewrap) installed (a
dependency of the package), llama-server runs in a sandbox: no network, not even
loopback; no environment; and of your files only the one model, read-only, and
a private folder for its socket. With a graphics card it also has the card's own
device files. The system's programs and libraries are visible
read-only. Without bubblewrap, or where it can't make a sandbox, llama-server runs
with your user privileges, and the helper says so. Use a trusted runtime and
model. Check generated text against original sources.

## Graphics card

With `ggml-vulkan` and the card's Vulkan driver installed (`vulkan-radeon`,
`vulkan-intel`, or for NVIDIA the free `vulkan-nouveau` or NVIDIA's own `nvidia-utils`), llama-server puts as much of the model on the card as
fits, leaves 1 GB of the card's memory free and keeps the rest in the computer's memory. This is
how Gemma 4 26B, a 14.4 GB file, is meant to run on 16 GB of memory and an 8 GB
card. If the card's driver fails or it has no room, the processor answers instead.
`llama-server --list-devices` shows what llama.cpp can use, and
`CRIMSON_MODELS_GRAPHICS=off` keeps Models to the processor.

## The helper

`crimson-models-helper` is how other apps use a model: Planner's **Explain
locally** and its **Copilot**, Writer's **Revise with a local model…**, People's
Archive's **Summarise** and Council's **Explain this motion** and **Draft items**, and Crimson Online's
**Explain** and **Translate** are its clients. It reads one JSON request on standard input
and writes events as JSON lines on standard output, as the [Local AI plan's
interface](../../LOCAL-AI-PLAN.md#proposed-application-interface) describes;
[helper.py](helper.py) lists its tasks and error codes: `discover`, `ask`,
Planner's tasks, `revise_text`, `summarise_passage`, Crimson Online's `explain_page` and `translate_page`, Council's `explain_motion` and `draft_agenda`, and the library's own, `download`, `import`, `remove` and
`check`, which report `progress` events. Models' window is a client like
Planner, and only one answer is written at a time between them: a second request
gets `busy` rather than waiting. Writing a library file takes that file's lock,
so the same download can't run twice. A client keeps standard input
open while it waits; closing it stops the answer. The helper contacts no host and
writes nothing of a request to standard error. `discover` reports
`"isolation": "bubblewrap"` when llama-server will run in the sandbox above (it
tries the sandbox once with `true`, never a model), and `"none"` otherwise;
clients give a model a real plan's figures, or a document's text, only in the sandbox.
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

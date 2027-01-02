# crimson-core

Council, Resources, Planner, Writer, Sheets and Slides share [local storage](storage.vala) under
`Crimson.Core`. Each app owns its format, domain rules and recovery interface.
[Planner and Writer](#reading-older-documents) also share a typed JSON reader.
The [exchange code](../apps/exchange/README.md) owns signing and
verification. No service, shared database or graphical session is required.

Keep the core independent of GTK and Crimson UI, including indirect
dependencies and types in public interfaces. Both graphical layers can use
the same services. Windows and controls such as the suite's
[save warning](../apps/exchange/save-warning.vala) belong outside the core.
The [toolkit check](test/toolkits.sh) inspects the generated Vala and C
interfaces and the runtime dependencies of every core test executable.

## Adding a portable service

For [project-maintained alternatives](../ROADMAP.md#project-maintained-alternatives),
start with behaviour shared by two consumers. Define the result and failure
states in Vala and test them with a local fixture. Keep provider selection,
command invocation and parsing of distribution-specific output in adapters.

## Running commands

Use [run_command](commands.vala) for a program that finishes and returns text
or an exit status. Pass the executable and each argument separately. Core
uses GIO directly, closes standard input to the child and keeps standard output
and diagnostics separate. The caller decides what a non-zero exit means.

```vala
var result = yield Crimson.Core.run_command (
    { "pacman", "-Qu" }, 5000, Crimson.Core.CommandFlags.C_LOCALE, cancel);
```

- Supply a positive timeout in milliseconds. An optional `Cancellable` lets a
  new volume query supersede a slower one. Cancellation before launch skips
  the program. During execution, cancellation and timeout stop the direct
  child, cancel pipe reads and wait for that child to exit. They raise
  `IOError.CANCELLED` and `IOError.TIMED_OUT` respectively. Independently
  spawned descendants can outlive the child.
- Only a finite wrapper that owns its workers should request
  `NEW_PROCESS_GROUP`. Core creates a separate session, holds the leader's
  process ID until both pipes finish and targets only that group on timeout
  or cancellation. Only `checkupdates` opts in. Core sends `SIGTERM` to give
  the wrapper 150 ms to release its database lock before sending `SIGKILL`
  to the group. Workers that leave the group can still outlive it.
- A launch failure raises `SpawnError` with a safe message. An ordinary exit
  returns its numeric status, including non-zero codes. Keep arguments,
  executable paths and both raw streams out of diagnostics. Settings shows a
  failed tool's standard error to the person at the screen and never logs it.
- The caller's locale is inherited unless `C_LOCALE` is set. Use it for
  machine-readable output. Set `DISCARD_STDOUT` or `DISCARD_STDERR` for streams
  the caller ignores. The corresponding result strings stay empty.
- Each captured stream accepts up to 4 MiB of UTF-8. Both pipes drain
  concurrently. A larger stream is drained and rejected with
  `IOError.MESSAGE_TOO_LARGE`. Invalid UTF-8 and embedded zero bytes raise
  `IOError.INVALID_DATA`. A signal exit raises `IOError.FAILED`.
- Leave subscriptions, binary output, streaming progress and privileged
  package transactions with the services responsible for their lifecycles.

The [runner tests](test/commands.vala) exercise a private main context and
use the test program itself as the child. The [shell service tests](../shell/test/services-unit.vala)
use a private audio tool to exercise overlapping volume queries.

## Update discovery

Settings, Software and the shell use [UpdateDiscovery](updates.vala). Opening **Software
Updates** in Settings, starting Software or choosing **Check now** in either starts a
read-only check. In a desktop
session, **Check for updates after I sign in** runs it after three minutes
when the previous automatic check was at least 20 hours ago. That scheduling
value stays in `LastSystemUpdateCheck`. An `OFFLINE` or `FAILED` check leaves it
alone, so the next sign-in tries again. Manual checks do not change it.

| Result | Evidence | Meaning |
| --- | --- | --- |
| `FRESH` | A complete `checkupdates` result, or successful PackageKit refresh and query | Only a fresh empty list confirms the system is up to date |
| `CACHED` | Local `pacman -Qu` when the refresh tool is missing, or a PackageKit query after refresh permission was denied | Counts describe the last sync |
| `OFFLINE` | An explicit network failure or a failed fetch while the system reports no network | Try again when connected |
| `UNAVAILABLE` | Neither pacman nor the PackageKit service is available | No discovery provider |
| `FAILED` | Other errors, a deadline, malformed data or an incomplete response | Discard partial results |

Only a fresh check records the UTC time in the private preference
`$XDG_CONFIG_HOME/redstaros/updates-verified`. Settings always shows it, Software when the
result isn't fresh, and the shell with a cached list.
The result remains usable if that preference cannot be saved. Cancellation
raises `IOError.CANCELLED`. No package list, remote diagnostic or command line
is stored. [Arch fixtures](test/updates.sh) cover `checkupdates` exit 2
(empty) versus exit 1 (failed), missing helpers, lock cleanup, recovery and
timestamps. Arch results with diagnostics on standard error are inconclusive,
even when the program also returns a list and exits successfully.
The [private bus fixture](test/packagekit.vala) checks [PackageKit](packagekit.vala)
signals, non-interactive hints, access denial, offline errors and cancellation.

Arch discovery needs pacman, independently of pkexec. It refreshes only
the separate database managed by `checkupdates`. Software still handles
Arch installations, and checks Flatpaks, AppImages and the AUR itself. It asks Core
only where pacman is present, as it can't install what PackageKit finds. Its wording for
each result is in [updatewords.vala](../software/src/updatewords.vala). Settings retains its channel helper and pkcon for
installation elsewhere. Core never requests interactive authorization,
changes channels, installs packages or verifies release signatures.

## Sound

The taskbar, the volume keys, the start-up sound, Quick Settings, Settings and
Voice Assistant use [Sound](sound.vala) for the volume, mute, and where sound
plays and records. `pactl` does the work, for PipeWire and PulseAudio alike. It
stays out of the interface, so another provider can replace it.

- An empty device means the default one. `devices` leaves out PulseAudio's
  stand-in for no output, and the inputs that only repeat an output.
- `set_level` takes 0 to 150 and sets every channel alike. `step` keeps the
  balance between channels, adds up quick key presses and stops at a limit.
- `SoundError` is `UNAVAILABLE` without the tool, `UNREADABLE` for an answer
  that makes no sense, and `FAILED` otherwise. Its message can hold the sound
  server's own words: show it, never log it.
- `watch` returns a `SoundWatch`. It reports a change once for a burst, and
  starts again by itself after the sound server went, first after 2 seconds and
  at most every 64. Nothing is asked while nothing changes.
- Icons and wording belong to each program. Recording, playing and the
  microphone's level meter are streams and aren't covered.

The [tests](test/sound.sh) use a stand-in `pactl` and never reach the host's sound.

## Printing

Settings and the print prompt use [Printing](printing.vala). Every app of ours that prints shows that
[prompt](../crimson-gtk/README.md#printing), and so do other programs, through the desktop portal. CUPS does the
work, through its own tools. Their names and words stay in this file, so another provider can replace them.

- `printers` lists the printers set up here, then those CUPS finds on the network. `ask` fills in what one
  can do, such as its paper, sides and colour. One that doesn't say has no options and gets the usual papers.
- `PrintChoices` is what the person chose. `send` prints a PDF with it, and CUPS has its own copy by the
  time it returns. An option the printer hasn't got isn't sent.
- `prefer` sets the default printer for this person only. Adding and removing printers is left to CUPS's
  own setup.
- `PrintMemory` keeps the last printer and each one's choices, never what was printed. Show `PrintError`
  messages and never log them, and keep documents' names out of logs too.

| Error | Evidence |
| --- | --- |
| `NOT_INSTALLED` | The CUPS tool isn't there |
| `NOT_RUNNING` | CUPS's tools can't reach its server |
| `TIMED_OUT` | No answer in 10 seconds for a list, 20 for a printer's options or 60 for sending a document |
| `FAILED` | Anything else, in CUPS's own words |

Having no printers is an empty list. The [tests](test/printing.sh) use stand-ins for CUPS's tools and
never ask the computer's own printers.

## Downloads

News and Weather use [NetworkClient](network.vala) for small downloads over
http and https. Each client names its program, the most an answer may hold
(unpacked) and the longest it may take altogether. A server silent for
30 seconds also times out.

- A request carries the program's name and the headers the caller gives. It keeps
  no cookies, signs in nowhere, sends no referring page or language, and stores
  and logs nothing. Callers decide what an address says about a person.
- Any HTTP status is a `NetworkReply`, refusals included, so each app can word
  what its servers mean. Only the first 64 KiB of a refusal's body is kept.
- `NetworkError` means no whole answer came. Its own message never holds the
  address. `explain_network_error` gives the same advice in every app.
- The caller's `Cancellable` raises `IOError.CANCELLED`.

| Error | Evidence |
| --- | --- |
| `BAD_ADDRESS` | Not an http or https address |
| `OFFLINE` | The request failed while the system reports no network |
| `UNREACHABLE` | No such server, or nothing listening there |
| `INSECURE` | The certificate or encryption wasn't accepted. There is no way past it |
| `TIMED_OUT` | 30 seconds of silence, or the client's own limit |
| `INTERRUPTED` | The connection ended partway through a success |
| `TOO_LARGE` | More than the client takes. The download stops there |

The system's network state only explains a failure. It never stops a request,
so a server on this computer works offline. Redirects are followed.
libsoup does the work and stays out of the interface, so it can be replaced.
The [tests](test/network.vala) use servers on this computer. Large downloads to
a file, uploads and streams aren't covered yet.

## Build and test

From the repository root, run `./check.sh --app core --strict`. To build and
test directly, use Vala, a C compiler, Meson, Ninja and GLib 2.74 or newer
with GObject, GIO and its Unix bindings. The [version tests](test/versions.vala)
and the sound module use JSON-GLib 1.6 or newer, and the [download tests](test/network.vala) libsoup 3. The PackageKit fixture uses `dbus-daemon`.
Install all three on the test machine to exercise every module.

```sh
crimson-core/build.sh
meson test -C crimson-core/build --print-errorlogs
```

[One Meson project](meson.build) supplies private static libraries for storage,
JSON documents, commands, updates, sound, printing and downloads. The shell, utilities, Crimson Online, Software,
Planner, Council, Resources, Models, News, Weather, Folio, Lessons, Quizzes and Whiteboard use relative links under
`subprojects/` to build them locally. Preserve symbolic
links when copying the source tree. There is no separately installed library
or download. Updating the command runner does not relink Writer. Downloads are built only
for an app that sets `network=true`, so the others don't need libsoup.

The packages of [Planner](../apps/planner/PKGBUILD), [Council](../apps/council/PKGBUILD)
and [Resources](../apps/resources/PKGBUILD) stage just the record modules and
their build files. [News](../apps/news/PKGBUILD) and [Weather](../apps/weather/PKGBUILD) add the download module, and
[Models](../apps/models/PKGBUILD) stages every module. The explicit `-Dtree` path for a detached checkout still
compiles a local record library.
Folio, Lessons, Quizzes and Whiteboard stage every core module, and their
`-Dtree` path compiles the command runner and printing.

## Working records

- `read_text(path)` rejects invalid UTF-8 and embedded zero bytes before a
  parser or signature check can accept a truncated string.
- `replace_text(path, text)` retains the existing GIO replacement and permission
  rules for Sheets delimited files and native Slides documents. Both use
  `read_text` on open, as does Writer for native documents and recovery files.
  Writer keeps its existing recovery directory. It writes private copies and
  keeps the old one if parsing or checkpointing the reopened document fails.
- `save_private(path, text)` requests mode `0700` for missing directories and
  `0600` for a fresh file beside the destination. It leaves existing directory
  permissions alone. A successful rename replaces the old entry atomically,
  including a final symlink. An open reader keeps its original file.
- File errors propagate to the caller. The [failed write test](test/failed-write.sh)
  limits the size of a file in a child process and checks that the original
  survives and no staging file remains.

Use a trusted parent directory. The helper does not detect concurrent edits,
recover abandoned files or sync the directory after the final rename. The
file size limit exercises a write failure without simulating a power cut or
a full filesystem.

## Full filesystem test

The optional [recovery cases](test/recovery.vala) need a disposable 1 MiB
filesystem. Run from the repository root after building. On Linux with user
and mount namespaces enabled, this creates a private mount for the test.
The fixtures have a fixed upper bound. Never fill a host disk.

```sh
unshare --user --map-root-user --mount --propagation private sh -ec '
    dir=$(mktemp -d /tmp/crimson-full-XXXXXX)
    trap "umount $dir 2>/dev/null || true; rmdir $dir" EXIT
    mount -t tmpfs -o size=1m tmpfs "$dir"
    TMPDIR="$dir" crimson-core/build/core-recovery --full-disk
    TMPDIR="$dir" crimson-core/build/core-recovery --shared-disk
'
```

When namespaces are unavailable, use the same two commands with `TMPDIR`
on a 1 MiB tmpfs inside a disposable VM. Keep `/tmp` outside that mount.
The first case checks a full document volume with space for a checkpoint.
The second puts both files on the full volume and expects a checkpoint
warning. It verifies that the previous checkpoint survives and the app
doesn't claim to have protected the latest edits. Both cases free space,
restore to a separate file and retry the working save.

## Conflicting edits

Use [WorkingFile](storage.vala) for editable records. Construct it with
`WorkingFile.loaded(path, text)` from the exact input that the reader used,
before conversion to the current format. A new model starts with an empty
`WorkingFile`. A reviewed import copies the active model's baseline before
saving the candidate. Failed saves leave the baseline unchanged.

The writer stages the new bytes, takes a short advisory lock on the parent
directory, checks the current contents against the last successful load or
save and replaces the file under that lock. It refuses changed or missing
records, links, read-only files and unexpected files at a new destination.
A busy lock fails the save so the app can offer a retry. **Save a copy**
switches to a new private file only after that file has been saved.

A save makes the record private. Set `WorkingFile.shared` for documents that
other people may open: an existing file then keeps its permissions and group,
and a new one follows the umask. If the group cannot be kept, the new group
gets no more access than everyone else.

[Writer](../utilities/src/writermodel.vala) uses the same atomic save
and conflict check for `.cbdoc`, as shared documents. Undo restores content while keeping the latest
save baseline. A separate Save As destination is checked against the bytes
read before confirmation. On failure Writer tries to refresh its existing
recovery copy immediately. Recovered native documents open as unsaved copies
because the old checkpoints contain no baseline for the original file.
[Writer tests](../utilities/test/writer-unit.vala) exercise concurrent windows,
undo, a changed destination and a deleted file. Other formats retain their
existing readers, save paths and import protections.

For an explicit replacement in the planning suite, `WorkingFile.review` captures both versions.
The application validates the disk record with the same reader used on open.
[Field comparison](documents.vala) checks top-level JSON values, including
nested data. The [graphical layer](../apps/exchange/save-warning.vala) owns
the comparison display and confirmation. Cancelling drops the review without
changing the save baseline.

`Replacement.confirm` accepts one decision for the same model, path, revision
and edits. It checks the disk bytes, saves an owner-only backup, then checks
again under the normal save lock. A failed backup prevents replacement. A
failure after backup creation can leave a valid backup beside the original.
[Restoring a previous file](../apps/PLANNING-SUITE.md#when-another-window-changes-a-file)
keeps both versions available.

This is a content check. Identical bytes still match after a drive is
reconnected. The lock coordinates cooperating local writers. An outside
editor that ignores the lock can still write between the check and rename.
Use a trusted local directory with working file locks. See the
[conflict tests](test/storage.vala) and [cross-app tests](../apps/exchange/test.vala).

## Interrupted saves

The planning apps pass a [Recovery](recovery.vala) instance to working-file
saves. It writes a private copy of the serialised record **before** replacing
the working file. Success removes the copy. A failed save leaves the latest
complete snapshot in `$XDG_STATE_HOME/<application>/recovery/<uuid>/record`
(normally under `~/.local/state`). It contains the full record in plain text,
including when the original is on a removable drive. New directories request
mode `0700` and records request `0600`.

A retry updates the same snapshot. Switching documents or closing releases
its Linux directory lock. Another process skips locked snapshots. The kernel
also releases locks if the process dies. If the application stops after saving
the original but before cleanup, the two copies may be identical.

On an ordinary launch the [recovery dialog](../apps/exchange/save-warning.vala)
checks each available record with its application's reader. The app rechecks
the bytes before publishing a new file in its normal documents folder. It
opens the copy in a separate window and removes the snapshot only after
opening succeeds or the user confirms discard. See the [user instructions](../apps/PLANNING-SUITE.md#recover-an-interrupted-save).

Recovery covers edits that reached a working save. Text still in a form,
unapplied imports and exports are outside its scope. If a checkpoint fails,
the app still attempts the primary save. If both fail, keep the window open
and retry. The snapshot lock is separate from the brief save lock. Keep
separate backups for disk failure and power loss.

The [core recovery tests](test/recovery.vala) exercise process exit,
exclusive access, retry, failed restoration and unavailable state storage.
The [suite tests](../apps/exchange/test.vala) force a failed save in every
model and verify the recovered record against the original in-memory model.

## Reading older documents

[RecordSchema](documents.vala) checks the JSON object, format, supported
version and required array of objects before calling a typed decoder.
`load<T>` gives the decoder a working file bound to the bytes just parsed.
`parse<T>` handles in-memory records with no permission to overwrite a file.
[Planner and Resources](../apps/exchange/imports.vala) require both header
fields of a plan together or neither. [Council](../apps/council/src/organization.vala)
and [Resources](../apps/resources/src/store.vala) require the format name and
their member or item list in their own working files, and accept a missing
version. Council's version is called `format_version`, which it passes as the
schema's last argument. A damaged list is refused, so that a save cannot
write it back empty. [Writer](../utilities/src/writermodel.vala) always
requires its format name. Its decoder checks the types of text runs, table
rows, cells and formatting before accepting a document. The applications
retain the rules for individual records. The signed exchange and scenario evidence use their original bytes.

The [JSON version reader](documents.vala) checks a positive integer before
converting it to the app's version type. A missing key uses a legacy version
only when the caller supplies one. Null, fractional, string and nonpositive
values fail. A newer version gives separate advice to update the application.

Check the format and version before loading the record. Each reader converts
its recognised older fields in memory. Opening a file never upgrades it on
disk. The next successful save, including an autosave after an edit, replaces
the file in the supported format. This does not create a backup.

| Working file | Legacy input | Next save |
| --- | --- | --- |
| [Council](../apps/council/README.md#files) | Missing `format_version` | `format_version` 1 |
| [Resources](../apps/resources/README.md#the-file) | Missing `version` or version 1 | Version 1 without commitments, version 2 with verified commitment history |
| [Writer](../utilities/src/writermodel.vala) | `crimson-document` with a blocks array and no version | Version 1 |
| [Planner](../apps/planner/README.md#files) | No format or version marker, with a products array | `crimson-planner` version 1 |

For a new migration, keep a fixture from the previous writer. Check that
opening leaves the original bytes intact, that a save and reopen preserve
history and that a second save is stable. Also test the readers in other
apps before enabling the writer.

## Document failures

Use [DocumentAction](errors.vala) at the point where the app handles a failed
open or save. Call `DocumentAction.OPEN.report(e)` or
`DocumentAction.SAVE.report(e)` once. It writes one line to standard error and
returns the same advice for the window. The app creates no log file. A terminal
or system journal may retain standard error.

The text comes from the operation and error code. Keep filenames, record data,
command arguments and raw exception messages out of it. Preserve the original
file error code before cleaning up a failed save. Use
`DocumentError.NEWER_VERSION` when a reader recognises an unsupported newer
version. The reader decides which versions it supports.

The [diagnostics tests](test/errors.vala) capture output from synthetic errors.
The [startup tests](../apps/exchange/test-open.sh) check the three executables
without a display, including a failed open before a queued Planner import.

## Preferences

`Preferences(application)` keeps one text file per key under
`$XDG_CONFIG_HOME` (normally `~/.config`). Application and key names each
occupy one path component. A missing or unreadable value returns `null`.
Writes return `false` on failure so callers can keep a successful document save.

| Existing file | Value |
| --- | --- |
| `crimson-council/last` | Last Council document |
| `crimson-resources/last` | Last Resources document |
| `crimson-planner/view` | `simple` or `advanced`, followed by a newline |

Council and Resources remember absolute paths so a later launch from another
folder opens the same record. They check the exact name first, accept older
entries with a trailing newline and ignore missing files and directories.
An explicit file on the command line takes precedence.

## Recent documents

[RecentDocuments](documents.vala) stores an ordered JSON array of absolute
paths in the app's private `recent.json` preference. Writer retains its
`redstar-writer` directory and 40-entry limit. The [planning apps](../apps/PLANNING-SUITE.md#reopen-a-recent-document)
keep eight entries each. Missing files are hidden. An update takes a short
directory lock to prevent two windows from interleaving reads and writes.
The app can continue when history is busy or unwritable.

Call `remember_document` after a successful open or creation, `available`
to list existing files and `clear_history` to forget entries. With `resume`
enabled, remembering and clearing also update the legacy `last` preference.
The two files are individually replaced and can differ after an interrupted
update. Example sessions disable history.

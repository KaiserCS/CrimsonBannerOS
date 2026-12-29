# crimson-core

Council, Resources, Planner, Writer, Sheets and Slides share [local storage](storage.vala) under
`Crimson.Core`. Each app owns its records, format, validation and recovery
interface. The [exchange code](../apps/exchange/README.md) owns signing and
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
For example, a future update service should let the shell and Settings ask
when a list was last verified without either app parsing package manager output.

## Build and test

From the repository root, run `./check.sh --app core --strict`. To build and
test directly, use Vala, a C compiler, Meson, Ninja and GLib 2.74 or newer
with GObject and GIO. Meson includes the [version tests](test/versions.vala)
when JSON-GLib 1.6 or newer is available. The applications already require it.

```sh
crimson-core/build.sh
meson test -C crimson-core/build --print-errorlogs
```

The standalone build links [the tests](test/storage.vala) to a static library.
The planning apps stage the sources in their own packages. The utilities
build links a private static library into the Office models and their consumers.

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

For an explicit replacement, `WorkingFile.review` captures both versions.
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

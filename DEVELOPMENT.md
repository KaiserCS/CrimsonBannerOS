# Developing Crimson Banner OS

Read the [project principles](PRINCIPLES.md) and [design guide](DESIGN.md) before changing shared behaviour.
For fixes, suggestions and test results, see [contributing](README.md#participation-and-governance).

## Building and testing

On an up-to-date Arch development system, start with the packages below.
Additional components and integration checks need further tools. The
[CI workflow](.github/workflows/check.yml) lists dependencies for individual jobs.

```bash
sudo pacman -S --needed base-devel meson ninja vala wlroots0.20 libinput xorg-xwayland xcb-util-wm \
                        webkitgtk-6.0 gtk4 json-glib libsoup3 libfido2 libsecret vte4 libarchive libxml2 libspelling nettle grim \
                        git python gnupg rsync gstreamer gst-plugins-base-libs gst-plugins-base polkit wayland-protocols
./check.sh                         # run checks supported by installed dependencies
./check.sh --packages              # also build the Arch packages
./check.sh --quick                 # the static and consistency checks, in seconds
./check.sh --changed               # the sections your branch and working tree touch
compositor/build.sh && shell/build.sh
PATH="$PWD/compositor/build:$PATH" shell/build/crimson-shell   # the desktop in a window on your current one
```

Run `./check.sh` for the local desktop, application and script checks. Plain
`./check.sh` is the authoritative run. It reports every check it skips, with the
reason, and `--strict` turns those skips into a failure. A failing section stops at
its first failure while the others run on. Each failure shows its output and the
command that repeats it. Every check's outcome and time go to `.check/summary.tsv`,
which keeps the last run only.

To check less while you work, `--list` shows the sections and their checks.
`--app NAME` runs one section, and `--changed [RANGE]` runs those whose files
changed. `--only KINDS` selects static, unit, desktop, ui, screenshot or disk
checks; `--quick` means `--only static`. The installer's loop-disk test, which needs root,
is its own section, `installer-disk`. `--help` describes them. Use
`./check.sh --packages` for Arch package builds. [CI](.github/workflows/check.yml) runs on pull requests, on `main` and on
release tags, not on other branches. It selects jobs by change (everything weekly and for a release) and adds
checks such as accessibility and portal integration. Its Vala programs run as parallel parts,
picked by the same sections as `--changed`; `tools/ci-part.sh PART` runs one locally as CI does, its pictures in
`screens/PART`, and CI keeps them as the run's `screens-PART` artifacts.

Our optional apps need a few more packages each. `./check.sh --list` names every section
that can't run on this machine, with the `pacman` line that would let it. Where valac
can't build a component, `python3 tools/lint-vala.py DIR…` looks for some of the mistakes
it would find. It takes over a minute on the whole tree, and a clean run proves little.

Prepare the required packages before working offline. ISO construction can fetch
packages and stable publication currently requires GitHub verification. See
[the limits of offline verification](PRINCIPLES.md#4-build-and-verify-without-the-platforms).

For an individual application, run its build script and Meson tests from the repository root.
For example, to check the Resources ledger and stocktake behaviour, run

```bash
apps/resources/build.sh
meson test -C apps/resources/build --print-errorlogs
```

### Distribution portability audit

The first [Phase III](ROADMAP.md#phase-iii--distribution-independence) goal is
a local, read-only audit. Use the [dependency register](PRINCIPLES.md#dependency-register)
for governance and replacement plans. For the technical inventory, trace each
requirement from a component to its build files, runtime callers and packaging.

| Inspect | What to record |
| --- | --- |
| Meson files and build scripts | Library or tool, minimum version, required or optional status and package names by distribution |
| Desktop, utilities and Software | External commands, D-Bus services, PAM rules, fixed paths and behaviour when a provider is missing |
| Package recipes, ISO lists and installer | Base packages, kernel and firmware requirements, hooks, repository configuration and live-only dependencies |
| CI, signing and publication | Toolchain versions, source archives, remote services and which steps can run offline |

Compare declared requirements with actual use. For example, distinguish the
compositor's `wlroots-0.20` requirement from Arch's `wlroots0.20` package name.
Flag a pacman invocation separately from a package hint in a comment.
Record the revision, distribution, architecture, versions, commands, failures
and skipped checks. Keep build results separate from login, installation and
recovery evidence. Start with the existing [offline shell build](tools/test-offline-build.sh).

### Utilities models and tests

Use the existing graphical build to test one app or several. Meson builds the
selected tests and their dependencies. Run these commands from the repository root.

```bash
meson test -C utilities/build --suite notes --print-errorlogs
meson test -C utilities/build --suite calculator --suite writer --print-errorlogs
meson test -C utilities/build --list
```

For a machine without GTK, configure the model build once. Omit the suite
selection to run every model test in that build.

```bash
meson setup utilities/build-model utilities -Dapp=false
meson test -C utilities/build-model --suite files --suite backup --print-errorlogs
```

The former `utilities-unit` executable is split by feature. Most suite names match
the app. The `capture` suite covers Camera, Screenshot and Screen Recorder.
Use `system` for Task Manager and Disks, `files` for file operations and Windows
imports, and `panels` for the desktop panels and emoji. The `writer` suite
includes revisions. See [the build definition](utilities/meson.build) for the
full list.

#### Checking model dependencies

On Ninja 1.11 or later, run the [dependency test](utilities/test/model-inputs.py)
with `meson test -C utilities/build --suite build --print-errorlogs`. It checks
every executable in the graphical build, including test programs, without
touching source files. If a new app needs an existing model, add the app to
that model’s expected consumers in the same change.

To inspect one target, run `ninja -C utilities/build -t inputs crimson-notes`.
To count C compilation steps for a clean build without deleting existing
outputs, run

```bash
ninja -C utilities/build -t commands crimson-notes | grep -cE ' -c .*\.c$'
```

Pass multiple targets to count shared steps once. For an incremental check,
build the targets first, then make a small implementation change in a
disposable checkout and rebuild the same targets. A timestamp change alone
can leave the generated C unchanged.

### Shell session tests

Use the existing graphical build to test the desktop’s session services.
Meson builds just the selected tests and their dependencies. For example,
run the desktop suite, then the window switching case alone.

```bash
meson test -C shell/build --suite desktop --print-errorlogs
meson test -C shell/build --suite windows --test-args='-p /windows/switching' --print-errorlogs
```

The [shell build](shell/meson.build) shares compiled session libraries between
the desktop and nine suites. Each GLib case gets its own temporary profile.
Use `-v` to see case names. Add `--test-args=--verbose` to record individual
checks in the build directory’s `meson-logs/testlog.txt`.

| Suite | What it checks |
| --- | --- |
| `apps` | Installed programs, search, autostart and default apps |
| `windows` | Switching, desktops, Snap Assist, clipboard, thumbnails, displays and idle time |
| `taskbar` | Tasks, progress, tray icons, notifications and screen placement |
| `desktop` | Icon layout, drives, background and file operations |
| `tiles` | Pinned and live tiles, recent files and jump lists |
| `browser` | Browser data and diagnostics exports |
| `appearance` | Themes, sounds and icon colours |
| `services` | Lock passwords, settings methods, night light and device status |
| `settings` | Preferences, tablet mode, session environment and D-Bus description |

To check the same cases without GTK, configure a separate build once.
CI runs this extra check on [full runs and changes to the shell’s Meson files](.github/scripts/changes.sh).

```bash
meson setup shell/build-model shell -Dapp=false
meson test -C shell/build-model --print-errorlogs
```

To compare clean builds, count the C compilation steps in the Ninja graph.
Use `shell-desktop-unit` in place of `all` to measure one suite.

```bash
ninja -C shell/build -t commands all | grep -cE ' -c .*\.c$'
```

### Desktop and installation tests

See the [Phase I verification record](PHASE-I.md) for the two-build offline
exercise, the disposable signing test and the backup remount procedure.
To check a dark and light pair with one compositor and two fresh profiles,
run the following from the repository root with Calculator and redstar-comp built.

```bash
crimson-gtk/test/headless.sh --pair /tmp/calculator.png /tmp/calculator-light.png utilities/build/crimson-calculator --sample
python3 -B tools/test-check-helpers.py
```

For a startup check, use a separate invocation for each launch. The
[session runner](crimson-gtk/test/in-compositor.sh) returns the command's
exit status and prints recent logs on failure. With out-of-tree builds set
`REDSTAR_COMP`, `REDSTAR_TRUSTED_INPUT` and `REDSTAR_TEST_CAPTURE` to the
absolute paths of redstar-comp, the test keyboard helper and grim respectively.

To look at Task View, Alt+Tab and Snap Assist without wlroots 0.20, `shell/test/shots.sh OUT` runs the built
desktop under Xvfb with `shell/test/fake-comp.py` playing redstar-comp's socket. It announces the windows in
`shell/test/fixtures/windows/*.json`, uses the apps' screenshots as their pictures, and writes PNGs to OUT. It
covers states the in-session test doesn't reach, such as the Stack style, high contrast and keyboard focus. It needs
Xvfb, ImageMagick, openbox and Pillow, and isn't part of `./check.sh`.

For disk and VM coverage, see [installer tests](installer/README.md#testing-changes)
and [ISO builds](iso/README.md). `tools/iso.sh all linux` targets the Linux recipe.

## Change checklist

- Describe the problem, who encounters it and how to verify the result.
- Reuse existing code and fixtures. Identify any behaviour that needs new coverage.
- Check keyboard access, appearance, offline use and failure states.
- Protect existing files during upgrades, migration and removal. Review information
  leaving the machine and risks of identifying individual workers.
- Name a new kind of file `.cb` and what it is, as `.cbdoc` and `.cbslides` are. Keep opening the names used before.
- Record dependencies, licences, governance and alternatives in [Principles](PRINCIPLES.md).
- Run affected checks locally and report skips. Review package and installation
  changes, update instructions and check the guides' links with `tools/test-links.py`.

### Adding an optional app

An app is a folder in `apps/`. Its `app.json` and `checks.sh` tell the checks, CI and the catalogue
[what they need](apps/README.md#its-checks). Copy a recent one, such as [Encyclopedia](apps/encyclopedia/README.md), then add

- its icon: `branding/src/app-NAME.svg`, drawn by [app-icons.py](branding/app-icons.py), and a line in the [branding table](branding/README.md)
- a line in the app tables of [README.md](README.md) and [apps/README.md](apps/README.md)
- what is still to try, in the [roadmap](ROADMAP.md)
- anything new it needs, in the [dependency register](PRINCIPLES.md#dependency-register)

`tools/test-apps.py` finds what was forgotten, except in the last two.

[apps/README.md](apps/README.md) covers `app.json`, the package and publishing.

## Project layout

| Directory | Contents |
|---|---|
| `shell/` | the desktop: crimson-shell and its services, with their tests |
| `utilities/` | the apps (Settings, Files, Terminal, Writer…) with their tests |
| [`crimson-core/`](crimson-core/README.md) | toolkit-independent storage, conflict detection, recovery and preferences for the planning suite and shared Office file handling |
| `greeter/`, `crimson-gtk/` | the login screen, and the GTK theme everything shares |
| `compositor/`, `browser/` | redstar-comp in C, and Crimson Online (its window in Vala, its blocker and data file in C, its [extensions](browser/EXTENSIONS.md), its [Library](browser/LIBRARY.md), its [shelves](browser/SHELVES.md), its [signed sites](browser/SITES.md) and [rooms](browser/ROOMS.md), its [dial](browser/DIAL.md), what it [passes on](browser/PASSING-ON.md) to other apps, how it [explains and translates](browser/EXPLAINING.md) with a local model, its [downloads](browser/DOWNLOADS.md), its [blocker](browser/blocker/README.md), [security keys and passkeys](browser/SECURITY-KEYS.md), [saved passwords](browser/PASSWORDS.md) and [addresses](browser/ADDRESSES.md)), each with its tests |
| `assets/` | the wallpapers, sounds, app pictures and the login screen's background |
| `packaging/` | the Arch packages (`arch/PKGBUILD`), sessions, login screen, PAM, the Firefox theme (`firefox/`), [crimson-hello and the Fish settings](packaging/fish/README.md) |
| `installer/` | the installer: crimson-installer (GTK 4) and crimson-install-system, the part that runs as root, with their tests |
| `iso/` | the installer ISOs: archiso profile, Calamares settings, the two variants, kernel recipes |
| `apps/`, `software/` | our own apps for Software (with `apps/exchange/`, the signed files Planner, Council and Resources pass between them, and `apps/learning/`, what Quizzes and Lessons share), and Software with its catalogue and key |
| `branding/`, `icons/` | the scripts and drawings that the app icons, emoji, wallpapers and pointers are made from ([what makes what](branding/README.md)), and the icon and pointer themes |
| `intranet/` | the [listing](intranet/README.md) behind Crimson Online's Intranet Hub |
| `tools/` | releases, versions, the package repository, publishing apps |
| `.github/` | the [Check](.github/workflows/check.yml) and [ISO](.github/workflows/iso.yml) workflows, and the scripts that pick CI's jobs and test ISOs |

Internal names use the prefix `redstar`: `redstar-comp`, `redstar-online`, `redstaros-session`,
`org.redstaros.Shell` and `~/.config/redstaros`.

## Branches

| Branch | What it holds | What goes in |
|---|---|---|
| `stable` | The stable line, now 27.1.x. Started on 1 Jan 2027 from `main` shortly after 27.1.0 | Fixes only: bugs, security problems and what an Arch update breaks. 27.1.1 and later are tagged here |
| `main` | The next major release. The testing channel is built from it | New work: the core, our Vala and Crimson UI, with every fix that applies to it |
| A branch for one task, such as `development/core-updates` | One piece of work, started from the branch it is meant for | Only that task. Delete it once its pull request is merged |

The owner decided what the [stable line and testing releases](ROADMAP.md#stable-and-testing-releases) are for.
`git log --oneline origin/stable..origin/main` lists what only `main` has, and the other way round what only the
stable line has.

- **Use a pull request for both.** CI checks pull requests and release tags on any branch, but direct pushes only on `main`.
- **Carry a fix to the other branch** with `git cherry-pick -x COMMIT` and a second pull request. Keep new features off `stable`.
- **Name the version when releasing from `stable`:** `tools/release.sh 27.1.1`. Without one the script takes the current
  month's number, which would leave the 27.1 line. Then push with `git push origin stable v27.1.1`, not `main`.
- **Keep `main`'s [VERSION](VERSION) ahead of the stable line.** While both say 27.1.0, pacman counts 27.1.1 as newer than any
  testing build of `main`, and a computer on the testing channel would be taken back to the stable line.

## Where things are written down

Each kind of fact has one home. Change it there in the same change as the code, and link to it from elsewhere.

| What | Where |
|---|---|
| Policy, the decision record, exceptions, layer scores and the dependency register | [Principles](PRINCIPLES.md) |
| Open work in order of priority, with dated notes on what is done and what is still to try | [Roadmap](ROADMAP.md). Finished history goes to the [archive](ROADMAP-ARCHIVE.md) |
| What a release changes for the people using it | [Changelog](CHANGELOG.md), in the section of the release not yet made |
| How things look and are worded | [Design](DESIGN.md) |
| How the desktop behaves now | [The desktop](DESKTOP-PLAN.md). Its history is in the [archive](DESKTOP-PLAN-ARCHIVE.md) |
| Keys, screen readers, touch and screen sharing | [Accessibility](ACCESSIBILITY.md) |
| What was tried on which computer | [Hardware](HARDWARE.md) |
| Installing, updating, removing and recovering | [Installation](INSTALLATION.md), [Recovery](RECOVERY.md), the [installer](installer/README.md) and the [ISOs](iso/README.md) |
| Keys, signatures and private reports | [Signing](SIGNING.md) and [Security](SECURITY.md) |
| An app's guide, and its plan where it has one | its `README.md` and `PLAN.md` under `apps/`, with the [catalogue's rules](apps/README.md) and the [planning suite](apps/PLANNING-SUITE.md) |
| A part of Crimson Online | the guides in `browser/`, listed in the [layout](#project-layout) |
| Agreed designs still being built | [Resources](RESOURCES-PLAN.md), [encryption and backups](BACKUP-PLAN.md), [local AI](LOCAL-AI-PLAN.md) |
| Building, checking and releasing | this page |
| How assistants work here | [AGENTS.md](AGENTS.md) for all of them, [CLAUDE.md](CLAUDE.md) for Claude Code |

## Release maintainers

Only authorised maintainers publish official packages. See [signing and rotation](SIGNING.md)
before changing keys. Keep signing material out of hosted CI.

### Versions

Core releases use `YY.MM.N` (year, month and release number within the month).
[VERSION](VERSION) records the core release. [tools/version.sh](tools/version.sh)
adds commit distance and revision to development builds. Separately distributed
[applications](apps/README.md) have their own versions.

1. [tools/release.sh](tools/release.sh) runs the checks by default, updates the version
   and changelog, commits and signs the tag. Skipping local checks does not waive
   signature verification. Review the tag before pushing.
2. The tagged [ISO workflow](.github/workflows/iso.yml) builds and tests images.
   Images get a checksum and [no signature of their own](SIGNING.md#installer-iso-signatures).
3. Follow the [stable publication procedure](SIGNING.md#stable-package-publication).
   `tools/publish-os.sh` builds the latest release in a temporary worktree.
   `--tag vYY.MM.N` selects a specific tag. Stable publication checks the remote
   tag and the required hosted workflow evidence. The expected signing key is
   checked by default. Follow the documented rotation process for changes.
4. Stable packages go to `os-x86_64` and normally to `os-testing-x86_64` unless
   testing already has a newer build. `--testing` builds `origin/main` for testing
   only. Verify the published database, upgrade and graphical login from the
   version actually distributed. Check changes to `software/os-repo` and
   `software/crimson-banner.gpg` before including them in future images.

Published packages must run on any x86-64 processor. CachyOS and similar systems build
for newer ones, so there `tools/publish-os.sh` and `tools/publish-app.sh` build in a clean
copy of Arch in `/var/lib/crimson-build`. It needs `devtools` (`sudo pacman -S devtools`).
Both refuse packages that need a newer processor. `./install-arch.sh` builds for your own computer.

### Publishing our own apps

[tools/publish-app.sh](tools/publish-app.sh) builds, signs and uploads the app
catalogue and packages independently of OS releases. For example,
`tools/publish-app.sh apps/planner` publishes Planner. Use `--local` to prepare
files without uploading. See the [app packaging guide](apps/README.md).

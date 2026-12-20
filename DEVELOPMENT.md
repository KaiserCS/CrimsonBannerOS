# Developing Crimson Banner OS

Read the [project principles](PRINCIPLES.md) and [design guide](DESIGN.md) before changing shared behaviour.
For fixes, suggestions and test results, see [contributing](README.md#participation-and-governance).

## Building and testing

On an up-to-date Arch development system, start with the packages below.
Additional components and integration checks need further tools. The
[CI workflow](.github/workflows/check.yml) lists dependencies for individual jobs.

```bash
sudo pacman -S --needed base-devel meson ninja vala wlroots0.20 xorg-xwayland xcb-util-wm \
                        webkitgtk-6.0 gtk4 json-glib libsoup3 vte4 libarchive libxml2 libspelling nettle grim \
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
`./check.sh --packages` for Arch package builds. [CI](.github/workflows/check.yml) selects jobs by change and adds
checks such as accessibility, portal integration and signed record exchange. Its Vala programs run as parallel parts,
picked by the same sections as `--changed`; `tools/ci-part.sh PART` runs one locally as CI does, its pictures in
`screens/PART`, and CI keeps them as the run's `screens-PART` artifacts.

### Visual check

CI compares the pictures named in [`tools/visual/watched.txt`](tools/visual/watched.txt) with the approved ones in
`tools/visual/baselines/PART/`, after each part draws them (`tools/visual-diff.py`). These cover the theme gallery,
the login screen, window frames, the desktop with the taskbar, Alt+Tab, Task View, Start with a search typed, and a
few apps, in both the dark and the light look. A picture fails when more than its tolerance of pixels (150 by default)
changes by more than a small amount, which ignores anti-aliasing drift but catches a stray focus ring. The
`visual-diff-PART` artifact holds each new picture, its baseline and a `-diff.png` that shows the changes in magenta.
A picture with no baseline yet is reported, not failed.

When a change is meant to alter the look, check the diffs, then run Check by hand on the branch (Actions → Check →
Run workflow) with "update_baselines" ticked. Its last job commits the watched pictures it drew to
`tools/visual/baselines/` on that branch. It refuses `main`, so baseline changes go through review like any other
change. Offline, download the `screens-PART` artifact instead and run `tools/visual-diff.py --update PART DIR`
with DIR the unpacked pictures. Use pictures from CI rather than your own machine: fonts, Mesa and pixman versions shift
pixels, so a baseline only means something against the same Arch container. CI's container follows Arch, so an
upstream font or rendering update can fail the check on a branch that changed nothing visual. The diff makes that
clear, since every text edge moves, and the fix is the same: regenerate the baselines from a green run of `main`.
`tools/ci-part.sh` draws every picture on a wall clock that starts at 14:15 on 19 December 2026
(`tools/visual/fixed-clock.c`, preloaded), so the taskbar's clock, the sidebar's calendar and the apps' samples,
which count back from now, come out the same every run. Mask anything else that changes on its own with
`mask X,Y,W,H` in `watched.txt`.

Prepare the required packages before working offline. ISO construction can fetch
packages and stable publication currently requires GitHub verification. See
[the limits of offline verification](PRINCIPLES.md#4-build-and-verify-without-the-platforms).

For an individual application, run its build script and Meson tests from the repository root.
For example, to check the Resources ledger and stocktake behaviour, run

```bash
apps/resources/build.sh
meson test -C apps/resources/build --print-errorlogs
```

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
- Record dependencies, licences, governance and alternatives in [Principles](PRINCIPLES.md).
- Run affected checks locally and report skips. Review package and installation
  changes, update instructions and verify documentation links.

## Project layout

| Directory | Contents |
|---|---|
| `shell/` | the desktop: crimson-shell and its services, with their tests |
| `utilities/` | the apps (Settings, Files, Terminal, Writer…) with their tests |
| `greeter/`, `crimson-gtk/` | the login screen, and the GTK theme everything shares |
| `compositor/`, `browser/` | redstar-comp and Crimson Online, each with its tests |
| `assets/` | the wallpapers, sounds, app pictures and the login screen's background |
| `packaging/` | the Arch packages (`arch/PKGBUILD`), sessions, login screen, PAM, the Firefox theme (`firefox/`) |
| `installer/` | the installer: crimson-installer (GTK 4) and crimson-install-system, the part that runs as root, with their tests |
| `iso/` | the installer ISOs: archiso profile, Calamares settings, the three variants, kernel recipes |
| `apps/`, `software/` | our own apps for Software, and its catalogue and key |
| `tools/` | releases, versions, the package repository, publishing apps |

Internal names use the prefix `redstar`: `redstar-comp`, `redstar-online`, `redstaros-session`,
`org.redstaros.Shell` and `~/.config/redstaros`.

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
   Complete [offline ISO signing and independent verification](SIGNING.md#installer-iso-signatures).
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

### Publishing our own apps

[tools/publish-app.sh](tools/publish-app.sh) builds, signs and uploads the app
catalogue and packages independently of OS releases. For example,
`tools/publish-app.sh apps/planner` publishes Planner. Use `--local` to prepare
files without uploading. See the [app packaging guide](apps/README.md).

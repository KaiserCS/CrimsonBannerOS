# Crimson Banner OS roadmap

**27.1.0, codename Monoceros, was released on 1 Jan 2027.** [What's left of it](#p0--release-2710-monoceros) is
trying it on physical computers and the accessibility checks. 27.1.x now gets [fixes only](#stable-and-testing-releases).
Next, shorten the time it takes to check a change, consolidate shared application code
and finish the exchange of records between Resources, Planner and Council.
Build [one core and a Vala of our own](#direction-after-monoceros), and then our own graphical toolkit.

Security incidents, data loss and regressions take precedence throughout.
The [archived roadmap](ROADMAP-ARCHIVE.md) preserves earlier decisions, release evidence
and the scope of [Gates A, B and C](ROADMAP-ARCHIVE.md#8-after-the-conversion-depth-before-breadth).

[Phase III](#phase-iii--distribution-independence) tracks the longer-term work
to run the desktop across distributions and maintain the base independently.

## P0 — Release 27.1.0 (Monoceros)

On 23 Dec 2026 the owner froze features and settled the next release: it is 27.1.0, no release
takes place before January 2027, and the codename Monoceros opens a new era after Project Andromeda.
The new features listed further down waited until after it. On 26 Dec 2026 the owner made clear that
the freeze is for the major system apps, so an optional app that isn't on the ISO can be published before the release.

Released on 1 Jan 2027 from commit `7d977c07`, signed tag [v27.1.0](https://github.com/KaiserCS/CrimsonBannerOS/releases/tag/v27.1.0).
The tag's own [full Check](https://github.com/KaiserCS/CrimsonBannerOS/actions/runs/53108046134) and
[ISO run](https://github.com/KaiserCS/CrimsonBannerOS/actions/runs/53108046128) passed. So did the
[Check](https://github.com/KaiserCS/CrimsonBannerOS/actions/runs/53103527656) and
[ISO run with an encrypted installation](https://github.com/KaiserCS/CrimsonBannerOS/actions/runs/53103529594)
on `0abe2042`, the commit before it. The SHA-256 of `crimson-banner-27.1.0-x86_64.iso` is
`0ad80b081fb6ad7c8965cfe4c6babcedbde5be620c18e92e79feee5bd02e5c09`.

The owner delegated the signing of this release to Claude Code on 1 Jan 2027.

On 29 Dec 2026 the owner decided to release 27.1.0 on virtual-machine evidence for installation and
upgrade. Tests of both on physical computers no longer hold the release and can follow it. The release
notes say so.

- [x] **Installation and upgrade in a virtual machine.** The owner reported on 29 Dec 2026 that a fresh
  installation and an upgrade from 26.12.7 both worked. See the [results](HARDWARE.md#monoceros-results).
- [x] **AMD desktop.** The owner reported on 29 Dec 2026 that the desktop works on it, run from the repository.
  The [worksheet's](HARDWARE.md#monoceros-release-checks) separate outcomes weren't recorded.
- [x] **Physical installation and upgrade.** On 1 Jan 2027 the owner confirmed a fresh installation
  from the 27.1.0 ISO on physical hardware. A [MacBook Pro 2015](HARDWARE.md#monoceros-results)
  upgraded in place from the published 26.12.7 ISO installation with files, settings and saved
  browser passwords intact.
- [x] **MacBook Pro touchpad and suspend.** The owner confirmed touchpad and suspend/resume
  testing on 1 Jan 2027. See the [hardware record](HARDWARE.md#macbook-pro-2015-macbookpro114).
- [ ] **Accessibility.** Check the installer, Crimson Online, Software and Settings by keyboard and with Orca.
  Try an older Intel laptop too.
- [x] **Release notes.** See [27.1.0](CHANGELOG.md).
- [x] **Dependencies.** The committee head approved all 15 proposals on 29 Dec 2026.
  See the [decision record](PRINCIPLES.md#decision-record) and [review](#monoceros-dependency-review).
- [x] **Optional apps.** All 16 [x86_64 packages](https://github.com/KaiserCS/CrimsonBannerOS/releases/tag/apps-x86_64) and the
  signed catalogue were published again on 1 Jan 2027.
- [x] **Packages.** The seven system packages are on the releases and testing channels. The five that make up
  the desktop and all the apps were downloaded again with pacman's signature checks on. The retired redstar-wm package was taken off the update server.
- [x] **Apps through Software.** On 1 Jan 2027 the owner confirmed that Software updated
  previously installed optional apps.

### Monoceros dependency review

The [register](PRINCIPLES.md#dependency-register) records the approvals for
the following uses. Poppler was approved separately on 26 Dec 2026.

| Scope | Approved entries |
| --- | --- |
| Crimson Online | libfido2 for security keys |
| Emoji panel | Noto Color Emoji, Unicode emoji data and CLDR annotations, fontTools |
| VPN | OpenVPN and NetworkManager's plugin |
| Firefox theme | Mozilla add-on signing |
| Weather | Open-Meteo, National Weather Service alerts |
| Theater Mode | Noto Sans ExtraCondensed Bold, suggested sites |
| Encyclopedia | Kiwix and openZIM, Zstandard, Xapian |
| People's Archive and Encyclopedia | ProleWiki library, ProleWiki website |

The review also identified separate follow-up work. Check that the full
[Unicode notice](https://www.unicode.org/license.txt) accompanies the packaged
emoji data and clarify redistribution guidance for ProleWiki archives.
Review Weather's location filter and hosted service terms, and Theater Mode's
default requests for website pictures.

Signing the 26.12.7 ISO was dropped on 23 Dec 2026, when the owner decided that installer images need
[no signature of their own](SIGNING.md#installer-iso-signatures).

## Direction after Monoceros

On 29 Dec 2026 the owner decided that work after 27.1.0 concentrates on what advances independence, not on
small refinements:

- **One core.** [crimson-core](crimson-core/README.md) grows into a single, monolithic core that takes over the functions of
  dependencies that are easily replaced. It stays free of GTK and Crimson UI, as decided on 28 Dec 2026.
- **A Vala that works for us.** The [Vala fork](#native-graphics-and-a-compatible-vala-fork) gains extensions and refinements of
  our own, and a way to add more without patching the compiler each time. Existing Vala source still compiles
  unchanged. Code that uses the new features needs our compiler.
- **Our own Crimson UI.** Relying on GTK alone ties the desktop to the functions and design choices of the GNOME project.
  [Crimson UI](#native-graphics-and-a-compatible-vala-fork) is a commitment, built in stages.
- **GLib stays.** The core, our Vala and Crimson UI build on GLib and GIO.

The owner set this order. Each step should be useful even if the next takes longer than planned:

- [ ] **1. The core.** Records, running programs, network requests and system updates, replacing the scattered
  versions as each one lands. Beside it, the first stage of Crimson UI: extend the `Crimson.` controls in
  [crimson-gtk](crimson-gtk/README.md) so that apps stop calling GTK directly.
- [ ] **2. The fork.** Build the compiler offline, pass its own tests and compile this whole repository unchanged.
- [ ] **3. The extension system,** with the loading, saving and version checks of a declared record as its first extension.
- [ ] **4. The core on our Vala.** Move the core onto the extensions, then replace json-glib.
- [ ] **5. The Crimson UI toolkit,** its later stages, built on that core and language.

**Starting points**, counted in the code on 29 Dec 2026. These are proposals for carrying out the decision:

| Function | Now | In the core |
| --- | --- | --- |
| Records and JSON | json-glib's parser used directly in 102 files | One typed way to load, check and save, with our own parser behind it later |
| Network requests | 13 files make their own libsoup session | One client with shared privacy rules, on libsoup at first |
| Running programs | 49 files | One runner with time limits, cancelling and clear errors |
| Updates, sound, Wi-Fi and printing | Calls to `pacman`, `pactl`, `nmcli` and `lpstat` | One interface each, with replaceable providers behind it |
| Sources shared between programs | 107 copy steps in 22 Meson files | Libraries that programs link to |

- Encryption, TLS, WebKit, GStreamer and archive formats stay outside libraries behind our interfaces, because a mistake
  in a version of our own would be a security hole.
- After records, candidate extensions are a check for errors that are ignored without a reason (445 one-line handlers
  do nothing today) and the rules now in [the linter](tools/lint-vala.py).
- Crimson UI's widgets, layout, focus, look, dialogs and drawing are ours. It borrows HarfBuzz and FreeType for text,
  Wayland and xkbcommon for windows and keys, AT-SPI for screen readers, and Cairo for drawing at first.
- Its first window is a widget gallery that already works by keyboard, with Orca and at every scale. Calculator, Notes,
  Settings, the shell and the larger apps follow. Notes is the hard test: selection, input methods and
  right-to-left text.
- Crimson Online and Terminal come last. WebKit's WPE port may do without GTK. VTE needs GTK, so Terminal needs a view
  of our own or stays on it.

### Crimson Core development after Monoceros

The first Core changes target testing builds from `main`. Keep
[27.1.x](#stable-and-testing-releases) on fixes only. Test each service
with its real callers before extending it to another application.

1. **Update discovery.** [Settings, Software and the shell](crimson-core/README.md#update-discovery)
   share read-only Arch and PackageKit results and the last verified time.
   [Arch](crimson-core/test/updates.sh) and [PackageKit](crimson-core/test/packagekit.vala)
   fixtures cover missing tools, offline results and recovery. Keep installation,
   prompts and package verification in the existing backends.
2. **Finite commands.** [The runner](crimson-core/README.md#running-commands)
   distinguishes launch errors, ordinary exits, cancellation and timeouts.
   [Test group cancellation](crimson-core/test/commands.vala) before opting
   another wrapper in. Keep subscriptions, streams and privileged jobs separate.
3. **Typed records.** [Planner, Writer, Council and Resources](crimson-core/README.md#reading-older-documents)
   exercise schema checks and saves against the original bytes. Preserve
   [signed exchange](apps/exchange/README.md) and older documents. Repeat the
   [interruption and conflict tests](crimson-core/README.md#conflicting-edits)
   before extending the reader to Slides.
4. **Linked builds.** [Core's Meson project](crimson-core/meson.build) supplies
   static libraries to the shell, utilities, Software, Planner, Council, Resources, Models, News and
   Weather. Retain standalone packages. Check clean builds, [toolkit independence](crimson-core/test/toolkits.sh),
   startup, peak memory and response time against Monoceros before widening use.
5. **Sound.** The taskbar, the volume keys, Quick Settings, Settings and Voice Assistant share
   [one service](crimson-core/README.md#sound) for volume, mute and devices. [A stand-in sound server](crimson-core/test/sound.sh)
   covers failures and restarts. Still to try on real hardware: headphones, Bluetooth and a microphone.
   Proposed next: Wi-Fi.
6. **Printing.** Settings and the print prompt use [one service](crimson-core/README.md#printing), with CUPS behind it.
   [Stand-ins for CUPS's tools](crimson-core/test/printing.sh) cover failures. Still to try on a real printer:
   a test page, a document on both sides, cancelling a job and a printer found on the network.
7. **Downloads.** [News and Weather](crimson-core/README.md#downloads) share one client, with the same
   privacy rules, limits and reasons for a failure. [Stand-in servers](crimson-core/test/network.vala) cover
   slow, cut and oversized answers. Proposed next: Software and the wallpaper picker.
8. **Rollback.** Keep an intact stable build and test copies of records. Verify
   both builds can read the same files before migration. To back out this step,
   use the previous binaries together. Keep recovery copies and signed originals.
   The new verification preference can stay in place. Monoceros ignores it.

### Stable and testing releases

On 30 Dec 2026 the owner decided that 27.1.0 is the stable base people stay on while this work goes on:

- **27.1.x is the stable line.** It gets fixes only: bugs, security problems and what an Arch update breaks.
- **Testing releases** come between major ones and carry the work on the core, our Vala and Crimson UI.

Stable here describes the Crimson part of the system. Arch still updates what's underneath until the
[freeze](#phase-iii--distribution-independence). It isn't a promise of a number of years.

Proposals for carrying it out:

- [x] Give 27.1.x a branch of its own. The owner had it made on 1 Jan 2027, before the new core lands on `main`,
  and named it `stable`.
  Important fixes go to both: see [Branches](DEVELOPMENT.md#branches).
- [ ] Raise `VERSION` on `main` above the 27.1 line before the next testing build or 27.1.1, whichever comes first.
- Label testing versions clearly, so that none looks like a stable release.
- Bring out the next major release when testing has proved it, not on a fixed date, and keep fixing 27.1.x for a short
  time after it.

## P1 — Shorten the development cycle

The [Phase I verification record](PHASE-I.md) covers offline builds, signed
test delivery, desktop sessions, backup and rollback. Its open checks require
an installed system, physical equipment or an independent maintainer.

Start with the [local checks](check.sh), [change detector](.github/scripts/changes.sh)
and [CI workflow](.github/workflows/check.yml). A change to the Resources stocktake
screen should build Resources, run its model tests and render that screen. It should
leave unrelated utilities and installer disk tests alone.

### Measure and select checks

- [ ] Run the [independence exercises](PRINCIPLES.md#4-build-and-verify-without-the-platforms)
  from a preserved source and package set. Record missing inputs, checks available
  only in CI and reliance on hosted assistants. Demonstrate equivalent release
  evidence and alternate signed delivery in a test environment before changing
  publication requirements.
- [ ] Record elapsed time, failures and skipped checks with reasons. Show the command
  to repeat a failure. Capture output on the first attempt and print it on failure.
  Measure clean and incremental builds separately on the same machine.
  *16 Dec 2026: [check.sh](check.sh) does all but the last: `.check/summary.tsv`
  has each check's outcome, time and repeat command. Clean and incremental timings
  on a prepared machine are still to be recorded; so far only utilities, in a
  four-core cloud container (below).*
- [x] Index sources, namespaces and function names once per source directory in
  [the linter](tools/lint-vala.py). Include the installer. The
  [helper tests](tools/test-check-helpers.py) check collisions and valid names.
  [Both runs](PHASE-I.md#desktop-and-test-reliability) returned zero diagnostics
  for 616 files.
- [x] ~~Keep plain `./check.sh` as the authoritative local run. Add `--list`, `--quick`,
  `--changed`, `--app NAME` and selectable unit, desktop, UI and screenshot groups.
  Keep `--packages`, reject unknown options and provide a strict run that fails
  when required checks cannot run.~~ *16 Dec 2026: with `--only KINDS` (also `disk`
  for the installer's loop disks) and `--strict`; see [Development](DEVELOPMENT.md#building-and-testing).*
- [x] ~~Select tests by component and shared dependency. Give installer disk work
  its own selection rule. Exercise the rules with app-only, shared theme, exchange,
  installer backend, packaging and documentation changes. Run everything for unknown
  ranges, shared check infrastructure, tags, scheduled runs and full manual runs.~~
  *16 Dec 2026, locally: `./check.sh --changed` selects sections by their paths and
  shared dependencies, gives the loop-disk test its own `installer-disk` section, ignores
  documentation and runs everything for an unreadable range or a change to the checks;
  [tools/test-check-selection.sh](tools/test-check-selection.sh) exercises those cases.
  CI's [change detector](.github/scripts/changes.sh) uses the same sections: the Vala
  programs run as parallel parts, only those a push touched, and a `build.sh` change
  no longer rebuilds the Arch packages.*
- [ ] Move duplicated CI commands into repository scripts. Make exchange, portal,
  accessibility, greeter and publication checks available consistently. CI prepares
  dependencies, selects groups and collects results. Local checks must work offline
  under [Principles §4](PRINCIPLES.md#4-build-and-verify-without-the-platforms).
  *16 Dec 2026: the Vala job's commands are [tools/ci-part.sh](tools/ci-part.sh), one
  part at a time, runnable locally with CI's packages. The other jobs are still in YAML.*

**Proposed feedback targets** for a prepared development machine or runner.
Record baselines before adopting budgets. Keep required checks even when they exceed a target.

| When | What to run | Target |
| --- | --- | --- |
| Every edit | Static and consistency checks | Under 10 seconds |
| During development | Affected model and unit tests | Under 30 seconds |
| Push or pull request | Affected builds and UI smoke tests | Under 2 minutes |
| Relevant changes and scheduled runs | Broader desktop and package integration | Under 10 minutes |
| Release, scheduled or relevant system changes | ISO, installation, upgrade and recovery | Complete all required scenarios |

### Reduce rebuilding and harness overhead

- [x] Split the shared model list in [utilities/meson.build](utilities/meson.build)
  by consumer. The [dependency test](utilities/test/model-inputs.py) checks which
  programs and tests use each model. Writer and Files share the Writer document
  model because Files creates new documents. A Writer edit leaves Calculator,
  Backup and Sheets untouched. A Notes edit now relinks only Notes and its test
  program. Before this change it relinked all 37 apps.
  The [local build comparison](DEVELOPMENT.md#checking-model-dependencies)
  against the earlier Writer and Calculator split showed 10 C compilation steps
  for Notes alone, down from 30. All 37 apps together took 256 steps, up from
  255. Including test executables, the count fell from 297 to 295.
  The earlier move to static libraries reduced the Utilities CI time from 9.9
  to 5.6 minutes ([16 Dec run](https://github.com/KaiserCS/CrimsonBannerOS/actions/runs/49856413901)).
- [x] Split the large Utilities test program into
  [named Meson suites](DEVELOPMENT.md#utilities-models-and-tests). Reuse compiled
  models for the apps and their tests. Keep a separate build for work without GTK.
- [x] Split the shell tests into [nine Meson suites](DEVELOPMENT.md#shell-session-tests).
  The [graphical build](shell/meson.build) shares session libraries with the tests.
  [CI](tools/ci-part.sh) also tests without GTK on full runs and changes to the
  shell’s Meson files. Both local builds passed the original 607 checks across
  41 named GLib cases. Clean C compilation steps fell from 142 to 103 for the
  graphical build including tests. Running only the desktop suite takes 9 steps.
  Building all tests without GTK takes 59 steps, up from 50.
- [x] Use [bounded readiness checks](shell/test/wait-window.py) in the
  [shell session test](shell/test/in-session.sh). Share [D-Bus helpers and
  cleanup](shell/test/session-helpers.sh) with the wake-word test. Keep deliberate
  timing tests for keyboard and window behavior.
- [ ] Share more fixtures for clocks, documents, local servers, signing keyrings
  and logs where multiple tests need them.
- [ ] Render changed screens on ordinary pushes and representative light and dark
  screens for theme changes. Generate the full gallery on scheduled, manual and
  release runs. Upload images as artifacts and capture failures without embedding
  Base64 images in logs. *16 Dec 2026: the Vala parts draw only when touched and
  upload their pictures as `screens-PART` artifacts; a theme change still redraws
  every part, side by side.*
- [x] Batch compatible light and dark [headless renders](crimson-gtk/test/headless.sh)
  with isolated profiles. Keep fresh sessions for startup tests. Check exit
  status, image dimensions and GTK errors. See the
  [desktop results](PHASE-I.md#desktop-and-test-reliability).
- [ ] Extend UI state assertions beyond the shell session to the remaining
  interaction tests.

**Coverage to preserve.** Keep real disk, encrypted installation, Btrfs and ext4
recovery, signed upgrade and publication checks. Retain lock, input, Wayland,
Xwayland, accessibility, backup restore, document round trips, signed exchange,
ledger integrity, voting and planning arithmetic tests. Compare selected and full
runs before retiring any duplicate job.

## P1 — Prove recovery on installed systems

- [ ] **Updates and System Health.** Share update state between Settings, Software
  and system helpers. The [first development step](#crimson-core-development-after-monoceros)
  covers discovery in Settings, Software and the shell. Record starting and target versions, space checks, snapshots,
  interruptions, reboot and successful login. Surface failed services and launches,
  package issues, backup age and recovery actions in Diagnostics. Offer a local
  event history and a report the user can review before sharing.
- [ ] **Backup and restore.** [Backup](BACKUP-PLAN.md), file restore and Welcome's
  restore entry point already have folder-based tests. [Plain and encrypted
  virtual USB drives](PHASE-I.md#backup-and-rollback) passed remount and restore.
  Exercise physical drives, hourly runs and a whole-home restore after reinstall.
  Show exclusions, conflicts and space before restoring. Add selective
  settings restore and reminders after repeated failures.
- [ ] **Encryption and installation.** Finish optional disk and removable-drive
  encryption controls, recovery keys and optional TPM unlock. Extend the
  [native installer](installer/README.md) with manual sizing and a “Next to Windows”
  slider. Explain BitLocker and Fast Startup and recheck after user action in Windows.
  Preserve Windows and EFI files, use a separate unencrypted 2 GiB `/boot` for shared
  encrypted layouts and leave LVM to advanced partitioning. Retain Calamares until
  dual boot, encrypted recovery and rollback pass in disposable VMs and on hardware.
- [ ] **Hardware.** Repeat the [hardware checklist](HARDWARE.md) on an affordable
  Intel Mesa laptop. Cover lid, battery, Wi-Fi after resume, brightness, docking,
  mixed scaling, display rollback, firmware diagnostics, keyboard and Orca.
  Compare reports across releases. Existing results cover the tested AMD desktop.
  Publish memory, storage and startup results from the same computer.
- [ ] **Arch snapshots.** Agree on hosting and mirrors with the committee. Pin dated
  package sets in `os-testing` and verify ISO install, upgrade from the distributed
  stable version and desktop login before promotion.
- [ ] **Boot support.** Evaluate shim signing for Secure Boot. The current limitation
  is in the [requirements](README.md#installing) and [Recovery](RECOVERY.md).

## P2 — Share application infrastructure

This is the detail of the core in the [direction after Monoceros](#direction-after-monoceros). Move a function into the
core as a whole, then its users one at a time, with their tests passing after each.

- [ ] Introduce a toolkit-independent `crimson-core` for configuration, errors, logging,
  atomic saves and version migrations. It must depend on neither GTK nor Crimson UI,
  directly or transitively. Both graphical toolkits use the same core APIs; keep
  core models and tests runnable without either toolkit. Extend [crimson-gtk](crimson-gtk/) with
  common windows, dialogs, shortcuts, accessible controls, progress and empty states.
  [crimson-core](crimson-core/README.md) now handles preferences, text validation
  and private atomic saves for Council, Resources and Planner. Its [storage tests](crimson-core/test/storage.vala)
  and [failed write test](crimson-core/test/failed-write.sh) run without either toolkit.
  The [dependency check](crimson-core/test/toolkits.sh) covers generated interfaces and runtime libraries.
  [Open and save diagnostics](crimson-core/errors.vala) give recovery advice without
  logging paths or document contents, covered by [startup tests](apps/exchange/test-open.sh).
  [Working file versions](crimson-core/README.md#reading-older-documents) now cover
  the three readers, including the [earlier Planner](apps/planner/test/unit.vala)
  and [catalogue compatibility](apps/planner/test/resources.vala). Other applications
  and diagnostics for other operations remain open.
- [ ] Define one application record using existing `app.json` and desktop entry
  conventions. Validate IDs, icons, file types, executables, dependencies, packages,
  catalogue entries, test targets and sample screens. Derive repeated lists from it.
  *26 Dec 2026: for our optional apps, at the owner's request. An app's `app.json` and `checks.sh` are its record
  ([how](apps/README.md#its-checks)): the local checks, CI's parts and the package checks are derived from them, and
  `tools/test-apps.py` finds an app that is missing from a list or has names that disagree. Still open: file types,
  and the programs in `utilities/`.*
- [ ] Share document handling across Office and organizational apps. Cover autosave,
  crash recovery, external changes, older files, read-only fallback, recent files,
  overwrite confirmation and lossy imports. Test interrupted writes and full disks.
  Council, Resources and Planner now [recover interrupted working saves](apps/PLANNING-SUITE.md#recover-an-interrupted-save)
  into separate files. [Recovery tests](crimson-core/test/recovery.vala) cover
  interrupted sessions and retries. The three apps [check for conflicting edits](crimson-core/README.md#conflicting-edits)
  and offer [Save a copy or reviewed replacement](apps/PLANNING-SUITE.md#when-another-window-changes-a-file).
  [Storage tests](crimson-core/test/storage.vala) cover stale confirmations and failed backups.
  [Recent documents](crimson-core/README.md#recent-documents) now serve the planning
  apps and Writer. Sheets delimited files, native Slides files and Writer documents
  share text validation. Writer checks native document versions and keeps recovery
  copies when reopening fails. The [full filesystem
  tests](crimson-core/README.md#full-filesystem-test) cover separate and shared volumes.
  Office still needs a common workflow for conflicting edits, read-only files,
  recovery and lossy imports after the feature freeze.
- [ ] Give file copies, backups, downloads, installations and indexing a common
  progress and cancellation interface. Show completion, history and safe retries
  in the shell. Resume only operations that can recover reliably.
- [ ] Split large files as features touch them. Separate compositor input, outputs,
  rendering and window management under existing behavior tests. Separate navigation,
  document state and operations from the windows in Software, Files, Music, Crimson
  Online, Office, Paint, Installer and Resources.

### Native graphics and a compatible Vala fork

On 28 Dec 2026 the owner chose to retain Vala and develop Crimson UI, with a
downstream Vala fork that adds features and improvements while remaining compatible
with the current stack. This is post-Monoceros work, progressing as each stage is
demonstrated rather than by a fixed quarterly deadline. On 29 Dec 2026 the owner put
the core and the fork [before the Crimson UI toolkit](#direction-after-monoceros), gave the fork
an extension system, committed to Crimson UI and planned its first stage beside the core.

- [ ] **Shared foundation.** Build on `crimson-core` and the shared controls in
  `crimson-gtk`. Keep application state and operations independent of the toolkit;
  expose common windows, layouts, input, dialogs and accessibility through a
  toolkit-neutral interface.
- [ ] **Crimson UI.** Develop a Vala-native graphical toolkit that can eventually
  run first-party apps without GTK. Reuse the existing Wayland compositor and
  proven free libraries for rendering, fonts, text shaping and accessibility.
  Preserve the [Monoceros glass and deck](DESIGN.md#glass), theme packs,
  compositor blur and frames, light and dark appearances, high contrast,
  keyboard navigation, Orca, touch and scaling.
- [ ] **Compatible Vala fork.** Preserve a known upstream compiler revision,
  its source, build inputs, licence and tests, and build it offline. Keep
  standard Vala syntax, semantics, C interoperability and VAPI bindings
  compatible: existing Vala source and GTK applications must compile unchanged.
  Add an extension system first, so that diagnostics, tooling and language
  features are extensions where they can be. Additions must not require changing
  otherwise compatible application code. Keep the upstream changes and our patches
  identifiable, retain the compiler's LGPL terms, and bring in upstream fixes.
  Run the upstream suite and compare representative existing builds with
  unmodified Vala before proposing it as the default compiler. Record the
  dependency and its maintenance and exit path in [Principles](PRINCIPLES.md)
  when introducing the fork. Offer applicable fixes upstream.
- [ ] **Gradual migration.** Start with a native widget gallery and Calculator,
  then Notes and a selected Settings view. Compare the same workflows with the
  GTK implementations on the same hardware: startup, proportional RAM,
  rendering speed, GPU usage, appearance, input and accessibility. Keep GTK
  available for existing apps, including WebKitGTK and VTE users, and third-party
  applications. Extend the native toolkit to the shell, other system utilities
  and optional packages only as functional parity and recovery are demonstrated.
  Preserve file formats, app IDs, settings, and a working fallback.

## P2 — Connect Resources, Planner and Council

See the [shared planning workflow](apps/PLANNING-SUITE.md) and implementation guides for
[Resources](apps/resources/PLAN.md), [Planner](apps/planner/PLAN.md) and [Council](apps/council/PLAN.md).

[Resources](apps/resources/README.md) has items, places, movements, stock, ledger
history, stocktakes, Overview, equipment, upkeep and capacity, and periods closed
with signed report and capacity files for Planner, with quotas back, and signed requests
to Council. [Signed quotas](apps/exchange/README.md) travel from Planner to Council, and
Council's signed decisions travel back to Planner and Resources. Follow the [agreed design](RESOURCES-PLAN.md) in order.

- [x] ~~Equipment, upkeep and stated capacity~~ (16 Dec 2026, [step 3](apps/resources/README.md#equipment), `8e3508e`).
- [x] Track shortages, trends and discrepancies across periods.
  [Stock trends](apps/resources/README.md#review-stock-trends) show each item's
  period-end availability, shortages, surpluses and net count adjustments against
  current targets. [Forecast and transfer tests](apps/resources/test/unit.vala)
  cover reserve breach, depletion and delayed receipts. [Planner history](apps/planner/README.md#review-closed-periods)
  follows shortfalls, capacity and recurring requests across councils
  ([tests](apps/planner/test/unit.vala), `/variances` and `/recurring-needs`).
- [x] ~~Put the common period calendar in Planner. Close periods in Resources and
  exchange signed stock and capacity reports and approved quotas. Support version 2
  losses, expected losses and capacity constraints~~ (16 Dec 2026, [step 4](apps/resources/README.md#periods)).
- [x] Show planned against actual results per period.
  *28 Dec 2026. Planner's [Results page](apps/planner/README.md#how-a-plan-is-worked-out)
  compares production, handouts and extra requests with saved targets and forecasts.
  The [variance tests](apps/planner/test/unit.vala) and [Ashford exercise](apps/exchange/ashford.vala)
  verify that reasons survive closing, reopening and corrections.*
- [x] Preview imports, identify repeats and known older records, and retain
  available version, origin, period and prior references.
  *28 Dec 2026. [Import reviews](apps/exchange/README.md#review-an-import)
  cover all three apps. The [signed exercise](apps/exchange/test.vala) checks
  cancellation, failed writes, stored originals and replay. The current signed
  proposals carry no revision order. Council flags related motions for review.*
- [x] Compare scenarios and explain unmet targets.
  [Named comparisons](apps/planner/README.md#compare-a-planning-scenario)
  vary reserve cover, labour hours, one product's supply ceiling and added demand.
  [Planner tests](apps/planner/test/unit.vala) check essential coverage, revision
  matching and unchanged records. [Signed Ashford](apps/exchange/ashford.vala)
  checks available stock and exact proposal matching. Binding limits explain the
  calculation. A separate recorded reason explains a reported production miss.
- [ ] Run the [volunteer exercise](apps/PLANNING-PILOT.md) and retest issues
  identified by participants before wider use.
- [x] ~~Return signed decisions to Planner against the exact proposal, including
  amendments and recounts. Preserve Planner's separate quorum of councils.
  Send resource requests to Council and record decisions back in Resources~~
  (16 Dec 2026, [step 5](apps/exchange/README.md#send-a-decision-back): Council's
  `/figures-back`, Planner's `/council-answers`, Resources' `requests` tests and
  `apps/exchange/test.sh`).
- [x] Exercise one complete offline period with the Ashford example, including
  cancellation, repeated imports, a correction and reopening saved files.
  *28 Dec 2026. The [signed exchange test](apps/exchange/ashford.vala) passed
  with networking disabled. It follows the decision through a fresh vote and
  verifies the revised target against production in the next period. See the
  [exercise and its limits](apps/PLANNING-SUITE.md#ashford-acceptance-exercise).*

## P3 — Improve daily work

- [ ] **Local AI pilot.** Follow the [integration plan](LOCAL-AI-PLAN.md).
  Qualify Models and isolate the runtime before testing a read-only explanation
  in Planner. Compare it with a deterministic summary before expanding to other apps.
  *16 Dec 2026: Planner's deterministic "How was this calculated?", the
  `crimson-models-helper` and Planner's read-only **Explain locally** on the example
  economy are built and tested; see [the plan's progress](LOCAL-AI-PLAN.md#2-implement-the-optional-helper).
  Later the same day the owner adopted [Planner's copilot](LOCAL-AI-PLAN.md#planners-copilot):
  on a **Copilot** page the model answers questions about the whole plan and drafts
  changes to its own settings, each checked, previewed and applied or dismissed by the
  planner. llama-server now runs in a bubblewrap sandbox, so real plans can be read.
  22 Dec 2026: the owner asked to continue into everyday apps, so Writer drafts revisions
  of selected text and People's Archive summarises a selected passage
  ([what each is given](LOCAL-AI-PLAN.md#4-expand-to-everyday-apps)).
  23 Dec 2026: the owner asked for more in Planner and Council, so the copilot takes follow-up
  questions and drafts a note to the councils, and Council explains a motion and drafts
  agenda items ([what Council gives a model](LOCAL-AI-PLAN.md#council)).
  Still open: qualifying the Models package, hardware and accessibility checks, the
  remaining Planner cases, the before-and-after comparison and the volunteer review.*

- [ ] **Voice Assistant.** The owner adopted [Voice Assistant](apps/models/README.md#voice-assistant)
  as a feature of Models and the taskbar, separately from the pilot above. It is built and
  in the catalogue. 23 Dec 2026: the desktop can listen for the wake word with Models closed,
  off until it's turned on (`shell/src/wake.vala`, `shell/test/wake-word.sh` with a stand-in
  microphone), and Assistant and Ask model keep conversations in tabs. Still open: set up speech on a clean Arch installation, try the
  microphone, wake word and reply voices on the reference desktop and an older laptop,
  and check keyboard use, Orca, both appearances and small windows.
- [ ] **News and Weather.** Try [News](apps/news/README.md), [Weather](apps/weather/README.md)
  and their Start tiles on hardware, offline and after resume, with Orca and by keyboard.
- [ ] **Theater Mode.** Try [Theater Mode](apps/theater/README.md) on a television with an
  infrared or HDMI-CEC remote and a gamepad, with Orca, and on an older laptop's graphics.
  Try the directory's sites with the arrows. It's built and tested headless only.
- [ ] **Films from the web on Theater Mode's own shelves.** The owner chose this on 24 Dec 2026, for after 27.1.0, since sites made
  for a mouse stay awkward from a couch. Show films from sites with open lists (the Internet Archive, PeerTube, Blender and CCC
  Media) as posters, and play them in our own player. First check that it plays their files and streams, and say
  in the [guide](apps/theater/README.md) what each shelf asks for and when.
- [ ] **Pen tablets and touchscreens.** The compositor takes both, tested with simulated ones
  (`compositor/test/pentouchtest.c`). Still open: try a Wacom tablet, a pen display beside another screen and a
  touchscreen on hardware, turned screens included, and add a Settings page to choose a tablet's screen and buttons.
- [ ] **Tablet mode.** Built ([Design](DESIGN.md#tablet-mode)) and tested with a simulated touchscreen and folding switch
  only. Still open: try a folding and a detachable computer, with [these checks](HARDWARE.md#tablet-mode). Turning the picture
  as the computer turns needs an orientation service (a new dependency, for the committee), and Settings needs a layout for
  screens narrower than 800 px.
- [ ] **Learning suite.** Independent apps for study circles and classes, after the owner's decision of 22 Dec 2026
  to develop them in-house. [Quizzes](apps/quizzes/README.md), [Lessons](apps/lessons/README.md) and
  [Whiteboard](apps/whiteboard/README.md) are built and tested in a headless session. Still open: try them with a study circle, on paper from a real printer, on a projector
  and with Orca, and decide who may sign a course pack. A class book is a proposal.
- [ ] **Folio.** An optional [PDF app](apps/folio/README.md) that reads, comments, fills in, signs, redacts and arranges pages,
  built and tested in a headless session at the owner's request of 26 Dec 2026. It isn't on the ISO, so it can be published on
  its own (`tools/publish-app.sh apps/folio`). It doesn't wait for 27.1.0: the freeze is for
  the major system apps. It was published on 26 Dec 2026. Still open: trying it with scans, others' forms, a pen, a real printer and Orca.
- [ ] **Encyclopedia.** An optional [offline encyclopedia](apps/encyclopedia/README.md) that downloads Wikipedia and its sister
  projects from Kiwix, then searches and shows them without a network, built and tested in a headless session at the owner's
  request of 26 Dec 2026. It isn't on the ISO, so it can be published on its own (`tools/publish-app.sh apps/encyclopedia`),
  and was the same day. Test a full-size copy of Wikipedia on an installed system with Orca. Copying ProleWiki, asked for on 28 Dec 2026, is built and was tried on a few
  dozen of its pages. Still open: publishing it as 1.1.0, testing a whole copy, and asking ProleWiki
  whether it would offer one.
- [ ] **Theme packs and Firefox.** Check in release Firefox that the
  [signed 1.1 theme](packaging/firefox/README.md#checking-it) follows the default accent
  and another one. Try opening and sharing a [theme pack](crimson-gtk/THEME-PACKS.md) on
  an installed system.
- [ ] **Desktop.** Start already searches apps, Settings pages, files, Software and the
  web, and does sums. Add contacts, calendar and actions. Keep indexing optional.
  Restore windows, desktops and documents with application opt-outs and a clean
  session after repeated failures.
- [ ] **Switching people.** Let a second person sign in while the first stays signed
  in and locked. *19 Dec 2026: started. The login screen shows who is signed in and
  switches to their locked desktop. Start, the lock screen and `crimson-switch-user`
  bring up a login screen on a spare console through `crimson-greeter-switch@.service`.
  Unit tests, script tests and preview renders pass. Not yet tried with greetd, logind
  and polkit on an installed system. Still open: entering the password on the login
  screen once for a signed-in person, and notifying a locked desktop when someone else
  shuts the computer down.*
- [ ] **Accessibility and consistency.** Add conflict checks for shortcuts. Welcome
  and Settings already list them. Review keyboard traversal, scaling, contrast and reduced
  motion. The visual passes for Files, Notes, Calendar, Clock and Task Manager are done and
  recorded in [Design](DESIGN.md). Try them on hardware.
- [ ] **Files and notifications.** Unify Open With, defaults, previews, recent files,
  conflict handling and undo where safe. Add notification history, per-app controls,
  scheduled quiet hours and capture indicators. Show permissions the system can enforce.
- [ ] **Office.** Share templates, print, export, clipboard and recovery behavior.
  Improve Writer styles, pagination and format fidelity, Sheets formula explanations,
  dependency inspection, validation, ranges, charts and CSV previews, and Slides
  layouts, presenter tools and reporting of unsupported objects. Preserve originals.
- [ ] **Software.** Show package origin, trust, dependencies, space and duplicates
  across sources. Record installation history and explain interrupted operations.
- [ ] **Crimson Online.** What was built from 22 to 25 Dec 2026 is in the
  [archive](ROADMAP-ARCHIVE.md#crimson-online-2225-dec-2026). Still open:
  - [ ] **Security review, by someone independent.** The [extension runner](browser/EXTENSIONS.md) comes first: the store's 118
    extensions run in it without developer mode. It covers the extensions made for Firefox and Chrome with their cookies and
    requests, the files they save, their rules for requests, their pages' own storage, and [programs on the computer](browser/EXTENSIONS.md#programs-on-the-computer).
    Then [saved passwords](browser/PASSWORDS.md), and [security keys and passkeys](browser/SECURITY-KEYS.md).
  - [ ] **For the committee head.** Adopt rules for which extensions are listed and who reviews them. Decide whether
    [shelves](browser/SHELVES.md) may hold whole copies of pages, which is a question of copyright.
  - [ ] **On an installed system and real hardware.** Try the rebuilt window with Orca, saved passwords, passkeys with real sites, security keys
    of makes other than YubiKey, and the [dial](browser/DIAL.md), with touch too.
  - [ ] **On public sites.** Try [explaining and translating](browser/EXPLAINING.md) a page, with speakers of the languages. Confirm that
    YouTube's videos play in a [kept page](browser/LIBRARY.md#videos).
  - [ ] Report to WebKitGTK the crash with a screen reader that the browser [works round](ACCESSIBILITY.md#crimson-online-with-a-screen-reader).
  - [ ] Improve the controls for remembered site permissions, browser data, keyboard access and default application behavior.
  - [ ] Later: send a site to its [room](browser/ROOMS.md) by itself.
- [ ] **Taskbar feedback.** Adopted by the owner on 25 Dec 2026 after comparing the desktop with Windows 7.
  - [x] Show [progress on taskbar buttons](DESIGN.md#taskbar-buttons) for Files' copies and Crimson Online's downloads.
  - [ ] Show it for our other programs' long work, such as Software's installs.
  - [x] Light a taskbar button in its icon's own colour under the pointer.
- [ ] **Messenger.** Arrange independent review of [documented protections](MESSENGER.md).
  Improve identity-change notices, delivery status, connection diagnostics, attachments,
  local search and user-controlled history backup and restoration.
- [ ] **Music.** Offer playback when a CD appears. Read CD-Text, offer optional
  MusicBrainz lookup, copy tracks to FLAC or Opus and support personal playlists,
  local lyrics and multi-disc playback.

## P3 — Verify routine version upgrades

Keep the existing automated upgrade check. The
[26.12.7 tag check](https://github.com/KaiserCS/CrimsonBannerOS/actions/runs/50318984206)
passed the upgrade from the previous tagged release through the signed testing channel.

- [ ] **Verify the public stable upgrade from 26.12.6 to 26.12.7.** Upgrade a
  disposable installed system through the [stable repository](https://github.com/KaiserCS/CrimsonBannerOS/releases/tag/os-x86_64).
  Record the installed versions, reboot and confirm graphical login. Check for
  the pre-upgrade recovery point where supported.

This manual check is not a release blocker by default. Upgrade regressions that
cause data loss or prevent boot or login still take precedence.

The checks left over from 26.12.6 were dropped on 21 Dec 2026, because 26.12.7 replaced it.
The 26.12.6 ISO was never signed, and the upgrade from 26.12.4 was never followed through
to a reboot and graphical login. The [handoff record](ROADMAP-ARCHIVE.md#26126-release-handoff)
is in the archive.

## Phase III — Distribution independence

The long-term test is whether another maintainer can build, distribute, update
and recover Crimson Banner OS if the upstream distribution becomes unavailable.
Keep pacman and our signed repositories under the existing
[base decision](PRINCIPLES.md#dependency-register). Keep working with upstream
projects and isolate assumptions about how a distribution packages them.

Start III-A during the Monoceros freeze. The existing P1 Arch snapshot work
is the first milestone of III-D and can proceed independently of the desktop
changes. The phase letters group related work. Monoceros remains the release priority.

- [ ] **III-A — Inventory and audit.** Create a machine-readable inventory of
  build, runtime, installation and release dependencies. Link each critical
  capability to its provider, failure impact and tested alternatives. Automate
  the [portability audit](DEVELOPMENT.md#distribution-portability-audit)
  and record a baseline so later reviews can identify new assumptions.
- [ ] **III-B — Package management.** Give the shell and Settings a shared
  toolkit-independent interface in `crimson-core` for detecting capabilities
  and listing updates. Verify both before extending it to Software and Backup.
  Cover queries, installation, removal and updates through pacman, PackageKit
  and Flatpak where supported. Keep authorisation, signature verification
  and transaction safeguards with each backend. Test missing backends offline.
- [ ] **III-C — Portable builds.** Map library requirements to distribution
  packages and test the same source revision on Arch and a non-Arch system.
  Build the compositor, shell and representative apps from archived inputs
  offline. Verify graphical login, locking, unlocking and logout on both.
- [ ] **III-D — Independent repositories.** Agree on committee-controlled
  hosting and mirrors. Archive sources, build recipes, signatures and dated,
  immutable base package sets. Promote tested snapshots from `os-testing` to
  stable after installation, upgrade and login checks. Retain the previous
  working set. Exercise offline upgrades, rollback and urgent security fixes.
- [ ] **III-E — Portable recovery.** Record application identities, package
  origins, versions, settings and required capabilities in a backup manifest.
  Restore documents and desktop preferences on a different distribution.
  Report unavailable apps and ask before installing replacements. Keep older
  backups readable.
- [ ] **III-F — Installer profiles.** Separate filesystem copying and data
  preservation from kernel selection, initramfs generation, service activation,
  live package removal and repository setup. Test two profiles on disposable
  disks, including encrypted boot and preservation of an existing home.
- [ ] **III-G — Independent images.** Define the image contents and boot
  requirements separately from archiso. Build a bootable image from a pinned
  local repository with upstream mirrors unavailable. Verify offline install,
  first boot and recovery. Record hardware-specific firmware requirements.
- [ ] **III-H — Base packages and toolchain.** On 30 Dec 2026 the owner decided to
  grow a base of our own from Arch in four steps, instead of moving to another
  distribution. The system keeps working throughout, and each step is useful
  if the next takes longer than planned:
  - [ ] **1. Freeze.** Host a dated copy of the Arch packages we use, test it as
    a set and release it. Before users depend on it, have a fast lane that
    delivers urgent security fixes.
  - [ ] **2. Rebuild.** Compile those packages ourselves from Arch's recipes,
    starting with the compiler and core system.
  - [ ] **3. Diverge.** Change recipes where we have a reason, such as kernel
    settings or processor support.
  - [ ] **4. Stand alone.** Take updates from the original projects, not from Arch.

  Document the bootstrap tools, source provenance, patches and build order, and
  who handles security fixes and rebuilds. The work is done when we can rebuild the
  toolchain and base, produce an image and deliver a verified update without
  fetching another distribution's binary packages.

  Proposed timing: first put updates and packages behind one interface in the
  [core](#direction-after-monoceros), then freeze. Leave rebuilding until Crimson UI
  is under way. Proposed target for the fast lane: a day or two for an urgent fix.

Track **desktop portability** through III-B and III-C, **operational independence**
through III-D to III-G, and **distribution independence** through III-H.
For each claim, link the [independence exercise](PRINCIPLES.md#4-build-and-verify-without-the-platforms)
with its inputs, results, limitations and recovery steps.

### Project-maintained alternatives

Build one portable Crimson platform from components that maintainers can test
and replace independently. Applications should use the same Vala interfaces
and data formats whichever distribution supplies the base. Keep shared logic
in [Crimson Core](crimson-core/README.md), graphical controls in Crimson UI
and distribution-specific commands and package names in separate adapters.

- [ ] **Choose what to build.** During III-A, identify functions where an
  upstream dependency limits offline use, privacy, portability or local control.
  For each candidate, compare maintaining an adapter, contributing upstream
  and writing a Crimson implementation. Record the benefit, ongoing cost,
  security responsibilities and who can maintain it.
- [ ] **Start with update discovery after Monoceros.** In III-B, give the
  shell and Settings one Crimson implementation for combining update lists
  and reporting their freshness. Test it without a desktop using recorded
  provider responses. Both consumers must distinguish a successful empty
  result from stale data, an offline system and a missing provider. Leave
  privileged operations and package verification with the existing backends.
- [ ] **Prove native controls in the Planning Suite.** Exercise the same
  [Ashford records](apps/exchange/ashford.vala) through GTK and
  [Crimson UI](#native-graphics-and-a-compatible-vala-fork). Both must show
  85 t adopted, 80 t capacity and a 5 t shortfall offline. Only a council-approved
  revision may change the adopted plan. Verify keyboard and screen reader
  access and reopen the revised records in the other interface.
- [ ] **Verify each replacement before switching defaults.** Run the same
  behaviour and failure tests against both implementations on the III-C
  builds. Document remaining gaps and demonstrate a return to the previous
  implementation without losing user data.
- [ ] **Choose the base by function.** Compare the same Crimson revision on
  Arch and a second base for each intended use, such as an older laptop or
  a cooperative workstation maintained offline. Record hardware support,
  resource use, security update lifetime, offline recovery and maintenance
  effort. Use those results to recommend a base for each role.

## Later work and dependencies

- [ ] Once exchange formats have held up in use, connect production orders,
  scheduling and actual output to Planner. Map resources and infrastructure in Atlas.
- [ ] Keep Accounts budgets and costs separate from Planner's labour arithmetic.
  Labor may share aggregate availability and training needs only. Preserve the
  prohibition on scoring workers in [Principles §12](PRINCIPLES.md).
- [ ] Prepare a user guide, contributor guide and issue templates. Prepare interfaces
  for translation now and start translating after beta. Update public branding as code
  changes while preserving installed IDs, session names and configuration paths.
- [x] **An intranet of signed sites**, adopted on 25 Dec 2026 ([decision](PRINCIPLES.md#decision-record), [how it works](browser/SITES.md)).
  People copy sites and pass them on, with no server that all of them need. It's for material that can be public:
  sites for members only aren't planned now.
  - [x] ~~A signed site as a file that Crimson Online makes, opens and gives.~~ *Merged on 25 Dec 2026
    ([PR 135](https://github.com/KaiserCS/CrimsonBannerOS/pull/135)), so it's part of 27.1.0. Still to try on a real desktop: the light theme, Orca, and
    opening a site from Files.*
  - [ ] [Site Builder](apps/sitebuilder/README.md), an optional app that makes a site without HTML, built at the owner's request of
    26 Dec 2026. Tested with a simulated pointer and keyboard. Sound and video, with captions and what's said, were
    added at the owner's request the same day. It isn't on the ISO, so it can be published on its own
    (`tools/publish-app.sh apps/sitebuilder`). Signing from it needs a Crimson Online with `--make-site`; with an older one the folder is chosen by hand.
    It was published the same day. Still open: trying it with people who don't write HTML, with Orca and on a real desktop.
  - [x] ~~A hub that lists sites and carries copies of them.~~ *It comes with Crimson Online and is on the new tab page
    ([the hub](browser/SITES.md#the-hub)).*
  - [x] ~~The hub checks GitHub for a newer listing, kept there as a [tree](intranet/README.md).~~ *Decided and made on 26 Dec 2026. The first
    one is still to be signed and published with `tools/publish-hub.sh`.*
  - *Not needed, as decided on 25 Dec 2026: fetching sites from one computer to another over the Crimson Banner network, and with it an always-on
    computer that keeps a copy of every site. Sites are given as files and carried by the hub.*
- [ ] Revisit the Intel Mac ISO recipe when hardware and testing capacity permit.

## How we review changes

Use the [development checklist](DEVELOPMENT.md#change-checklist) when reviewing
features. Each new harness should identify the behaviour existing tests cannot cover.

At each monthly review:

- Review funding, replacement effort and the practical effect of losing critical
  dependencies. Record unknowns and revisit [exceptions](PRINCIPLES.md#7-exceptions-are-reviewed)
  by their due dates. Document decisions and link the evidence.
- Check Resources labels, notes and future exports for personal information.
  Exercise small-group reports against [worker privacy rules](PRINCIPLES.md#12-a-workers-record-is-their-own).

One task remains to be finished:

- [ ] Ask the Party to settle the [open governance questions](PRINCIPLES.md#8-who-decides-and-who-holds-the-keys)
  before expanding authority. Document succession, appeals, voting and custody
  arrangements when agreed.

The Digital Infrastructure Committee head is responsible for unassigned work.
Record an owner and deadline when agreed. Work through priorities in order,
strike through completed items with a date and link the evidence. At month end
record progress, slips, criticism, assumptions corrected, the effect of suggestions
in practice and the next priorities. Protect contributors’ privacy. The first review is due **31 Dec 2026**.

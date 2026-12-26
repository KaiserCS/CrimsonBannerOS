# Crimson Banner OS roadmap

**First, test and release 27.1.0, codename Monoceros. The major system apps' features are frozen until then.**
Afterwards shorten the time it takes to check a change, consolidate shared application code
and finish the exchange of records between Resources, Planner and Council.

Security incidents, data loss and regressions take precedence throughout.
The [archived roadmap](ROADMAP-ARCHIVE.md) preserves earlier decisions, release evidence
and the scope of [Gates A, B and C](ROADMAP-ARCHIVE.md#8-after-the-conversion-depth-before-breadth).

## P0 — Release 27.1.0 (Monoceros)

On 23 Dec 2026 the owner froze features and settled the next release: it is 27.1.0, no release
takes place before January 2027, and the codename Monoceros opens a new era after Project Andromeda.
Fixes continue. The new features listed further down wait until after it. On 26 Dec 2026 the owner made clear that
the freeze is for the major system apps, so an optional app that isn't on the ISO can be published before the release.

- [ ] **Installation.** Run the [ISO workflow](.github/workflows/iso.yml) on `main` with `publish` off and
  `test_encryption` on. A release tag doesn't run the encrypted install, so start that one by hand.
  Then install the image on a real computer.
- [ ] **Upgrade.** Take a computer from 26.12.7 through an update, a restart and a graphical login, with
  its settings and files intact.
- [ ] **AMD desktop.** Repeat the [hardware checklist](HARDWARE.md), and try passkeys, rooms, the VPN page,
  switching people, and installing and removing a program in Software.
- [ ] **Accessibility.** Check the installer, Crimson Online, Software and Settings by keyboard and with Orca.
  This and an older Intel laptop can follow the release.
- [ ] **Release notes.** Bring the [27.1.0 changelog](CHANGELOG.md) up to date with any later fix before tagging.
- [ ] **Dependencies.** Review the entries the [register](PRINCIPLES.md#dependency-register) still marks as proposed.
- [ ] **Optional apps.** Publish them again with the release. All 16 were last published on 26 Dec 2026.
  Since then Lessons, Quizzes and Whiteboard have changed, and so has the theme that every app is built with.

Signing the 26.12.7 ISO was dropped on 23 Dec 2026, when the owner decided that installer images need
[no signature of their own](SIGNING.md#installer-iso-signatures).

## P1 — Shorten the development cycle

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
- [ ] Index Vala files, namespaces and functions once per compilation group in
  [the linter](tools/lint-vala.py). Include the installer. Check known collisions
  and valid fixtures before comparing diagnostics and timing across the tree.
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

- [ ] Split the shared model list in [utilities/meson.build](utilities/meson.build)
  by consumer. Give each executable only its required sources and dependencies.
  Confirm that editing Writer leaves Calculator, Backup and Sheets untouched.
  *16 Dec 2026: the model and the shared app code are now compiled once, as the
  `utilities-model` and `utilities-common` static libraries, instead of once per
  program. A clean build fell from 2 min 44 s to 33 s on four cores (810 C
  compile steps to 172). Editing Writer's model rebuilds in seconds but still
  relinks every program. In CI the utilities part fell from 9.9 to 5.6 minutes
  ([run](https://github.com/KaiserCS/CrimsonBannerOS/actions/runs/49856413901)). Splitting by consumer remains open.*
- [ ] Split the large utilities and shell unit tests into named GLib tests and
  Meson suites. Reuse compiled models where practical. Run unit tests from the
  graphical build when available and retain separate model-only checks for dependency
  changes, scheduled verification and development without GTK.
- [ ] Share small fixtures for temporary profiles, clocks, documents, local servers,
  signing keyrings, process cleanup and logs. Replace fixed waits in the
  [shell session test](shell/test/in-session.sh) with bounded readiness checks.
  Keep deliberate timing tests for keyboard and window behavior.
- [ ] Render changed screens on ordinary pushes and representative light and dark
  screens for theme changes. Generate the full gallery on scheduled, manual and
  release runs. Upload images as artifacts and capture failures without embedding
  Base64 images in logs. *16 Dec 2026: the Vala parts draw only when touched and
  upload their pictures as `screens-PART` artifacts; a theme change still redraws
  every part, side by side.*
- [ ] Batch compatible [headless renders](crimson-gtk/test/headless.sh) with isolated
  profiles. Keep fresh sessions for startup tests. Check exit status, image dimensions
  and GTK errors. Assert the intended UI state in interaction tests.

**Coverage to preserve.** Keep real disk, encrypted installation, Btrfs and ext4
recovery, signed upgrade and publication checks. Retain lock, input, Wayland,
Xwayland, accessibility, backup restore, document round trips, signed exchange,
ledger integrity, voting and planning arithmetic tests. Compare selected and full
runs before retiring any duplicate job.

## P1 — Prove recovery on installed systems

- [ ] **Updates and System Health.** Share update state between Settings, Software
  and system helpers. Record starting and target versions, space checks, snapshots,
  interruptions, reboot and successful login. Surface failed services and launches,
  package issues, backup age and recovery actions in Diagnostics. Offer a local
  event history and a report the user can review before sharing.
- [ ] **Backup and restore.** [Backup](BACKUP-PLAN.md), file restore and Welcome's
  restore entry point already have folder-based tests. Exercise plain and encrypted
  USB drives, hourly runs, a verified file restore and a whole-home restore after
  reinstall. Show exclusions, conflicts and space before restoring. Add selective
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

Extract behavior as applications need it. Start with two consumers and verify
both before moving another application.

- [ ] Introduce a GTK-independent `crimson-core` for configuration, errors, logging,
  atomic saves and version migrations. Extend [crimson-gtk](crimson-gtk/) with
  common windows, dialogs, shortcuts, accessible controls, progress and empty states.
- [ ] Define one application record using existing `app.json` and desktop entry
  conventions. Validate IDs, icons, file types, executables, dependencies, packages,
  catalogue entries, test targets and sample screens. Derive repeated lists from it.
- [ ] Share document handling across Office and organizational apps. Cover autosave,
  crash recovery, external changes, older files, read-only fallback, recent files,
  overwrite confirmation and lossy imports. Test interrupted writes and full disks.
- [ ] Give file copies, backups, downloads, installations and indexing a common
  progress and cancellation interface. Show completion, history and safe retries
  in the shell. Resume only operations that can recover reliably.
- [ ] Split large files as features touch them. Separate compositor input, outputs,
  rendering and window management under existing behavior tests. Separate navigation,
  document state and operations from the windows in Software, Files, Music, Crimson
  Online, Office, Paint, Installer and Resources.

## P2 — Connect Resources, Planner and Council

See the [shared planning workflow](apps/PLANNING-SUITE.md) and implementation guides for
[Resources](apps/resources/PLAN.md), [Planner](apps/planner/PLAN.md) and [Council](apps/council/PLAN.md).

[Resources](apps/resources/README.md) has items, places, movements, stock, ledger
history, stocktakes, Overview, equipment, upkeep and capacity, and periods closed
with signed report and capacity files for Planner, with quotas back, and signed requests
to Council. [Signed quotas](apps/exchange/README.md) travel from Planner to Council, and
Council's signed decisions travel back to Planner and Resources. Follow the [agreed design](RESOURCES-PLAN.md) in order.

- [x] ~~Equipment, upkeep and stated capacity~~ (16 Dec 2026, [step 3](apps/resources/README.md#equipment), `8e3508e`).
- [ ] Track shortages, trends and discrepancies across periods.
- [x] ~~Put the common period calendar in Planner. Close periods in Resources and
  exchange signed stock and capacity reports and approved quotas. Support version 2
  losses, expected losses and capacity constraints~~ (16 Dec 2026, [step 4](apps/resources/README.md#periods)).
- [ ] Show planned against actual results per period.
  *17 Dec 2026: Planner's Results page and Needs, carried once
  ([README](apps/planner/README.md#how-a-plan-is-worked-out), `/needs`, `/ashford`).
  Resources writes the needs file at each close (`needs_file` test, `apps/exchange/test.sh`).
  Open: variance reasons.*
- [ ] Preview imports, identify obsolete or duplicate records and retain version,
  origin, period and prior references. Compare scenarios and explain unmet targets.
- [x] ~~Return signed decisions to Planner against the exact proposal, including
  amendments and recounts. Preserve Planner's separate quorum of councils.
  Send resource requests to Council and record decisions back in Resources~~
  (16 Dec 2026, [step 5](apps/exchange/README.md#send-a-decision-back): Council's
  `/figures-back`, Planner's `/council-answers`, Resources' `requests` tests and
  `apps/exchange/test.sh`).
- [ ] Exercise one complete offline period with the Ashford example, including
  cancellation, repeated imports, a correction and reopening saved files.
  *17 Dec 2026: Planner's part is the `/ashford` test (see the
  [suite guide](apps/PLANNING-SUITE.md#ashford-acceptance-exercise)). A
  correction to a closed period, by reopening it, is the `/closing` test.*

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
  and was the same day. Still open: the register's proposed entries for Kiwix's library, Zstandard and Xapian, and trying it with a full-size
  Wikipedia, on an installed system and with Orca.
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
- [ ] **Crimson Online.** Check the rebuilt window with Orca and on real hardware. Recover interrupted
  downloads. Improve the controls for remembered site permissions, browser data, keyboard
  access and default application behavior.
  *22 Dec 2026: the window is rebuilt in Vala on `crimson-gtk/`, keeping WebKitGTK and the
  C code behind it, with its tabs in a rack that folds, a tuner for the address and numbered
  presets on a new tab (the owner's decisions), since then a home page of covers to flip through. Open tabs are saved as they change, so they reopen after a crash
  (`browser/test/run-selftest.sh`).*
  *22 Dec 2026: it has a runner of its own for [extensions](browser/EXTENSIONS.md), at the owner's decision, until
  WebKitGTK offers one. None ships yet: rules for what's listed and who reviews it are still to be adopted, and the
  runner needs an independent security review first. Developer mode lets anyone load their own (the owner's decision).*
  *23 Dec 2026: in developer mode it also runs extensions made for Firefox and Chrome, from a file, with cookies and
  requests among what they may use once the person agrees (the owner's decision). The review has these to cover too.*
  *23 Dec 2026: a [store](browser/EXTENSIONS.md#the-store) inside the browser lists 43 that ran without faults, at the owner's
  request, and the home page has a pane of pinned sites beside the way to it. The store's extensions run without developer
  mode, so the review of the runner, and rules for who reviews what's listed, matter more now.*
  *23 Dec 2026: in developer mode the store lists 12 more, [experimental](browser/EXTENSIONS.md#experimental-ones), each with
  its known faults (the owner's request). They stop when developer mode is turned off.*
  *25 Dec 2026: the runner gained [what those 12 lacked](browser/EXTENSIONS.md#experimental-ones): keys, frames, strict sites, tabs of
  their own, sign-in windows, and clearing the history and the cache (the owner's request). The review has these to cover too.
  Any extension may also use [programs on the computer](browser/EXTENSIONS.md#programs-on-the-computer) that let it, once the
  person agrees (the owner's decision).*
  *23 Dec 2026: covers are made of what a page says of itself: its picture, icon, colour and description (the owner's
  request, `browser/src/covers.vala`). A picture is fetched only for a bookmarked or pinned page, without cookies, and
  drawn again in a process apart. **Pictures on Covers** in the menu's settings turns it off and deletes them.*
  *23 Dec 2026: a [Library](browser/LIBRARY.md) keeps pages whole on the computer, finds them by any word from the address, and offers
  the copy when a site is gone (the owner's decision, first of the plan for what sets the browser apart). Bookmarked pages are kept too, which can be turned off.*
  *25 Dec 2026: pages built by scripts keep their layout, and a kept page's videos are [kept with it](browser/LIBRARY.md#videos), at the owner's request
  (`browser/test/library-test.vala`, `browser/test/run-selftest.sh`). yt-dlp, which some need, is one of the browser's packages by the owner's decision. YouTube's own videos download (the owner's test); that they then play in the copy is still to be confirmed there.*
  *24 Dec 2026: sign-ins last after the browser closes. Until then WebKit was never told where to keep cookies, and forgot them all
  (`browser/test/run-selftest.sh`).*
  *23 Dec 2026: [shelves](browser/SHELVES.md) of pages, with a note on each, can be signed and given to others as a file (`browser/test/shelf-test.vala`). They hold
  links and notes. Whether they may hold whole copies of pages is a question of copyright for the committee head.*
  *24 Dec 2026: [rooms](browser/ROOMS.md) are windows with sign-ins of their own, each in its own colour of glass (`browser/test/room-test.vala`,
  `browser/test/run-selftest.sh`). Sending a site to its room by itself is left for later.*
  *24 Dec 2026: Cordon's panel names the [sites a page reaches](browser/blocker/README.md#its-panel), says what each was for where its lists know, and
  can stop one on that site (`browser/test/run-selftest.sh`). Tried with the real engine and lists on a test page.*
  *23 Dec 2026: [downloads](browser/DOWNLOADS.md) can be paused, and go on after the network or the browser stops
  (`browser/test/run-selftest.sh`). With Orca, sign-in pages no longer crash, Tab leaves a page, and every page can be read
  (`browser/test/screen-reader.sh`). The crash is WebKitGTK's fault and is [worked round](ACCESSIBILITY.md#crimson-online-with-a-screen-reader):
  it still has to be reported to them. Orca on real hardware is still to be tried.*
  *23 Dec 2026: the scale under the address [turns back](browser/DIAL.md) to the tabs that were open earlier, for a week, at the owner's
  request (`browser/test/dial-test.vala`, `browser/test/run-selftest.sh`). Still to be tried on real hardware, with touch too.*
  *24 Dec 2026: a key beside the address [passes a page on](browser/PASSING-ON.md) to News, People's Archive or Theater Mode, at the
  owner's request (`browser/test/run-selftest.sh`). A model on the computer can [explain or translate](browser/EXPLAINING.md) the page when it's asked to
  (`browser/test/page-text-test.vala`). Tried with Gemma 4 E2B in a cloud machine. Still to be tried on real hardware, on public sites and with speakers of the languages.*
  *23 Dec 2026: it saves [passwords](browser/PASSWORDS.md) in the desktop's keyring, at the owner's decision, and puts one in
  only when it's chosen (`browser/test/run-selftest.sh`, `browser/test/keyring.sh`). The keyring opens with the sign-in password. Still open:
  an independent security review, and trying it on an installed system. Bookmarks and passwords come in from the files other browsers
  export (`browser/test/import-test.vala`). It [fills in names and addresses](browser/ADDRESSES.md) too (`browser/test/form-test.vala`).*
  *22 Dec 2026: sites can use [security keys on USB](browser/SECURITY-KEYS.md), through a WebAuthn of our own, at the
  owner's decision, as WebKitGTK has none. Tested with a pretend key (`browser/test/run-selftest.sh`). The owner tried
  a YubiKey with Google on 23 Dec 2026, and it worked. Still open: other makes, and an independent security review.*
  *23 Dec 2026: [passkeys can be kept on this computer](browser/SECURITY-KEYS.md#passkeys-on-this-computer) too, in the desktop's keyring (`browser/test/passkey-safe-test.vala`,
  `browser/test/keyring.sh`). Still open: trying them on an installed system with real sites, and the same security review.*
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

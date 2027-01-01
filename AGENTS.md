# Working on Crimson Banner OS

Crimson Banner OS is maintained by the Workers' Party of America's Digital
Infrastructure Committee. Apply [the principles](PRINCIPLES.md) of self-reliance
and collective administration. Leave the work understandable and reproducible
by a human maintainer without access to this session or a hosted assistant.

## Before changing anything

- Establish whether the request is for analysis, implementation or delivery.
  Keep reviews read-only unless the user also requests changes.
- Check `git status --short --branch` and inspect relevant diffs, including
  staged work. Preserve existing edits and untracked files. Stay on the current
  branch unless the task calls for a different one.
- For substantial work, trace the affected code, build definition, tests and
  a comparable implementation. Consult the applicable app design and
  [roadmap](ROADMAP.md). Verify planned features and flags against current code.
- Discover relevant tools and versions with `command -v` and `pkg-config`.
  Workstation and cloud images vary. See [Development](DEVELOPMENT.md) for
  build commands, repository layout and release procedures.

For Planner, Council or Resources, start with the [planning suite guide](apps/PLANNING-SUITE.md)
and the affected app’s `PLAN.md`. Treat unchecked work as proposals.

## Scope and authority

- Deliver the smallest complete change that solves the stated problem. Include
  relevant error handling, persistence, integration and documentation. Keep
  unrelated cleanups and speculative options out of the diff.
- Follow the user's authorisation for commits, pushes, merges and delivery.
  A request to edit files alone leaves changes in the working tree. Stage only
  intended changes when committing. Check the destination before pushing.
- Treat release creation, tag pushes and package publication as distinct actions
  requiring explicit authorisation. A pushed `v*` tag triggers the ISO workflow.
  Leave official signing to the human custodian under [Signing](SIGNING.md).
- Refer unresolved policy, governance and exception decisions to the committee
  head. Distinguish proposals from adopted decisions and tested work from releases.
  Never include confidential records, credentials or private keys in assistant
  input, logs or deliverables. Follow [Security](SECURITY.md) for private reports.

## Architecture and compatibility

- Use Vala, GTK 4 and GLib/GIO for desktop apps, and C and wlroots for the compositor.
  Crimson Online's window is Vala on WebKitGTK; its blocker, data file and address
  rules stay in C. Follow existing Meson, Ninja, shell, Python and Arch packaging
  conventions in the affected component.
- Keep `crimson-core` independent of graphical toolkits. It must not import, link
  to or expose GTK or Crimson UI types, directly or transitively. Shared
  application services and data models belong in the core; windows, widgets,
  rendering and presentation belong in the graphical layer. GTK and Crimson UI
  may both consume the same core APIs, never the reverse. Keep core tests runnable
  without either toolkit.
- Reuse existing services, widgets, persistence helpers and test fixtures.
  Keep models testable without GTK where practical. Separate unrelated sources
  so changing one utility does not force others to rebuild.
- When extending a large file, extract coherent responsibilities where that
  simplifies the change. Protect sensitive behaviour with regression tests.
  Avoid broad rewrites and frameworks with no demonstrated second use.
- Preserve documents, settings, file associations and protocol compatibility.
  For format changes test older inputs, failed writes and recovery. Keep
  `redstar-*`, `RedStarOS`, `~/.config/redstaros` and app IDs stable unless
  an explicit migration is part of the task.
- Use Crimson Banner OS publicly, Crimson Online for the browser and unprefixed
  app names. Follow [Design](DESIGN.md) and reuse `crimson-gtk/`. Check light
  and dark appearance, small windows, focus, keyboard access and accessible
  names against [Accessibility](ACCESSIBILITY.md). Prepare for localisation
  while retaining English strings until after beta.

## Dependencies, packaging and privacy

- Licence original code GPL-3.0-or-later. Preserve third-party terms and notices.
  Prefer community control, copyleft and distribution packages. For significant
  dependency, licence, hosting or distribution decisions consult the FSF guidance
  in Principles §6 and record differences. Keep exceptions within §7.
- In the same change, record each new dependency's purpose, governance, licence,
  known funding and exit path. Update affected layer classifications and both
  scores. Preserve the 75% count floor and assess critical capabilities separately.
  Flag overdue reviews. Send dependency fixes upstream through authorised channels.
- Align Meson requirements, package dependencies, app metadata and ISO contents
  where affected. Core versions come from `VERSION` and `tools/version.sh`.
  Separately distributed apps have independent versions. Avoid incidental bumps.
- Preserve offline local work. Disable tool telemetry. Explain background network
  activity and user controls. Never add analytics or automatic crash uploads.
- Apply Principles §12 to data models, exports and reports. Prohibit individual
  productivity scoring, rankings, personal time tracking and administrative
  overrides. Check free-text fields and small groups for indirect identification.
  Keep transaction accountability separate from worker evaluation.

## Verification

Run the narrowest existing checks that exercise the change, especially for a small
fix. Under the owner's rule of 26 Dec 2026, run broader checks only when the owner
authorises them, and say which were left out. Keep required checks runnable locally
on a prepared machine. Use the [development examples](DEVELOPMENT.md#building-and-testing)
for component tests.

| Change | Start with |
| --- | --- |
| Documentation or policy | `tools/test-links.py` for links and anchors, examples, and `tools/test-principles.sh` for principles changes |
| Scripts | Syntax check with the declared interpreter and relevant fixtures |
| Vala model or file format | `python3 tools/lint-vala.py` on affected directories, compile and run targeted Meson tests |
| Interface or shared theme | Affected builds, headless rendering, interaction and accessibility checks |
| Shell or compositor | Relevant unit, session, input, lock and client integration tests |
| Organisational records | Ledger, voting, arithmetic, privacy and signed exchange tests as applicable |
| Installer, backup or release | Disposable disks or VMs, preservation, restore, upgrade and signature checks as applicable |

- Reuse a harness unless it cannot demonstrate the behaviour. Explain the gap
  before adding one. Prefer deterministic fixtures and bounded readiness checks.
  Keep regression coverage when reducing runtime. Never test on personal disks.
- `./check.sh --list` shows what can run on this machine. `--app NAME` runs one
  section and `--changed` those a branch touches, which for a shared component
  can be most of them.
- Once authorised, run `./check.sh` for broad verification and `./check.sh --packages`
  when package validation is needed on a suitable host. Inspect skips and additional
  CI jobs. Group related fixes before an authorised push.

## Before handing back

- Review the resulting diff and new files. Run `git diff --check` and check staged
  changes separately. Keep generated builds, caches and temporary data out.
- When a source ZIP is requested, include tracked assets and intended new files.
  Preserve screenshots referenced by `app.json`. Inspect the archive for omissions,
  secrets and unrelated files before delivery.
- Summarise the outcome, relevant decisions and remaining limitations. Distinguish
  passing, failing, skipped and unavailable checks. Identify static review and
  outstanding hardware validation. Link evidence before marking roadmap work done.

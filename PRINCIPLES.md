# Principles of Crimson Banner OS

Crimson Banner OS is the Workers Party of America's system. Its Digital Infrastructure
Committee takes **self-reliance** from Marxist-Leninist thought. A computer used to
organise work is a means of production. Whoever controls its essential software,
infrastructure and upkeep can set terms for the people who depend on it.

Judge self-reliance by what people can do together. Can they keep working, recover
their records, maintain the system and distribute a verified update if a supplier
withdraws or a maintainer leaves? Record where the answer is uncertain.

[Dependency register](#dependency-register) · [Layer scores](#layer-scores) ·
[Exceptions](#7-exceptions-are-reviewed) · [Work still open](ROADMAP.md)

## 1. The work is collective property

All original project code is **GPL-3.0-or-later**. Anyone may use, study, change,
share and fork it. Private changes are permitted. When distributing covered work,
follow the [licence](LICENSE), including its conditions on source and recipients'
freedoms. Third-party components retain their own terms. We require no contributor
licence agreement and publish no proprietary or enterprise edition.

Copyleft protects recipients' freedoms. It does not transfer copyright to the
Party or decide who governs the project. Collective administration also requires
access to source, documentation, build inputs, infrastructure and practical
knowledge. A custodian holds those responsibilities on the project's behalf (§8).

## 2. Control the base

Prioritise the layers people cannot work without. Prefer community, cooperative,
public or non-profit governance over control by a single company, and copyleft
over permissive terms where both serve the need. Consider who pays for development,
who can change the terms of access and who could maintain a replacement.

- **Core software.** Require free software. Keep the project's own application
  catalogue and package repositories free. Any departure needs an explicit,
  scoped decision under §7 before adoption.
- **Hardware.** Prefer free firmware. Where existing equipment requires non-free
  components, identify them by image, minimise their use and review alternatives.
  Consider the cost of replacing working equipment to the people who own it.
- **Infrastructure.** Treat development tools, hosting and delivery as dependencies
  even if no code from them runs on an installed system.
- **User choice.** Recommend free software. Software also lists labelled third-party
  options under §7. A listing does not make a program part of our distribution.
  Do not silently install an optional application.

## 3. Every dependency is accounted for

Add a [register entry](#dependency-register) in the change introducing a dependency,
including build tools and services. Identify its purpose, licence, governance,
funding where known and a way out. For critical dependencies describe the effect
of losing access, the labour needed to replace them and what has been tested.
Record unknowns openly. A community licence alone cannot establish independence
from a vendor or funder.

Update the [layer scores](#layer-scores) when a layer changes. Keep the adopted
75% count floor and weighted warning. A passing score cannot justify losing an
essential capability. Review each such risk separately under §§4 and 7.

## 4. Build and verify without the platforms

A member with local sources, tools and required packages should be able to build
and check the desktop offline. Keep [check.sh](check.sh) the local entry point.
Report skipped checks. New required checks must have a documented local path.

**Current limits.** [Hosted CI](.github/workflows/check.yml) selects jobs by change
and includes checks outside the local runner, including portal and accessibility
tests. [ISO construction](tools/iso.sh) can fetch packages.
Normal [stable publication](tools/publish-os.sh) verifies the remote tag and
requires [GitHub workflow evidence](tools/release-gate.py). Local repository
generation with `--local` does not establish equivalent release evidence.

Before claiming operational independence, record the date, inputs, result,
limitations and recovery steps for each exercise below in the roadmap review.

- Build from an independent source copy and preserved package versions without
  network access. Compare outputs before claiming reproducibility.
- Run required checks locally, including installation, signed upgrade, graphical
  login and recovery. Preserve the existing release checks during migration.
- Exercise alternate distribution of a signed test update and verification by a
  disposable client. Verify recovery of signing authority under [Signing](SIGNING.md).
- Have another authorised maintainer repeat the procedure from written instructions
  without the original workstation or a hosted AI assistant.

## 5. Nothing reports home

No telemetry, analytics or automatic crash reports leave the machine. Disable
tools' default reporting. No external account or cloud service is required for
ordinary local use. Keep documents accessible, exportable and recoverable offline.

Distinguish an explicit action such as sending a message from continuing traffic
for an enabled service. Explain the destinations, data, timing and controls for
background activity. Limit connection traffic to what the service needs. Enabling
a service never authorises unrelated collection. Let users inspect diagnostic
reports and decide whether to share them.

[Messenger](MESSENGER.md) can remain active after its window closes. Volunteer
peers may relay traffic and observers can infer timing and volume. Encryption
does not guarantee anonymity. Include these limits in user-facing explanations.

## 6. Decisions are open and written down

Record significant decisions with the date, responsible body or delegate,
evidence, alternatives, costs, reasoning and conditions for reconsideration.
Keep policy here, implementation history in commits and progress in the
[roadmap](ROADMAP.md). Preserve dissent and corrections where appropriate.
Keep personal information, confidential reports and private key material out
of public records.

For licence, hosting and distribution decisions consult the
[Free Software Directory](https://directory.fsf.org/), [GNU licence list](https://www.gnu.org/licenses/license-list.html),
[distribution guidelines](https://www.gnu.org/distros/free-system-distribution-guidelines)
and [repository criteria](https://www.gnu.org/software/repo-criteria.html).
Record any divergence. These recommendations inform the committee's judgement.

## 7. Exceptions are reviewed

The committee head is responsible for each exception until another custodian
is recorded. At each review record the material need, affected users, alternatives
tried, cost of removal and outcome. End the exception or publish a reason for
continuing it, the next action and a new review date. An overdue warning from
[the checker](tools/test-principles.sh) is a reminder. It cannot renew an exception.

| Exception | Decided | Review by | Ends when |
|---|---|---|---|
| Non-free firmware, drivers and microcode on the Linux and Mac ISOs | 22 Nov 2026 | 2027-05-27 | free replacements for firmware, microcode and drivers on supported hardware |
| Mainline Linux in the main edition, not Linux-libre | 20 Nov 2026 | 2027-05-27 | free firmware for that hardware |
| Arch Linux as the base, and the libre ISO updating from Arch's repositories | 20 Nov 2026 | 2027-05-27 | a Parabola-based edition, or a `your-freedom` style blacklist |
| GitHub hosting, CI, release evidence and distribution | 19 Nov 2026 | 2027-05-27 | Independent hosting, verification and delivery pass the same release checks with sustainable upkeep |
| AI-assisted development with a company's tool | from the start | 2027-05-27 | maintainers demonstrate equivalent work locally or without an assistant |
| Software lists labelled non-free or unknown third-party options | 3 Dec 2026 | 2027-06-03 | Review unmet user needs, free alternatives and labelling errors. End when the head adopts a free-only listing policy after review. |

The main image includes non-free firmware. Arch and the AUR offer non-free
packages, and Software uses packagers' licence claims, which can be wrong.
Its **Free software only** filter cannot certify compliance. The deferred libre
recipe excludes the listed proprietary components but retains Arch repositories.
We make no claim of FSDG compliance. See [image availability](README.md#installing).

## 8. Who decides, and who holds the keys

Under the arrangement recorded on 27 Nov 2026, the head of the Digital
Infrastructure Committee decides what enters the official distribution, which
exceptions stand and what the project signs while the committee is small.
The Vanguard appoints maintainers. Anyone may propose a change. An appointed
maintainer or the head must take it up for inclusion. Anyone can distribute
a lawful fork under their own direction and signing key.

- **Accountability.** Record delegated decisions under §6 and reconsider them
  through the monthly review. The existing plan calls for votes and dispersed
  signing responsibility as membership expands. The threshold, electorate,
  majority, appointment and recall of the head, appeals, emergency powers and
  succession procedure remain open for Party determination. This text grants
  no additional authority.
- **Custody.** The head currently holds signing responsibility. Keep signing
  out of CI. Follow [Signing](SIGNING.md) for offline backups, revocation,
  verification and rotation. The earlier key is retired. Record real recovery
  evidence privately. Document the handover before adding custodians.
- **Technical knowledge.** Maintain instructions another authorised person can
  follow. Human maintainers review and must be able to explain accepted changes.
  AI tools may propose work but have no decision or signing authority. Keep
  confidential records and credentials out of hosted assistants. Check provenance
  and licence compatibility before accepting generated material.

## 9. The mass line: suggestions are always welcome

Learn from the actual conditions of work through voluntary conversations,
Messenger and issues. Record the need, discuss a response with those affected
and return the proposed solution for practical use. Answer every suggestion
with adoption, deferral or rejection and the reason. Respect confidentiality.

At each monthly review report what suggestions changed, whether the solution
worked, what assumptions failed and what to correct. Invite criticism and record
the committee's own assessment. Never substitute involuntary measurement for
participation.

## 10. Who it is for

Serve the Workers Party of America first and, with it, unions, workers'
cooperatives, schools, libraries, tenants' and community organisations.
Prioritise demonstrated needs, including use on inexpensive and older computers.

Publish [tested hardware and limitations](HARDWARE.md). The recorded AMD desktop
result leaves older Intel and laptop support to verify. Include resource use,
keyboard navigation, screen readers, scaling and offline operation in testing.
Prepare interfaces for translation while keeping English strings until after
beta, as decided on 27 Nov 2026.

## 11. Give back to the commons

Self-reliance includes international cooperation. Send fixes upstream, share
reusable work and acknowledge the labour and funding behind dependencies.
When funds permit, prioritise support for community, cooperative and volunteer
projects we rely on.

Respect contributors' time. Compare improving shared software with maintaining
a replacement. Reuse working components and test fixtures. Run focused checks
during development and preserve comprehensive coverage for affected systems
and releases. Explain the additional behaviour each new harness protects.

## 12. A worker's record is their own

Organise work without measuring workers, as agreed on 29 Nov 2026.

- The official distribution provides no individual productivity scores, rankings,
  output per person or personal time tracking in programs, files or reports.
  No supported administrator setting or extension may enable them. Reject such
  changes to the official system. The GPL preserves others' freedom to modify it.
- Each person keeps their own skills, training and offered hours locally and
  chooses what to submit. A council sees only what was shared. Planning receives
  workplace or council totals only. Combine or withhold small groups where
  individuals could be identified.
- Collect only what a transaction requires. Document purpose, access, retention
  and correction. Keep authorisation records separate from performance evaluation.
  Use organisations, teams or stores as [Resources handlers](apps/resources/README.md).
  Free-text labels and notes can still identify people. Review exports and linked
  records for indirect identification even when no report totals by person.

## Applying it: checks for a change

- Whose problem does the change solve, and how will those affected evaluate it?
- Does it preserve data, accessibility, offline use and workers' control of records?
- What leaves the machine, under whose authority, and how can users stop it?
- Is original code GPL-3.0-or-later? Are third-party terms and upstream fixes recorded?
- Have dependencies, funding, scores, exceptions and practical exit costs been reviewed?
- Can another maintainer explain, test, recover and support the change locally?

## Decision record

- **20–22 Nov 2026.** Arch was chosen for hardware and package support. Its
  repositories and the main image diverge from GNU distribution guidance.
  The libre recipe alone cannot resolve repository policy.
- **3 Dec 2026.** The committee head retained access to external software sources
  to preserve user choice. Free programs come first. Keep unknown licences visible
  as unknown and identify unreviewed AUR recipes.
- **4–5 Dec 2026.** Messenger moved from Matrix to Yggdrasil to support direct
  communication without a sign-in service. Music and Video share GStreamer
  to reduce maintenance. Podcast search uses an optional, configurable index.
- **12 Dec 2026.** GTK and GLib replaced Avalonia and .NET in the shell.
  The X11 session retired. Xwayland still supports X11 clients. The earlier
  [development record](ROADMAP-ARCHIVE.md) documents the migration and its checks.
- **23 Dec 2026.** The owner dropped separate signatures on installer images as redundant beside
  signed tags, signed packages and checksums. A checksum can't reveal an image replaced on the
  release page. Reconsider as more people install the system, or if images are hosted elsewhere.
- **25 Dec 2026.** The head adopted an intranet of signed sites that computers copy and pass on. Its front page will be signed by the
  committee, and the head runs one always-on computer that keeps copies. One host for everything was simpler, but all pages would have depended
  on it. Pages served live from each computer would have gone whenever that computer was off. Anybody who installs the system can join the network,
  so it's for material that can be public. Reconsider if members-only sites are needed, which takes encryption to chosen readers.
  See [signed sites](browser/SITES.md) and the [roadmap](ROADMAP.md#later-work-and-dependencies). *Later that day the head decided that
  fetching sites over the network isn't needed. The hub comes with Crimson Online in place of a front page signed by the committee, and the
  always-on computer is dropped with the fetching it was for.*

## Layer scores

The committee's count covers the 16 layers below. **Ours** means project control
of the named implementation, **commons** means community-governed free software,
and **dependent** means single-company control. Weights range from 1 for a
component to 2 for a subsystem and 3 for a foundation. Document any change in
classification or weight with its reason.

| Layer | What fills it | Score | Weight |
|---|---|---|---|
| Kernel, graphics drivers | Linux, Mesa | commons | 3 |
| Compositor (Wayland) | redstar-comp, on wlroots | ours | 2 |
| Shell: desktop, taskbar, apps | Crimson Banner OS | ours | 3 |
| UI toolkit | GTK 4 (GNOME): the desktop, the login screen and every app of ours (since 12 Dec 2026, when the C# shell on Avalonia was removed) | commons | 3 |
| Runtime | GLib and the C library for native Vala applications, Python for optional Models' helper | commons | 3 |
| Web engine | Crimson Online on WebKitGTK | commons | 1 |
| Media | GStreamer (Video, Music, Voice Memos, Crimson Online's pages, Site Builder; libVLC gone since 5 Dec 2026) | commons | 1 |
| Tests | our own harnesses on GLib's test framework and meson's test runner, inside redstar-comp | commons | 1 |
| Build and release | check.sh, tools/release.sh, tools/iso.sh, meson | ours | 2 |
| Source hosting and CI | GitHub | dependent | 2 |
| Distribution base | Arch Linux (pacman) | commons | 3 |
| Packages and their repository | `packaging/arch`, `tools/repo.sh`, `tools/publish-os.sh`: our PKGBUILDs, signed with our own key, in our own pacman repository, which installed systems update from | ours | 2 |
| Installing more software | Software: our own catalogue, Arch, the AUR, Flatpak and AppImage in one app of our own, free software first | ours | 1 |
| Login screen | Crimson Banner's own login screen (crimson-login, Vala and GTK 4, in redstar-comp), on greetd | ours | 1 |
| Installer images | archiso and our native installer for whole disks and supported shared layouts, Calamares for advanced partitioning | commons | 1 |
| Communication | Messenger, our own, computer to computer on the Crimson Banner network (Yggdrasil, closed to our computers) | commons | 1 |

**Now: 15 of 16 (94%).** The count must remain at or above 75%.
**Weighted: 28 of 30 (93%).** Below 75% triggers a warning.

These figures describe selected layers. They exclude development assistants
and do not separately count firmware or the hosting of signed packages.
GitHub can interrupt publication even though the committee controls package
contents and signing. WebKit's upstream corporate influence also remains relevant.
An unrelated gain in points cannot resolve any of these risks. Use §4 to assess
whether the project can continue operating.

## Dependency register

The table groups related tools. The control column names upstream stewards or
service operators. Where funding or replacement effort is unspecified it remains
unverified. Record it as each entry is reviewed. References to the libre and
Mac images describe recipes awaiting further testing and publication.

| Dependency | Used for | Controlled by | Licence | Status and way out |
|---|---|---|---|---|
| Linux, Mesa, libdrm | the base system | community (Linux Foundation, freedesktop.org) | GPL-2.0, MIT | foundation; accepted |
| Arch Linux (its packages, pacman, makepkg, repo-add, devtools, archiso) | the distribution base: the system Crimson Banner installs on, its package manager and the tools that build and publish our packages | the Arch Linux team, a volunteer community with its own governance; an associated project of Software in the Public Interest (non-profit) since 2011 | GPL-2.0-or-later (pacman), GPL-3.0-or-later (archiso, devtools); each package under its own licence | **commons, chosen 20 Nov 2026** over Debian (too far behind for wlroots 0.20 and .NET 8), Guix System (needs Linux-libre; .NET isn't packaged) and the company-run bases (Fedora, Ubuntu, openSUSE). Our packages are plain PKGBUILDs (`packaging/arch`) in our own signed repository (`tools/repo.sh`), so they aren't held by Arch's servers. Way out: Parabola (FSF-endorsed) and every other pacman-based system read the same PKGBUILDs. **13 Dec 2026, the head's decision:** pacman stays; a package manager of our own (as Solus made eopkg) was considered and declined, as it adds upkeep, not self-reliance. Arch's packages are to reach installed systems through a tested snapshot of our own ([roadmap](ROADMAP.md)). |
| GnuPG | signing our packages and repository; Software checks our catalogue's signature with gpgv; the signed files between the apps (Planner's quotas to Council, Resources' period reports and capacity to Planner) | GNU project | GPL-3.0-or-later | accepted (commons) |
| archiso | building the installer ISOs (`tools/iso.sh`, `iso/profile`) | Arch Linux community | GPL-3.0-or-later | **commons** (22 Nov 2026). Our profile is a plain folder in the repository. Way out: any live-image builder (Parabola's is a fork of it) |
| Calamares, ckbcomp | the advanced installer on the ISOs since 14 Dec 2026 (creating, deleting or resizing partitions, other mount layouts and shared-disk encryption), with our own configuration and branding (`iso/calamares`); ckbcomp turns keyboard layouts into console keymaps for it | the Calamares community (on Codeberg); Debian's installer team (ckbcomp) | GPL-3.0-or-later; GPL-2.0-or-later | **commons** (22 Nov 2026), built by us from release tarballs (`iso/pkgs`), Calamares with one patch of ours for KPMcore 26.12's file system names (`kpmcore-names.patch`, 12 Dec 2026; to drop once Calamares fixes it). Neither is in Arch's repositories. Its GeoIP lookup, network check and log upload are off, so installing sends nothing anywhere. Way out: archinstall (Arch, GPL-3.0), or extend our native installer after preservation and recovery tests |
| Timeshift and rsync | optional system recovery on ext4, including from the live ISO; rsync also copies the live system to the disk in our installer (`installer/crimson-install-system`), and makes Backup's backups of the home folder (`utilities/src/backuprun.vala`: plain dated folders, unchanged files hard-linked) | Linux Mint and the rsync project | GPL-2.0-or-later and GPL-3.0-or-later | accepted (commons). The hook can be disabled and the rsync snapshots remain readable. |
| GRUB, gptfdisk, dosfstools, e2fsprogs, btrfs-progs, xfsprogs, efibootmgr, util-linux | `installer/crimson-install-system`: dividing the disk (sgdisk), making its file systems, and the boot menu (GRUB, for BIOS and UEFI). Calamares ran the same tools through KPMcore | GNU project (GRUB); Linux and freedesktop.org community maintainers (gptfdisk is one maintainer's, Rod Smith's) | GPL-3.0-or-later (GRUB, dosfstools), GPL-2.0 (the rest) | accepted (commons), 14 Dec 2026. All free software in Arch and in the FSF's free distributions (Parabola, Trisquel). Way out: sfdisk (util-linux) instead of sgdisk; systemd-boot or Limine instead of GRUB on UEFI |
| Python 3 | recovery settings, build and test scripts, the optional Models app's helper (its window is Vala since 17 Dec 2026, so PyGObject is no longer needed) | Python Software Foundation | PSF-2.0 | accepted (commons). The recovery helper can move to Vala with JSON-GLib. |
| pyalpm | Installed sizes for update space checks | Arch Linux community | GPL-3.0-or-later | accepted (commons). The helper can move to the native libalpm API. |
| Linux-libre | the kernel of the libre ISO | FSFLA (Free Software Foundation Latin America) | GPL-2.0-only | **commons** (22 Nov 2026), built by us from the FSFLA's signed release with Arch's patch and configuration (`iso/pkgs/linux-libre`), so all three ISOs run the same kernel version. Way out: Parabola's build |
| t2linux: linux-t2 and its patches, t2fanrd, apple-t2-audio-config, apple-bcm-firmware-fetcher; tiny-dfr (Asahi Linux) | the Mac ISO: keyboard, trackpad, audio, fans and Touch Bar on T2 Macs, and copying their Wi-Fi/Bluetooth firmware from macOS | the t2linux community; the Asahi Linux community | GPL-2.0, GPL-3.0, MIT | **commons** (22 Nov 2026), built by us from their recipes kept in `iso/pkgs`, with every git source pinned to a commit. Their own package repository is unsigned, so we don't use it. Way out: mainline Linux, as more of the T2 patches go upstream |
| Non-free firmware and drivers: linux-firmware, AMD and Intel microcode, sof-firmware, Broadcom wl | the Linux and Mac ISOs only: Wi-Fi, graphics, sound and CPU fixes on most hardware; wl for the Wi-Fi of older Macs | the hardware makers, packaged by Arch | proprietary (redistributable) | **an exception, by decision (22 Nov 2026).** The committee head chose it so the hardware works; it is the one place Crimson Banner ships non-free code. The libre ISO carries none of it (`tools/iso.sh` checks every build), and T2 Macs' Wi-Fi firmware is copied from the Mac's own macOS, never shipped. Way out: free firmware as it appears, and the deferred libre recipe |
| greetd (and agreety) | the login screen's base: it starts on the console, signs people in through PAM and starts their desktop; Crimson Banner's own login screen runs on it, and agreety is its text fallback | community project (kennylevinsen and contributors) | GPL-3.0-or-later | **commons** (21 Nov 2026), replacing SDDM (KDE community, GPL-2.0). Way out: any display manager; `crimson-greeter-setup disable` returns to the previous one |
| Flatpak | Software's Flatpak tab: installing, updating and running Flatpaks (its own `flatpak` command) | freedesktop.org community | LGPL-2.1-or-later | **commons, optional** (21 Nov 2026): nothing needs it to build, test or run; Software offers to install it. Way out: the AppImage tab and our own catalogue don't use it |
| Flathub | where most Flatpaks come from; Software reads its AppStream catalogue from disk, not a web API | the Flathub team, a GNOME Foundation program (non-profit) with KDE e.V. | the catalogue is CC0; each program has its own licence | **accepted, optional, marked** (21 Nov 2026): Flathub also carries non-free programs; Software lists free software first and marks the rest (committee head's decision, 3 Dec 2026; until then, free software only). Hosted, but nothing needs it to build, test or run. Way out: any other Flatpak remote, or our own |
| AppImageHub and AppImage | Software's AppImage tab: the community's list of AppImages (appimage.github.io), and each project's own GitHub release for the download | the AppImage community (AppImageHub is served from GitHub Pages) | MIT (AppImage's tools); each program has its own licence | **accepted, optional, filtered** (21 Nov 2026): not-free programs aren't listed; a download must match its release's checksum and be a real AppImage. Way out: adding an AppImage file you have, and our own catalogue |
| Project catalogue and apps repository | Software verifies the signed catalogue and uses the signed apps repository | Committee signs, GitHub hosts | GPL-3.0-or-later tooling, free applications | Project-controlled contents since 21 Nov 2026. Use `tools/publish-app.sh --local` and an alternate host via `CRIMSON_CATALOG_URL` and `CRIMSON_APPS_SERVER`. |
| System update repository | Signed pacman packages and database | Committee signs, GitHub hosts | GPL-3.0-or-later tooling | Project-controlled contents since 25 Nov 2026. See [Signing](SIGNING.md) for key history. `tools/publish-os.sh --local` builds from the current tree. `CRIMSON_OS_SERVER` selects another source. Independent release verification remains open (§4). |
| Public-domain book sources: Project Gutenberg (its catalogue file and PGLAF's mirror), Wikisource with WS Export, the Marxists Internet Archive | People's Archive (`apps/archive`) finding and downloading free books, only when a person searches or downloads | Project Gutenberg Literary Archive Foundation (non-profit); Wikimedia Foundation (non-profit); the Marxists Internet Archive (volunteers) | the books: public domain, CC BY-SA or as each source marks them | **commons, optional** (25 Nov 2026). Nothing needs them to build, test or read: the shelf and reading room work offline, and the tests read samples. Requests say who's asking, one book at a time, through each source's channel for programs: Gutenberg's catalogue file and mirror, as it asks (its website is for people, and refuses programs). Way out: any OPDS catalogue a person adds, or EPUB and text files they already have |
| Mapsforge's maps (version 5, from OpenStreetMap), from the Hochschule Esslingen mirror or download.mapsforge.org | Atlas (`apps/atlas`): the maps, one country or region at a time, downloaded only when a person asks | the Mapsforge project (community); OpenStreetMap's data by its contributors, published by the OpenStreetMap Foundation (non-profit); the mirror is a university's (Hochschule Esslingen) | the maps: ODbL 1.0 (data). Mapsforge's own code is LGPL-3.0, but Atlas uses none of it: it reads the file format with its own reader (`apps/atlas/src/mapsforge.vala`, GPL-3.0-or-later) | **commons, optional** (25 Nov 2026). Nothing needs it to build, test or use Atlas: the tests and the first run use an example island Atlas writes itself (`SampleMap`), and a downloaded map works offline. Requests name Atlas, one download at a time, resumed rather than restarted, from the mirror the project asks programs to use. The GNU licence list calls the ODbL "a free and copyleft license meant for data" and says "there is no reason to avoid using data released this way" (it advises against using it for software, which Atlas doesn't). Way out: any Mapsforge file a person makes from OpenStreetMap themselves (its writer, osmosis), or another OSM-derived format with a reader of our own |
| GitHub CLI (`gh`) | GitHub Releases uploads and querying CI evidence for stable publication | GitHub (Microsoft) | MIT | **accepted, tool for a kept service**: it only talks to GitHub, which is kept by decision. Way out: alternative hosting plus independent evidence under §4 |
| librsvg (`rsvg-convert`), Pillow, NumPy | `branding/render.py` and `branding/icon-theme.py`: drawing the mark, icon, wallpapers, boot pictures and the icon theme from their SVG sources (only when a source changes; the pictures are committed, so building needs none of them). At run time, `rsvg-convert` (installed with GTK) also draws programs' SVG-only icons for the Start menu and the icon theme's tiles; without it those programs show their initial. `crimson-theme icons` links librsvg to draw the icon theme in a person's accent (`crimson-gtk/THEME-PACKS.md`) | GNOME (librsvg), the Python Imaging Library's community (Pillow), NumFOCUS (NumPy) | LGPL-2.1-or-later, MIT-CMU (HPND), BSD-3-Clause | **commons**: community projects. Way out: the sources are plain SVG, which Inkscape or any SVG renderer draws |
| wlroots, Wayland, wayland-protocols, xkbcommon, pixman | redstar-comp | community (freedesktop.org) | MIT | accepted; the compositor is our own. The layer-shell protocol's description (`compositor/protocols/`) is a copy from wlroots' wlr-protocols, under the same licence |
| Xwayland, xcb, xhost, cairo, Pango, fontconfig | X11 apps (xhost on the live ISO only, letting the advanced installer, Calamares, as root, onto the live user's Xwayland), title bars (fontconfig picks their face); Atlas's map tiles (cairo, on worker threads, since 2 Dec 2026, in place of SkiaSharp) and the names on them (Pango); Weather's pictures of the sky (cairo) | community (freedesktop.org) | MIT, LGPL/MPL | accepted; Xwayland only while X11 apps exist |
| tzdata's zone.tab | night light's sunset and sunrise, worked out from the time zone's place in zone.tab (night light's colour itself is redstar-comp's, through wlroots' gamma ramps; libX11 and libXrandr went with the X11 session on 12 Dec 2026) | IANA (non-profit), kept by volunteers | public domain | accepted (commons); the sun is computed on the computer, with no location service |
| Natural Earth's land, 1:50 million, by way of the world-atlas package 2.0.2 | the installer's map of time zones (since 24 Dec 2026): 55 rows of dots in `installer/data/land.txt`, made once by `tools/land-dots.py` | volunteers and the North American Cartographic Information Society, in the open; world-atlas is by Mike Bostock | public domain; world-atlas ISC, and none of it is shipped | accepted (commons). Nothing is fetched to build, test or run. It has no borders and no names. Way out: the file is ours to redraw, and the menu under the map does all the map does |
| D-Bus (the session bus) | the shell's own service (`org.redstaros.Shell`), system tray, notifications, portals | community (freedesktop.org) | GPL-2.0/AFL | accepted; we talk to it through GLib's GDBus, no other D-Bus library |
| WebKitGTK | Crimson Online's web engine (since 20 Nov 2026; it replaced Chromium via Electron, removed the same day with npm); the websites in Theater Mode (`apps/theater`, since 22 Dec 2026), with Crimson Online's ad blocker; the page being written in Site Builder (`apps/sitebuilder`, since 26 Dec 2026), which loads nothing from a network | WebKit project (upstream led largely by Apple); the GTK port and its releases by Igalia (a worker-owned cooperative) and the GNOME community | LGPL-2.1, BSD | **commons.** Free software under licences on GNU's free-licence list; LGPL keeps it open. If upstream ever turns against the port, the port's maintainers and its users are the way out. |
| addons.mozilla.org | Crimson Online's extension store (since 23 Dec 2026, `browser/src/ext-shop.vala`): the file of an extension, only when a person adds it | Mozilla Corporation, owned by the Mozilla Foundation (non-profit), and paid mostly by search engines for their place in Firefox; each extension by whoever made it | the site's software (addons-server) is BSD-3-Clause; each extension has its own licence, stated by its maker and not checked by us | **accepted by the owner, 23 Dec 2026.** The list is ours and part of the browser. Each entry names one tried version by its SHA-256, so the site can't change what is installed. It learns the computer's address and which file was asked for. Nothing needs it to build, test or browse. **FSF check:** the distribution guidelines say not to steer people to non-free programs, and 13 of the 43 listed for everyone are non-free, and 2 of the 12 more in developer mode. This diverges in the same way as Software's list: free ones come first, the rest are marked, and a switch hides them. No terms were found that allow or forbid other programs fetching files from the site. The owner decided on 23 Dec 2026 to go ahead on that footing, without asking Mozilla first. Look again if the site's terms change. No layer or score changes. Way out: hosting the free ones ourselves (their licences allow it), or taking the store out, which leaves developer mode as it is |
| uBlock Origin, with its lists (uAssets) | Cordon, the blocker that comes with Crimson Online and is off until a person adds it (since 23 Dec 2026, `browser/blocker/`): its engine and lists unchanged, under our name and icon | Raymond Hill and volunteers, in the open; its author takes no donations and points to those who keep the lists. The lists are by volunteers too (EasyList, URLhaus, Mozilla's Public Suffix List) | GPL-3.0-or-later; uAssets GPL-3.0; EasyList GPL-3.0-or-later or CC BY-SA 3.0-or-later; CC0 and MIT; MPL-2.0 | **chosen by the owner, 23 Dec 2026** (a small fork, engine unchanged). Copyleft, community-made and complete in the package, built with Bash and Python only. The release and each list are fixed by SHA-256 when the package is built. Once added it fetches newer lists by itself, from uBlock Origin's and the list makers' addresses and jsDelivr, which see the computer's address; a switch in its settings stops that. **FSF check:** all of the package is free software. Peter Lowe's list isn't in it, as his site's licence forbids passing his work on for money; Cordon fetches it, as the built-in blocker does. No layer or score changes: it's part of the browser. Its code hasn't been reviewed by us. Way out: the built-in blocker, which stays, or carrying on from the copy we build |
| libfido2 (with libcbor, OpenSSL and libudev under it) | Crimson Online: talking to security keys on USB, for sites that sign people in with one (since 22 Dec 2026, `browser/src/seckey.c`). The tests' pretend key uses libcbor and OpenSSL directly, and since 23 Dec 2026 so does the browser, with OpenSSL, to sign with passkeys kept on the computer, shelves and, since 25 Dec 2026, [signed sites](browser/SITES.md) (`browser/src/softkey.c`) | Yubico, a company that makes such keys, develops libfido2 in the open; libcbor is one maintainer's (Pavel Kalvoda); OpenSSL's project and foundation | BSD-2-Clause; MIT; Apache-2.0 | **proposed with security keys for the committee head's review, 22 Dec 2026.** One company leads it, but the protocol is an open standard of the FIDO Alliance (an industry association), any maker's key works, and Arch packages it, so it isn't bundled. Its funding is unverified beyond Yubico's own work on it. The GNU licence list counts the FreeBSD licence as free and GPL-compatible, though it prefers copyleft; whether a copyleft library does this job is still to be checked. Nothing is sent to Yubico or anyone but the site and the key. No layer or score changes: it's part of the browser. Way out: the protocol is small enough to write ourselves over the kernel's hidraw (the pretend key in `browser/test/fake-key.c` already speaks the other half), or a fork |
| libsecret and GNOME Keyring | Crimson Online: saved passwords (since 23 Dec 2026, `browser/src/password-model.vala`), kept encrypted in the desktop's keyring. The login screen opens it with the sign-in password, through GNOME Keyring's PAM module (`crimson-greeter-setup`). The browser needs libsecret to build and run; the keyring itself is optional and on the ISOs | the GNOME project (GNOME Foundation, a non-profit) | libsecret LGPL-2.1-or-later; GNOME Keyring GPL-2.0-or-later and LGPL-2.1-or-later | **commons, chosen by the owner, 23 Dec 2026**, over a file with a main password of its own and over leaving it to extensions. Copyleft, and Arch packages both, so neither is bundled. The GNU licence list counts the LGPL and the GPL as free. Who pays for the maintainers' work wasn't checked. Everything stays on the computer. While the keyring is open, any program the person runs can ask it for passwords, which `browser/PASSWORDS.md` says. No layer or score changes: it's part of the browser. Way out: libsecret speaks the freedesktop.org Secret Service, an open specification that KeePassXC and KWallet answer too, or a file of our own |
| yt-dlp (with yt-dlp-ejs and Deno under it), FFmpeg | Crimson Online: fetching the video of a page kept in the Library, when only the site's own player can put it together (since 25 Dec 2026, `browser/src/films.vala`). Run as a program, only when a person keeps such a page. It's given the page's address and no cookies | yt-dlp: a small group of volunteer maintainers, some taking donations one by one, no project fund found; Deno: Deno Land Inc., a company; FFmpeg: its community | yt-dlp Unlicense; Deno MIT; FFmpeg LGPL-2.1-or-later and GPL-2.0-or-later | **accepted by the owner, 25 Dec 2026**, as a package Crimson Online always brings (Deno, 110 MB installed, comes with it). Building and testing don't need it, and without it the page is still kept, without that video. The Unlicense is on GNU's list of free licences, though it isn't copyleft. YouTube often changes and yt-dlp has to follow, and YouTube's terms don't allow downloading without its leave. Way out: take out the one call, or point it at another program that takes a page's address |
| GTK 4 (with gdk-pixbuf), json-glib, libsoup | Crimson Online's window, data file, filter-list downloads; the shell's utilities and games (`utilities/`: Calculator to Gems, gdk-pixbuf reading and turning Image Viewer's pictures, libsoup Wallpapers' online search); People's Archive, Atlas, News, Weather and Theater Mode (`apps/archive`, `apps/atlas`, `apps/news`, `apps/weather`, `apps/theater`), their searches, downloads, feeds and forecasts too; Software (`software/`), its catalogues, downloads and pictures; the login screen (crimson-login, `greeter/`), Council, Planner and Resources (`apps/council`, `apps/planner`, `apps/resources`), without libsoup | GNOME Foundation (non-profit) | LGPL-2.1 | accepted (commons) |
| VTE (vte4, `vte-2.91-gtk4`) | Terminal (`utilities/`, crimson-terminal, since 4 Dec 2026): the terminal itself, in place of the shell's own emulator (TermEmulator.cs, Pty.cs) | the GNOME project (GNOME Foundation, a non-profit), the widget GNOME Terminal and Console use | LGPL-3.0-or-later (some files GPL-3.0-or-later) | accepted (commons), 4 Dec 2026. The FSF lists the LGPL and GPL as free licences, compatible with ours; VTE is GNU-style free software maintained by GNOME. It costs a dependency that our own emulator didn't, and gives what that one lacked (wide and combining characters, the full mouse and keyboard protocols, scrollback search, hyperlinks). Way out: any other GTK 4 terminal widget, or our emulator from the history |
| Vala | the language of crimson-login, the login screen (`greeter/`), of Council, Planner, Resources, People's Archive, Atlas, News, Weather and Theater Mode (`apps/council`, `apps/planner`, `apps/resources`, `apps/archive`, `apps/atlas`, `apps/news`, `apps/weather`, `apps/theater`), of the desktop (`shell/`), the utilities and Software, and of Crimson Online's window (`browser/`, since 22 Dec 2026; its blocker, data file and address rules stay in C) | the GNOME project (the GNOME Foundation, non-profit) | LGPL-2.1-or-later (the compiler) | **commons, chosen 27 Nov 2026** by the head of the committee over plain C (the most code), C# on Gir.Core (keeps .NET) and Qt (led by one company, the Qt Company). Only needed to build: Vala compiles to C that uses GLib, so nothing of Vala itself is installed or run. The GNU licence list counts the LGPL-2.1 as free and GPL-compatible (the Free Software Directory's page couldn't be reached on 27 Nov 2026 to check its entry). Way out: the C it writes, or plain C and GTK 4, as Crimson Online was until 22 Dec 2026 |
| libxml2, libarchive | Writer (crimson-writer, since 5 Dec 2026): reading and writing OpenDocument (.odt) and Word (.docx) documents, zips of XML, and reading web pages; Music's podcast feeds and lists (libxml2); News's feeds, the pages that name them, its OPML lists and its articles' HTML, read as text (libxml2, since 17 Dec 2026); People's Archive: reading EPUB books (XHTML and the book's package, inside a zip) and OPDS catalogues, and writing its sample books (since 2 Dec 2026, when it moved to Vala; .NET's own XML and zip classes before); libxml2 alone in Software, reading Flathub's AppStream list (since 3 Dec 2026); libarchive's `bsdtar` in Files, packing and unpacking archives of every kind (since 4 Dec 2026, in place of .NET's zip classes and the tar, 7z and unrar programs) | libxml2: the GNOME project (volunteer maintainers); libarchive: its community of maintainers | MIT; BSD-2-Clause | accepted (commons); system packages on every distribution, not bundled. The FSF's view: the GNU licence list counts both licences (Expat, FreeBSD) as free and GPL-compatible; it prefers copyleft, and our own rule asks for it too, but neither job has a copyleft library of the same reach (GLib's GMarkup can't read HTML's named characters or real-world EPUBs). Way out: a small zip reader of our own over GLib's zlib converter, and GMarkup with the entities replaced first |
| GVfs (gvfs, gvfs-smb and the other backends) | Files' network folders (Connect to server: Samba and Windows shares, SSH, FTP, WebDAV), through GIO; also how GIO sees drives and phones (since 4 Dec 2026; the shell's File Manager used its `gio` command before) | the GNOME project (GNOME Foundation, a non-profit) | LGPL-2.0-or-later | **commons, optional**: nothing needs it to build or test; without it, Files shows local folders and drives only. The FSF lists the LGPL as a free licence compatible with ours. Way out: sshfs and the kernel's CIFS for the common cases |
| rclone | Files' cloud drives: each remote set up with `rclone config` is mounted in ~/Cloud when opened (as the shell's File Manager did) | the rclone community (Nick Craig-Wood and contributors) | MIT | **commons, optional**: only used when installed and set up; nothing needs it. The FSF's GNU licence list counts the Expat licence as free and GPL-compatible, though it prefers copyleft; no copyleft tool reaches as many services. Way out: GVfs's WebDAV for Nextcloud and the like |
| Modern Minimal UI (cadecomposer's sound theme, github.com/cadecomposer/modern-minimal-ui-sounds, v1.2) | the system sounds' default theme (since 2 Dec 2026; `packaging/sounds/modern-minimal-ui`) | an independent sound designer | CC BY-SA 4.0 | **commons.** Shipped as it comes, with its licence and credit (Settings → Sound names it). The FSF lists CC BY-SA 4.0 as a free licence for works of art and entertainment, though not for software, and as one-way compatible with the GPLv3; it's copyleft, as we prefer. The sounds were made in REAPER (proprietary) with the Vital synthesiser; we ship only the sounds, not the REAPER project, so nothing proprietary is needed to use them. Way out: our own chimes (`tools/make-sounds.py`), the other built-in theme |
| GStreamer, FFmpeg (gst-libav) | Video (crimson-video, 5 Dec 2026: playbin, in place of libVLC), Music (crimson-music, 5 Dec 2026: playbin, the discoverer for songs' tags, `cdda://` for audio CDs through cdparanoia), sound and video in Crimson Online's pages, Voice Memos, Theater Mode (`apps/theater`, 22 Dec 2026, through Video's player), sound and video added in Site Builder (`apps/sitebuilder`, since 26 Dec 2026) | community (freedesktop.org; FFmpeg project) | LGPL-2.1 | accepted (commons); system packages, not bundled |
| libdvdnav and libdvdread, and a52dec, through GStreamer (gst-plugins-bad and -ugly) | DVDs in Video and Theater Mode (since 23 Dec 2026): the discs' menus and chapters, and their Dolby Digital sound | the VideoLAN project (VideoLAN, a non-profit); a52dec's own volunteers | GPL-2.0-or-later | **accepted (commons)**; system packages, not bundled. Funding unverified. Way out: without them only DVDs stop playing. libdvdcss (VideoLAN, GPL-2.0-or-later), which copy-protected DVDs need, is included by the head's decision of 23 Dec 2026, so that DVDs people own play. The alternative was leaving it for each person to install, since some countries, including the United States, restrict such software. Reconsider if that puts the project or those who distribute it at risk; without it only copy-protected DVDs stop playing |
| libspelling, Enchant, Hunspell and its dictionaries | Writer's spelling as you type (since 5 Dec 2026): libspelling asks Enchant, which asks Hunspell, with the dictionaries of the languages installed | libspelling: the GNOME project (GNOME Foundation, a non-profit); Enchant: AbiWord's community; Hunspell: its community (László Németh and contributors), the dictionary used by LibreOffice and Firefox | libspelling LGPL-2.1-or-later; Enchant LGPL-2.1-or-later; Hunspell MPL-1.1/GPL-2.0/LGPL-2.1 (tri-licensed); dictionaries mostly LGPL, MPL or BSD | **commons**, 5 Dec 2026. The FSF's GNU licence list counts the LGPL, the GPL and MPL as free (MPL 1.1 as GPL-incompatible alone, which the tri-licence answers); the dictionaries are free word lists. Nothing is sent anywhere: the words are checked on the computer. Way out: Enchant takes other spellers (Nuspell, Aspell), and without any Writer still works, unchecked |
| OpenDocument (ODF, ISO/IEC 26300) and Office Open XML (Word's .docx, ISO/IEC 29500) | the formats Writer exchanges documents in (since 5 Dec 2026): OpenDocument first after Writer's own (.cbdoc, ours), Word's to work with people who use it; written and read by our own code (`writerformats.vala`), no library of a company's | ODF: OASIS (a non-profit consortium), as an ISO standard; OOXML: Ecma and ISO, from Microsoft's format | open standards, free to implement | **commons (ODF); dependent only for exchange (OOXML).** The FSF urges OpenDocument over Word's formats ("We can put an end to Word attachments"); Writer follows: ODF is offered first after its own, Word only for people who need it. Writer's own .cbdoc (JSON) is ours and open; nothing needs a .docx to work |
| gpodder.net (its podcast index) | Music's podcast search: what a person types is sent to the index, which answers with podcasts' names and feed addresses (since 5 Dec 2026). Feeds themselves are read straight from each podcast's own site | the gPodder community (volunteers; mygpo, the server, is free software and anyone can run one) | AGPL-3.0 (mygpo) | **commons, optional**, 5 Dec 2026. The FSF's GNU licence list counts the AGPL-3.0 as free and copyleft, compatible with our GPLv3. Only asked when someone searches; no account and nothing about listening is sent. The server is a setting (any server with gpodder.net's API, such as an organisation's own mygpo), and searching can be turned off, leaving podcasts added by their feed's address or from an OPML list. Podcast Index (needs an account key) and Apple's directory (a company's) were passed over. Way out: the feed address, always there |
| RSS 2.0, RSS 1.0, Atom (RFC 4287) and OPML; the feeds a person follows | News (`apps/news`, 17 Dec 2026): the feeds sites publish for reading apps, only those the person adds (none come preset), and OPML to move the list to and from other readers | Atom: the IETF (non-profit standards body); RSS 2.0: its specification, published by Harvard's Berkman Klein Center; RSS 1.0: the RSS-DEV Working Group (volunteers); OPML: Dave Winer's specification; each feed: its own site | open specifications, free to implement; each article under its site's terms | **commons, optional.** Read by our own code (`apps/news/src/feed.vala`) with libxml2; nothing needs a feed to build, test or run (the tests use made-up feeds and a stand-in server). No service stands between the person and each site: no account, no index, no cookies; pictures and pages aren't loaded, so reading isn't reported to the sites. Who funds the specifications' upkeep is unknown. Way out: the OPML list, which every feed reader imports |
| Open-Meteo (its forecast API and place search, the search answering from GeoNames) | Weather (`apps/weather`, since 17 Dec 2026): the forecast for the place on screen, asked with its coordinates rounded to about a kilometre, and places a person searches for by name; only while Weather is open | OpenMeteo GmbH, a company in Switzerland, whose paid plans for commercial use fund the free service; the forecasts are the open models of national weather services (NOAA, DWD, Météo-France, ECMWF, MET Norway and others); the place names are GeoNames' | the server AGPL-3.0-or-later; the forecasts CC BY 4.0; the place search's data CC BY-NC 4.0 by its repository's README (GeoNames' own dumps are CC BY 4.0) | **dependent for the hosted service, optional**, 17 Dec 2026, proposed with Weather for the committee head's review. Free for non-commercial use without an account or key, and credited wherever a forecast is shown. Nothing needs it to build, test or open Weather: the tests and pictures use a stand-in server and a made-up week, and each place's last forecast is kept for use offline. The GNU licence list counts the AGPL-3.0 as free and copyleft and CC BY 4.0 as free; CC BY-NC isn't free, which would matter for passing the search's answers on, which Weather doesn't (it keeps the chosen place's name and coordinates). MET Norway's Locationforecast (a public institute's, CC BY 4.0) was considered and passed over: it has no place search, and the usual one, OSMF's Nominatim, asks distributed apps to be switchable off remotely without an update. Way out: both servers are settings, and Open-Meteo's server (open-meteo and geocoding-api) is free software an organisation can run from the weather services' own data; a place can be given by its coordinates with no search at all. It doesn't change a scored layer |
| The National Weather Service's alerts (its API, api.weather.gov) | Weather (`apps/weather`, since 21 Dec 2026): the official warnings, watches and advisories in force for the place on screen, asked with its coordinates rounded to about a kilometre, only while Weather is open; Voice Assistant reads the ones Weather kept | the National Weather Service, part of NOAA, a public agency of the United States funded by taxes through Congress | the alerts are in the public domain and free for any lawful purpose, provided they aren't altered and passed off as official, or used to imply endorsement | **dependent for the hosted service, optional**, 21 Dec 2026. The committee head asked for alerts in Weather; the choice of service is proposed for their review. No account or key. Warnings can only come from the body that issues them, so there is no server of our own to run in its place. The service learns the computer's address and the rounded place, which a setting turns off; places far from the area it looks after are never sent. Nothing needs it to build, test or open Weather: the tests use a stand-in server and made-up alerts. Alerts elsewhere were left out for now: MeteoAlarm (EUMETNET's, for Europe) publishes by country and region rather than by coordinates, and its terms haven't been reviewed. Way out: the switch in Settings; the assistant's own reading of the saved forecast works without it; the alerts follow the Common Alerting Protocol (OASIS), an open standard other services publish in. It doesn't change a scored layer |
| Noto Sans ExtraCondensed Bold | the marquee's letters in Theater Mode (`apps/theater/data/fonts`, since 22 Dec 2026), bundled because Arch's `noto-fonts` has only the normal widths and `noto-fonts-extra` is hundreds of megabytes | the Noto project, begun and funded by Google, developed in the open | SIL OFL 1.1 | **commons**, 22 Dec 2026, proposed with Theater Mode for the committee head's review. One file, shipped unchanged with its licence; the GNU licence list counts the OFL as a free licence for fonts. No layer or score changes. Way out: the system's Noto Sans, which the marquee falls back to |
| The sites Theater Mode suggests (`apps/theater/data/sites.json`) | Theater Mode's wall and directory (`apps/theater`, since 22 Dec 2026): seven sites are on the wall to begin with and seventeen are in the directory, each with who runs it. None is contacted until the person opens it | each site's own: non-profits, public broadcasters, cooperatives and volunteers for the most part (the Internet Archive, Means TV, Framasoft's PeerTube search, the Wikimedia Foundation, ARTE, NASA), and two companies' (YouTube, Google; the Free Music Archive, Tribe of Noise), which aren't on the wall to begin with; how each is funded is on its own pages and wasn't reviewed | each site's terms | **commons, optional**, 22 Dec 2026, proposed with Theater Mode for the committee head's review. They are addresses, not dependencies: nothing needs them to build, test or run, every one can be taken off the wall, and any other address can go on it. No layer or score changes. Way out: edit the file, or start with an empty wall |
| CDPlayer's design (Kizarov3, github.com/Kizarov3/CDPlayer) | the look of Music (formerly CD Player) and Video: palette, pills, transport keys, deck display, disc and shelf (`utilities/src/music.vala`, `musicparts.vala`; in C# until 5 Dec 2026) | an independent developer | MIT (Expat) | **ours, after theirs** (22 Nov 2026): rebuilt in C# for the shell, then in Vala and GTK 4 (5 Dec 2026), so nothing of the Electron app is shipped or run. Its streaming services (Spotify, YouTube Music, SoundCloud) are left out, so there are no accounts and no hosted services. GNU lists the Expat licence as free and GPL-compatible, and our version is GPL-3.0-or-later with CDPlayer's notice kept (`utilities/NOTICE-music`). The FSF would prefer copyleft, but the rule is about what we depend on, and nothing here runs their code. Way out: none needed. |
| systemd (logind, timedated, localed), polkit, Linux-PAM, libxcrypt | sleep, time zone, language, administrator prompts, the lock screen's password check, password hashing, and (optional, polkit) checking who's there before Crimson Online uses a passkey | community (systemd project, freedesktop.org, Linux-PAM and libxcrypt maintainers) | LGPL-2.1+, BSD/GPL | accepted (commons); the system's own services, reached through their command-line tools or our D-Bus client; the password prompt (crimson-polkit-agent) links polkit's own agent library, libpolkit-agent-1 (LGPL-2.0+, GPL-compatible on the GNU licence list), so polkit's helper checks the password, not our code. Without them the matching setting says so. |
| UDisks2, AccountsService, PackageKit, power-profiles-daemon | drives and Disks, Backup's drive (formatting with LUKS2 when the person asks, unlocking), Users, system updates, power mode | community (freedesktop.org) | GPL-2.0+/LGPL, GPL-3.0+ (AccountsService, power-profiles-daemon) | accepted (commons); spoken over the system bus with our own client through GLib’s GDBus; each is optional and the page says what to install. On Arch, system updates and Software's pacman installs go to pacman directly instead of PackageKit (22 Nov 2026), whose pacman backend parses pacman.conf with its own, older parser. |
| NetworkManager (`nmcli`), BlueZ (`bluetoothctl`), CUPS (`lpstat`, `lp`, `cancel`, `lpoptions`); optionally nm-connection-editor, system-config-printer | Settings' Wi-Fi, saved connections and VPNs (WireGuard is NetworkManager's own, on the kernel's module; the taskbar shows a connected VPN), Bluetooth and Printers, and the print prompt (`crimson-gtk/print.vala`) (in the shell's C# Settings until 9 Dec 2026, in the GTK Settings since; screens are redstar-comp's, and xrandr went with the X11 session) | NetworkManager: freedesktop.org (largely Red Hat's staff); BlueZ: its community under the Linux Foundation (largely Intel's staff); CUPS: OpenPrinting (a Linux Foundation workgroup) | GPL-2.0+/LGPL-2.1+, GPL-2.0+, Apache-2.0 | accepted (commons). The system's own services, reached through their command-line tools; each is optional and the page says what to install. Way out: connman/iwd, other BlueZ front ends, and printing without CUPS are all possible, page by page. A Wi-Fi or VPN password is given to NetworkManager in a file only the user can read, or over its D-Bus interface when a VPN's is to be remembered, never on a command line. The FSF's directory lists all three as free. |
| OpenVPN and NetworkManager's OpenVPN plugin (networkmanager-openvpn) | OpenVPN connections in Settings → VPN (on the ISOs since 23 Dec 2026, optional before). Nothing connects until the person adds a VPN's file and asks | the plugin: the NetworkManager project; OpenVPN: its community's project, led and largely staffed by OpenVPN Inc., a company that sells VPN services | GPL-2.0-or-later (plugin), GPL-2.0-only (OpenVPN) | **commons, optional**, 23 Dec 2026, proposed with the VPN page for the committee head's review. Both run as programs of their own that NetworkManager starts, so no code of ours is linked with GPL-2.0-only code. Many workplaces and organisations offer only OpenVPN, which is why the ISOs carry it. No layer or score changes. Way out: WireGuard, in the kernel, needs neither; without the plugin, Settings says what to install |
| pacman-contrib (`checkupdates`) | the list of system updates on Arch, from a copy of pacman's database (no root, the system's own lists untouched) | Arch Linux community | GPL-2.0-or-later | accepted (commons). Way out: `pacman -Qu` after a sync, which Software falls back to |
| The AUR (Arch User Repository) | Software's AUR page and search: build scripts (PKGBUILDs) Arch's users share, searched through its web interface (`rpc/v5`) and fetched from its git web view to be read before anything is built | the Arch Linux team (volunteers; Arch is an associated project of Software in the Public Interest, a non-profit); each script by whoever published it, unreviewed | the AUR's web software (aurweb): GPL-2.0-or-later; each package under its own licence | accepted (commons), **community-built, not reviewed** (3 Dec 2026, the committee head's choice). Free software comes first and the rest is marked (Arch's licence names read as SPDX, `software/src/arch.vala`); every build script is shown before it's built; nothing is built without a person agreeing to it, and AUR updates are never part of "Update everything". Way out: the page can go without touching the rest of Software; the same scripts are a `git clone` and a `makepkg` away |
| yay | building and installing the AUR's packages, and listing their updates (`yay -Qua`) | its community of volunteers on GitHub (started by Jguer); no company | GPL-3.0-or-later | accepted (commons), 3 Dec 2026, chosen by the committee head. Not in Arch's repositories: Software installs it from a repository that has it (CachyOS's does), else builds it here from the AUR's own script (shown first), with Go fetching its modules straight from their projects (`GOPROXY=direct`, not Google's module proxy) and checked against yay's own go.sum. Asked through pkexec (`--sudo`), so no terminal is needed. Way out: paru (GPL-3.0) takes the same commands; or `makepkg` and `pacman -U` by hand |
| archlinux-appstream-data | Software's view of Arch's desktop programs: names, icons, screenshots, categories and AppStream ids (so the same program from Arch and Flathub is one), read from `/usr/share/swcatalog` | the Arch Linux team (volunteers; Arch is an associated project of Software in the Public Interest, a non-profit), generated from the repositories' own metainfo files | the data: each program's metadata licence (mostly CC0 and other free ones), as packaged by Arch | accepted (commons), 3 Dec 2026, for Software's redesign. The FSF has no advice on it: it is data, not a program. It describes everything in Arch's repositories, non-free ones included, which Software marks as it does anywhere. Way out: without it, Arch's programs show by package name with their initials, and only Flathub's matching programs carry pictures |
| Yggdrasil (yggdrasil-go) | the Crimson Banner network that Messenger runs on (4 Dec 2026, in place of Matrix): an encrypted IPv6 mesh, closed to our computers by its group password (`packaging/network`), so there's no server, account or operator | the Yggdrasil Network project (community, volunteers) | LGPL-3.0-only | accepted (commons). GNU lists the LGPL-3.0 as free and GPL-compatible; Yggdrasil isn't in the Free Software Directory, but GNU Guix and Trisquel (FSF-endorsed distributions) ship it. It runs as its own program, so Messenger's protocol and messages are ours; way out: the protocol is plain TCP between addresses, so another mesh (cjdns, a VPN of our own) could carry it. Across the public internet it goes through public Yggdrasil peers run by volunteers (4 Dec 2026: a few, picked near each computer at each start from `packaging/network/peers`); they only pass traffic on, as the group password keeps them out of our sessions and every message is sealed. Way out of them: the committee's own peers, or members' computers with a public address (`/etc/crimson-banner/network-listen`); `/etc/crimson-banner/network-local-only` keeps a computer to its local network. |
| GNU Nettle | Messenger's keys, signatures and sealing (X25519, Ed25519, ChaCha20-Poly1305) | GNU project | LGPL-3.0-or-later / GPL-2.0-or-later | accepted (commons). A GNU package, already beneath GnuTLS on every system; no cryptography of our own, only its use (`utilities/src/messengermodel.vala`). |
| Orca | screen reader | GNOME project | LGPL-2.1+ | accepted (commons); optional, started when the user switches it on |
| Squeekboard | the on-screen keyboard, chosen by the committee head on 11 Dec 2026 in place of Onboard (X11 only, gone with the X11 session) | the Phosh project (community, in GNOME's World group; started by Purism for the Librem 5) | GPL-3.0-or-later | accepted (commons); optional, started when the user asks for it (Super+Ctrl+O, Settings → Accessibility). **FSF check:** GPL-3.0-or-later is on GNU's list of free licences; Squeekboard was made for PureOS, an FSF-endorsed distribution, which ships it (the Free Software Directory couldn't be checked from the sandbox). It talks to redstar-comp only through open protocols (layer-shell, input-method v2, text-input v3, virtual-keyboard), so the way out is any keyboard that speaks them: wvkbd (GPL-3.0) was the other candidate. |
| grim, wf-recorder, wl-clipboard | Screenshot, Screen Recorder, copying pictures (optional programs, run when installed) | community projects (independent maintainers) | MIT | accepted (commons); Crimson Banner says what to install when they're missing. FFmpeg (above) takes Camera's pictures and videos, GStreamer (above) records Voice Memos. scrot, maim, ImageMagick and xclip, the X11 session's, went with it on 12 Dec 2026. |
| GitHub and GitHub Actions | Source hosting, CI, stable release evidence and delivery | Microsoft | Proprietary services | **Dependent** (19 Nov 2026). The original decision cited hosting eligibility and the work of maintaining Forgejo. Evaluate an independent mirror, runners and equivalent release evidence together. |
| AI-assisted development | Drafting and review | Anthropic and OpenAI (Codex) | Proprietary hosted services | **Dependent** when used. Keep builds and operation independent. Verify maintenance without assistance or with locally operated alternatives (§8). |
| Meson and Ninja | Configure and build native programs and run tests | Meson and Ninja maintainers | Apache-2.0 | Preserve local packages. Replacing Meson requires porting build definitions and tests across projects. |
| whisper.cpp and optional speech weights | English transcription for Models’ push-to-talk Assistant via FFmpeg and whisper-cli | ggml-org maintainers and contributors, based on OpenAI’s Whisper work. No separate project funding verified | MIT for whisper.cpp, review each user-supplied model’s licence | optional local program from the distribution, no weights bundled or hosted inference. A different offline transcriber can consume the same WAV stream. Typing remains available. No change to the scored layers |
| Kokoro 1.0, kokoro-onnx and ONNX Runtime | Optional Echo, Michael and Heart speech synthesis in Models. Audio plays through the desktop's existing libpulse utility paplay | Kokoro by hexgrad, bindings by thewh1teagle and contributors, ONNX Runtime led and funded by Microsoft. Other funding unknown | weights Apache-2.0, bindings and runtime MIT, phonemizer GPL-3.0-or-later | explicit per-user install from PyPI and GitHub with verified model files. Optional vendor reliance for the inference runtime. No service required for use. The pipe interface permits another synthesiser and eSpeak NG remains available. No change to scored layers |
| eSpeak NG | Fallback spoken replies in Models, already shipped for accessibility | eSpeak NG community maintainers, no dedicated funding verified | GPL-3.0-or-later | optional distribution program using standard input. Another offline synthesiser can read the same text. Removing it leaves text answers available. No change to the scored layers |
| llama.cpp | Optional offline inference through llama-server on a private socket, on the processor or, since 22 Dec 2026 with Arch's optional `ggml-vulkan` package, a graphics card. That package is ggml-org's own Vulkan backend, under the same licence. It uses the card's Vulkan driver: Mesa's are free software, and NVIDIA's proprietary one is never needed or installed by Models | ggml-org maintainers and contributors | MIT | Standalone native executable, no hosted inference or compulsory service. Another compatible local engine could replace it. Downloads and import work without inference. |
| Poppler (`pdfinfo`, `pdftoppm`) | the print prompt's preview of web pages and other programs' PDFs (`crimson-gtk/print.vala`), run as programs of their own inside bubblewrap, with no network and none of the person's files | community (the Poppler project, hosted by freedesktop.org), begun from Xpdf; volunteers and company-employed developers, with no project funding we know of | GPL-2.0-only OR GPL-3.0-only, with parts GPL-2.0-or-later | **commons, optional**, proposed with the print prompt on 25 Dec 2026 and approved by the committee head on 26 Dec 2026, with its library, poppler-glib, for Folio. Only Folio's reader links it (`apps/folio/src/reader-main.vala`), a program of its own shut in the same way. That program as a whole is under GPL-3.0, which our licence allows. No layer or score changes. Way out: without the tools printing works and only that preview is missing; Folio can't open anything without the library. MuPDF's or Ghostscript's tools draw the same pages, and Folio asks its reader for them over a pipe, so another reader could take its place |
| qpdf | Folio, the optional PDF app (`apps/folio`, since 26 Dec 2026): puts pages together, writes marks and form answers into the file, and locks and unlocks it with a password. Run as a program inside bubblewrap, with no network and only the document's working folder | a community project begun by Jay Berkenbilt, who maintains it with others in the open; no project funding we know of | Apache-2.0 | **commons, optional**, approved by the committee head on 26 Dec 2026. The FSF lists Apache-2.0 as a free licence compatible with GPL-3.0. Arch and Debian package it, and CUPS's filters use it already. No layer or score changes. Way out: without it Folio can't save. Its JSON is the only thing Folio depends on (`apps/folio/src/objects.vala`); MuPDF's tools or a small writer of our own could take its place |
| bubblewrap (bwrap) | Keeps llama-server away from the network and the user's files: Models runs it with no network (not even loopback), no environment, and only the system's programs, the one model file, a private socket folder and, where one is used, the graphics card's device files (`apps/models/engine.py`). Planner's copilot reads a real plan only when this works ([Local AI plan](LOCAL-AI-PLAN.md)) | the containers community project on GitHub, the sandbox Flatpak uses; maintained by volunteers and company-employed developers, with no project funding we know of | LGPL-2.0-or-later | accepted (commons), 16 Dec 2026. A small C program packaged by Arch and Debian; it runs unprivileged on Arch, which allows user namespaces. It doesn't change a scored layer. Without it the copilot keeps to the example economy and says why. Since 25 Dec 2026 the print prompt also reads PDFs in it for the preview, and shows none without it. Since 26 Dec 2026 Folio reads and writes PDFs in it, and opens nothing without it. Way out: systemd-run's sandboxing properties, or Landlock and seccomp applied by the helper itself |
| Mozilla's add-on signing (addons.mozilla.org, unlisted) | The Firefox theme (`packaging/firefox`, since 18 Dec 2026): release Firefox installs only add-ons Mozilla has signed, themes included, so the theme the system sets for Firefox works there only once signed | the Mozilla Corporation, owned by the non-profit Mozilla Foundation and funded mostly by search deals in Firefox | the theme is ours, GPL-3.0-or-later; the signing service's code (addons-server) MPL-2.0; signing is a free service under Mozilla's add-on policies | **dependent for the signature, optional**, 18 Dec 2026, proposed with the theme for the committee head's review. Only people who choose Firefox are affected, and only its look: without the signature Firefox keeps its own theme, which already takes the system's GTK colours (`crimson-gtk/data/base-gtk3.css`). Signing is the custodian's, by hand, as an unlisted add-on, so nothing is published in Mozilla's catalogue and nothing on the computer contacts Mozilla for it; the theme itself sends nothing anywhere. Firefox ESR, Developer Edition and Nightly install it unsigned when told to. Way out: drop the signed file and the theme stays readable source, or point people to those builds or to a Firefox fork that doesn't require signatures. It doesn't change a scored layer |
| Hugging Face, Qwen and Gemma GGUF files | Optional, user-requested model downloads (Qwen3.5 and Gemma 4, and an abliterated version of each, since 22 Dec 2026) | Hugging Face, a company, hosts them. Alibaba's Qwen team and Google trained the weights. Google publishes its own GGUF files; Qwen publishes none of these, so others converted them: ggml-org (llama.cpp's maintainers) and Unsloth, a company. huihui-ai, an independent publisher, made the abliterated versions, and mradermacher, an independent converter, converted Qwen's. No funding verified for huihui-ai or mradermacher | Hosted service, selected weights labelled Apache-2.0 | External dependency for obtaining these files. A hash shows a file is the one its publisher posted, not that a conversion or a change to the weights is faithful; each row in Models names who made it. The files are excluded from the package. Pinned revisions and hashes check downloads. Local GGUF import avoids the host. The weights licence establishes neither access to training data nor reproducible training. |
| GCC | Compile C and Vala-generated C | GNU project, GCC Steering Committee | GPL-3.0-or-later, runtime exception where applicable | Test compatible alternative compilers such as Clang before switching. |
| cryptsetup | LUKS installation and unlock | cryptsetup maintainers | GPL-2.0-or-later tools, LGPL library | Preserve compatible rescue tools and verify existing encrypted volumes remain accessible before any replacement. |
| Snapper | Btrfs system snapshots | openSUSE project, SUSE contributors | GPL-2.0 family | An alternative must preserve bootable snapshots and pass full-root recovery tests. |

# Crimson Banner OS

Crimson Banner OS is an Arch Linux desktop and distribution developed by the
**Digital Infrastructure Committee of the Workers' Party of America**. It brings
everyday computing, communication, economic planning and collective decision-making
into one desktop.

The project draws on the Marxist-Leninist principle of **self-reliance**. In practice,
that means people should be able to keep working with their own records, maintain
the software together and recover their systems if a supplier withdraws.

[Install](#installing) · [Update](#updates) · [Recover a system](RECOVERY.md) ·
[Contribute](#participation-and-governance) · [Roadmap](ROADMAP.md)

**Found a security problem?** [Report it privately](SECURITY.md). Keep sensitive details out of public issues.

## Who it is for

The project serves the Party, unions, workers’ cooperatives, schools, libraries,
tenants’ groups and community organisations. A council can record decisions,
a cooperative can track supplies and a library can keep a local collection of books.
The desktop also supports individual work with documents, media and the web.

Keeping older computers useful is a priority. Check the [hardware results](HARDWARE.md#published-results)
before relying on a particular machine. See the [changelog](CHANGELOG.md) for releases
and the [roadmap](ROADMAP.md) for work still being tested.

## The apps

### Organisation, planning and knowledge

Find these optional [applications](apps/README.md) in **Software → Crimson Banner**.
They have their own release schedules. Availability depends on the published catalogue.

| Application | What you can do |
| --- | --- |
| [Council](apps/council/README.md) | Set meeting rules, consider motions and record votes, decisions and minutes |
| [Planner](apps/planner/README.md) | Trace proposed quotas back to council reports and compare them with local decisions |
| [Resources](apps/resources/README.md) | Record movements between stores, take stock and review the ledger |
| [People’s Archive](apps/archive/README.md) | Collect books and read downloaded works offline |
| [Atlas](apps/atlas/README.md) | Explore maps offline, find streets and useful places, plan routes, and measure distances |
| [News](apps/news/README.md) | Follow sites' news feeds and read them as text, without the sites watching |
| [Weather](apps/weather/README.md) | Follow the forecast for your places, from Open-Meteo |
| [Quizzes](apps/quizzes/README.md) | Write questions, practise them with cards, present them to a group and print them |
| [Lessons](apps/lessons/README.md) | Plan a course session by session, print handouts, date it and pass it on in one file |
| [Whiteboard](apps/whiteboard/README.md) | Draw and write with a group on pages without edges, with a large timer |
| [Folio](apps/folio/README.md) | Read, comment on, fill in, sign, redact and arrange PDFs |
| [Site Builder](apps/sitebuilder/README.md) | Make a site for the intranet by typing on its pages, without knowing HTML |
| [Encyclopedia](apps/encyclopedia/README.md) | Download Wikipedia or its sister projects once, then search and read them without a network |
| [Daily Quotes](apps/quotes/README.md) | Meet a quotation a day from the Marxist-Leninist tradition when you sign in |
| [Theater Mode](apps/theater/README.md) | Watch films and shows, play music and browse websites from the couch |
| [Models](apps/models/README.md) | Download AI models and ask them questions on your own computer |

Planner can [send a signed proposal to Council](apps/exchange/README.md).
Council considers it under its own rules and [sends a signed decision back](apps/exchange/README.md#send-a-decision-back).
Resources gives Planner [signed stock and capacity reports](apps/resources/README.md#periods)
at the end of each period.

### Local AI models

In [Models](apps/models/README.md), download a verified Qwen or Gemma model, or import a
trusted local file. Writer can use it to draft a revision of selected text, and
People's Archive to summarise a passage. **Ask model** uses llama.cpp on the CPU without a cloud account, and keeps
conversations in tabs. [Voice Assistant](apps/models/README.md#voice-assistant)
accepts spoken or typed questions, reads answers aloud and opens desktop apps
by name. Select the microphone beside Task View to start listening
in a taskbar popup, or have the desktop
[listen for a wake word](apps/models/README.md#wake-word) with Models closed (off until you turn it on).
Right-click the taskbar to hide or restore the button.

### Desktop and everyday work

The **redstar-comp** Wayland compositor and GTK 4 shell provide Start, the taskbar,
window snapping, virtual desktops, notifications and locking. Xwayland runs X11
applications. The graphical login screen uses greetd.

- **Office** — Write and edit documents in Writer, calculate in Sheets, prepare
  presentations in Slides and reopen recent files in Studio.
- **Communication** — Browse with the WebKitGTK-based Crimson Online or exchange
  signed, encrypted messages with [Messenger](MESSENGER.md).
- **Media** — Play albums, podcasts and audio CDs in Music. Watch films
  and DVDs in Video. Use Paint,
  Camera, Image Viewer, Voice Memos, Screenshot and Screen Recorder.
- **Utilities** — Files, Terminal, Calculator, Calendar, Clock, Notes, Disks and Backup.
  Open a compressed file in **Unpack** to search its contents and extract selected
  items or the whole archive into a new folder. The original stays untouched.
- **System** — Manage accounts, devices, accessibility and updates in Settings.
  Install programs with Software and inspect running programs in Task Manager,
  which also lists the computer's specifications.
- **Games** — [Chess](utilities/data/chess/README.md), Blocks, Brick Breaker, Gems, Mahjongg, Minefield and Ping Pong.
  In Blocks, press **M** to toggle the bundled 8-bit recording of Smuglyanka. It loops offline during play and pauses with the game.
  In Brick Breaker, move with the mouse or arrow keys, serve with Space, pause with P and restart with F1.
  Clear four rotating layouts. Each consecutive brick before a paddle or shield bounce increases the multiplier up to ×5.
  Catch the double arrow for a wider paddle for 12 seconds, the shield to block one miss, or the plus for an extra life.
  View or reset the local best score in Settings → Games.

### OpenDocument presentations

Open an `.odp` file in Slides to edit a copy. **Ctrl+S** saves the copy as a new `.cbslides` file.
Use **Export as OpenDocument** to create a new `.odp` file. Choose an unused filename for either copy.

Slides supports basic text formatting, rectangles, ellipses, embedded PNG, JPEG and GIF pictures,
speaker notes, slide size and solid backgrounds. Check the layout before presenting. Other shapes
may become rectangles, and charts, tables, animations, transitions and complex formatting may be
lost. Keep the original for those features.

### PowerPoint presentations

Slides opens and saves PowerPoint's `.pptx` files. Choose **Save as PowerPoint (.pptx)** to make one. A `.pptx` that Slides
made opens and saves like any of its own files.

One made in another program opens as a copy, with its layouts, theme colours, pictures, tables and speaker notes placed on the
slides. **Ctrl+S** saves the copy under a new name, so the original stays unchanged. Before opening it, Slides lists what it
would leave out or simplify, such as charts, SmartArt, animations and mixed formatting within one text box. It can't open `.ppt`
files or presentations with a password.

## Self-reliance and software freedom

The committee maintains the desktop, installer, applications and package recipes.
The project shares infrastructure with Linux, Arch, GNOME, wlroots and other free
software communities. Original code is GPL-3.0-or-later. The standard installation
image includes non-free firmware so people can use existing equipment.

The project controls official package signing. GitHub currently hosts source,
release files and verification evidence required for stable publication. Building
images can require access to package repositories. The [principles](PRINCIPLES.md)
describe these dependencies, exceptions and [independence checks](PRINCIPLES.md#4-build-and-verify-without-the-platforms).

Software lists free programs first and labels non-free or unknown licences.
Its **Free software only** filter relies on package metadata, which can be wrong.
Review the source and licence before installing third-party software.

## Privacy and worker protections

Ordinary local work requires no external account. [Project policy](PRINCIPLES.md#5-nothing-reports-home)
prohibits telemetry, analytics and automatic crash reporting. Online searches,
downloads, updates and messaging communicate with other systems. Third-party
applications have their own data practices. Review diagnostic reports before sharing.

Messenger can keep running after its window closes. Volunteer peers may relay
traffic. Observers can infer timing and volume, and someone with access to your
account can read local conversations. Read the [privacy and identity guide](MESSENGER.md)
before exchanging sensitive information.

The [worker privacy rules](PRINCIPLES.md#12-a-workers-record-is-their-own) prohibit
individual productivity scores, rankings and personal time tracking in official
applications. Planning receives aggregate data. Use group labels in Resources
and check notes and exports for identifying details before sharing them.

## Installing

**Back up your files and other operating systems first.** Choose a layout for
the selected disk. Older ISOs may preselect **Erase the disk**. Check the
target drive and every partition operation before confirming.

| Check | What to know |
| --- | --- |
| Hardware | The published desktop results cover a Ryzen 7 5700X and Radeon RX 7600. Older Intel and laptop testing remains open |
| Processor and graphics | x86-64 with a KMS graphics driver for the desktop |
| Storage | At least 20 GiB for the native target. Installing alongside another OS needs contiguous unallocated space. [Keeping Windows](INSTALLATION.md#keep-windows) |
| Memory | A tested minimum has yet to be published |
| Boot | Leave Secure Boot off. The native shared-disk layouts require UEFI and GPT |
| Network | The live installer works offline. Downloads, network services and online updates require connectivity |

### Choose an installation method

- **New installation.** Download the standard Linux ISO and its `.iso.sha256` checksum from
  [Releases](https://github.com/KaiserCS/CrimsonBannerOS/releases), then
  [check the download](#verify-an-installer-iso).
- **Existing Arch, CachyOS or EndeavourOS system.** Follow the
  [local build instructions](INSTALLATION.md#install-on-an-existing-system).
  `install-arch.sh` builds the selected checkout and configures pacman to trust
  a local signing key. The official release signature does not cover this build.
  Uninstalling keeps settings, the repository and the local signing key.

The standard Linux image includes hardware firmware and CPU microcode. The
[Intel Mac recipe](iso/README.md) is deferred. It adds hardware-specific
support including Broadcom’s proprietary driver.

### Verify an installer ISO

Download the matching `.iso.sha256` from the same release into the same folder. For a split download,
[join all parts first](INSTALLATION.md#prepare-an-installer-usb). Replace `VERSION` with your release number.

```bash
sha256sum -c crimson-banner-VERSION-x86_64.iso.sha256
```

On Windows, run these in PowerShell, in the folder with both files:

```powershell
(Get-FileHash crimson-banner-VERSION-x86_64.iso).Hash
Get-Content crimson-banner-VERSION-x86_64.iso.sha256
```

Require `OK`, or in PowerShell the same 64 letters and digits twice. Capitals don't matter. If the check fails, download the image again and don't install from it.

The checksum detects a damaged or incomplete download. It can't prove who made the image, because anyone
able to replace the ISO on the release page could replace its checksum too. Installer images
[aren't signed separately](SIGNING.md#installer-iso-signatures). Release tags, and the packages
that installed systems update from, are signed with the project key.

After verification, [prepare the USB drive](INSTALLATION.md#prepare-an-installer-usb)
and review the [disk layouts](installer/README.md). Advanced partitioning opens
Calamares. Whole-disk encryption uses a separate unencrypted `/boot`, which
limits snapshot recovery. Read the [recovery limits](installer/README.md#choices-and-recovery)
before choosing a layout.

## Updates

Run `crimson-repo status` and `crimson-repo channel` to identify your setup.

- **ISO installation** — Use **Settings → Software Updates** for a full system
  upgrade. Project packages arrive through the signed repository when published.
- **Local build** — Review the checkout and rerun `./install-arch.sh`.
  `--pull` follows the current branch and may bring in unreleased changes.
- **Applications** — Check Software for program updates, including Crimson Banner
  apps, Flatpaks and AppImages. Review AUR builds separately. Bulk updates exclude them.

See [update channels](INSTALLATION.md#update-channels) and
[space requirements](INSTALLATION.md#space-for-updates) before changing channels or
upgrading a nearly full disk.

## Backups and recovery

**Protect personal files separately from system snapshots.** Use Backup to
choose a destination and **Get files back** to restore a file. Test a restore
before relying on the drive. The [roadmap](ROADMAP.md) tracks remaining external
drive and whole-home restore tests.

Btrfs is the installer default. For a broken upgrade, consult [live ISO recovery](RECOVERY.md)
before writing to disk. The standard procedure requires a working bootloader
and `/boot` inside the root filesystem. It excludes separate `/boot` layouts.

### Recovery for an existing ext4 installation

[Enable Timeshift recovery](INSTALLATION.md#recovery-for-an-existing-ext4-installation)
to create restore points before upgrades. The first update that delivers the
helper is unprotected. Keep the snapshot drive available during upgrades.

## Accessibility

With Orca installed, press **F2** at graphical login or **Super+Alt+S** on the
desktop to toggle the screen reader. Press **Super** to search Start.
See the [keyboard reference](ACCESSIBILITY.md) and [tested controls](HARDWARE.md#keyboard-and-orca).

## Screen sharing and screenshots

Choose **Window** in the sharing prompt to limit capture to one window. **Monitor**
shares the entire display. Press **Escape** to cancel. Locking ends active Wayland
capture, but previously delivered frames may remain visible. See the
[sharing and capture guide](ACCESSIBILITY.md#screen-sharing-and-screenshots).

## Participation and governance

Anyone can suggest a change, offer a patch or report a problem through
[issues](https://github.com/KaiserCS/CrimsonBannerOS/issues), Messenger or in
person. Describe the task, what happened and what would help. Hardware and
accessibility reports are welcome. Remove personal details before sharing.

Appointed maintainers or the committee head take up proposals for official
inclusion. The head currently decides what enters the distribution and what
the project signs. [Committee policy](PRINCIPLES.md#9-the-mass-line-suggestions-are-always-welcome)
calls for a reasoned response and monthly review of outcomes. Anyone may
maintain an independent fork under the applicable licences.

## Building and testing

Follow the [development guide](DEVELOPMENT.md) for dependencies, focused tests,
project layout and release procedures. Run `./check.sh` from the repository root
and review skipped components. [CI](.github/workflows/check.yml) selects jobs by
change and includes additional integration checks.

## Versions

Core releases use **YY.MM.N**. See [VERSION](VERSION), the [changelog](CHANGELOG.md)
and the [release guide](DEVELOPMENT.md#versions). Optional apps are versioned independently.

## Documentation

- [Principles](PRINCIPLES.md) · [Development priorities](ROADMAP.md) · [Historical decisions](ROADMAP-ARCHIVE.md) · [Changes by release](CHANGELOG.md)
- [Installation and removal](INSTALLATION.md) · [Hardware reports](HARDWARE.md) · [Recovery](RECOVERY.md)
- [Keyboard access and screen sharing](ACCESSIBILITY.md) · [Messenger privacy and identity](MESSENGER.md)
- [Application catalogue](apps/README.md) · [Signing and key rotation](SIGNING.md) · [Security policy](SECURITY.md)
- [Development guide](DEVELOPMENT.md) · [Design guide](DESIGN.md) · [How the desktop works](DESKTOP-PLAN.md) ·
  [every guide and what it covers](DEVELOPMENT.md#where-things-are-written-down)

## Licence

Copyright (C) 2026 The Crimson Banner OS contributors.

You may use, study, modify and redistribute the original project code under the
[GNU General Public License, version 3 or later](LICENSE). It comes **without any warranty**.
Third-party software, libraries, artwork and firmware retain their respective licences.
Music and Video draw on [CDPlayer](https://github.com/Kizarov3/CDPlayer) by
Kizarov3 under the MIT licence. See the [attribution notice](utilities/NOTICE-music).

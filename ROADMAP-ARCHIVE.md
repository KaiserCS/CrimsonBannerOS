> **Historical record through Resources step 3.** See the [current roadmap](ROADMAP.md) for priorities and open work. Dates, checkboxes and forecasts below reflect the original plan.

# Roadmap

Where Crimson Banner OS stands, and what comes next, in order. This is the Digital Infrastructure Committee's plan
(PRINCIPLES.md, 8): the head of the committee is responsible for every item unless the item names someone else.

**How the plan is kept.**
- Items are done in order, and struck through with the date when done, as `PRINCIPLES.md` does.
- An item someone takes on carries their name, and an item with a deadline carries its date: `(head, by 15 Dec 2026)`.
- The plan is reviewed at the end of every month (Reviews, at the bottom): what was done, what slipped and why, what
  changed because of suggestions (PRINCIPLES.md, 9), and what the next month takes on. A review criticises the work
  plainly, the head's own included, and says what will be done differently.

## Priorities after 26.12.6

**15 Dec 2026.** [Gates A, B and C](#8-after-the-conversion-depth-before-breadth) passed within
their recorded scope. [26.12.6](https://github.com/KaiserCS/CrimsonBannerOS/releases/tag/v26.12.6)
is published. The signed tag points to `39848bb`. Both [Check](https://github.com/KaiserCS/CrimsonBannerOS/actions/runs/49471715653)
and [Installer ISOs](https://github.com/KaiserCS/CrimsonBannerOS/actions/runs/49471715756) passed.
Security incidents, data loss and regressions always come first.

### P0 — Finish distribution of 26.12.6

- [x] ~~**Fix stable publication checks**~~ (15 Dec 2026). [The release gate](tools/release-gate.py)
      now checks the exact Btrfs and ext4 job names. Both tagged workflows passed validation
      for `39848bb`. [Regression tests](tools/test-release-gate.py) reject missing, failed,
      skipped and mismatched recovery evidence.
- [ ] **Publish the [detached ISO signature](SIGNING.md#installer-iso-signatures).** On 15 Dec 2026
      the downloaded image matched the [tested digest](#26126-release-handoff).
      Offline signing, signature upload and verification of a fresh download remain open.
- [ ] **Deliver the signed update to installed systems.** The [stable repository](https://github.com/KaiserCS/CrimsonBannerOS/releases/tag/os-x86_64)
      database verified on 15 Dec 2026 still serves 26.12.4. Publish from the signed `v26.12.6` tag
      using the fixed gate on main. Verify upgrade, reboot and graphical login from 26.12.4.
      The tagged CI upgrade started from 26.12.5.

### P1 — Follow-on work

- [ ] Extend signed exchange to other organizational records, then start **Resources** with
      stock and capacity data for Planner (3b). [Resources' design](RESOURCES-PLAN.md) is written and its
      questions answered (15 Dec 2026). Steps 1 to 3 are built (`apps/resources`): items, places, Record, Stock,
      the sealed ledger, the stocktake, the Overview, equipment and capacity, with Ashford as the example.
- [ ] Build and exercise [personal file backup and restore](BACKUP-PLAN.md) on an external drive (1).
      Built 15 Dec 2026 (plan steps 1 and 2): Backup, "Get files back" and Welcome's "Restore from a backup",
      unit-tested with real rsync runs into folders. Still to do on real hardware: a USB drive formatted from
      Backup with and without encryption, an hourly backup, a file restored, and a whole-home restore after a
      reinstall.
- [ ] Plan a tested Arch package snapshot and mirror with the committee before rollout (5).

## Historical snapshot (8 Dec 2026, release 26.12.2)

- **Pace:** 607 commits in 21 days (about 29 a day) and twelve releases, 26.11.0 to 26.12.2.
- **Size:** about 37,000 lines of Vala in the GTK 4 programs (`utilities/`), 4,700 in Software, 12,200 in our own
  apps, 1,000 in the login screen; 21,200 lines of C# left in the shell (113 files on 9 Dec: the
  desktop and its services); 4,800 of C in redstar-comp, 1,550 in redstar-wm and 3,350 in Crimson Online.
- **A distribution:** an installer ISO, signed updates (`[crimson-banner]`, with `os-testing` for builds from main),
  its own login screen, branding and one look in light and dark.
- **Self-reliance:** 15 of 18 layers ours or community commons (83%), against a floor of 75%; weighted by what
  rests on each layer, 25 of 33 (76%).
- **Tested on:** the head's own AMD machine in daily use (Wayland included), a VMware virtual machine and CI's
  emulated machines (QEMU). Intel graphics, a laptop and two monitors not yet.

## 1. Trustworthy to install and update

Now that people can install it, a bad release reaches every installed system at once.

- [x] ~~**Install test in CI:** boot the ISO, install with Calamares to a virtual disk, boot the installed system and
      check its login screen and a signed-in session~~ (25 Nov 2026: `.github/scripts/iso-install-test.sh`, on every ISO build)
- [x] ~~**A testing channel:** builds from main published to an `os-testing` repository; `[crimson-banner]` for releases only~~
      (25 Nov 2026: `tools/publish-os.sh --testing`, `crimson-repo channel`, Settings → Software Updates)
- [ ] **Disk encryption and personal backups** (designed 11 Dec 2026: `BACKUP-PLAN.md`, the owner's answers in it):
      Backup, an app: hourly backups to an external drive (rsync, plain folders, encrypted only if the person chooses)
      and getting files back; Settings' Encryption page: the disk's status, password, recovery key and an optional TPM
      unlock; optionally encrypted USB drives in Disks and Files. Nothing is encrypted by default.
- [x] **Bootable snapshots.** The installer defaults to Btrfs. Snapper takes pre-upgrade snapshots and
      GRUB starts a [temporary recovery system](iso/README.md#how-ci-checks-recovery).
      [Timeshift recovery on ext4](README.md#recovery-for-an-existing-ext4-installation) is opt-in.
- [x] ~~**ISO size:** 1.76 GiB of GitHub's 2 GiB per file~~ (25 Nov 2026: 1.42 GiB. UEFI boots through GRUB, so the
      boot files are on it once, and the live initramfs no longer carries every GPU's firmware; both menus are now
      booted by CI. Every build prints what takes the room: `.github/scripts/iso-size.sh`.) What's left is half
      firmware and kernel modules, which come compressed already. Past 2 GiB, a release splits the ISO into parts
      with merge scripts (`tools/split-iso.sh`); another host (the Internet Archive) is the next step if that's not enough.

## 2. Real hardware

- [x] ~~[Desktop hardware checklist](HARDWARE.md#published-results) for the supported Ryzen 7 5700X /
      Radeon RX 7600 system~~ (14 Dec 2026). The maintainer reported all applicable checks passed,
      including Wi-Fi, three suspend cycles, displays and session locking.
- [ ] Extend coverage to an older, affordable Intel Mesa laptop. Repeat the full checklist,
      including Wi-Fi after suspend, panel brightness, a battery resume, dual displays and mixed scaling.
- NVIDIA isn't a focus (decided 29 Nov 2026): its driver is proprietary, against PRINCIPLES.md, and wlroots
  supports it least. Nouveau (free) works as far as Mesa does; nothing is done for the proprietary driver.
- [x] ~~**Wayland only**~~ (12 Dec 2026, with the C# shell, as the owner asked; before the hardware checklist): the X11
      session, redstar-wm and its packages are gone (DESKTOP-PLAN-ARCHIVE.md "Retiring the X11 session"), the login screen's
      X11 fallback with them. X11 programs keep running through Xwayland. Computers with no KMS display device can't
      run the desktop; the login screen says so. **Signed off by the owner, 12 Dec 2026.**

## 3. Finish the new look

- [x] ~~Software and Settings in the deck look; the shared layer for every window; branding and wallpapers~~ (25 Nov 2026)
- [ ] **Per-app passes:** File Manager, Notes, Calendar, Clock, Task Manager.
- [ ] **Split the largest files** while restyling them: DocView (1,600 lines), File Manager (1,400), Settings' pages (1,400).

## 3b. Our own apps (Software's Crimson Banner tab)

- [x] ~~**Planner** 1.0 (`apps/planner`): the advisory Economic Planning Algorithm after *The Economic Structure*:
      councils' reports, the verification ledger, turnover as shadow price, Leontief's input–output model, labour
      time, ratification with a quorum, recounts, quotas down to every council~~ (25 Nov 2026; published with
      `tools/publish-app.sh apps/planner`). Next: optimising a plan (linear programming), encrypted plan files.
- [x] ~~**Planner's simple view**: one page that walks anyone through a period (hand in reports, read what they
      say, decide, send out the quotas) in plain words, with the advanced pages a switch away~~ (27 Nov 2026,
      Planner 1.1.0).
- [x] ~~**People's Archive** 1.0 (`apps/archive`): Project Gutenberg, Wikisource and the Marxists Internet Archive
      (and any OPDS catalogue), a shelf, and a reading room for EPUB and text~~ (25 Nov 2026; published with
      `tools/publish-app.sh apps/archive`). Gutenberg comes from its catalogue file and PGLAF's
      mirror (its website refuses programs); confirm Wikisource's download address on a real search.
- [x] ~~**Atlas** 1.0 (`apps/atlas`): maps that work without the network: the Mapsforge project's maps of
      OpenStreetMap (from the Esslingen mirror, resumable), drawn on this computer, with search~~ (25 Nov 2026;
      publish with `tools/publish-app.sh apps/atlas`). Next: routes, and labels along roads and rivers.

### Planner's sister apps (agreed 29 Nov 2026)

Planner advises; these give it real ground and carry its plans into practice. All of them are written in Vala and
GTK 4 on `crimson-gtk` (no new Avalonia code: it would only be more to move, ROADMAP 5), work without the network,
and pass their records to one another as plain, signed files, like Planner's council reports. Messenger (the Crimson Banner
network) can carry those files between councils, once it sends files; nothing depends on a hosted service. In this order:

- [x] ~~**Council**: collective decisions of every kind. Agendas and minutes, proposals and amendments, a time for
      discussion, votes and ratification with quorum checked, responsibilities handed to someone, and the decision
      history~~ (Council 1.0, 29 Nov 2026, apps/council: Vala + GTK 4, to the owner's specification. It enforces only
      the rules an organisation adopts, either a named authority, as the committee works now, or voting rules. Votes
      fix their electorate and rules when they begin, minutes are revised rather than overwritten, and the history
      is a SHA-256 chain).
  - [x] ~~In use~~: the owner has run meetings through it and found it stable and useful for keeping the agenda
        (29 Nov 2026).
  - [x] ~~[Signed quota proposals from Planner to Council](apps/exchange/README.md)~~ (15 Dec 2026).
        Council checks the OpenPGP signature and submits each confirmed product as a pending motion.
  - [ ] Return signed Council decisions to Planner. Match the exact proposal, account for amendments
        and recounts, and preserve Planner's separate quorum of councils.
  - [ ] Extend signed exports to other records between organisations.
- [ ] **Resources**: what there is to plan with. Raw materials and finished goods, equipment and machines,
      warehouse stock, what's used, requests for more, surpluses and shortages, upkeep schedules. It gives Planner
      real stocks and real capacity. Designed 15 Dec 2026: [RESOURCES-PLAN.md](RESOURCES-PLAN.md) (a ledger of
      movements per council, nothing totalled by person, the period's report and capacity signed for Planner).
      The head answered its seven questions the same day. Step 1 built 15 Dec 2026 (`apps/resources`: the file,
      items, places, Record, Stock, History, the Ashford example); step 2 on 16 Dec (the stocktake and the Overview).
      Step 3 the same day (equipment, upkeep and capacity). Periods for Planner are next.
- [ ] **Production**: plans into practice. Production orders, schedules, capacity, materials needed, delivery
      targets, bottlenecks and progress. It turns ratified quotas into schedules and sends what was actually made
      back to the next count.
- [ ] **Accounts**: money, kept apart from Planner's labour time and input–output arithmetic (they measure
      different things). Income and spending, budgets and allocations, reports, project costs, budget against
      actual, and records that can be audited. (Named Accounts, not Ledger: Planner's Ledger is the sealed record
      of reports.)
- [ ] **Labor**: organising work without scoring workers. Skills and training, tasks people take on, working
      hours, the shared work calendar, safety reports, workload and capacity. It gives Planner only totals (hours
      available, skills needed); PRINCIPLES.md, 12, comes first and is not a setting.
- [ ] **Atlas's layers**, not a new app: public infrastructure, transport, energy and water, farmland, housing and
      facilities, where resources are, and proposals for building, on the maps Atlas already has.
- [x] Planner, People's Archive and Atlas themselves move to Vala and GTK 4 (ROADMAP 5), as the owner asked
      (29 Nov 2026: "since the council app is written in Vala so should the rest").
  - [x] ~~Planner 2.0 in Vala~~ (29 Nov 2026): the same plan files, the C# version removed.
  - [x] ~~People's Archive 2.0 in Vala~~ (2 Dec 2026): the same shelf (library.json) and settings, its sources
        through libsoup, EPUBs through libxml2 and libarchive; the C# version removed.
  - [x] ~~Atlas 2.0 in Vala~~ (2 Dec 2026): the maps drawn with cairo on worker threads, names with Pango, the
        same maps, places index and settings; the C# version and `apps/shared` removed.

### Music (was CD Player; renamed 29 Nov 2026)

Music plays albums from ~/Music, single files, podcasts and audio CDs (GStreamer's `cdda://`). Next:
- [ ] A CD put in the drive is noticed: Music offers to play it (and shows it on its shelf), without starting by
      itself.
- [ ] The disc's own track names (CD-Text) where it has them; looking them up in MusicBrainz (the MetaBrainz
      Foundation, non-profit; CC0 data) only when the person asks, since it means the network.
- [ ] Copy a CD into the library: each track to FLAC (lossless) or Opus, with its names, into ~/Music.
- [ ] Playlists of one's own; lyrics from .lrc files beside the tracks (no lyrics service); the CD changer (several
      discs in turn).
- [x] ~~Music in Vala and GTK 4 with the rest~~ (5 Dec 2026, crimson-music): on GStreamer, libVLC gone from the
      system; the mini deck, up next, MPRIS, and podcasts as KDE's Kasts keeps them.

## 4. Reach more people

- [ ] **Translations**, once the system is past beta (decided 27 Nov 2026, PRINCIPLES.md, 10). Every string is in
      English in the code until then.
- [x] ~~**"Tell the committee"**: a suggestion the person writes and sends themselves, from Settings, by Messenger or
      as an issue; nothing is sent unless they send it (PRINCIPLES.md, 9)~~ (9 Dec 2026: Settings → About, copied for
      Messenger or opened as a filled-in issue).
- [x] ~~[Keyboard and English Orca checklist](HARDWARE.md#keyboard-and-orca) for the supported AMD
      desktop~~ (14 Dec 2026). Repeat on each new hardware target.
- [ ] **Docs:** a user guide; a contributor guide (CONTRIBUTING, issue templates).

## 5. Self-reliance margin

**How independent is our distribution (decided by the head, 13 Dec 2026).** Crimson Banner stays on Arch and pacman, and
takes the two steps below: an installer of its own, and Arch's packages reaching people only after our tests. Not
taken up: rebuilding Arch's packages from source ourselves (it needs build machines and several regular maintainers,
which the project doesn't have) and a package manager of our own (pacman is GPL and community-run, so ours would add
upkeep, not self-reliance).

- [ ] **An installer of our own**, in Vala and GTK 4 like the login screen, in place of Calamares: the whole disk
      (Btrfs by default, ext4 and XFS), alongside another system, disk encryption as BACKUP-PLAN.md has it,
      the account, and the same `iso-install-test.sh` checks. Calamares (patched for KPMcore 26.12, Qt on
      Xwayland as root) leaves the ISO; the Installer images layer becomes ours. Design: the
      [installer mockup](https://claude.ai/artifact/5s96jjpHiYgxXx9d3FXDsv) (13 Dec 2026; private to the head until
      shared): six screens, the steps on the banner, which fills with crimson as the install goes on.
      **Shipped in 26.12.6 with [advanced partitioning still in Calamares](installer/README.md).** GTK 4 handles offline locales, keyboards,
      time zones, account and root passwords, Btrfs, ext4, XFS, swap choices and optional whole-disk
      LUKS2 with separate unencrypted /boot. On UEFI it can reuse an EFI partition and install into
      unallocated GPT space or replace one selected Linux partition. Loop tests check preservation.
      **Verified in QEMU on 15 December 2026.** All six [parallel Linux ISO jobs at 276a64b](https://github.com/KaiserCS/CrimsonBannerOS/actions/runs/49448988949)
      passed in a 45-minute build and test run. The live desktop, greeter and BIOS and UEFI menus worked.
      After a failed login, the Btrfs VM booted a snapshot with a writable overlay and restored the full root.
      The ext4 VM passed the signed upgrade and Timeshift restore. The encrypted Btrfs VM unlocked LUKS2
      at startup and reached the graphical target. Encrypted recovery remains untested.
      **Manual partitioning** now supports selecting an existing EFI partition and Linux root on
      the same UEFI/GPT disk. Assign a freshly formatted /home and choose whether to keep or format
      data partitions at /srv, /data and /mnt/name, in the designed Partitions table and its Change
      dialog. The review page lists each action. Data mounts other than /home are `nofail`, so a missing
      one can't stop the computer starting.
      Keep Calamares for creating, deleting and resizing partitions, other mount layouts and encrypted
      shared disks. Interface translation waits until after beta (PRINCIPLES, section 10).
      **The head's decisions on the 15 Dec design:** resizing by hand is the Size field in the partition
      dialog, the slider only on "Next to Windows"; the installer never changes Windows itself: for
      BitLocker and Fast Startup it says how to turn them off in Windows and checks again; and **no native
      LVM** (15 Dec 2026, replacing the earlier answer on encrypted volume groups): on a desktop Btrfs
      subvolumes do most of what LVM does, so the native installer detects a disk holding LVM volumes and
      refuses to touch it, leaving it to Advanced partitioning.
      **Next steps from the 15 Dec design** include a Size field in the manual partition dialog
      and a slider for “Next to Windows”. Check BitLocker and Fast Startup, explain how to disable
      them in Windows and recheck. For shared-disk encryption, preserve Windows and reuse the EFI
      filesystem with a separate unencrypted 2 GiB /boot. Verify dual boot, encrypted recovery and
      rollback in disposable VMs and on hardware before retiring Calamares.
- [ ] **Arch's packages, tested before they reach anyone:** a dated snapshot of the Arch packages Crimson Banner
      uses, on a mirror the committee runs, that installed systems update from; a new snapshot is released only once
      the ISO's install, upgrade and session tests pass on it (`os-testing` first, as our own packages are). An Arch
      update that breaks something (KPMcore's file system names, 12 Dec 2026) then stops with us. Needs: a server
      and mirrors the committee controls, and the head's choice of where.
- [ ] **The old name goes as the code is rewritten** (asked 1 Dec 2026). "Red Star OS" (30 times in 17 files) and
      "Red Star" on its own (about 200 more, mostly comments in the C# shell) are replaced with Crimson Banner OS in
      each part as it moves to Vala, and in the C and shell scripts as they're next touched. Internal names
      (`redstar-*`, `RedStarOS`, `~/.config/redstaros`, app ids) stay, as the project's rules say, unless the head
      decides otherwise: renaming them breaks people's settings and installed sessions.
- [x] ~~**Off .NET and Avalonia**, step by step~~ (12 Dec 2026): the C# shell, its tests, .NET and the NuGet feed are
      gone, and the desktop in Vala and GTK 4 is the session. Both layers are commons. With X11 gone too: 15 of 16
      layers, weighted 28 of 30 (93%). **The move to Vala and GTK 4 signed off by the owner, 12 Dec 2026.**
      The shell is about 53,000 lines: 32,000 of windows and styles, 21,000 of services (28 of its 103 service files
      use Avalonia). The choices (27 Nov 2026), for the head to decide:
      - *C and GTK 4*, as Crimson Online already is: no new dependency, both layers commons, the most code to write.
      - *Vala and GTK 4*: GNOME's language, close to C# in its syntax, so the services port nearly line for line;
        adds the Vala compiler (GNOME, LGPL-2.1-or-later). Both layers commons.
      - *C# on GTK 4 through Gir.Core* (MIT, a community project, not yet 1.0): only the toolkit changes, so the
        services stay; .NET stays dependent, weighted 27 of 32 (84%). Mono (now WineHQ's) is no way out of .NET:
        it follows the old .NET Framework, not .NET 8.
      **Chosen 27 Nov 2026: Vala and GTK 4, and no Qt.** First the login screen as the pilot, then the separate
      apps (Planner, People's Archive, Atlas), then the shell a window at a time, since separate processes can each
      use their own toolkit.
  - [x] ~~The login screen: crimson-login (`greeter/`), in Vala and GTK 4~~ (27 Nov 2026), signed in with on the
        head's own computer the same night.
  - [x] ~~Remove the shell's login screen~~ (27 Nov 2026).
  - [x] ~~A shared GTK 4 theme for everything that moves (`crimson-gtk/`): the shell's tokens and components~~
        (27 Nov 2026).
  - [x] ~~Planner~~ (29 Nov 2026). [x] ~~People's Archive~~ (2 Dec 2026). [x] ~~Atlas~~ (2 Dec 2026).
  - [x] The shell's windows, a few at a time, each a program of its own the shell starts (`utilities/`, the shell's
        app ids kept, so pins and icons stay):
    - [x] ~~Calculator, Clock, Notes and Voice Memos~~ (2 Dec 2026).
    - [x] ~~Image Viewer, Camera, Screenshot, Screen Recorder, Calendar~~ (2 Dec 2026), with org.redstaros.Shell on the
          session bus for what they still ask of the shell (Paint, Files, the wallpaper, its sounds).
    - [x] ~~The games: Ping Pong, Blocks, Mahjongg, Gems~~ (2 Dec 2026), their scores taken over into games.ini.
    - [x] ~~Task Manager~~ (2 Dec 2026), reading /proc itself.
    - [x] ~~Disks~~ (2 Dec 2026), on UDisks2 through GLib's D-Bus.
    - [x] ~~Software~~ (3 Dec 2026, `software/`): our catalogue, Flatpaks, AppImages and the system's updates, which
          moved there from Settings (Settings shows what's waiting and opens it).
    - [x] ~~Software: Arch's repositories and the AUR (through yay), free licences only, the PKGBUILD shown first~~
          (3 Dec 2026).
    - [x] ~~Software's redesign~~ (3 Dec 2026): programs, not sources (one card each, "Get it from" on its page, Arch
          suggested after our own), Arch's programs from its AppStream data, pages for packages and what needs them,
          Categories, a Crimson Banner apps page, Updates as three rows with the detail of a running update, and a
          sidebar that keeps only its icons in a narrow window.
    - [x] ~~Terminal~~ (4 Dec 2026, `utilities/`, crimson-terminal): on VTE, with the shell's tabs, split panes,
          profiles and colour schemes (terminal.json read and written as before).
    - [x] ~~Files~~ (4 Dec 2026, `utilities/`, crimson-files), redesigned: list, grid, columns and side-by-side views,
          kinds to narrow a folder to, the Shelf (files gathered from several folders, moved or copied together),
          coloured tags, earlier versions of documents, copies under way in the status strip, pins kept as GTK's
          bookmarks, and everything the shell's File Manager did (the Trash, archives, network folders, Undo).
    - [x] ~~Studio~~ (5 Dec 2026, `utilities/`, crimson-studio): the office suite's front door; it asks the shell for
          the recent documents (and to open Writer, Sheets and Slides) over the session bus.
    - [x] ~~Welcome~~ (5 Dec 2026, crimson-welcome): the first-run tour; its choices are made through the shell, which
          now offers its settings on the session bus (GetSettings, SetSetting: listed keys, checked values), the
          groundwork for Settings.
    - [x] ~~Wallpapers~~ (5 Dec 2026, crimson-wallpaper): Wallhaven and Openverse searched over libsoup, the
          pictures saved to ~/Pictures/Wallpapers, your own folders and the slideshow; the wallpaper is still the
          shell's, set through it.
    - [x] ~~Messenger~~ (4 Dec 2026, crimson-messenger): no longer a Matrix client but Crimson Banner's own network,
          computer to computer over Yggdrasil closed by its group password; messages sealed and signed (GNU Nettle),
          held by contacts while someone is away, contacts by invite code or the committee's signed directory, which
          spreads from member to member. Across the public internet through public
          Yggdrasil peers run by volunteers. To come: files and pictures, groups, a QR code for invites, and the
          committee's own peers beside the volunteers' (`packaging/network/peers`).
    - [x] ~~Video~~ (5 Dec 2026, crimson-video): on GStreamer in place of libVLC, to the design agreed on the
          canvas: the deck's faceplate, the playlist beside the picture, "Carry on watching" with where each video was
          left, subtitles and the sound's language from the video's own tracks, full screen with floating controls.
          Thumbnails in the playlist and "Carry on watching" (17 Dec 2026), made by `crimson-video --thumbnail` into
          the freedesktop.org thumbnail cache (`utilities/test/video-thumbnail.sh`). To come: a preview picture on
          the seek bar.
    - [x] ~~Music~~ (5 Dec 2026, crimson-music, was CD Player): to the design agreed on the canvas: the shelf of
          albums first with the deck's faceplate along the bottom, an album open with its disc halfway out of the
          case, the deck (the disc spinning in its case, the LCD, the booklet) from the faceplate's disc, and a mini
          deck. Podcasts: subscriptions, episodes by new, in progress and downloaded, downloads (the newest 3 by
          themselves), OPML in and out, a feed's address or a search of gpodder.net's index. Audio CDs, up next,
          MPRIS for media keys. GStreamer in place of libVLC, which has left the system.
    - [x] ~~Writer~~ (5 Dec 2026, crimson-writer), to layout A on the canvas: one row of tools, an outline of
          the headings beside real pages (a line that doesn't fit goes to the next page, a table row moves whole),
          find and replace, a table's and a picture's tools while one is in hand, a start page of templates and
          recent documents. Its own format .cbdoc (JSON); OpenDocument and Word open and save (our own code, through
          libarchive and libxml2), Markdown, web pages and text as words; PDF and printing from the same drawing.
          Spelling through libspelling. Recovery of unsaved documents.
    - [x] ~~Slides~~ (6 Dec 2026, `utilities/`, crimson-slides): native GTK presentation editor, preserving the
          .rsslides format and office design. Shell and Studio also open .odp files in Slides.
    - [x] ~~Sheets~~ (6 Dec 2026, `utilities/`, crimson-sheets): native GTK spreadsheet editor with formulas,
          XLSX/CSV/TSV, formatting, sorting, filters, frozen panes and live embedded charts. Shell and Studio launch
          the native program; the legacy C# editor is removed. XLSX is limited to one worksheet per workbook.
    - [x] ~~Paint~~ (7 Dec 2026, crimson-paint): drawing and shapes, formatted text, selections and the clipboard,
          turning and resizing pictures; the shell and Image Viewer's "Edit in Paint" start it.
    - [x] ~~Settings~~ (9 Dec 2026, `utilities/`, crimson-settings; ChatGPT's port of 8 Dec, finished): all twenty-one
          pages native, each with a line saying what it's for and cards of rows with switches. Wi-Fi joined, left and
          forgotten, hidden networks, saved connections and VPNs from a file; Bluetooth pairing; printers' default, test
          page, queue and adding one; each screen's resolution, scale, rotation and place (redstar-comp through the
          desktop, xrandr on X11), undone after 15 seconds unless kept; users added, removed and made administrators,
          passwords (hashed here by libxcrypt) and the lock screen's; Crimson Online's data, sites and imports; the
          update channel and the system's waiting packages; About with "Tell the committee" (section 4). The shell's
          own Settings window and its pages (about 2,400 lines of C#) are gone; the shell keeps the services Settings
          reaches over the session bus. Still to try on real hardware: pairing, printing, screens and users.
    - [x] ~~The small system windows~~ (9 Dec 2026, crimson-panels and crimson-polkit-agent): Quick Settings,
          notifications, the calendar, the clipboard and the power menu are one GTK program that asks the shell for
          their state over the session bus (PanelState, Notifications, ClipboardItems; PanelAction and ClipboardAction
          from fixed lists) and is placed by redstar-comp's new "panel" role or redstar-wm's _REDSTAR_PANEL property.
          The administrator password prompt is a polkit agent on polkit's own libpolkit-agent-1. The shell's file
          chooser went with its one caller: "Change wallpaper" opens Wallpapers to choose a picture.
    - [x] ~~Last, the desktop itself: the taskbar, Start, Alt+Tab, Task View and the lock screen~~ (12 Dec 2026: the
          session at the login screen, "Crimson Banner OS"; the C# shell removed). Planned in
          DESKTOP-PLAN-ARCHIVE.md (10 Dec 2026, decided the same day): `shell/`, one process, nested redstar-comp, X11 kept.
          The services (programs, search, windows, virtual desktops) and the desktop and taskbar, as a second
          login-screen session, "Crimson Banner OS (new desktop, testing)", the same day; then the C# shell's Start
          (rail, tabs, tiles, recent, grouped search with Settings and the web) and its banner, ported as they were;
          then Alt+Tab and Task View (desktops to rename, close, add and drag windows to; icons until D4's pictures).
    - [x] ~~The sidebar~~ (10 Dec 2026, crimson-panels): the clock's calendar, what's playing and the notifications
          (grouped by program) in one, the height of the screen; Super+N. The bell left the taskbar for a dot on the clock.
          Quick Settings joined it the same day: one panel, and the tray icons and the clock one button.

## 6. Security housekeeping

The [offline signing drill](SIGNING.md) is automated with disposable keys. The custodian records real backup verification offline.

- [x] **The signing key** (`8BCE A98F E6BB 2144 80D1 3B7B 566D CBDB 8C51 87D4` since 12 Dec 2026): an offline backup,
      a revocation certificate, and signing with a subkey so the main key stays offline. The first key
      (`19E7 1BAC DC32 A511 D657 F1FA 9EC9 146D 98BE ECA0`) was lost when the head's computer was wiped, with no
      backup and no revocation certificate: it is retired, and nothing it signs from now on is ours.
- [x] ~~**Signed release tags**~~ (13 Dec 2026, verified at creation, before ISO builds and before stable package publication).
- [x] [Offline installer signing and verification](SIGNING.md#installer-iso-signatures). The maintainer
      signs each tested ISO and publishes its detached signature at release time.
- [ ] **Secure Boot:** document that it must be off for now; shim signing later.

## 7. Put aside, still open

- [x] [Signed package upgrade test](.github/scripts/upgrade-test.sh). CI checks the upgrade from the previous
      release and rejects modified packages and mismatched signatures.
- [x] Verify the [signed upgrade and graphical sign-in](.github/scripts/iso-upgrade-guest.sh) in the ext4 VM.
- [ ] The libre and Intel Mac ISOs (their recipes are in `iso/`).

## 8. After the conversion: depth before breadth

**Adopted by the head, 8 Dec 2026.** Once section 5 is done, the system is one native stack, and the work turns from
building to making sure. The people it is for (PRINCIPLES.md, 10) trust it with their organisation's minutes, plans
and messages, often on old computers, so an update that can be undone or a document that isn't lost is worth more
than another app. Gates A and B were prerequisites for starting new apps.

A fix for a security hole, lost data or a regression always comes first, during the conversion too. Each gate is
passed when the head says so, from the tests and the record of trying it, and is dated here.

### A. Every release can be undone

- [x] Bootable Btrfs snapshots and opt-in ext4 recovery (1).
- [x] Validate permanent Btrfs root replacement and full Timeshift recovery in the Linux ISO job.
- [x] Verify the signed upgrade, reboot, graphical login, refusal of tampered packages and recovery in CI.
- [x] [Stable package publication](tools/release-gate.py) requires both workflows to pass for the exact release tag and commit.
- [x] [Live ISO recovery from a text console](RECOVERY.md), also shipped on the ISO.
- [x] Offline backup, revocation certificate, release signing subkey and signed tags (6).
- [x] [Security policy and security release checklist](SECURITY.md).
- [x] Enable and verify GitHub private vulnerability reporting.

**Gate A passed on 14 Dec 2026.** Installation, signed upgrade, tamper rejection and recovery from a failed update passed in CI and on physical hardware.

**13 Dec 2026** — The maintainer confirmed installation, signed upgrade, tamper rejection
and failed-update recovery on physical hardware, plus verification of the backup,
revocation certificate and release signing subkey. The machine and release were
unspecified.

**14 Dec 2026** — Both workflows passed on [b4ea026](https://github.com/KaiserCS/CrimsonBannerOS/commit/b4ea026).
[Check](https://github.com/KaiserCS/CrimsonBannerOS/actions/runs/49196482248)
verified the signed upgrade and refusal of modified packages and mismatched signatures.
[Installer ISOs](https://github.com/KaiserCS/CrimsonBannerOS/actions/runs/49196463609)
verified the default Btrfs install, temporary snapshot boot and permanent root replacement,
plus the ext4 install, signed package upgrade, reboot and full Timeshift restore.
Both restored systems signed in normally and retained new home files.
The release checker accepted both runs for main. Each release tag must pass independently.

### B. A desktop that holds on real computers

- [x] The compositor locks the session itself (ext-session-lock-v1). Two-output headless tests cover locker crashes and competing locks.
- [x] [Screen sharing and screenshots](README.md#screen-sharing-and-screenshots). The default portal asks
      which monitor or window to share. Locking revokes active Wayland capture and blocks new captures and previews.
      Two-output headless tests cover the built-in lock, external lockers and locker crashes.
- [x] Individual window selection (14 Dec 2026). A headless test samples a covered
      window, checks capture revocation on lock and checks closure of its handle.
- [x] ~~[Portal sharing in a real call](HARDWARE.md#real-call-with-a-second-participant)~~
      (14 Dec 2026). The receiver confirmed all six scenarios on the tested AMD desktop.
- [x] [Local hardware report and guided checklist](HARDWARE.md#record-a-test-session)
      with separate keyboard and Orca observations (14 Dec 2026).
- [x] ~~[Publish hardware results and gaps](HARDWARE.md#published-results) for the supported desktop~~
      (14 Dec 2026). Intel and laptop coverage remain open in section 2.
- [x] Greeter F2 screen reader control and [automated keyboard and password checks](greeter/test/accessibility.py)
      (14 Dec 2026).
- [x] [Headless Wayland keyboard and AT-SPI checks](shell/test/accessibility.py) for Start,
      taskbar and tray navigation, Quick Settings and notification dismissal (14 Dec 2026).
- [x] [Settings keyboard and AT-SPI test](shell/test/app-accessibility.py) for search, page selection,
      high contrast and focus return (14 Dec 2026).
- [x] [Software keyboard and AT-SPI test](shell/test/app-accessibility.py) for program and package
      searches, descriptions, focus return and cancelling a sample build review (14 Dec 2026).
- [x] [Office keyboard and AT-SPI test](shell/test/office-accessibility.py) for creating, editing,
      saving and reopening Writer, Sheets and Slides files (14 Dec 2026).
- [x] ~~Keyboard and English Orca on the login and lock screens, shell, Settings, Software and
      office apps~~ (14 Dec 2026). The maintainer confirmed password privacy and all checklist tasks.
- [x] ~~Nothing lost as the shell's parts move out: settings, pins, default apps, documents (5)~~ (signed off by the
      owner, 12 Dec 2026, with the move to Vala and GTK 4).

**Gate B passed on 14 Dec 2026 for the tested Ryzen 7 5700X / Radeon RX 7600 desktop only.**
The maintainer confirmed the applicable checklist, locking and sharing on that machine.
The [automated lock, sharing and accessibility checks](https://github.com/KaiserCS/CrimsonBannerOS/actions/runs/49332621596)
also passed. VirtualBox is recorded separately. Run the full checklist before extending support to another machine.

### C. Everyday work without losing anything

- [x] Writer warns about comments, tracked changes and dynamic fields in DOCX and ODT imports.
      Save requires a new copy when Writer detects these features. [Format tests](utilities/test/writer-unit.vala)
      check the original bytes and [keyboard tests](shell/test/office-accessibility.py) exercise the warning and copy.
- [x] Sheets refuses to open or overwrite multi-worksheet XLSX files, including
      [workbooks with a hidden second sheet](utilities/test/sheets-unit.vala).
- [x] [Native Slides tests](utilities/test/slides-unit.vala) cover editing, saving and reopening
      .rsslides decks with notes, transitions, images, custom dimensions and unknown properties.
      Invalid slide objects, dimensions and image collections are rejected before editing.
- [x] Slides imports and exports [basic OpenDocument presentations](README.md#opendocument-presentations).
      [Round-trip tests](utilities/test/slides-unit.vala) cover text, notes, images, shapes and page size.
      Slides warns about possible losses on import and export and keeps the source file intact.
- [x] Files limits Replace to the conflicts shown before transfer. Cross-drive moves check file
      contents and link targets before deleting the recorded sources. [Regression tests](utilities/test/files-unit.vala)
      cover changed destinations, damaged copies, broken links and archive collisions.
- [x] Software shows recovery steps alongside package diagnostics. [Tests](software/test/unit.vala) cover
      locks, signature failures, low space, network errors and noisy transaction output.
- [x] [Messenger protections and limits](MESSENGER.md) cover identity checks, transport, metadata,
      offline delivery, local plaintext and compromised devices. Local tests cover tampering and file permissions.

**Gate C passed on 15 Dec 2026** for the document features and safeguards listed above.
The [Check workflow](https://github.com/KaiserCS/CrimsonBannerOS/actions/runs/49465587934)
passed at `66c484b`. Supported formats have round-trip tests and imports with known losses
warn before saving a copy. Independent Messenger review remains a follow-up.

Follow the [priorities after 26.12.6](#priorities-after-26126) for release follow-up and the next development work. New dependencies still go through PRINCIPLES.md (3), and fixes go upstream (11).

## Trajectory (historical estimate from November 2026)

Extrapolated from the first eight days and kept for the record; it is not the release schedule.

- **Next two weeks:** the install test and a testing channel (both done), the remaining app passes, a first round of
  hardware: enough for a 26.12.0 to call a beta.
- **One to two months:** Wayland by default, translations' plumbing, the Codeberg mirror (82%), the libre ISO (its
  kernel recipe already builds).
- **Three months and on:** the Mac ISO, accessibility, other contributors: these wait on people and hardware more
  than on pace.

**Writing code isn't the bottleneck; checking it in the real world is.** VMware alone took about two of the eight
days, and that was one virtual machine. Every kind of hardware and every installed system adds that kind of work,
so section 1 comes first: tests like the install test are what let the pace continue safely.

## Reviews

- **31 Dec 2026:** the first monthly review.

## 26.12.6 release handoff

> Moved from [Signing](SIGNING.md) on 21 Dec 2026. 26.12.7 replaced this release before its ISO
> was signed, so the signature described below was never made and the 26.12.4 upgrade check was
> dropped. The steps are kept as a record. Use the [current signing steps](SIGNING.md#installer-iso-signatures).

On 15 Dec 2026 the signed tag `v26.12.6` verified at
`39848bb719bccbff22cc63c3edf1b5db2f7cc290`. Both [Check](https://github.com/KaiserCS/CrimsonBannerOS/actions/runs/49471715653)
and [Installer ISOs](https://github.com/KaiserCS/CrimsonBannerOS/actions/runs/49471715756)
passed the publication gate at `0b944db`. The downloaded ISO matched the
release checksum and the digest in the [Btrfs](https://github.com/KaiserCS/CrimsonBannerOS/actions/runs/49471715756/job/152303307888),
[ext4](https://github.com/KaiserCS/CrimsonBannerOS/actions/runs/49471715756/job/152303307908)
and [publication](https://github.com/KaiserCS/CrimsonBannerOS/actions/runs/49471715756/job/152313722711)
jobs. The detached signature was still outstanding.

From a trusted checkout on the online machine, retrieve the two files into
a fresh directory and compare against the reviewed digest before transfer.

```bash
set -e
tag=v26.12.6
iso=out/crimson-banner-26.12.6-x86_64.iso
test "$(tools/verify-release.sh "$tag")" = 39848bb719bccbff22cc63c3edf1b5db2f7cc290
gh release download "$tag" -R KaiserCS/CrimsonBannerOS -D out \
  -p "${iso##*/}" -p "${iso##*/}.sha256"
(cd out && sha256sum -c "${iso##*/}.sha256")
printf '%s  %s\n' a6ee8ec28189f1a7a37a276a13e8a7b0af400db05d5f18dfcdd895956ac92344 "$iso" | sha256sum -c -
```

Follow [installer ISO signatures](SIGNING.md#installer-iso-signatures) to sign offline,
publish the detached signature and verify a clean download.

On 18 Dec 2026 the [stable database](https://github.com/KaiserCS/CrimsonBannerOS/releases/download/os-x86_64/crimson-banner.db)
had SHA-256 `32f6673aa0e9cd1b3ba76ca00aae02ab44228b157b1b75139b7d76b0310598b2`.
Its signature and the detached signatures of the six 26.12.6-1 packages verified
against the project key ending in `8C5187D4`. The downloaded packages matched
the SHA-256 checksums in that database. The stable channel moves with each update.

The database checked on 15 Dec still contained the 26.12.4 desktop packages.
Test a full upgrade from that version on a disposable installation. Record the
installed versions, reboot and graphical login before closing the task.

## Crimson Online, 22–25 Dec 2026

Moved here from the roadmap on 26 Dec 2026, as it was written there. What is still open is in the
[roadmap](ROADMAP.md#p3--improve-daily-work), and the guides in `browser/` say how each part works now.

- 22 Dec 2026: the window is rebuilt in Vala on `crimson-gtk/`, keeping WebKitGTK and the
  C code behind it, with its tabs in a rack that folds, a tuner for the address and numbered
  presets on a new tab (the owner's decisions), since then a home page of covers to flip through. Open tabs are saved as they change, so they reopen after a crash
  (`browser/test/run-selftest.sh`).
- 22 Dec 2026: it has a runner of its own for [extensions](browser/EXTENSIONS.md), at the owner's decision, until
  WebKitGTK offers one. None ships yet: rules for what's listed and who reviews it are still to be adopted, and the
  runner needs an independent security review first. Developer mode lets anyone load their own (the owner's decision).
- 23 Dec 2026: in developer mode it also runs extensions made for Firefox and Chrome, from a file, with cookies and
  requests among what they may use once the person agrees (the owner's decision). The review has these to cover too.
- 23 Dec 2026: a [store](browser/EXTENSIONS.md#the-store) inside the browser lists 43 that ran without faults, at the owner's
  request, and the home page has a pane of pinned sites beside the way to it. The store's extensions run without developer
  mode, so the review of the runner, and rules for who reviews what's listed, matter more now.
- 23 Dec 2026: in developer mode the store lists 12 more, [experimental](browser/EXTENSIONS.md#experimental-ones), each with
  its known faults (the owner's request). They stop when developer mode is turned off.
- 25 Dec 2026: the runner gained [what those 12 lacked](browser/EXTENSIONS.md#experimental-ones): keys, frames, strict sites, tabs of
  their own, sign-in windows, and clearing the history and the cache (the owner's request). The review has these to cover too.
  Any extension may also use [programs on the computer](browser/EXTENSIONS.md#programs-on-the-computer) that let it, once the
  person agrees (the owner's decision).
- 23 Dec 2026: covers are made of what a page says of itself: its picture, icon, colour and description (the owner's
  request, `browser/src/covers.vala`). A picture is fetched only for a bookmarked or pinned page, without cookies, and
  drawn again in a process apart. **Pictures on Covers** in the menu's settings turns it off and deletes them.
- 23 Dec 2026: a [Library](browser/LIBRARY.md) keeps pages whole on the computer, finds them by any word from the address, and offers
  the copy when a site is gone (the owner's decision, first of the plan for what sets the browser apart). Bookmarked pages are kept too, which can be turned off.
- 25 Dec 2026: pages built by scripts keep their layout, and a kept page's videos are [kept with it](browser/LIBRARY.md#videos), at the owner's request
  (`browser/test/library-test.vala`, `browser/test/run-selftest.sh`). yt-dlp, which some need, is one of the browser's packages by the owner's decision. YouTube's own videos download (the owner's test); that they then play in the copy is still to be confirmed there.
- 24 Dec 2026: sign-ins last after the browser closes. Until then WebKit was never told where to keep cookies, and forgot them all
  (`browser/test/run-selftest.sh`).
- 23 Dec 2026: [shelves](browser/SHELVES.md) of pages, with a note on each, can be signed and given to others as a file (`browser/test/shelf-test.vala`). They hold
  links and notes. Whether they may hold whole copies of pages is a question of copyright for the committee head.
- 24 Dec 2026: [rooms](browser/ROOMS.md) are windows with sign-ins of their own, each in its own colour of glass (`browser/test/room-test.vala`,
  `browser/test/run-selftest.sh`). Sending a site to its room by itself is left for later.
- 24 Dec 2026: Cordon's panel names the [sites a page reaches](browser/blocker/README.md#its-panel), says what each was for where its lists know, and
  can stop one on that site (`browser/test/run-selftest.sh`). Tried with the real engine and lists on a test page.
- 23 Dec 2026: [downloads](browser/DOWNLOADS.md) can be paused, and go on after the network or the browser stops
  (`browser/test/run-selftest.sh`). With Orca, sign-in pages no longer crash, Tab leaves a page, and every page can be read
  (`browser/test/screen-reader.sh`). The crash is WebKitGTK's fault and is [worked round](ACCESSIBILITY.md#crimson-online-with-a-screen-reader):
  it still has to be reported to them. Orca on real hardware is still to be tried.
- 23 Dec 2026: the scale under the address [turns back](browser/DIAL.md) to the tabs that were open earlier, for a week, at the owner's
  request (`browser/test/dial-test.vala`, `browser/test/run-selftest.sh`). Still to be tried on real hardware, with touch too.
- 24 Dec 2026: a key beside the address [passes a page on](browser/PASSING-ON.md) to News, People's Archive or Theater Mode, at the
  owner's request (`browser/test/run-selftest.sh`). A model on the computer can [explain or translate](browser/EXPLAINING.md) the page when it's asked to
  (`browser/test/page-text-test.vala`). Tried with Gemma 4 E2B in a cloud machine. Still to be tried on real hardware, on public sites and with speakers of the languages.
- 23 Dec 2026: it saves [passwords](browser/PASSWORDS.md) in the desktop's keyring, at the owner's decision, and puts one in
  only when it's chosen (`browser/test/run-selftest.sh`, `browser/test/keyring.sh`). The keyring opens with the sign-in password. Still open:
  an independent security review, and trying it on an installed system. Bookmarks and passwords come in from the files other browsers
  export (`browser/test/import-test.vala`). It [fills in names and addresses](browser/ADDRESSES.md) too (`browser/test/form-test.vala`).
- 22 Dec 2026: sites can use [security keys on USB](browser/SECURITY-KEYS.md), through a WebAuthn of our own, at the
  owner's decision, as WebKitGTK has none. Tested with a pretend key (`browser/test/run-selftest.sh`). The owner tried
  a YubiKey with Google on 23 Dec 2026, and it worked. Still open: other makes, and an independent security review.
- 23 Dec 2026: [passkeys can be kept on this computer](browser/SECURITY-KEYS.md#passkeys-on-this-computer) too, in the desktop's keyring (`browser/test/passkey-safe-test.vala`,
  `browser/test/keyring.sh`). Still open: trying them on an installed system with real sites, and the same security review.

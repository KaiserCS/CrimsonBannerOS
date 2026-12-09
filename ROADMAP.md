# Roadmap

Where Crimson Banner OS stands, and what comes next, in order. This is the Digital Infrastructure Committee's plan
(PRINCIPLES.md, 8): the head of the committee is responsible for every item unless the item names someone else.

**How the plan is kept.**
- Items are done in order, and struck through with the date when done, as `PRINCIPLES.md` does.
- An item someone takes on carries their name, and an item with a deadline carries its date: `(head, by 15 Dec 2026)`.
- The plan is reviewed at the end of every month (Reviews, at the bottom): what was done, what slipped and why, what
  changed because of suggestions (PRINCIPLES.md, 9), and what the next month takes on. A review criticises the work
  plainly, the head's own included, and says what will be done differently.

**Current priority:** finishing the conversion (section 5): Settings, then the desktop itself. A fix for a security
hole, lost data or a regression comes before any feature. What follows the conversion is proposed in section 8, for
the head to decide.

## Where it stands (8 Dec 2026, release 26.12.2)

- **Pace:** 607 commits in 21 days (about 29 a day) and twelve releases, 26.11.0 to 26.12.2.
- **Size:** about 37,000 lines of Vala in the GTK 4 programs (`utilities/`), 4,700 in Software, 12,200 in our own
  apps, 1,000 in the login screen; 25,000 lines of C# left in the shell (115 files, the desktop and Settings' last
  panels); 4,800 of C in redstar-comp, 1,550 in redstar-wm and 3,350 in Crimson Online.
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
- [ ] **Rollback:** Btrfs by default in the installer, with a snapshot before each update (snapper) that the boot
      menu can start.
- [x] ~~**ISO size:** 1.76 GiB of GitHub's 2 GiB per file~~ (25 Nov 2026: 1.42 GiB. UEFI boots through GRUB, so the
      boot files are on it once, and the live initramfs no longer carries every GPU's firmware; both menus are now
      booted by CI. Every build prints what takes the room: `.github/scripts/iso-size.sh`.) What's left is half
      firmware and kernel modules, which come compressed already. Past 2 GiB, a release splits the ISO into parts
      with merge scripts (`tools/split-iso.sh`); another host (the Internet Archive) is the next step if that's not enough.

## 2. Real hardware

- [ ] **The hardware checklist** (README: TBD): graphics on the free drivers, a laptop's Wi-Fi, suspend and
      brightness, two monitors, a HiDPI screen.
  - [x] ~~AMD graphics (Mesa)~~: the owner's machine, in daily use, Wayland included (29 Nov 2026).
  - [ ] Intel graphics (Mesa): expected to be fine (the same free driver stack), not yet tried.
  - [ ] A laptop's Wi-Fi, suspend and brightness; two monitors; a HiDPI screen.
- NVIDIA isn't a focus (decided 29 Nov 2026): its driver is proprietary, against PRINCIPLES.md, and wlroots
  supports it least. Nouveau (free) works as far as Mesa does; nothing is done for the proprietary driver.
- [ ] **Wayland by default**, once the hardware checklist passes on it with no fallbacks to X11.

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
  - [ ] Planner sends its proposed quotas to Council and reads the ratified ones back, so decisions live in one
        place.
  - [ ] Signed exports between organisations (the same signature as Planner's reports).
- [ ] **Resources**: what there is to plan with. Raw materials and finished goods, equipment and machines,
      warehouse stock, what's used, requests for more, surpluses and shortages, upkeep schedules. It gives Planner
      real stocks and real capacity.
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
- [ ] **"Tell the committee"**: a suggestion the person writes and sends themselves, from Settings, by Messenger or
      as an issue; nothing is sent unless they send it (PRINCIPLES.md, 9).
- [ ] **Accessibility:** what works with Orca (screen-reader support for Avalonia on Linux is limited), and
      everything reachable from the keyboard.
- [ ] **Docs:** a user guide; a contributor guide (CONTRIBUTING, issue templates). One person carries the project
      now, and that's its largest risk.

## 5. Self-reliance margin

- [ ] **Mirror to Codeberg** (Forgejo, run by a non-profit) with `check.sh` on Forgejo Actions: source hosting and CI
      move from dependent to commons, 14 of 17 (82%), and there's a way out of GitHub.
- [ ] **The old name goes as the code is rewritten** (asked 1 Dec 2026). "Red Star OS" (30 times in 17 files) and
      "Red Star" on its own (about 200 more, mostly comments in the C# shell) are replaced with Crimson Banner OS in
      each part as it moves to Vala, and in the C and shell scripts as they're next touched. Internal names
      (`redstar-*`, `RedStarOS`, `~/.config/redstaros`, app ids) stay, as the project's rules say, unless the head
      decides otherwise: renaming them breaks people's settings and installed sessions.
- [ ] **Off .NET and Avalonia**, step by step. Both layers would become commons: weighted 30 of 32 (94%).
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
  - [ ] The shell's windows, a few at a time, each a program of its own the shell starts (`utilities/`, the shell's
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
          To come: thumbnails in the playlist and a preview picture on the seek bar.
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
          .rsslides format and office design; shell and Studio launch the native program.
    - [x] ~~Sheets~~ (6 Dec 2026, `utilities/`, crimson-sheets): native GTK spreadsheet editor with formulas,
          XLSX/CSV/TSV, formatting, sorting, filters, frozen panes and live embedded charts. Shell and Studio launch
          the native program; the legacy C# editor is removed. XLSX is limited to one worksheet per workbook.
    - [x] ~~Paint~~ (7 Dec 2026, crimson-paint): drawing and shapes, formatted text, selections and the clipboard,
          turning and resizing pictures; the shell and Image Viewer's "Edit in Paint" start it.
    - [ ] Settings. The desktop and Start search open the GTK app with all twenty panels. Wi-Fi, Bluetooth, Displays,
          Printers, Users, Crimson Online, Account, and Software Updates have native controls and link to the in-shell
          panels for actions still being migrated. The desktop opens the in-shell window if GTK Settings or its session
          service is unavailable.
    - [ ] Last, the desktop itself: the taskbar, the Start menu and the panels.
- [ ] **Who pays for each dependency:** fill it in for every row of the table (PRINCIPLES.md, 11).

## 6. Security housekeeping

- [ ] **The signing key** (`19E7 1BAC DC32 A511 D657 F1FA 9EC9 146D 98BE ECA0`): an offline backup, a revocation
      certificate, and signing with a subkey so the main key stays offline.
- [ ] **Signed release tags** (`tools/release.sh` signs when the repository's key is set).
- [ ] **Secure Boot:** document that it must be off for now; shim signing later.

## 7. Put aside, still open

- [ ] **Upgrade test in CI:** install the last release, update to the new one through `[crimson-banner]`, and sign in
      (put aside 25 Nov 2026; the install test covers installing, and updates are tried by hand for now).
- [ ] The libre and Intel Mac ISOs (their recipes are in `iso/`).

## 8. After Vala and GTK 4: depth before breadth

**Proposed 6 Dec 2026, revised 8 Dec 2026; for the head to adopt, change or turn down (PRINCIPLES.md, 8).** Until the
head adopts it, sections 1–7 stand as the plan, and nothing below is a decision.

When the conversion in section 5 is done, the system is one native stack, and the work changes. The people it is for
(PRINCIPLES.md, 10) are trusting it with their organisation's minutes, plans and messages, often on old computers, and
they can't call a vendor when it breaks. For them an update that can be undone, or a document that isn't lost, is
worth more than another app. So the work after the conversion goes in the order below. It gathers what sections 1, 2,
4, 6 and 7 left open and adds nothing to the system's principles; where it repeats an item, the item's number is
given, and that item is struck through when it's done.

**Before anything else:** a fix for a security hole, for lost data or for a regression goes first, during the
conversion too. No feature is worth shipping a known serious fault.

**How urgent:** **P0** blocks a release (safety, security, lost data); **P1** is needed for everyday use; **P2** is
depth, once the ground is sound; **P3** waits for demand.

**Each gate is passed when the head says so**, from the tests and the record of trying it, and is dated here.

### Phase A: a release can always be undone (P0)

- [ ] **Rollback** (1): Btrfs by default in the installer, a snapshot before each update (snapper) that the boot
      menu can start, and the package database, kernel and boot files restored together. A way back for ext4
      installs too. A snapshot is not a backup, and Settings and the docs say so.
- [ ] **Upgrade test in CI** (7): install the previous release from its ISO, update through `[crimson-banner]`,
      reboot and sign in, on ext4 and Btrfs, with sample files, settings and pins kept. A stale or tampered package is
      refused; a broken update is rolled back to a working system. A build is only promoted from `os-testing` to
      releases when this passes.
- [ ] **Recovery without the desktop:** repairing from the live ISO, a broken boot, an interrupted package
      transaction, restoring files from another drive; written so it can be followed from a phone. Low disk space,
      interrupted downloads and power cuts during an update are tried on throwaway virtual machines.
- [ ] **The signing key** (6): an offline backup, a revocation certificate, a subkey for signing releases so the
      main key stays offline, signed tags, and a rehearsed change of key. The key stays on the head's computer and
      never in CI (PRINCIPLES.md, 8).
- [ ] **Reporting a security hole:** a private way to report one (an address, or Messenger), how fixes in
      dependencies are followed and shipped, and a release checklist a person can read. A list of what runs with
      privileges (helpers, services, polkit rules, PAM) and how each is updated; the installer, PAM, polkit and
      package publishing reviewed.
- [ ] **Encrypted disks:** installing to an encrypted disk and recovering one, without weakening the encryption.
      Secure Boot is documented as off for now (6); a signed boot path comes later, and isn't claimed until tested.
- [ ] **Someone else can carry it:** a guide to building on a clean machine, a release and recovery runbook, a
      contributor guide (4), and the Codeberg mirror (5), so neither the code nor its history rests on one person or
      on GitHub. A security-critical change is reviewed by an appointed maintainer once there is one (PRINCIPLES.md, 8).

**Gate A:** CI installs, upgrades from the previous release, refuses a bad signature and recovers from a failed
update; recovery is shown on a real machine; the user's files survive; the key's recovery has been rehearsed; the
runbook is published. A recovery path that hasn't been tried isn't done.

### Phase B: a desktop that holds on real computers (P0 and P1)

Alongside phase A, as hardware is to hand.

- [ ] **The lock screen (P0):** the compositor locks the session itself (ext-session-lock-v1), so a crashed or
      killed locker leaves the screen locked, not open. Tried against input and screen capture while locked,
      switching consoles, plugging in a monitor, suspend and resume. Which programs may capture the screen, control
      the clipboard, fake input or talk to the compositor is written down and kept to.
- [ ] **Real hardware (P0)** (2): a published list of the machines tried and what passed, failed or wasn't tried,
      starting with the old and cheap computers the system is for (PRINCIPLES.md, 10): AMD and Intel graphics on
      Mesa, an old machine with little memory, a laptop, two monitors, a HiDPI screen. Installing, updating, network,
      sound, Bluetooth, USB drives, printing, suspend, brightness, plugging monitors in and out. NVIDIA's proprietary
      driver stays out (2).
- [ ] **Screen sharing asks first (P1):** the portal shows which screen or window will be shared and waits for the
      person to choose, in place of today's picker-less workaround; nothing is shared while the session is locked.
      File choosers and permissions tried with Flatpaks.
- [ ] **Wayland's standard protocols (P1):** layer shell, fractional scaling, input methods, touchpad gestures and
      touch, with GTK, Qt and Xwayland programs (clipboard, drag and drop, full screen, snapping, workspaces).
- [ ] **Displays and input (P1):** each monitor's scale and place, remembered when a laptop is docked again, a
      change that reverts itself unless kept, keyboard layouts and pointer settings. Tablets, VRR, colour management
      and HDR later.
- [ ] **Accessibility (P1)** (4): Orca across the GTK programs, names and focus order, everything from the keyboard
      (the login screen, the shell, Settings, Software, the office apps), high contrast, larger text, less motion,
      and locking and unlocking without a mouse. Tried with Orca itself, not assumed.
- [ ] **Nothing lost in the move (P1)** (5): settings, app ids, default apps, notifications, pins, workspaces and
      documents carried over as each part of the shell becomes its own program.
- [ ] **How light it is (P1):** memory at idle, time to sign in and to start each app, on the old machine above,
      measured here and published with how it was measured. Nothing is sent anywhere to measure it
      (PRINCIPLES.md, 5).

**Gate B:** the hardware list passes for the machines we say are supported; the lock screen and screen-sharing tests
pass; the essentials work from the keyboard and with Orca; a day's work survives suspend and plugging monitors in.
Then Wayland becomes the default (2), with X11 kept as a way back while it's supported.

### Phase C: everyday work, nothing lost (P1)

The apps we have, made dependable before any more are added. Documents are kept in public formats, through community
libraries where they fit; no new format or engine just to have our own (.cbdoc and .rsslides are kept readable).

- [ ] **Files:** copies that are cancelled, interrupted or run out of room; permission errors, name clashes,
      links, very large folders, a network folder that drops. A moved file stays where it was until the copy is
      checked; nothing is overwritten without asking.
- [ ] **Software:** a history of what was installed and why something failed, in words a person can act on;
      conflicts, disk space, signatures, and the way back (phase A). Where a program comes from, its licence and
      what it may do, shown for Arch, the AUR, Flatpak and AppImage. An AUR recipe is someone else's code: shown
      first, built without privileges. Free licences only, as decided (3 Dec 2026).
- [ ] **Settings:** every page tried end to end; network and VPN, sound, power and the lid, printing, Bluetooth,
      disk health. The panels still handed to the shell's own window (5) moved over. Diagnostics a person can read
      and save, and send only if they choose (PRINCIPLES.md, 5, 9). Passwords kept by a standard local secret service
      after a dependency review (PRINCIPLES.md, 3), not a vault of our own.
- [ ] **Writer:** saving as Word or OpenDocument drops comments, tracked changes and fields today. First: say so
      before saving, and keep the original. Then round-trip tests from documents made in LibreOffice and Word
      (tables, pictures, styles, page layout), and only then comments, tracked changes, fields, footnotes and
      contents. Recovery after a crash, printing and PDF checked.
- [ ] **Sheets:** an XLSX with several sheets is refused rather than cut down, and stays refused until workbooks
      have several sheets, with formulas across them. Then ODS, print ranges, named ranges, validation and
      conditional formatting; pivot tables later.
- [ ] **Slides:** unit tests for its model, as Sheets has; ODP first, then PPTX, each saying what it can't keep;
      rendering, notes and PDF checked against reference files. Then master slides, alignment tools and a presenter's
      view on a second screen. An imported file is never overwritten with less than it had.
- [ ] **Crimson Online:** private windows kept apart, site permissions that can be seen and taken back, TLS,
      safe downloads, following WebKitGTK's security updates, recovery after a crash. No engine or extensions of our
      own; other browsers stay a click away in Software.
- [ ] **Messenger:** what it protects against and what it doesn't, written down: how contacts are verified, how
      keys are made, replaced and revoked, what Yggdrasil's peers can see. Reviewed by someone qualified from outside
      the project where possible; forward secrecy assessed and not claimed until it's there. Then files, groups and
      recovery, with sizes limited.

**Gate C:** documents we say we support round-trip without loss in the tests; anything else is refused or warned
about before it's written; interrupted copies and updates recover; what Crimson Online and Messenger don't do is
written down. The apps don't need every feature LibreOffice has; LibreOffice stays easy to install.

### Phase D: working together (P2)

- [ ] **The desktop's shared parts:** search, default apps, notification history, passwords and file sharing
      between apps, on freedesktop and D-Bus interfaces rather than private ones. Search indexes only folders the
      person picks, and they can leave any out or clear it.
- [ ] **The office apps together:** copy and paste of tables, text and pictures between them, templates, recent
      files through Studio, the same printing and crash recovery.
- [ ] **Planner and Council** (3b): quotas to Council and ratified ones back, signed exports between
      organisations, versioned file formats checked on import, encrypted plan files; tried with made-up data before
      real use. Decisions stay with people; the programs advise. Resources, Production, Accounts and Labor follow in
      the order agreed (3b), Labor under PRINCIPLES.md, 12.
- [ ] **Depth where it's asked for:** Music's CD copying and playlists, Video's seek previews, Calendar's ICS files
      and repeating events, Atlas's routes, People's Archive's search and notes; what people ask for first (9).
- [ ] **Translations** (4): once the system is past beta (PRINCIPLES.md, 10), the plumbing, then long labels,
      plurals, local formats and right-to-left text.
- [ ] **A user guide** (4), tested troubleshooting, the hardware reports, and suggestions answered as section 9 of
      PRINCIPLES.md asks; each monthly review says what changed because of them.

**Gate D:** someone can do a day's organising offline across several apps (minutes in Council, a plan in Planner,
a letter in Writer), pass the records on as files, restore their data, and do it all from the user guide. Tried by
comrades outside the committee where possible, not only on the head's machines.

### Phase E: more, when it's asked for (P3)

- [ ] The libre and Intel Mac ISOs (7), once there's hardware to test them on and someone to keep them up; not
      published as supported without install, update and recovery tests.
- [ ] Larger office, media and compositor features when people ask for them and someone can maintain them. No new
      app to fill a category, and no new rewrite.
- [ ] The exceptions reviewed on their dates (PRINCIPLES.md, 7), and fixes sent upstream (11).

### How the work is done in these phases

- Before starting an item, check what's already there: some items are about testing what exists, not building it.
  Each item gets who is doing it, what it covers and the test that shows it's done.
- `./check.sh` is the authority (PRINCIPLES.md, 4); a skipped test isn't a pass. Each fault that's reproduced gets
  a test, with made-up data, never a person's own.
- No release with a known P0 fault, a failed check or no way back. Release notes say what wasn't tested.
- A new dependency goes through PRINCIPLES.md's checks: its row, who controls it, the FSF's view, and the score
  staying at or above 75%.
- Until gates A and B pass, about half the time goes on reliability, security and hardware, a quarter on fixing the
  apps we have, a fifth on interoperability and accessibility, and the rest on docs and review; none on new apps.
  These are proportions to aim at, reviewed each month, not measured.
- **First, after the conversion:** (1) snapshots and recovery, (2) the upgrade test and rollback in CI, (3) the
  signing key and the security review, (4) the compositor's lock and screen sharing, (5) real hardware, (6) nothing
  lost in the move, and accessibility. Office formats and other features follow, unless a fix for lost data or a
  security hole interrupts.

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

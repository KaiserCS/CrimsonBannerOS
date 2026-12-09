# Roadmap

Where Crimson Banner OS stands, and what comes next, in order. This is the Digital Infrastructure Committee's plan
(PRINCIPLES.md, 8): the head of the committee is responsible for every item unless the item names someone else.

**How the plan is kept.**
- Items are done in order, and struck through with the date when done, as `PRINCIPLES.md` does.
- An item someone takes on carries their name, and an item with a deadline carries its date: `(head, by 15 Dec 2026)`.
- The plan is reviewed at the end of every month (Reviews, at the bottom): what was done, what slipped and why, what
  changed because of suggestions (PRINCIPLES.md, 9), and what the next month takes on. A review criticises the work
  plainly, the head's own included, and says what will be done differently.

**Current priority:** section 5 remains the conversion plan; section 8 sets the post-conversion order. Open P0 safety, security and data-loss defects take precedence over feature work throughout.

## Where it stands (25 Nov 2026, release 26.11.3)

- **Pace:** 148 commits in the first 8 days (about 18 a day) and four releases, about one every two days.
- **Size:** about 48,000 lines of C# in the shell (47 windows), 4,100 lines of C in redstar-comp, 1,350 in
  redstar-wm and 3,600 in Crimson Online; 186 automated tests.
- **A distribution now:** an installer ISO, signed updates for installed systems (`[crimson-banner]`), its own
  login screen, its own branding, and one look across the shell, in light and dark.
- **Self-reliance:** 14 of 17 layers ours or community commons (82%), against a floor of 75%; weighted by what
  rests on each layer, 24 of 32 (75%), with no margin (corrected 27 Nov 2026: this said 13 of 17).
- **Tested on:** a VMware virtual machine and CI's emulated machines (QEMU). Not yet on real hardware.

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
    - [x] Paint (crimson-paint): raster drawing and shapes, formatted text, clipboard and selection editing,
          image transforms, and native shell launch including Image Viewer's Edit in Paint action.
    - [ ] Settings. The native GTK 4 entry point (crimson-settings) offers desktop preferences and searches the
          shell’s settings directory. Appearance, Desktop & Taskbar, Accessibility, Sound, Games and Date & time
          now open as native pages. Wallpapers opens its existing native app. Power & battery and Diagnostics
          have native controls and still link to their detailed shell pages. Sound, Games, Date & time and
          the diagnostics snapshot remain accessible when the shell is offline.
      The other destinations retain their GTK panels and links to advanced shell actions.
      Remaining work before retirement:
      - [ ] Keep the searchable two-pane GTK window. Give each page a stable ID and route Start search, taskbar,
            desktop menus, Quick Settings and notification actions to that page in the running GTK instance.
            Keep the page directory available locally when the shell is offline.
      - [ ] Finish Appearance, Desktop & Taskbar, Accessibility, Power & battery and Diagnostics, by
            verifying fonts, pointers, pinned apps and assistive tools on an installed desktop and porting power
            profiles, graphics information and log export.
      - [ ] Move Wi-Fi & Network, Sound, Bluetooth, Displays and Printers into GTK. Cover saved connections,
            device selection, pairing, queues and missing services. Preserve the 15-second display rollback on
            X11 and redstar-comp; verify keeping, reverting and timing out on both.
      - [ ] Move Default apps, Startup apps, Date & time, Region & keyboard, Account, Users and Crimson Online.
            Preserve existing profiles, per-user overrides, authorisation and child-account restrictions.
            Software Updates must cover package channels and the AppImage update path, with Software handling
            the package transaction.
      - [ ] Verify all 20 destinations with existing user data and with the legacy window excluded from the
            build. Exercise keyboard navigation, high contrast, offline use, absent hardware and denied actions.
            Replace legacy window tests with GTK interaction and shell routing tests, then remove SettingsWindow,
            its Avalonia pages and the legacy OpenSettingsPage handler. Keep the shell services shared by other apps.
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

## 8. After Vala and GTK 4: depth before breadth (6 Dec 2026)

The conversion in section 5 gives us one native desktop stack. It is not the end of the work. The next job is
to make the system dependable for the people who install it, keep their documents on it and rely on it to do
their work. A new app is less valuable than an update that can be undone or a document that is not lost.

This is the proposed order of work after the conversion. It consolidates the unfinished work in sections 1–7
without erasing the history or changing the decisions already recorded there. The phases below govern the
order of that work; they are milestones, not promises of dates or claims that features are already done.
Security fixes, regressions and anything that can cause loss of data take precedence even during the conversion.
No expansion of the supported hardware or application feature set is worth knowingly shipping a serious defect.

**Priority:** P0 = release-blocking safety and reliability; P1 = essential everyday usability;
P2 = useful depth once the foundations are sound; P3 = later or dependent on demonstrated demand.

### Phase A — Recoverable systems and trustworthy releases (P0)

First finish what sections 1, 6 and 7 already identify. A release must be recoverable without reinstalling.

- [ ] **Update and rollback** (1): use a supported Btrfs subvolume layout, automatic pre-update snapshots
      and a documented boot-menu recovery path. Keep the package database, kernel, initramfs and boot files
      consistent with the restored system. Provide a clear recovery path for ext4 installations too. Snapshots
      are not backups; do not imply that they protect against drive failure.
- [ ] **Upgrade tests** (7): install the previous supported release from its ISO, update through the real
      signed repository path, reboot and sign in. Test ext4 and Btrfs, preserve sample user files, settings,
      app data and launchers, and check that stale or tampered packages are refused. Exercise a failed
      transaction and a deliberately broken update, then prove rollback restores a usable system.
      Make these checks mandatory before promoting a build from testing to releases.
- [ ] **Recovery and backup:** document live-USB repair, broken boot recovery, package transaction recovery
      and restoring user files from a separate drive. Make recovery understandable without a working desktop.
      Test low disk space, interrupted downloads and loss of power during updates in disposable test systems.
- [ ] **Signing-key continuity** (6): an offline backup and revocation certificate, a release-signing subkey,
      signed tags, a tested key rotation and emergency trust recovery procedure. Keep private signing material
      out of CI; follow PRINCIPLES.md, 8, for custody and future delegation.
- [ ] **Release and security process:** publish supported release/update expectations, a private route for
      reporting vulnerabilities, a procedure for triaging and fixing upstream security issues, and a
      human-readable release checklist. Keep an inventory of privileged helpers, services, dependencies
      and their update paths. Review the installer, PAM, polkit, package publishing and repository trust.
- [ ] **Disk encryption and boot security:** test encrypted installation and recovery where supported;
      verify that recovery does not weaken encryption. Document the Secure Boot limitation now (6);
      implement and validate a supported Secure Boot path later, without claiming support before testing.
- [ ] **Maintenance capacity:** write a clean-machine build guide, release/recovery runbook and contributor
      guide; make the test and issue-reporting instructions usable by someone other than the head. Set up
      a restorable repository mirror and backup under the existing dependency and hosting decisions (5).
      Arrange independent review of security-critical changes when an appointed maintainer is available.

**Gate A:** CI proves installation, N-1 upgrade, rejection of bad signatures and recovery from a failed update;
a physical or separately booted test system demonstrates recovery; user data survives; key recovery is rehearsed;
release/recovery instructions are published. Do not call an untested recovery path complete.

### Phase B — A trustworthy desktop on real hardware (P0/P1)

Work on this alongside Phase A where hardware is available. No new desktop features should hide defects in
the input, display, authentication or session layers.

- [ ] **Lock-screen security (P0):** review the existing lock implementation and add compositor-enforced
      session locking (ext-session-lock-v1 or an equivalent demonstrably fail-closed boundary). Test
      unauthorized input and capture while locked, VT switches, output hotplug, suspend/resume and a crashed
      locker. A shell overlay alone is not a security boundary. Review access to capture, clipboard-control,
      virtual-input and compositor IPC interfaces; document the intended client trust model and constrain
      privileged operations.
- [ ] **Real hardware matrix (P0)** (2): publish tested machines and outcomes for AMD and Intel Mesa graphics,
      an older low-memory machine, a laptop and a dual-monitor/HiDPI setup. Exercise install, reboot, updates,
      networking, audio, Bluetooth, removable storage, printing, suspend/resume, brightness and external
      monitor hotplug; record actual pass/fail/untested results, not inferred compatibility.
      Keep the existing NVIDIA and firmware policy; do not promise proprietary-driver support.
- [ ] **Wayland interoperability (P1):** implement and test Layer Shell, fractional scaling, text-input/input
      method integration, touchpad gestures and touch input as applicable. Audit protocol support against
      the compositor's existing globals and tests. Keep Xwayland applications working; test clipboard,
      drag-and-drop, window activation, full screen, snapping and workspace behavior with GTK and Qt clients.
- [ ] **Portals and permissions (P1):** replace the current picker-less screen-sharing workaround documented
      in the portal implementation with explicit, consent-based output selection; add window sharing where
      supported. Validate PipeWire capture, sandbox file choosers, portal permission behavior and Flatpak
      interoperability. Verify that a locked session cannot leak screen contents.
- [ ] **Display and input (P1):** independent monitor scaling and placement, remembered docking profiles,
      confirmation/revert for display changes, safe hotplug, keyboard layouts, input device settings and
      reliable pointer behavior. Tablet support, VRR, color management and HDR are later work.
- [ ] **Accessibility (P1)** (4): Orca/AT-SPI across the native stack, accessible names and focus order,
      keyboard-only use of login, shell, Settings, Software and office apps, high contrast, text scaling,
      reduced motion, and an accessible way to lock and unlock. Test with actual assistive technology.
- [ ] **Native migration regression check (P1)** (5): retain existing settings, app IDs, default applications,
      notification behavior, taskbar pins, virtual desktops, clipboard and user documents when the shell
      and Settings change. Test native and third-party applications under both supported session types.
- [ ] **Performance baseline (P1):** record idle RAM, login and app startup times, CPU usage and compositor
      frame behavior on the hardware matrix. Publish the conditions and before/after measurements; improve
      regressions rather than claiming a performance advantage without measurements.

**Gate B:** the hardware checklist passes for the supported configurations, lock and portal security tests pass,
keyboard-only and screen-reader essentials work, and daily desktop workflows survive suspend/resume and
hotplug. Only then make Wayland the default (2); retain the X11 recovery path while it is supported.

### Phase C — Daily work without loss of data (P1)

Make existing native apps dependable before adding more of them. Use public formats and established free
software libraries where practical; do not create another format or engine just to own it.

- [ ] **Files:** exercise interrupted and cancelled copies, low space, permission errors, collisions, symlinks,
      large directories, remote disconnects and undo. Preserve the source until a move is verified. Improve
      conflict choices, resumable transfers where supported, checksum verification, and backup integration.
      Validate SMB/SFTP/removable drive behavior and credential handling; never silently overwrite a file.
- [ ] **Software:** transaction history and actionable failure explanations, dependency conflicts, disk-space
      checks, signature and integrity verification, recovery guidance and update/rollback integration.
      Show source, trust, licence and permissions clearly for Arch, AUR, Flatpak and AppImage; treat AUR
      recipes as untrusted code, avoid privileged builds and review installation scripts. Respect the
      existing free-software-first decision; do not quietly change it.
- [ ] **Settings and shared services:** validate the existing pages end to end; complete essential network,
      VPN, sound routing, power/lid behavior, printing, Bluetooth, disk health and diagnostics workflows.
      Provide usable error messages and exportable, user-reviewed diagnostic reports; no automatic upload.
      Use a standard local secret-service provider for credentials after dependency review; do not create
      a new password vault unnecessarily.
- [ ] **Writer — format safety first:** the exchange-format implementation presently reduces or omits
      unsupported features including comments, tracked changes and fields. Warn before a lossy save,
      retain the original, and add round-trip fixtures for Word/LibreOffice documents, tables, images,
      styles and page layout. Then deepen comments, tracked changes, fields, footnotes, contents and
      section formatting. Verify crash recovery and print/PDF output.
- [ ] **Sheets — workbook model first:** XLSX currently rejects multiple worksheets rather than silently
      dropping them; preserve that protection until multi-sheet workbooks, sheet management and cross-sheet
      formulas are implemented. Test references, recalculation, styles, charts, errors and round-trip fidelity.
      Add ODS, print ranges, named ranges, data validation and conditional formatting next; pivot tables
      and solver functions come after the workbook model is stable.
- [ ] **Slides — exchange formats first:** keep existing .rsslides files readable, add ODP and PPTX import/export
      with explicit handling of unsupported content, and verify rendering, notes and PDF export against
      reference fixtures. Then add reusable layouts, master slides, alignment tools and dual-screen presenter
      mode. Avoid lossy overwrite of imported files.
- [ ] **Crimson Online:** audit private-window isolation, site-permission persistence and revocation, TLS
      handling, download safety and WebKitGTK update cadence. Improve crash/session recovery, cookie and
      storage controls, accessible permission prompts and optional keyring-backed autofill. Keep established
      browsers available; do not build a rendering engine or attempt extension parity.
- [ ] **Messenger — safety before expansion:** document the threat model, identity verification, trust
      assumptions, key lifecycle, offline holding and metadata exposure. Review the protocol with someone
      qualified and independent where possible; test authentication, replay rejection, malformed messages,
      key revocation, storage protection and delivery after disconnect. Assess forward secrecy explicitly;
      do not claim it or audited security without evidence. Only then expand attachments, group messaging
      and encrypted recovery using reviewed primitives, with size limits and safe file handling.

**Gate C:** regression fixtures show that supported documents round-trip without unintended loss; unsupported
content is refused or warned about before writing; interruption and recovery tests pass; core file and software
operations are reliable; browser and Messenger limitations are documented. Native applications need not match
every competing feature to be useful. Keep LibreOffice and other established alternatives easy to install.

### Phase D — Integration and sustained use (P2)

- [ ] **Shared desktop infrastructure:** strengthen existing search, MIME/default apps, notification history,
      credential access, file-open/share actions and configuration migration. Prefer documented D-Bus and
      freedesktop interfaces to app-specific private coupling. Index only local, user-selected content;
      offer exclusion and deletion controls.
- [ ] **Office integration:** standard copy/paste of tables, text and images, template reuse, links between
      documents, recent files, consistent printing and shared crash-recovery behavior.
- [ ] **Existing organizational applications (3b):** finish Council/Planner signed-record interchange and
      ratification round trips, versioned schemas, import validation, conflict handling and encrypted
      plan storage; test with synthetic data before real use. Keep these tools advisory and decisions
      human-controlled. Any later Resources, Production, Accounts or Labor work stays in the previously
      agreed order, subject to the earlier gates and PRINCIPLES.md, 12.
- [ ] **Useful application depth:** prioritize Music's CD ripping and playlists, Video's subtitle controls
      and seek previews, Calendar's ICS interchange and recurrence, Atlas's offline routing, and People's
      Archive's search and annotations, guided by real use. Validate the existing features first.
- [ ] **Internationalization (4):** once past beta, introduce translation plumbing and test non-English text,
      pluralization, locale-aware formats, long labels and right-to-left layouts. Input-method and
      accessibility work in Phase B need not wait for translated interface strings.
- [ ] **Documentation and feedback (4):** publish a user guide, tested troubleshooting paths, hardware reports
      and a simple voluntary feedback process. Record what changed because of feedback in the monthly review.

**Gate D:** a user can complete representative offline work across several apps, move records through documented
formats, restore their data and reproduce the workflow from the user guide. Record feedback from independent
testers where available, not only the maintainer's own machines.

### Phase E — Selective expansion (P3)

- [ ] Review the deferred libre and Intel Mac images (7) against hardware access, maintenance capacity and
      their documented limitations. Do not publish them as supported without install, update and recovery tests.
- [ ] Consider advanced office, multimedia and compositor features only when there is demonstrated demand and
      a maintenance plan. Do not start a broad new rewrite or add a new application merely to fill a category.
- [ ] Revisit dependency and hosting exceptions on their existing review dates; update layer scores and
      dependency records when the facts change (PRINCIPLES.md). Upstream fixes where appropriate.

### How the next releases are accepted

- Before starting an item, check what is already implemented; some entries are verification or hardening,
  not claims that the feature is entirely absent. Write an issue or a testable work item with a responsible
  person, scope, acceptance tests and any dependency decision.
- Use `./check.sh` and the relevant component tests for every change. A skipped test is not a pass.
  For release gates, CI must execute all required jobs; record manual hardware and security checks separately.
  Add regression tests for each reproduced failure, and use synthetic fixtures without personal data.
- Do not promote a release with a known unresolved P0 defect, failed required check or missing recovery
  path for its supported configurations. Document P1 limitations in release notes and state what was not tested.
  An emergency security update needs a narrowly scoped risk assessment and recovery plan, not a silent bypass.
- Prefer one bounded change with tests to several speculative features. Keep local/offline builds, GPL licensing,
  no telemetry, dependency accounting and the self-reliance floor in PRINCIPLES.md.
- Suggested use of development capacity until gates A and B pass: roughly half on reliability/security and
  hardware, a quarter on existing app correctness, a fifth on interoperability/accessibility, and the remainder
  on documentation and review. No separate new-app allocation during this period; revisit at the monthly review.
  These are planning proportions, not measured effort or a commitment to deadlines.
- At each monthly review, record completed acceptance tests, regressions, remaining P0/P1 issues, known
  unsupported configurations, user feedback and the next gate. The existing head/committee decision process
  remains in force. Do not infer approval for an exception, dependency or governance change from this plan.

**First work queue after conversion:** (1) update snapshots and recovery design, (2) N-1 upgrade and rollback
CI, (3) release-key continuity and security review, (4) fail-closed compositor locking and portal/capture review,
(5) physical hardware validation, (6) migration regression and accessibility checks. Office interchange and
other feature work follow unless a data-loss or security fix must interrupt the queue.

## Trajectory (historical estimate from November 2026)

Extrapolated from the first eight days; retained for context, not the current release schedule. The gates in section 8 take precedence.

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

# Principles: self-reliance

Crimson Banner OS (formerly Red Star OS) takes its line from Marxist-Leninist thought, specifically the principle of **self-reliance**. A
desktop is a means of production: the people who use it do their work through it, so who owns it and who controls
the layers beneath it are not side questions. Whoever controls the base layers can set the terms for everything built
on them. The project therefore aims to hold its own base, to keep what it produces as collective property, and to know
exactly where it still depends on others and how it would stop.

These principles govern decisions about the code, its dependencies, its tools and its infrastructure. They don't
replace engineering judgement. They decide between options when judgement leaves more than one open.

## 1. The work is collective property

- All original code is **GPL-3.0-or-later**. Copyleft keeps the collective work from being enclosed: anyone may
  use, study, change and share it, and no one may take it private.
- No contributor licence agreements and no proprietary or "enterprise" editions. Contributions stay in the commons on
  the same terms as everything else.

## 2. Control the base

- Own the layers that govern the rest. The project already holds its compositor (redstar-comp), and its desktop
  needs no X11: programs written for X11 run through Xwayland. Further work goes downward where that buys independence: the
  layers other parts can't do without come first.
- Between dependencies that do the same job, prefer the one governed by a community, a public body or a non-profit
  foundation over one a single corporation controls. Prefer copyleft over permissive licences, and permissive over
  proprietary. Proprietary dependencies aren't accepted.

## 3. Every dependency is accounted for

Each dependency is recorded below with who controls it and the way out. A new dependency goes into this table in the
same change that adds it, or it doesn't go in.

| Dependency | Used for | Controlled by | Licence | Status and way out |
|---|---|---|---|---|
| Linux, Mesa, libdrm | the base system | community (Linux Foundation, freedesktop.org) | GPL-2.0, MIT | foundation; accepted |
| Arch Linux (its packages, pacman, makepkg, repo-add, archiso) | the distribution base: the system Crimson Banner installs on, its package manager and the tools that build and publish our packages | the Arch Linux team, a volunteer community with its own governance; an associated project of Software in the Public Interest (non-profit) since 2011 | GPL-2.0-or-later (pacman, archiso); each package under its own licence | **commons, chosen 20 Nov 2026** over Debian (too far behind for wlroots 0.20 and .NET 8), Guix System (needs Linux-libre; .NET isn't packaged) and the company-run bases (Fedora, Ubuntu, openSUSE). Our packages are plain PKGBUILDs (`packaging/arch`) in our own signed repository (`tools/repo.sh`), so they aren't held by Arch's servers. Way out: Parabola (FSF-endorsed) and every other pacman-based system read the same PKGBUILDs. **13 Dec 2026, the head's decision:** pacman stays; a package manager of our own (as Solus made eopkg) was considered and declined, as it adds upkeep, not self-reliance. Arch's packages are to reach installed systems through a tested snapshot of our own (ROADMAP, 5). |
| GnuPG | signing our packages and repository; Software checks our catalogue's signature with gpgv | GNU project | GPL-3.0-or-later | accepted (commons) |
| archiso | building the installer ISOs (`tools/iso.sh`, `iso/profile`) | Arch Linux community | GPL-3.0-or-later | **commons** (22 Nov 2026). Our profile is a plain folder in the repository. Way out: any live-image builder (Parabola's is a fork of it) |
| Calamares, ckbcomp | the advanced installer on the ISOs since 14 Dec 2026 (next to another system, partitions by hand, encryption; our own `installer/` does the whole-disk install), with our own configuration and branding (`iso/calamares`); ckbcomp turns keyboard layouts into console keymaps for it | the Calamares community (on Codeberg); Debian's installer team (ckbcomp) | GPL-3.0-or-later; GPL-2.0-or-later | **commons** (22 Nov 2026), built by us from release tarballs (`iso/pkgs`), Calamares with one patch of ours for KPMcore 26.12's file system names (`kpmcore-names.patch`, 12 Dec 2026; to drop once Calamares fixes it). Neither is in Arch's repositories. Its GeoIP lookup, network check and log upload are off, so installing sends nothing anywhere. Way out: archinstall (Arch, GPL-3.0), or an installer of our own |
| Timeshift and rsync | optional system recovery on ext4, including from the live ISO; rsync also copies the live system to the disk in our installer (`installer/crimson-install-system`), and makes Backup's backups of the home folder (`utilities/src/backuprun.vala`: plain dated folders, unchanged files hard-linked) | Linux Mint and the rsync project | GPL-2.0-or-later and GPL-3.0-or-later | accepted (commons). The hook can be disabled and the rsync snapshots remain readable. |
| GRUB, gptfdisk, dosfstools, e2fsprogs, btrfs-progs, xfsprogs, efibootmgr, util-linux | `installer/crimson-install-system`: dividing the disk (sgdisk), making its file systems, and the boot menu (GRUB, for BIOS and UEFI). Calamares ran the same tools through KPMcore | GNU project (GRUB); Linux and freedesktop.org community maintainers (gptfdisk is one maintainer's, Rod Smith's) | GPL-3.0-or-later (GRUB, dosfstools), GPL-2.0 (the rest) | accepted (commons), 14 Dec 2026. All free software in Arch and in the FSF's free distributions (Parabola, Trisquel). Way out: sfdisk (util-linux) instead of sgdisk; systemd-boot or Limine instead of GRUB on UEFI |
| Python 3 | recovery settings, build and test scripts | Python Software Foundation | PSF-2.0 | accepted (commons). The recovery helper can move to Vala with JSON-GLib. |
| pyalpm | Installed sizes for update space checks | Arch Linux community | GPL-3.0-or-later | accepted (commons). The helper can move to the native libalpm API. |
| Linux-libre | the kernel of the libre ISO | FSFLA (Free Software Foundation Latin America) | GPL-2.0-only | **commons** (22 Nov 2026), built by us from the FSFLA's signed release with Arch's patch and configuration (`iso/pkgs/linux-libre`), so all three ISOs run the same kernel version. Way out: Parabola's build |
| t2linux: linux-t2 and its patches, t2fanrd, apple-t2-audio-config, apple-bcm-firmware-fetcher; tiny-dfr (Asahi Linux) | the Mac ISO: keyboard, trackpad, audio, fans and Touch Bar on T2 Macs, and copying their Wi-Fi/Bluetooth firmware from macOS | the t2linux community; the Asahi Linux community | GPL-2.0, GPL-3.0, MIT | **commons** (22 Nov 2026), built by us from their recipes kept in `iso/pkgs`, with every git source pinned to a commit. Their own package repository is unsigned, so we don't use it. Way out: mainline Linux, as more of the T2 patches go upstream |
| Non-free firmware and drivers: linux-firmware, AMD and Intel microcode, sof-firmware, Broadcom wl | the Linux and Mac ISOs only: Wi-Fi, graphics, sound and CPU fixes on most hardware; wl for the Wi-Fi of older Macs | the hardware makers, packaged by Arch | proprietary (redistributable) | **an exception, by decision (22 Nov 2026).** The owner chose it so the hardware works; it is the one place Crimson Banner ships non-free code. The libre ISO carries none of it (`tools/iso.sh` checks every build), and T2 Macs' Wi-Fi firmware is copied from the Mac's own macOS, never shipped. Way out: free firmware as it appears, and the libre ISO |
| greetd (and agreety) | the login screen's base: it starts on the console, signs people in through PAM and starts their desktop; Crimson Banner's own login screen runs on it, and agreety is its text fallback | community project (kennylevinsen and contributors) | GPL-3.0-or-later | **commons** (21 Nov 2026), replacing SDDM (KDE community, GPL-2.0). Way out: any display manager; `crimson-greeter-setup disable` returns to the previous one |
| Flatpak | Software's Flatpak tab: installing, updating and running Flatpaks (its own `flatpak` command) | freedesktop.org community | LGPL-2.1-or-later | **commons, optional** (21 Nov 2026): nothing needs it to build, test or run; Software offers to install it. Way out: the AppImage tab and our own catalogue don't use it |
| Flathub | where most Flatpaks come from; Software reads its AppStream catalogue from disk, not a web API | the Flathub team, a GNOME Foundation program (non-profit) with KDE e.V. | the catalogue is CC0; each program has its own licence | **accepted, optional, marked** (21 Nov 2026): Flathub also carries non-free programs; Software lists free software first and marks the rest (owner's decision, 3 Dec 2026; until then, free software only). Hosted, but nothing needs it to build, test or run. Way out: any other Flatpak remote, or our own |
| AppImageHub and AppImage | Software's AppImage tab: the community's list of AppImages (appimage.github.io), and each project's own GitHub release for the download | the AppImage community (AppImageHub is served from GitHub Pages) | MIT (AppImage's tools); each program has its own licence | **accepted, optional, filtered** (21 Nov 2026): not-free programs aren't listed; a download must match its release's checksum and be a real AppImage. Way out: adding an AppImage file you have, and our own catalogue |
| Our own software catalogue and apps repository | Software's Crimson Banner tab: `apps/`, published by `tools/publish-app.sh` as a signed catalogue (`catalog.json` + `.sig`) and the signed `[crimson-banner-apps]` pacman repository, on two GitHub releases kept up to date in place ("apps", "apps-x86_64") | us | GPL-3.0-or-later; programs must be free software | **ours** (21 Nov 2026). Signed with the project's key, which stays on the owner's computer; the shell checks the catalogue with gpgv against the public key it ships with (`software/crimson-banner.gpg`), keeps the last good one and has the one it was built with, so it works offline. Way out: `--local` writes the same files to a folder any web server can serve; `CRIMSON_CATALOG_URL` (Software) and `CRIMSON_APPS_SERVER` point at it |
| Our own update repository | Installed systems' updates: `tools/publish-os.sh` builds each release's packages from its tagged commit, signs them with the project's key and publishes the `[crimson-banner]` pacman repository on a GitHub release kept up to date in place ("os-x86_64"); `crimson-repo enable os` (run by the installer) trusts the key and adds it to pacman.conf | us | GPL-3.0-or-later | **ours** (25 Nov 2026). The key (`8BCEA98FE6BB214480D13B7B566DCBDB8C5187D4` since 12 Dec 2026; the first, `19E71BACDC32A511D657F1FA9EC9146D98BEECA0`, was lost when the owner's computer was wiped and is retired) stays on the owner's computer (owner's decision, 25 Nov 2026: no signing in CI). Way out: `--local` writes the same signed folder for any web server, a USB stick or file://; `CRIMSON_OS_SERVER` points installed systems at it |
| Public-domain book sources: Project Gutenberg (its catalogue file and PGLAF's mirror), Wikisource with WS Export, the Marxists Internet Archive | People's Archive (`apps/archive`) finding and downloading free books, only when a person searches or downloads | Project Gutenberg Literary Archive Foundation (non-profit); Wikimedia Foundation (non-profit); the Marxists Internet Archive (volunteers) | the books: public domain, CC BY-SA or as each source marks them | **commons, optional** (25 Nov 2026). Nothing needs them to build, test or read: the shelf and reading room work offline, and the tests read samples. Requests say who's asking, one book at a time, through each source's channel for programs: Gutenberg's catalogue file and mirror, as it asks (its website is for people, and refuses programs). Way out: any OPDS catalogue a person adds, or EPUB and text files they already have |
| Mapsforge's maps (version 5, from OpenStreetMap), from the Hochschule Esslingen mirror or download.mapsforge.org | Atlas (`apps/atlas`): the maps, one country or region at a time, downloaded only when a person asks | the Mapsforge project (community); OpenStreetMap's data by its contributors, published by the OpenStreetMap Foundation (non-profit); the mirror is a university's (Hochschule Esslingen) | the maps: ODbL 1.0 (data). Mapsforge's own code is LGPL-3.0, but Atlas uses none of it: it reads the file format with its own reader (`apps/atlas/src/Model/Mapsforge.cs`, GPL-3.0-or-later) | **commons, optional** (25 Nov 2026). Nothing needs it to build, test or use Atlas: the tests and the first run use an example island Atlas writes itself (`SampleMap`), and a downloaded map works offline. Requests name Atlas, one download at a time, resumed rather than restarted, from the mirror the project asks programs to use. The GNU licence list calls the ODbL "a free and copyleft license meant for data" and says "there is no reason to avoid using data released this way" (it advises against using it for software, which Atlas doesn't). Way out: any Mapsforge file a person makes from OpenStreetMap themselves (its writer, osmosis), or another OSM-derived format with a reader of our own |
| GitHub CLI (`gh`) | `tools/publish-app.sh` and `tools/publish-os.sh` uploading to GitHub Releases (only on the publishing computer) | GitHub (Microsoft) | MIT | **accepted, tool for a kept service**: it only talks to GitHub, which is kept by decision. Way out: `--local` and any web server |
| librsvg (`rsvg-convert`), Pillow, NumPy | `branding/render.py` and `branding/icon-theme.py`: drawing the mark, icon, wallpapers, boot pictures and the icon theme from their SVG sources (only when a source changes; the pictures are committed, so building needs none of them). At run time, `rsvg-convert` (installed with GTK) also draws programs' SVG-only icons for the Start menu and the icon theme's tiles; without it those programs show their initial | GNOME (librsvg), the Python Imaging Library's community (Pillow), NumFOCUS (NumPy) | LGPL-2.1-or-later, MIT-CMU (HPND), BSD-3-Clause | **commons**: community projects. Way out: the sources are plain SVG, which Inkscape or any SVG renderer draws |
| wlroots, Wayland, wayland-protocols, xkbcommon, pixman | redstar-comp | community (freedesktop.org) | MIT | accepted; the compositor is our own. The layer-shell protocol's description (`compositor/protocols/`) is a copy from wlroots' wlr-protocols, under the same licence |
| Xwayland, xcb, xhost, cairo, Pango, fontconfig | X11 apps (xhost on the live ISO only, letting the advanced installer, Calamares, as root, onto the live user's Xwayland), title bars (fontconfig picks their face); Atlas's map tiles (cairo, on worker threads, since 2 Dec 2026, in place of SkiaSharp) and the names on them (Pango) | community (freedesktop.org) | MIT, LGPL/MPL | accepted; Xwayland only while X11 apps exist |
| tzdata's zone.tab | night light's sunset and sunrise, worked out from the time zone's place in zone.tab (night light's colour itself is redstar-comp's, through wlroots' gamma ramps; libX11 and libXrandr went with the X11 session on 12 Dec 2026) | IANA (non-profit), kept by volunteers | public domain | accepted (commons); the sun is computed on the computer, with no location service |
| D-Bus (the session bus) | the shell's own service (`org.redstaros.Shell`), system tray, notifications, portals | community (freedesktop.org) | GPL-2.0/AFL | accepted; we talk to it through GLib's GDBus, no other D-Bus library |
| WebKitGTK | Crimson Online's web engine (since 20 Nov 2026; it replaced Chromium via Electron, removed the same day with npm) | WebKit project (upstream led largely by Apple); the GTK port and its releases by Igalia (a worker-owned cooperative) and the GNOME community | LGPL-2.1, BSD | **commons.** Free software under licences on GNU's free-licence list; LGPL keeps it open. If upstream ever turns against the port, the port's maintainers and its users are the way out. |
| GTK 4 (with gdk-pixbuf), json-glib, libsoup | Crimson Online's window, data file, filter-list downloads; the shell's utilities and games (`utilities/`: Calculator to Gems, gdk-pixbuf reading and turning Image Viewer's pictures, libsoup Wallpapers' online search); People's Archive and Atlas (`apps/archive`, `apps/atlas`), their searches and downloads too; Software (`software/`), its catalogues, downloads and pictures; the login screen (crimson-login, `greeter/`), Council, Planner and Resources (`apps/council`, `apps/planner`, `apps/resources`), without libsoup | GNOME Foundation (non-profit) | LGPL-2.1 | accepted (commons) |
| VTE (vte4, `vte-2.91-gtk4`) | Terminal (`utilities/`, crimson-terminal, since 4 Dec 2026): the terminal itself, in place of the shell's own emulator (TermEmulator.cs, Pty.cs) | the GNOME project (GNOME Foundation, a non-profit), the widget GNOME Terminal and Console use | LGPL-3.0-or-later (some files GPL-3.0-or-later) | accepted (commons), 4 Dec 2026. The FSF lists the LGPL and GPL as free licences, compatible with ours; VTE is GNU-style free software maintained by GNOME. It costs a dependency that our own emulator didn't, and gives what that one lacked (wide and combining characters, the full mouse and keyboard protocols, scrollback search, hyperlinks). Way out: any other GTK 4 terminal widget, or our emulator from the history |
| Vala | the language of crimson-login, the login screen (`greeter/`), of Council, Planner, Resources, People's Archive and Atlas (`apps/council`, `apps/planner`, `apps/resources`, `apps/archive`, `apps/atlas`), and of the desktop (`shell/`), the utilities and Software: every program of ours but redstar-comp, redstar-wm and Crimson Online, which are plain C | the GNOME project (the GNOME Foundation, non-profit) | LGPL-2.1-or-later (the compiler) | **commons, chosen 27 Nov 2026** by the head of the committee over plain C (the most code), C# on Gir.Core (keeps .NET) and Qt (led by one company, the Qt Company). Only needed to build: Vala compiles to C that uses GLib, so nothing of Vala itself is installed or run. The GNU licence list counts the LGPL-2.1 as free and GPL-compatible (the Free Software Directory's page couldn't be reached on 27 Nov 2026 to check its entry). Way out: the C it writes, or plain C and GTK 4 as Crimson Online is |
| libxml2, libarchive | Writer (crimson-writer, since 5 Dec 2026): reading and writing OpenDocument (.odt) and Word (.docx) documents, zips of XML, and reading web pages; Music's podcast feeds and lists (libxml2); People's Archive: reading EPUB books (XHTML and the book's package, inside a zip) and OPDS catalogues, and writing its sample books (since 2 Dec 2026, when it moved to Vala; .NET's own XML and zip classes before); libxml2 alone in Software, reading Flathub's AppStream list (since 3 Dec 2026); libarchive's `bsdtar` in Files, packing and unpacking archives of every kind (since 4 Dec 2026, in place of .NET's zip classes and the tar, 7z and unrar programs) | libxml2: the GNOME project (volunteer maintainers); libarchive: its community of maintainers | MIT; BSD-2-Clause | accepted (commons); system packages on every distribution, not bundled. The FSF's view: the GNU licence list counts both licences (Expat, FreeBSD) as free and GPL-compatible; it prefers copyleft, and our own rule asks for it too, but neither job has a copyleft library of the same reach (GLib's GMarkup can't read HTML's named characters or real-world EPUBs). Way out: a small zip reader of our own over GLib's zlib converter, and GMarkup with the entities replaced first |
| GVfs (gvfs, gvfs-smb and the other backends) | Files' network folders (Connect to server: Samba and Windows shares, SSH, FTP, WebDAV), through GIO; also how GIO sees drives and phones (since 4 Dec 2026; the shell's File Manager used its `gio` command before) | the GNOME project (GNOME Foundation, a non-profit) | LGPL-2.0-or-later | **commons, optional**: nothing needs it to build or test; without it, Files shows local folders and drives only. The FSF lists the LGPL as a free licence compatible with ours. Way out: sshfs and the kernel's CIFS for the common cases |
| rclone | Files' cloud drives: each remote set up with `rclone config` is mounted in ~/Cloud when opened (as the shell's File Manager did) | the rclone community (Nick Craig-Wood and contributors) | MIT | **commons, optional**: only used when installed and set up; nothing needs it. The FSF's GNU licence list counts the Expat licence as free and GPL-compatible, though it prefers copyleft; no copyleft tool reaches as many services. Way out: GVfs's WebDAV for Nextcloud and the like |
| Modern Minimal UI (cadecomposer's sound theme, github.com/cadecomposer/modern-minimal-ui-sounds, v1.2) | the system sounds' default theme (since 2 Dec 2026; `packaging/sounds/modern-minimal-ui`) | an independent sound designer | CC BY-SA 4.0 | **commons.** Shipped as it comes, with its licence and credit (Settings → Sound names it). The FSF lists CC BY-SA 4.0 as a free licence for works of art and entertainment, though not for software, and as one-way compatible with the GPLv3; it's copyleft, as we prefer. The sounds were made in REAPER (proprietary) with the Vital synthesiser; we ship only the sounds, not the REAPER project, so nothing proprietary is needed to use them. Way out: our own chimes (`tools/make-sounds.py`), the other built-in theme |
| GStreamer, FFmpeg (gst-libav) | Video (crimson-video, 5 Dec 2026: playbin, in place of libVLC), Music (crimson-music, 5 Dec 2026: playbin, the discoverer for songs' tags, `cdda://` for audio CDs through cdparanoia), sound and video in Crimson Online's pages, Voice Memos | community (freedesktop.org; FFmpeg project) | LGPL-2.1 | accepted (commons); system packages, not bundled |
| libspelling, Enchant, Hunspell and its dictionaries | Writer's spelling as you type (since 5 Dec 2026): libspelling asks Enchant, which asks Hunspell, with the dictionaries of the languages installed | libspelling: the GNOME project (GNOME Foundation, a non-profit); Enchant: AbiWord's community; Hunspell: its community (László Németh and contributors), the dictionary used by LibreOffice and Firefox | libspelling LGPL-2.1-or-later; Enchant LGPL-2.1-or-later; Hunspell MPL-1.1/GPL-2.0/LGPL-2.1 (tri-licensed); dictionaries mostly LGPL, MPL or BSD | **commons**, 5 Dec 2026. The FSF's GNU licence list counts the LGPL, the GPL and MPL as free (MPL 1.1 as GPL-incompatible alone, which the tri-licence answers); the dictionaries are free word lists. Nothing is sent anywhere: the words are checked on the computer. Way out: Enchant takes other spellers (Nuspell, Aspell), and without any Writer still works, unchecked |
| OpenDocument (ODF, ISO/IEC 26300) and Office Open XML (Word's .docx, ISO/IEC 29500) | the formats Writer exchanges documents in (since 5 Dec 2026): OpenDocument first after Writer's own (.cbdoc, ours), Word's to work with people who use it; written and read by our own code (`writerformats.vala`), no library of a company's | ODF: OASIS (a non-profit consortium), as an ISO standard; OOXML: Ecma and ISO, from Microsoft's format | open standards, free to implement | **commons (ODF); dependent only for exchange (OOXML).** The FSF urges OpenDocument over Word's formats ("We can put an end to Word attachments"); Writer follows: ODF is offered first after its own, Word only for people who need it. Writer's own .cbdoc (JSON) is ours and open; nothing needs a .docx to work |
| gpodder.net (its podcast index) | Music's podcast search: what a person types is sent to the index, which answers with podcasts' names and feed addresses (since 5 Dec 2026). Feeds themselves are read straight from each podcast's own site | the gPodder community (volunteers; mygpo, the server, is free software and anyone can run one) | AGPL-3.0 (mygpo) | **commons, optional**, 5 Dec 2026. The FSF's GNU licence list counts the AGPL-3.0 as free and copyleft, compatible with our GPLv3. Only asked when someone searches; no account and nothing about listening is sent. The server is a setting (any server with gpodder.net's API, such as an organisation's own mygpo), and searching can be turned off, leaving podcasts added by their feed's address or from an OPML list. Podcast Index (needs an account key) and Apple's directory (a company's) were passed over. Way out: the feed address, always there |
| CDPlayer's design (Kizarov3, github.com/Kizarov3/CDPlayer) | the look of Music (formerly CD Player) and Video: palette, pills, transport keys, deck display, disc and shelf (`utilities/src/music.vala`, `musicparts.vala`; in C# until 5 Dec 2026) | an independent developer | MIT (Expat) | **ours, after theirs** (22 Nov 2026): rebuilt in C# for the shell, then in Vala and GTK 4 (5 Dec 2026), so nothing of the Electron app is shipped or run. Its streaming services (Spotify, YouTube Music, SoundCloud) are left out, so there are no accounts and no hosted services. GNU lists the Expat licence as free and GPL-compatible, and our version is GPL-3.0-or-later with CDPlayer's notice kept (`utilities/NOTICE-music`). The FSF would prefer copyleft, but the rule is about what we depend on, and nothing here runs their code. Way out: none needed. |
| systemd (logind, timedated, localed), polkit, Linux-PAM, libxcrypt | sleep, time zone, language, administrator prompts, the lock screen's password check, password hashing | community (systemd project, freedesktop.org, Linux-PAM and libxcrypt maintainers) | LGPL-2.1+, BSD/GPL | accepted (commons); the system's own services, reached through their command-line tools or our D-Bus client; the password prompt (crimson-polkit-agent) links polkit's own agent library, libpolkit-agent-1 (LGPL-2.0+, GPL-compatible on the GNU licence list), so polkit's helper checks the password, not our code. Without them the matching setting says so. |
| UDisks2, AccountsService, PackageKit, power-profiles-daemon | drives and Disks, Backup's drive (formatting with LUKS2 when the person asks, unlocking), Users, system updates, power mode | community (freedesktop.org) | GPL-2.0+/LGPL, GPL-3.0+ (AccountsService, power-profiles-daemon) | accepted (commons); spoken over the system bus with our own client (`Services/DBus.cs`; the new desktop through GLib's GDBus); each is optional and the page says what to install. On Arch, system updates and Software's pacman installs go to pacman directly instead of PackageKit (22 Nov 2026), whose pacman backend parses pacman.conf with its own, older parser. |
| NetworkManager (`nmcli`), BlueZ (`bluetoothctl`), CUPS (`lpstat`, `lp`, `cancel`, `lpoptions`); optionally nm-connection-editor, system-config-printer, NetworkManager's OpenVPN plugin | Settings' Wi-Fi and saved connections and VPNs, Bluetooth and Printers (in the shell's C# Settings until 9 Dec 2026, in the GTK Settings since; screens are redstar-comp's, and xrandr went with the X11 session) | NetworkManager: freedesktop.org (largely Red Hat's staff); BlueZ: its community under the Linux Foundation (largely Intel's staff); CUPS: OpenPrinting (a Linux Foundation workgroup) | GPL-2.0+/LGPL-2.1+, GPL-2.0+, Apache-2.0 | accepted (commons). The system's own services, reached through their command-line tools; each is optional and the page says what to install. Way out: connman/iwd, other BlueZ front ends, and printing without CUPS are all possible, page by page. A Wi-Fi password is given to NetworkManager in a file only the user can read, never on a command line. The FSF's directory lists all three as free. |
| pacman-contrib (`checkupdates`) | the list of system updates on Arch, from a copy of pacman's database (no root, the system's own lists untouched) | Arch Linux community | GPL-2.0-or-later | accepted (commons). Way out: `pacman -Qu` after a sync, which Software falls back to |
| The AUR (Arch User Repository) | Software's AUR page and search: build scripts (PKGBUILDs) Arch's users share, searched through its web interface (`rpc/v5`) and fetched from its git web view to be read before anything is built | the Arch Linux team (volunteers; Arch is an associated project of Software in the Public Interest, a non-profit); each script by whoever published it, unreviewed | the AUR's web software (aurweb): GPL-2.0-or-later; each package under its own licence | accepted (commons), **community-built, not reviewed** (3 Dec 2026, the owner's choice). Free software comes first and the rest is marked (Arch's licence names read as SPDX, `software/src/arch.vala`); every build script is shown before it's built; nothing is built without a person agreeing to it, and AUR updates are never part of "Update everything". Way out: the page can go without touching the rest of Software; the same scripts are a `git clone` and a `makepkg` away |
| yay | building and installing the AUR's packages, and listing their updates (`yay -Qua`) | its community of volunteers on GitHub (started by Jguer); no company | GPL-3.0-or-later | accepted (commons), 3 Dec 2026, chosen by the owner. Not in Arch's repositories: Software installs it from a repository that has it (CachyOS's does), else builds it here from the AUR's own script (shown first), with Go fetching its modules straight from their projects (`GOPROXY=direct`, not Google's module proxy) and checked against yay's own go.sum. Asked through pkexec (`--sudo`), so no terminal is needed. Way out: paru (GPL-3.0) takes the same commands; or `makepkg` and `pacman -U` by hand |
| archlinux-appstream-data | Software's view of Arch's desktop programs: names, icons, screenshots, categories and AppStream ids (so the same program from Arch and Flathub is one), read from `/usr/share/swcatalog` | the Arch Linux team (volunteers; Arch is an associated project of Software in the Public Interest, a non-profit), generated from the repositories' own metainfo files | the data: each program's metadata licence (mostly CC0 and other free ones), as packaged by Arch | accepted (commons), 3 Dec 2026, for Software's redesign. The FSF has no advice on it: it is data, not a program. It describes everything in Arch's repositories, non-free ones included, which Software marks as it does anywhere. Way out: without it, Arch's programs show by package name with their initials, and only Flathub's matching programs carry pictures |
| Yggdrasil (yggdrasil-go) | the Crimson Banner network that Messenger runs on (4 Dec 2026, in place of Matrix): an encrypted IPv6 mesh, closed to our computers by its group password (`packaging/network`), so there's no server, account or operator | the Yggdrasil Network project (community, volunteers) | LGPL-3.0-only | accepted (commons). GNU lists the LGPL-3.0 as free and GPL-compatible; Yggdrasil isn't in the Free Software Directory, but GNU Guix and Trisquel (FSF-endorsed distributions) ship it. It runs as its own program, so Messenger's protocol and messages are ours; way out: the protocol is plain TCP between addresses, so another mesh (cjdns, a VPN of our own) could carry it. Across the public internet it goes through public Yggdrasil peers run by volunteers (4 Dec 2026: a few, picked near each computer at each start from `packaging/network/peers`); they only pass traffic on, as the group password keeps them out of our sessions and every message is sealed. Way out of them: the committee's own peers, or members' computers with a public address (`/etc/crimson-banner/network-listen`); `/etc/crimson-banner/network-local-only` keeps a computer to its local network. |
| GNU Nettle | Messenger's keys, signatures and sealing (X25519, Ed25519, ChaCha20-Poly1305) | GNU project | LGPL-3.0-or-later / GPL-2.0-or-later | accepted (commons). A GNU package, already beneath GnuTLS on every system; no cryptography of our own, only its use (`utilities/src/messengermodel.vala`). |
| Orca | screen reader | GNOME project | LGPL-2.1+ | accepted (commons); optional, started when the user switches it on |
| Squeekboard | the on-screen keyboard, chosen by the owner on 11 Dec 2026 in place of Onboard (X11 only, gone with the X11 session) | the Phosh project (community, in GNOME's World group; started by Purism for the Librem 5) | GPL-3.0-or-later | accepted (commons); optional, started when the user asks for it (Super+Ctrl+O, Settings → Accessibility). **FSF check:** GPL-3.0-or-later is on GNU's list of free licences; Squeekboard was made for PureOS, an FSF-endorsed distribution, which ships it (the Free Software Directory couldn't be checked from the sandbox). It talks to redstar-comp only through open protocols (layer-shell, input-method v2, text-input v3, virtual-keyboard), so the way out is any keyboard that speaks them: wvkbd (GPL-3.0) was the other candidate. |
| grim, wf-recorder, wl-clipboard | Screenshot, Screen Recorder, copying pictures (optional programs, run when installed) | community projects (independent maintainers) | MIT | accepted (commons); Crimson Banner says what to install when they're missing. FFmpeg (above) takes Camera's pictures and videos, GStreamer (above) records Voice Memos. scrot, maim, ImageMagick and xclip, the X11 session's, went with it on 12 Dec 2026. |
| GitHub and GitHub Actions | hosting, CI | Microsoft | proprietary service | **dependent, kept by decision (19 Nov 2026).** Codeberg's terms (July 2026) bar projects mostly written by generative AI and limit private repositories, and self-hosting Forgejo costs upkeep; independence is cheaper to win in other layers. GitHub still only repeats `./check.sh` (see 4). Way out if that changes: self-hosted Forgejo (GPL-3.0-or-later) with its own runner, GitHub as a push mirror. |
| AI-assisted development | writing and reviewing code | Anthropic (company) | proprietary service | **dependent.** Its output is GPL like all our code; the tool itself is not ours. Nothing in the build or the running system depends on it. |

## The goal: self-sufficiency to a point, 75% or more

Self-reliance isn't isolation. Free software built and governed by its community, such as Linux, the freedesktop.org
stack and other GPL projects, is a commons we share in, not a dependency to escape. Copyleft is preferred, since it
keeps that commons open. What the project aims to escape is control by a single company.

The target: **at least 75% of the layers below are either our own or the community's commons.** Each layer is scored
as *ours*, *commons* (community-governed free software) or *dependent* (controlled by one company). Update the scores
whenever a layer changes.

Each layer also has a **weight**: 1 is one program or part, 2 a subsystem or the project's own way of working, 3 what
everything else rests on. The count treats a login screen and a kernel alike, and the weighted figure doesn't, so it
is reported beside the count. The floor is on the count, as the owner set it; the weighted figure is held to the same
75% as a warning (`tools/test-principles.sh`). The weights were proposed on 27 Nov 2026; the owner can change them.

| Layer | What fills it | Score | Weight |
|---|---|---|---|
| Kernel, graphics drivers | Linux, Mesa | commons | 3 |
| Compositor (Wayland) | redstar-comp, on wlroots | ours | 2 |
| Shell: desktop, taskbar, apps | Crimson Banner OS | ours | 3 |
| UI toolkit | GTK 4 (GNOME): the desktop, the login screen and every app of ours (since 12 Dec 2026, when the C# shell on Avalonia was removed) | commons | 3 |
| Runtime | GLib and the C library: Vala compiles to C, so nothing but native code runs (.NET until 12 Dec 2026) | commons | 3 |
| Web engine | Crimson Online on WebKitGTK | commons | 1 |
| Media | GStreamer (Video, Music, Voice Memos, Crimson Online's pages; libVLC gone since 5 Dec 2026) | commons | 1 |
| Tests | our own harnesses on GLib's test framework and meson's test runner, inside redstar-comp | commons | 1 |
| Build and release | check.sh, tools/release.sh, tools/iso.sh, meson | ours | 2 |
| Source hosting and CI | GitHub | dependent | 2 |
| Distribution base | Arch Linux (pacman) | commons | 3 |
| Packages and their repository | `packaging/arch`, `tools/repo.sh`, `tools/publish-os.sh`: our PKGBUILDs, signed with our own key, in our own pacman repository, which installed systems update from | ours | 2 |
| Installing more software | Software: our own catalogue, Arch, the AUR, Flatpak and AppImage in one app of our own, free software first | ours | 1 |
| Login screen | Crimson Banner's own login screen (crimson-login, Vala and GTK 4, in redstar-comp), on greetd | ours | 1 |
| Installer images | `iso/` and `tools/iso.sh` on archiso; our own installer (`installer/`, since 14 Dec 2026) for the whole disk, Calamares for the rest; the libre and Mac kernels built by us | commons | 1 |
| Communication | Messenger, our own, computer to computer on the Crimson Banner network (Yggdrasil, closed to our computers) | commons | 1 |

**Weighted: 28 of 30 (93%).** Source hosting and CI, kept on GitHub by decision, is the one *dependent* layer left.
Before the X11 session retired (12 Dec 2026): 29 of 31. Before the C# shell was removed (the same day): 25 of 33 (76%), with the UI toolkit and the runtime dependent too, and
before that 24 of 32 (Communication was added on 4 Dec 2026, when Messenger left Matrix for a network of our own).

**Now: 15 of 16 (94%).** On 12 Dec 2026 the X11 session retired with redstar-wm, its window manager, so the
"Window manager (X11)" layer left the table (programs written for X11 still run, through Xwayland in redstar-comp):
16 of 17 before. The same day the C# shell was removed and the desktop in Vala and GTK 4 became the session:
the UI toolkit (Avalonia, a company's) became GTK 4 and the runtime (.NET, steered by Microsoft) became GLib, both
the community's, and the package-sources layer went with the NuGet packages it was about (no language's package
registry is used: everything comes from the distribution). Before that, 15 of 18 (83%). Communication was added on 4 Dec 2026 as a commons layer (Messenger is ours; the mesh
under it, Yggdrasil, is the community's). Before that, 14 of 17 (82%). (Corrected on 27 Nov 2026: the text said 13 of 17 since 22 Nov, but only three layers are
*dependent*, so it is 14. `tools/test-principles.sh` now checks the sentence against the table.) The installer images were added on 22 Nov 2026 as a commons layer: the ISOs and their
build are ours, but the installer program is Calamares. Before that, 13 of 16 (81%): the login screen, our own on greetd in place of SDDM, was added on 21 Nov 2026, as was
Software, our own way to install more programs (12 of 15). Before that,
11 of 14 (79%): the two distribution layers were added on 20 Nov 2026, when Arch Linux was chosen as the
base and our own signed pacman repository was set up. Before that: **9 of 12 (75%): the target was reached, and from
there it is the floor.** The web engine moved to WebKitGTK
(Crimson Online's rewrite, 20 Nov 2026), Electron and npm were removed, and builds restore from our own package feed
(20 Nov 2026). Source hosting stays on GitHub by decision (19 Nov 2026, see the dependency table).

1. ~~Move the web engine to WebKitGTK~~: done, 8/12 (67%).
2. ~~Keep a local package feed in the repository's tooling so builds run offline from cached packages~~: done,
   **9/12 (75%).**

3. ~~Replace .NET and Avalonia~~: done (12 Dec 2026), when the desktop was rewritten in Vala and GTK 4: **16/17 (94%).**

**Once reached, 75% is a floor.** No change may take the score below 75%. A change that would turn an *ours* or
*commons* layer into *dependent* must win the points back elsewhere in the same piece of work, or it doesn't go in.
Every change that touches a layer updates its score here.

## Advice from the Free Software Foundation

For the critical calls (a new dependency, a licence, a hosting or distribution question) the project checks what the
Free Software Foundation and GNU recommend, and records it with the decision. Their advice informs the decision; it
doesn't make it.

- [Free Software Directory](https://directory.fsf.org): is a program free software, and under which licence.
- [GNU licence list](https://www.gnu.org/licenses/license-list.html): which licences are free and which can be
  combined with GPL-3.0-or-later.
- [Free System Distribution Guidelines](https://www.gnu.org/distros/free-system-distribution-guidelines) (FSDG):
  the bar for when Crimson Banner becomes a distribution. Among other things: only free software and free firmware in what
  it ships, a kernel without non-free blobs (Linux-libre), and no steering users towards non-free programs.
- [Ethical repository criteria](https://www.gnu.org/software/repo-criteria.html): how GNU grades code hosts.

- **Video on GStreamer (5 Dec 2026).** GStreamer is LGPL-2.1, on GNU's list of free, GPL-compatible licences, and
  in the Free Software Directory. It replaces libVLC (also LGPL-2.1, VideoLAN, a non-profit) in Video because GTK 4
  and our other programs already stand on it, so one media stack serves them; gst-libav brings FFmpeg's decoders
  (LGPL). Nothing changes in freedom; the owner chose it to have one stack. Music followed the same day, and libVLC
  and LibVLCSharp left the system.
- **Music's podcast index (5 Dec 2026).** gpodder.net runs mygpo, AGPL-3.0, which GNU lists as free and copyleft;
  the FSF has no advice on podcast directories as such. It was chosen over Podcast Index, which needs an account key,
  and Apple's directory. It is optional and its address is a setting; podcasts can always be added by feed address.
- **Messenger's network (4 Dec 2026).** Yggdrasil is LGPL-3.0-only, which GNU lists as free and GPL-compatible; it
  has no Free Software Directory entry, but GNU Guix and Trisquel, both FSF-endorsed distributions, ship it. Nettle
  is a GNU package. Matrix, which Messenger left, was a standard run by a non-profit foundation and is not a step
  down from; the change is the owner's choice of a network of our own, with no servers to sign in to.
- **The C# shell's removal (12 Dec 2026).** GTK 4 and GLib are GNOME's, LGPL-2.1-or-later, on GNU's list of free,
  GPL-compatible licences and in the Free Software Directory; they replace .NET (MIT, steered by Microsoft) and
  Avalonia (MIT, a company's). The FSF prefers copyleft libraries, and the LGPL is one. NuGet and its package feed
  (`tools/packages.sh`, the lock files) went with them.

- **Distribution base (20 Nov 2026).** The FSF endorses only distributions that meet the FSDG: Guix System,
  Parabola (from Arch), Trisquel (from Ubuntu), PureOS (from Debian), Hyperbola, Dragora and Dyne:bolic. Arch
  itself isn't endorsed, because its kernel and repositories include non-free firmware and programs. Its tools
  (pacman, makepkg) are free software under the GPL. Crimson Banner is based on Arch; of the bases that can carry the
  desktop, it keeps the shortest route to Parabola, which reads the same PKGBUILDs. Our own repository carries only
  free software, as the FSDG asks of what a distribution ships.

- **Software (21 Nov 2026).** The FSDG asks a distribution not to steer people to non-free software, and the FSF
  doesn't endorse Flathub or AppImageHub, since both carry non-free programs as well. Software first listed only
  programs whose licence is free (the FSF's list of free licences, by SPDX id), and our own catalogue accepts only free
  software. **Changed on 3 Dec 2026, by the owner's decision:** free software is the rule of thumb, not a gate. Software
  puts free software first everywhere and marks the rest ("Not free software", "Licence not stated", with a plain
  note on the program's page), and people choose; its "Free software only" switch hides the rest for those who want
  that. Our own catalogue and repositories still carry only free software.

- **Arch's repositories and the AUR in Software (3 Dec 2026).** The FSF says Arch "has no policy against distributing
  nonfree software through their normal channels" (gnu.org/distros/common-distros), and the FSDG asks a distribution
  for no repositories of non-free software and no recipes for installing it; the AUR is a repository of such recipes
  among free ones. The FSF's way is Parabola's: Arch's packages with a blacklist (`your-freedom`) of the non-free ones.
  Software judges each package by its stated licence (custom and unknown ones count as not free), puts the free ones
  first and marks the rest, as everywhere else in Software (owner's decision, 3 Dec 2026: free software first, not
  free software only), and marks the AUR as community-built and unreviewed. A licence field is the packager's claim,
  which nobody checks (Arch's `linux` says GPL-2.0-only and carries non-free firmware blobs, which the FSF counts as
  non-free), so a few packages marked free aren't. Parabola's blacklist isn't used (owner's decision, 3 Dec 2026).

- **Installer images (22 Nov 2026).** The FSDG asks that a distribution ship only free software and free firmware,
  with Linux-libre as its kernel. The libre ISO follows that for everything on it: Linux-libre, no firmware blobs, no
  microcode, no Broadcom wl, checked by `tools/iso.sh` on every build. Calamares, archiso and Linux-libre are under
  the GPL, on GNU's list of free licences. The installed system still updates from Arch's repositories, which also
  carry non-free packages; the FSDG asks for repositories without them (Parabola's `your-freedom` list does this for
  Arch's).

Known differences with that advice, recorded openly:
- **The Linux and Mac ISOs ship non-free firmware (decided 22 Nov 2026).** linux-firmware, the AMD and Intel
  microcode, sof-firmware and, on the Mac ISO, Broadcom's wl driver. The FSDG doesn't allow any of them. They are there
  so the hardware people own works, and the README says which ISO carries what. What would change
  it: free firmware for that hardware; until then, the libre ISO is the FSDG-minded choice.
- **The libre ISO's installed system updates from Arch.** Nothing non-free is installed from the ISO, but Arch's
  repositories offer non-free packages afterwards. What would change it: a blacklist like Parabola's `your-freedom`
  on the libre edition, or Parabola's repositories underneath it.
- **Software lists programs that aren't free (decided 3 Dec 2026, by the owner).** The FSDG asks a distribution not
  to steer people to non-free programs. Software shows them after the free ones, each marked as not free (or as not
  stating its licence), with what that means on its page; nothing non-free is installed unless a person picks it, and
  the "Free software only" switch hides them all. The owner's reasoning: free software first is a rule of thumb for
  the people using the system, not a restriction on what they can reach. What would change it: the owner's call.
- **The kernel: mainline Linux, not Linux-libre (decided 20 Nov 2026).** The FSDG asks a distribution for a kernel
  without non-free firmware blobs, and the FSF's endorsed distributions (Parabola, Trisquel, Guix System and others)
  ship Linux-libre. Crimson Banner keeps the mainline kernel so that hardware works (Wi-Fi cards, GPUs and other
  devices whose firmware isn't free). This means that, as a distribution, it wouldn't meet the FSDG. Mainline Linux is
  still community-governed free software, so the kernel layer stays *commons*. What would change this: free firmware
  for the hardware people use. Since 22 Nov 2026 there is a Linux-libre edition next to the main one (the libre ISO).
- **Arch Linux as the base** isn't an FSF-endorsed distribution (see above). Together with the mainline kernel, this
  is the main reason Crimson Banner wouldn't meet the FSDG. What would change it: a Parabola-based edition, with
  Linux-libre and Parabola's repositories underneath our own.
- **GitHub** grades poorly on GNU's repository criteria. It's kept by decision (19 Nov 2026, see the dependency
  table).
- **Proprietary programs** like Discord and Steam work with Crimson Banner through open standards, such as the system
  tray. Crimson Banner doesn't ship them or advertise them: the defaults and recommendations are free software, and
  Software lists free software first, with programs like these after it, marked as not free (owner's decision, 3 Dec
  2026).
- **Chromium (Electron)** is free software, but the FSF prefers browsers without Google's services built in. It's gone:
  Crimson Online runs on WebKitGTK, Video and Music on GStreamer (libVLC until 5 Dec 2026), and Electron was removed (20 Nov 2026).

## 4. Build and verify without the platforms

- `./check.sh` is the authority on whether the project works. CI on a hosted platform is a convenience that runs the
  same checks, never a step that only exists there.
- The project must build and pass its checks on a member's own machine, offline: everything it builds with comes from
  the distribution's packages, and no build reaches the network.
- Releases are built by our own scripts (`tools/release.sh`, `tools/repo.sh`, `tools/iso.sh`), which are
  reproducible from the repository alone.

## 5. Nothing reports home

- No telemetry, analytics or crash reporting that leaves the machine. Tools that collect it by default are switched
  off in our scripts.
- No accounts and no cloud services required to use Crimson Banner OS. User data stays local unless the user sends it
  somewhere.

## 6. Decisions are open and written down

Significant choices, especially accepting or keeping a dependency, are recorded with their reasons and what would
change them: in this file, the Wayland plan and the commit history. A decision can be revisited when its conditions
change.

## 7. Exceptions are reviewed

An exception to these principles is kept by decision, and a decision made once shouldn't stand because nobody looked
again. Each has a review date: on that day it is either ended, or kept with a new date and a reason. The dates were
proposed on 27 Nov 2026 (six months on) and the owner can change them. `./check.sh` prints a warning for any that has
passed (`tools/test-principles.sh`).

| Exception | Decided | Review by | Ends when |
|---|---|---|---|
| Non-free firmware and microcode on the Linux and Mac ISOs | 22 Nov 2026 | 2027-05-27 | free firmware for the hardware people own; the libre ISO is the alternative meanwhile |
| Mainline Linux in the main edition, not Linux-libre | 20 Nov 2026 | 2027-05-27 | free firmware for that hardware |
| Arch Linux as the base, and the libre ISO updating from Arch's repositories | 20 Nov 2026 | 2027-05-27 | a Parabola-based edition, or a `your-freedom` style blacklist |
| GitHub for hosting and CI | 19 Nov 2026 | 2027-05-27 | Codeberg's terms allow the project, or Forgejo's upkeep is affordable |
| AI-assisted development with a company's tool | from the start | 2027-05-27 | a model the project can run itself, or work done without one |
| Software lists programs that aren't free (after the free ones, marked; a switch hides them) | 3 Dec 2026 | 2027-06-03 | the owner decides Software should list free software only |

## 8. Who decides, and who holds the keys

Crimson Banner OS is the **Workers Party of America**'s system, kept by the Party's **Digital Infrastructure
Committee**. As the head of the committee set out on 27 Nov 2026:

- **The head of the committee decides** what goes in, which exceptions stand and what the project signs, for as long
  as the committee is small. The AI-assisted tool writes and proposes, and decides nothing. Each decision is dated in
  this file (6).
- **Who contributes.** Contributions to the system are made by comrades the Vanguard appoints to maintain it, and
  otherwise by the head of the committee alone. A contribution from anyone else is welcome as a suggestion (9), and
  goes in when an appointed maintainer or the head takes it up.
- **Votes, once membership expands.** When the committee grows, its decisions are put to a vote. How the votes are
  held (who votes, on what, and with what majority) is to be written here when that happens.
- **The keys, once the committee expands.** The signing key is on the head's computer only (25 Nov 2026: no signing
  in CI). When the committee expands, the keys are dispersed among trusted comrades. `software/crimson-banner.gpg` is
  a keyring, which can hold more than one public key, so installed systems can trust more than one signer; the tools
  sign with one today (`PROJECT_KEY` in `tools/publish-os.sh`), and are to take more when the keys are dispersed.
  Until then, losing the key means installed systems can't take our updates until people trust a new one by hand, so
  an offline backup and a revocation certificate come first (ROADMAP, 6).
- **What the licence keeps open.** The system is GPL-3.0-or-later with no contributor licence agreement. Who may
  contribute to the Party's system is the committee's decision; the licence still lets anyone study, change and share
  the code, and run a fork of their own under the same licence, signed with its own key
  (`CRIMSON_OS_SERVER`, `CRIMSON_APPS_SERVER`, `SoftwareCatalogUrl`, `CRIMSON_KEYRING`).

## 9. The mass line: suggestions are always welcome

The system is worked out from what the people using it need, and goes back to them as the plan.

- Suggestions are taken by whatever way the person chooses: an issue, a Messenger message, in person. Nothing is
  gathered without them (5): a suggestion is something a person sends.
- Every suggestion gets an answer: taken up (into the plan, ROADMAP.md), put aside with the reason, or declined with
  the reason.
- Each review of the plan says what changed because of suggestions.

## 10. Who it is for

A common platform for communication, organising and planning, for the Workers Party of America first, and with it:

- unions and workers' cooperatives;
- schools and libraries;
- tenants' and community organisations;
- the old and cheap computers the people who most need a free system have.

Messenger (the Crimson Banner network), Planner, People's Archive and Atlas serve this directly. A feature for these groups comes before
one for nobody in particular, and the system has to stay usable on old hardware.

Translations wait until the system is past beta (decided 27 Nov 2026). Until then every string is in English.

## 11. Give back to the commons

The commons the system stands on (section 3) is other people's labour, much of it paid for by companies. Taking from
it without giving back is free-riding, so:

- Fixes to a dependency go upstream, to its project, and not only into our tree.
- Each dependency's row says who pays for its work when that is known (a company's staff, a foundation, a
  cooperative, volunteers), so the dependence on capital can be seen and reduced. The existing rows are to be filled in
  as that is found out (ROADMAP, 5).
- When the Party has money for it, the commons it depends on is supported first where the work is done by a
  community, a cooperative or volunteers.

## 12. A worker's record is their own

Labor, and anything else that records work, organises work; it does not measure workers (agreed 29 Nov 2026):

- **No individual scores.** No productivity figures, rankings, output per person or time-tracking of a person, in
  any program, report or file. Planning gets totals: hours available, skills needed, by workplace or council.
- **Each person keeps their own record** (skills, training, hours they offered) on their own computer, and hands
  over what they choose. A council sees what's handed to it, and only the totals go further.
- **Not a setting.** These are how the programs are built, so they can't be switched off, by an administrator or
  anyone else; a program that would need them off is not one the project ships.

## Applying it: checks for a change

- Does it add a dependency? Then it adds a row to the table, and the change says why nothing more self-reliant works, and says who pays for it (a company's staff, a foundation, volunteers), when that is known.
- Does it need a hosted service to build, test or run? Then it doesn't go in.
- Does it send anything off the machine without the user asking? Then it doesn't go in.
- Is the new code GPL-3.0-or-later, with no added restrictions?
- Does `./check.sh` cover it?
- Does the layer score stay at or above 75%? Is the weighted figure updated too?
- Does it keep an exception alive? Then its review date in section 7 is set.
- Does it serve the people the system is for (10), and work on old hardware?
- Does it record anything about a person's work? Then it keeps to 12: totals only, and the person's record their own.
- Does it change a dependency? Can the fix go upstream too (11)?
- For a dependency, licence or distribution question: what do the FSF's Free Software Directory, licence list and
  FSDG say?

# Crimson Banner OS

**Found a security problem?** [Report it privately](SECURITY.md) before sharing details publicly.

A self-reliant Linux desktop and distribution, based on Arch Linux. The main parts are its own, and all of it is free
software under the GPL:

| Part | What it is |
|---|---|
| **The desktop** (`shell/`) | Taskbar, Start menu, desktop, Task View and virtual desktops, Alt+Tab, Snap Assist, notifications, lock screen. Vala, GTK 4 |
| **The apps** (`utilities/`, `software/`, `apps/`) | Settings, Files, Terminal and the rest below. Vala, GTK 4 |
| **redstar-comp** (`compositor/`) | The Wayland compositor: window frames, snapping, shadows, virtual desktops, night light, and X11 programs through Xwayland. C, wlroots 0.20 |
| **Crimson Online** (`browser/`) | The web browser: tabs, a content blocker, reader view, Save as PDF. C, GTK 4, WebKitGTK |
| **The login screen** | Replaces SDDM, GDM or LightDM. Runs on greetd, inside redstar-comp |
| **Software** | Installs more programs: our own catalogue, Arch's packages, the AUR (through yay), Flatpaks from Flathub, AppImages. Free software first; the rest is marked |

Why it's built this way, and which dependencies it accepts, is set out in [PRINCIPLES.md](PRINCIPLES.md).
How it looks (colour, type, icons, components, words, accessibility) is set out in [DESIGN.md](DESIGN.md).

## The apps

- **Office:** Writer (its own .cbdoc, OpenDocument and Word, on real pages), Sheets, Slides, Studio
- **Media:** Music (albums, podcasts and audio CDs) and Video (GStreamer; the deck look after [CDPlayer](https://github.com/Kizarov3/CDPlayer) by Kizarov3, MIT), Paint, Screen Recorder, Voice Memos
- **Online:** Crimson Online, [Messenger](MESSENGER.md) (signed and encrypted messages between computers, with optional offline holders)
- **Games:** Blocks, Gems, Mahjongg, Ping Pong
- **Utilities:** Files, Terminal, Calculator, Calendar, Camera, Clock, Notes, Image Viewer, Screenshot, Disks, Backup
- **System:** Software, Task Manager, Settings:
  - connections and devices: Wi-Fi & Network, Bluetooth, Displays, Sound, Printers, Power & battery;
  - your account and system: Users, Region & keyboard, Date & time, Accessibility, Default apps, Startup apps;
  - care: Software Updates, Diagnostics.

Programs installed on the system (from pacman, Flatpak or Software) appear in the Start menu next to these.

### OpenDocument presentations

Open an `.odp` file in Slides to edit a copy. **Ctrl+S** saves the copy as a new `.rsslides` file.
Use **Export as OpenDocument** to create a new `.odp` file. Choose an unused filename for either copy.

Slides supports basic text formatting, rectangles, ellipses, embedded PNG, JPEG and GIF pictures,
speaker notes, slide size and solid backgrounds. Check the layout before presenting. Other shapes
may become rectangles, and charts, tables, animations, transitions and complex formatting may be
lost. Keep the original for those features.

## Installing

The [Gate B hardware results](HARDWARE.md#published-results) cover the tested
Ryzen 7 5700X / Radeon RX 7600 desktop only. Intel and laptop checks remain
open. Run `crimson-hardware-report` to prepare a local test worksheet.

**On a new computer: the installer ISOs** (being built; they'll be on [Releases](https://github.com/KaiserCS/CrimsonBannerOS/releases)).
Each is a live Crimson Banner OS with an offline [installer](installer/README.md). Advanced partitioning opens Calamares. There are three, one per kernel:

| ISO | Kernel | For | Non-free parts |
|---|---|---|---|
| `crimson-banner-VERSION-x86_64.iso` | Linux | most PCs | linux-firmware, CPU microcode, sound firmware |
| `crimson-banner-libre-VERSION-x86_64.iso` | Linux-libre | hardware that works with free firmware | none |
| `crimson-banner-mac-VERSION-x86_64.iso` | Linux for Intel Macs (t2linux) | T2 Macs (2018–2020) and older Intel Macs | as the first, plus Broadcom's wl Wi-Fi driver; T2 Macs' Wi-Fi firmware is copied from their own macOS |

The Linux ISO comes first; the libre and Mac ones are put aside until later (their recipes are in `iso/`).
[Verify the installer signature](#verify-an-installer-iso) before writing the ISO to a USB stick (`sudo dd if=crimson-banner-….iso of=/dev/sdX bs=4M status=progress`, or any image
writer). Start the computer from it and choose **Install Crimson Banner OS**. `tools/iso.sh all` builds them on any
Arch machine ([iso/README.md](iso/README.md)).

An ISO over 2 GiB (GitHub's limit per file; the Linux one is 1.42 GiB) comes in parts: download every
`….iso.partNN`, the `.parts.sha256` and `.sha256` files and a merge script from a trusted checkout into one folder, then run
`sh merge-iso.sh` (Linux, macOS) or `merge-iso.ps1` (Windows: right-click, Run with PowerShell). It checks each
part, joins them and checks the ISO (`tools/split-iso.sh` makes the parts).

### Verify an installer ISO

Download the matching `.iso.sig` from the same release. For a split download,
join all parts first. The signature covers the complete ISO. SHA-256 checks
detect damaged downloads but anyone replacing the image could replace its
checksum too. **If the signature is missing or verification fails, stop.**
Older releases and testing builds may have no signature.

From a trusted, current checkout with Bash and GnuPG installed, replace
`VERSION` with your release number and adjust the filename for your edition.

```bash
tools/iso-signature.sh verify ~/Downloads/crimson-banner-VERSION-x86_64.iso
```

The helper uses a temporary keyring. Confirm the project fingerprint through
an independent trusted source. Require a successful exit and a final
`Verified … with project key 8BCEA98FE6BB214480D13B7B566DCBDB8C5187D4` line.
GnuPG may warn about unknown trust in the empty keyring. The helper checks
the primary fingerprint directly. Check the intended version separately,
since an older authentic image can still have a valid signature.

### Install on an existing system

**On Arch, CachyOS or EndeavourOS** (the supported way):

```bash
git clone https://github.com/KaiserCS/CrimsonBannerOS.git
cd CrimsonBannerOS
./install-arch.sh               # build, sign and install the packages; run it again to update
```

Run it as yourself: it asks for your password when it needs one. It builds the packages from the source, signs them
into Crimson Banner's own pacman repository (`/srv/crimson-banner`) and installs them with pacman. It then offers to
switch the login screen to Crimson Banner's own. When it's done, sign out and choose **Crimson Banner OS**.

| | |
|---|---|
| `./install-arch.sh --pull` | `git pull` first, then build and install |
| `./install-arch.sh --extras` | also the optional programs: drives, users, video, screen reader, screenshots, recording |
| `./install-arch.sh --login-screen` | switch to the login screen without asking |
| `./install-arch.sh --uninstall` | remove everything (the previous login screen comes back) |

**Elsewhere:** build it (below), then `sudo ./install-session.sh` adds it to your login screen as a session. It needs a
graphics card with a KMS driver (`/dev/dri/card*`), as any Wayland desktop does.

## The login screen

```bash
crimson-greeter-setup preview        # look at it in a window first (any password works, nothing starts)
sudo crimson-greeter-setup enable    # use it from the next start
sudo crimson-greeter-setup disable   # back to the previous login screen
```

If it ever fails to come up twice in a row, greetd's text login takes over until the next restart, so it can't
lock you out. The reason is logged in `/var/cache/crimson-greeter/greeter.log`.

### Keyboard and screen reader

With Orca installed, press **F2** at the graphical login screen to start or
stop the screen reader. The preview leaves your current reader alone.
Use **Tab** and **Shift+Tab** to move between controls and **Enter** to
submit. **Escape** clears the current answer and returns to the password
prompt. After signing in, use **Super+Alt+S** to toggle the desktop reader.
On the lock screen, **Escape** clears the password and keeps the session locked.

| Desktop shortcut | Action |
| --- | --- |
| Super | Open Start with focus in Search |
| Super+T | Focus Start on the taskbar, then use the arrows or Tab to move |
| Super+B | Focus the first tray icon, or Quick Settings when the tray is empty |
| Menu or Shift+F10 | Open actions for a focused app in a Start list, taskbar or tray |
| Super+N | Open the sidebar with focus on Do Not Disturb |
| F6 in the sidebar | Switch between notifications and Quick Settings |
| Ctrl+F in Settings | Find a page, press Down to focus a result and Enter to reach its controls |
| F6 in Settings | Switch between the selected page in the sidebar and its controls |
| Ctrl+F in Software | Search for programs and packages, press Down to focus a result and Enter to see details |
| F6 in Software | Move between the sidebar and page. In a build review, focus Cancel |
| Escape in Software | Close a review or return from details to the result |
| Ctrl+N in Writer | Start a blank document. Press F6 to focus the document |
| F6 in Sheets | Move between the current cell and the formula bar. Press F2 in the grid to edit a cell |
| F6 in Slides | Focus the slide. Use Left and Right to select an object, Enter to edit text and Escape to finish |
| Tab or Shift+Tab | Move forward or back through controls |
| Space | Toggle the focused switch or activate a button |
| Ctrl+Alt+T or Super+Enter | Open Terminal |

Super+T previously opened Terminal. Press Escape to close the sidebar or
an app menu. Notifications announce the sender when the desktop is unlocked
and Do Not Disturb is off. To read the message, open the sidebar.

See [accessibility test results](HARDWARE.md#keyboard-and-orca) for the
checks completed so far.

## Screen sharing and screenshots

See the [hardware results and real-call checklist](HARDWARE.md) for verification steps.

For calls and streaming, use an app that supports the desktop portal.
Select **Window** to share one application window, or **Monitor** to share
everything on a display. Click **Share** to confirm or press Escape to cancel.
The app decides which types it requests. If only monitors appear, cancel
before sharing anything private. A window share includes its embedded content.
Separate dialogs and other windows can stay hidden from the audience.
Closing the selected window ends its capture.

Locking the session stops active Wayland capture connections and blocks
screenshots and window previews. Start a new share after unlocking.
Previously delivered frames can remain visible in the receiving app.

For local captures, use Print, Shift+Print, Screenshot or Screen Recorder.
Ordinary apps and standalone `grim` or `wf-recorder` commands cannot request
raw Wayland capture. The installed tools are allowed when launched by
the corresponding desktop controls. The shell replaces its old automatic
picker configuration on login. If you maintain a custom
`~/.config/xdg-desktop-portal-wlr/RedStar`, check that it asks before sharing.

The compositor restricts virtual keyboard and pointer access to keep apps
from approving the picker. It trusts the installed Squeekboard keyboard.
For automation, set `REDSTAR_TRUSTED_INPUT` to the absolute path of one
trusted executable before starting the compositor. This permits that tool
to send input throughout the session.

## Updates

- **The system** (Settings → Software Updates). On Arch this goes straight to pacman: `checkupdates` lists the
  updates, and installing runs `pacman -Syu` behind the password prompt. Other systems go through PackageKit.
- **Crimson Banner OS itself:** on a system installed from the ISO, with the rest of the system: each release's
  packages are published as the signed `[crimson-banner]` pacman repository (`tools/publish-os.sh`), so Software
  Updates brings them. On a machine set up with `./install-arch.sh`: `./install-arch.sh --pull` (it builds your own
  `[crimson-banner]`). `crimson-repo status` shows which you have.
- **The update channel:** releases, or testing, which is builds of main before they're released (Settings → Software
  Updates → Update channel, or `sudo crimson-repo channel testing`; `releases` goes back). Both are the same
  `[crimson-banner]` repository on two servers. Testing gets each release too, so it never falls behind.
- **Programs from Software:** its Installed page, with Update all.

### Space for updates

Software and Settings use pacman's `CheckSpace` for system upgrades. Pacman
checks the download cache and installation filesystems. New ISO installations
also enable this for terminal updates. On older systems, enable `CheckSpace`
under `[options]` in `/etc/pacman.conf` for the same terminal checks.

With Crimson Banner's Snapper or Timeshift hook active, pacman checks again
before and after snapshot creation, before changing packages. It reserves
512 MiB on the root filesystem and asks for the estimated full replacement
size plus 512 MiB on the filesystem holding `/usr`. The reserve is shared
when these are on the same filesystem. This conservative estimate uses
repository sizes and falls back to the installed size for local upgrades.
It cannot predict every change made by installation scripts. If space runs
short, free the amount shown on the named filesystem, then retry. Snapshots
already created are kept.

See [live ISO recovery](RECOVERY.md) for permanent Btrfs and ext4 restores from a text console.

### Recovery for an existing ext4 installation

Once the update containing `crimson-ext4-recovery` is installed, you can enable
system restore points without repartitioning. The first update that delivers
the helper is unprotected. Keep a separate backup of personal files.

1. Install Timeshift if needed with `sudo pacman -Syu --needed timeshift`.
   Open Timeshift, select **RSYNC**, and choose a trusted Linux filesystem
   with room for a system copy. A separate drive also protects against disk
   failure. The copy can contain system secrets. Choose an encrypted
   destination if needed.
2. Leave home directories excluded. Under **Filters**, add the exclusion
   pattern `/var/lib/pacman/db.lck` so restoring won't bring back a package
   manager lock. Save the settings.
3. Run `sudo crimson-ext4-recovery enable`. This takes the first snapshot
   before enabling automatic snapshots. Check `crimson-ext4-recovery status`
   and `sudo timeshift --list`.

Keep the selected drive connected during upgrades. A failed snapshot stops
the transaction. Reconnect the drive or free space and retry. Review and
remove older on-demand snapshots in Timeshift as needed. Running
`sudo crimson-ext4-recovery disable` stops automatic snapshots and keeps
the copies. Run enable again to confirm a new destination.

**If an update breaks the system**, boot a live ISO containing Timeshift,
connect and unlock the snapshot drive, and open Timeshift. Select RSYNC,
the snapshot drive, then the last working **Before pacman upgrade** snapshot
or the initial recovery point. Choose Restore. Verify the installed root,
boot and EFI partitions against `lsblk -f`. Leave personal files excluded.
Review the proposed changes before confirming. Restoration overwrites system
files, package versions and settings. Restart from the installed disk.

## Publishing our own apps

Programs made for Crimson Banner OS are published to Software without an OS release. Each is a folder in `apps/`,
and one command builds it, signs it and uploads it:

```bash
tools/publish-app.sh apps/planner
```

Software checks the catalogue's signature against the project's key before showing anything. The details are in
[apps/README.md](apps/README.md).

## Building and testing

```bash
sudo pacman -S --needed base-devel meson ninja vala wlroots0.20 xorg-xwayland xcb-util-wm \
                        webkitgtk-6.0 gtk4 json-glib libsoup3 vte4 libarchive libxml2 libspelling nettle grim
./check.sh                         # build everything and run every test: the authority on whether a change is good
./check.sh --packages              # also build the Arch packages
compositor/build.sh && shell/build.sh
PATH="$PWD/compositor/build:$PATH" shell/build/crimson-shell   # the desktop in a window on your current one
```

`./check.sh` runs redstar-comp's tests headless, Crimson Online's unit tests and
self-test, every Vala program's tests (the desktop's, the login screen's, the utilities', Software's and our apps'),
draws each program headless inside redstar-comp, starts the desktop for real inside it, and runs the scripts' tests.
It skips the parts whose libraries aren't installed, and says so. CI (`.github/workflows/check.yml`) runs the same
checks on every push. It also builds the Arch packages, installs them with pacman, and publishes a test app end to
end.

**No network needed:** everything builds from the distribution's own packages; no language's package registry is
used.

## Versions

See [signing key recovery and rotation](SIGNING.md) before changing release signers.

Releases are numbered **YY.MM.N**: the year, the month, then a fix number. `VERSION` holds the latest release, and
`tools/version.sh` gives every part of the system the same version. A build after a release reads like
`26.11.1+5.g1a2b3c4`: 5 commits later, at commit `1a2b3c4`. `tools/release.sh` makes a release: it sets
`VERSION`, writes the [changelog](CHANGELOG.md), commits and signs the tag with the project key. Even `--no-check` requires a verified signature.
Pushing a verified release tag triggers ISO builds for
GitHub Releases. Then, on the computer with the project's signing key:

```bash
tools/publish-os.sh                  # installed systems get the newest release as an update
tools/publish-os.sh --tag v26.12.0   # or a particular one
tools/publish-os.sh --testing        # main, as pushed, to the testing channel, whenever it's worth trying
```

It builds the packages from the release's tagged commit (in a temporary copy: nothing is checked out), signs them
with the project's key and uploads the `[crimson-banner]` repository to the `os-x86_64` release, and to
`os-testing-x86_64` too unless testing already has something newer. `--testing` builds `origin/main` the same way
and uploads it to `os-testing-x86_64` only. The project's key
is `8BCE A98F E6BB 2144 80D1  3B7B 566D CBDB 8C51 87D4` (since 26.12.3: the first one, `19E7 1BAC … 98BE ECA0`, was
lost when the computer it was on was wiped, and is retired); the script won't sign a published release with another. The first time, it writes `software/crimson-banner.gpg` and `software/os-repo`: commit them,
and ISOs built from then on turn updates on when they install (`crimson-repo enable os`; on a system installed
before, run that once by hand).

## Project layout

| | |
|---|---|
| `shell/` | the desktop: crimson-shell and its services, with their tests |
| `utilities/`, `software/` | the apps (Settings, Files, Terminal, Writer…) and Software, with their tests |
| `greeter/`, `crimson-gtk/` | the login screen, and the GTK theme everything shares |
| `compositor/`, `browser/` | redstar-comp and Crimson Online, each with its tests |
| `assets/` | the wallpapers, sounds, app pictures and the login screen's background |
| `packaging/` | the Arch packages (`arch/PKGBUILD`), sessions, login screen, PAM |
| `installer/` | the installer: crimson-installer (GTK 4) and crimson-install-system, the part that runs as root, with their tests |
| `iso/` | the installer ISOs: archiso profile, Calamares settings, the three variants, kernel recipes |
| `apps/`, `software/` | our own apps for Software, and its catalogue and key |
| `tools/` | releases, versions, the package repository, publishing apps |

Internal names use the prefix `redstar`: `redstar-comp`, `redstar-online`, `redstaros-session`,
`org.redstaros.Shell` and `~/.config/redstaros`.

## Licence

Copyright (C) 2026 The Crimson Banner OS contributors.

Crimson Banner OS is free software: you can redistribute it and/or modify it under the terms of the GNU General Public
License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later
version (SPDX: `GPL-3.0-or-later`). It is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY;
see [LICENSE](LICENSE) for the full text.

It uses GTK 4 and GLib (LGPL-2.1-or-later), GStreamer (LGPL-2.1-or-later, linked dynamically), wlroots (MIT), WebKitGTK (LGPL/BSD) and other
libraries under GPL-compatible licences; their own terms still apply to them. Music's and Video's look follows CDPlayer by Kizarov3 (MIT); its notice is in
`utilities/NOTICE-music`.

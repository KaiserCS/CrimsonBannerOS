# The desktop: how it works now

The desktop is Vala and GTK 4 in one process, `crimson-shell`, running inside our Wayland compositor,
`redstar-comp`. It replaced the C# shell and the X11 session on 12 Dec 2026. The
[archived plan](DESKTOP-PLAN-ARCHIVE.md) keeps the decisions, the order of work and the dated entries
behind each feature. Open work is in the [roadmap](ROADMAP.md#p3--improve-daily-work), looks are in
[Design](DESIGN.md), and build and picture commands are in [Development](DEVELOPMENT.md).

When behaviour changes, change this page in the same change. Leave the history to Git and the archive.

## The parts

| Part | Where | What it does |
| --- | --- | --- |
| `crimson-shell` | `shell/src/` | the wallpaper and icons, taskbar, Start, Alt+Tab, Task View, Snap Assist, notifications, lock screen and `org.redstaros.Shell` |
| The session library | `shell/session/` | settings, programs, search, windows, virtual desktops, tiles and the other services, without GTK so tests need no display |
| `crimson-panels` | `utilities/src/panels.vala` | the sidebar, the clipboard history, the emoji (`emojipanel.vala`) and Ctrl+Alt+Delete's menu |
| `redstar-comp` | `compositor/` | windows, outputs, title bars, input, the lock and window pictures |
| `crimson-greeter` | `packaging/greeter/` | the graphical login screen |

- **Where windows go.** The shell gives its own windows roles (`desktop`, `dock`, `panel`, `notification`,
  `sign`, `lock`) over the compositor's socket, and the compositor places them.
- **Starting.** `crimson-shell --session` sets the scale, pointer and keyboard, then becomes
  `redstar-comp -- crimson-shell`. On another desktop it opens redstar-comp as a window with itself inside.
  There it isn't the session, so it starts no autostart programs and Shut down only closes Crimson Banner.
- **What must stay compatible.** `~/.config/redstaros/settings.json` and its keys (keys the shell doesn't
  know are kept), the app ids, and the `org.redstaros.Shell` name and methods
  (`shell/data/org.redstaros.Shell.xml`).
- **X11.** X11 programs run through Xwayland. There is no X11 session, so a computer without a KMS display
  device goes to the text login and is told why.

## Taskbar

- One on each screen, along any edge (TaskbarPosition). Down a side it is a 56 px column. Each shows its own
  screen's windows unless TaskbarAllScreens is on. The first has the other programs' tray icons.
- Resting on a button shows pictures of its windows. The button's menu has recent files, window actions,
  and pin and move commands. Pins can be dragged or moved from the menu.
- The network, volume, battery and clock are one button that opens the sidebar. A dot on the clock marks
  unread notifications. The microphone beside Task View opens [Voice Assistant](apps/models/README.md#taskbar-microphone).
- The glass has a tint (TaskbarTint) and opacity (TaskbarOpacity). A pale tint is deepened to keep white
  labels at 4.5:1. Start, the sidebar, the clipboard history, notifications and glass title bars take the same
  tint. High contrast makes them solid.

## Start

- The search box is at the top, Recent on the left and the pinned tiles on the right. All apps swaps them
  for every program, by kind and from A to Z.
- Typing searches programs, sums, Settings pages, files and folders in the home folder, the web and Software.
  Enter opens the best match.
- Tiles are small, medium, wide or large, in named groups that fold (StartTiles). Drag a tile to move it, or
  use its menu to resize it, switch its live preview or unpin it.
- Live tiles read only what is already on this computer and fetch nothing. Small tiles keep filenames,
  photos, appointments and media titles private.
- Start keeps the size it is dragged to, or fills the screen. Ctrl+K goes to search. Esc clears the search,
  goes back, then closes.
- Super+X, or the right button on Start, opens a menu with Settings, Task Manager, Disks, Terminal and power.

## Sidebar and notifications

- Super+N, Super+A (with focus on Quick Settings) or the clock opens one panel with the calendar and next events, notifications with Do not disturb,
  what's playing, the volume and sound output, quick switches, and the person with Settings and power.
- The shell serves `org.freedesktop.Notifications`. Do not disturb holds back pop-ups and their sounds.
  Quiet hours and grouped repeats are still [open work](ROADMAP.md#p3--improve-daily-work).
- The clipboard history (Super+V) keeps the last 30 texts in memory, pinned first. It leaves out texts over
  64 KiB and those a password manager marks as secret.
- Super+. (or Super+;) opens the emoji panel: all of Unicode's, with search, skin tones, the ones used lately and a
  group of our own drawings. The one picked is typed into the window that was in use, as text where the program has said
  it has a text box (text-input) and as keys otherwise. Shift picks several. The recent ones and the tone are kept in
  `~/.config/redstaros/emoji`, on this computer only. redstar-comp types only what the session's shell sends, and the
  shell passes on emoji and nothing else, so no program can use this to press keys in another's window.

## Windows and virtual desktops

- Alt+Tab shows one scrolling row of window pictures, or a 3D stack (AltTabStyle). A quick Alt+Tab switches
  without showing it.
- Task View (Super+Tab) shows the windows with the desktops in a tray below. Drag a window onto a desktop to
  move it. Up and Down move between rows, Delete closes a window and F2 renames a desktop.
- Dropping a window at a side or corner snaps it, and Snap Assist offers the other windows for the space left.
- redstar-comp makes the window pictures when a view opens and refreshes them while it stays open.
- Title bars are brushed metal or glass (WindowChrome).

## Desktop icons

- They are the Desktop folder's files, with the Trash and optionally the home folder, on the first screen.
  Other screens show the wallpaper. Places are kept in `desktop.json`.
- Icons take box selection, the arrow keys, typing a name, F2, Delete, copy and paste shared with Files, and
  drag and drop to folders, the Trash and other programs.

## Lock screen, idle and accessibility

- Super+L, Start, the sidebar, logind and the idle timer all lock. redstar-comp hides the desktop on every
  screen, and only the session process it started can unlock over its socket.
- The password goes through PAM, unless a separate lock password is set and chosen. A PAM error leaves the
  session locked.
- Lockers using `ext-session-lock-v1` also work. If one disconnects without unlocking, the desktop stays
  hidden and the shell asks for the password itself. This needs the shell to be the compositor's child.
- Super+Alt+S turns Orca on or off. Super+Ctrl+O shows the on-screen keyboard (Squeekboard).
- Reduce motion turns off sliding and fading. The shortcuts are listed in Welcome and Settings.

## Background services

A drive plugged in is mounted, with an offer to open it. Once a day the desktop looks for system updates and
says so. With "Style other programs" on, GTK, GNOME and Qt programs follow the theme, accent, pointer and font.
Calendar's events remind when they come.

## Checking a change

`./check.sh --app shell` builds the shell and runs its tests, and `shell/test/in-session.sh` runs it inside
redstar-comp and takes pictures. Tests can't answer for real screens, sound, suspend, Orca or tray icons, so
use the [hardware checklist](HARDWARE.md) for those.

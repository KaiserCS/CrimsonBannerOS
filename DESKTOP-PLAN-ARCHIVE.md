> **Historical record, 10 to 20 Dec 2026.** See [the desktop guide](DESKTOP-PLAN.md) for how the desktop works now and the [roadmap](ROADMAP.md) for open work. The entries below are kept as they were written, so later ones correct earlier ones.

# The desktop in Vala: plan (10 Dec 2026, decided the same day)

The last part of ROADMAP 5, "Off .NET and Avalonia": the desktop itself.

**Switched over, 12 Dec 2026, as the owner asked ("Remove C# completely").** The desktop in Vala is the session
("Crimson Banner OS" at the login screen, and the live ISO's); `RedStarOS/`, `tests/`, .NET, the NuGet feed and the
AppImage are gone. What below speaks of "the C# shell" is how it was, kept for the reasons it gives.

**Decided by the owner, 10 Dec 2026:**
- Q1: the services inside the desktop program, kept as a separate library.
- Q2: the redesign is left to the work ("full free rein"), to be adjusted once it's done. The one direction given:
  the clock and the notifications merge into one, more useful sidebar.
- Q3: nested redstar-comp, in place of Xephyr.
- Q4: a new `shell/` directory.
- Q5: the X11 session stays. *Changed 11 Dec 2026:* the X11 session retires together with the C# shell (below,
  "Retiring the X11 session"). X11 programs keep running, through Xwayland.

**Done first, 10 Dec 2026:** the sidebar (D3), in `crimson-panels`, so it works with today's desktop. It holds the
time, the month with the chosen day's events, what's playing (any MPRIS player), and the notifications grouped by
program. It is the height of the screen above the taskbar, at the right, opened by the clock or Super+N. The bell
left the taskbar; a crimson dot on the clock says something is unread. The calendar shows the week, and opens to
the month with a button (remembered), so the notifications keep their room on small screens.

**Then, as the owner asked (10 Dec 2026):** Quick Settings joined the sidebar, so there is one panel at the right:
who you are (with the battery), eight tiles four to a row, the volume, the time and calendar, the day's events,
what's playing, the notifications, and Lock, Log off, Restart and Shut down at the foot. The network, volume and battery icons
and the clock are one taskbar button that opens it (they were two buttons opening the same panel, the owner noticed). Today's day is a small circle centred on its number, with the event dot below it.

**Begun, 10 Dec 2026:** `shell/`, with step 1 (the D-Bus description in `shell/data/`, which a C# test keeps the C#
shell's copy identical to, and a settings fixture both shells' tests read) and the first service of step 2: the
settings file, read and written key by key, keeping keys it doesn't know. Built and tested by `check.sh` and CI.

**Then, the same day: the rest of step 2's first half, and step 3 as a testing session.** In `shell/session/`, with
[unit tests](DEVELOPMENT.md#shell-session-tests) and fixtures in `shell/test/fixtures/`, we covered programs (.desktop files; our own apps
are .desktop files too, so one list holds everything and the C# shell's pin ids keep working), Start's search
(programs ranked, sums, files in the home folder), the window list and the virtual desktops from redstar-comp's
lines, the connection to redstar-comp, where the desktop's icons sit (desktop.json), the taskbar's buttons, and the
network, battery and volume. `crimson-shell` (`shell/src/`) is the desktop (wallpaper and slideshow, the Desktop
folder's icons, kept where they're dragged), the taskbar (Start, pinned and running programs, the status-and-clock
button opening the sidebar), Start (search first, one list by what programs do: D2), the global shortcuts, and the
part of `org.redstaros.Shell` the panels ask for. It is offered at the login screen as **"Crimson Banner OS (new
desktop, testing)"** (`redstaros-session --testing`: `crimson-shell --session`, which becomes `redstar-comp -- crimson-shell`). redstar-comp now tells a
client that says `hello all` about X11 windows too, so the new desktop reads no X11 itself.

**After the owner's first look (10 Dec 2026): the C# shell's Start and banner back.** The one-list Start (D2) was too
plain and the banner too simple beside the old ones, so both are ported as they were: Start has the search box across
the top, a rail with the two tabs (our apps, Linux apps, the distribution's logo on it) each with Home, All and its
kinds and how many in each, Home's pinned tiles (up to twelve) and recent programs, search grouped (a sum, our apps,
Linux apps, then Settings' pages, files and folders and the web, or "Find … in Software" when nothing is installed by
that name) with the best match a card that Enter opens, a right click to pin to Start or the taskbar, and the foot
with your picture and name, Settings and Power (lock, log off, restart, shut down). Pins and recent programs keep the
C# shell's keys. The banner is drawn to the C# shape (the rod on the taskbar's top edge, the graded cloth with its
swallowtail, the white star), easing lower and lighter when pointed at and open; the round badge too
(`StartBanner`). Our apps show their own pictures, compiled into the shell, whatever the icon theme; a program
without an icon gets its initial on the same graphite plate.

**Alt+Tab and Task View (10 Dec 2026).** Alt+Tab shows a centred row of window tiles (icon and title, the next one
chosen) after a moment, so a quick Alt+Tab just switches; Tab and Shift+Tab or the arrows move, letting go of Alt goes
there, Esc cancels, and a click picks. It lists this desktop's windows, most recent first, or every desktop's with the
"Alt+Tab shows windows from all desktops" setting. Task View (Super+Tab, or the taskbar's new button beside Start) fills
the screen: the windows as cards (a close button each; a right click moves one to another or a new desktop, or shows
it on every desktop), and along the foot the desktops with their wallpaper and their windows' icons, which you can
rename (double click), close or add, and drag a card onto. Cards show the program's icon, not a picture of the window,
until redstar-comp can hand one over (D4). `shell/test/keys.c`, a virtual keyboard of our own, holds Alt+Tab and
presses Super+Tab in the in-session test, which takes a picture of each.

**Settings in the new desktop (10 Dec 2026, the start of step 5).** Settings (crimson-settings) lists its pages only
when the desktop answers it on the session bus, so in the testing session it showed five. The new desktop now answers
what it asks first, and every change it makes (`session/shellsettings.vala`: GetSettings, SetSetting, SettingsOverview,
Accents, SettingsPages, AppearanceOptions and AppearanceChoices, SetNightLightHours): the C# shell's keys with its
defaults, each value checked, saved with the type the C# shell writes, so both desktops read the same file. Not yet:
what pages fetch for themselves (default and startup apps, diagnostics, network interfaces, users, screens, keyboard
layouts, Crimson Online's data), which say they're unavailable, and applying fonts, pointers and night light.

**Apps, displays, night light and power (10 Dec 2026).** Next, the pages that read for themselves: the default apps
(`session/defaultapps.vala`, the same `default-apps.json`, and opening a file honours it), the programs that start at
sign-in (`session/autostart.vala`, XDG autostart as the C# shell read it; the desktop starts them when it is the session),
Displays (`DisplayOutputs`, `SetDisplayOutput` and `SaveDisplayOutputs`, asked of redstar-comp, which `Comp.query` now
waits on), night light (`session/nightlight.vala`: the tint, set hours or sunset from the time zone's place, and whether
the screens take it), and the screen-off and sleep timers (`session/idle.vala`). The taskbar's tooltips now sit a gap
above it, as the C# shell's did, and the clock's date is in the regular weight. Not yet: the clock's unread dot (no
notifications here yet), night light's two-second fade, and answering org.freedesktop.ScreenSaver for X11 programs.

**Notifications and the sidebar's order (10 Dec 2026).** The new desktop serves org.freedesktop.Notifications
(`src/notify.vala`, kept in `session/notifications.vala`): a pop-up in the bottom right corner (redstar-comp puts a
"notification" window there, above the taskbar), unless Do not disturb is on; the clock's unread dot; and in the
sidebar each one opens its program when clicked (or the program's own default action) or goes with its ×. The
sidebar (crimson-panels) was reordered for what people come to it for: the date and the next event first, then the
notifications with Do not disturb beside them, the week and the day's events (with a field to add one), what's
playing, the volume and three switches (dark mode, night light, the network), and the person with Settings and the
power button, which shows Lock, Log off, Restart and Shut down. The big clock and the Wallpaper, Task View, Clipboard
and Screenshot tiles went (each has its key or button); the panel is as tall as what it shows.

**Start's Home (10 Dec 2026).** Start in the new desktop (`src/start.vala`) opens on Home, built for what people
open it for: the search box, then the pinned apps as a grid (six to a row, at most two rows), then Recent, the
programs used lately that aren't pinned beside the files and folders opened lately (GTK's recently-used list,
`session/recent.vala`). The rail of kinds and the switch between our apps, Linux apps or both moved into "All apps",
listed A to Z under letters. Home scrolls rather than growing: the pins were in a flow box that asked for a row per
tile and pushed Start off the screen. The keyboard: Down from the search box into the tiles, the arrows across them
and on into Recent; Esc clears the search, then goes back to Home, then closes Start. The C# shell's Start is
unchanged (it reads StartSection "both" as its own apps).

**Start's tiles (10 Dec 2026).** The pinned apps are tiles now (`src/tiles.vala`, kept in `session/tiles.vala`), as
Windows 10 had them: graphite, small, medium, wide or large, in named groups packed six cells wide, the groups in as
many columns as Start is wide, Recent in a column on the left. Live tiles say what's new from what's already on the
computer: Calendar the next events (events.json), Files the last file opened, Notes the newest note, CD
Player what's playing (MPRIS), and any tile its app's notifications as a count. Since 17 Dec 2026 also Weather the
place it showed last (its own cached forecast, so Start fetches nothing), Task Manager the memory in use, Disks the
home folder's free space, Screenshot and Camera the newest picture filling the tile, Screen Recorder and Voice Memos
the newest recording, Writer, Sheets and Slides the document of theirs opened last, and Image Viewer the picture
opened last (`session/live.vala`; the pictures are scaled once and kept while the file is unchanged).
The Weather tile wears its sky: a colour for clear, cloudy, overcast, fog, rain, snow and storm, by day and by night
(`look.vala`, `sky-…`), and the sky painted on it, skeuomorphic rather than a line icon (`src/skyart.vala`): a glowing
sun, a cratered moon among stars, clouds lit from above with shadows under them, glassy rain, soft snow, mist and a
lightning bolt, under a glassy sheen with an inner shadow and shadowed words. A large Weather tile also shows the next four hours
along its foot, each with its own small sky and temperature, in a sunken glass well. While Start is visible, live tiles
reread local data every 30 seconds. Task Manager and CD Player check memory and playback every three seconds.
Files, Writer, Sheets, Slides and Image Viewer cycle through up to three recent items every six seconds, starting
with the newest when Start opens. Notes has the app's stitched binding and ruled paper. The small pad
shows no text. Medium, wide and large pads show the latest note, with its first line in bold and more room for
the body as the tile grows.

The other live tiles draw the objects from their apps in `shell/src/tileart.vala`. Calendar turns its ring-bound
pad to the next event's date. Files puts the recent item's name and age on the cover of a tabbed folder.
Long filenames shorten in the middle to keep the extension visible.
Writer shows a manuscript, Sheets a grid and Slides a projection screen.
Studio holds all three in one stitched portfolio. Its illustrated pages use each app's colour from Studio and
keep recent filenames private at every size.
Camera frames the last photo in a viewfinder, Screenshot shows a monitor and Image Viewer a print. Screen Recorder
has a clapperboard, Voice Memos a cassette and Music a disc with the player's state and progress, when available.
Task Manager and Disks share the apps' gauge (`utilities/src/gauge.vala`). The needles show the proportion of memory
in use and the share of the home drive that's full. The disk readout gives the space still free.

Stationary pins (`shell/src/stationarytile.vala`) set their illustrations above a raised nameplate.
System Settings shows meshing gears, Terminal an amber screen and Calculator a keypad. Crimson Online,
Paint, Clock, Software, Unpack, Messenger and Video also have drawings sized to the available space.
The clock hands and calculator display are fixed illustrations. Games put their pieces in a cabinet.
Other programs and apps with live previews switched off keep their own icons. Small pins omit the nameplate.

Small tiles keep filenames, photos, appointments and media titles private. The small calendar shows today and
the two small gauges keep their readings. Turn a live tile off to hide its preview and return to the app icon.
Drag a tile to move it (before another,
to a group's end by its heading, or to "Drop here for a new group"); its right button resizes it, turns it live or not,
moves it to a new group or unpins it; a group's heading renames it. Start is as big as you drag it (its top and right
edges; StartWidth, StartHeight), 884 × 600 at first on a screen 1200 wide or more, and the button beside the search
box fills the screen above the taskbar (StartFullScreen). The tiles are kept in StartTiles, with StartPins rewritten
beside them; pins the C# shell adds or removes are taken in, and if it drops StartTiles when it saves, the tiles come
back from StartPins in default sizes.

In Start, Ctrl+K focuses search and selects the query. The sidebar key beside search shows or hides Recent
(`StartShowRecent`). At widths below 600 px the sidebar hides automatically and All apps moves above the tiles.
Right-click a file or folder in Recent or search results, or press Shift+F10, to pin or unpin it in Recent.
Pinned paths (`StartPinnedFiles`) appear first, once each, separately from the history the live tiles use.
A group's chevron folds its tiles until expanded or Start reopens. Home and All apps crossfade unless Reduce
motion is on.

Other programs' tray icons (11 Dec 2026): `session/tray.vala` is the StatusNotifierItem watcher (or a host on
KDE's) with DBusMenu, as the C# shell's StatusNotifier.cs, and `src/tray.vala` shows the icons left of the status
button: a left click activates, a right click opens the program's menu, a middle click is its second action.

The lock screen (11 Dec 2026): Super+L, Start's Lock, the sidebar's Lock and logind's Lock (and going to sleep) lock.
redstar-comp hides the desktop scene on every output and routes input to the lock screen. The built-in
prompt uses the `lock` role. Only the session process started directly by the compositor can assign that
role to its own windows or unlock over IPC. Exiting that process ends the session. The window (`src/lock.vala`) shows the
wallpaper darkened, the time, the long date, the person's picture and name, the password, and Restart and Shut down.
The lock uses PAM (`crimson-banner`, else `login`) unless a separate lock password is both configured and
selected (PBKDF2-SHA256, `session/lockpassword.vala`). PAM errors leave the session locked. The shell accepts
logind lock requests and updates LockedHint. Only a successful password check requests an unlock.
Being idle locks too (IdleTimer).

External lockers can use `ext-session-lock-v1`. The compositor waits for every enabled output to present
a covered frame before confirming the lock. While an external locker owns the session, the compositor
refuses competing locks and IPC unlock requests. If the locker disconnects without unlocking, the desktop
stays hidden and Crimson Shell receives a request to show its own password prompt. Run the shell directly
as the compositor child for this recovery path. A standalone compositor without the shell can remain
covered until the session ends.

The clipboard history (11 Dec 2026): redstar-comp reads the text of whatever is copied, by any program (Wayland or
X11), while the shell watches (`clip-watch`), and hands it over in base64 parts; texts a password manager marks as
secret (`x-kde-passwordManagerHint`) and texts over 64 KiB are left out. `session/cliphistory.vala` keeps the last
30 in memory, pinned first, as the C# shell's ClipboardHistory, for the Super+V panel. Copying one again sends it back
to redstar-comp, which offers it as the clipboard itself, so the shell needs no window with the keyboard.

A taskbar on each screen (D1, 11 Dec 2026): the shell makes one per monitor and follows them as they come and go;
the first has the tray. A dock's role names its screen, and redstar-comp keeps each screen's own work area (the
screen minus its own taskbar), so maximising and snapping fill the screen the window is on. redstar-comp tells the
shell which screen each window is on (`screen`); each taskbar shows its screen's windows, and the first also those on
a screen without a taskbar (TaskbarAllScreens shows every window on each). New windows open on the screen with the
pointer; Super opens Start, and Super+N the sidebar, on the active window's screen; the sidebar opens on the screen
whose clock was clicked. The desktop (wallpaper and icons) is still only on the first screen.

Snap Assist (11 Dec 2026): when a window is dropped at a side or a corner, redstar-comp says `snapped`, and
`src/snapassist.vala` offers the desktop's other windows, as the C# shell's SnapAssist, in the middle of the half left
over (a panel role with a centre). A click, or Tab and Enter, snaps one there; Esc, or a click on a window, the
desktop or a taskbar, declines. Settings' "Suggest another window when I snap a window" (SnapAssist) turns it off.

Settings before redstar-comp (11 Dec 2026): `crimson-shell --session` sets what the C# shell set before starting
redstar-comp (`session/sessionenv.vala`): the scale, the pointer's size and theme (at least 48 with the large
pointer), the keyboard's layouts and options for XKB, window shadows and fades, pointer tracing, and whether programs
use Wayland or Xwayland; then it becomes `redstar-comp -- crimson-shell`.

Settings as they change (11 Dec 2026), as the C# shell applied them: the pointer and the keyboard's layouts reach
redstar-comp at once (`cursor`, `keymap`); with "Style other programs" (on in a Crimson Banner session) GTK's
settings.ini, GNOME's settings and qt6ct follow light or dark, the accent, the themes, the pointer and the font
(`session/lookandfeel.vala`); and the sounds (`session/sounds.vala`, freedesktop sound themes) play at start-up (once the sound
server has an output), for notifications (not with Do not disturb, or a program's suppress-sound), and through PlaySound and PreviewSound.

Every method of `org.redstaros.Shell` (11 Dec 2026): what Settings still asked only the C# shell for is in the new
desktop too, as the C# shell did it: keyboard layouts (and the sign-in screen's, through localectl), the network's
interfaces, the computer's accounts (AccountsService), the profile photo and the lock password, Diagnostics (its facts,
the logs, and a zip of them, written by `session/diagnostics.vala` itself), Crimson Online's site data and history,
importing from Firefox and the Chromium family (`session/browserimport.vala`), recent documents for Studio, sleep, and
opening Welcome. The on-screen keyboard is Squeekboard (below).

The taskbar's settings (11 Dec 2026): the Task View button can be hidden (TaskViewButton), every desktop's windows
listed (TaskbarAllDesktops), and resting the pointer on Show desktop for half a second peeks at the desktop
(PeekDesktop), as in the C# shell.

The taskbar's position (17 Dec 2026): Settings → Desktop & Taskbar → Taskbar position puts it along the bottom, the
top, the left or the right of every screen (TaskbarPosition; `session/taskbaredge.vala`), and it moves at once. Down a
side it is a 56 px column: Start at the top, the program buttons below (a pin is dragged up and down, and its menu says
Move pin up or down), the network, volume, battery and a short clock at the foot, then Show desktop. Start, menus,
previews, tooltips and tray menus open away from the edge; Start is resized by the edges facing away from it. The run
bars sit on the side nearest the screen's edge, and the banner always hangs straight down from its rod. The shell
sends the strut for its edge in the dock role; redstar-comp puts the taskbar along that edge (also when it first
appears) and the sidebar below a taskbar at the top. The desktop's icons start clear of it.

The taskbar's tint (19 Dec 2026): Settings → Desktop & Taskbar → Taskbar tint colours the taskbar's glass with its
own smoked glass (unset), the accent, six deep presets or any colour from GTK's colour picker (TaskbarTint: "",
"accent" or "#RRGGBB"). A pale colour is deepened in its own hue until the white labels keep 4.5:1
(`Crimson.Theme.taskbar_tint`), and Settings names the deeper shade it will use. Opacity still applies on top, and high
contrast keeps the taskbar black. The change applies at once on every screen.

Glass title bars (19 Dec 2026): Settings → Desktop & Taskbar → Window title bars chooses brushed metal (the default)
or glass (WindowChrome). Glass title bars, and the frame's sides and foot, take the same glass tint as the taskbar,
so the tint swatches are labelled Glass tint once this choice is there. The shell sends redstar-comp
`chrome\tglass\t#RRGGBB` with the deepened tint, or `chrome\tmetal`, at start and after each settings change, and
sends metal under high contrast. `compositor/titlebar.c` paints both (glass in `glass_paint`: a frosted pane with
leaning reflections, a dark title on a white glow, and a strip of caption buttons with a wide red Close).
`titlebar_slots` places the strip's buttons for hit testing. Glass sides are 7 points instead of 3, so switching
re-lays out every window. The glass is as opaque as the taskbar (TaskbarOpacity, sent as the line's last field),
and the slider is labelled Glass opacity; windows not in use get three quarters of it, at least 20%
(`titlebar_glass_alpha`). `test/titlebar-shot.c` checks that the glass is see-through at 30%, 60% and 90%.

The sidebar in glass, and where sound plays (20 Dec 2026), as the owner asked: the sidebar (the notifications and
Quick Settings), the clipboard history, Ctrl+Alt+Delete's menu, the notification pop-up and (as asked the same day) Start are the taskbar's glass
(`panel_glass` in `utilities/src/panels.vala`, the pop-up and Start in `Look.taskbar_glass`): its tint (TaskbarTint, deepened as
the taskbar's), halfway from its opacity to solid (`Panels.glass_alpha`: 60% gives 80%, 30% gives 65%), since
redstar-comp doesn't blur what's behind and a panel holds more text than the taskbar. Like the taskbar it stays dark
with white text in the light theme; high contrast keeps the theme's solid panel. The chevron at the end of the volume
opens **Sound output**: one row for each output the sound server has (`pactl --format=json list sinks`, PipeWire's or
PulseAudio's), or one for each plugged-in port when an output has several (a laptop's speakers and headphone socket),
PulseAudio's stand-in left out. Choosing one sets its port, then makes it the default (`Panels.switch_commands`);
PipeWire, and PulseAudio since 15, move what's playing with it unless a program was sent somewhere on purpose. The
volume then follows the new output. The taskbar's glass took the same frost and lit edge, with one faint reflection (fainter after the owner found the first version shimmered); Start, the panels, the pop-up and glass title bars likewise keep only one or two faint, wide reflections. A pin being dragged is a raised key of that glass with an accent edge, over a well sunk into the bar where it will settle (`TaskRow.slot`). `crimson-panels sidebar --sample --outputs` draws the list open.

Previews, the desktop's sign and reminders (11 Dec 2026): resting on a running program's taskbar button shows its
windows as cards (TaskbarPreviews; a card raises its window, its × closes it); switching virtual desktops shows the
desktop's name for a moment (a new `sign` role in redstar-comp: centred, and it never takes the keyboard); and
Calendar's events remind with a notification when they come (`Live.take_due`, as the C# shell's CalendarStore).
The compositor also re-places the shell's notification when the taskbar first reserves its strip, so one shown at
start-up isn't left under it.

The wallpaper on every screen (11 Dec 2026): each other screen gets a desktop window of its own showing the first's
wallpaper and following its slideshow; the icons stay on the first screen, as in the C# shell. A desktop's role can
name its screen, and redstar-comp keeps one desktop for each title rather than one in all.

The background services (11 Dec 2026), as the C# shell's desktop started them: a removable drive plugged in is
mounted (UDisks2, on the system bus) and a notification offers to open it in Files; the screen reader (Orca) starts
if it was on, and Super+Alt+S or Settings' switch turns it on and off; once a day the system's updates are looked for
(pacman's checkupdates on Arch, else PackageKit) and a notification opens Updates; the portal's settings are written
for screenshots and screen sharing, and in the session the portal is restarted with this display; and Welcome opens
on the first start. The shell's own notifications can carry a button that does something in the shell.

Running on another desktop (Q3, 11 Dec 2026): `crimson-shell` started on another desktop starts redstar-comp as a
full-screen window there, with itself inside (`--windows` keeps the old ordinary windows, for development). It isn't
the session then, as the C# shell wasn't: no autostart, no idle sleep or system updates; Shut down closes Crimson
Banner, Restart starts it again and Log off locks it. As the session, Shut down and Restart go to systemd-logind and
say so when it refuses. Before this, the new desktop's Shut down turned the computer off wherever it ran.

The desktop's icons and menus (11 Dec 2026), as the C# shell's DesktopIconsView: icons are chosen with a click,
Ctrl+click and Ctrl+A, and opened with a double click or Enter; Ctrl+C, Ctrl+X and Ctrl+V copy, cut and paste with
Files (the same clipboard formats, a pasted copy named "note (copy).txt"); Delete sends to the Trash; F2 renames in
place, the extension left out of the selection; F5 refreshes. The right button opens the icon's menu (Open, Open with
Files, Cut, Copy, Rename, Delete, Show in Files) or the desktop's (View: icon size, auto-arrange, show icons; Sort by;
Refresh; Paste; New folder or text file; Open in Terminal; Display settings; Personalise: wallpapers, the next one, a
picture of your own, online, the default, Appearance). Holding Super shows the numbers 1 to 9 on the taskbar's buttons,
for Super+1…9. Calendar's agenda no longer complains when there are no events yet.

More use from the desktop's icons (20 Dec 2026, asked "add more utility to the desktop and its icon system"), still
Windows-shaped: the home folder and the Trash can sit among the icons (View → Desktop icons; the Trash by default,
kept in desktop.json's `SystemIcons`, older files read as Trash only). The Trash shows full or empty and how many
things are in it, opens Files' Trash (`crimson-files trash:///`), and has Empty Trash…, asked first with Cancel as the
default. Dragging a box on the empty desktop chooses the icons it touches (Ctrl adds); the arrow keys move between
icons (Shift adds, Ctrl+Space toggles), Home and End go to the first and last, typing a name's first letters chooses
it (the same letter again cycles), and the Menu key or Shift+F10 opens the chosen icon's menu. Icons are dragged with
GTK's drag and drop: several at once keep their places relative to each other, onto a folder or the home folder they
move into it, onto the Trash they go to the Trash, and to another program they arrive as files. Files dragged in from
other programs land where they're dropped (moved on the same drive, copied from another or with Ctrl). Pictures
show as small pictures, read in the background (up to 40 MB). An icon's menu adds Open with (the programs that open
every chosen kind, at most eight) and Copy as path; Start's menu on a program adds Add to desktop, which copies its
.desktop file to the Desktop folder. The grid's logic (the system icons, the arrow keys, typing, dragging a group,
emptying the Trash) is in `session/layout.vala` and `session/fileops.vala`, with unit tests.

The on-screen keyboard (11 Dec 2026; the owner chose Squeekboard): redstar-comp now speaks layer-shell, which places
it along the foot of the screen above the taskbar (the room it takes comes off the work area, so maximised windows
shrink to stay clear of it), and input-method v2 with text-input v3, which carry what it types into the chosen text box
and tell it when a text box is chosen. Super+Ctrl+O and Settings → Accessibility's "Show the on-screen keyboard" show
and hide it (it's started the first time); "Show the on-screen keyboard when I choose a text box" sets GNOME's
accessibility setting that Squeekboard follows. Tested in the sandbox with Squeekboard 1.43.1 from Ubuntu's archive:
tapping its keys typed "hello" into a GTK 4 search box.

The taskbar's menus (11 Dec 2026), as the C# shell's: a program's button lists its recent files (its jump list:
the files GTK's recently-used list says it opened, or of a kind its desktop entry says it opens, newest first, seven
at most, `session/jumplist.vala`); for one window, Restore or Minimise, Snap left and right, Fill the screen, and Move
to another desktop or a new one; Open another window; Pin or Unpin; and Close window or "Close all 3 windows". The
taskbar's own menu (the right button on its empty part) has Task Manager, Show desktop (or Show open windows), the
Task View button and Taskbar settings. While a menu is up the buttons aren't rebuilt (the click that opened it made
the taskbar active, and the rebuild took the menu's button away: the first right-click did nothing), and no tooltip
or preview covers it. A button's tooltip could show a freed string, a box with "0001" in it; fixed.

Pinned buttons can be dragged into another order (17 Dec 2026). Hold one and move it along the pins: it lifts (8%
bigger, 2 px up, on a lighter plate) and follows the pointer, and the other pins slide aside in 150 ms to show where
it will go. Let go and it settles there in 200 ms, the order is saved (PinnedApps) and every taskbar shows it; Esc
puts it back. It can't leave the pins, giving a little at either end. A pin whose program is gone keeps its place
among the rest. From the keyboard, the button's menu has Move pin left and Move pin right, which slide the same way.
Reduce motion puts the buttons in place at once; the held one still follows the pointer. A click is still a click: the
drag starts only past GTK's drag threshold, and then the button doesn't open its program. The row is
`src/taskrow.vala` (laid out as the box it replaces was, right to left too), the new order `Tasks.move_pin`.

The lock and sign-in clocks with 12-hour time (11 Dec 2026): AM and PM sit after the digits, smaller, and an invisible
copy of them on the left keeps the digits themselves in the middle of the screen (they had moved left by the width of
"PM"). Start against the C# shell's (11 Dec 2026): search, the rail and its tabs, the tiles, Recent, Pin to Start and
to the taskbar, and the foot with your picture, Settings and Power all match; Power has Sleep too, as on Windows, when
the desktop is the session (in a window on another desktop the computer isn't ours to put to sleep).
The status button's spacing (11 Dec 2026): without a battery its empty box kept a gap of its own, and the unread dot
added another, so the clock stood about three gaps from the icons; now every gap is 10 px and the dot sits inside
the last one.
Alt+Tab and Task View against the C# shell's (11 Dec 2026): Alt+Tab matches (the desktop in use's windows or every
desktop's, most recent first, Tab and Shift+Tab and the arrows, Esc, a click, a quick Alt+Tab switching without
showing it). Task View matched but for the keyboard: Left and Right now go on from the windows into the desktops and
"New desktop", and a desktop card shows where the keyboard is.

Every part of the testing session is in now (steps 4 and 5). The new desktop gets no X11 session: that retires with the C# shell (decided 11 Dec 2026).

## Where it stands

Everything but the desktop has left the C# shell (`RedStarOS/`). The apps, Settings, the login screen, the panels
and the password prompt are all Vala and GTK 4 now. What's left is about 17,900 lines:

| Part | Lines | What it is |
|---|---|---|
| Windows (`Views/`) | 4,200 | the desktop window (wallpaper, icons, toasts), the taskbar, Start, Alt+Tab, Task View, Snap Assist, taskbar previews, the lock screen |
| Styles (`Styles/`) | 800 | Shell.axaml and the high-contrast and no-compositor variants |
| Services (`Services/`) | 12,600 | about 90 files, a fifth of them touching Avalonia (list below) |
| Tests (`tests/RedStarOS.Tests`) | 2,900 | xUnit, 31 files |

When it's done, .NET and Avalonia leave the system. The "UI toolkit" and "Runtime" layers (weight 3 each) become
commons: 17 of 18 layers, weighted 31 of 33 (94%). The exception ".NET and Avalonia under the shell" (review
2027-05-27) ends, and with it the local NuGet feed (`tools/packages.sh`), the lock files and the .NET parts of CI and
the AppImage.

No new dependency is needed. Everything below is GLib, GIO (GDBus), GTK 4, libX11, the polkit library already
added, and our own compositor and window manager. **FSF check:** all of them are already in the dependency table,
under GPL-compatible licences. I considered gtk4-layer-shell (MIT, one maintainer) for placing the taskbar on
Wayland and left it out: redstar-comp's own roles already do this, and the panels now prove the approach on both
Wayland and X11.

## What the services become

| Today (C#) | In Vala | Why |
|---|---|---|
| `DBus.cs` (our own D-Bus client, 607 lines), `ShellService`, `ShellSettings` | GDBus, with `[DBus]` interfaces | GLib's own; the hand-written message code goes |
| `NotificationServer`, `StatusNotifier`, `SystemTray` (tray icons, DBusMenu) | GDBus | the same protocols, much less code |
| `X11Desktop` (window list, EWMH, key grabs), XRandR gamma for night light | **gone** (11 Dec 2026) | the X11 session retires with the C# shell; redstar-comp already tells the shell about X11 programs' windows |
| `CompIpc` | GIO's socket and data stream | the same line protocol |
| `SettingsStore`, `DesktopEntries`, `DesktopLayout`, `SearchIndex`, `RecentDocs`, `DefaultApps`, `Places`, `RegionSettings`, `VirtualDesktops`, `NightLight` (the sunset arithmetic), `CalendarStore`, `ClipboardHistory`, `UpdateChecker`, `RemovableDrives`, `IdleManager`, `Autostart`, `SystemSounds`… | nearly line for line, in a GLib-only library with unit tests | the services are most of the code, and the least risky part |
| `NativeIsolation`, `Graphics`, `WaylandShell`, `SkiaDraw`, `AccessibleNames`, `PointerTrace`, `Icons`, `AdaptiveIcons`, `Brand`, `Dialogs`, `AppHeader`, `ResponsiveGrid`, the launchers, `Styles/` | **gone** | they work around Avalonia, or GTK and `crimson-gtk/` already do the job |
| `Program.ApplyEarlyAccessibility` (scale, pointer and keyboard before the compositor starts) | `redstaros-session`, through a small `crimson-session-env` helper | it must run before redstar-comp, not inside the shell |
| `InputIsolation` (running on top of another desktop inside Xephyr, 591 lines) | redstar-comp nested in a window of the other desktop (Q3) | the compositor we ship; most of the C# goes |

Files stay where they are: `~/.config/redstaros/settings.json`, the pins, where the desktop icons sit, saved window
positions, events, the clipboard history. So do the app ids and the `org.redstaros.Shell` bus name and methods, so
nothing anyone has set up is lost (ROADMAP 8B, "Nothing lost as the shell's parts move out") and the utilities don't
change.

## The programs

1. **`crimson-shell`**, new, in `shell/`: the desktop (wallpaper and icons), the taskbar, Start, Alt+Tab, Task View,
   Snap Assist, the toasts, and the on-screen volume and brightness indicators. It owns `org.redstaros.Shell`. It is
   placed by redstar-comp's roles (`desktop`, `dock`, `panel`) on Wayland, and by redstar-wm's window types and
   `_REDSTAR_PANEL` on X11, the same way `crimson-panels` is placed now.
2. **`libcrimson-session`** (inside `shell/`): the services above, with no GTK, so the unit tests need no display.
3. **`crimson-lock`**, new: the lock screen, with the login screen's look. On Wayland the compositor holds the lock
   (ext-session-lock-v1, already ROADMAP 8B), so a crashed lock screen leaves the screen locked, not open. On X11 it
   is a full-screen window with the keyboard grabbed, as now.
4. Already separate and unchanged: `crimson-panels`, `crimson-polkit-agent`, `crimson-settings` and the apps.

**Q1 (decided: A): one process or two.**
- *A. Recommended.* The services live inside `crimson-shell`, but as a separate library, so they could be split off
  later.
- *B.* The services run as a daemon of their own (`crimson-session`). If the desktop crashes, notifications and tray
  icons survive, but every view has to ask over D-Bus for what it now reads directly.

A is less work and as robust as today. B can follow without rewriting anything.

## Retiring the X11 session (decided 11 Dec 2026)

**Done, 12 Dec 2026,** the commit after the C# shell's removal: `wm/`, the X11 session, picom, scrot, maim, xclip,
the xrandr path in Settings, Screen Recorder's x11grab, the panels' X11 placement and Xorg on the ISO are gone. The
login screen's own X11 fallback went in the next commit: with no KMS device it goes straight to the text login and
says why, and after two failed starts it uses the text login until the next restart. Other desktops' X11 sessions
are still offered (through startx) where Xorg is installed. 15 of 16 layers, weighted 28 of 30 (93%).

The X11 session (redstar-wm, picom, the C# shell's X11 side) retires together with the C# shell, at the switch-over
(step 6), not before: until then it is the default session. Only the session goes. Programs written for X11 (Steam,
Discord, many games) keep running in the Wayland session through Xwayland, as they do now.

**What goes:** `wm/` (redstar-wm and its tests), the X11 half of `packaging/redstaros-session` and its login entry
(`redstaros-xsession.desktop`, today's plain "Crimson Banner OS"), the WaylandCompositor and NativeWaylandShell settings, the X11 screens path in Settings
(xrandr), libX11 and libXrandr, picom, and scrot, maim and xclip as screenshot and clipboard fallbacks.

**What it costs, and what has to be ready first:**
- **The hardware checklist on Wayland** (ROADMAP 2): Intel graphics, a laptop's Wi-Fi, suspend and brightness, two
  monitors and a HiDPI screen. With no X11 session there is nothing to fall back to.
- **Computers with no KMS display device** (an old frame buffer only, some virtual machines) lose their fallback:
  redstar-comp needs /dev/dri. The login screen should then say so plainly instead of failing quietly.
- **An on-screen keyboard.** Onboard is X11 only. Done (11 Dec 2026): redstar-comp gained layer-shell and the input
  method protocols, and Squeekboard (the owner's choice; GPL-3.0-or-later, a row in PRINCIPLES.md) is the keyboard.
- **The layer table:** "Window manager (X11), redstar-wm, ours, weight 1" leaves with it. Together with .NET and
  Avalonia leaving, that makes 16 of 17 layers and 30 of 32 weighted (94%), above the 75% floor.

What it saves: the GTK desktop's X11 port (a C rewrite of `X11Desktop.cs`), the largest piece left; and every
later feature is built and tested once, on Wayland only.

## What's left before the C# shell retires (11 Dec 2026)

The new desktop now does everything the C# shell does: the desktop and its icons, the taskbar and its menus, Start,
Alt+Tab, Task View, Snap Assist, the lock screen, notifications, other programs' tray icons, the on-screen keyboard,
the background services, every `org.redstaros.Shell` method and running on top of another desktop. What's left:

1. ~~**The owner's checklist (step 6), on the owner's computer.**~~ **Signed off by the owner, 12 Dec 2026:** the
   move to Vala and GTK 4 and to Wayland only is official. The hardware checklist for other machines (ROADMAP 2)
   stays open. Only real hardware can answer it: the hardware
   checklist on Wayland (ROADMAP 2), several screens and scaling, Steam's and Discord's tray icons, Orca reading the
   taskbar and Start, suspend, and a few days of daily use of "Crimson Banner OS (new desktop, testing)". The cloud
   sandbox has no system bus, sound, Orca, UDisks2 or PackageKit.
2. ~~A plain message where redstar-comp can't start~~ **done (11 Dec 2026).** With no display device (no
   /dev/dri/card*: an old frame buffer, some virtual machines) the login screen offers an X11 desktop first while
   there is one, and choosing a Wayland desktop says why it can't start and what to do instead of coming back
   without a word. Since X11's retirement (12 Dec 2026) `crimson-greeter` goes straight to the text login and says
   why, instead of failing twice first, and the login screen's device check has gone with the fallback.
3. ~~**The switch-over, in one change**~~ **done (12 Dec 2026),** before item 1's checklist, as the owner asked:
   the new desktop becomes the session (`redstaros-session`, the login entries,
   the live ISO's session); `RedStarOS/`, `tests/`, .NET in CI and the AppImage, the NuGet feed and lock files go;
   so do `wm/`, the X11 session and its packages (picom, scrot, maim, xclip, libX11, libXrandr); check.sh, the
   PKGBUILD and install-session.sh lose their C# and X11 parts; PRINCIPLES.md's layer table, dependency rows and the
   .NET exception are updated (15 of 16 layers, 28 of 30 weighted, 93%, once X11 went too).

Window pictures (11 Dec 2026), beyond the C# shell, which drew them only for its own windows: Task View's cards and
the taskbar's previews show what each window shows, as on Windows (`src/windowpicture.vala`). redstar-comp makes
them ("thumb", its socket's comment): it reads each of the window's surfaces back from its texture, scales them down
on the CPU and lays them over one another, so it works the same drawing with the GPU or with pixman and needs no
buffer format of its own; native and X11 windows alike, a minimised one or one on another desktop with what it last
showed. The picture is taken when the card or preview opens, at the screen's pixel density, and kept up to date
while it's open (every second in Task View, every half second in a preview): the shell says which frame it has, and
redstar-comp answers "=" without reading anything when the window hasn't drawn since (a window drawn in more than one
surface, such as video in a sub-surface, is always read again). The program's icon shows until the first comes. Snap Assist and Alt+Tab show them too (each card a picture
under the window's title; Snap Assist's three to a line so they fit in half a screen, Alt+Tab's five). A picture is fitted inside its card: a window taller
than the card's shape had made the card taller (Task View's cards came out uneven). Asking for several pictures at once showed a race in the shell's questions to
redstar-comp (a new question could take the turn of one about to be woken, whose answer then timed out); the turn
now passes straight to the next question waiting.

Task View and Alt+Tab redesigned (18 Dec 2026, proposal from the design review): a monitor wall that fits the screen,
the window that was in front marked with a tally lamp, the desktops as keys in a tray below with a line of keycaps
naming the keys (Enter, Delete, Menu, F2), and Alt+Tab one scrolling row with a readout ("2 of 6", and the desktop
when it shows every desktop). Keyboard: Up and Down move between rows and into the tray, Delete closes the focused
window, F2 renames a desktop, Menu or Shift+F10 opens a card's menu, and a closed menu gives focus back. Each card is
one button named by its window's title, with "In front" or "Minimised" as its description; the chosen Alt+Tab card is
marked selected. A new setting, AltTabStyle ("standard" or "stack"), shows Alt+Tab as a 3D stack of windows. Pictures
come from `shell/test/shots.sh` (DEVELOPMENT.md), not yet from redstar-comp on hardware.

## Order of work

Each step ends with something that runs and is tested. The C# shell stays the default until the new one has
caught up.

1. **Freeze what's shared.** Write `org.redstaros.Shell` down as one introspection XML file, used by both shells.
   Add fixture files (a settings.json, pins, a desktop layout) that the C# tests and the Vala tests both read, so
   both shells are shown to understand the same files.
2. **The services** in `libcrimson-session`, with unit tests (the `/panels/model` style in `utilities/test`).
3. **Desktop and taskbar**: the wallpaper and slideshow, the icons, pinned and running apps, the clock, the tray, a
   taskbar on each screen (Wayland only since 11 Dec 2026). A second entry at the login screen, "Crimson Banner OS (new desktop,
   testing)", lets the owner use it daily with the old one a sign-out away.
4. **The rest of the desktop**: Start and search, Alt+Tab, Task View and virtual desktops (these four done), Snap Assist, taskbar
   previews, the toasts and the notification server, every shortcut.
5. **The lock screen and idle handling**, drives as they're plugged in, the update checker, and the rest of
   `org.redstaros.Shell`.
6. **Switch over**, once the checklist below passes on the owner's computer: the new desktop becomes the default
   session. Then `RedStarOS/`, the C# tests, .NET in CI, the NuGet feed and the lock files are deleted, and
   PRINCIPLES.md is updated (the layer table, the dependency rows, the exception). The X11 session goes in the same
   change (above).

**The checklist for step 6:** pins, desktop icons in the same places, the wallpaper and slideshow, virtual
desktops, every shortcut (Super, Super+V/D/E/L/T/S, Alt+Tab, Super+Tab, Super+arrows, Print), other programs'
tray icons (Steam, Discord), notifications with buttons (`notify-send`, Crimson Online), several screens, scaling,
dark, light and high contrast, reduced motion, the keyboard alone, Orca reading the taskbar and Start, the hardware checklist on
Wayland (ROADMAP 2), an on-screen keyboard, and the mode running on top of another desktop.

## Design changes worth making now

Moving to GTK is a chance to fix what Avalonia made hard. Each change is a proposal for the owner. All of them
follow DESIGN.md: graphite with one crimson signal, quiet until needed, plain words.

| | Change | Recommendation |
|---|---|---|
| D1 | **A taskbar on every screen.** Each shows the windows on its own screen (a setting shows them all everywhere). | **done** (11 Dec 2026) |
| D2 | **Start as one list, search first.** *(Reversed 10 Dec 2026: the C# Start's rail and tabs are back, with search over everything.)* Drop the split into "Crimson Banner apps" and "Linux programs": every program sits under the job it does (Office, Media, Internet, Games, System…), with ours known by their icons. Pinned apps at the top, recent documents beside them. Typing searches at once (apps, Settings pages, documents, files), which `SearchIndex` already supports. | yes |
| D3 | **The clock and notifications merged into a sidebar.** The time, the month and the day's events, what's playing, and the notifications grouped by program, the height of the screen. The bell leaves the taskbar, and unread notifications show as a crimson dot on the clock. Super+N opens it. | **done** (10 Dec 2026) |
| D4 | **Live window pictures in Alt+Tab and Task View** on Wayland. redstar-comp hands the shell a small picture of each window (a new IPC command). On X11 they stay icons and titles, because pictures there need XComposite. | yes, Wayland first |
| D5 | **Task View and Snap Assist share one surface:** the same thumbnails, the same keyboard handling, less code. | **done** (18 Dec 2026): Task View, Alt+Tab and Snap Assist use one window card (`src/windowcard.vala`) |
| D6 | **The lock screen looks like the login screen** and is held by the compositor (above). | yes |
| D7 | **Calmer notifications:** a toast groups repeats from one app ("3 new from Messenger"). Do not disturb can run on a schedule (quiet hours), and critical notifications always show. | yes |
| D8 | **Keyboard everywhere**, as on Windows: Super+1…9 opens or switches to the pinned app in that place, Super+T moves into the taskbar, Super+B into the tray, and arrow keys move within each. GTK passes all of it to Orca, which Avalonia on Linux could not do well (ROADMAP 4). | yes |
| D9 | **Scaling from the compositor.** GTK follows each screen's scale, including fractional scales, so the global `AVALONIA_GLOBAL_SCALE_FACTOR` setting goes, along with the blurry text on mixed screens. | yes (technical) |
| D10 | **Desktop icons** stay as they are (on, Windows-style). Changing them would surprise people coming from Windows, who are who the desktop is shaped for. | keep; Windows' own extras added 20 Dec 2026 (the Trash and home icons, box selection, keyboard, drag and drop) |
| D11 | **"Red Star" leaves the visible text** of each part as it moves (ROADMAP 5, asked 1 Dec 2026). | as agreed |

## Questions for the owner (answered 10 Dec 2026, above)

- **Q1.** One process, or the services as their own daemon (above)? *Recommended: one process, services in a
  library.*
- **Q2.** Which of D1–D10 to take? *Recommended: all but D10, which is "keep as is".*
- **Q3.** Running on top of another desktop: keep the Xephyr approach in C, or run redstar-comp nested in a window
  of the other desktop (wlroots can do this with its Wayland and X11 backends)? *Recommended: nested
  redstar-comp.* It's the compositor we already ship, and it removes most of `InputIsolation`.
- **Q4.** The new code in a new `shell/` directory (`crimson-shell`, `crimson-lock`)? Internal names stay
  `redstar-*`/`redstaros` where files and settings depend on them. *Recommended: yes.*
- **Q5.** Keep the X11 session for the new desktop until Wayland becomes the default (ROADMAP 2)? *Recommended:
  yes. redstar-wm and the X11 placement already work, and the hardware checklist hasn't passed on Wayland.*

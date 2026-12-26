# Keyboard access and screen sharing

Use these controls on the [Crimson Banner desktop](README.md). For login screen setup and fallback, see the [installation guide](INSTALLATION.md#the-login-screen).

## Keyboard and screen reader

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
| Menu or Shift+F10 in Music | Open a focused song's menu (Play next, Add to Up next) or an episode's (Mark as heard) |
| Super+A | Open the sidebar with focus on Quick Settings |
| Super+X | Open Start's menu with Settings, Task Manager, Disks, Terminal and power. Right-click Start for the same menu |
| Super+I, Super+P | Open Settings, or its Displays page |
| Super+. or Super+; | Open the emoji panel with focus in its search. Down moves to the emoji, the arrows go through them, Enter types one into the window you were in and Shift+Enter picks several |
| Super+R | Open Start with focus in Search, to start a program by name |
| Super+M | Minimise every window. Super+D brings them back |
| Super+Shift+S | Drag over an area to copy it and save it in Pictures/Screenshots. Escape cancels |
| Ctrl+Shift+Esc | Open Task Manager |
| F5 in Files | Reload the folder. Shift+F5 copies to the other side in side-by-side view |
| Super+N | Open the sidebar with focus on Do Not Disturb |
| F6 in the sidebar | Switch between notifications and Quick Settings |
| Ctrl+F in Settings | Find a page or a single setting, press Down to focus a result and Enter to reach its controls |
| F6 in Settings | Switch between the selected page in the sidebar and its controls |
| Ctrl+F in Software | Search for programs and packages, press Down to focus a result and Enter to see details |
| F6 in Software | Move between the sidebar and page. In a build review, focus Cancel |
| Escape in Software | Close a review or return from details to the result |
| Ctrl+N in Writer | Start a blank document. Press F6 to focus the document |
| Ctrl+Shift+R in Writer | Revise the selected text with a local model. Escape stops it, then closes the window |
| Ctrl+Shift+S in People's Archive | Summarise the selected passage beside the page. Escape closes the summary |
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

## Crimson Online with a screen reader

Orca reads pages and the browser's own controls. **Tab** goes through a page and out to the toolbar. Typing in the address says how many
kept pages, bookmarks and visited pages were found, and **Down** chooses one. Keeping, bookmarking and finished downloads are spoken.
**Ctrl+Shift+H** turns back the [dial](browser/DIAL.md): each time it stops at is spoken with how many tabs were open, and **Down** goes to them.
**Ctrl+Shift+O** lists the other apps that can take the page, and the arrows go through them.
On a sign-in page it says how many passwords are saved, and **Down** goes to them. An offer to save one is spoken too. Its
buttons are above the page.

WebKitGTK 2.52 has a fault that ends a page's process when a screen reader reads some text, such as a label with a password box in it. The
browser works round it ([screen-reader.c](browser/src/screen-reader.c)). Until WebKitGTK is fixed, text with a character outside
Western European letters (curly quotes too) is read by the paragraph where Orca asks for a line, and its bold, colour
and spelling marks aren't spoken.

`browser/test/screen-reader.sh` checks this through AT-SPI. Listening with Orca on real hardware is still to be done.

## Touch and tablet mode

Settings → Tablet mode makes buttons, lists, the taskbar and title bars larger, opens windows
filling the screen and turns on swipes from the edges. **Automatic** follows the computer's own
switch when a keyboard is folded back or taken off. **On** works on any computer, with or without
a touchscreen, for anyone who prefers larger targets. Hold a finger on something to open its menu.

Everything a swipe opens is also on the taskbar or a key: Start (**Super**), Task View
(**Super+Tab**) and Quick Settings (**Super+N**). Set an edge to **Nothing** if it gets in the way. With
[Squeekboard](https://gitlab.gnome.org/World/Phosh/squeekboard) installed, the on-screen keyboard comes up in text
fields, and the taskbar has a key to show or hide it. It follows your accent, glass and high contrast.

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

For local captures, use Print, Shift+Print, Super+Shift+S, Screenshot or Screen Recorder.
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

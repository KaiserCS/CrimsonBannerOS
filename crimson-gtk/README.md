# crimson-gtk

Crimson Banner's look for GTK 4 programs: the colour tokens and components in
[DESIGN.md](../DESIGN.md) as GTK CSS, and the common parts built in code. The desktop, the login screen and the
apps all use it.

- `data/dark.css`, `data/light.css`: the colour tokens, the same values as the table in DESIGN.md.
  Change a token in all three in the same change.
- `data/base.css`: the components under DESIGN.md's class names (`.panel`, `.card`, `.kicker`, `.display`,
  `.muted`, `.caption`, `button.pill` with `.accent`/`.on`/`.large`, `button.nav`, `button.primary`, `.flat`,
  `.danger`, `.badge`, `.status`, `.lcd`, `entry.pill-field`, `.app-header`, `.empty-state`), and GTK's own controls
  restyled to match: buttons, fields, drop-downs, popovers, switches, checks, sliders, progress, header bars.
- `theme.vala`: `Crimson.Theme.apply ()` follows the person's theme and accent (the shell's settings file);
  `apply_mode ()` fixes them (the login screen is always dark). `Crimson.kicker`, `pill`, `panel`, `badge`, `lcd`,
  `nav`, `app_header`, `empty_state` build the parts; `save_screenshot` draws a window to a PNG.
- `data/touch.css`: sizes for fingers while tablet mode is on (DESIGN.md, "Tablet mode"). The desktop marks the mode in
  `$XDG_RUNTIME_DIR/crimson-tablet-mode`, and open apps follow it. A program with its own sizes sets
  `Crimson.Theme.own_touch_sizes` before `apply ()`.
- `data/glass.css`: an app's window as a pane of the person's glass (DESIGN.md, "An app's window"). It loads above the
  app's own sheet and is left out in high contrast. `Crimson.glass_page (window, box, head, foot)` lays out a simple
  window or dialog. Larger ones call `glass_window`, `on_glass` for the bars and `deck_sheet` for the work.
- `data/keys.css`: every ordinary button, drop-down and switch as dark glass in a chrome rim, with sliders, tick boxes and
  the place in use to match (DESIGN.md, "Glass and chrome keys"). It loads
  with `glass.css`, so an app's own sheet sets a key's size and corners, not its material. `Theme.key_sheet` writes out its
  stand-ins for the kinds of button; `flat` keeps a button out of it. `Crimson.pill_choice (text, on)` is a pill for one of
  several choices.
- `data/glass-menus.css`: menus, drop-downs and flyouts in the same glass (DESIGN.md, "Menus"). It covers every popover but
  one marked `.own-glass`. `data/popovers.css` is for other programs' menus, which stay solid.

- `data/squeekboard/`: the on-screen keyboard's look, `glass.css` and `high-contrast.css`. Squeekboard reads its style
  sheet from its own resources, before any theme's, so the desktop lays our folder over those as it starts the keyboard
  (`Session.LookAndFeel.keyboard_command`). It also gives it a small GTK theme with the accent and the glass as they are
  now, in `$XDG_RUNTIME_DIR/crimson-keyboard`. To see a change to a sheet, install it and restart the keyboard.

- `themepack.vala`: theme packs, the accent, the glass and the title bars in one file people can share
  ([THEME-PACKS.md](THEME-PACKS.md)). `crimson-theme` (`theme-tool.vala`) lists, checks, installs, applies and
  exports them, and draws the icon theme in a person's accent. The packs we ship are in `data/themes/`.

A program uses it by compiling `../crimson-gtk/theme.vala` (copied into its build with `configure_file`, as Meson's
Vala won't compile a source from outside the project) and `../crimson-gtk/data/crimson-gtk.gresource.xml` with its
own sources (see `greeter/meson.build`). `crimson-gtk-gallery` shows every part (`--light`, `--accent`,
`--high-contrast`, `--screenshot FILE`). The gallery uses `window.deck-look` by default.
Use `--as-other-program` to check the installed theme without the app-specific deck styles.
Pass pill labels in sentence case. The helper preserves their spelling.

## Round keys

`navkeys.vala` has the glass keys along the top of Crimson Online, Encyclopedia and Files. A program that has them compiles it beside
`theme.vala`:

```vala
var back = Crimson.nav_key (Crimson.KeyFace.Sign.BACK, "Back", "Alt+Left");
var forward = Crimson.nav_key (Crimson.KeyFace.Sign.FORWARD, "Forward", "Alt+Right");
bar.append (new Crimson.NavPlate (back, forward));
Crimson.nav_menu (menu_button, Crimson.KeyFace.Sign.MENU, "Menu");
```

`Crimson.icon_key` and `Crimson.icon_menu` make the same keys as pills or tiles, with a line icon, and `Crimson.KeyTray` is
a tray of the plate's metal for a row of them. `Crimson.word_key`
is the same pill in words, `Crimson.word_menu` one with a menu, and `Crimson.glass_pills ()` makes every `Crimson.pill ()` one, and the print prompt's buttons.
`Crimson.key_round` puts the glass round a button's own label or picture, and the program gives its size. When to use which: [DESIGN.md](../DESIGN.md#glass-and-chrome-keys). In a set where one is in use, such as Files' views, set that key's `((Crimson.KeyFace) key.child).chosen`.
The class `quiet` gives an extra a thin, dull rim until it's pointed at (`mini` does too), and `main` or `risky` a line of the accent
or the danger colour inside the rim. Buttons and switches that need no drawn face get the same material from `data/keys.css`.

## Printing

The print prompt is ours: `print.vala` (the window, and what's printed) and `printmodel.vala` (paper, pages, what CUPS's
tools say and are told; no GTK, tested by `test/print.vala`). A program that prints compiles both beside `theme.vala` and calls

```vala
Crimson.print_pages.begin (this, new Crimson.PrintDrawing (title, (context, w, h) => lay_out (context, w, h), (cr, page, w, h) => draw (cr, page)));
```

The first function lays the pages out for a sheet `w` by `h` points and says how many there are; the second draws one. The same
drawing is the preview, the PDF and the print. `keep_size (paper)` is for pages that are already laid out (Writer): on other
paper they're scaled to fit. Writer, Whiteboard, Lessons, Quizzes and Crimson Online (`browser/src/print-pages.vala`) use it.

- What's printed is a PDF given to `lp`. Printers come from `lpstat`, and what each can do from `lpoptions -l`. Without CUPS
  there is still "Save as PDF".
- It remembers the last printer, and each one's paper, sides and colour, in `~/.config/redstaros/print.ini`. Never what was printed.
- A finished PDF (`PrintFile`: web pages, other programs) is shown with Poppler's `pdfinfo` and `pdftoppm`, inside bubblewrap
  with no network and none of the person's files. Without either tool it prints without a preview.

Other programs get the same prompt from `crimson-print` (`utilities/src/print.vala`), the desktop portal's Print backend, chosen
by `org.freedesktop.impl.portal.Print=crimson-print;gtk`. It starts as the file chooser does and must not ask the portal for
anything as it starts, either. A program asks it how to print, makes its pages, and hands them over with a token, good once and for
ten minutes. Copies, pages per side and order aren't in the answer: GTK and WebKit would do them, and then the printer again.
`utilities/test/print.py` asks it as the portal does. Programs that open GTK's own print window without the portal still do.

## File pickers

Open, Save and uploads have a chooser of our own, `crimson-file-chooser` (`utilities/src/filechooser.vala`). It is a
backend of the desktop portal, so every program that asks the portal gets it: our apps, whose `Gtk.FileDialog` goes
there by itself, other GTK 4 programs, browsers set to use the portal, and Flatpaks. D-Bus starts it when it's asked for.
It runs in a process of its own, so the requesting app's styles stay in that app, and the desktop portal still handles
access to the selected files. The chooser is a dialog of the window that asked (`xdg-foreign` in `redstar-comp`). It keeps each program's last folder in `~/.config/redstaros/file-chooser.ini`.

The session selects it through `org.freedesktop.impl.portal.FileChooser=crimson;gtk`. The GTK portal's GTK 3 window is
used only where ours isn't installed, or where the portal doesn't look (some versions read only
`/usr/share/xdg-desktop-portal/portals`, not `/usr/local`). `xdg-desktop-portal-gtk` stays for the portal's other parts,
such as settings and choosing an app.

The portal waits for its backends as it starts. The chooser must never ask the portal for anything while it starts, or
both wait. That's why it is a `GLib.Application`, with GTK's own use of portals off.

`data/filechooser.css` covers GTK's window and local GTK 3 and GTK 4 pickers that load the Crimson Banner theme.
An app that draws a private picker controls its own appearance.

The shell writes the RedStar and RedStarOS preferences under `$XDG_CONFIG_HOME/xdg-desktop-portal/` before
GTK opens the display. It upgrades only unchanged generated files. `utilities/test/file-chooser.py` asks the chooser
as the portal does. To check a session, open a browser upload field with several files allowed, select two files, then
try again and cancel. Check the filter, keyboard focus and the chosen accent in both light and dark modes.

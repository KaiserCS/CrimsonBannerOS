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
- `data/glass-menus.css`: menus, drop-downs and flyouts in the same glass (DESIGN.md, "Menus"). It covers every popover but
  one marked `.own-glass`. `data/popovers.css` is for other programs' menus, which stay solid.

- `themepack.vala`: theme packs, the accent, the glass and the title bars in one file people can share
  ([THEME-PACKS.md](THEME-PACKS.md)). `crimson-theme` (`theme-tool.vala`) lists, checks, installs, applies and
  exports them, and draws the icon theme in a person's accent. The packs we ship are in `data/themes/`.

A program uses it by compiling `../crimson-gtk/theme.vala` (copied into its build with `configure_file`, as Meson's
Vala won't compile a source from outside the project) and `../crimson-gtk/data/crimson-gtk.gresource.xml` with its
own sources (see `greeter/meson.build`). `crimson-gtk-gallery` shows every part (`--light`, `--accent`,
`--high-contrast`, `--screenshot FILE`). The gallery uses `window.deck-look` by default.
Use `--as-other-program` to check the installed theme without the app-specific deck styles.
Pass pill labels in sentence case. The helper preserves their spelling.

## File pickers

For uploads, Open and Save, the session selects `xdg-desktop-portal-gtk` through
`org.freedesktop.impl.portal.FileChooser=gtk`. This opens a GTK 3 window in a separate process, so the
requesting app's Libadwaita styles stay in that app. The desktop portal still handles access to selected files.
`data/filechooser.css` covers this window and local GTK 3 and GTK 4 pickers that load the Crimson Banner theme.
An app that draws a private picker controls its own appearance.

The shell writes the RedStar and RedStarOS preferences under `$XDG_CONFIG_HOME/xdg-desktop-portal/` before
GTK opens the display. It upgrades only unchanged generated files. To check a session, open a browser upload
field with several files allowed, select two files, then try again and cancel. Check the filter, keyboard
focus and the chosen accent in both light and dark modes.

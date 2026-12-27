# Theme packs

A theme pack holds the desktop's accent colour, the glass's tint and opacity and the title bars in one small text
file that people can share. Applying a pack changes the same settings as Settings → Appearance and Desktop &
Taskbar. Everything that follows those settings then follows the pack.

| What | How it follows the pack |
| --- | --- |
| The desktop: taskbar, Start, title bars, apps on `crimson-gtk` | The shell reads `Accent`, `TaskbarTint`, `TaskbarOpacity` and `WindowChrome`. |
| Other GTK 3 and GTK 4 programs | `crimson-gtk-theme` writes the person's own copy of the GTK theme in the accent (`shell/session/lookandfeel.vala`). |
| libadwaita and Qt programs | GNOME's `accent-color` (the nearest named colour) and qt6ct's palette, as before. |
| The icon theme | `crimson-theme icons` draws our pictures with the accent in place of crimson, in the person's copy of the icon theme (`~/.local/share/icons/CrimsonBanner`). The shell's own app pictures follow (`shell/src/icontiles.vala`). |
| Firefox | The shipped theme names its accent keys `AccentColor`, so Firefox uses the pack's accent from its next start. To tint the tab strip, see [Firefox](#firefox). |

Packs are in `share/crimson-banner/themes` (the ones we ship, from `data/themes/`) and in
`~/.local/share/crimson-banner/themes` (the person's own). If both folders have a file with the same name, the
person's file wins.

## The file

A pack is a `.cbtheme` file (`.crimson-theme` before, which still opens) in GLib's key file format, UTF-8, at most 16 KiB:

```ini
# A Crimson Banner OS theme pack. Open it in Settings, Appearance, Theme packs.
[Crimson Banner Theme]
Format=1
Name=Harbour
Comment=Blue, with the glass tinted to match and glass title bars.
Author=Digital Infrastructure Committee
Accent=#0078D4
GlassTint=accent
GlassOpacity=70
TitleBars=glass
```

| Key | Required | Values | Sets |
| --- | --- | --- | --- |
| `Format` | yes | `1` | Readers refuse a newer format rather than guessing. |
| `Name` | yes | up to 60 characters; `Name[fr]` and other translations allowed | The name in Settings. |
| `Comment` | no | up to 200 characters; translations allowed | A tooltip and the accessible description. |
| `Author` | no | up to 60 characters | Shown by `crimson-theme show`. |
| `Accent` | yes | `#RRGGBB` that passes the accent check below | `Accent` |
| `GlassTint` | no (smoked glass) | empty for the smoked glass, `accent`, or `#RRGGBB` | `TaskbarTint` |
| `GlassOpacity` | no (60) | 30 to 100 | `TaskbarOpacity`, which glass title bars share |
| `TitleBars` | no (left as it is) | `metal` or `glass` | `WindowChrome` |
| `Mode` | no (left as it is) | `Light`, `Dark` or `System` | `Theme` |

Packs leave light or dark alone unless they include `Mode`. Light or dark is usually a personal choice, and the
packs we ship omit it. **Save this look as a pack** in Settings leaves it out too. `crimson-theme export
--with-mode` includes it.

### The accent check

Settings lists seven accents. A pack can use any other colour if it passes the same tests the listed accents pass
(DESIGN.md, "Colour"):

- White text on the accent keeps a WCAG contrast of 4.5:1. Accent buttons have white labels.
- The accent shows against the dark theme's backdrop (`#1C1C1F`) at 2:1 or more, so focus rings, lamps and
  selected edges stay visible.

The desktop enforces the check (`Session.ShellSettings.check`), so a pack can't get round it.
`Crimson.ThemePack.accent_usable` holds the rule. An accent from a pack appears in Settings as an extra swatch
called *Theme pack colour*.

### Reading packs from other people

A shared pack is untrusted input. `Crimson.ThemePack.parse` accepts only the keys above and checks each value. It
refuses other sections, unknown keys, control characters, oversized files and anything that isn't a colour, a
known word or a number in range. A pack can't name a file, a program or a URL. Installing a pack writes it back
out in our own form instead of copying the original bytes. Nothing in a pack leaves the computer, and applying one
makes no network requests.

## Using packs

In **Settings → Appearance → Theme packs**:

- Choose a pack to apply it. The pack that matches the current settings is ticked.
- **Open a theme pack…** checks a `.cbtheme` file, copies it to your own packs and applies it.
- **Save this look as a pack…** writes the current accent, glass and title bars to a file you can send. The file
  name becomes the pack's name.

From a terminal:

```bash
crimson-theme list                         # * marks the pack in use
crimson-theme show harbour                 # what a pack sets
crimson-theme check ~/Downloads/*.cbtheme
crimson-theme install ~/Downloads/dusk.cbtheme
crimson-theme apply Dusk                   # through the desktop, which checks every value
crimson-theme export ~/my-look "My look"   # writes ~/my-look.cbtheme
```

`crimson-theme apply` uses `org.redstaros.Shell`'s `SetSetting`, so it needs a running desktop.

## The icons in an accent

`branding/icon-theme.py` draws every picture in the icon theme with crimson details. For any other accent,
`crimson-theme icons SYSTEM DIR ACCENT` takes each SVG in `SYSTEM/scalable` (`apps`, `places` and `mimetypes`) that contains crimson. It moves
every colour in crimson's family to the accent's hue (`Crimson.ThemePack.accent_shade`): crimson itself becomes
the accent, and its darker edges and lighter highlights become matching shades of the accent. It writes the new
SVG and PNGs at 32, 48, 64 and 128 into DIR, and links aliases as the installed theme does. All 95 pictures take
one to two seconds.

The shell runs this a few seconds after the accent changes, while Crimson Banner is the icon theme. It writes
into the same copy as the tiles for branded programs (`shell/session/icontiles.vala`) and never overwrites a file
it didn't make. `DIR/.crimson-accent` lists the accent and every file written. The mark says `pending` while the
work is under way, so an interrupted run is cleaned up next time. Switching back to crimson removes the files,
because the installed theme is already crimson. Apps the icon theme has no picture for (Unpack, Studio and the
games) keep their compiled-in crimson pictures.

## Firefox

Release Firefox installs only signed add-ons, so the system's Firefox theme can't be rewritten for each pack. It
doesn't need to be for the accent, because the theme takes the system's accent (`packaging/firefox/README.md`).
For a pack with a tinted glass, `packaging/firefox/from-pack.py PACK OUT.xpi` makes a Firefox theme whose tab strip
is tinted. It deepens the tint as the taskbar does, then mixes it into the strip only as far as the tab text keeps
4.5:1. A pack without a tint gives exactly the shipped colours. The add-on is unsigned. A pack's author can sign it
on addons.mozilla.org under their own account. Firefox ESR, Developer Edition and Nightly can also install it with
`xpinstall.signatures.required` set to `false`. `packaging/firefox/test.sh` runs every shipped pack, and pale
tints at full opacity, through the same contrast checks as the shipped theme.

## Changing the format

Add keys in a new `Format`, and keep reading `Format=1` files. The packs we ship are stored in our own form. The
test fails and shows the expected text if one isn't. Tests: `crimson-gtk/test/themepack.vala` (the format, install
and share, icon colours), [settings tests](../shell/test/settings-unit.vala) (accents the desktop accepts),
[appearance tests](../shell/test/appearance-unit.vala) (when icons are redrawn) and
`packaging/firefox/test.sh`.

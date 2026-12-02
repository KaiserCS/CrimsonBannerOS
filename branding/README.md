# Branding

Crimson Banner OS's mark, icon, wallpapers and boot pictures. Every picture is drawn from the sources in `src/`, so
they can be changed and made again. Nothing is a photograph or someone else's artwork. They're under the project's
licence, GPL-3.0-or-later.

| Source | What it makes |
|---|---|
| `src/mark.svg` | **The mark:** a crimson swallowtail banner on a rod, with the star. The installer's logo, the boot menu, the Start button, the app icon |
| `src/tile.svg` | the app icon's graphite tile (the mark goes on it) |
| `src/apps/*.svg` | **The shell's app icons**, one per app (`RedStarOS/Assets/apps/{id}.png`, shown wherever the app appears: Start menu, taskbar, switcher, notifications, Settings); Writer, Sheets and Slides also make Studio's three pictures |
| `src/app-planner.svg` | Planner (`apps/planner`): a plan's columns rising to a crimson target line |
| `src/app-archive.svg` | People's Archive (`apps/archive`): an open book with a crimson ribbon |
| `src/app-atlas.svg` | Atlas (`apps/atlas`): a folded map with a road, a river and a crimson pin |
| `src/wallpaper-banner.svg` | **Banner**, the default wallpaper (`Assets/wallpaper.jpg`), and, blurred and dimmed, the login screen's backdrop |
| `src/wallpaper-folds.svg` | **Folds**: the banner's cloth up close |
| `src/wallpaper-deck.svg` | **Deck**: plain graphite with one red line of light, like Music's panel |
| `src/wallpaper-daylight.svg` | **Daylight**: the banner in a pale room, for the light theme |

```bash
python3 branding/render.py    # needs rsvg-convert (librsvg), Pillow and NumPy
```

It writes the 4K wallpapers to `RedStarOS/Assets/Wallpapers/`, the default wallpaper and the login backdrop,
`packaging/redstaros.png` (the app icon), the Start button's picture, a new account's picture, the BIOS boot menu's
splash and the installer's logo and welcome picture. The results are committed, so a build doesn't need these
tools: run it again only after changing a source.

## The look

- **Colours:** crimson `#C8102E` (the accent; brighter `#E8243A` where it's lit, deeper `#7E0A1C` in shade), the
  display's red `#F02028`, and graphite from `#1C1C1F` to `#09090A`. In the light theme, `#F6F6F8` to `#E8E8EC`.
- **Shapes:** panels with 12 px corners lifted off a backdrop, pill buttons, small spaced capitals for labels, and
  figures in red digits on a dark display (`RedStarOS/Styles/Shell.axaml`, "Panels"; Music's own in
  `Styles/Deck.axaml`).
- **App icons:** the graphite tile (`#2A2A2F` to `#0C0C0E`, a 12% white rim, corners of 54 on 240), a simple drawn
  picture in light greys (`#F2F2F5`, `#DCDCE3`, `#B4B4BC`, `#6E6E78`), and one crimson detail. They must still read at
  20 px, so shapes are bold and few. An app without a picture gets its line icon or initial, white on the same plate
  (`AppIcons.Tile`).
- **Line icons** (`RedStarOS/Services/Icons.cs`): a 24 grid, 2-unit strokes with round caps and joins, corners rounded,
  drawn inside 2.5 to 21.5; they take the colour of the text around them.
- **The mark** stands on its own; keep clear space of half its width around it, and don't recolour the banner.

The earlier wallpapers (the red-star collection and the galaxy picture) stay in Settings → Wallpaper.

## The icon theme

**Crimson Banner** (`icons/CrimsonBanner`, installed to `/usr/share/icons`) makes other programs' icons look like
ours, as Papirus or Kora do for theirs. It's the icon theme by default; Settings → Appearance → Icon theme can choose
another, and GTK and Qt programs follow it.

- **Programs with a general job** (file managers, terminals, text editors, PDF viewers, archive managers, music and
  video players, settings, system monitors, mail, maps, scanners...) get a drawing of that job in the house style:
  the graphite tile, light greys, one crimson detail. Where the shell has its own app for the job they share its
  picture (Nautilus, Dolphin and Thunar look like Files). `branding/icon-theme.py` holds the drawings and the list of
  program icon names (about 340, from GNOME, KDE, Xfce and others); each name is a link to its picture.
- **Programs with a brand of their own** (Firefox, Steam, LibreOffice, GIMP...) aren't redrawn: their marks are
  theirs. The shell sets each one's own icon on the same tile instead (`RedStarOS/Services/AdaptiveIcons.cs`), into
  your copy of the theme in `~/.local/share/icons/CrimsonBanner`, so every program in the Start menu and every
  window matches. That happens for every installed program the theme doesn't draw, again when one is installed or
  updated, and only while Crimson Banner is the theme in use.

```bash
python3 branding/icon-theme.py    # needs rsvg-convert; writes icons/CrimsonBanner (committed)
tools/test-icon-theme.sh          # every listed folder, name, size and link is there (also in ./check.sh)
```

To draw another program: add its icon name (its `.desktop` file's `Icon=`) to a picture in `NAMES`, or a new picture
to `DRAWN`, and run the script.

## Sounds

The system sounds (start-up, sign-in, notification, error, screenshot) come from a freedesktop sound theme, chosen in
Settings → Sound, where each one can be played before choosing. Two come with the system:

- **Modern Minimal UI**, the default since 2 Dec 2026: minimal UI sounds by cadecomposer
  ([modern-minimal-ui-sounds](https://github.com/cadecomposer/modern-minimal-ui-sounds), v1.2), under CC BY-SA 4.0.
  It's in `packaging/sounds/modern-minimal-ui/` as it comes, with its licence and README (its REAPER project file is
  left out: it needs REAPER, which isn't free software, and the licence doesn't ask for it). The sounds the shell
  plays are also built into it (`RedStarOS.csproj`), so they work before the package installs the theme.
- **Crimson Banner chimes**, our own, synthesised by `tools/make-sounds.py` into `RedStarOS/Assets/Sounds/`, with
  no recordings or samples: start-up rising through C major to the octave, sign-in two chimes a fourth apart,
  messages two quick chimes a major third apart, errors two low falling chimes, and a mechanical shutter. To change
  one, edit the script, run it and commit the WAVs (`check.sh` checks they match).

The Arch package installs both in `/usr/share/sounds` (`modern-minimal-ui`, `crimson-banner`), and any other theme
there or in `~/.local/share/sounds` can be chosen too. GTK's and GNOME's sound settings follow the choice, so other
programs' sounds match.

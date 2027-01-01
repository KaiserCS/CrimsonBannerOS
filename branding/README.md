# Branding

Crimson Banner OS's mark, icon, wallpapers and boot pictures. Every picture is drawn from the sources in `src/`, so
they can be changed and made again. They're under the project's licence, GPL-3.0-or-later. Nothing is a photograph or
someone else's artwork, except the woodcut in News's masthead, which its maker gave under CC0 1.0, and the six
[pictures by others](#pictures-by-others) in the wallpaper collection.

| Source | What it makes |
|---|---|
| `src/mark.svg` | **The mark:** a crimson swallowtail banner on a rod, with the star. The installer's logo, the boot menu, the Start button, the app icon |
| `src/tile.svg` | the app icon's graphite tile (the mark goes on it) |
| `app-icons.py`, `deck_art.py` | draw the app icons and computer parts below (`src/apps/*.svg`, `src/app-*.svg`, `src/parts/*.svg`) and the icon theme's pictures from the deck's materials: run `python3 branding/app-icons.py` after changing one, then `render.py` and `icon-theme.py` |
| `file_art.py` | draws the icon theme's folders, Trash and files: run `icon-theme.py` after changing one |
| `emoji_art.py` | **Our emoji** (`assets/emoji/{code points}.png`, 136 × 128): run `python3 branding/emoji_art.py` after changing one (`--sheet OUT.png` shows them all), then `python3 tools/emoji-list.py` if one was added. `emoji-font.py` puts them into the system's emoji font when the packages are built |
| `src/apps/*.svg` | **The shell's app icons**, one per app (`assets/apps/{id}.png`, shown wherever the app appears: Start menu, taskbar, switcher, notifications, Settings); Writer, Sheets and Slides also make Studio's three pictures |
| `src/parts/*.svg` | **The parts of a computer** in Task Manager's Specifications (`utilities/data/parts/`): the case, the processor, memory and a graphics card. Storage uses Disks' picture, and System the app icon |
| `src/app-planner.svg` | Planner (`apps/planner`): a chart's columns rising to a crimson target line |
| `src/app-archive.svg` | People's Archive (`apps/archive`): an open book with a crimson ribbon |
| `src/app-atlas.svg` | Atlas (`apps/atlas`): a folded map with a road and a crimson pin |
| `src/app-news.svg` | News (`apps/news`): a newspaper with a crimson masthead |
| `src/news-press.svg`, `news-press.py` | News's masthead (`apps/news/data/press-*.png`): printers at a hand press, adapted from [Early printing press](https://openclipart.org/detail/272404) by Firkin on Openclipart (CC0 1.0), with a crimson sheet on the press. Run `python3 branding/news-press.py` after a change |
| `src/app-models.svg` | Models (`apps/models`): a processor on its pins, its core lit crimson |
| `src/app-assistant.svg` | Voice Assistant (`apps/models/assistant.png`, Models' second entry in Start): a chrome microphone in a crimson ring |
| `src/app-resources.svg` | Resources (`apps/resources`): three stacked boxes, the top one crimson |
| `src/app-weather.svg` | Weather (`apps/weather`): a crimson sun behind a cloud, the icon theme's weather picture |
| `src/app-theater.svg` | Theater Mode (`apps/theater`): crimson curtains drawn back from a dark screen in a porcelain frame |
| `src/app-council.svg` | Council (`apps/council`): three people at a table, the middle one crimson |
| `src/app-lessons.svg` | Lessons (`apps/lessons`): a graduate's cap with a crimson tassel |
| `src/app-quizzes.svg` | Quizzes (`apps/quizzes`): a question card, the chosen answer crimson |
| `src/app-whiteboard.svg` | Whiteboard (`apps/whiteboard`): a board on its stand with a crimson arrow |
| `src/app-folio.svg` | Folio (`apps/folio`): two pages, a crimson ribbon on the one in front |
| `src/app-sitebuilder.svg` | Site Builder (`apps/sitebuilder`): a web page with a crimson banner down its side |
| `src/app-encyclopedia.svg` | Encyclopedia (`apps/encyclopedia`): three volumes, the middle one crimson |
| `src/app-quotes.svg` | Daily Quotes (`apps/quotes`): a speech bubble with crimson quotation marks |
| `src/avatars/*.svg` | **Account pictures** to choose from in Settings → Account: each emblem on a disc of its own colour (`assets/avatars/`, installed to `/usr/share/crimson-banner/avatars` beside the default `avatar.png`) |
| `src/wallpaper-banner.svg` | **Banner**, a wallpaper (`assets/wallpapers/crimson-banner-4k.jpg`) |
| `src/wallpaper-folds.svg` | **Folds**: the banner's cloth up close |
| `src/wallpaper-deck.svg` | **Deck**: plain graphite with one red line of light, like Music's panel |
| `src/wallpaper-daylight.svg` | **Daylight**: the banner in a pale room, for the light theme |
| `abstracts.py` | **The abstract wallpapers**, drawn from numbers alone, shown in the person's accent ([below](#the-abstract-wallpapers)): run `python3 branding/abstracts.py` after changing one |
| `flag-concept.py`, `gear-centres.py`, `party-tools.py`, `republic-*.py` | **Flags, seals and badges** of the party, the union and its republics ([below](#flags-seals-and-badges)): run `python3 branding/flag-sheets.py` after changing one |

```bash
python3 branding/render.py    # needs rsvg-convert (librsvg), Pillow and NumPy
```

It writes the 4K wallpapers to `assets/wallpapers/` (installed to `/usr/share/backgrounds/crimson-banner`), the login
backdrop (the default wallpaper, the Cone Nebula, blurred and dimmed), the app pictures, a new account's picture, the BIOS boot menu's
splash and the installer's logo and welcome picture. The results are committed, so a build doesn't need these
tools: run it again only after changing a source.

## The look

- **Colours:** crimson `#C8102E` (the accent; brighter `#E8243A` where it's lit, deeper `#7E0A1C` in shade), the
  display's red `#F02028`, and graphite from `#1C1C1F` to `#09090A`. In the light theme, `#F6F6F8` to `#E8E8EC`.
- **Shapes:** panels with 12 px corners lifted off a backdrop, pill buttons, small spaced capitals for labels, and
  figures in red digits on a dark display (`crimson-gtk/data/base.css`, "Panels"; the deck's keys and
  glass in `crimson-gtk/data/deck.css`).
- **App icons** (DESIGN.md, "Icons"): an object on the deck's glossy graphite key (corners of 54 on 240, a gloss over
  its upper half, a light rim inside a dark edge), lit from above with a soft shadow, in the deck's materials:
  porcelain, chrome, cream paper, dark glass, the LCD's red, walnut, maple, brass and the accent's leather. One
  crimson signal each. They must still read at 20 px, so each is one object of a few large parts. An app without a
  picture gets its line icon or initial, white on the same key (`Icons.plate` in `shell/src/look.vala`).
- **Line icons** (the icon theme's symbolic icons, and ours on the same grid): a 24 grid, 2-unit strokes with round caps and joins, corners rounded,
  drawn inside 2.5 to 21.5; they take the colour of the text around them.
- **The mark** stands on its own; keep clear space of half its width around it, and don't recolour the banner.

## The abstract wallpapers

Our own, under the project's licence, made by `branding/abstracts.py` from fixed numbers, so they come out the same
every time. Name one or more to make only those (`python3 branding/abstracts.py ember threads`).

| File in `assets/wallpapers` | What it is | Goes with |
|---|---|---|
| `ember-4k.jpg` | **Ember**: veils of glowing gas on graphite | Cone Nebula, Blazing Starbirth, Prawn Nebula |
| `threads-4k.jpg` | **Threads**: ribbons of lit thread on graphite | Banner and the nebulae |
| `porcelain-4k.jpg` | **Porcelain**: the same thread on white, for the light theme | Daylight |

## Wallpapers in the person's accent

The three above, **Folds** and the three nebulae [below](#pictures-by-others) follow the accent. The files are crimson on greys, and the desktop and Wallpapers turn the crimson into whatever
accent is chosen as they show them, a theme pack's own too (`crimson-gtk/accentpicture.vala`, which names the files that
do). Banner, Deck and Daylight show the emblem, so they stay crimson. Flatirons, Paranal Sunset and Twilight keep their
own colours.

## Pictures by others

Since 23 Dec 2026 the wallpaper collection has five photographs and a painting beside our own. The **Cone Nebula**
in the person's accent (crimson until they pick another) and graphite is the default. They replace the red-star collection, and a galaxy picture whose source and
licence nobody had recorded. A person who had chosen one of those gets the default.

| File in `assets/wallpapers` | Picture | Made by | Licence |
|---|---|---|---|
| `cone-nebula-4k.jpg` | [Cone Nebula](https://esahubble.org/images/heic0206c/), recoloured | NASA, Holland Ford (JHU), the ACS Science Team and ESA | CC BY 4.0 |
| `blazing-starbirth-4k.jpg` | [Tapestry of Blazing Starbirth](https://esahubble.org/images/heic2007a/), recoloured | NASA, ESA, and STScI | CC BY 4.0 |
| `prawn-nebula-4k.jpg` | [Prawn Nebula](https://www.eso.org/public/images/eso1340a/), recoloured | ESO. Acknowledgement: Martin Pugh | CC BY 4.0 |
| `flatirons-4k.jpg` | [Flatirons Sunrise](https://commons.wikimedia.org/wiki/File:Flatirons_Sunrise.jpg), cropped | Tyler Cipriani | CC BY-SA 4.0 |
| `paranal-sunset-4k.jpg` | [Deep fiery sunset at Paranal](https://www.eso.org/public/images/uhd_img1228_babak_cc/), cropped | ESO/B. Tafreshi (twanight.org) | CC BY 4.0 |
| `twilight-4k.jpg` | [Twilight in the Wilderness](https://www.clevelandart.org/art/1965.233), 1860, cropped | Frederic Edwin Church; the Cleveland Museum of Art's photograph | CC0 1.0 |

- **Credits:** ESO and ESA ask for a credit people can see, so `credits.txt` is installed beside the pictures and
  Wallpapers shows each one's line under it. It's the format Wallpapers keeps for pictures saved from Openverse.
  Add a line with every picture you add.
- **What may be added:** a picture whose maker has given it a free licence (CC0, CC BY or CC BY-SA), checked on its own
  page. A credit alone isn't permission, and licences marked NC or ND don't fit a system anyone may sell or change.
- **To make them again,** put the originals in a folder and run `python3 branding/photos.py FOLDER`. It lists where
  each comes from, how it's cut and how the nebulae are recoloured.

## The icon theme

**Crimson Banner** (`icons/CrimsonBanner`, installed to `/usr/share/icons`) makes other programs' icons look like
ours, as Papirus or Kora do for theirs. It's the icon theme by default; Settings → Appearance → Icon theme can choose
another, and GTK and Qt programs follow it.

- **Programs with a general job** (file managers, terminals, text editors, PDF viewers, archive managers, music and
  video players, settings, system monitors, mail, maps, scanners, keyboard and display settings, USB writers, card
  and puzzle games...) get a drawing of that job in the house style:
  an object on the glossy key, one crimson signal. Where the shell has its own app for the job they share its
  picture (Nautilus, Dolphin and Thunar look like Files). `branding/icon-theme.py` holds the drawings and the list of
  program icon names (about 400, from GNOME, KDE, Xfce and others); each name is a link to its picture.
- **Folders, the Trash and files** (`branding/file_art.py`, in the theme's `places` and `mimetypes`) are glass objects
  with no key: folders behind a clear pane, paper under a glossy cover, smoked glass for pictures, sound, film and
  programs. The general names (`text-x-generic`, `audio-x-generic`...) cover every kind of file.
- **Programs with a brand of their own** (Firefox, Steam, LibreOffice, GIMP...) aren't redrawn: their marks are
  theirs. The shell sets each one's own icon on the same glossy key instead (`shell/src/icontiles.vala`, which
  draws the key as `Icons.key` does), into your copy of the theme in `~/.local/share/icons/CrimsonBanner`, so every
  program in the Start menu and every window matches. That happens for every installed program the theme doesn't
  draw, a few seconds after the desktop starts and again when one is installed, updated or removed, and only while
  Crimson Banner is the theme in use. A copy the shell didn't make for the current key (an older export, or one
  made by hand) is moved to `~/.local/share/crimson-banner/old-icon-tiles/` first, never deleted.
- **In another accent** the crimson signal follows the person's accent. `crimson-theme icons` redraws the pictures
  that have crimson in them, the accent in crimson's place and its shades in the accent's hue, into the same copy
  (`crimson-gtk/THEME-PACKS.md`, "The icons in an accent"). Keep crimson and its shades as plain `#RRGGBB` in the
  drawings, so a recolour finds them.

```bash
python3 branding/icon-theme.py    # needs rsvg-convert; writes icons/CrimsonBanner (committed)
tools/test-icon-theme.sh          # every listed folder, name, size and link is there (also in ./check.sh)
```

To draw another kind of file: add it to `KINDS` and `KIND_NAMES` in `branding/file_art.py`. To draw another program: add its icon name (its `.desktop` file's `Icon=`) to a picture in `NAMES`, or a new picture
to `DRAWN`, and run the script.

## Sounds

The system sounds (start-up, sign-in, notification, error, screenshot) come from a freedesktop sound theme, chosen in
Settings → Sound, where each one can be played before choosing. Two come with the system:

- **Modern Minimal UI**, the default since 2 Dec 2026: minimal UI sounds by cadecomposer
  ([modern-minimal-ui-sounds](https://github.com/cadecomposer/modern-minimal-ui-sounds), v1.2), under CC BY-SA 4.0.
  It's in `packaging/sounds/modern-minimal-ui/` as it comes, with its licence and README (its REAPER project file is
  left out: it needs REAPER, which isn't free software, and the licence doesn't ask for it). The desktop plays
  them through the sound theme the package installs.
- **Crimson Banner chimes**, our own, synthesised by `tools/make-sounds.py` into `assets/sounds/`, with
  no recordings or samples: start-up rising through C major to the octave, sign-in two chimes a fourth apart,
  messages two quick chimes a major third apart, errors two low falling chimes, and a mechanical shutter. To change
  one, edit the script, run it and commit the WAVs (`check.sh` checks they match).

The Arch package installs both in `/usr/share/sounds` (`modern-minimal-ui`, `crimson-banner`), and any other theme
there or in `~/.local/share/sounds` can be chosen too. GTK's and GNOME's sound settings follow the choice, so other
programs' sounds match.

## Mouse pointers

**Aero Glass** is the default, including for accounts that selected the retired
Crimson Pointer theme. Run `python3 branding/cursor-theme.py` with Pillow to
rebuild `icons/AeroGlass/cursors`. Keep the six sizes and relative aliases
with the source for packaging under `/usr/share/icons`.

In Settings → Devices → Mouse, choose **Install cursor theme…** and open a
ZIP or tar archive containing one Xcursor theme (for example,
`MyTheme/cursors/left_ptr`). Select the installed name under **Pointer theme**.
The installer writes only cursor files and a generated index to the user's
`~/.icons` directory. It leaves existing
themes untouched. Select Aero Glass to return to the system default.

Mouse speed scales relative motion, including touchpads that send relative
motion. Raw unaccelerated deltas stay unchanged. Scroll reversal applies to
wheel events only. Accessibility’s large pointer still sets a 48 px minimum.

## Flags, seals and badges

The symbols of the country, the Workers' Party of America, the services and the fourteen republics, for the Intranet and
the party. The designs here were **adopted by vote**, and with them the country's name, the **Union of American
Socialist Republics** (reported by the owner, 1 Jan 2027). Nothing in the system uses them yet.

![The flags of the union, the party, the Army, the Navy and the fourteen republics](flag-sheet.png)

![Their seals](seal-sheet.png)

![The seals in one colour](seal-ink-sheet.png)

![A small badge of each, in colour, in one colour and at the sizes it is meant for](badge-sheet.png)

| Source | What it draws, as SVGs in `src/` |
|---|---|
| `flag-concept.py` | `flag-concept*.svg`: the national flag, after the owner's own design, and the party's, the Army's and the Navy's |
| `gear-centres.py` | what stands inside every gear: struck metal, polished rays and each republic's country, after Soviet orders and state emblems. The flags have them as well as the seals (owner, 31 Dec 2026) |
| `party-tools.py` | the shapes of the party's hammer, sickle and sword |
| `republic-flags-scenic.py` | `flag-scenic-*.svg`: the republics' flags, each with a quiet landscape, and a quilt block woven into the red stripes |
| `republic-flags.py` | every republic's name and colour, the symbols drawn in most detail, and the shapes the scripts share |
| `republic-quilts.py` | the quilt blocks, with how well each is tied to its republic |
| `republic-seals.py` | `seal-*.svg`: the eighteen seals, each in a wreath of plants bound with one red ribbon |
| `plain-marks.py` | `seal-ink-*.svg`: the seals in one colour; `badge-*.svg` and `badge-ink-*.svg`: a small badge of each, in colour and in one |
| `flag-sheets.py` | every flag, seal and badge, and the four sheets above. It needs fontTools and Noto Sans as well |

The scripts also write a PNG of each drawing here, which Git ignores. File names keep the republics' first working
names: `mid-atlantic` is Keystone, `new-dixie` Magnolia, `great-lakes` Foundry, `great-plains` Heartland and
`puerto-rico` Borikén.

Foundry was Mishigami, with a lighthouse, until the owner renamed it on 31 Dec 2026: that name favoured Michigan, and
the republic is also Wisconsin, Illinois, Indiana and Ohio. Its ladle fills a mould for each of the five, beside a lake.

The seals' ribbon follows the Soviet republics' emblems (owner, 1 Jan 2027): it winds down both sides of the wreath
with the motto on it, a language to a side, and gathers the stems at the foot under the name. The national seal has a
turn for each republic, as the union's emblem had. The landscapes on the flags share the light, the waves and the
horizon of what stands inside the gear (`LIGHT` and `level` in `republic-flags-scenic.py`), so change the two together.

Which to use:

- **The seal in colour** where it's printed or shown large.
- **The seal in one colour** for stamps, embossing and photocopies, 60 mm wide or more. Below that the motto is too
  small to read, and the national seal's French line needs 90 mm.
- **The badge** for menus, lists and pins, from 24 pixels up. At 16 its outline and colours still tell it apart, but
  not every symbol can be made out. It has no star on the gear's top, and Texas loses its letters and Alaska its mountains.
- **The badge in one colour** for a small stamp, or a pin in one metal.

The one-colour drawings are one rectangle seen through a mask: change its fill to change the colour. The paper shows
through the rest, so put them on a light ground. A cutter or an engraver that needs outlines has to trace the picture.

Before any of them is used:

- Ask the people they speak of. Hawaiians should have their say on the kalo and the ʻulu, Puerto Ricans on the coquí
  and the lace, and the quilters of Gee's Bend on the Housetop.
- Have quilters confirm the blocks, and speakers write the motto in Hawaiian, Ojibwe and Alaska's languages.
- Cotton and sugarcane are in five of the wreaths as a tribute to the workers who grew them, enslaved and plantation
  workers among them (owner, 31 Dec 2026). Say so wherever those seals are shown.

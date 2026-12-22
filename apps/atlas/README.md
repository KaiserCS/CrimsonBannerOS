# Atlas

Crimson Banner OS's maps, in Software's Crimson Banner tab (`crimson-atlas`). It keeps maps of the world on your
computer and draws them itself, so once a map is downloaded nothing needs the network.

## The maps

| What | Where it comes from | Run by |
|---|---|---|
| **Maps** | The Mapsforge project's ready-made maps (format version 5), one country or region a file, made from OpenStreetMap and remade every few weeks. Atlas lists and downloads them from the university mirror the project points programs to (`ftp-stud.hs-esslingen.de`), and from the project's own server (`download.mapsforge.org`) when the mirror can't be reached. | The Mapsforge project (community); the mirror, Hochschule Esslingen |
| **The data in them** | OpenStreetMap | Its contributors; the OpenStreetMap Foundation (non-profit). © OpenStreetMap contributors, under the ODbL, credited on the map |

Atlas goes online only when you ask for a list of maps (a continent, then its countries) or download one. Requests
name it (`CrimsonAtlas/1.0`); one map downloads at a time, into a `.part` file that a later download carries on from
(an HTTP Range request) rather than starting again, and the file has to be a Mapsforge map before it takes its name.
Some countries come in regions (Germany, France, the United States…) and some files are several gigabytes.

Atlas reads Mapsforge's file format with its own reader (`src/mapsforge.vala`, from the format's specification);
it uses none of Mapsforge's code.

## Using it

- **Map:** drag to move, the wheel or + − to zoom (2 to 19), the arrow keys to pan, a double click to look closer.
  Day and Night colours; the scale at the middle; "Whole map" to see all of it.
- **Names and useful places:** street names from zoom 13 to 16 by importance, river names from 12, road numbers from 8,
  and some 55 kinds of useful place (hospitals, stations, schools, shops, places to eat and stay…) from 12 to 17. Resting
  the pointer on a symbol says what it is. **Show** hides or shows the names and each group.
- **Search:** the places on the open map (cities, towns, villages, suburbs, islands, peaks), found once when a map is
  first opened and kept beside it as `<map>.places.json`. Case and accents don't matter: `lodz` finds Łódź.
  Streets and useful places are searched within 15 km of the middle of the map, by name or by kind (`pharmacy`), the
  nearest first. They're read from the map file when a person searches, which takes a second or two in a large city, and
  nothing about them is saved. Only what OpenStreetMap's data marks as such in the map file can be found by kind.
- **Maps:** the maps on this computer (open, remove) and the server's, by continent. Any Mapsforge `.map` file opened
  with Atlas is copied in with them.
- An example island (`Example Island.map`, written by Atlas itself) is there before any map is downloaded.
- Maps are kept in `~/.local/share/crimson-atlas/maps`; the map last open and where are in
  `~/.config/crimson-atlas/settings.json`.

## How it draws

`Renderer` (`src/renderer.vala`) draws each 256-point tile with cairo on worker threads, at the screen's density:
land, then the sea polygons the Mapsforge files carry, land cover, water, buildings (from zoom 14), roads (casing,
then fill, by importance, sized for the zoom), railways and borders. `MapView` keeps the tiles near the view, shows a
lower zoom's tile enlarged until a new one is ready, and places the names over the tiles with Pango so none overlap.

Mapsforge's maps hold little for zooms below 8: only sea and borders to zoom 5, main roads and cities from 6. There
`Overview` (`src/overview.vala`) shows those roads and cities from further out, and adds lakes, rivers and woods from the
file's zoom 8 detail, simplified. It reads them a square at a time as they're needed and keeps them while the map is
open; `MapView` shows the roads and borders meanwhile. State lines appear only where the map file marks them as such:
the United States maps mostly don't.

## Building

Atlas 2.0 is Vala and GTK 4 on Crimson Banner's GTK theme (`crimson-gtk/`), like Council, Planner and People's
Archive. The maps, the places index (`<map>.places.json`) and the settings are the same as 1.x's.

| File | What it is |
|---|---|
| `src/mercator.vala`, `src/mapsforge.vala` | Web Mercator, and the Mapsforge map file reader |
| `src/overview.vala` | what a map shows zoomed far out |
| `src/writer.vala`, `src/sample.vala` | a small Mapsforge writer, and the example island it writes |
| `src/linenames.vala`, `src/useful.vala`, `src/symbols.vala` | names along roads and rivers; the kinds of useful place, and their symbols |
| `src/nearby.vala` | streets and useful places around a point, for search |
| `src/renderer.vala`, `src/places.vala` | tiles drawn with cairo; the places on a map, and search |
| `src/mirror.vala` | the Mapsforge server's lists and resumed downloads (libsoup), and the maps on this computer |
| `src/mapview.vala`, `src/window.vala`, `src/main.vala` | the map, the window (Map, Maps, About the maps) |
| `test/unit.vala` | the tests: map files written and read back, tiles drawn, places, and the server through a stand-in on this computer, so no test goes online |

```bash
sudo pacman -S --needed vala gtk4 json-glib libsoup3 cairo pango meson ninja
apps/atlas/build.sh && meson test -C apps/atlas/build     # build and test
apps/atlas/build/crimson-atlas --sample map               # the example island; nothing saved
tools/publish-app.sh apps/atlas                           # build, sign and publish it to Software
```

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
  Day and Night colours; the scale and the position of the middle; the last of the round keys shows the whole map.
- **Names and useful places:** street names from zoom 13 to 16 by importance, river names from 12, road numbers from 8,
  and some 55 kinds of useful place (hospitals, stations, schools, shops, places to eat and stay…) from 12 to 17. Resting
  the pointer on a symbol says what it is. **Show** hides or shows the names and each group.
- **Search:** the places on the open map (cities, towns, villages, suburbs, islands, peaks), found once when a map is
  first opened and kept beside it as `<map>.places.json`. Case and accents don't matter: `lodz` finds Łódź.
  Streets and useful places are searched within 15 km of the middle of the map, by name or by kind (`pharmacy`), the
  nearest first. They're read from the map file when a person searches, which takes a second or two in a large city, and
  nothing about them is saved. Only what OpenStreetMap's data marks as such in the map file can be found by kind.
- **Route:** the way from one place to another by car, by bicycle or on foot, with its time, distance and what to do at
  each turn. Type both ends, take the middle of the map, or right-click the map ("Route from here", "Route to here").
  Press a step to see it on the map. Nothing about a route is sent or saved.
- **Measure:** click points on the map to add up the straight distance between them, with each part's length on the line.
  Undo (Backspace) takes the last point away, Done (Escape) stops. With the keyboard, the arrows move (with Shift, a
  little) and Enter adds the middle of the map. Distances follow the earth's curve, so a long line is drawn curved.
- **Get and manage maps:** the maps on this computer, which are also in the sidebar (open, remove) and the server's, by continent. Any Mapsforge `.map` file opened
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

## How it finds routes

Mapsforge's files are made for drawing, but at their most detailed zooms roads keep all their points, and roads that
meet share one. `RoadTile` (`src/roads.vala`) turns a tile's roads into a network, cut exactly on the tile's edges so it
joins the next tile's; `Router` (`src/routing.vala`) searches it with A*, reading tiles as it comes to them. Near both ends
every road counts; further off only the larger ones, and all of them on a second try if those don't join up. A trip across
a city takes well under a second and one of 1,000 km some 10 seconds.

What the map files don't hold, a route can't know:

- Speed limits, closures and traffic. Times come from a usual speed for each kind of road, less a little at junctions.
- Banned turns, and which rings are roundabouts. One-way roads are kept to; a small round ring is taken as a roundabout.
- Roads outside the open map. A route stays within one map file.

Private roads are used only when there's no better way, and the panel says so, as it does for ferries.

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
| `src/roads.vala`, `src/routing.vala` | a tile's roads as a network; the way from one place to another, and its directions |
| `src/measure.vala` | distances measured between points |
| `src/renderer.vala`, `src/places.vala` | tiles drawn with cairo; the places on a map, and search |
| `src/mirror.vala` | the Mapsforge server's lists and resumed downloads (libsoup), and the maps on this computer |
| `src/mappieces.vala` | the maps' small pictures, and the arrows beside a route's steps |
| `src/mapview.vala`, `src/routepanel.vala`, `src/window.vala`, `src/main.vala` | the map, the route panel, the window (Map, Maps, About the maps) |
| `test/unit.vala` | the tests: map files written and read back, tiles drawn, places, routes, distances, and the server through a stand-in on this computer, so no test goes online |

```bash
sudo pacman -S --needed vala gtk4 json-glib libsoup3 cairo pango meson ninja
apps/atlas/build.sh && meson test -C apps/atlas/build     # build and test
apps/atlas/build/crimson-atlas --sample map               # the example island; nothing saved
tools/publish-app.sh apps/atlas                           # build, sign and publish it to Software
```

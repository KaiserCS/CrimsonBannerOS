# Weather

Crimson Banner OS's weather forecasts, in Software's Crimson Banner tab (`crimson-weather`). For each place you
follow it shows the conditions now, the next 24 hours and the next 7 days, and it keeps the last forecast of each
place on your computer for when the network isn't there.

## The forecasts

| What | Where it comes from | Run by |
|---|---|---|
| **Forecasts** | Open-Meteo's forecast API (`api.open-meteo.com/v1/forecast`), which combines the open forecast models of national weather services (NOAA, the Canadian Meteorological Centre, DWD, Météo-France, the Norwegian Meteorological Institute, the UK Met Office, ECMWF and others) and picks the best for the place. Its data is under CC BY 4.0, credited on every forecast and in the side bar | OpenMeteo GmbH (Switzerland); free for non-commercial use, without an account or key |
| **Finding places** | Open-Meteo's place search (`geocoding-api.open-meteo.com/v1/search`), from GeoNames | OpenMeteo GmbH; the names from GeoNames and its contributors |

Open-Meteo's server software is free (AGPL-3.0), so an organisation can run its own: both addresses are in
**Settings → Servers**. The [dependency register](../../PRINCIPLES.md#dependency-register) records the choice,
the alternatives and the way out.

## What leaves the computer, and when

Weather goes online only while its window is open, and only for:

- **The place on screen.** Its forecast is fetched when you open Weather or choose the place, when you press
  **Refresh** (F5 or Ctrl+R), and while the window stays open, every 15 minutes once its forecast is over half an hour
  old. The request carries the place's coordinates **rounded to two decimals** (about a kilometre) and nothing else
  about you. With **Keep the forecast up to date while Weather is open** off (Settings), it's fetched only when you
  press Refresh or add a place.
- **A search you make.** What you type in **Add a place** is sent to the place search when you press Search or
  Enter, never as you type. A place given by its coordinates needs no search.

Requests name the program (`CrimsonWeather/1.0`). There's no account, no location service (GeoClue, GeoIP) and no
telemetry; nothing is fetched while Weather is closed.

## Using it

- **A place:** the temperature now, what it feels like and the conditions, on a window on the sky; today's high, low
  and chance of rain or snow on the display beside it. Under them the instruments: wind and gusts (the arrow points to
  where the wind comes from), pressure at sea level, humidity, today's rain and snow, the UV index, and the hours of
  daylight with sunrise and sunset. Then the next 24 hours on a paper chart, the temperature as a line and the chance
  of rain or snow as bars (the arrow keys move along it where it doesn't all fit), and the next 7 days, each day's low
  and high drawn against the week's. In a narrow window **Places** shows the side bar. Times are the place's own (a place in another time zone shows its time beside **Updated**), on the
  desktop's 12- or 24-hour clock.
- **Add a place:** by name ("Springfield, Illinois" narrows it), or by its coordinates: latitude first, as
  `41.85, -87.65`, `41.85N 87.65W` or `41.85° N, 87.65° W`. **Remove** stops following a place (after asking).
- **Settings:** degrees Celsius or Fahrenheit, km/h, m/s or mph, millimetres or inches (the region's units until you
  choose: Fahrenheit, mph and inches in the United States, Liberia and Myanmar); keeping the forecast up to date; the
  servers.
- When a forecast can't be fetched, the last one stays on screen with when it came and why the new one didn't.

## Files

| File | What it holds |
|---|---|
| `~/.config/crimson-weather/places.json` | the places followed, in order: name, region, country, latitude, longitude, time zone |
| `~/.config/crimson-weather/settings.json` | the units, keeping up to date, the two servers, and the place last shown (`Shown`, its `LAT_LON` key) |
| `~/.cache/crimson-weather/forecast-LAT_LON.json` | each place's last forecast: `{"Fetched": Unix seconds, "Place": {…}, "Forecast": the server's answer as it came}` |

The coordinates in a file's name are rounded to two decimals, as they're sent. Each file is written in one step (a
new file renamed over the old), so a failed write leaves the old one; a `places.json` that can't be read is kept as
`places.json.unreadable` rather than overwritten. Other programs may read the forecast files (metric units,
`timeformat=unixtime`, the place's own time zone); only Weather writes them. Start's Weather tile reads the
place shown last (or the forecast fetched most lately) and never fetches one itself. Removing Weather's package leaves all
three in place.

## Building

Weather is Vala and GTK 4 on Crimson Banner's GTK theme (`crimson-gtk/`), like Atlas and People's Archive.

| File | What it is |
|---|---|
| `src/forecast.vala` | the forecast read from the server's JSON; the WMO weather codes in words; units; clocks |
| `src/places.vala`, `src/settings.vala` | places (found, typed as coordinates, kept) and the settings |
| `src/openmeteo.vala` | the forecast and place search servers (libsoup), and the kept forecasts |
| `src/glyph.vala` | the weather pictures, drawn with cairo as line icons in the text's colour |
| `src/skyart.vala` | the painted skies and their colours; Start's Weather tile is built with this file too |
| `src/station.vala` | the instruments and the next 24 hours' chart, drawn with cairo |
| `src/sample.vala` | an example week, made up, for the screenshots and the tests |
| `src/widgets.vala`, `src/window.vala`, `src/main.vala` | the window: places, Add a place, Settings, About the forecasts |
| `test/unit.vala` | the tests: codes, units, the forecast, clocks, coordinates, places and settings written and read back, the kept forecasts, every picture drawn, and both servers through a stand-in on this computer, so no test goes online |

```bash
sudo pacman -S --needed vala gtk4 json-glib libsoup3 cairo meson ninja
apps/weather/build.sh && meson test -C apps/weather/build      # build and test
apps/weather/build/crimson-weather --sample place               # the example week; nothing fetched or saved
tools/publish-app.sh apps/weather                               # build, sign and publish it to Software
```

`--sample` takes `place`, `night`, `add`, `settings`, `about` or `offline`; `--metric` shows the example in °C, km/h and mm,
`--light` draws it light, and `--size 460x860` sets the window's size.

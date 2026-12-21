// SPDX-License-Identifier: GPL-3.0-or-later
// crimson-weather: Weather. It goes online only while its window is open, for the place on screen and for searches
// the person makes; no telemetry, no location service.
//   crimson-weather                      open Weather
//   crimson-weather --sample PAGE        the example places and forecast: place, night, alerts, add, settings, about, offline;
//                                        nothing fetched or saved
//   crimson-weather --screenshot FILE    draw the window to FILE (PNG) once it's on screen, then close (CI's check)
//   crimson-weather --light              light, whatever the desktop says (with --screenshot)
//   crimson-weather --size WxH           the window at that size, such as 460x860 (with --screenshot)
//   crimson-weather --metric             the example in °C, km/h and mm (it's in °F, mph and inches otherwise)
using Weather;

int main (string[] args) {
    bool light = false, metric = false;
    int width = 0, height = 0;
    string? shot = null, sample = null;
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--light") light = true;
        else if (args[i] == "--metric") metric = true;
        else if (args[i] == "--size" && i + 1 < args.length) args[++i].scanf ("%dx%d", out width, out height);
        else if (args[i] == "--screenshot" && i + 1 < args.length) shot = args[++i];
        else if (args[i] == "--sample" && i + 1 < args.length) sample = args[++i];
        else if (args[i] == "--help" || args[i] == "-h") {
            print ("crimson-weather [--sample place|night|alerts|add|settings|about|offline] [--metric] [--size WxH] [--screenshot FILE] [--light]\n");
            return 0;
        }
    }

    var app = new Gtk.Application ("org.redstaros.Weather", ApplicationFlags.NON_UNIQUE);
    app.activate.connect (() => {
        if (light) Crimson.Theme.apply_mode (Crimson.Mode.LIGHT); else Crimson.Theme.apply ();
        WeatherWindow win;
        if (sample != null) {
            // the usual files named, none read or written
            var places = new PlaceList ();
            places.keep = false;
            places.items = Sample.places ();
            var settings = new WeatherSettings ();
            settings.keep = false;
            settings.units = Units.for_locale (metric ? "en_GB" : "en_US");
            win = new WeatherWindow (app, places, settings, new ForecastCache (), true);
            win.show_sample (sample);
        } else {
            var places = new PlaceList ();
            places.load ();
            win = new WeatherWindow (app, places, WeatherSettings.load (), new ForecastCache ());
        }
        if (width > 0 && height > 0) { win.set_default_size (width, height); win.fit (width); }
        win.present ();
        if (shot != null) Timeout.add (2500, () => { Crimson.save_screenshot (win, shot); app.quit (); return GLib.Source.REMOVE; });
    });
    return app.run (new string[] { args[0] });
}

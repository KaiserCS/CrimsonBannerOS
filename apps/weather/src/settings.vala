// SPDX-License-Identifier: GPL-3.0-or-later
// Weather's settings (~/.config/crimson-weather/settings.json): the units, whether to keep the forecast up to date
// while the window is open, official alerts, the two servers, and the place last shown. The 24-hour clock is the desktop's own
// setting (~/.config/redstaros/settings.json, Clock24h). No GTK here.
namespace Weather {

public class WeatherSettings : Object {
    public Units units = new Units ();
    /// While the window is open, fetch the place on screen again when its forecast is over half an hour old.
    public bool keep_updated = true;
    /// Ask the National Weather Service for official alerts, for places it looks after.
    public bool alerts = true;
    public string forecast_server = OpenMeteo.FORECAST_SERVER;
    public string search_server = OpenMeteo.SEARCH_SERVER;
    /// The place last shown (its key).
    public string? shown;
    /// False: nothing is written (the screenshots' example).
    public bool keep = true;
    public string file { get; private set; }

    public WeatherSettings (string? file = null) {
        this.file = file ?? Path.build_filename (Environment.get_user_config_dir (), "crimson-weather", "settings.json");
    }

    /// The settings, or the region's units and Open-Meteo's servers when there are none yet.
    public static WeatherSettings load (string? file = null, string? locale = null) {
        var s = new WeatherSettings (file);
        s.units = Units.for_locale (locale ?? Units.measurement_locale ());
        try {
            var p = new Json.Parser ();
            p.load_from_file (s.file);
            var root = p.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return s;
            var o = root.get_object ();
            switch (o.get_string_member_with_default ("Temperature", "")) {
            case "celsius": s.units.temp = TempUnit.CELSIUS; break;
            case "fahrenheit": s.units.temp = TempUnit.FAHRENHEIT; break;
            default: break;
            }
            switch (o.get_string_member_with_default ("Wind", "")) {
            case "kmh": s.units.wind = WindUnit.KMH; break;
            case "ms": s.units.wind = WindUnit.MS; break;
            case "mph": s.units.wind = WindUnit.MPH; break;
            default: break;
            }
            switch (o.get_string_member_with_default ("Rain", "")) {
            case "mm": s.units.rain = RainUnit.MM; break;
            case "inch": s.units.rain = RainUnit.INCH; break;
            default: break;
            }
            s.keep_updated = o.get_boolean_member_with_default ("KeepUpdated", true);
            s.alerts = o.get_boolean_member_with_default ("Alerts", true);
            var f = o.get_string_member_with_default ("ForecastServer", "");
            if (OpenMeteo.usable_server (f)) s.forecast_server = f;
            var g = o.get_string_member_with_default ("SearchServer", "");
            if (OpenMeteo.usable_server (g)) s.search_server = g;
            var shown = o.get_string_member_with_default ("Shown", "");
            if (shown != "") s.shown = shown;
        } catch (Error e) { /* none yet, or unreadable: the defaults */ }
        return s;
    }

    public void save () throws Error {
        if (!keep) return;
        var parts = units.to_text ().split (",");
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("Temperature"); b.add_string_value (parts[0]);
        b.set_member_name ("Wind"); b.add_string_value (parts[1]);
        b.set_member_name ("Rain"); b.add_string_value (parts[2]);
        b.set_member_name ("KeepUpdated"); b.add_boolean_value (keep_updated);
        b.set_member_name ("Alerts"); b.add_boolean_value (alerts);
        b.set_member_name ("ForecastServer"); b.add_string_value (forecast_server);
        b.set_member_name ("SearchServer"); b.add_string_value (search_server);
        b.set_member_name ("Shown"); if (shown != null) b.add_string_value (shown); else b.add_null_value ();
        b.end_object ();
        var g = new Json.Generator ();
        g.pretty = true;
        g.set_root (b.get_root ());
        DirUtils.create_with_parents (Path.get_dirname (file), 0755);
        FileUtils.set_contents (file, g.to_data (null));
    }

    /// The desktop's 24-hour clock setting; off when it can't be read.
    public static bool clock_24h (string? file = null) {
        var path = file ?? Path.build_filename (Environment.get_user_config_dir (), "redstaros", "settings.json");
        try {
            var p = new Json.Parser ();
            p.load_from_file (path);
            var root = p.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return false;
            var o = root.get_object ();
            if (!o.has_member ("Clock24h")) return false;
            var n = o.get_member ("Clock24h");
            if (n.get_value_type () == typeof (bool)) return n.get_boolean ();
            if (n.get_value_type () == typeof (string)) return n.get_string () == "true";
            return false;
        } catch (Error e) { return false; }
    }
}

}

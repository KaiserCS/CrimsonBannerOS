// SPDX-License-Identifier: GPL-3.0-or-later
// Open-Meteo's forecast and place search, through libsoup. Weather asks only for the place on screen, when the
// person opens it, adds it or refreshes it (and, while the window is open, when its forecast is over half an hour
// old). A forecast request carries the place's coordinates rounded to two decimals (about a kilometre) and nothing
// else about the person; a search carries what they typed. Both servers are settings: Open-Meteo's server software
// is free (AGPL-3.0), and an organisation can run its own.
namespace Weather {

public errordomain NetError { FAILED }

public class OpenMeteo : Object {
    public const string AGENT = "CrimsonWeather/1.0 (Crimson Banner OS; +https://github.com/KaiserCS/CrimsonBannerOS)";
    public const string FORECAST_SERVER = "https://api.open-meteo.com";
    public const string SEARCH_SERVER = "https://geocoding-api.open-meteo.com";

    public const string CURRENT = "temperature_2m,relative_humidity_2m,apparent_temperature,is_day,precipitation,weather_code,wind_speed_10m,wind_direction_10m,wind_gusts_10m,pressure_msl";
    public const string HOURLY = "temperature_2m,precipitation_probability,weather_code,is_day";
    public const string DAILY = "weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,precipitation_sum,precipitation_probability_max,wind_speed_10m_max,uv_index_max";
    public const int DAYS = 7;

    private Soup.Session session;
    public string forecast_server;
    public string search_server;

    public OpenMeteo (string? forecast_server = null, string? search_server = null) {
        this.forecast_server = trim (forecast_server ?? FORECAST_SERVER);
        this.search_server = trim (search_server ?? SEARCH_SERVER);
        session = new Soup.Session ();
        session.user_agent = AGENT;
        session.timeout = 30;
    }

    private static string trim (string s) {
        var t = s.strip ();
        while (t.has_suffix ("/")) t = t.substring (0, t.length - 1);
        return t;
    }

    /// The forecast's address: metric, times as Unix seconds, the place's own time zone, coordinates to 2 decimals.
    public static string forecast_url (string server, double lat, double lon) {
        return "%s/v1/forecast?latitude=%s&longitude=%s&current=%s&hourly=%s&daily=%s&timezone=auto&timeformat=unixtime&forecast_days=%d".printf (
            trim (server), Units.decimal (lat, 2), Units.decimal (lon, 2), CURRENT, HOURLY, DAILY, DAYS);
    }

    /// The place search's address: up to 10 places in English.
    public static string search_url (string server, string text) {
        return "%s/v1/search?name=%s&count=10&language=en&format=json".printf (trim (server), Uri.escape_string (text.strip (), null, false));
    }

    /// Whether an address can be a server: http or https, with a host.
    public static bool usable_server (string text) {
        var t = text.strip ();
        if (!t.has_prefix ("https://") && !t.has_prefix ("http://")) return false;
        try {
            var u = Uri.parse (t, UriFlags.NONE);
            return u.get_host () != null && u.get_host () != "";
        } catch (Error e) { return false; }
    }

    /// The forecast for a place, as the server sent it (the text is cached as it came).
    public async string forecast (Place place, Cancellable? cancel = null) throws Error {
        return yield fetch (forecast_url (forecast_server, place.latitude, place.longitude), "the forecast server", cancel);
    }

    /// Places by name ("Springfield", "Springfield, Illinois"); none for fewer than two letters.
    public async GenericArray<Place> search (string text, Cancellable? cancel = null) throws Error {
        if (text.strip ().char_count () < 2) return new GenericArray<Place> ();
        var body = yield fetch (search_url (search_server, text), "the place search", cancel);
        return Place.parse_search (body);
    }

    private async string fetch (string url, string who, Cancellable? cancel) throws Error {
        uint code;
        var body = yield Web.get (session, url, who, cancel, out code);
        check (code, body, who);
        return body;
    }

    /// A server's refusal in plain words, with its code; its own reason when it gave one (Open-Meteo's
    /// {"error": true, "reason": "…"}).
    public static void check (uint code, string body, string who) throws NetError {
        if (code >= 200 && code < 300) return;
        string? reason = null;
        try {
            var p = new Json.Parser ();
            p.load_from_data (body, -1);
            var root = p.get_root ();
            if (root != null && root.get_node_type () == Json.NodeType.OBJECT)
                reason = root.get_object ().get_string_member_with_default ("reason", "");
        } catch (Error e) { }
        var w = Web.capital (who);
        switch (code) {
        case 400:
            throw new NetError.FAILED ("%s didn't accept the request%s (400).", w, reason != null && reason != "" ? ": " + reason : "");
        case 429:
            throw new NetError.FAILED ("%s asks to wait before asking again (429). Try again in a while.", w);
        case 500: case 502: case 503: case 504:
            throw new NetError.FAILED ("%s is busy (%u). Try again in a while.", w, code);
        default:
            throw new NetError.FAILED ("%s answered %u%s.", w, code, reason != null && reason != "" ? " (" + reason + ")" : "");
        }
    }
}

/// One request to a server, for the forecasts, the place search and the alerts.
namespace Web {
    /// The answer's text and its code. Not being answered at all is an error in plain words.
    internal async string get (Soup.Session session, string url, string who, Cancellable? cancel, out uint code) throws Error {
        code = 0;
        var msg = new Soup.Message ("GET", url);
        if (msg == null) throw new NetError.FAILED ("The address of %s isn't usable. Check it in Settings.", who);
        Bytes bytes;
        try {
            bytes = yield session.send_and_read_async (msg, Priority.DEFAULT, cancel);
        } catch (Error e) {
            if (e is IOError.CANCELLED) throw e;
            if (e is IOError.TIMED_OUT) throw new NetError.FAILED ("%s took too long to answer. Try again in a while.", capital (who));
            throw new NetError.FAILED ("%s couldn't be reached. Check the connection and try again.", capital (who));
        }
        code = msg.status_code;
        return text_of (bytes);
    }

    internal string capital (string s) { return s.substring (0, 1).up () + s.substring (1); }

    private string text_of (Bytes b) {
        unowned uint8[] d = b.get_data ();
        var z = new uint8[d.length + 1];
        Memory.copy (z, d, d.length);
        z[d.length] = 0;
        string t = (string) z;
        return t.validate () ? t : t.make_valid ();
    }
}

/// The last forecast of each place (~/.cache/crimson-weather/forecast-LAT_LON.json), so Weather shows it without the
/// network: {"Fetched": Unix seconds, "Place": the place as places.json has it, "Forecast": the server's answer as it
/// came}. Other programs may read these files (README.md, "Files"); Weather is the only one that writes them.
public class ForecastCache : Object {
    public string folder { get; private set; }

    public ForecastCache (string? folder = null) {
        this.folder = folder ?? Path.build_filename (Environment.get_user_cache_dir (), "crimson-weather");
    }

    public string path_for (Place p) { return Path.build_filename (folder, "forecast-" + p.key + ".json"); }

    /// Keeps the server's answer as it came, with when it came and for which place.
    public void save (Place p, string body, int64 fetched) throws Error {
        var parser = new Json.Parser ();
        parser.load_from_data (body, -1);
        if (parser.get_root () == null || parser.get_root ().get_node_type () != Json.NodeType.OBJECT)
            throw new ForecastError.BAD ("The forecast couldn't be read.");
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("Fetched"); b.add_int_value (fetched);
        b.set_member_name ("Place"); p.build (b);
        b.set_member_name ("Forecast"); b.add_value (parser.get_root ().copy ());
        b.end_object ();
        var g = new Json.Generator ();
        g.set_root (b.get_root ());
        DirUtils.create_with_parents (folder, 0700);
        FileUtils.set_contents (path_for (p), g.to_data (null));
    }

    /// The last forecast, or null (none, or unreadable: it's fetched again).
    public Forecast? load (Place p) {
        try {
            var parser = new Json.Parser ();
            parser.load_from_file (path_for (p));
            var root = parser.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return null;
            var o = root.get_object ();
            if (!o.has_member ("Forecast") || o.get_member ("Forecast").get_node_type () != Json.NodeType.OBJECT) return null;
            var f = Forecast.from_object (o.get_object_member ("Forecast"));
            f.fetched = o.get_int_member_with_default ("Fetched", 0);
            return f;
        } catch (Error e) { return null; }
    }

    public void forget (Place p) { FileUtils.remove (path_for (p)); }
}

}

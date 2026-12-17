// SPDX-License-Identifier: GPL-3.0-or-later
// The places the person follows (~/.config/crimson-weather/places.json): found by name through the place search, or
// given by their coordinates, which needs no network. No GTK here.
namespace Weather {

public class Place : Object {
    public string name;
    /// The state, province or region ("Illinois"), when known.
    public string? region;
    public string? country;
    public double latitude;
    public double longitude;
    /// The time zone the place search gave ("America/Chicago"); the forecast brings its own.
    public string? timezone;

    public Place (string name, double latitude, double longitude, string? region = null, string? country = null, string? timezone = null) {
        this.name = name;
        this.latitude = latitude;
        this.longitude = longitude;
        this.region = region;
        this.country = country;
        this.timezone = timezone;
    }

    /// "Illinois, United States"; "" when neither is known.
    public string where {
        owned get {
            var parts = new GenericArray<string> ();
            if (region != null && region != "" && region != name) parts.add (region);
            if (country != null && country != "" && country != name && country != region) parts.add (country);
            var sb = new StringBuilder ();
            for (int i = 0; i < parts.length; i++) { if (i > 0) sb.append (", "); sb.append (parts[i]); }
            return sb.str;
        }
    }

    /// "41.85° N, 87.65° W".
    public string coordinates_text {
        owned get {
            return "%s° %s, %s° %s".printf (Units.decimal (Math.fabs (latitude), 2), latitude >= 0 ? "N" : "S",
                Units.decimal (Math.fabs (longitude), 2), longitude >= 0 ? "E" : "W");
        }
    }

    /// Two places are the same when they're within about a kilometre of each other.
    public bool same_as (Place other) {
        return Math.fabs (latitude - other.latitude) < 0.01 && Math.fabs (longitude - other.longitude) < 0.01;
    }

    /// A name for its files (the cached forecast): its coordinates, rounded as they're sent.
    public string key { owned get { return "%s_%s".printf (Units.decimal (latitude, 2), Units.decimal (longitude, 2)); } }

    public void build (Json.Builder b) {
        b.begin_object ();
        b.set_member_name ("Name"); b.add_string_value (name);
        b.set_member_name ("Region"); if (region != null) b.add_string_value (region); else b.add_null_value ();
        b.set_member_name ("Country"); if (country != null) b.add_string_value (country); else b.add_null_value ();
        b.set_member_name ("Latitude"); b.add_double_value (latitude);
        b.set_member_name ("Longitude"); b.add_double_value (longitude);
        b.set_member_name ("TimeZone"); if (timezone != null) b.add_string_value (timezone); else b.add_null_value ();
        b.end_object ();
    }

    public static Place? from_object (Json.Object o) {
        var name = text (o, "Name");
        if (name == null || name.strip () == "" || !o.has_member ("Latitude") || !o.has_member ("Longitude")) return null;
        double lat = 0, lon = 0;
        if (!number (o, "Latitude", out lat) || !number (o, "Longitude", out lon) || !valid (lat, lon)) return null;
        return new Place (name, lat, lon, text (o, "Region"), text (o, "Country"), text (o, "TimeZone"));
    }

    private static string? text (Json.Object o, string name) {
        if (!o.has_member (name)) return null;
        var n = o.get_member (name);
        if (n.get_node_type () != Json.NodeType.VALUE || n.get_value_type () != typeof (string)) return null;
        return n.get_string ();
    }

    private static bool number (Json.Object o, string name, out double v) {
        v = 0;
        var n = o.get_member (name);
        if (n.get_node_type () != Json.NodeType.VALUE) return false;
        if (n.get_value_type () == typeof (double)) { v = n.get_double (); return true; }
        if (n.get_value_type () == typeof (int64)) { v = n.get_int (); return true; }
        return false;
    }

    public static bool valid (double lat, double lon) {
        return !lat.is_nan () && !lon.is_nan () && lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180;
    }

    /// Coordinates as people write them: "41.85, -87.65", "41.85 -87.65", "41.85N 87.65W", "41.85° N, 87.65° W".
    /// Latitude first. False when it isn't two numbers in range.
    public static bool parse_coordinates (string input, out double lat, out double lon) {
        lat = 0; lon = 0;
        try {
            // two numbers, each with an optional degree sign and hemisphere, apart by a comma, a semicolon, a space
            // or the first's hemisphere
            var re = new Regex ("^\\s*([-+−]?\\d+(?:[.,]\\d+)?)\\s*°?\\s*([NnSs])?(?:\\s*[,;]\\s*|\\s+|(?<=[NnSs]))([-+−]?\\d+(?:[.,]\\d+)?)\\s*°?\\s*([EeWw])?\\s*$");
            MatchInfo m;
            if (!re.match (input, 0, out m)) return false;
            var a = coordinate (m.fetch (1), m.fetch (2) ?? "", "Ss");
            var b = coordinate (m.fetch (3), m.fetch (4) ?? "", "Ww");
            if (a.is_nan () || b.is_nan () || !valid (a, b)) return false;
            lat = a; lon = b;
            return true;
        } catch (RegexError e) { return false; }
    }

    private static double coordinate (string number, string hemisphere, string negative) {
        var s = number.replace ("−", "-");
        // a decimal comma only between digits (the comma between the two numbers is taken by the pattern)
        s = s.replace (",", ".");
        double v;
        if (!double.try_parse (s, out v)) return double.NAN;
        if (hemisphere != "") {
            if (v < 0) return double.NAN;           // "-41 S" says it twice
            if (negative.contains (hemisphere)) v = -v;
        }
        return v;
    }

    /// The places in an answer to the place search's /v1/search; none when it found nothing.
    public static GenericArray<Place> parse_search (string json) throws Error {
        var list = new GenericArray<Place> ();
        var p = new Json.Parser ();
        p.load_from_data (json, -1);
        var root = p.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) throw new ForecastError.BAD ("The place search's answer couldn't be read.");
        var o = root.get_object ();
        if (o.get_boolean_member_with_default ("error", false))
            throw new ForecastError.BAD ("The place search refused: %s", o.get_string_member_with_default ("reason", "no reason given"));
        if (!o.has_member ("results") || o.get_member ("results").get_node_type () != Json.NodeType.ARRAY) return list;
        var results = o.get_array_member ("results");
        for (uint i = 0; i < results.get_length (); i++) {
            var n = results.get_element (i);
            if (n.get_node_type () != Json.NodeType.OBJECT) continue;
            var r = n.get_object ();
            var name = text (r, "name");
            double lat = 0, lon = 0;
            if (name == null || !r.has_member ("latitude") || !r.has_member ("longitude")) continue;
            if (!number (r, "latitude", out lat) || !number (r, "longitude", out lon) || !valid (lat, lon)) continue;
            list.add (new Place (name, lat, lon, text (r, "admin1"), text (r, "country"), text (r, "timezone")));
        }
        return list;
    }
}

/// The places followed, in the order they were added.
public class PlaceList : Object {
    public string file { get; private set; }
    public GenericArray<Place> items = new GenericArray<Place> ();
    /// False: nothing is written (the screenshots' example).
    public bool keep = true;

    public PlaceList (string? file = null) {
        this.file = file ?? Path.build_filename (Environment.get_user_config_dir (), "crimson-weather", "places.json");
    }

    /// Reads the list; an unreadable file is kept aside (places.json.unreadable) rather than overwritten.
    public void load () {
        items = new GenericArray<Place> ();
        if (!FileUtils.test (file, FileTest.EXISTS)) return;
        try {
            var p = new Json.Parser ();
            p.load_from_file (file);
            var root = p.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) throw new ForecastError.BAD ("not an object");
            var o = root.get_object ();
            if (!o.has_member ("Places") || o.get_member ("Places").get_node_type () != Json.NodeType.ARRAY) return;
            o.get_array_member ("Places").foreach_element ((a, i, n) => {
                if (n.get_node_type () != Json.NodeType.OBJECT) return;
                var place = Place.from_object (n.get_object ());
                if (place != null) items.add (place);
            });
        } catch (Error e) {
            warning ("%s couldn't be read (%s); it's kept as %s.unreadable", file, e.message, file);
            FileUtils.rename (file, file + ".unreadable");
        }
    }

    /// Writes the list in one step (a new file renamed over the old), so a failed write leaves the old one.
    public void save () throws Error {
        if (!keep) return;
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("Version"); b.add_int_value (1);
        b.set_member_name ("Places");
        b.begin_array ();
        for (int i = 0; i < items.length; i++) items[i].build (b);
        b.end_array ();
        b.end_object ();
        var g = new Json.Generator ();
        g.pretty = true;
        g.set_root (b.get_root ());
        DirUtils.create_with_parents (Path.get_dirname (file), 0755);
        FileUtils.set_contents (file, g.to_data (null));
    }

    /// The place already followed that's the same as this one, if any.
    public Place? find (Place p) {
        for (int i = 0; i < items.length; i++) if (items[i].same_as (p)) return items[i];
        return null;
    }

    /// Adds it (once); the place that's kept.
    public Place add (Place p) {
        var had = find (p);
        if (had != null) return had;
        items.add (p);
        return p;
    }

    public void remove (Place p) { items.remove (p); }

    /// Moves a place one up (-1) or down (+1).
    public void move (Place p, int by) {
        int i = -1;
        for (int k = 0; k < items.length; k++) if (items[k] == p) i = k;
        int j = i + by;
        if (i < 0 || j < 0 || j >= items.length) return;
        var other = items[j];
        items[j] = p;
        items[i] = other;
    }
}

}

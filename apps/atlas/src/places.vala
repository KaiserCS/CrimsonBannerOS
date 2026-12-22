// SPDX-License-Identifier: GPL-3.0-or-later
// The places in a map file, found once by reading every tile's points of interest and kept beside the map as
// .places.json (the same file Atlas 1 wrote), so search is on this computer and instant.
namespace Atlas {

/// A named place on a map, for search.
public class Place : Object {
    public string name;
    public string kind;
    public double lat;
    public double lon;
    public string map;
    /// What to say beside its name, in place of its kind (null: the kind).
    public string? detail;

    public Place (string name, string kind, double lat, double lon, string map) {
        this.name = name; this.kind = kind; this.lat = lat; this.lon = lon; this.map = map;
    }

    public int rank {
        get {
            switch (kind) {
            case "country": return 0;
            case "city": return 1;
            case "state": return 2;
            case "town": return 3;
            case "island": return 4;
            case "village": return 5;
            case "suburb": return 6;
            case "peak": return 7;
            default: return 8;
            }
        }
    }

    public string kind_text {
        get {
            if (detail != null) return detail;
            switch (kind) {
            case "city": return "City";
            case "town": return "Town";
            case "village": return "Village";
            case "hamlet": return "Hamlet";
            case "suburb": return "Suburb";
            case "island": return "Island";
            case "peak": return "Peak";
            case "country": return "Country";
            case "state": return "Region";
            case "locality": return "Locality";
            case "neighbourhood": case "quarter": return "Neighbourhood";
            default: return "Place";
            }
        }
    }

    public int zoom {
        get {
            switch (kind) {
            case "country": return 6;
            case "state": return 8;
            case "city": return 12;
            case "town": return 13;
            case "island": return 12;
            case "peak": return 14;
            case "street": case "useful": return 17;
            default: return 15;
            }
        }
    }
}

namespace Places {
    public string index_file (string map) { return map + ".places.json"; }

    private int64 modified (string file) {
        try {
            var info = File.new_for_path (file).query_info (FileAttribute.TIME_MODIFIED, FileQueryInfoFlags.NONE);
            var t = info.get_modification_date_time ();
            return t != null ? t.to_unix () : 0;
        } catch (Error e) { return -1; }
    }

    public GenericArray<Place> for_map (MapFile map, Cancellable? cancel = null) throws Error {
        var file = index_file (map.path);
        if (FileUtils.test (file, FileTest.EXISTS) && modified (file) >= modified (map.path)) {
            try {
                var p = new Json.Parser ();
                p.load_from_file (file);
                var root = p.get_root ();
                if (root != null && root.get_node_type () == Json.NodeType.ARRAY) {
                    var list = new GenericArray<Place> ();
                    root.get_array ().foreach_element ((a, i, n) => {
                        if (n.get_node_type () != Json.NodeType.OBJECT) return;
                        var o = n.get_object ();
                        var name = o.has_member ("Name") ? o.get_string_member ("Name") : null;
                        var kind = o.has_member ("Kind") ? o.get_string_member ("Kind") : null;
                        if (name == null || kind == null) return;
                        list.add (new Place (name, kind, o.get_double_member ("Lat"), o.get_double_member ("Lon"),
                            o.has_member ("Map") ? o.get_string_member ("Map") : ""));
                    });
                    return list;
                }
            } catch (Error e) { }
        }
        var list = build (map, cancel);
        var b = new Json.Builder ();
        b.begin_array ();
        for (int i = 0; i < list.length; i++) {
            b.begin_object ();
            b.set_member_name ("Name"); b.add_string_value (list[i].name);
            b.set_member_name ("Kind"); b.add_string_value (list[i].kind);
            b.set_member_name ("Lat"); b.add_double_value (list[i].lat);
            b.set_member_name ("Lon"); b.add_double_value (list[i].lon);
            b.set_member_name ("Map"); b.add_string_value (list[i].map);
            b.end_object ();
        }
        b.end_array ();
        var g = new Json.Generator ();
        g.set_root (b.get_root ());
        try { g.to_file (file); } catch (Error e) { }
        return list;
    }

    public GenericArray<Place> build (MapFile map, Cancellable? cancel = null) throws Error {
        // the middle interval (Mapsforge's maps: zooms 8 to 11, at base zoom 10), which has cities, towns and
        // villages; the detailed one would mean reading the whole file
        var iv = map.interval_for (11);
        var seen = new GenericSet<string> (str_hash, str_equal);
        var list = new GenericArray<Place> ();
        var base_name = Path.get_basename (map.path);
        var dot = base_name.last_index_of (".");
        var name = dot > 0 ? base_name.substring (0, dot) : base_name;
        for (int ty = iv.top; ty <= iv.bottom; ty++)
            for (int tx = iv.left; tx <= iv.right; tx++) {
                if (cancel != null) cancel.set_error_if_cancelled ();
                TileData d;
                try { d = map.read_base (iv, tx, ty, int.min (iv.max, 16), false); }
                catch (MapError e) { continue; }
                for (int i = 0; i < d.pois.length; i++) {
                    var p = d.pois[i];
                    if (p.name == null || p.name.strip ().length == 0) continue;
                    string? kind = p.tags.lookup ("place");
                    if (kind == null) {
                        var n = p.tags.lookup ("natural");
                        if (n == "peak" || n == "volcano") kind = "peak";
                    }
                    if (kind == null) continue;
                    var key = "%s|%lld|%lld".printf (p.name, (int64) Math.round (p.lat * 1000), (int64) Math.round (p.lon * 1000));
                    if (seen.contains (key)) continue;
                    seen.add (key);
                    list.add (new Place (p.name, kind, p.lat, p.lon, name));
                }
            }
        list.sort ((a, b) => a.rank != b.rank ? a.rank - b.rank : a.name.casefold ().collate (b.name.casefold ()));
        return list;
    }

    // Latin letters with accents and their plain forms (a table, so it's the same everywhere)
    private const string ACCENTED = "àáâãäåāăąçćĉċčďđèéêëēĕėęěĝğġģĥħìíîïĩīĭįıĵķĺļľŀłñńņňòóôõöøōŏőŕŗřśŝşšșţťŧțùúûüũūŭůűųŵýÿŷźżžðġ";
    private const string PLAIN = "aaaaaaaaacccccddeeeeeeeeegggghhiiiiiiiiijklllllnnnnooooooooorrrsssssttttuuuuuuuuuuwyyyzzzdg";

    /// Folds case and accents, so "Zurich" finds "Zürich" and "lodz" finds "Łódź".
    public string fold (string s) {
        var b = new StringBuilder ();
        unowned string lower_src = s;
        var lower = lower_src.down ();
        int i = 0;
        unichar c;
        while (lower.get_next_char (ref i, out c)) {
            if (c < 0x80) { b.append_unichar (c); continue; }
            int at = 0, k = 0;
            unichar a;
            bool found = false;
            while (ACCENTED.get_next_char (ref at, out a)) {
                if (a == c) { b.append_c (PLAIN[k]); found = true; break; }
                k++;
            }
            if (found) continue;
            var t = c.type ();
            if (t == UnicodeType.NON_SPACING_MARK || t == UnicodeType.SPACING_MARK) continue;
            switch (c) {
            case 'ß': b.append ("ss"); break;
            case 'æ': b.append ("ae"); break;
            case 'œ': b.append ("oe"); break;
            case 'þ': b.append ("th"); break;
            default: b.append_unichar (c); break;
            }
        }
        return b.str;
    }

    /// Best matches first: whole name, then start of the name, then start of a word, then anywhere; bigger places first.
    public GenericArray<Place> search (GenericArray<Place> places, string query, int max = 30) {
        var q = fold (query.strip ());
        var hits = new GenericArray<Place> ();
        if (q.length == 0) return hits;
        var scores = new HashTable<Place, int> (direct_hash, direct_equal);
        for (int i = 0; i < places.length; i++) {
            var n = fold (places[i].name);
            int score = n == q ? 0 : n.has_prefix (q) ? 1 : (n.contains (" " + q) || n.contains ("-" + q)) ? 2 : n.contains (q) ? 3 : 9;
            if (score == 9) continue;
            scores.insert (places[i], score);
            hits.add (places[i]);
        }
        hits.sort_with_data ((a, b) => {
            int d = scores.get (a) - scores.get (b);
            if (d != 0) return d;
            if (a.rank != b.rank) return a.rank - b.rank;
            return a.name.char_count () - b.name.char_count ();
        });
        if (hits.length > max) hits.remove_range (max, hits.length - max);
        return hits;
    }
}

}

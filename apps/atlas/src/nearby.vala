// SPDX-License-Identifier: GPL-3.0-or-later
// Streets and useful places around a point, for search. A whole map has too many to list (a large region has millions
// of named roads), so they're read from the tiles around the middle of the view when a person searches, and kept until
// the view has moved on.
namespace Atlas {

public class Nearby : Object {
    /// How far around it looks, in kilometres.
    public const double REACH = 15;

    private class Entry : Object {
        public string name;
        public string plain;          // the name, folded
        public string what;           // its kind, folded
        public string kind_text;
        public bool street;
        public double lat;
        public double lon;
        public double metres;
        /// Its place in the results: its distance, with the many stops and car parks after what they're named for.
        public double order;
    }

    public string map { get; private set; }
    public double lat { get; private set; }
    public double lon { get; private set; }
    private GenericArray<Entry> entries = new GenericArray<Entry> ();

    /// Reads the streets and useful places around a point (takes a moment in a city: call it on a thread).
    public Nearby (MapFile m, double lat, double lon, Cancellable? cancel = null) throws Error {
        map = m.path; this.lat = lat; this.lon = lon;
        var iv = m.interval_for (17);
        double d_lat = REACH / 111.2, d_lon = REACH / (111.2 * double.max (0.05, Math.cos (lat * Math.PI / 180)));
        int x0 = int.max (iv.left, Mercator.lon_to_tile_x (lon - d_lon, iv.base_zoom)), x1 = int.min (iv.right, Mercator.lon_to_tile_x (lon + d_lon, iv.base_zoom));
        int y0 = int.max (iv.top, Mercator.lat_to_tile_y (lat + d_lat, iv.base_zoom)), y1 = int.min (iv.bottom, Mercator.lat_to_tile_y (lat - d_lat, iv.base_zoom));
        // only the ways that can matter: buildings and fields are most of a tile
        var only = new bool[m.way_tags.length];
        for (int i = 0; i < only.length; i++) only[i] = m.way_tags[i].has_prefix ("highway=") || Useful.is_tag (m.way_tags[i]);
        // the same street in every tile it runs through, or place at the edge of two: kept once, at its nearest
        var seen = new HashTable<string, GenericArray<Entry>> (str_hash, str_equal);
        for (int ty = y0; ty <= y1; ty++)
            for (int tx = x0; tx <= x1; tx++) {
                if (cancel != null) cancel.set_error_if_cancelled ();
                TileData d;
                try { d = m.read_base (iv, tx, ty, 17, true, only); }
                catch (MapError e) { continue; }
                for (int i = 0; i < d.ways.length; i++) {
                    var w = d.ways[i];
                    if (w.tag ("highway") == null || w.closed && w.tag ("area") == "yes") continue;
                    var name = Useful.clean (w.name);
                    if (name == null || w.rings.length == 0) continue;
                    var r = w.rings[0];
                    int mid = r.count / 2;
                    add (seen, name, "Street", true, r.lat (mid), r.lon (mid), 3000);
                }
                var found = Useful.among (d);
                for (int i = 0; i < found.length; i++)
                    add (seen, found[i].name ?? found[i].kind.text, found[i].kind.text, false, found[i].lat, found[i].lon, found[i].name != null ? 400 : 100);
            }
        for (int i = 0; i < entries.length; i++) {
            var e = entries[i];
            e.order = e.metres + (e.kind_text == "Bus stop" || e.kind_text == "Bicycle hire" || e.kind_text == "Parking" ? REACH * 1000 : 0);
        }
        entries.sort ((a, b) => a.order < b.order ? -1 : a.order > b.order ? 1 : 0);
    }

    private void add (HashTable<string, GenericArray<Entry>> seen, string name, string kind, bool street, double lat, double lon, double apart) {
        double metres = Mercator.metres (this.lat, this.lon, lat, lon);
        if (metres > REACH * 1000) return;
        var key = kind + "|" + name;
        var same = seen.lookup (key);
        if (same == null) { same = new GenericArray<Entry> (); seen.insert (key, same); }
        for (int i = 0; i < same.length; i++) {
            var s = same[i];
            if (Mercator.metres (s.lat, s.lon, lat, lon) > apart) continue;
            if (metres < s.metres) { s.lat = lat; s.lon = lon; s.metres = metres; }
            return;
        }
        var e = new Entry ();
        e.name = name; e.plain = Places.fold (name); e.kind_text = kind; e.what = Places.fold (kind); e.street = street;
        e.lat = lat; e.lon = lon; e.metres = metres;
        same.add (e);
        entries.add (e);
    }

    /// Whether it still serves a map seen around a point.
    public bool serves (string map, double lat, double lon) {
        return map == this.map && Mercator.metres (this.lat, this.lon, lat, lon) < REACH * 1000 / 4;
    }

    /// The best matches: a whole name or kind ("pharmacy") first, then a word's start in either, each the nearest first.
    public GenericArray<Place> search (string query, int max = 8) {
        var hits = new GenericArray<Place> ();
        var q = Places.fold (query.strip ());
        if (q.char_count () < 2) return hits;
        for (int want = 0; want <= 1 && hits.length < max; want++)
            for (int i = 0; i < entries.length && hits.length < max; i++) {
                var e = entries[i];
                int score = e.plain == q || e.what == q ? 0 : e.plain.has_prefix (q) || (!e.street && e.what.has_prefix (q))
                    || e.plain.contains (" " + q) || e.plain.contains ("-" + q) ? 1 : 9;
                if (score != want) continue;
                var p = new Place (e.name, e.street ? "street" : "useful", e.lat, e.lon, map);
                p.detail = "%s · %s".printf (e.kind_text, distance (e.metres));
                hits.add (p);
            }
        return hits;
    }

    public static string distance (double metres) {
        if (metres < 950) return "%d m".printf ((int) (Math.round (metres / 50) * 50).clamp (50, 950));
        return metres < 9950 ? "%.1f km".printf (metres / 1000) : "%.0f km".printf (metres / 1000);
    }
}

}

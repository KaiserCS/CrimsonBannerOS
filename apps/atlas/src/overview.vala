// SPDX-License-Identifier: GPL-3.0-or-later
// What a map shows zoomed far out. Mapsforge's maps keep little there: up to zoom 5 only the sea and borders, main
// roads and cities from 6, and lakes, rivers and woods only in the next zoom interval (from 8). Atlas draws those zooms
// from everything the lowest interval has, with water and woods taken from the next one, simplified. They're read a
// square at a time, as they're needed, and kept while the map is open. Thread-safe.
namespace Atlas {

public class Overview : Object {
    /// Smaller areas than this, and points closer together, are left out (in pixels at the interval's highest zoom).
    private const double DETAIL = 0.5;

    private class Square : Object {
        public Mutex building;
        public int ready;            // 1 once it's read (atomic)
        public GenericArray<Poi> pois = new GenericArray<Poi> ();
        public GenericArray<Way> ways = new GenericArray<Way> ();
        public bool water;
    }

    private unowned MapFile map;
    private ZoomInterval low;
    private ZoomInterval next;
    private int square_zoom;
    private bool[] wanted;
    private Mutex lock_;
    private HashTable<string, Square> squares = new HashTable<string, Square> (str_hash, str_equal);

    /// The overview of a map, or null when its lowest zooms have no interval with more detail above them.
    public static Overview? of (MapFile map) {
        ZoomInterval low = map.intervals[0];
        for (int i = 1; i < map.intervals.length; i++) if (map.intervals[i].min < low.min) low = map.intervals[i];
        for (int i = 0; i < map.intervals.length; i++)
            if (map.intervals[i].min == low.max + 1 && map.intervals[i].base_zoom >= low.max) return new Overview (map, low, map.intervals[i]);
        return null;
    }

    private Overview (MapFile map, ZoomInterval low, ZoomInterval next) {
        this.map = map; this.low = low; this.next = next;
        square_zoom = low.max;
        wanted = new bool[map.way_tags.length];
        for (int i = 0; i < wanted.length; i++) wanted[i] = is_wanted (map.way_tags[i]);
    }

    private static bool is_wanted (string tag) {
        switch (tag) {
        case "natural=water": case "natural=wood": case "natural=glacier": case "landuse=forest": case "landuse=reservoir":
        case "landuse=basin": case "waterway=river": case "waterway=riverbank":
            return true;
        default: return false;
        }
    }

    /// Whether a zoom is one the overview is for.
    public bool covers (int zoom) { return zoom <= low.max; }

    /// Whether a tile's water and woods are read already.
    public bool ready (int zoom, int x, int y) {
        int x0, y0, x1, y1;
        range (next, square_zoom, zoom, x, y, out x0, out y0, out x1, out y1);
        for (int sy = y0; sy <= y1; sy++)
            for (int sx = x0; sx <= x1; sx++) {
                var s = square (false, sx, sy);
                if (AtomicInt.get (ref s.ready) == 0) return false;
            }
        return true;
    }

    /// What a tile shows; without its water and woods when detail is false.
    public TileData read (int zoom, int x, int y, bool detail = true) throws Error {
        var data = new TileData ();
        double pixel = 360 / Mercator.map_size (zoom);
        // a few pixels around the tile too, for the lines' width
        double lat0 = Mercator.tile_y_to_lat (y + 1, zoom) - 4 * pixel, lat1 = Mercator.tile_y_to_lat (y, zoom) + 4 * pixel;
        double lon0 = Mercator.tile_x_to_lon (x, zoom) - 4 * pixel, lon1 = Mercator.tile_x_to_lon (x + 1, zoom) + 4 * pixel;

        int x0, y0, x1, y1;
        range (low, low.base_zoom, zoom, x, y, out x0, out y0, out x1, out y1);
        data.water = x0 <= x1 && y0 <= y1;
        for (int sy = y0; sy <= y1; sy++)
            for (int sx = x0; sx <= x1; sx++) {
                var s = filled (true, sx, sy);
                data.water = data.water && s.water;
                for (int i = 0; i < s.pois.length; i++) data.pois.add (s.pois[i]);
                for (int i = 0; i < s.ways.length; i++) if (s.ways[i].touches (lat0, lon0, lat1, lon1)) data.ways.add (s.ways[i]);
            }
        if (!detail) return data;

        range (next, square_zoom, zoom, x, y, out x0, out y0, out x1, out y1);
        for (int sy = y0; sy <= y1; sy++)
            for (int sx = x0; sx <= x1; sx++) {
                var s = filled (false, sx, sy);
                for (int i = 0; i < s.ways.length; i++) {
                    var w = s.ways[i];
                    if (w.closed && w.extent < DETAIL * pixel) continue;
                    if (w.touches (lat0, lon0, lat1, lon1)) data.ways.add (w);
                }
            }
        return data;
    }

    /// The squares at a zoom that an interval covers and a tile touches.
    private static void range (ZoomInterval iv, int at, int zoom, int x, int y, out int x0, out int y0, out int x1, out int y1) {
        if (zoom >= at) { x0 = x1 = x >> (zoom - at); y0 = y1 = y >> (zoom - at); }
        else {
            int s = at - zoom;
            x0 = x << s; x1 = ((x + 1) << s) - 1; y0 = y << s; y1 = ((y + 1) << s) - 1;
        }
        int up = iv.base_zoom - at;
        x0 = int.max (x0, iv.left >> up); x1 = int.min (x1, iv.right >> up);
        y0 = int.max (y0, iv.top >> up); y1 = int.min (y1, iv.bottom >> up);
    }

    private Square square (bool lowest, int x, int y) {
        var key = "%s/%d/%d".printf (lowest ? "low" : "next", x, y);
        lock_.lock ();
        var s = squares.lookup (key);
        if (s == null) { s = new Square (); squares.insert (key, s); }
        lock_.unlock ();
        return s;
    }

    /// A square with its contents, read the first time (another worker that wants it meanwhile waits).
    private Square filled (bool lowest, int x, int y) throws Error {
        var s = square (lowest, x, y);
        s.building.lock ();
        try {
            if (s.ready == 0) {
                if (lowest) fill_low (s, x, y); else fill_next (s, x, y);
                AtomicInt.set (ref s.ready, 1);
            }
        } finally { s.building.unlock (); }
        return s;
    }

    private void fill_low (Square s, int x, int y) throws Error {
        var d = map.read_base (low, x, y, low.max);
        for (int i = 0; i < d.ways.length; i++) {
            var w = d.ways[i];
            var road = w.tag ("highway");
            if (road != null && road.has_suffix ("_link")) continue;      // slip roads: not drawn this far out, and many
            w.measure ();
            s.ways.add (w);
        }
        s.pois = d.pois; s.water = d.water;
    }

    private void fill_next (Square s, int x, int y) throws Error {
        int up = next.base_zoom - square_zoom;
        double apart = DETAIL * 360 / Mercator.map_size (square_zoom);
        for (int ty = int.max (y << up, next.top); ty <= int.min (((y + 1) << up) - 1, next.bottom); ty++)
            for (int tx = int.max (x << up, next.left); tx <= int.min (((x + 1) << up) - 1, next.right); tx++) {
                TileData d;
                // a damaged tile leaves its own water and woods out, not the roads and borders around it
                try { d = map.read_base (next, tx, ty, next.min, true, wanted); }
                catch (MapError e) { continue; }
                for (int i = 0; i < d.ways.length; i++) {
                    var w = d.ways[i];
                    w.measure ();
                    if (w.closed && w.extent < apart) continue;
                    w.thin (apart);
                    s.ways.add (w);
                }
            }
    }
}

}

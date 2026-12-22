// SPDX-License-Identifier: GPL-3.0-or-later
// A Mapsforge binary map file (version 3 to 5), as the Mapsforge project publishes for each country and region, made
// from OpenStreetMap. Read here, as needed, tile by tile:
//   header: magic, size, version, file size, date, bounding box, tile size, projection, flags (and what they promise),
//           the POI and way tag lists, and the zoom intervals, each a sub-file;
//   sub-file: a 5-byte index entry per tile at its base zoom (the top bit: all water), then the tiles;
//   tile: a zoom table (POIs and ways per zoom), the POIs, then the ways, positions in microdegrees relative to the
//         tile's top left corner, numbers in variable-length bytes.
// See Mapsforge's docs/Specification-Binary-Map-File.md. Atlas uses none of Mapsforge's code.
namespace Atlas {

public errordomain MapError { INVALID }

/// A ring or line: its points, (lat, lon) after each other.
public class Ring : Object {
    public double[] pts;
    public Ring (owned double[] pts) { this.pts = (owned) pts; }
    public int count { get { return pts.length / 2; } }
    public double lat (int i) { return pts[2 * i]; }
    public double lon (int i) { return pts[2 * i + 1]; }
}

/// A place or point of interest in a map file.
public class Poi : Object {
    public double lat;
    public double lon;
    public int layer;
    public HashTable<string, string> tags = new HashTable<string, string> (str_hash, str_equal);
    public string? name;
    public string? house_number;
    public bool has_elevation;
    public int elevation;
}

/// A way: a line, or an area (closed, or several rings: the first outer, the rest holes).
public class Way : Object {
    public int layer;
    public HashTable<string, string> tags = new HashTable<string, string> (str_hash, str_equal);
    public string? name;
    public string? reference;
    public bool has_label;
    public double label_lat;
    public double label_lon;
    /// Rings or lines: each way data block's coordinate blocks, all together.
    public GenericArray<Ring> rings = new GenericArray<Ring> ();

    public bool closed {
        get {
            if (rings.length == 0 || rings[0].count <= 2) return false;
            var r = rings[0];
            int n = r.count - 1;
            return Math.fabs (r.lat (0) - r.lat (n)) < 1e-7 && Math.fabs (r.lon (0) - r.lon (n)) < 1e-7;
        }
    }

    public string? tag (string k) { return tags.lookup (k); }

    // where it lies, once measured
    private double min_lat = 90;
    private double min_lon = 180;
    private double max_lat = -90;
    private double max_lon = -180;

    public void measure () {
        for (int k = 0; k < rings.length; k++)
            for (int i = 0; i < rings[k].count; i++) {
                double lat = rings[k].lat (i), lon = rings[k].lon (i);
                min_lat = double.min (min_lat, lat); max_lat = double.max (max_lat, lat);
                min_lon = double.min (min_lon, lon); max_lon = double.max (max_lon, lon);
            }
    }

    /// The middle of an area's outer ring, by its bounds.
    public void middle (out double lat, out double lon) {
        double a = 90, b = -90, c = 180, d = -180;
        for (int i = 0; i < rings[0].count; i++) {
            a = double.min (a, rings[0].lat (i)); b = double.max (b, rings[0].lat (i));
            c = double.min (c, rings[0].lon (i)); d = double.max (d, rings[0].lon (i));
        }
        lat = (a + b) / 2; lon = (c + d) / 2;
    }

    /// Its longer side, in degrees (measured first).
    public double extent { get { return double.max (max_lat - min_lat, max_lon - min_lon); } }

    /// Whether its bounds meet a box (measured first).
    public bool touches (double lat0, double lon0, double lat1, double lon1) {
        return max_lat >= lat0 && min_lat <= lat1 && max_lon >= lon0 && min_lon <= lon1;
    }

    /// Leaves out points closer than this (in degrees) to the one kept before, but never a ring's first or last.
    public void thin (double apart) {
        for (int k = 0; k < rings.length; k++) {
            var r = rings[k];
            if (r.count <= 2) continue;
            double[] kept = { r.lat (0), r.lon (0) };
            for (int i = 1; i < r.count - 1; i++) {
                int n = kept.length;
                if (Math.fabs (r.lat (i) - kept[n - 2]) < apart && Math.fabs (r.lon (i) - kept[n - 1]) < apart) continue;
                kept += r.lat (i); kept += r.lon (i);
            }
            kept += r.lat (r.count - 1); kept += r.lon (r.count - 1);
            rings[k] = new Ring ((owned) kept);
        }
    }
}

public class ZoomInterval : Object {
    public int base_zoom;
    public int min;
    public int max;
    public int64 start;
    public int64 size;
    // the tiles at the base zoom the file covers
    public int left;
    public int top;
    public int right;
    public int bottom;
    public int width { get { return right - left + 1; } }
    public int height { get { return bottom - top + 1; } }
}

/// The contents of one tile at a zoom: its places and ways, and whether it's all water (open sea).
public class TileData : Object {
    public GenericArray<Poi> pois = new GenericArray<Poi> ();
    public GenericArray<Way> ways = new GenericArray<Way> ();
    public bool water;
}

public class MapFile : Object {
    public const string MAGIC = "mapsforge binary OSM";
    public string path { get; private set; }
    public int version;
    public int64 file_size;
    public DateTime date;
    public double min_lat;
    public double min_lon;
    public double max_lat;
    public double max_lon;
    public int tile_size;
    public string projection = "";
    public bool debug;
    public bool has_start;
    public double start_lat;
    public double start_lon;
    public int start_zoom = -1;
    public string? languages;
    public string? comment;
    public string? created_by;
    public GenericArray<string> poi_tags = new GenericArray<string> ();
    public GenericArray<string> way_tags = new GenericArray<string> ();
    public GenericArray<ZoomInterval> intervals = new GenericArray<ZoomInterval> ();

    /// What it shows at its lowest zooms (null: only what the file has there).
    public Overview? overview { get; private set; }

    private FileInputStream file;
    private Mutex lock_;

    public MapFile (string path) throws Error {
        this.path = path;
        file = File.new_for_path (path).read ();
        read_header ();
    }

    public static bool is_map_file (string path) {
        try {
            var s = File.new_for_path (path).read ();
            var b = new uint8[MAGIC.length];
            size_t got;
            s.read_all (b, out got);
            return got == b.length && Memory.cmp (b, MAGIC.data, b.length) == 0;
        } catch (Error e) { return false; }
    }

    private void read_header () throws Error {
        var head = read_at (0, 24);
        if (Memory.cmp (head, MAGIC.data, 20) != 0) throw new MapError.INVALID ("This isn't a Mapsforge map file.");
        int size = big_int (head, 20);
        if (size < 70 || size > 1000000) throw new MapError.INVALID ("This map file's header is damaged.");
        var r = new Reader (read_at (24, size));
        version = r.i32 ();
        if (version < 3 || version > 5) throw new MapError.INVALID ("This map file is version %d; Atlas reads versions 3 to 5.", version);
        file_size = r.i64 ();
        date = new DateTime.from_unix_utc (r.i64 () / 1000);
        min_lat = r.i32 () / 1e6; min_lon = r.i32 () / 1e6; max_lat = r.i32 () / 1e6; max_lon = r.i32 () / 1e6;
        tile_size = r.u16 ();
        projection = r.text ();
        int flags = r.u8 ();
        debug = (flags & 0x80) != 0;
        if ((flags & 0x40) != 0) { has_start = true; start_lat = r.i32 () / 1e6; start_lon = r.i32 () / 1e6; }
        if ((flags & 0x20) != 0) start_zoom = r.u8 ();
        if ((flags & 0x10) != 0) languages = r.text ();
        if ((flags & 0x08) != 0) comment = r.text ();
        if ((flags & 0x04) != 0) created_by = r.text ();
        int n = r.u16 ();
        for (int i = 0; i < n; i++) poi_tags.add (r.text ());
        n = r.u16 ();
        for (int i = 0; i < n; i++) way_tags.add (r.text ());
        n = r.u8 ();
        if (n == 0) throw new MapError.INVALID ("This map file has no zoom intervals.");
        for (int i = 0; i < n; i++) {
            var z = new ZoomInterval ();
            z.base_zoom = r.u8 (); z.min = r.u8 (); z.max = r.u8 (); z.start = r.i64 (); z.size = r.i64 ();
            z.left = Mercator.lon_to_tile_x (min_lon, z.base_zoom); z.right = Mercator.lon_to_tile_x (max_lon, z.base_zoom);
            z.top = Mercator.lat_to_tile_y (max_lat, z.base_zoom); z.bottom = Mercator.lat_to_tile_y (min_lat, z.base_zoom);
            intervals.add (z);
        }
        overview = Overview.of (this);
    }

    private uint8[] read_at (int64 pos, int length) throws Error {
        var b = new uint8[length];
        size_t got = 0;
        lock_.lock ();
        try {
            file.seek (pos, SeekType.SET);
            file.read_all (b, out got);
        } finally { lock_.unlock (); }
        if (got < length) throw new MapError.INVALID ("The map file ends early: it may be damaged or still downloading.");
        return b;
    }

    /// The interval that serves a zoom (outside every interval: the nearest).
    public ZoomInterval interval_for (int zoom) {
        for (int i = 0; i < intervals.length; i++) if (zoom >= intervals[i].min && zoom <= intervals[i].max) return intervals[i];
        ZoomInterval lowest = intervals[0], highest = intervals[0];
        for (int i = 0; i < intervals.length; i++) {
            if (intervals[i].min < lowest.min) lowest = intervals[i];
            if (intervals[i].max > highest.max) highest = intervals[i];
        }
        return zoom < lowest.min ? lowest : highest;
    }

    /// Everything the file has for a map tile at a zoom (from the base-zoom tiles that cover it).
    public TileData read (int zoom, int x, int y) throws Error {
        var iv = interval_for (zoom);
        int table_zoom = zoom.clamp (iv.min, iv.max);
        var data = new TileData ();
        int x0, x1, y0, y1;
        if (zoom >= iv.base_zoom) { x0 = x1 = x >> (zoom - iv.base_zoom); y0 = y1 = y >> (zoom - iv.base_zoom); }
        else {
            int s = iv.base_zoom - zoom;
            x0 = x << s; x1 = ((x + 1) << s) - 1; y0 = y << s; y1 = ((y + 1) << s) - 1;
        }
        x0 = int.max (x0, iv.left); x1 = int.min (x1, iv.right); y0 = int.max (y0, iv.top); y1 = int.min (y1, iv.bottom);
        bool all_water = x0 <= x1 && y0 <= y1;
        for (int ty = y0; ty <= y1; ty++)
            for (int tx = x0; tx <= x1; tx++)
                all_water = read_base_tile (iv, tx, ty, table_zoom, data, true) && all_water;
        data.water = all_water && x0 <= x1;
        return data;
    }

    /// One tile at an interval's base zoom, with what it has up to a zoom; only ways with a tag marked in only, if given.
    public TileData read_base (ZoomInterval iv, int tx, int ty, int zoom, bool ways = true, bool[]? only = null) throws Error {
        var d = new TileData ();
        d.water = read_base_tile (iv, tx, ty, zoom.clamp (iv.min, iv.max), d, ways, only);
        return d;
    }

    /// One tile at an interval's base zoom; true when it's all water.
    private bool read_base_tile (ZoomInterval iv, int tx, int ty, int zoom, TileData into, bool read_ways, bool[]? only = null) throws Error {
        int64 index = (int64) (ty - iv.top) * iv.width + (tx - iv.left);
        int64 index_start = iv.start + (debug ? 16 : 0);
        int64 total = (int64) iv.width * iv.height;
        var entry = read_at (index_start + index * 5, index + 1 < total ? 10 : 5);
        int64 e0 = five (entry, 0);
        bool water = (e0 & 0x8000000000) != 0;
        int64 offset = e0 & 0x7FFFFFFFFF;
        int64 next = index + 1 < total ? five (entry, 5) & 0x7FFFFFFFFF : iv.size;
        int64 length = next - offset;
        if (length <= 0) return water;
        if (length > 50000000) throw new MapError.INVALID ("A tile in this map file is too large: the file may be damaged.");
        var r = new Reader (read_at (iv.start + offset, (int) length));
        if (debug) r.skip (32);
        int rows = iv.max - iv.min + 1, up_to = zoom - iv.min;
        int pois = 0, ways = 0;
        for (int i = 0; i < rows; i++) {
            int p = (int) r.vbe_u (), w = (int) r.vbe_u ();
            if (i <= up_to) { pois += p; ways += w; }
        }
        int first_way = (int) r.vbe_u ();
        int ways_at = r.pos + first_way;
        double lat0 = Mercator.tile_y_to_lat (ty, iv.base_zoom), lon0 = Mercator.tile_x_to_lon (tx, iv.base_zoom);
        for (int i = 0; i < pois; i++) into.pois.add (read_poi (r, lat0, lon0));
        if (!read_ways) return water;
        r.pos = ways_at;
        for (int i = 0; i < ways && r.pos < r.length; i++) {
            var w = read_way (r, lat0, lon0, only);
            if (w != null) into.ways.add (w);
        }
        return water;
    }

    private Poi read_poi (Reader r, double lat0, double lon0) throws Error {
        if (debug) r.skip (32);
        var p = new Poi ();
        p.lat = lat0 + r.vbe_s () / 1e6;
        p.lon = lon0 + r.vbe_s () / 1e6;
        int special = r.u8 ();                      // the layer (+5) in the high four bits, the tag count in the low
        p.layer = (special >> 4) - 5;
        read_tags (r, special & 0x0F, poi_tags, p.tags);
        int flags = r.u8 ();
        if ((flags & 0x80) != 0) p.name = display (r.text ());
        if ((flags & 0x40) != 0) p.house_number = r.text ();
        if ((flags & 0x20) != 0) { p.has_elevation = true; p.elevation = (int) r.vbe_s (); }
        return p;
    }

    private Way? read_way (Reader r, double lat0, double lon0, bool[]? only) throws Error {
        if (debug) r.skip (32);
        int size = (int) r.vbe_u ();
        int end = r.pos + size;
        r.skip (2);                                   // which of the 16 sub-tiles it touches
        int special = r.u8 ();
        var w = new Way ();
        w.layer = (special >> 4) - 5;
        if (!read_tags (r, special & 0x0F, way_tags, w.tags, only)) { r.pos = end; return null; }
        int flags = r.u8 ();
        if ((flags & 0x80) != 0) w.name = display (r.text ());
        if ((flags & 0x40) != 0) r.text ();           // house number
        if ((flags & 0x20) != 0) w.reference = r.text ();
        bool has_label = (flags & 0x10) != 0;
        double llat = 0, llon = 0;
        if (has_label) { llat = r.vbe_s () / 1e6; llon = r.vbe_s () / 1e6; }
        int blocks = (flags & 0x08) != 0 ? (int) r.vbe_u () : 1;
        bool double_delta = (flags & 0x04) != 0;
        for (int b = 0; b < blocks; b++) {
            int rings = (int) r.vbe_u ();
            for (int k = 0; k < rings; k++) {
                int nodes = (int) r.vbe_u ();
                if (nodes <= 0 || nodes > 10000000) { r.pos = end; return null; }
                var pts = new double[nodes * 2];
                // summed in whole micro-degrees, so a ring that ends where it began comes back exactly closed
                int64 lat = r.vbe_s (), lon = r.vbe_s ();
                pts[0] = lat0 + lat / 1e6; pts[1] = lon0 + lon / 1e6;
                int64 d_lat = 0, d_lon = 0;
                for (int i = 1; i < nodes; i++) {
                    int64 a = r.vbe_s (), o = r.vbe_s ();
                    if (double_delta) { d_lat += a; d_lon += o; lat += d_lat; lon += d_lon; }
                    else { lat += a; lon += o; }
                    pts[2 * i] = lat0 + lat / 1e6; pts[2 * i + 1] = lon0 + lon / 1e6;
                }
                w.rings.add (new Ring ((owned) pts));
            }
        }
        if (has_label && w.rings.length > 0) {
            w.has_label = true;
            w.label_lat = w.rings[0].lat (0) + llat;
            w.label_lon = w.rings[0].lon (0) + llon;
        }
        r.pos = end;
        return w;
    }

    /// Tags by number; a tag such as "ele=%i" has its value in the data, after the numbers. False, with nothing more
    /// read, when only is given and marks none of them.
    private static bool read_tags (Reader r, int count, GenericArray<string> names, HashTable<string, string> into, bool[]? only = null) throws Error {
        var ids = new int[count];
        bool any = only == null;
        for (int i = 0; i < count; i++) {
            ids[i] = (int) r.vbe_u ();
            if (!any && ids[i] >= 0 && ids[i] < only.length) any = only[ids[i]];
        }
        if (!any) return false;
        foreach (var id in ids) {
            if (id < 0 || id >= names.length) continue;
            var t = names[id];
            var eq = t.index_of ("=");
            var key = eq < 0 ? t : t.substring (0, eq);
            var value = eq < 0 ? "" : t.substring (eq + 1);
            if (value.length == 2 && value[0] == '%') {
                switch (value[1]) {
                case 'b': value = ((int8) r.u8 ()).to_string (); break;
                case 'h': value = ((int16) r.u16 ()).to_string (); break;
                case 'i': value = r.i32 ().to_string (); break;
                case 'f':
                    int bits = r.i32 ();
                    float f = 0;
                    Memory.copy (&f, &bits, 4);
                    value = ((double) f).to_string ();
                    break;
                case 's': value = r.text (); break;
                default: break;
                }
            }
            into.insert (key, value);
        }
        return true;
    }

    /// A name in several languages ("Name\rde\bName…"): the first, the local one. With no local one ("en\bName…"), the
    /// first there is.
    internal static string display (string name) {
        foreach (unowned string part in name.split ("\r")) {
            if (part.length == 0) continue;
            var b = part.index_of ("\b");
            return part.substring (b + 1);
        }
        return "";
    }

    internal static int big_int (uint8[] b, int i) { return (int) (((uint) b[i] << 24) | ((uint) b[i + 1] << 16) | ((uint) b[i + 2] << 8) | b[i + 3]); }
    private static int64 five (uint8[] b, int i) {
        return ((int64) b[i] << 32) | ((int64) b[i + 1] << 24) | ((int64) b[i + 2] << 16) | ((int64) b[i + 3] << 8) | b[i + 4];
    }

    /// Big-endian fixed numbers, Mapsforge's variable-length ones, and its strings.
    public class Reader : Object {
        private uint8[] b;
        public int pos;
        public int length { get { return b.length; } }
        public Reader (owned uint8[] b) { this.b = (owned) b; }

        private void need (int n) throws MapError {
            if (pos + n > b.length) throw new MapError.INVALID ("The map file ends early: it may be damaged or still downloading.");
        }
        public void skip (int n) throws MapError { need (n); pos += n; }
        public int u8 () throws MapError { need (1); return b[pos++]; }
        public int u16 () throws MapError { need (2); int v = (b[pos] << 8) | b[pos + 1]; pos += 2; return v; }
        public int i32 () throws MapError { need (4); int v = big_int (b, pos); pos += 4; return v; }
        public int64 i64 () throws MapError {
            need (8);
            int64 v = 0;
            for (int i = 0; i < 8; i++) v = (v << 8) | b[pos + i];
            pos += 8;
            return v;
        }

        /// Unsigned: seven bits a byte, least significant first, the top bit set while more follow.
        public int64 vbe_u () throws MapError {
            int64 v = 0; int shift = 0;
            while (true) {
                int x = u8 ();
                if ((x & 0x80) == 0) return v | ((int64) x << shift);
                v |= (int64) (x & 0x7F) << shift;
                shift += 7;
                if (shift > 63) throw new MapError.INVALID ("A number in the map file is too long.");
            }
        }

        /// Signed: as unsigned, but the last byte has six bits and its 0x40 bit for a negative number.
        public int64 vbe_s () throws MapError {
            int64 v = 0; int shift = 0;
            while (true) {
                int x = u8 ();
                if ((x & 0x80) == 0) {
                    v |= (int64) (x & 0x3F) << shift;
                    return (x & 0x40) != 0 ? -v : v;
                }
                v |= (int64) (x & 0x7F) << shift;
                shift += 7;
                if (shift > 63) throw new MapError.INVALID ("A number in the map file is too long.");
            }
        }

        public string text () throws MapError {
            int n = (int) vbe_u ();
            if (n < 0) throw new MapError.INVALID ("A name in the map file is damaged.");
            need (n);
            var z = new uint8[n + 1];
            Memory.copy (z, &b[pos], n);
            z[n] = 0;
            pos += n;
            string s = (string) z;
            return s.validate () ? s : s.make_valid ();
        }
    }
}

}

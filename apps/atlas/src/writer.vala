// SPDX-License-Identifier: GPL-3.0-or-later
// Writes a small Mapsforge map file (version 5): one zoom interval, every feature in every tile it might touch,
// single- or double-delta coordinates. For the tests and the example map; real maps come from the Mapsforge project.
namespace Atlas {

/// A feature to write: a point (one coordinate) or a way (rings or a line), with its tags in the order given.
public class Feature : Object {
    public GenericArray<string> keys = new GenericArray<string> ();
    public GenericArray<string> values = new GenericArray<string> ();
    public string? name;
    public string? reference;
    public GenericArray<Ring> rings = new GenericArray<Ring> ();
    public int layer;
    public bool has_elevation;
    public int elevation;

    public bool is_point { get { return rings.length == 1 && rings[0].count == 1; } }

    public Feature tag (string k, string v) {
        for (int i = 0; i < keys.length; i++) if (keys[i] == k) { values[i] = v; return this; }
        keys.add (k); values.add (v);
        return this;
    }

    /// A road's number.
    public Feature numbered (string r) { reference = r; return this; }

    public static Feature point (double lat, double lon, string? name = null) {
        var f = new Feature ();
        f.name = name;
        f.rings.add (new Ring ({ lat, lon }));
        return f;
    }

    /// pts: lat, lon, lat, lon…
    public static Feature line (string? name, double[] pts) {
        var f = new Feature ();
        f.name = name;
        f.rings.add (new Ring (pts));
        return f;
    }

    /// An area: its ring closed if it isn't already.
    public static Feature area (string? name, double[] ring) {
        var f = new Feature ();
        f.name = name;
        double[] r = ring;
        int n = r.length;
        if (n >= 2 && (r[0] != r[n - 2] || r[1] != r[n - 1])) { r += r[0]; r += r[1]; }
        f.rings.add (new Ring (r));
        return f;
    }

    internal void bounds (out double min_lat, out double max_lat, out double min_lon, out double max_lon) {
        min_lat = double.MAX; max_lat = -double.MAX; min_lon = double.MAX; max_lon = -double.MAX;
        for (int k = 0; k < rings.length; k++)
            for (int i = 0; i < rings[k].count; i++) {
                min_lat = double.min (min_lat, rings[k].lat (i)); max_lat = double.max (max_lat, rings[k].lat (i));
                min_lon = double.min (min_lon, rings[k].lon (i)); max_lon = double.max (max_lon, rings[k].lon (i));
            }
    }
}

namespace MapWriter {
    /// water: the base-zoom tiles marked all water, as "x,y".
    public void write (string file, GenericArray<Feature> features, double min_lat, double min_lon, double max_lat, double max_lon,
                       int base_zoom = 12, int min_zoom = 0, int max_zoom = 21, double[]? start = null,
                       GenericSet<string>? water = null, bool double_delta = false) throws Error {
        // the tag lists, in the order they're first met
        var poi_tags = new GenericArray<string> ();
        var way_tags = new GenericArray<string> ();
        for (int i = 0; i < features.length; i++) {
            var f = features[i];
            for (int k = 0; k < f.keys.length; k++) id (f.is_point ? poi_tags : way_tags, f.keys[k] + "=" + f.values[k]);
        }
        int left = Mercator.lon_to_tile_x (min_lon, base_zoom), right = Mercator.lon_to_tile_x (max_lon, base_zoom);
        int top = Mercator.lat_to_tile_y (max_lat, base_zoom), bottom = Mercator.lat_to_tile_y (min_lat, base_zoom);
        int width = right - left + 1, height = bottom - top + 1;
        int rows = max_zoom - min_zoom + 1;

        // each tile: everything that touches it (by bounding box), placed at the lowest zoom of the interval
        var tiles = new GenericArray<Bytes> ();
        for (int ty = top; ty <= bottom; ty++)
            for (int tx = left; tx <= right; tx++) {
                double t_lat0 = Mercator.tile_y_to_lat (ty, base_zoom), t_lon0 = Mercator.tile_x_to_lon (tx, base_zoom);
                double t_lat1 = Mercator.tile_y_to_lat (ty + 1, base_zoom), t_lon1 = Mercator.tile_x_to_lon (tx + 1, base_zoom);
                var pois = new GenericArray<Feature> ();
                var ways = new GenericArray<Feature> ();
                for (int i = 0; i < features.length; i++) {
                    double a, b, c, d;
                    features[i].bounds (out a, out b, out c, out d);
                    if (!(b >= t_lat1 && a <= t_lat0 && d >= t_lon0 && c <= t_lon1)) continue;
                    if (features[i].is_point) pois.add (features[i]); else ways.add (features[i]);
                }
                var poi_bytes = new Out ();
                for (int i = 0; i < pois.length; i++) {
                    var p = pois[i];
                    poi_bytes.vbe_s (micro (p.rings[0].lat (0) - t_lat0)); poi_bytes.vbe_s (micro (p.rings[0].lon (0) - t_lon0));
                    poi_bytes.u8 ((uint8) (((p.layer + 5) << 4) | p.keys.length));
                    for (int k = 0; k < p.keys.length; k++) poi_bytes.vbe_u (id (poi_tags, p.keys[k] + "=" + p.values[k]));
                    poi_bytes.u8 ((uint8) ((p.name != null ? 0x80 : 0) | (p.has_elevation ? 0x20 : 0)));
                    if (p.name != null) poi_bytes.text (p.name);
                    if (p.has_elevation) poi_bytes.vbe_s (p.elevation);
                }
                var way_bytes = new Out ();
                for (int i = 0; i < ways.length; i++) {
                    var w = ways[i];
                    var body = new Out ();
                    body.u8 (0xFF); body.u8 (0xFF);                       // every sub-tile
                    body.u8 ((uint8) (((w.layer + 5) << 4) | w.keys.length));
                    for (int k = 0; k < w.keys.length; k++) body.vbe_u (id (way_tags, w.keys[k] + "=" + w.values[k]));
                    body.u8 ((uint8) ((w.name != null ? 0x80 : 0) | (w.reference != null ? 0x20 : 0) | (double_delta ? 0x04 : 0)));   // one block
                    if (w.name != null) body.text (w.name);
                    if (w.reference != null) body.text (w.reference);
                    body.vbe_u (w.rings.length);
                    for (int k = 0; k < w.rings.length; k++) {
                        var ring = w.rings[k];
                        body.vbe_u (ring.count);
                        body.vbe_s (micro (ring.lat (0) - t_lat0)); body.vbe_s (micro (ring.lon (0) - t_lon0));
                        int64 d_lat0 = 0, d_lon0 = 0;
                        for (int j = 1; j < ring.count; j++) {
                            int64 d_lat = (int64) micro (ring.lat (j)) - micro (ring.lat (j - 1));
                            int64 d_lon = (int64) micro (ring.lon (j)) - micro (ring.lon (j - 1));
                            body.vbe_s (double_delta ? d_lat - d_lat0 : d_lat);
                            body.vbe_s (double_delta ? d_lon - d_lon0 : d_lon);
                            d_lat0 = d_lat; d_lon0 = d_lon;
                        }
                    }
                    way_bytes.vbe_u (body.length);
                    way_bytes.append (body.data);
                }
                var t = new Out ();
                for (int z = 0; z < rows; z++) { t.vbe_u (z == 0 ? pois.length : 0); t.vbe_u (z == 0 ? ways.length : 0); }
                t.vbe_u (poi_bytes.length);
                t.append (poi_bytes.data);
                t.append (way_bytes.data);
                tiles.add (new Bytes (t.data));
            }

        // the sub-file: the index (5 bytes a tile, offsets from the sub-file's start), then the tiles
        var sub = new Out ();
        int64 offset = (int64) width * height * 5;
        int n = 0;
        for (int ty = top; ty <= bottom; ty++)
            for (int tx = left; tx <= right; tx++) {
                int64 v = offset | (water != null && water.contains ("%d,%d".printf (tx, ty)) ? 0x8000000000 : 0);
                for (int s = 32; s >= 0; s -= 8) sub.u8 ((uint8) (v >> s));
                offset += tiles[n++].length;
            }
        for (int i = 0; i < tiles.length; i++) sub.append (tiles[i].get_data ());

        // the header, then the sub-file after it
        var h = new Out ();
        h.i32 (5);
        int file_size_at = h.length; h.i64 (0);
        h.i64 (new DateTime.now_utc ().to_unix () * 1000);
        h.i32 (micro (min_lat)); h.i32 (micro (min_lon)); h.i32 (micro (max_lat)); h.i32 (micro (max_lon));
        h.u16 (256);
        h.text ("Mercator");
        h.u8 ((uint8) ((start != null ? 0x40 : 0) | 0x04));
        if (start != null) { h.i32 (micro (start[0])); h.i32 (micro (start[1])); }
        h.text ("Crimson Banner OS Atlas (MapWriter)");
        h.u16 (poi_tags.length); for (int i = 0; i < poi_tags.length; i++) h.text (poi_tags[i]);
        h.u16 (way_tags.length); for (int i = 0; i < way_tags.length; i++) h.text (way_tags[i]);
        h.u8 (1);
        h.u8 ((uint8) base_zoom); h.u8 ((uint8) min_zoom); h.u8 ((uint8) max_zoom);
        int start_at = h.length; h.i64 (0); h.i64 (sub.length);
        int64 sub_start = 20 + 4 + h.length;
        int64 file_size = sub_start + sub.length;
        h.put (file_size_at, file_size);
        h.put (start_at, sub_start);
        var all = new Out ();
        all.append (MapFile.MAGIC.data);
        all.i32 (h.length);
        all.append (h.data);
        all.append (sub.data);
        FileUtils.set_data (file, all.data);
    }

    private int id (GenericArray<string> list, string t) {
        for (int i = 0; i < list.length; i++) if (list[i] == t) return i;
        list.add (t);
        return list.length - 1;
    }

    private int micro (double degrees) { return (int) Math.round (degrees * 1e6); }

    /// Mapsforge's encodings, written.
    public class Out : Object {
        private ByteArray b = new ByteArray ();
        public int length { get { return (int) b.len; } }
        public unowned uint8[] data { get { unowned uint8[] d = b.data; return d; } }
        public void u8 (uint8 x) { uint8[] one = { x }; b.append (one); }
        public void append (uint8[] x) { b.append (x); }
        public void u16 (int v) { u8 ((uint8) (v >> 8)); u8 ((uint8) v); }
        public void i32 (int v) { for (int s = 24; s >= 0; s -= 8) u8 ((uint8) (v >> s)); }
        public void i64 (int64 v) { for (int s = 56; s >= 0; s -= 8) u8 ((uint8) (v >> s)); }
        public void put (int at, int64 v) { for (int i = 0; i < 8; i++) b.data[at + i] = (uint8) (v >> (56 - 8 * i)); }
        public void vbe_u (int64 v) {
            while (v > 0x7F) { u8 ((uint8) ((v & 0x7F) | 0x80)); v >>= 7; }
            u8 ((uint8) v);
        }
        public void vbe_s (int64 v) {
            bool neg = v < 0;
            int64 m = neg ? -v : v;
            while (m > 0x3F) { u8 ((uint8) ((m & 0x7F) | 0x80)); m >>= 7; }
            u8 ((uint8) (m | (neg ? 0x40 : 0)));
        }
        public void text (string s) { vbe_u (s.length); append (s.data); }
    }
}

}

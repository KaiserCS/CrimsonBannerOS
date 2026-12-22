// SPDX-License-Identifier: GPL-3.0-or-later
// Names along roads and rivers, and roads' numbers: where on each line there's a stretch long and straight enough to
// write on. Worked out with the tile, on a worker; the view then writes those that have room (mapview.vala).
namespace Atlas {

/// A name along a line: its middle in pixels at the tile's zoom, the way it runs, and the length it was given.
public class LineName : Object {
    public string text;
    public string kind;         // "street", "water", or "ref" (a road's number, written level on a plate)
    public string road = "";    // the kind of road
    public int rank;
    public double world_x;
    public double world_y;
    public double angle;        // radians, never upside down
    public double room;
}

namespace LineNames {
    /// The distance between two writings of a name on a line, in points.
    private const double APART = 420;
    private const double STEP = 24;
    private const int MAX_CHARS = 60;

    private class Line : Object {
        public string text;
        public string kind;
        public string road;
        public int rank;
        public GenericArray<Ring> parts = new GenericArray<Ring> ();
    }

    /// The names whose middle is in a tile.
    public GenericArray<LineName> along (TileData data, int z, int x, int y) {
        var lines = new HashTable<string, Line> (str_hash, str_equal);
        for (int i = 0; i < data.ways.length; i++) {
            var w = data.ways[i];
            var hw = w.tag ("highway");
            var name = Useful.clean (w.name);
            if (hw != null) {
                int rank;
                int from = road_from (hw, out rank);
                if (name != null && z >= from) add (lines, name, "street", hw, rank, w);
                var number = first_number (w.reference);
                if (number != null && z >= number_from (hw)) add (lines, number, "ref", hw, rank, w);
            } else if (name != null) {
                var ww = w.tag ("waterway") ?? "";
                if (((ww == "river" || ww == "canal") && z >= 12) || (ww == "stream" && z >= 15)) add (lines, name, "water", ww, 4, w);
            }
        }
        var found = new GenericArray<LineName> ();
        double left = x * (double) Mercator.TILE_SIZE, top = y * (double) Mercator.TILE_SIZE;
        lines.foreach ((k, line) => {
            var joined = join (line.parts);
            for (int i = 0; i < joined.length; i++) place (line, joined[i], z, left, top, found);
        });
        return found;
    }

    private void add (HashTable<string, Line> lines, string text, string kind, string road, int rank, Way w) {
        if (text.char_count () > MAX_CHARS) return;
        var key = kind + "|" + text;
        var line = lines.lookup (key);
        if (line == null) {
            line = new Line ();
            line.text = text; line.kind = kind; line.road = road; line.rank = rank;
            lines.insert (key, line);
        } else if (rank < line.rank) { line.rank = rank; line.road = road; }
        for (int k = 0; k < w.rings.length; k++) if (w.rings[k].count > 1) line.parts.add (w.rings[k]);
    }

    /// The zoom a kind of road's name shows from, and how it ranks.
    private int road_from (string road, out int rank) {
        switch (road.replace ("_link", "")) {
        case "motorway": case "trunk": rank = 0; return road.has_suffix ("_link") ? 99 : 13;
        case "primary": rank = 1; return 13;
        case "secondary": rank = 2; return 13;
        case "tertiary": rank = 3; return 14;
        case "unclassified": case "residential": case "living_street": case "road": case "pedestrian": rank = 4; return 15;
        default: rank = 5; return 16;
        }
    }

    private int number_from (string road) {
        switch (road) {
        case "motorway": return 8;
        case "trunk": return 9;
        case "primary": return 11;
        case "secondary": return 13;
        case "tertiary": return 14;
        default: return 99;
        }
    }

    /// A road with several numbers ("I 80;US 6"): the first.
    private string? first_number (string? r) {
        if (r == null) return null;
        var s = Useful.clean (r.split (";")[0]);
        return s != null && s.char_count () <= 10 ? s : null;
    }

    private string end_key (Ring r, bool last) {
        int i = last ? r.count - 1 : 0;
        return "%.0f,%.0f".printf (r.lat (i) * 1e5, r.lon (i) * 1e5);
    }

    /// Joins lines that meet end to end: OpenStreetMap cuts a street at every change (a bridge, a speed limit).
    internal GenericArray<Ring> join (GenericArray<Ring> parts) {
        var ends = new HashTable<string, GenericArray<int>> (str_hash, str_equal);
        for (int i = 0; i < parts.length; i++)
            for (int e = 0; e < 2; e++) {
                var k = end_key (parts[i], e == 1);
                var at = ends.lookup (k);
                if (at == null) { at = new GenericArray<int> (); ends.insert (k, at); }
                at.add (i);
            }
        var used = new bool[parts.length];
        var list = new GenericArray<Ring> ();
        for (int i = 0; i < parts.length; i++) {
            if (used[i]) continue;
            used[i] = true;
            var ahead = beyond (parts, ends, used, end_key (parts[i], true));
            var behind = beyond (parts, ends, used, end_key (parts[i], false));
            if (ahead.length == 0 && behind.length == 0) { list.add (parts[i]); continue; }
            double[] all = {};
            for (int j = behind.length - 2; j >= 0; j -= 2) { all += behind[j]; all += behind[j + 1]; }
            foreach (var v in parts[i].pts) all += v;
            foreach (var v in ahead) all += v;
            list.add (new Ring ((owned) all));
        }
        return list;
    }

    /// The points of the lines that carry on from an end, one after another; each is marked used.
    private double[] beyond (GenericArray<Ring> parts, HashTable<string, GenericArray<int>> ends, bool[] used, owned string at) {
        double[] onto = {};
        while (true) {
            int next = -1;
            var here = ends.lookup (at);
            for (int i = 0; i < here.length && next < 0; i++) if (!used[here[i]]) next = here[i];
            if (next < 0) return onto;
            used[next] = true;
            var r = parts[next];
            bool forward = end_key (r, false) == at;
            for (int i = 1; i < r.count; i++) {
                int j = forward ? i : r.count - 1 - i;
                onto += r.lat (j); onto += r.lon (j);
            }
            at = end_key (r, forward);
        }
    }

    /// About how long a name is in the view's 11.5-point type.
    private double width_of (string text) {
        double w = 8;
        int i = 0;
        unichar c;
        while (text.get_next_char (ref i, out c)) w += c.iswide () ? 12.5 : 6.8;
        return w;
    }

    private void place (Line line, Ring ring, int z, double left, double top, GenericArray<LineName> found) {
        int n = ring.count;
        var px = new double[n];
        var py = new double[n];
        var far = new double[n];         // along the line to each point
        for (int i = 0; i < n; i++) {
            px[i] = Mercator.lon_to_x (ring.lon (i), z);
            py[i] = Mercator.lat_to_y (ring.lat (i), z);
            far[i] = i == 0 ? 0 : far[i - 1] + Math.hypot (px[i] - px[i - 1], py[i] - py[i - 1]);
        }
        double length = far[n - 1];
        bool level = line.kind == "ref";
        double need = level ? 30 : width_of (line.text);
        if (length < need) return;
        // from the middle out, so a street's name is at its middle when it has one
        double[] taken = {};
        int steps = (int) ((length - need) / 2 / STEP);
        for (int i = 0; i <= 2 * steps; i++) {
            double at = length / 2 + (i % 2 == 0 ? 1 : -1) * ((i + 1) / 2) * STEP;
            bool close = false;
            foreach (var t in taken) if (Math.fabs (t - at) < APART) close = true;
            if (close) continue;
            double ax, ay, bx, by, mx, my;
            point_at (px, py, far, at - need / 2, out ax, out ay);
            point_at (px, py, far, at + need / 2, out bx, out by);
            if (level) point_at (px, py, far, at, out mx, out my);
            else {
                double off;
                if (!straight (px, py, far, at - need / 2, at + need / 2, ax, ay, bx, by, line.kind == "water" ? 9 : 4.5, out off)) continue;
                double run = Math.hypot (bx - ax, by - ay);
                // to the middle of the bend
                mx = (ax + bx) / 2 - (by - ay) / run * off;
                my = (ay + by) / 2 + (bx - ax) / run * off;
            }
            taken += at;
            if (mx < left || my < top || mx >= left + Mercator.TILE_SIZE || my >= top + Mercator.TILE_SIZE) continue;
            var l = new LineName ();
            l.text = line.text; l.kind = line.kind; l.road = line.road; l.rank = line.rank;
            l.world_x = mx; l.world_y = my; l.room = need;
            l.angle = level ? 0 : (bx > ax || (bx == ax && by > ay) ? Math.atan2 (by - ay, bx - ax) : Math.atan2 (ay - by, ax - bx));
            found.add (l);
        }
    }

    private void point_at (double[] px, double[] py, double[] far, double at, out double x, out double y) {
        int lo = 0, hi = far.length - 1;
        while (hi - lo > 1) { int m = (lo + hi) / 2; if (far[m] <= at) lo = m; else hi = m; }
        double d = far[hi] - far[lo], f = d > 0 ? ((at - far[lo]) / d).clamp (0, 1) : 0;
        x = px[lo] + (px[hi] - px[lo]) * f;
        y = py[lo] + (py[hi] - py[lo]) * f;
    }

    /// Whether a line keeps near the straight one between two of its points; off: how far to its side it runs, halfway.
    private bool straight (double[] px, double[] py, double[] far, double from, double to, double ax, double ay, double bx, double by, double most, out double off) {
        off = 0;
        double run = Math.hypot (bx - ax, by - ay);
        if (run < (to - from) * 0.93) return false;
        double low = 0, high = 0;
        int lo = 0, hi = far.length - 1;
        while (hi - lo > 1) { int m = (lo + hi) / 2; if (far[m] <= from) lo = m; else hi = m; }
        for (int i = hi; i < far.length && far[i] < to; i++) {
            double d = ((bx - ax) * (py[i] - ay) - (by - ay) * (px[i] - ax)) / run;
            low = double.min (low, d); high = double.max (high, d);
            if (high - low > 2 * most) return false;
        }
        off = (low + high) / 2;
        return true;
    }
}

}

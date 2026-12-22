// SPDX-License-Identifier: GPL-3.0-or-later
// A map file's roads as a network, a tile at a time, for finding routes (routing.vala). Mapsforge's files are made for
// drawing, but at their most detailed zooms every road keeps all its points, and roads that meet share one. A road that
// leaves a tile is cut some 20 metres past the edge, in both tiles; here it's cut on the edge itself, so its two halves
// end at the same point and can be joined.
namespace Atlas {

public enum Travel {
    CAR, BICYCLE, FOOT;
    public string id () { return this == CAR ? "car" : this == BICYCLE ? "bicycle" : "foot"; }
    public string label () { return this == CAR ? "Car" : this == BICYCLE ? "Bicycle" : "On foot"; }
    /// As the end of a sentence.
    public string phrase () { return this == CAR ? "by car" : this == BICYCLE ? "by bicycle" : "on foot"; }
    /// The fastest anyone goes, in metres a second: what a route still to find can't beat.
    public double fastest () { return (this == CAR ? 104 : this == BICYCLE ? 20 : 25) / 3.6; }
}

/// A kind of road: how fast each way of travelling goes on it (km/h; 0: not at all), and how far it's avoided.
public class RoadKind : Object {
    public string tag;
    /// 0: a main road, still used far from both ends of a route; 1: fairly far; 2: only near them.
    public int depth;
    public double[] speed;
    public double[] avoid;
    public int index;
    public bool link;
    public RoadKind (string tag, int depth, double car, double bicycle, double foot, double bicycle_avoid = 1, double foot_avoid = 1) {
        this.tag = tag; this.depth = depth; link = tag.has_suffix ("_link");
        speed = { car, bicycle, foot };
        avoid = { 1, bicycle_avoid, foot_avoid };
    }
}

namespace RoadKinds {
    private GenericArray<RoadKind>? all_;
    private Mutex all_lock;

    public unowned GenericArray<RoadKind> all () {
        all_lock.lock ();
        if (all_ == null) {
            var l = new GenericArray<RoadKind> ();
            l.add (new RoadKind ("motorway", 0, 104, 0, 0));
            l.add (new RoadKind ("motorway_link", 0, 55, 0, 0));
            l.add (new RoadKind ("trunk", 0, 90, 17, 4.8, 3, 2.5));
            l.add (new RoadKind ("trunk_link", 0, 50, 17, 4.8, 3, 2.5));
            l.add (new RoadKind ("primary", 0, 72, 17, 4.8, 1.8, 1.5));
            l.add (new RoadKind ("primary_link", 0, 45, 17, 4.8, 1.8, 1.5));
            l.add (new RoadKind ("secondary", 0, 65, 17, 4.8, 1.4, 1.25));
            l.add (new RoadKind ("secondary_link", 0, 40, 17, 4.8, 1.4, 1.25));
            l.add (new RoadKind ("tertiary", 1, 55, 17, 4.8, 1.15, 1.1));
            l.add (new RoadKind ("tertiary_link", 1, 35, 17, 4.8, 1.15, 1.1));
            l.add (new RoadKind ("unclassified", 2, 45, 17, 4.8));
            l.add (new RoadKind ("residential", 2, 32, 17, 4.8));
            l.add (new RoadKind ("road", 2, 30, 16, 4.8));
            l.add (new RoadKind ("living_street", 2, 12, 14, 4.8));
            l.add (new RoadKind ("service", 2, 16, 14, 4.8, 1.1, 1.05));
            l.add (new RoadKind ("track", 2, 9, 11, 4.6, 1.3));
            l.add (new RoadKind ("cycleway", 2, 0, 18, 4.8));
            l.add (new RoadKind ("path", 2, 0, 10, 4.4, 1.4));
            l.add (new RoadKind ("bridleway", 2, 0, 9, 4.4, 1.6));
            l.add (new RoadKind ("footway", 2, 0, 8, 4.8, 1.6));
            l.add (new RoadKind ("pedestrian", 2, 0, 8, 4.8, 1.3));
            l.add (new RoadKind ("steps", 2, 0, 1.5, 2.4, 2, 1.1));
            l.add (new RoadKind ("ferry", 0, 18, 18, 18));
            for (int i = 0; i < l.length; i++) l[i].index = i;
            all_ = (owned) l;
        }
        all_lock.unlock ();
        return all_;
    }

    public RoadKind? of (Way w) {
        var tag = w.tag ("route") == "ferry" ? "ferry" : w.tag ("highway");
        if (tag == null) return null;
        unowned var l = all ();
        for (int i = 0; i < l.length; i++) if (l[i].tag == tag) return l[i];
        return null;
    }
}

/// A stretch of road between two junctions (or a junction and the tile's edge).
public class Road : Object {
    public int a;
    public int b;
    public RoadKind kind;
    public string? name;
    public string? reference;
    /// lat, lon, lat, lon… from a to b.
    public double[] pts;
    public double metres;
    /// Which ways a car or bicycle may go along it.
    public bool ahead = true;
    public bool back = true;
    public bool no_cars;
    /// How much a private road, or one for its own addresses only, is avoided.
    public double avoid = 1;

    /// Seconds along all of it, as time and as cost (time, and more where it's best avoided); less than 0: not this way.
    public double cost (Travel by, bool from_a) {
        double speed = kind.speed[by];
        if (speed <= 0 || (by == Travel.CAR && no_cars)) return -1;
        if (by != Travel.FOOT && !(from_a ? ahead : back)) return -1;
        return seconds (by) * kind.avoid[by] * avoid;
    }

    public double seconds (Travel by) {
        double s = metres / (kind.speed[by] / 3.6);
        // slowing for a junction; not on a motorway or a boat
        if (by == Travel.CAR && kind.speed[0] < 100 && kind.tag != "ferry") s += double.min (2.5, metres / 12);
        return s;
    }

    public bool open_to (Travel by) { return cost (by, true) >= 0 || cost (by, false) >= 0; }
}

/// One tile's roads.
public class RoadTile : Object {
    /// Points on an edge closer than this are the same (degrees: a third of a metre).
    private const double NEAR = 3e-6;
    /// How far apart a road's two halves may meet an edge: each tile rounds its points, which shifts a road that
    /// crosses at a slant along the edge (degrees: some three metres).
    private const double SLANT = 3e-5;

    public int x;
    public int y;
    public double[] lat = {};
    public double[] lon = {};
    public GenericArray<Road> roads = new GenericArray<Road> ();
    /// The roads at each junction: those of junction i are at[first[i]] to at[first[i + 1] - 1].
    public int[] first = {};
    public int[] at = {};
    /// The junctions on each edge (north, east, south, west).
    private GenericArray<int>[] edges = { new GenericArray<int> (), new GenericArray<int> (), new GenericArray<int> (), new GenericArray<int> () };

    // the search's own notes on each junction (routing.vala)
    public double[] cost;
    public bool[] done;
    public int[] from_tile;
    public int[] from_junction;
    public int[] from_road;

    // as lat and lon, while they're being found
    private double[] las = {};
    private double[] los = {};
    private double north;
    private double south;
    private double west;
    private double east;

    /// A point of the network, by its place in the tile in whole micro-degrees.
    private class Points {
        private int64[] keys;
        public int[] value;
        private int used;
        public Points (int size) { int n = 64; while (n < size * 2) n *= 2; make (n); }
        private void make (int n) { keys = new int64[n]; value = new int[n]; for (int i = 0; i < n; i++) keys[i] = -1; }
        public int slot (int64 key) {
            if (used * 2 > keys.length) {
                var k = (owned) keys; var v = (owned) value;
                make (k.length * 2);
                used = 0;
                for (int i = 0; i < k.length; i++) if (k[i] != -1) value[slot (k[i])] = v[i];
            }
            uint64 h = (uint64) key * 0x9E3779B97F4A7C15;
            int m = keys.length - 1, i = (int) (h >> 40) & m;
            while (keys[i] != -1 && keys[i] != key) i = (i + 1) & m;
            if (keys[i] == -1) { keys[i] = key; used++; }
            return i;
        }
    }

    private int64 key (double la, double lo) {
        return ((int64) Math.round ((la - south) * 1e6) + 1000) * 100000000 + (int64) Math.round ((lo - west) * 1e6) + 1000;
    }

    /// depth: the kinds of road wanted, as RoadKind's (2: all).
    public RoadTile (ZoomInterval iv, int x, int y, TileData data, int depth) {
        this.x = x; this.y = y;
        north = Mercator.tile_y_to_lat (y, iv.base_zoom); south = Mercator.tile_y_to_lat (y + 1, iv.base_zoom);
        west = Mercator.tile_x_to_lon (x, iv.base_zoom); east = Mercator.tile_x_to_lon (x + 1, iv.base_zoom);
        var pieces = new GenericArray<Road> ();
        int points = 0;
        for (int i = 0; i < data.ways.length; i++) {
            var w = data.ways[i];
            var kind = RoadKinds.of (w);
            if (kind == null || kind.depth > depth) continue;
            for (int k = 0; k < w.rings.length; k++) {
                int before = pieces.length;
                cut (w.rings[k], pieces);
                bool ring = roundabout (w.rings[k], kind);
                for (int p = before; p < pieces.length; p++) { describe (pieces[p], w, kind, ring); points += pieces[p].pts.length / 2; }
            }
        }
        // a junction is an end, or a point two roads (or one road twice) pass through
        var seen = new Points (points);
        for (int i = 0; i < pieces.length; i++) {
            unowned double[] p = pieces[i].pts;
            for (int j = 0; j < p.length; j += 2) {
                int s = seen.slot (key (p[j], p[j + 1]));
                seen.value[s] += j == 0 || j == p.length - 2 ? 2 : 1;
            }
        }
        var junctions = new Points (pieces.length * 2);
        for (int i = 0; i < pieces.length; i++) {
            unowned double[] p = pieces[i].pts;
            int from = 0;
            for (int j = 2; j < p.length; j += 2) {
                if (j < p.length - 2 && seen.value[seen.slot (key (p[j], p[j + 1]))] < 2) continue;
                add (pieces[i], p[from:j + 2], junctions);
                from = j;
            }
        }
        // the roads at each junction
        lat = las; lon = los;
        las = {}; los = {};
        int n = lat.length;
        first = new int[n + 1];
        for (int i = 0; i < roads.length; i++) { first[roads[i].a + 1]++; if (roads[i].b != roads[i].a) first[roads[i].b + 1]++; }
        for (int i = 0; i < n; i++) first[i + 1] += first[i];
        at = new int[first[n]];
        var fill = new int[n];
        for (int i = 0; i < roads.length; i++) {
            int a = roads[i].a, b = roads[i].b;
            at[first[a] + fill[a]++] = i;
            if (b != a) at[first[b] + fill[b]++] = i;
        }
        for (int i = 0; i < n; i++) {
            if (north - lat[i] < NEAR) edges[0].add (i);
            if (east - lon[i] < NEAR) edges[1].add (i);
            if (lat[i] - south < NEAR) edges[2].add (i);
            if (lon[i] - west < NEAR) edges[3].add (i);
        }
        cost = new double[n]; done = new bool[n];
        from_tile = new int[n]; from_junction = new int[n]; from_road = new int[n];
        for (int i = 0; i < n; i++) cost[i] = double.MAX;
    }

    private int junction (Points junctions, double la, double lo) {
        int s = junctions.slot (key (la, lo));
        if (junctions.value[s] == 0) { las += la; los += lo; junctions.value[s] = las.length; }
        return junctions.value[s] - 1;
    }

    private void add (Road like, double[] pts, Points junctions) {
        double metres = 0;
        for (int i = 2; i < pts.length; i += 2) metres += Mercator.metres (pts[i - 2], pts[i - 1], pts[i], pts[i + 1]);
        int a = junction (junctions, pts[0], pts[1]), b = junction (junctions, pts[pts.length - 2], pts[pts.length - 1]);
        if (a == b && metres < 1) return;
        var r = new Road ();
        r.a = a; r.b = b; r.pts = pts; r.metres = metres;
        r.kind = like.kind; r.name = like.name; r.reference = like.reference;
        r.ahead = like.ahead; r.back = like.back; r.no_cars = like.no_cars; r.avoid = like.avoid;
        roads.add (r);
    }

    private static void describe (Road r, Way w, RoadKind kind, bool ring) {
        r.kind = kind;
        r.name = Useful.clean (w.name);
        r.reference = Useful.clean (w.reference);
        var one = w.tag ("oneway");
        if (one == "yes" || ring || (one == null && kind.tag == "motorway")) r.back = false;
        else if (one == "-1") r.ahead = false;
        r.no_cars = w.tag ("motor_vehicle") == "no";
        var access = w.tag ("access");
        if (access == "private") r.avoid = 12; else if (access == "destination") r.avoid = 3;
    }

    /// A small round ring for cars is a roundabout, whose one direction the map file doesn't say: the way it's drawn.
    private static bool roundabout (Ring r, RoadKind kind) {
        int n = r.count;
        if (n < 6 || kind.speed[0] == 0 || kind.tag == "service" || kind.tag == "track") return false;
        if (Math.fabs (r.lat (0) - r.lat (n - 1)) > 1e-6 || Math.fabs (r.lon (0) - r.lon (n - 1)) > 1e-6) return false;
        double around = 0, twice = 0, k = 111195, kx = k * Math.cos (r.lat (0) * Math.PI / 180);
        for (int i = 1; i < n; i++) {
            double x0 = (r.lon (i - 1) - r.lon (0)) * kx, y0 = (r.lat (i - 1) - r.lat (0)) * k, x1 = (r.lon (i) - r.lon (0)) * kx, y1 = (r.lat (i) - r.lat (0)) * k;
            around += Math.hypot (x1 - x0, y1 - y0);
            twice += x0 * y1 - x1 * y0;
        }
        return around < 450 && 2 * Math.PI * Math.fabs (twice) / (around * around) > 0.8;
    }

    /// The parts of a line inside the tile, cut on its edges.
    private void cut (Ring r, GenericArray<Road> pieces) {
        double[] now = {};
        for (int i = 1; i < r.count; i++) {
            double la0 = r.lat (i - 1), lo0 = r.lon (i - 1), la1 = r.lat (i), lo1 = r.lon (i);
            double t0 = 0, t1 = 1;
            bool some = clip (la0 - la1, la0 - south, ref t0, ref t1) && clip (la1 - la0, north - la0, ref t0, ref t1)
                && clip (lo0 - lo1, lo0 - west, ref t0, ref t1) && clip (lo1 - lo0, east - lo0, ref t0, ref t1);
            if (!some) { keep (now, pieces); now = {}; continue; }
            if (now.length == 0 || t0 > 0) {
                keep (now, pieces);
                now = {};
                now += la0 + (la1 - la0) * t0; now += lo0 + (lo1 - lo0) * t0;
            }
            now += la0 + (la1 - la0) * t1; now += lo0 + (lo1 - lo0) * t1;
            if (t1 < 1) { keep (now, pieces); now = {}; }
        }
        keep (now, pieces);
    }

    private static void keep (double[] pts, GenericArray<Road> pieces) {
        if (pts.length < 4) return;
        var r = new Road ();
        r.pts = pts;
        pieces.add (r);
    }

    /// Liang and Barsky's clipping, against one edge.
    private static bool clip (double p, double q, ref double t0, ref double t1) {
        if (p == 0) return q >= 0;
        double t = q / p;
        if (p < 0) { if (t > t1) return false; if (t > t0) t0 = t; }
        else { if (t < t0) return false; if (t < t1) t1 = t; }
        return t0 <= t1;
    }

    /// Which edges a junction is on: north 1, east 2, south 4, west 8.
    public int edges_of (int i) {
        return (north - lat[i] < NEAR ? 1 : 0) | (east - lon[i] < NEAR ? 2 : 0) | (lat[i] - south < NEAR ? 4 : 0) | (lon[i] - west < NEAR ? 8 : 0);
    }

    /// The junction on an edge (0 to 3) where another tile's roads arrive at a point: the nearest with a road of a kind
    /// that arrives; -1 for none.
    public int arrival (int edge, double la, double lo, RoadTile other, int from) {
        int best = -1;
        double nearest = SLANT;
        for (int i = 0; i < edges[edge].length; i++) {
            int j = edges[edge][i];
            double d = double.max (Math.fabs (lat[j] - la), Math.fabs (lon[j] - lo));
            if (d < nearest && same_kind (j, other, from)) { nearest = d; best = j; }
        }
        return best;
    }

    private bool same_kind (int j, RoadTile other, int k) {
        for (int i = first[j]; i < first[j + 1]; i++)
            for (int m = other.first[k]; m < other.first[k + 1]; m++)
                if (roads[at[i]].kind == other.roads[other.at[m]].kind) return true;
        return false;
    }
}

}

// SPDX-License-Identifier: GPL-3.0-or-later
// The quickest way from one place to another by car, by bicycle or on foot, worked out on this computer from the open
// map file: A* over its roads (roads.vala), reading each tile as the search first comes to it. Near both ends every
// road counts; further off only the larger ones, so a long way doesn't mean reading every street between.
namespace Atlas {

/// NO_START, NO_END: no road that way of travelling may use near the start, or near the end; NO_WAY: none joins them.
public errordomain RouteError { NO_START, NO_END, NO_WAY }

/// One instruction: what to do, where, and how far to the next.
public class RouteStep : Object {
    /// START, ON (with its turn), FERRY or END.
    public enum Kind { START, ON, FERRY, END }
    public Kind kind = Kind.ON;
    /// How far to turn there, in degrees: right more than 0.
    public double turn;
    public string text;
    public double lat;
    public double lon;
    public double metres;
}

public class Route : Object {
    public Travel by;
    public double metres;
    public double seconds;
    /// lat, lon, lat, lon…
    public double[] pts;
    public GenericArray<RouteStep> steps = new GenericArray<RouteStep> ();
    /// It goes over water on a ferry.
    public bool ferry;
    /// It uses a road marked private.
    public bool private_road;

    public string time_text { owned get { return time_of (seconds); } }

    public static string time_of (double seconds) {
        int min = int.max (1, (int) Math.round (seconds / 60));
        if (min < 60) return "%d min".printf (min);
        return min % 60 == 0 ? "%d h".printf (min / 60) : "%d h %d min".printf (min / 60, min % 60);
    }
}

public class Router : Object {
    /// The tiles one search may read before it gives up.
    private const int MOST_TILES = 60000;

    /// How far from a road a route may start or end, in metres.
    private const double FARTHEST = 5000;

    /// A place on a road near where the route starts or ends.
    private class Foot : Object {
        public int tile;
        public int road;
        public int segment;            // the point before it
        public double lat;
        public double lon;
        public double along;           // metres from the road's start
        public double off;             // metres from the place asked for
        public double extra;           // the seconds that takes
    }

    /// A stretch of the route: a road, all of it or a part.
    private class Leg : Object {
        public Road road;
        public double[] pts;
        public double metres;
    }

    private MapFile map;
    private ZoomInterval iv;
    private Travel by;
    private double lat0;
    private double lon0;
    private double lat1;
    private double lon1;
    private double apart;
    private double widen;
    private bool[] wanted;
    private GenericArray<RoadTile> tiles = new GenericArray<RoadTile> ();
    private HashTable<int64?, int> by_place = new HashTable<int64?, int> (int64_hash, int64_equal);
    private Cancellable? cancel;
    public int tiles_read { get { return tiles.length; } }

    // the search's queue: a binary heap by the least a route through each junction can cost
    private double[] heap_least = new double[1024];
    private int[] heap_tile = new int[1024];
    private int[] heap_junction = new int[1024];
    private int heap_size;

    private Router (MapFile map, Travel by, double lat0, double lon0, double lat1, double lon1, double widen, Cancellable? cancel) {
        this.map = map; this.by = by; this.cancel = cancel; this.widen = widen;
        this.lat0 = lat0; this.lon0 = lon0; this.lat1 = lat1; this.lon1 = lon1;
        iv = map.interval_for (21);
        apart = Mercator.metres (lat0, lon0, lat1, lon1);
        wanted = new bool[map.way_tags.length];
        for (int i = 0; i < wanted.length; i++) wanted[i] = map.way_tags[i].has_prefix ("highway=") || map.way_tags[i] == "route=ferry";
    }

    /// Finds a route; takes from a moment to some seconds, so call it on a thread.
    public static Route find (MapFile map, Travel by, double lat0, double lon0, double lat1, double lon1, Cancellable? cancel = null) throws Error {
        try { return new Router (map, by, lat0, lon0, lat1, lon1, 1, cancel).search (); }
        catch (RouteError e) {
            if (!(e is RouteError.NO_WAY)) throw e;
            // where the larger roads don't join up, more of the small ones might
            return new Router (map, by, lat0, lon0, lat1, lon1, 5, cancel).search ();
        }
    }

    // ───────── tiles ─────────

    /// The kinds of road that count in a tile, by how far it is from both ends; -1: too far out of the way.
    private int depth_at (double lat, double lon) {
        double a = Mercator.metres (lat0, lon0, lat, lon), b = Mercator.metres (lat, lon, lat1, lon1);
        if (a + b > apart * 1.5 + 60000) return -1;
        double near = double.min (a, b) / widen;
        double all = by == Travel.CAR ? 7000 : by == Travel.BICYCLE ? 12000 : 15000;
        return near < all ? 2 : near < all * 5 ? 1 : 0;
    }

    /// The tile at a place, read the first time; -1 when it's off the map or too far out of the way.
    private int tile_at (int x, int y, int least = 0) throws Error {
        if (x < iv.left || x > iv.right || y < iv.top || y > iv.bottom) return -1;
        int64 key = (int64) y << 32 | x;
        int found;
        if (by_place.lookup_extended (key, null, out found)) return found;
        if (cancel != null) cancel.set_error_if_cancelled ();
        int depth = int.max (least, depth_at (Mercator.tile_y_to_lat (2 * (int64) y + 1, iv.base_zoom + 1), Mercator.tile_x_to_lon (2 * (int64) x + 1, iv.base_zoom + 1)));
        int index = -1;
        if (depth >= 0 && tiles.length < MOST_TILES) {
            TileData d;
            // the larger roads all come first in a tile, with what it shows at its lowest zoom
            try { d = map.read_base (iv, x, y, depth == 2 ? iv.max : iv.min, true, wanted); }
            catch (MapError e) { d = new TileData (); }
            index = tiles.length;
            tiles.add (new RoadTile (iv, x, y, d, depth));
        }
        by_place.insert (key, index);
        return index;
    }

    // ───────── the ends ─────────

    /// The roads nearest a place, the nearest first. Several, because the very nearest may be cut off from the rest.
    private GenericArray<Foot> feet (double lat, double lon) throws Error {
        var list = new GenericArray<Foot> ();
        int cx = Mercator.lon_to_tile_x (lon, iv.base_zoom), cy = Mercator.lat_to_tile_y (lat, iv.base_zoom);
        for (int reach = 1; reach <= 4 && list.length == 0; reach += 3)
            for (int y = cy - reach; y <= cy + reach; y++)
                for (int x = cx - reach; x <= cx + reach; x++) {
                    int t = tile_at (x, y, 2);
                    if (t < 0) continue;
                    for (int i = 0; i < tiles[t].roads.length; i++) {
                        var road = tiles[t].roads[i];
                        if (!road.open_to (by) || road.kind.tag == "ferry" || road.kind.tag.has_prefix ("motorway")) continue;
                        var f = nearest_on (road, lat, lon);
                        if (f.off > FARTHEST) continue;
                        f.tile = t; f.road = i;
                        // from the door to the road, on foot; and a private road is a poorer place to start
                        f.extra = f.off / 1.2 + (road.avoid > 1 ? 30 : 0);
                        list.add (f);
                    }
                }
        if (list.length == 0) return list;
        list.sort ((a, b) => a.extra < b.extra ? -1 : a.extra > b.extra ? 1 : 0);
        double most = list[0].extra + 240;
        int n = 1;
        while (n < list.length && n < 24 && list[n].extra <= most) n++;
        if (n < list.length) list.remove_range (n, list.length - n);
        return list;
    }

    private static Foot nearest_on (Road road, double lat, double lon) {
        var f = new Foot ();
        f.off = double.MAX;
        double k = Math.cos (lat * Math.PI / 180), along = 0;
        for (int i = 0; i + 3 < road.pts.length; i += 2) {
            double la0 = road.pts[i], lo0 = road.pts[i + 1], la1 = road.pts[i + 2], lo1 = road.pts[i + 3];
            double dx = (lo1 - lo0) * k, dy = la1 - la0, d2 = dx * dx + dy * dy;
            double t = d2 > 0 ? (((lon - lo0) * k * dx + (lat - la0) * dy) / d2).clamp (0, 1) : 0;
            double la = la0 + (la1 - la0) * t, lo = lo0 + (lo1 - lo0) * t;
            double run = Mercator.metres (la0, lo0, la1, lo1), off = Mercator.metres (lat, lon, la, lo);
            if (off < f.off) { f.off = off; f.lat = la; f.lon = lo; f.segment = i / 2; f.along = along + run * t; }
            along += run;
        }
        return f;
    }

    // ───────── the search ─────────

    private void push (double least, int tile, int junction) {
        if (heap_size == heap_least.length) { int n = heap_size * 2; heap_least.resize (n); heap_tile.resize (n); heap_junction.resize (n); }
        int i = heap_size++;
        while (i > 0) {
            int up = (i - 1) / 2;
            if (heap_least[up] <= least) break;
            heap_least[i] = heap_least[up]; heap_tile[i] = heap_tile[up]; heap_junction[i] = heap_junction[up];
            i = up;
        }
        heap_least[i] = least; heap_tile[i] = tile; heap_junction[i] = junction;
    }

    private void pop () {
        heap_size--;
        double least = heap_least[heap_size];
        int tile = heap_tile[heap_size], junction = heap_junction[heap_size], i = 0;
        while (true) {
            int c = 2 * i + 1;
            if (c >= heap_size) break;
            if (c + 1 < heap_size && heap_least[c + 1] < heap_least[c]) c++;
            if (heap_least[c] >= least) break;
            heap_least[i] = heap_least[c]; heap_tile[i] = heap_tile[c]; heap_junction[i] = heap_junction[c];
            i = c;
        }
        heap_least[i] = least; heap_tile[i] = tile; heap_junction[i] = junction;
    }

    private void reach (int tile, int junction, double cost, int from_tile, int from_junction, int from_road) {
        var t = tiles[tile];
        if (cost >= t.cost[junction]) return;
        t.cost[junction] = cost;
        t.from_tile[junction] = from_tile; t.from_junction[junction] = from_junction; t.from_road[junction] = from_road;
        push (cost + Mercator.metres (t.lat[junction], t.lon[junction], lat1, lon1) / by.fastest (), tile, junction);
    }

    private Route search () throws Error {
        var starts = feet (lat0, lon0);
        if (starts.length == 0) throw new RouteError.NO_START ("no road near the start");
        var ends = feet (lat1, lon1);
        if (ends.length == 0) throw new RouteError.NO_END ("no road near the end");
        double best = double.MAX;
        int best_tile = -1, best_junction = -1, best_start = -1;
        Foot? best_end = null;

        for (int i = 0; i < starts.length; i++) {
            var s = starts[i];
            var road = tiles[s.tile].roads[s.road];
            double ahead = road.cost (by, true), back = road.cost (by, false), part = s.along / road.metres;
            if (ahead >= 0) reach (s.tile, road.b, s.extra + ahead * (1 - part), -1, i, s.road);
            if (back >= 0) reach (s.tile, road.a, s.extra + back * part, -1, i, s.road);
            // both ends on one road
            for (int j = 0; j < ends.length; j++) {
                var e = ends[j];
                if (e.tile != s.tile || e.road != s.road) continue;
                double way = e.along >= s.along ? ahead : back;
                double c = s.extra + e.extra + way * Math.fabs (e.along - s.along) / road.metres;
                if (way >= 0 && c < best) { best = c; best_start = i; best_end = e; }
            }
        }
        int settled = 0;
        while (heap_size > 0 && heap_least[0] < best) {
            int ti = heap_tile[0], j = heap_junction[0];
            pop ();
            var t = tiles[ti];
            if (t.done[j]) continue;
            t.done[j] = true;
            if ((++settled & 1023) == 0 && cancel != null) cancel.set_error_if_cancelled ();
            double cost = t.cost[j];
            for (int i = t.first[j]; i < t.first[j + 1]; i++) {
                int ri = t.at[i];
                var road = t.roads[ri];
                bool from_a = road.a == j;
                double c = road.cost (by, from_a);
                if (c >= 0) reach (ti, from_a ? road.b : road.a, cost + c, ti, j, ri);
                for (int k = 0; k < ends.length; k++) {
                    var e = ends[k];
                    if (e.tile != ti || e.road != ri || c < 0) continue;
                    double part = e.along / road.metres, whole = cost + e.extra + c * (from_a ? part : 1 - part);
                    if (whole < best) { best = whole; best_tile = ti; best_junction = j; best_end = e; best_start = -1; }
                }
            }
            int on = t.edges_of (j);
            for (int edge = 0; edge < 4 && on != 0; edge++) {
                if ((on & 1 << edge) == 0) continue;
                int other = tile_at (t.x + (edge == 1 ? 1 : edge == 3 ? -1 : 0), t.y + (edge == 2 ? 1 : edge == 0 ? -1 : 0));
                if (other < 0) continue;
                int there = tiles[other].arrival ((edge + 2) % 4, t.lat[j], t.lon[j], t, j);
                if (there >= 0) reach (other, there, cost, ti, j, -1);
            }
        }
        if (best_end == null) throw new RouteError.NO_WAY ("no way between them");
        return describe (legs (starts, best_start, best_tile, best_junction, best_end));
    }

    // ───────── the route found ─────────

    private Leg whole (Road road, bool from_a) {
        var l = new Leg ();
        l.road = road; l.metres = road.metres;
        l.pts = from_a ? road.pts : backwards (road.pts);
        return l;
    }

    private static double[] backwards (double[] pts) {
        var r = new double[pts.length];
        for (int i = 0; i < pts.length; i += 2) { r[pts.length - 2 - i] = pts[i]; r[pts.length - 1 - i] = pts[i + 1]; }
        return r;
    }

    /// Part of a road, between its start, its end or a place on it (null).
    private Leg part (Road road, Foot? from, Foot? to, bool ahead) {
        var a = ahead ? from : to;
        var b = ahead ? to : from;
        double[] pts = {};
        int i0 = 0, i1 = road.pts.length / 2 - 1;
        if (a != null) { pts += a.lat; pts += a.lon; i0 = a.segment + 1; }
        if (b != null) i1 = b.segment;
        for (int i = i0; i <= i1; i++) { pts += road.pts[2 * i]; pts += road.pts[2 * i + 1]; }
        if (b != null) { pts += b.lat; pts += b.lon; }
        var l = new Leg ();
        l.road = road;
        l.metres = (b != null ? b.along : road.metres) - (a != null ? a.along : 0);
        l.pts = ahead ? pts : backwards (pts);
        return l;
    }

    private GenericArray<Leg> legs (GenericArray<Foot> starts, int start, int tile, int junction, Foot end) {
        var list = new GenericArray<Leg> ();
        var last = tiles[end.tile].roads[end.road];
        if (start >= 0) { list.add (part (last, starts[start], end, end.along >= starts[start].along)); return list; }
        var behind = new GenericArray<Leg> ();
        // which end of the last road it came by; a road that starts and ends at one junction: the nearer way round
        bool from_a = last.a == junction && (last.b != junction || last.cost (by, false) < 0 || (last.cost (by, true) >= 0 && end.along <= last.metres / 2));
        behind.add (part (last, null, end, from_a));
        int t = tile, j = junction;
        while (true) {
            var at = tiles[t];
            int road = at.from_road[j], from = at.from_junction[j], from_tile = at.from_tile[j];
            if (from_tile < 0) {
                var s = starts[from];
                var r = tiles[s.tile].roads[s.road];
                bool ahead = r.b == j && (r.a != j || r.cost (by, false) < 0 || s.along >= r.metres / 2);
                behind.add (part (r, s, null, ahead));
                break;
            }
            if (road >= 0) behind.add (whole (at.roads[road], at.roads[road].a == from));
            t = from_tile; j = from;
        }
        for (int i = behind.length - 1; i >= 0; i--) if (behind[i].pts.length >= 4) list.add (behind[i]);
        return list;
    }

    private Route describe (GenericArray<Leg> legs) {
        var route = new Route ();
        route.by = by;
        double[] pts = { lat0, lon0 };
        for (int i = 0; i < legs.length; i++) {
            var l = legs[i];
            route.metres += l.metres;
            if (l.road.metres > 0) route.seconds += l.road.seconds (by) * l.metres / l.road.metres;
            if (l.road.kind.tag == "ferry") route.ferry = true;
            if (l.road.avoid > 10) route.private_road = true;
            for (int k = 0; k < l.pts.length; k += 2) {
                if (l.pts[k] == pts[pts.length - 2] && l.pts[k + 1] == pts[pts.length - 1]) continue;
                pts += l.pts[k]; pts += l.pts[k + 1];
            }
        }
        pts += lat1; pts += lon1;
        route.pts = pts;
        Directions.write (route, stretches (legs), lat1, lon1);
        return route;
    }

    /// The legs along one road put together.
    private GenericArray<Directions.Stretch> stretches (GenericArray<Leg> legs) {
        var list = new GenericArray<Directions.Stretch> ();
        for (int i = 0; i < legs.length; i++) {
            var s = new Directions.Stretch (legs[i].road, legs[i].pts, legs[i].metres);
            if (list.length == 0 || !list[list.length - 1].carries_on (s)) list.add (s);
        }
        return list;
    }
}

/// A route in words.
namespace Directions {
    /// Part of a route along one road.
    public class Stretch : Object {
        public string? name;
        public string[] numbers = {};
        public string tag;
        public bool link;
        public double[] pts;
        public double metres;

        public Stretch (Road road, double[] pts, double metres) {
            this.pts = pts; this.metres = metres;
            name = road.name; tag = road.kind.tag; link = road.kind.link;
            if (road.reference == null) return;
            string[] list = {};
            foreach (unowned string n in road.reference.split (";")) if (n.strip ().length > 0) list += n.strip ();
            numbers = list;
        }

        public bool named { get { return name != null || numbers.length > 0; } }

        /// Whether the next stretch is the same road going on: then it's joined to this one. A road that shares only its
        /// name or one of its numbers with the last (I 80, then I 80 with US 6) is the same road, called by what's shared.
        public bool carries_on (Stretch next) {
            string[] shared = {};
            foreach (unowned string n in numbers) if (n in next.numbers) shared += n;
            bool same = name != null && name == next.name || shared.length > 0
                || (!named && !next.named && describe () == next.describe ());
            if (!same || Math.fabs (turn (pts, next.pts)) >= 60) return false;
            if (named) {
                if (name != next.name) name = null;
                numbers = shared;
            }
            metres += next.metres;
            double[] all = pts;
            for (int i = 2; i < next.pts.length; i++) all += next.pts[i];
            pts = all;
            return true;
        }

        /// What it's called: its name with its number, or what kind of road it is.
        public string describe () {
            var number = string.joinv (", ", numbers);
            if (name != null) return numbers.length > 0 && !name.contains (number) ? "%s (%s)".printf (name, number) : name;
            if (numbers.length > 0) return number;
            switch (tag) {
            case "ferry": return "the ferry";
            case "steps": return "the steps";
            case "footway": case "path": case "pedestrian": case "bridleway": return "the path";
            case "cycleway": return "the cycle path";
            case "track": return "the track";
            case "service": return "the service road";
            default: return link ? "the slip road" : "the unnamed road";
            }
        }
    }

    /// The direction between two points, in degrees from north, clockwise.
    public double bearing (double lat0, double lon0, double lat1, double lon1) {
        double k = Math.cos ((lat0 + lat1) / 2 * Math.PI / 180);
        return Math.atan2 ((lon1 - lon0) * k, lat1 - lat0) * 180 / Math.PI;
    }

    /// The way a line leaves its start, or arrives at its end, over some 25 metres.
    private double heading (double[] pts, bool start) {
        int n = pts.length / 2, i = start ? 0 : n - 1, step = start ? 1 : -1, j = i;
        while (j + step >= 0 && j + step < n) {
            j += step;
            if (Mercator.metres (pts[2 * i], pts[2 * i + 1], pts[2 * j], pts[2 * j + 1]) >= 25) break;
        }
        return start ? bearing (pts[2 * i], pts[2 * i + 1], pts[2 * j], pts[2 * j + 1]) : bearing (pts[2 * j], pts[2 * j + 1], pts[2 * i], pts[2 * i + 1]);
    }

    /// How far one line turns into the next: degrees, right more than 0.
    public double turn (double[] before, double[] after) {
        double d = heading (after, true) - heading (before, false);
        while (d > 180) d -= 360;
        while (d <= -180) d += 360;
        return d;
    }

    private string compass (double degrees) {
        const string[] NAMES = { "north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west" };
        return NAMES[(int) Math.round ((degrees + 360) / 45) % 8];
    }

    public string turn_text (double t) {
        double a = Math.fabs (t);
        var side = t < 0 ? "left" : "right";
        if (a < 22) return "Carry on along";
        if (a < 50) return "Bear %s onto".printf (side);
        if (a < 130) return "Turn %s onto".printf (side);
        if (a < 168) return "Turn sharply %s onto".printf (side);
        return "Turn back along";
    }

    public void write (Route route, GenericArray<Stretch> all, double lat, double lon) {
        // a few steps along something unnamed between two roads (across a wide junction) aren't worth a line of its own
        var list = new GenericArray<Stretch> ();
        double spare = 0;
        for (int i = 0; i < all.length; i++) {
            var s = all[i];
            bool small = s.metres < 60 && !s.named && s.tag != "ferry" && all.length > 1;
            if (small && i < all.length - 1 && list.length > 0) { list[list.length - 1].metres += s.metres; continue; }
            if (small && list.length == 0) { spare += s.metres; continue; }
            s.metres += spare;
            spare = 0;
            if (list.length == 0 || !list[list.length - 1].carries_on (s)) list.add (s);
        }
        for (int i = 0; i < list.length; i++) {
            var s = list[i];
            var step = new RouteStep ();
            step.lat = s.pts[0]; step.lon = s.pts[1]; step.metres = s.metres;
            step.kind = s.tag == "ferry" ? RouteStep.Kind.FERRY : i == 0 ? RouteStep.Kind.START : RouteStep.Kind.ON;
            if (i > 0) step.turn = turn (list[i - 1].pts, s.pts);
            if (s.tag == "ferry") step.text = s.named ? "Take the ferry: " + s.describe () : "Take the ferry";
            else if (i == 0) step.text = "Head %s along %s".printf (compass (heading (s.pts, true)), s.describe ());
            else if (s.tag == "steps" && !s.named) step.text = "Take the steps";
            else if (s.link && !s.named) {
                step.text = Math.fabs (step.turn) < 8 ? "Take the slip road" : "Take the slip road on the %s".printf (step.turn < 0 ? "left" : "right");
            }
            else step.text = "%s %s".printf (turn_text (step.turn), s.describe ());
            route.steps.add (step);
        }
        var end = new RouteStep ();
        end.lat = lat; end.lon = lon;
        end.kind = RouteStep.Kind.END;
        end.text = "Arrive";
        route.steps.add (end);
    }
}

}

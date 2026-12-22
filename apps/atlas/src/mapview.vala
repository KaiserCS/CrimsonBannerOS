// SPDX-License-Identifier: GPL-3.0-or-later
// The map: tiles drawn from the open map file on worker threads (renderer.vala), kept while they're near, with place
// names over them, placed so none overlap. Drag to move, the wheel or + − to zoom, the arrow keys to pan, a double
// click to look closer.
namespace Atlas {

public class MapView : Gtk.DrawingArea {
    public const int MIN_ZOOM = 2;
    public const int MAX_ZOOM = 19;

    private class Tile : Object {
        public TileImage image;
        public int64 used;
    }

    private class Job : Object {
        public MapFile map;
        public Palette palette;
        public int z;
        public int x;
        public int y;
        public int generation;
        public double scale;
        public bool shown;          // its roads and borders are on the map already
    }

    public MapFile? map { get; private set; }
    public Palette palette { get; private set; default = Palette.night; }
    public int zoom { get; private set; default = 12; }
    /// Draws tiles as they're needed, in the drawing itself (screenshots).
    public bool synchronous { get; set; }

    public signal void view_changed ();
    /// A right click: what may be done at that place.
    public signal void place_asked (double x, double y, double lat, double lon);

    /// What's hidden: "names" (streets, rivers and road numbers), or a group of useful places (useful.vala).
    private GenericSet<string> hidden = new GenericSet<string> (str_hash, str_equal);
    public bool shows (string what) { return !hidden.contains (what); }
    public void set_shown (string what, bool on) {
        if (on) hidden.remove (what); else hidden.add (what);
        queue_draw ();
    }

    // the useful places drawn last, to say what's under the pointer
    private GenericArray<Mark> drawn_marks = new GenericArray<Mark> ();
    private double drawn_left;
    private double drawn_top;

    private double cx;            // the middle of the view, in pixels at the zoom
    private double cy;
    private HashTable<string, Tile> tiles = new HashTable<string, Tile> (str_hash, str_equal);
    private GenericSet<string> pending = new GenericSet<string> (str_hash, str_equal);
    private ThreadPool<Job> workers;
    // what the workers may read: the generation of tiles wanted, and the tiles near the view
    private int generation;
    private int want_zoom;
    private int want_x0;
    private int want_y0;
    private int want_x1;
    private int want_y1;
    private bool has_pin;
    private double pin_lat;
    private double pin_lon;
    private bool measuring_;
    private Measure measure = new Measure ();
    private double pointer_x = -1;       // where the pointer is, for the distance to it; less than 0: not over the map
    private double pointer_y;
    private bool by_keys;                // measured with the keyboard: from the middle, which a cross marks
    private Route? route;
    // the route in pixels at the zoom, without the points that wouldn't show
    private double[] route_line = {};
    private int route_zoom = -1;
    private bool has_step;
    private double step_lat;
    private double step_lon;
    private double drag_x;
    private double drag_y;
    private double wheel;
    private HashTable<string, Pango.Layout> texts = new HashTable<string, Pango.Layout> (str_hash, str_equal);

    /// What marks the route, the pin and what's measured: the person's accent.
    private Gdk.RGBA accent;

    construct {
        Crimson.Mode mode;
        string chosen;
        Crimson.Theme.from_settings (out mode, out chosen);
        if (!accent.parse (chosen)) accent.parse (Crimson.Theme.DEFAULT_ACCENT);
        focusable = true;
        hexpand = true;
        vexpand = true;
        set_cursor_from_name ("grab");
        set_draw_func (draw);
        try {
            workers = new ThreadPool<Job>.with_owned_data (work, int.max (1, (int) get_num_processors () - 1), false);
        } catch (ThreadError e) { synchronous = true; }

        var drag = new Gtk.GestureDrag ();
        drag.drag_begin.connect ((x, y) => { grab_focus (); by_keys = false; drag_x = 0; drag_y = 0; set_cursor_from_name ("grabbing"); });
        drag.drag_update.connect ((dx, dy) => { pan_by (drag_x - dx, drag_y - dy); drag_x = dx; drag_y = dy; });
        drag.drag_end.connect ((dx, dy) => {
            set_cursor_from_name (measuring ? "crosshair" : "grab");
            double x, y;
            // a click, not a drag: a point to measure to
            if (measuring && Math.hypot (dx, dy) < 4 && drag.get_start_point (out x, out y)) measure_to (x, y);
        });
        add_controller (drag);

        var click = new Gtk.GestureClick ();
        click.pressed.connect ((n, x, y) => { if (n == 2 && !measuring) zoom_by (1, x, y); });
        add_controller (click);

        var other = new Gtk.GestureClick ();
        other.button = Gdk.BUTTON_SECONDARY;
        other.pressed.connect ((n, x, y) => {
            if (map == null) return;
            place_asked (x, y, Mercator.y_to_lat (cy + y - get_height () / 2.0, zoom), Mercator.x_to_lon (cx + x - get_width () / 2.0, zoom));
        });
        add_controller (other);

        var scroll = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.VERTICAL);
        double mouse_x = -1, mouse_y = -1;
        var motion = new Gtk.EventControllerMotion ();
        motion.motion.connect ((x, y) => {
            mouse_x = x; mouse_y = y;
            if (pointer_x == x && pointer_y == y) return;
            pointer_x = x; pointer_y = y;
            if (measuring) { by_keys = false; queue_draw (); }
        });
        motion.leave.connect (() => { pointer_x = -1; if (measuring) queue_draw (); });
        add_controller (motion);
        scroll.scroll.connect ((dx, dy) => {
            wheel -= dy;
            int steps = (int) wheel;
            if (steps == 0 && dy != 0 && scroll.get_unit () == Gdk.ScrollUnit.WHEEL) { steps = dy < 0 ? 1 : -1; wheel = 0; }
            else wheel -= steps;
            if (steps != 0) zoom_by (steps.clamp (-2, 2), mouse_x, mouse_y);
            return true;
        });
        add_controller (scroll);

        has_tooltip = true;
        query_tooltip.connect ((x, y, keyboard, tip) => {
            for (int i = 0; i < drawn_marks.length && !keyboard; i++) {
                var m = drawn_marks[i];
                if (Math.hypot (m.world_x - drawn_left - x, m.world_y - drawn_top - y) > Symbols.RADIUS + 2) continue;
                tip.set_text (m.name == null || m.name == m.kind.text ? m.kind.text : "%s\n%s".printf (m.name, m.kind.text));
                return true;
            }
            return false;
        });

        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((val, code, state) => {
            double step = int.min (get_width (), get_height ()) / 4.0;
            if (measuring) {
                by_keys = true;
                queue_draw ();
                switch (val) {
                case Gdk.Key.Return: case Gdk.Key.KP_Enter: measure_to (get_width () / 2.0, get_height () / 2.0); return true;
                case Gdk.Key.BackSpace: undo_measure (); return true;
                case Gdk.Key.Escape: measuring = false; return true;
                default: break;
                }
                // small steps with Shift, to point closely
                if ((state & Gdk.ModifierType.SHIFT_MASK) != 0) step = 8;
            }
            switch (val) {
            case Gdk.Key.Left: pan_by (-step, 0); return true;
            case Gdk.Key.Right: pan_by (step, 0); return true;
            case Gdk.Key.Up: pan_by (0, -step); return true;
            case Gdk.Key.Down: pan_by (0, step); return true;
            case Gdk.Key.plus: case Gdk.Key.equal: case Gdk.Key.KP_Add: zoom_by (1); return true;
            case Gdk.Key.minus: case Gdk.Key.KP_Subtract: zoom_by (-1); return true;
            default: return false;
            }
        });
        add_controller (keys);
    }

    public void center (out double lat, out double lon) {
        lat = Mercator.y_to_lat (cy, zoom);
        lon = Mercator.x_to_lon (cx, zoom);
    }

    /// A map opens whole (its middle, at the zoom that fits it); a place asked for, where it is.
    public void open (MapFile? m, double[]? at = null, int fit_zoom = -1) {
        map = m;
        clear ();
        has_pin = false;
        show_route (null);
        clear_measure ();
        if (m == null) { queue_draw (); view_changed (); return; }
        double lat = at != null ? at[0] : (m.min_lat + m.max_lat) / 2, lon = at != null ? at[1] : (m.min_lon + m.max_lon) / 2;
        go_to (lat, lon, fit_zoom >= 0 ? fit_zoom : fit (m));
    }

    /// All of the map, with the pin, the route and what's measured left where they are.
    public void show_whole () {
        if (map != null) go_to ((map.min_lat + map.max_lat) / 2, (map.min_lon + map.max_lon) / 2, fit (map));
    }

    /// The zoom at which the whole map fits the view.
    private int fit (MapFile m) {
        double w = get_width () > 0 ? get_width () : 1000, h = get_height () > 0 ? get_height () : 700;
        for (int z = MAX_ZOOM; z > MIN_ZOOM; z--) {
            double dx = Mercator.lon_to_x (m.max_lon, z) - Mercator.lon_to_x (m.min_lon, z);
            double dy = Mercator.lat_to_y (m.min_lat, z) - Mercator.lat_to_y (m.max_lat, z);
            if (dx <= w && dy <= h) return z;
        }
        return MIN_ZOOM;
    }

    public void go_to (double lat, double lon, int z) {
        zoom = z.clamp (MIN_ZOOM, MAX_ZOOM);
        cx = Mercator.lon_to_x (lon, zoom);
        cy = Mercator.lat_to_y (lat, zoom);
        changed ();
    }

    public void pin (double lat, double lon, int z) {
        go_to (lat, lon, z);
        has_pin = true; pin_lat = lat; pin_lon = lon;
        queue_draw ();
    }

    /// Measuring: a click adds a point, in place of a double click looking closer. Its points go when it stops.
    public bool measuring {
        get { return measuring_; }
        set {
            if (measuring_ == value) return;
            measuring_ = value;
            measure.clear ();
            by_keys = false;
            set_cursor_from_name (value ? "crosshair" : "grab");
            queue_draw ();
            measure_changed ();
        }
    }
    public int measure_count { get { return measure.count; } }
    public double measured { get { return measure.metres (); } }
    /// Measuring started or stopped, or its points changed.
    public signal void measure_changed ();

    /// Measures on to a point of the view.
    private void measure_to (double x, double y) {
        if (map == null) return;
        // in whole pixels, as it's drawn
        double left = Math.round (cx - get_width () / 2.0), top = Math.round (cy - get_height () / 2.0);
        add_measure (Mercator.y_to_lat (top + y, zoom), Mercator.x_to_lon (left + x, zoom));
    }

    public void add_measure (double lat, double lon) { measure.add (lat, lon); queue_draw (); measure_changed (); }
    public void undo_measure () { measure.undo (); queue_draw (); measure_changed (); }
    public void clear_measure () { measure.clear (); queue_draw (); measure_changed (); }

    /// Puts a route on the map in place of the last one and of the pin; null: takes it off.
    public void show_route (Route? r) {
        if (r != null) has_pin = false;
        route = r;
        route_zoom = -1;
        has_step = false;
        queue_draw ();
    }

    /// Moves so all of the route shows, clear of what covers the left of the view.
    public void fit_route (int covered) {
        if (route == null || route.pts.length < 2) return;
        double x0 = double.MAX, y0 = double.MAX, x1 = -double.MAX, y1 = -double.MAX;
        for (int i = 0; i < route.pts.length; i += 2) {
            double x = Mercator.lon_to_x (route.pts[i + 1], 0), y = Mercator.lat_to_y (route.pts[i], 0);
            x0 = double.min (x0, x); x1 = double.max (x1, x); y0 = double.min (y0, y); y1 = double.max (y1, y);
        }
        double w = double.max (100, (get_width () > 0 ? get_width () : 1000) - covered - 80), h = double.max (100, (get_height () > 0 ? get_height () : 700) - 110);
        int z = 17;
        while (z > MIN_ZOOM && ((x1 - x0) * (1 << z) > w || (y1 - y0) * (1 << z) > h)) z--;
        go_beside ((x0 + x1) / 2, (y0 + y1) / 2, z, covered);
    }

    /// Looks closely at one place on the route, and marks it.
    public void show_step (double lat, double lon, int covered) {
        has_step = true; step_lat = lat; step_lon = lon;
        go_beside (Mercator.lon_to_x (lon, 0), Mercator.lat_to_y (lat, 0), int.max (zoom, 16), covered);
    }

    /// Goes to a place (in pixels at zoom 0), in the middle of the part of the view that isn't covered.
    private void go_beside (double x, double y, int z, int covered) {
        zoom = z.clamp (MIN_ZOOM, MAX_ZOOM);
        cx = x * (1 << zoom) - covered / 2.0;
        cy = y * (1 << zoom);
        changed ();
    }

    public void use_palette (Palette p) {
        if (p == palette) return;
        palette = p;
        texts.remove_all ();
        clear ();
        queue_draw ();
    }

    /// Zooms about a point of the view (the middle when none is given).
    public void zoom_by (int steps, double px = -1, double py = -1) {
        int z = (zoom + steps).clamp (MIN_ZOOM, MAX_ZOOM);
        if (z == zoom) return;
        double w = get_width (), h = get_height ();
        if (px < 0 || py < 0) { px = w / 2; py = h / 2; }
        double wx = cx + px - w / 2, wy = cy + py - h / 2;      // the world point under the pointer
        double f = Math.pow (2, z - zoom);
        cx = wx * f - (px - w / 2);
        cy = wy * f - (py - h / 2);
        zoom = z;
        changed ();
    }

    public void pan_by (double dx, double dy) { cx += dx; cy += dy; changed (); }

    private void changed () {
        double size = Mercator.map_size (zoom);
        cx = ((cx % size) + size) % size;
        cy = cy.clamp (0, size);
        double w = get_width () > 0 ? get_width () : 1000, h = get_height () > 0 ? get_height () : 700;
        if (map != null) {
            // keep some of the map in view
            double x0 = Mercator.lon_to_x (map.min_lon, zoom), x1 = Mercator.lon_to_x (map.max_lon, zoom);
            double y0 = Mercator.lat_to_y (map.max_lat, zoom), y1 = Mercator.lat_to_y (map.min_lat, zoom);
            cx = cx.clamp (x0 - w / 2 + 40, double.max (x0, x1 + w / 2 - 40));
            cy = cy.clamp (y0 - h / 2 + 40, double.max (y0, y1 + h / 2 - 40));
        }
        int vx0, vy0, vx1, vy1;
        visible (out vx0, out vy0, out vx1, out vy1);
        AtomicInt.set (ref want_zoom, zoom);
        AtomicInt.set (ref want_x0, vx0); AtomicInt.set (ref want_y0, vy0);
        AtomicInt.set (ref want_x1, vx1); AtomicInt.set (ref want_y1, vy1);
        queue_draw ();
        view_changed ();
    }

    private void clear () {
        AtomicInt.inc (ref generation);
        tiles.remove_all ();
        pending.remove_all ();
    }

    // ───────── tiles ─────────

    private static string key (int z, int x, int y) { return "%d/%d/%d".printf (z, x, y); }

    private Tile? get_tile (int z, int x, int y, bool request) {
        var k = key (z, x, y);
        var t = tiles.lookup (k);
        if (t != null) { t.used = get_monotonic_time (); return t; }
        if (!request || map == null) return null;
        double scale = get_scale_factor ();
        if (synchronous || workers == null) {
            t = new Tile ();
            t.image = Renderer.render (map, z, x, y, palette, scale);
            t.used = get_monotonic_time ();
            tiles.insert (k, t);
            return t;
        }
        if (pending.contains (k)) return null;
        pending.add (k);
        var job = new Job ();
        job.map = map; job.palette = palette; job.z = z; job.x = x; job.y = y; job.scale = scale;
        job.generation = AtomicInt.get (ref generation);
        try { workers.add (job); } catch (ThreadError e) { pending.remove (k); }
        return null;
    }

    /// On a worker: draws a tile still wanted, and hands it to the main loop.
    private void work (owned Job job) {
        TileImage? img = null;
        if (job.generation == AtomicInt.get (ref generation) && near (job.z, job.x, job.y)) {
            // zoomed far out, every tile's roads and borders first: a large region's water and woods take a while to read
            var far = job.map.overview;
            if (!job.shown && far != null && far.covers (job.z) && !far.ready (job.z, job.x, job.y)) {
                show (job, Renderer.render (job.map, job.z, job.x, job.y, job.palette, job.scale, false), false);
                job.shown = true;
                try { workers.add (job); return; } catch (ThreadError e) { }      // else the rest now
            }
            img = Renderer.render (job.map, job.z, job.x, job.y, job.palette, job.scale);
        }
        show (job, img, true);
    }

    /// From a worker: puts a drawn tile on the map (img null: it wasn't wanted any more); finished when no better one follows.
    private void show (Job job, TileImage? img, bool finished) {
        Idle.add (() => {
            var k = key (job.z, job.x, job.y);
            if (finished && job.generation == AtomicInt.get (ref generation)) pending.remove (k);
            if (img != null && job.generation == AtomicInt.get (ref generation)) {
                var t = new Tile ();
                t.image = img;
                t.used = get_monotonic_time ();
                tiles.insert (k, t);
                trim ();
                queue_draw ();
            }
            return GLib.Source.REMOVE;
        });
    }

    /// Whether a tile is still wanted: at the zoom shown and in or next to the view (read on a worker).
    private bool near (int z, int x, int y) {
        if (z != AtomicInt.get (ref want_zoom)) return false;
        int n = 1 << z;
        int x0 = AtomicInt.get (ref want_x0), x1 = AtomicInt.get (ref want_x1);
        bool in_x = false;
        for (int wx = x0 - 1; wx <= x1 + 1 && !in_x; wx++) in_x = ((wx % n) + n) % n == x;
        return in_x && y >= AtomicInt.get (ref want_y0) - 1 && y <= AtomicInt.get (ref want_y1) + 1;
    }

    private void trim () {
        if (tiles.size () <= 320) return;
        var all = new GenericArray<string> ();
        tiles.foreach ((k, v) => all.add (k));
        all.sort_with_data ((a, b) => {
            int64 d = tiles.lookup (a).used - tiles.lookup (b).used;
            return d < 0 ? -1 : d > 0 ? 1 : 0;
        });
        for (int i = 0; i < all.length - 240; i++) tiles.remove (all[i]);
    }

    private void visible (out int x0, out int y0, out int x1, out int y1) {
        double w = get_width () > 0 ? get_width () : 1000, h = get_height () > 0 ? get_height () : 700;
        double left = cx - w / 2, top = cy - h / 2;
        int n = 1 << zoom;
        x0 = (int) Math.floor (left / Mercator.TILE_SIZE);
        y0 = int.max (0, (int) Math.floor (top / Mercator.TILE_SIZE));
        x1 = (int) Math.floor ((left + w) / Mercator.TILE_SIZE);
        y1 = int.min (n - 1, (int) Math.floor ((top + h) / Mercator.TILE_SIZE));
    }

    // ───────── drawing ─────────

    private static void argb (Cairo.Context cr, uint32 c) {
        cr.set_source_rgba (((c >> 16) & 0xFF) / 255.0, ((c >> 8) & 0xFF) / 255.0, (c & 0xFF) / 255.0, (c >> 24) / 255.0);
    }

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int width, int height) {
        var o = palette.outside;
        cr.set_source_rgb (o.r / 255.0, o.g / 255.0, o.b / 255.0);
        cr.paint ();
        if (map == null || width < 2) return;
        // whole pixels, so neighbouring tiles meet without a seam
        double left = Math.round (cx - width / 2.0), top = Math.round (cy - height / 2.0);
        int x0, y0, x1, y1;
        visible (out x0, out y0, out x1, out y1);
        int n = 1 << zoom;
        var labels = new GenericArray<MapLabel> ();
        var line_names = new GenericArray<LineName> ();
        var marks = new GenericArray<Mark> ();
        // the middle first, so it's asked for soonest
        int[] xs = {}, ys = {};
        for (int y = y0; y <= y1; y++) for (int x = x0; x <= x1; x++) { xs += x; ys += y; }
        double mx = (x0 + x1) / 2.0, my = (y0 + y1) / 2.0;
        var order = new GenericArray<int?> ();
        for (int i = 0; i < xs.length; i++) order.add (i);
        order.sort_with_data ((a, b) => {
            int ia = (int) a, ib = (int) b;
            double da = Math.fabs (xs[ia] - mx) + Math.fabs (ys[ia] - my);
            double db = Math.fabs (xs[ib] - mx) + Math.fabs (ys[ib] - my);
            return da < db ? -1 : da > db ? 1 : 0;
        });
        for (int i = 0; i < order.length; i++) {
            int at = (int) order[i];
            int x = xs[at], y = ys[at];
            int wx = ((x % n) + n) % n;
            double dx = x * Mercator.TILE_SIZE - left, dy = y * Mercator.TILE_SIZE - top;
            var t = get_tile (zoom, wx, y, true);
            if (t != null) {
                paint (cr, t.image, dx, dy, 0, 0, 1);
                for (int k = 0; k < t.image.labels.length; k++) labels.add (t.image.labels[k]);
                if (shows ("names")) for (int k = 0; k < t.image.line_names.length; k++) line_names.add (t.image.line_names[k]);
                for (int k = 0; k < t.image.marks.length; k++) if (shows (t.image.marks[k].kind.group)) marks.add (t.image.marks[k]);
                continue;
            }
            // not drawn yet: a lower zoom's tile, enlarged
            for (int up = 1; up <= 4 && zoom - up >= 0; up++) {
                var p = get_tile (zoom - up, wx >> up, y >> up, false);
                if (p == null) continue;
                int span = 1 << up;
                paint (cr, p.image, dx, dy, (wx % span) * Mercator.TILE_SIZE / (double) span, (y % span) * Mercator.TILE_SIZE / (double) span, span);
                break;
            }
        }
        draw_route (cr, left, top, width, height);
        // the most important first: each takes its room, and what comes after goes where there's some left
        var room = new Room ();
        draw_labels (cr, labels, left, top, width, height, room);
        draw_line_names (cr, line_names, true, left, top, width, height, room);
        draw_marks (cr, marks, left, top, width, height, room);
        draw_line_names (cr, line_names, false, left, top, width, height, room);
        draw_mark_names (cr, left, top, room);
        draw_route_ends (cr, left, top);
        if (has_pin) draw_pin (cr, pin_lat, pin_lon, left, top);
        if (measuring) draw_measure (cr, left, top, width, height);
        draw_scale (cr, width, height);
        draw_attribution (cr, width, height);
    }

    /// A tile's surface into its 256-point square: from (sx, sy) of it (in points), enlarged span times.
    private static void paint (Cairo.Context cr, TileImage img, double dx, double dy, double sx, double sy, int span) {
        cr.save ();
        cr.rectangle (dx, dy, Mercator.TILE_SIZE, Mercator.TILE_SIZE);
        cr.clip ();
        double k = Mercator.TILE_SIZE / (double) img.size;       // the surface's pixels to points
        cr.translate (dx - sx * span, dy - sy * span);
        cr.scale (k * span, k * span);
        cr.set_source_surface (img.surface, 0, 0);
        cr.get_source ().set_filter (span > 1 ? Cairo.Filter.BILINEAR : Cairo.Filter.GOOD);
        cr.paint ();
        cr.restore ();
    }

    private Pango.Layout text (string s, int rank, string kind) {
        var k = "%s|%d|%s".printf (s, rank, kind);
        var cached = texts.lookup (k);
        if (cached != null) return cached;
        double size;
        switch (rank) {
        case 0: size = 19; break;
        case 1: size = 17; break;
        case 2: size = 15; break;
        case 3: size = 13.5; break;
        case 4: size = 12.5; break;
        default: size = 11.5; break;
        }
        var font = new Pango.FontDescription ();
        font.set_family ("Inter, Noto Sans, sans-serif");
        font.set_absolute_size (size * Pango.SCALE);
        font.set_weight (rank <= 2 ? Pango.Weight.BOLD : rank == 3 ? Pango.Weight.SEMIBOLD : Pango.Weight.NORMAL);
        if (kind == "water" || kind == "island") font.set_style (Pango.Style.ITALIC);
        var layout = create_pango_layout (rank == 0 ? s.up () : s);
        layout.set_font_description (font);
        if (texts.size () > 4000) texts.remove_all ();
        texts.insert (k, layout);
        return layout;
    }

    private void draw_labels (Cairo.Context cr, GenericArray<MapLabel> labels, double left, double top, int width, int height, Room room) {
        labels.sort ((a, b) => a.rank != b.rank ? a.rank - b.rank : a.text.length - b.text.length);
        var seen = new GenericSet<string> (str_hash, str_equal);
        for (int i = 0; i < labels.length; i++) {
            var l = labels[i];
            // the same place, met in several tiles
            var id = "%s|%d|%d".printf (l.text, (int) Math.round (l.world_x / 64), (int) Math.round (l.world_y / 64));
            if (seen.contains (id)) continue;
            seen.add (id);
            double px = l.world_x - left, py = l.world_y - top;
            if (px < -200 || py < -50 || px > width + 200 || py > height + 50) continue;
            var layout = text (l.text, l.rank, l.kind);
            int tw, th;
            layout.get_pixel_size (out tw, out th);
            bool marked = l.kind == "city" || l.kind == "town" || l.kind == "village" || l.kind == "peak";
            double ax = px - tw / 2.0, ay = marked ? py - th - 4 : py - th / 2.0;
            double bx0 = ax - 5, by0 = ay - 2, bx1 = ax + tw + 5, by1 = ay + th + 2;
            if (!room.take (bx0, by0, bx1, by1)) continue;
            if (marked) {
                cr.new_path ();
                if (l.kind == "peak") {
                    cr.move_to (px, py - 4); cr.line_to (px + 4.5, py + 3.5); cr.line_to (px - 4.5, py + 3.5); cr.close_path ();
                } else cr.arc (px, py, l.rank <= 1 ? 4 : 3, 0, 2 * Math.PI);
                argb (cr, palette.label_argb);
                cr.fill_preserve ();
                argb (cr, palette.halo_argb);
                cr.set_line_width (1.5);
                cr.stroke ();
            }
            cr.new_path ();
            cr.move_to (ax, ay);
            Pango.cairo_layout_path (cr, layout);
            argb (cr, palette.halo_argb);
            cr.set_line_width (3.2);
            cr.set_line_join (Cairo.LineJoin.ROUND);
            cr.stroke_preserve ();
            argb (cr, l.kind == "water" ? palette.water_label_argb : palette.label_argb);
            cr.fill ();
        }
    }

    /// The parts of the view that have a name or symbol on them.
    private class Room {
        private double[] taken = {};
        public bool free (double x0, double y0, double x1, double y1) {
            for (int k = 0; k < taken.length; k += 4)
                if (x0 < taken[k + 2] && x1 > taken[k] && y0 < taken[k + 3] && y1 > taken[k + 1]) return false;
            return true;
        }
        public void add (double x0, double y0, double x1, double y1) { taken += x0; taken += y0; taken += x1; taken += y1; }
        public bool take (double x0, double y0, double x1, double y1) {
            if (!free (x0, y0, x1, y1)) return false;
            add (x0, y0, x1, y1);
            return true;
        }
    }

    /// Roads' numbers, level on small plates; or the names of streets and rivers, along them.
    private void draw_line_names (Cairo.Context cr, GenericArray<LineName> names, bool numbers, double left, double top, int width, int height, Room room) {
        var list = new GenericArray<LineName> ();
        for (int i = 0; i < names.length; i++) {
            var l = names[i];
            if ((l.kind == "ref") != numbers) continue;
            double px = l.world_x - left, py = l.world_y - top;
            if (px > -80 && py > -80 && px < width + 80 && py < height + 80) list.add (l);
        }
        // in the same order whichever tile came first, so names keep their places as the map moves
        list.sort ((a, b) => a.rank != b.rank ? a.rank - b.rank : a.text != b.text ? strcmp (a.text, b.text)
            : a.world_x != b.world_x ? (a.world_x < b.world_x ? -1 : 1) : a.world_y < b.world_y ? -1 : a.world_y > b.world_y ? 1 : 0);
        var where = new HashTable<string, GenericArray<LineName>> (str_hash, str_equal);
        double apart = numbers ? 230 : 260;
        for (int i = 0; i < list.length; i++) {
            var l = list[i];
            var same = where.lookup (l.text);
            bool close = false;
            for (int k = 0; same != null && k < same.length && !close; k++) close = Math.hypot (same[k].world_x - l.world_x, same[k].world_y - l.world_y) < apart;
            if (close) continue;
            double px = Math.round (l.world_x - left), py = Math.round (l.world_y - top);
            var layout = line_text (l.text, l.kind);
            int tw, th;
            layout.get_pixel_size (out tw, out th);
            if (numbers) {
                double w = double.max (tw + 8, 20), h = th + 2;
                if (!room.take (px - w / 2 - 2, py - h / 2 - 2, px + w / 2 + 2, py + h / 2 + 2)) continue;
                draw_number (cr, l, layout, px, py, w, h, tw, th);
            } else {
                if (tw > l.room * 1.1) continue;
                // the slanted name as a row of squares
                double c = Math.cos (l.angle), s = Math.sin (l.angle), half = th / 2.0;
                int n = int.max (2, (int) Math.ceil (tw / (double) th));
                bool ok = true;
                for (int k = 0; k < n && ok; k++) {
                    double d = -tw / 2.0 + half + k * (tw - th) / (double) (n - 1);
                    ok = room.free (px + d * c - half, py + d * s - half, px + d * c + half, py + d * s + half);
                }
                if (!ok) continue;
                for (int k = 0; k < n; k++) {
                    double d = -tw / 2.0 + half + k * (tw - th) / (double) (n - 1);
                    room.add (px + d * c - half, py + d * s - half, px + d * c + half, py + d * s + half);
                }
                cr.save ();
                cr.translate (px, py);
                cr.rotate (l.angle);
                write (cr, layout, -tw / 2.0, -th / 2.0, l.kind == "water" ? palette.water_label_argb : palette.label_argb, 2.6);
                cr.restore ();
            }
            if (same == null) { same = new GenericArray<LineName> (); where.insert (l.text, same); }
            same.add (l);
        }
    }

    private void draw_number (Cairo.Context cr, LineName l, Pango.Layout layout, double px, double py, double w, double h, int tw, int th) {
        bool motorway = l.road == "motorway";
        rounded (cr, px - w / 2, py - h / 2, w, h, 3.5);
        if (motorway) cr.set_source_rgb (0x8A / 255.0, 0x50 / 255.0, 0x16 / 255.0);
        else argb (cr, palette.halo_argb | (uint32) 0xFF000000);
        cr.fill_preserve ();
        if (motorway) cr.set_source_rgb (1, 1, 1); else argb (cr, palette.label_argb);
        cr.set_line_width (1);
        cr.stroke ();
        cr.move_to (px - tw / 2.0, py - th / 2.0);
        Pango.cairo_show_layout (cr, layout);
    }

    /// A name with its halo.
    private void write (Cairo.Context cr, Pango.Layout layout, double x, double y, uint32 colour, double halo) {
        cr.new_path ();
        cr.move_to (x, y);
        Pango.cairo_layout_path (cr, layout);
        argb (cr, palette.halo_argb);
        cr.set_line_width (halo);
        cr.set_line_join (Cairo.LineJoin.ROUND);
        cr.stroke_preserve ();
        argb (cr, colour);
        cr.fill ();
    }

    private Pango.Layout line_text (string s, string kind) {
        var k = "%s|line|%s".printf (s, kind);
        var cached = texts.lookup (k);
        if (cached != null) return cached;
        var layout = small (s, kind == "ref" ? 10.5 : 11.5);
        if (kind == "ref") { var f = layout.get_font_description ().copy (); f.set_weight (Pango.Weight.BOLD); layout.set_font_description (f); }
        if (kind == "water") { var f = layout.get_font_description ().copy (); f.set_style (Pango.Style.ITALIC); layout.set_font_description (f); }
        if (texts.size () > 4000) texts.remove_all ();
        texts.insert (k, layout);
        return layout;
    }

    private void draw_marks (Cairo.Context cr, GenericArray<Mark> marks, double left, double top, int width, int height, Room room) {
        drawn_marks = new GenericArray<Mark> ();
        drawn_left = left; drawn_top = top;
        marks.sort ((a, b) => a.kind.rank != b.kind.rank ? a.kind.rank - b.kind.rank
            : (a.name == null) != (b.name == null) ? (a.name == null ? 1 : -1)
            : a.world_x != b.world_x ? (a.world_x < b.world_x ? -1 : 1) : a.world_y < b.world_y ? -1 : a.world_y > b.world_y ? 1 : 0);
        double r = Symbols.RADIUS + 1;
        for (int i = 0; i < marks.length; i++) {
            var m = marks[i];
            double px = Math.round (m.world_x - left), py = Math.round (m.world_y - top);
            if (px < -r || py < -r || px > width + r || py > height + r) continue;
            if (!room.take (px - r, py - r, px + r, py + r)) continue;
            Symbols.draw (cr, m.kind.symbol, m.kind.group, px, py);
            drawn_marks.add (m);
        }
    }

    /// The useful places' names, under their symbols where there's room.
    private void draw_mark_names (Cairo.Context cr, double left, double top, Room room) {
        for (int i = 0; i < drawn_marks.length; i++) {
            var m = drawn_marks[i];
            if (m.name == null || zoom < int.max (15, m.kind.from)) continue;
            var layout = line_text (m.name, "mark");
            int tw, th;
            layout.get_pixel_size (out tw, out th);
            if (tw > 190) continue;
            double px = Math.round (m.world_x - left), y = Math.round (m.world_y - top) + Symbols.RADIUS + 2;
            if (!room.take (px - tw / 2.0 - 3, y, px + tw / 2.0 + 3, y + th)) continue;
            write (cr, layout, px - tw / 2.0, y, palette.label_argb, 2.6);
        }
    }

    /// The route, over the roads and under the names.
    private void draw_route (Cairo.Context cr, double left, double top, int width, int height) {
        if (route == null) return;
        if (route_zoom != zoom) {
            double[] line = {};
            for (int i = 0; i < route.pts.length; i += 2) {
                double x = Mercator.lon_to_x (route.pts[i + 1], zoom), y = Mercator.lat_to_y (route.pts[i], zoom);
                int n = line.length;
                if (n > 0 && i < route.pts.length - 2 && Math.hypot (x - line[n - 2], y - line[n - 1]) < 1.5) continue;
                line += x; line += y;
            }
            route_line = line;
            route_zoom = zoom;
        }
        cr.new_path ();
        bool on = false;
        for (int i = 2; i < route_line.length; i += 2) {
            double x0 = route_line[i - 2] - left, y0 = route_line[i - 1] - top, x1 = route_line[i] - left, y1 = route_line[i + 1] - top;
            if (double.max (x0, x1) < -20 || double.max (y0, y1) < -20 || double.min (x0, x1) > width + 20 || double.min (y0, y1) > height + 20) { on = false; continue; }
            if (!on) cr.move_to (x0, y0);
            cr.line_to (x1, y1);
            on = true;
        }
        cr.set_line_join (Cairo.LineJoin.ROUND);
        cr.set_line_cap (Cairo.LineCap.ROUND);
        cr.set_source_rgb (1, 1, 1);
        cr.set_line_width (8.5);
        cr.stroke_preserve ();
        Gdk.cairo_set_source_rgba (cr, accent);
        cr.set_line_width (5.5);
        cr.stroke ();
    }

    /// A ring where the route starts, a pin where it ends, and a dot at the step being looked at.
    private void draw_route_ends (Cairo.Context cr, double left, double top) {
        if (route == null || route.pts.length < 4) return;
        int n = route.pts.length;
        ring (cr, Mercator.lon_to_x (route.pts[1], zoom) - left, Mercator.lat_to_y (route.pts[0], zoom) - top, 7);
        if (has_step) ring (cr, Mercator.lon_to_x (step_lon, zoom) - left, Mercator.lat_to_y (step_lat, zoom) - top, 9);
        draw_pin (cr, route.pts[n - 2], route.pts[n - 1], left, top);
    }

    /// The line measured, each part's length on it, and on to the pointer (or, with the keyboard, the middle).
    private void draw_measure (Cairo.Context cr, double left, double top, int width, int height) {
        int n = measure.count;
        double ax = by_keys ? width / 2.0 : pointer_x, ay = by_keys ? height / 2.0 : pointer_y;
        // not while it's still on the last point
        bool on = n > 0 && ax >= 0 && Math.hypot (Mercator.lon_to_x (measure.lon (n - 1), zoom) - left - ax, Mercator.lat_to_y (measure.lat (n - 1), zoom) - top - ay) > 8;
        double alat = Mercator.y_to_lat (top + ay, zoom), alon = Mercator.x_to_lon (left + ax, zoom);
        for (int i = 1; i <= n; i++) {
            if (i == n && !on) break;
            measure_line (cr, measure.lat (i - 1), measure.lon (i - 1), i < n ? measure.lat (i) : alat, i < n ? measure.lon (i) : alon, i == n, left, top);
        }
        for (int i = 0; i < n; i++) ring (cr, Mercator.lon_to_x (measure.lon (i), zoom) - left, Mercator.lat_to_y (measure.lat (i), zoom) - top, 5);
        for (int i = 1; i < n; i++) {
            var line = Measure.line (measure.lat (i - 1), measure.lon (i - 1), measure.lat (i), measure.lon (i));
            double x0 = Mercator.lon_to_x (line[1], zoom) - left, y0 = Mercator.lat_to_y (line[0], zoom) - top;
            double x1 = Mercator.lon_to_x (line[line.length - 1], zoom) - left, y1 = Mercator.lat_to_y (line[line.length - 2], zoom) - top;
            if (Math.hypot (x1 - x0, y1 - y0) < 90) continue;
            // half way along; a straight line of two points has no point there
            int half = line.length / 4 * 2;
            double mx = line.length > 4 ? Mercator.lon_to_x (line[half + 1], zoom) - left : (x0 + x1) / 2;
            double my = line.length > 4 ? Mercator.lat_to_y (line[half], zoom) - top : (y0 + y1) / 2;
            plate (cr, Measure.text (Measure.between (measure.lat (i - 1), measure.lon (i - 1), measure.lat (i), measure.lon (i))), mx, my);
        }
        if (on) plate (cr, Measure.text (Measure.between (measure.lat (n - 1), measure.lon (n - 1), alat, alon)), ax, ay - 24);
        if (by_keys) {
            cr.new_path ();
            cr.move_to (ax - 9, ay); cr.line_to (ax + 9, ay);
            cr.move_to (ax, ay - 9); cr.line_to (ax, ay + 9);
            argb (cr, palette.halo_argb);
            cr.set_line_width (5);
            cr.stroke_preserve ();
            argb (cr, palette.label_argb);
            cr.set_line_width (2);
            cr.stroke ();
        }
    }

    private void measure_line (Cairo.Context cr, double lat0, double lon0, double lat1, double lon1, bool dashed, double left, double top) {
        var line = Measure.line (lat0, lon0, lat1, lon1);
        cr.new_path ();
        for (int i = 0; i < line.length; i += 2) cr.line_to (Mercator.lon_to_x (line[i + 1], zoom) - left, Mercator.lat_to_y (line[i], zoom) - top);
        cr.set_line_join (Cairo.LineJoin.ROUND);
        cr.set_line_cap (Cairo.LineCap.BUTT);
        cr.set_source_rgb (1, 1, 1);
        cr.set_line_width (5.5);
        cr.stroke_preserve ();
        Gdk.cairo_set_source_rgba (cr, accent);
        cr.set_line_width (2.5);
        if (dashed) cr.set_dash ({ 7, 5 }, 0);
        cr.stroke ();
        cr.set_dash (null, 0);
    }

    /// A few words on a small plate, its middle at a point.
    private void plate (Cairo.Context cr, string s, double x, double y) {
        var layout = small (s, 11.5);
        int tw, th;
        layout.get_pixel_size (out tw, out th);
        argb (cr, palette.halo_argb | (uint32) 0xFF000000);
        rounded (cr, x - tw / 2.0 - 5, y - th / 2.0 - 2, tw + 10, th + 4, 3.5);
        cr.fill ();
        argb (cr, palette.label_argb);
        cr.move_to (x - tw / 2.0, y - th / 2.0);
        Pango.cairo_show_layout (cr, layout);
    }

    private void ring (Cairo.Context cr, double x, double y, double r) {
        cr.new_path ();
        cr.arc (x, y, r, 0, 2 * Math.PI);
        cr.set_source_rgb (1, 1, 1);
        cr.fill_preserve ();
        Gdk.cairo_set_source_rgba (cr, accent);
        cr.set_line_width (3.5);
        cr.stroke ();
    }

    private void draw_pin (Cairo.Context cr, double lat, double lon, double left, double top) {
        double px = Mercator.lon_to_x (lon, zoom) - left, py = Mercator.lat_to_y (lat, zoom) - top;
        cr.new_path ();
        cr.move_to (px, py);
        cr.curve_to (px - 3, py - 8, px - 10, py - 12, px - 10, py - 20);
        cr.arc (px, py - 20, 10, Math.PI, 2 * Math.PI);
        cr.curve_to (px + 10, py - 12, px + 3, py - 8, px, py);
        cr.close_path ();
        Gdk.cairo_set_source_rgba (cr, accent);
        cr.fill_preserve ();
        cr.set_source_rgb (1, 1, 1);
        cr.set_line_width (1.6);
        cr.stroke ();
        cr.arc (px, py - 20, 3.6, 0, 2 * Math.PI);
        cr.fill ();
    }

    private Pango.Layout small (string s, double size) {
        var layout = create_pango_layout (s);
        var font = new Pango.FontDescription ();
        font.set_family ("Inter, Noto Sans, sans-serif");
        font.set_absolute_size (size * Pango.SCALE);
        layout.set_font_description (font);
        return layout;
    }

    /// A scale bar, above the credit at the lower right, of a round length (1, 2 or 5 times a power of ten), at the middle's latitude.
    private void draw_scale (Cairo.Context cr, int width, int height) {
        double lat, lon;
        center (out lat, out lon);
        double mpp = Mercator.metres_per_pixel (lat, zoom);
        double target = 110 * mpp, nice = 1;
        foreach (var m in new double[] { 1, 2, 5 })
            for (double p = 1; p < 1e8; p *= 10)
                if (m * p <= target && m * p > nice) nice = m * p;
        double px = nice / mpp;
        var label = nice >= 1000 ? "%s km".printf (trim_number (nice / 1000)) : "%.0f m".printf (nice);
        var layout = small (label, 11);
        int tw, th;
        layout.get_pixel_size (out tw, out th);
        double x = width - px - tw - 22, y = height - 38;
        argb (cr, palette.halo_argb);
        rounded (cr, x - 6, y - th - 2, px + tw + 18, th + 8, 4);
        cr.fill ();
        argb (cr, palette.label_argb);
        cr.set_line_width (2);
        cr.set_line_cap (Cairo.LineCap.SQUARE);
        cr.move_to (x, y); cr.line_to (x + px, y);
        cr.move_to (x, y - 5); cr.line_to (x, y);
        cr.move_to (x + px, y - 5); cr.line_to (x + px, y);
        cr.stroke ();
        cr.move_to (x + px + 6, y - th + 2);
        Pango.cairo_show_layout (cr, layout);
    }

    private static string trim_number (double v) {
        var s = "%.2f".printf (v);
        while (s.has_suffix ("0")) s = s.substring (0, s.length - 1);
        if (s.has_suffix (".") || s.has_suffix (",")) s = s.substring (0, s.length - 1);
        return s;
    }

    private void draw_attribution (Cairo.Context cr, int width, int height) {
        var layout = small ("Map data © OpenStreetMap contributors (ODbL) · maps by the Mapsforge project", 10.5);
        int tw, th;
        layout.get_pixel_size (out tw, out th);
        double ax = width - tw - 10, ay = height - th - 6;
        argb (cr, palette.halo_argb);
        rounded (cr, ax - 6, ay - 2, tw + 12, th + 4, 3);
        cr.fill ();
        argb (cr, palette.label_argb);
        cr.move_to (ax, ay);
        Pango.cairo_show_layout (cr, layout);
    }

    private static void rounded (Cairo.Context cr, double x, double y, double w, double h, double r) {
        cr.new_sub_path ();
        cr.arc (x + w - r, y + r, r, -Math.PI / 2, 0);
        cr.arc (x + w - r, y + h - r, r, 0, Math.PI / 2);
        cr.arc (x + r, y + h - r, r, Math.PI / 2, Math.PI);
        cr.arc (x + r, y + r, r, Math.PI, 3 * Math.PI / 2);
        cr.close_path ();
    }
}

}

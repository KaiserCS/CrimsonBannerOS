// SPDX-License-Identifier: GPL-3.0-or-later
// The window's small pictures: a map's own thumbnail, and the arrow beside each of a route's steps.
namespace Atlas {

/// A small print of a map, in day colours whatever the map's own: drawn once on a thread, one at a time, and
/// kept while Atlas is open.
public class MapThumb : Gtk.DrawingArea {
    private static HashTable<string, Cairo.ImageSurface>? kept;
    private static HashTable<string, GenericArray<MapThumb>>? waiting;      // for a picture being drawn
    private static ThreadPool<Work>? pool;
    private const int BIG_W = 192;
    private const int BIG_H = 128;

    private class Work : Object {
        public string path;
        public string key;
    }

    private string key;

    public MapThumb (string path, int width, int height, bool synchronous) {
        set_content_width (width);
        set_content_height (height);
        halign = valign = Gtk.Align.CENTER;
        overflow = Gtk.Overflow.HIDDEN;
        add_css_class ("map-thumb");
        accessible_role = Gtk.AccessibleRole.PRESENTATION;
        set_draw_func (draw);
        if (kept == null) {
            kept = new HashTable<string, Cairo.ImageSurface> (str_hash, str_equal);
            waiting = new HashTable<string, GenericArray<MapThumb>> (str_hash, str_equal);
        }
        // a map downloaded again is another picture
        int64 time = 0;
        try { time = File.new_for_path (path).query_info (FileAttribute.TIME_MODIFIED, FileQueryInfoFlags.NONE).get_modification_date_time ().to_unix (); } catch (Error e) { }
        key = "%s|%lld".printf (path, time);
        if (kept.contains (key)) return;
        if (synchronous) { kept.insert (key, picture (path)); return; }
        var others = waiting.lookup (key);
        if (others != null) { others.add (this); return; }
        others = new GenericArray<MapThumb> ();
        others.add (this);
        waiting.insert (key, others);
        var w = new Work ();
        w.path = path; w.key = key;
        try {
            if (pool == null) pool = new ThreadPool<Work>.with_owned_data (work, 1, false);
            pool.add (w);
        } catch (ThreadError e) { }
    }

    private static void work (owned Work w) {
        var s = picture (w.path);
        var key = w.key;
        Idle.add (() => {
            kept.insert (key, s);
            var all = waiting.lookup (key);
            for (int i = 0; all != null && i < all.length; i++) all[i].queue_draw ();
            waiting.remove (key);
            return GLib.Source.REMOVE;
        });
    }

    private static Cairo.ImageSurface picture (string path) {
        var s = new Cairo.ImageSurface (Cairo.Format.RGB24, BIG_W, BIG_H);
        var cr = new Cairo.Context (s);
        var o = Palette.day.land;
        cr.set_source_rgb (o.r / 255.0, o.g / 255.0, o.b / 255.0);
        cr.paint ();
        MapFile m;
        try { m = new MapFile (path); } catch (Error e) { return s; }
        // the largest part of the map in the picture's shape, at the first zoom with enough points for it
        double w = 0, h = 0;
        int z = 3;
        for (; z < 14; z++) {
            double wide = Mercator.lon_to_x (m.max_lon, z) - Mercator.lon_to_x (m.min_lon, z), high = Mercator.lat_to_y (m.min_lat, z) - Mercator.lat_to_y (m.max_lat, z);
            w = double.min (wide, high * BIG_W / BIG_H);
            h = w * BIG_H / BIG_W;
            if (w >= BIG_W) break;
        }
        double left = (Mercator.lon_to_x (m.min_lon, z) + Mercator.lon_to_x (m.max_lon, z) - w) / 2, top = (Mercator.lat_to_y (m.min_lat, z) + Mercator.lat_to_y (m.max_lat, z) - h) / 2;
        int size = Mercator.TILE_SIZE;
        cr.scale (BIG_W / w, BIG_H / h);
        for (int y = (int) (top / size); y * size < top + h; y++)
            for (int x = (int) (left / size); x * size < left + w; x++) {
                // zoomed far out, without the water and woods that take long to read
                var t = Renderer.render (m, z, x, y, Palette.day, 1, false);
                cr.set_source_surface (t.surface, x * size - left, y * size - top);
                cr.paint ();
            }
        s.flush ();
        return s;
    }

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int w, int h) {
        var s = kept.lookup (key);
        if (s == null) return;
        double k = double.max (w / (double) BIG_W, h / (double) BIG_H);
        cr.translate ((w - BIG_W * k) / 2, (h - BIG_H * k) / 2);
        cr.scale (k, k);
        cr.set_source_surface (s, 0, 0);
        cr.paint ();
    }
}

/// What to do at a step, as an arrow bent the way to go; a dot to start from, a pin to arrive at, waves for a ferry.
/// Drawn as the line icons are: two units thick on a grid of 24, in the colour of the words beside it.
public class StepArrow : Gtk.DrawingArea {
    private RouteStep step;

    public StepArrow (RouteStep step) {
        this.step = step;
        set_content_width (20);
        set_content_height (20);
        valign = Gtk.Align.CENTER;
        accessible_role = Gtk.AccessibleRole.PRESENTATION;      // the words say the same
        set_draw_func (draw);
    }

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int w, int h) {
        cr.scale (w / 24.0, h / 24.0);
        Gdk.cairo_set_source_rgba (cr, get_color ());
        cr.set_line_width (2);
        cr.set_line_cap (Cairo.LineCap.ROUND);
        cr.set_line_join (Cairo.LineJoin.ROUND);
        switch (step.kind) {
        case RouteStep.Kind.START:
            cr.arc (12, 12, 5, 0, 2 * Math.PI);
            cr.stroke ();
            return;
        case RouteStep.Kind.END:
            cr.move_to (12, 21);
            cr.curve_to (9, 17, 6, 14, 6, 9);
            cr.arc (12, 9, 6, Math.PI, 2 * Math.PI);
            cr.curve_to (18, 14, 15, 17, 12, 21);
            cr.close_path ();
            cr.stroke ();
            return;
        case RouteStep.Kind.FERRY:
            for (int y = 9; y <= 15; y += 6) {
                cr.move_to (3.5, y);
                for (int x = 0; x < 2; x++) cr.rel_curve_to (2.8, -4, 5.7, 4, 8.5, 0);
            }
            cr.stroke ();
            return;
        default: break;
        }
        // from the foot to the middle, then on at the turn's angle
        double a = step.turn.clamp (-150, 150) * Math.PI / 180;
        if (Math.fabs (step.turn) < 22) a = 0;
        double mx = 12 - 6 * Math.sin (a), my = a == 0 ? 12 : 11 + 3 * Math.cos (a), ex = mx + 12 * Math.sin (a), ey = my - (a == 0 ? 8.5 : 10) * Math.cos (a);
        cr.move_to (mx, 20.5);
        cr.line_to (mx, my);
        cr.line_to (ex, ey);
        cr.stroke ();
        for (int side = -1; side <= 1; side += 2) {
            double b = a + Math.PI + side * 0.72;
            cr.move_to (ex, ey);
            cr.line_to (ex + 5.5 * Math.sin (b), ey - 5.5 * Math.cos (b));
        }
        cr.stroke ();
    }
}

}

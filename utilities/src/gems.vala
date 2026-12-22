// SPDX-License-Identifier: GPL-3.0-or-later
// Gems: swap two neighbouring gems to line up three or more of a kind. Lines vanish, the gems above fall and new ones
// drop in; chains score more. Click two gems, or drag one onto its neighbour. H shows a move, F2 starts again.
using Utility;
using Games;

int main (string[] args) {
    return Utility.run ("org.redstaros.Gems", args, (app, sample) => new GemsWindow (app, sample));
}

class GemsWindow : Gtk.ApplicationWindow {
    private const int N = Gems.SIZE;
    // ruby, sapphire, emerald, citrine, amethyst, fire opal: the stones' own colours, deep rather than bright
    private const string[] PALETTE = { "#B3122E", "#1F4FA6", "#11855A", "#D49A16", "#7240AE", "#D0561A" };

    private Gems game = new Gems ();
    private Scores scores = new Scores ();
    private Gtk.DrawingArea board = new Gtk.DrawingArea ();
    private Gtk.Label score = new Gtk.Label ("");
    private Gtk.Label best = new Gtk.Label ("");
    private int sel_x = -1;
    private int sel_y = -1;
    private int press_x = -1;
    private int press_y = -1;
    private int[] hint = new int[0];
    private double[] drop = new double[N * N];          // how many cells above its place each gem still is
    private bool[] vanish = new bool[N * N];
    private double vanish_t;
    private int chain;
    private bool busy;
    private uint anim;
    private double last;
    private double cell;
    private double ox;
    private double oy;

    public GemsWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Gems");
        set_default_size (620, 720);
        var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        bar.add_css_class ("game-bar");
        var again = game_key ("New game", true);
        again.tooltip_text = "F2";
        again.clicked.connect (new_game);
        var hint_button = game_key ("Hint");
        hint_button.tooltip_text = "H";
        hint_button.clicked.connect (show_hint);
        best.add_css_class ("caption");
        best.hexpand = true;
        best.xalign = 0;
        bar.append (again); bar.append (hint_button); bar.append (score_lcd ("Points", score)); bar.append (best);
        root.append (bar);
        board.hexpand = true;
        board.vexpand = true;
        board.set_draw_func (draw);
        var case_ = cabinet (board);
        case_.margin_start = 12; case_.margin_end = 12; case_.margin_top = 12; case_.margin_bottom = 12;
        root.append (case_);
        child = Crimson.glass_page (this, root, bar);

        var drag = new Gtk.GestureDrag ();
        drag.drag_begin.connect ((x, y) => pressed (x, y));
        drag.drag_update.connect ((dx, dy) => {
            double sx, sy;
            drag.get_start_point (out sx, out sy);
            moved (sx + dx, sy + dy);
        });
        drag.drag_end.connect (() => { press_x = -1; });
        board.add_controller (drag);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if (k == Gdk.Key.F2) new_game ();
            else if (k == Gdk.Key.h || k == Gdk.Key.H) show_hint ();
            else return false;
            return true;
        });
        ((Gtk.Widget) this).add_controller (keys);
        close_request.connect (() => { stop (); return false; });

        if (sample) {
            game = new Gems (5);
            int ax, ay, bx, by;
            if (game.find_move (out ax, out ay, out bx, out by)) { sel_x = ax; sel_y = ay; }
        }
        refresh ();
    }

    private void new_game () {
        stop ();
        game = new Gems ();
        busy = false;
        sel_x = -1; hint = new int[0];
        drop = new double[N * N];
        vanish = new bool[N * N];
        refresh ();
    }

    private void refresh () {
        scores.best ("GemsBest", game.score);
        score.label = grouped (game.score);
        best.label = "%d moves  ·  best %s".printf (game.moves, grouped (scores.number ("GemsBest")));
        board.queue_draw ();
    }

    private void show_hint () {
        if (busy) return;
        int ax, ay, bx, by;
        if (game.find_move (out ax, out ay, out bx, out by)) hint = new int[] { ax, ay, bx, by };
        board.queue_draw ();
    }

    // ── the chain, link by link: what vanishes, then the fall ──

    private double now () { return get_monotonic_time () / 1000000.0; }

    private void begin () {
        busy = true;
        chain = 0;
        next_link ();
        last = now ();
        if (anim == 0) anim = board.add_tick_callback ((w, clock) => { animate (); return GLib.Source.CONTINUE; });
    }

    private void stop () {
        if (anim != 0) { board.remove_tick_callback (anim); anim = 0; }
    }

    private void next_link () {
        bool[] hit;
        int n = game.matches (out hit);
        vanish = hit;
        vanish_t = n > 0 ? 1 : 0;
        if (n == 0) {
            busy = false;
            stop ();
            if (!game.has_move ()) { game.fill (); best.label = "No moves were left, so here's a fresh board."; board.queue_draw (); return; }
            refresh ();
        }
    }

    private void animate () {
        double t = now ();
        double dt = double.min (0.05, t - last);
        last = t;
        if (vanish_t > 0) {
            vanish_t -= dt * 5;
            if (vanish_t <= 0) {
                int[] fell;
                game.settle (++chain, out fell);
                for (int i = 0; i < N * N; i++) drop[i] = fell[i];
                vanish = new bool[N * N];
                refresh ();
            }
        } else {
            bool moving = false;
            for (int i = 0; i < N * N; i++)
                if (drop[i] > 0) { drop[i] = double.max (0, drop[i] - dt * 14); if (drop[i] > 0) moving = true; }
            if (!moving) next_link ();
        }
        board.queue_draw ();
    }

    // ── clicking and dragging ──

    private bool cell_at (double px, double py, out int cx, out int cy) {
        cx = (int) Math.floor ((px - ox) / cell);
        cy = (int) Math.floor ((py - oy) / cell);
        return cx >= 0 && cy >= 0 && cx < N && cy < N;
    }

    private void attempt (int ax, int ay, int bx, int by) {
        hint = new int[0];
        if (game.try_swap (ax, ay, bx, by)) { sel_x = -1; begin (); }
        else {
            if (Gems.adjacent (ax, ay, bx, by)) sel_x = -1; else { sel_x = bx; sel_y = by; }
            shell_call ("PlaySound", new Variant ("(s)", "error"));
        }
        board.queue_draw ();
    }

    private void pressed (double x, double y) {
        int cx = 0, cy = 0;
        if (busy || !cell_at (x, y, out cx, out cy)) return;
        press_x = cx; press_y = cy;
        if (sel_x >= 0 && (sel_x != cx || sel_y != cy)) { attempt (sel_x, sel_y, cx, cy); press_x = -1; return; }
        if (sel_x == cx && sel_y == cy) sel_x = -1; else { sel_x = cx; sel_y = cy; }
        board.queue_draw ();
    }

    private void moved (double x, double y) {
        int cx = 0, cy = 0;
        if (busy || press_x < 0 || !cell_at (x, y, out cx, out cy) || (cx == press_x && cy == press_y)) return;
        if (Gems.adjacent (press_x, press_y, cx, cy)) { int px = press_x, py = press_y; press_x = -1; attempt (px, py, cx, cy); }
    }

    // ── drawing ──

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int w, int h) {
        cell = Math.floor (double.min (w - 24, h - 24) / N);
        double side = cell * N;
        ox = Math.floor ((w - side) / 2);
        oy = Math.floor ((h - side) / 2);
        bool dark = is_dark (area);
        colour (cr, dark ? "#1A1A22" : "#ECECF2");
        rounded (cr, ox, oy, side, side, 10);
        cr.fill ();
        cr.set_source_rgba (dark ? 1 : 0, dark ? 1 : 0, dark ? 1 : 0, 0.055);
        for (int x = 0; x < N; x++) for (int y = 0; y < N; y++) if ((x + y) % 2 == 0) cr.rectangle (ox + x * cell, oy + y * cell, cell, cell);
        cr.fill ();
        cr.save ();
        cr.rectangle (ox, oy, side, side);
        cr.clip ();
        for (int x = 0; x < N; x++)
            for (int y = 0; y < N; y++) {
                int k = game.board[x, y];
                if (k < 0) continue;
                double scale = vanish[x * N + y] ? double.max (0, vanish_t) : 1;
                gem (cr, k, ox + (x + 0.5) * cell, oy + (y + 0.5 - drop[x * N + y]) * cell, cell * 0.38 * scale, cell * 0.38, area.get_scale_factor ());
            }
        cr.restore ();
        cr.set_line_width (3);
        if (sel_x >= 0) {
            colour (cr, dark ? "#FFFFFF" : "#1A202C");
            rounded (cr, ox + sel_x * cell + 3, oy + sel_y * cell + 3, cell - 6, cell - 6, 8);
            cr.stroke ();
        }
        if (hint.length == 4) {
            colour (cr, "#D69E2E");
            rounded (cr, ox + hint[0] * cell + 3, oy + hint[1] * cell + 3, cell - 6, cell - 6, 8);
            cr.stroke ();
            rounded (cr, ox + hint[2] * cell + 3, oy + hint[3] * cell + 3, cell - 6, cell - 6, 8);
            cr.stroke ();
        }
    }

    /// The outline of each cut, at unit size, clockwise from the top: a princess cut (a square on its point), a round
    /// brilliant, an emerald cut, a trillion, a hexagon and a marquise, so a kind reads by its shape as well as its
    /// colour.
    private static double[] girdle (int kind) {
        double[] p = {};
        switch (kind) {
        case 0: p = ring (4, 1.05, 1.05, 0); break;
        case 1: p = ring (16, 1, 1, 0); break;
        case 2: {
            double w = 0.82, h = 1.0, k = 0.28;
            p = new double[] { -w + k, -h, w - k, -h, w, -h + k, w, h - k, w - k, h, -w + k, h, -w, h - k, -w, -h + k };
            break;
        }
        case 3: p = ring (3, 1.12, 1.12, 0.14); break;
        case 4: p = ring (6, 1, 1, 0); break;
        default:
            for (int i = 0; i < 16; i++) {
                double t = -Math.PI / 2 + i * Math.PI / 8;
                p += 0.62 * Math.cos (t) * Math.sqrt (Math.cos (t).abs ());
                p += 1.08 * Math.sin (t);
            }
            break;
        }
        return p;
    }

    private static double[] ring (int n, double rx, double ry, double dy) {
        double[] p = {};
        for (int i = 0; i < n; i++) {
            double a = -Math.PI / 2 + i * 2 * Math.PI / n;
            p += rx * Math.cos (a);
            p += ry * Math.sin (a) + dy;
        }
        return p;
    }

    private static void poly (Cairo.Context cr, double[] p, double scale = 1, double dx = 0, double dy = 0) {
        cr.move_to (p[0] * scale + dx, p[1] * scale + dy);
        for (int i = 2; i < p.length; i += 2) cr.line_to (p[i] * scale + dx, p[i + 1] * scale + dy);
        cr.close_path ();
    }

    /// The light, from the top left and in front: what the facets are shaded by.
    private const double LX = -0.42;
    private const double LY = -0.62;
    private const double LZ = 0.66;

    /// The stones drawn once at the size they're shown, one picture a kind, so a board of them moves smoothly.
    private static Cairo.ImageSurface?[] made = new Cairo.ImageSurface?[6];
    private static double made_r;
    private static int made_scale;

    /// A cut stone at (cx, cy), r across the middle: from the pictures above when it's whole, drawn afresh while it
    /// shrinks away.
    private static void gem (Cairo.Context cr, int kind, double cx, double cy, double r, double full_r, int dpi) {
        if (r <= 0.5) return;
        if (full_r != made_r || dpi != made_scale) { made = new Cairo.ImageSurface?[6]; made_r = full_r; made_scale = dpi; }
        if (made[kind] == null) {
            int px = (int) Math.ceil (full_r * 2.6 * dpi);
            var surface = new Cairo.ImageSurface (Cairo.Format.ARGB32, px, px);
            var c = new Cairo.Context (surface);
            c.translate (px / 2.0, px / 2.0);
            c.scale (full_r * dpi, full_r * dpi);
            stone (c, kind);
            made[kind] = surface;
        }
        double k = r / full_r;
        cr.save ();
        cr.translate (cx, cy);
        cr.scale (k / dpi, k / dpi);
        cr.set_source_surface (made[kind], -made[kind].get_width () / 2.0, -made[kind].get_height () / 2.0);
        cr.paint ();
        cr.restore ();
    }

    /// A colour of the stone, lighter (t > 0, towards white) or darker (t < 0), as Cairo stop values.
    private static void tone (string hex, double t, out double r, out double g, out double b) {
        var c = Gdk.RGBA ();
        c.parse (hex);
        r = c.red; g = c.green; b = c.blue;
        if (t > 0) { r += (1 - r) * t; g += (1 - g) * t; b += (1 - b) * t; }
        else { r *= 1 + t; g *= 1 + t; b *= 1 + t; }
    }

    /// How brightly a facet facing (nx, ny) and tilted by slope (0 flat, 1 steep) catches the light: diffuse light, a
    /// sharp highlight towards the eye, and light coming back out from the facets underneath.
    private static double lit (double nx, double ny, double slope, int seed) {
        double len = Math.sqrt (nx * nx + ny * ny);
        if (len > 0) { nx /= len; ny /= len; }
        double x = nx * slope, y = ny * slope, z = 1.0;
        double n = Math.sqrt (x * x + y * y + z * z);
        x /= n; y /= n; z /= n;
        double diffuse = double.max (0, x * LX + y * LY + z * LZ);
        // the light reflected about the facet, against the eye straight in front
        double d = x * LX + y * LY + z * LZ;
        double rz = 2 * d * z - LZ;
        double spec = Math.pow (double.max (0, rz), 24);
        // what the pavilion sends back: light and dark in turn, as a cut stone scatters it
        double back = ((seed * 7 + 3) % 5) / 4.0 - 0.5;
        return (diffuse - 0.5) * 1.45 + spec * 1.6 + back * 0.6;
    }

    private static void fan (Cairo.Context cr, double ax, double ay, double bx, double by, double cx, double cy) {
        cr.move_to (ax, ay); cr.line_to (bx, by); cr.line_to (cx, cy); cr.close_path ();
    }

    /// One cut stone at unit size: its shadow and the coloured light it throws, a body that deepens towards the
    /// edge, the crown's facets (star, bezel and upper girdle) each shaded by the light, the pavilion's reflections
    /// seen through the table, a soft highlight, the light coming out at the bottom right, and glints.
    private static void stone (Cairo.Context cr, int kind) {
        var col = PALETTE[kind];
        var g = girdle (kind);
        int n = g.length / 2;
        double ts = kind == 1 ? 0.55 : kind == 2 ? 0.5 : kind == 3 ? 0.42 : 0.52;
        double[] table = new double[g.length];
        for (int i = 0; i < n; i++) { table[i * 2] = g[i * 2] * ts; table[i * 2 + 1] = g[i * 2 + 1] * ts - 0.04; }
        double r, gr, b;
        cr.set_line_join (Cairo.LineJoin.ROUND);

        // the shadow, softened in layers, and the stone's colour thrown through it onto the board
        for (int i = 0; i < 4; i++) {
            cr.set_source_rgba (0, 0, 0, 0.09);
            poly (cr, g, 0.98 + i * 0.04, 0.06 + i * 0.015, 0.11 + i * 0.02);
            cr.fill ();
        }
        tone (col, 0.25, out r, out gr, out b);
        var pool = new Cairo.Pattern.radial (0.3, 0.42, 0, 0.3, 0.42, 1.05);
        pool.add_color_stop_rgba (0, r, gr, b, 0.45);
        pool.add_color_stop_rgba (1, r, gr, b, 0);
        cr.set_source (pool);
        cr.arc (0.3, 0.42, 1.05, 0, 2 * Math.PI);
        cr.fill ();

        // the body: bright in the middle, deep at the edge, where the light has gone furthest through the stone
        var body = new Cairo.Pattern.radial (0.1, 0.12, 0.05, 0, 0.05, 1.15);
        tone (col, 0.12, out r, out gr, out b); body.add_color_stop_rgb (0, r, gr, b);
        tone (col, -0.3, out r, out gr, out b); body.add_color_stop_rgb (0.55, r, gr, b);
        tone (col, -0.72, out r, out gr, out b); body.add_color_stop_rgb (1, r, gr, b);
        cr.set_source (body);
        poly (cr, g);
        cr.fill ();

        // the crown: each side of the table fans out to the girdle in five facets round a star point
        cr.set_line_width (0.012);
        for (int i = 0; i < n; i++) {
            int j = (i + 1) % n;
            double gix = g[i * 2], giy = g[i * 2 + 1], gjx = g[j * 2], gjy = g[j * 2 + 1];
            double tix = table[i * 2], tiy = table[i * 2 + 1], tjx = table[j * 2], tjy = table[j * 2 + 1];
            double gmx = (gix + gjx) / 2, gmy = (giy + gjy) / 2;
            double spx = ((tix + tjx) / 2 + gmx) / 2, spy = ((tiy + tjy) / 2 + gmy) / 2;
            double[,] tri = {
                { tix, tiy, tjx, tjy, spx, spy, 0.30 },    // the star
                { tjx, tjy, gjx, gjy, spx, spy, 0.62 },    // the bezel, in two
                { gix, giy, tix, tiy, spx, spy, 0.62 },
                { gjx, gjy, gmx, gmy, spx, spy, 0.95 },    // the upper girdle, in two
                { gmx, gmy, gix, giy, spx, spy, 0.95 }
            };
            for (int f = 0; f < 5; f++) {
                double mx = (tri[f, 0] + tri[f, 2] + tri[f, 4]) / 3, my = (tri[f, 1] + tri[f, 3] + tri[f, 5]) / 3;
                double t = lit (mx, my, tri[f, 6], i * 5 + f).clamp (-0.85, 0.9);
                tone (col, t, out r, out gr, out b);
                cr.set_source_rgba (r, gr, b, 0.94);
                fan (cr, tri[f, 0], tri[f, 1], tri[f, 2], tri[f, 3], tri[f, 4], tri[f, 5]);
                cr.fill_preserve ();
                cr.set_source_rgba (1, 1, 1, 0.06 + (t > 0.4 ? 0.22 : 0));
                cr.stroke ();
            }
        }

        // the table, and through it the pavilion's facets meeting at the culet
        double minx = 9, miny = 9, maxx = -9, maxy = -9;
        for (int i = 0; i < n; i++) {
            minx = double.min (minx, table[i * 2]); maxx = double.max (maxx, table[i * 2]);
            miny = double.min (miny, table[i * 2 + 1]); maxy = double.max (maxy, table[i * 2 + 1]);
        }
        var top = new Cairo.Pattern.linear (minx, miny, maxx, maxy);
        tone (col, 0.38, out r, out gr, out b); top.add_color_stop_rgb (0, r, gr, b);
        tone (col, -0.05, out r, out gr, out b); top.add_color_stop_rgb (0.55, r, gr, b);
        tone (col, -0.35, out r, out gr, out b); top.add_color_stop_rgb (1, r, gr, b);
        cr.set_source (top);
        poly (cr, table);
        cr.fill ();
        double cx0 = 0.04, cy0 = 0.02;
        for (int i = 0; i < n; i++) {
            int j = (i + 1) % n;
            double mx = (table[i * 2] + table[j * 2]) / 2, my = (table[i * 2 + 1] + table[j * 2 + 1]) / 2;
            fan (cr, cx0, cy0, table[i * 2], table[i * 2 + 1], mx, my);
            cr.set_source_rgba (0, 0, 0, i % 2 == 0 ? 0.34 : 0.1);
            cr.fill ();
            fan (cr, cx0, cy0, mx, my, table[j * 2], table[j * 2 + 1]);
            cr.set_source_rgba (1, 1, 1, i % 3 == 0 ? 0.3 : 0.06);
            cr.fill ();
        }
        tone (col, -0.45, out r, out gr, out b);
        cr.set_source_rgba (r, gr, b, 0.55);
        poly (cr, table, 0.32, cx0 * 0.68, cy0 * 0.68);
        cr.fill ();
        cr.set_source_rgba (1, 1, 1, 0.5);
        cr.set_line_width (0.022);
        poly (cr, table);
        cr.stroke ();
        if (kind == 2) {                              // the emerald cut's steps
            cr.set_source_rgba (1, 1, 1, 0.3);
            cr.set_line_width (0.018);
            poly (cr, table, 0.72, 0, -0.01);
            cr.stroke ();
            poly (cr, g, 0.78, 0, -0.03);
            cr.stroke ();
        }

        // inside the outline: a soft highlight at the top left, and the light coming back out at the bottom right
        cr.save ();
        poly (cr, g);
        cr.clip ();
        var shine = new Cairo.Pattern.radial (-0.38, -0.5, 0, -0.38, -0.5, 0.62);
        shine.add_color_stop_rgba (0, 1, 1, 1, 0.55);
        shine.add_color_stop_rgba (0.5, 1, 1, 1, 0.12);
        shine.add_color_stop_rgba (1, 1, 1, 1, 0);
        cr.set_source (shine);
        cr.paint ();
        tone (col, 0.55, out r, out gr, out b);
        var glow = new Cairo.Pattern.radial (0.42, 0.55, 0, 0.42, 0.55, 0.7);
        glow.add_color_stop_rgba (0, r, gr, b, 0.5);
        glow.add_color_stop_rgba (1, r, gr, b, 0);
        cr.set_source (glow);
        cr.paint ();
        cr.restore ();

        // the girdle's edge: dark, catching the light along the top left
        tone (col, -0.78, out r, out gr, out b);
        cr.set_source_rgb (r, gr, b);
        cr.set_line_width (0.04);
        poly (cr, g);
        cr.stroke ();
        cr.set_line_width (0.022);
        for (int i = 0; i < n; i++) {
            int j = (i + 1) % n;
            double mx = (g[i * 2] + g[j * 2]) / 2, my = (g[i * 2 + 1] + g[j * 2 + 1]) / 2;
            double len = Math.sqrt (mx * mx + my * my);
            double facing = len > 0 ? (mx * LX + my * LY) / len / Math.sqrt (LX * LX + LY * LY) : 0;
            if (facing <= 0.2) continue;
            cr.set_source_rgba (1, 1, 1, 0.65 * facing);
            cr.move_to (g[i * 2], g[i * 2 + 1]);
            cr.line_to (g[j * 2], g[j * 2 + 1]);
            cr.stroke ();
        }

        // glints: a star where the light strikes the table's corner, and a spark at the far side
        glint (cr, minx * 0.62, miny * 0.62 + 0.02, 0.3, 0.95);
        glint (cr, maxx * 0.8, maxy * 0.5 + 0.12, 0.13, 0.55);
    }

    /// A four-pointed sparkle with a glow round it.
    private static void glint (Cairo.Context cr, double x, double y, double s, double alpha) {
        var halo = new Cairo.Pattern.radial (x, y, 0, x, y, s * 0.6);
        halo.add_color_stop_rgba (0, 1, 1, 1, alpha * 0.8);
        halo.add_color_stop_rgba (1, 1, 1, 1, 0);
        cr.set_source (halo);
        cr.arc (x, y, s * 0.6, 0, 2 * Math.PI);
        cr.fill ();
        cr.set_source_rgba (1, 1, 1, alpha);
        double w = s * 0.09;
        cr.move_to (x, y - s); cr.line_to (x + w, y - w); cr.line_to (x + s, y); cr.line_to (x + w, y + w);
        cr.line_to (x, y + s); cr.line_to (x - w, y + w); cr.line_to (x - s, y); cr.line_to (x - w, y - w);
        cr.close_path ();
        cr.fill ();
    }
}

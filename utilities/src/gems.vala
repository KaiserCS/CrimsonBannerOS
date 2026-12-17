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
        child = root;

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
                gem (cr, k, ox + (x + 0.5) * cell, oy + (y + 0.5 - drop[x * N + y]) * cell, cell * 0.38 * scale);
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

    private static void shade (Cairo.Context cr, string hex, double t, double alpha = 1) {
        var c = Gdk.RGBA ();
        c.parse (hex);
        double r = c.red, g = c.green, b = c.blue;
        if (t > 0) { r += (1 - r) * t; g += (1 - g) * t; b += (1 - b) * t; }
        else { r *= 1 + t; g *= 1 + t; b *= 1 + t; }
        cr.set_source_rgba (r, g, b, alpha);
    }

    /// A cut stone: its crown's facets shaded by how they face a light at the top left, the table on top, a glint.
    private static void gem (Cairo.Context cr, int kind, double cx, double cy, double r) {
        if (r <= 0.5) return;
        var col = PALETTE[kind];
        var g = girdle (kind);
        int n = g.length / 2;
        double ts = kind == 1 ? 0.55 : kind == 2 ? 0.5 : kind == 3 ? 0.42 : 0.52;
        double[] table = new double[g.length];
        for (int i = 0; i < n; i++) { table[i * 2] = g[i * 2] * ts; table[i * 2 + 1] = g[i * 2 + 1] * ts - 0.04; }
        cr.save ();
        cr.translate (cx, cy);
        cr.scale (r, r);
        cr.set_line_join (Cairo.LineJoin.ROUND);
        // a soft shadow, then the body
        cr.set_source_rgba (0, 0, 0, 0.27);
        poly (cr, g, 1.02, 0.05, 0.08);
        cr.fill ();
        shade (cr, col, -0.45);
        poly (cr, g);
        cr.fill ();
        // the crown's facets
        cr.set_line_width (0.025);
        for (int i = 0; i < n; i++) {
            int j = (i + 1) % n;
            double mx = (g[i * 2] + g[j * 2]) / 2, my = (g[i * 2 + 1] + g[j * 2 + 1]) / 2;
            double len = Math.sqrt (mx * mx + my * my);
            double face = len > 0 ? (mx * -0.55 + my * -0.83) / len : 0;
            double t = (0.5 + 0.5 * face + (i % 2 == 0 ? 0.06 : -0.06)).clamp (0, 1);
            shade (cr, col, t > 0.5 ? (t - 0.5) * 0.9 : -(0.5 - t) * 0.9);
            cr.move_to (g[i * 2], g[i * 2 + 1]);
            cr.line_to (g[j * 2], g[j * 2 + 1]);
            cr.line_to (table[j * 2], table[j * 2 + 1]);
            cr.line_to (table[i * 2], table[i * 2 + 1]);
            cr.close_path ();
            cr.fill_preserve ();
            cr.set_source_rgba (1, 1, 1, 0.27);
            cr.stroke ();
        }
        // the table, brighter towards the light
        double minx = 9, miny = 9, maxx = -9, maxy = -9;
        for (int i = 0; i < n; i++) {
            minx = double.min (minx, table[i * 2]); maxx = double.max (maxx, table[i * 2]);
            miny = double.min (miny, table[i * 2 + 1]); maxy = double.max (maxy, table[i * 2 + 1]);
        }
        var c = Gdk.RGBA ();
        c.parse (col);
        var grad = new Cairo.Pattern.linear (minx + (maxx - minx) * 0.1, miny, minx + (maxx - minx) * 0.9, maxy);
        grad.add_color_stop_rgb (0, c.red + (1 - c.red) * 0.42, c.green + (1 - c.green) * 0.42, c.blue + (1 - c.blue) * 0.42);
        grad.add_color_stop_rgb (0.6, c.red + (1 - c.red) * 0.08, c.green + (1 - c.green) * 0.08, c.blue + (1 - c.blue) * 0.08);
        grad.add_color_stop_rgb (1, c.red, c.green, c.blue);
        cr.set_source (grad);
        poly (cr, table);
        cr.fill_preserve ();
        cr.set_source_rgba (1, 1, 1, 0.43);
        cr.set_line_width (0.03);
        cr.stroke ();
        if (kind == 2) {                              // the emerald cut's steps
            cr.set_source_rgba (1, 1, 1, 0.31);
            cr.set_line_width (0.025);
            poly (cr, table, 0.62, 0, -0.015);
            cr.stroke ();
        }
        // the girdle's edge, and a glint where the light strikes
        shade (cr, col, -0.65);
        cr.set_line_width (0.045);
        poly (cr, g);
        cr.stroke ();
        double gx = minx * 0.45 - 0.02, gy = miny * 0.45 + 0.02, s = 0.12;
        cr.set_source_rgba (1, 1, 1, 0.75);
        cr.move_to (gx, gy - s); cr.line_to (gx + s * 0.18, gy - s * 0.18); cr.line_to (gx + s, gy); cr.line_to (gx + s * 0.18, gy + s * 0.18);
        cr.line_to (gx, gy + s); cr.line_to (gx - s * 0.18, gy + s * 0.18); cr.line_to (gx - s, gy); cr.line_to (gx - s * 0.18, gy - s * 0.18);
        cr.close_path ();
        cr.fill ();
        cr.restore ();
    }
}

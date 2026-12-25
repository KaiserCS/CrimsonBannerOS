// SPDX-License-Identifier: GPL-3.0-or-later
// Mahjongg solitaire: take the tiles away in matching pairs. A tile can be taken when nothing lies on it and one of
// its long sides is open. H shows a pair, Ctrl+Z takes one back, F2 deals a new board. The tile sets are GNOME
// Mahjongg's (GPL; utilities/data/mahjongg/README.md), or Crimson Banner's own drawn tiles ("Classic").
using Utility;
using Games;

int main (string[] args) {
    return Utility.run ("org.redstaros.Mahjongg", args, (app, sample) => new MahjonggWindow (app, sample));
}

class MahjonggWindow : Gtk.ApplicationWindow {
    private const string[] SETS = { "Smooth", "Postmodern", "Educational", "Classic" };
    private Mahjongg game = new Mahjongg ();
    private Scores scores = new Scores ();
    private bool counted;
    private Gtk.DrawingArea board = new Gtk.DrawingArea ();
    private Gtk.Label status = new Gtk.Label ("");
    private Gtk.DropDown set_box = choice (SETS, 140);
    private Cairo.ImageSurface?[] sheets = new Cairo.ImageSurface?[3];
    private Tile? selected;
    private Tile? hint_a;
    private Tile? hint_b;
    // what a click hits: the tiles' faces as drawn, in drawing order
    private Tile[] hit_tiles = {};
    private double[] hit_rects = {};

    public MahjonggWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Mahjongg");
        set_default_size (1000, 720);
        var chosen = scores.text ("MahjonggTheme", "Smooth");
        for (int i = 0; i < SETS.length; i++) if (SETS[i] == chosen) set_box.selected = (uint) i;

        var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        bar.add_css_class ("game-bar");
        var deal = game_key ("New board", true);
        deal.tooltip_text = "F2";
        deal.clicked.connect (new_game);
        var hint = game_key ("Hint");
        hint.tooltip_text = "H";
        hint.clicked.connect (show_hint);
        var undo = game_key ("Undo");
        undo.tooltip_text = "Ctrl+Z";
        undo.clicked.connect (() => { game.undo (); changed (); });
        var shuffle = game_key ("Shuffle");
        shuffle.tooltip_text = "Deal the tiles that are left again";
        shuffle.clicked.connect (() => { game.shuffle (); changed (); });
        set_box.tooltip_text = "Tiles";
        set_box.focusable = false;
        set_box.notify["selected"].connect (() => { scores.put_text ("MahjonggTheme", SETS[set_box.selected]); board.queue_draw (); });
        status.add_css_class ("caption");
        status.margin_start = 6;
        status.ellipsize = Pango.EllipsizeMode.END;
        bar.append (deal); bar.append (hint); bar.append (undo); bar.append (shuffle); bar.append (set_box); bar.append (status);
        root.append (bar);
        board.hexpand = true;
        board.vexpand = true;
        board.set_draw_func (draw);
        board.add_css_class ("game-baize");
        root.append (board);
        child = Crimson.glass_page (this, root, bar);

        var click = new Gtk.GestureClick ();
        click.pressed.connect ((n, x, y) => clicked (x, y));
        board.add_controller (click);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if (k == Gdk.Key.F2) new_game ();
            else if (k == Gdk.Key.h || k == Gdk.Key.H) show_hint ();
            else if ((k == Gdk.Key.z || k == Gdk.Key.Z) && (m & Gdk.ModifierType.CONTROL_MASK) != 0) { game.undo (); changed (); }
            else return false;
            return true;
        });
        ((Gtk.Widget) this).add_controller (keys);

        if (sample) {
            game = new Mahjongg (11);
            for (int i = 0; i < 14; i++) { Tile? a, b; if (game.hint (out a, out b)) game.try_remove (a, b); }
            Tile? a, b;
            if (game.hint (out a, out b)) selected = a;
        }
        changed ();
    }

    private void new_game () {
        game = new Mahjongg ();
        counted = false;
        selected = null; hint_a = null; hint_b = null;
        changed ();
    }

    private void show_hint () {
        Tile? a, b;
        game.hint (out a, out b);
        hint_a = a; hint_b = b;
        board.queue_draw ();
    }

    private void changed () {
        if (game.won) {
            if (!counted) { counted = true; scores.increment ("MahjonggWins"); }
            status.label = "Cleared! Boards won: %d. F2 for a new one.".printf (scores.number ("MahjonggWins"));
        } else status.label = "%d tiles left".printf (game.left) + (game.has_move () ? "" : "  ·  no pairs are free: Shuffle or Undo");
        board.queue_draw ();
    }

    private void clicked (double px, double py) {
        Tile? hit = null;
        for (int i = hit_tiles.length - 1; i >= 0; i--) {         // the topmost: drawn last
            double x = hit_rects[i * 4], y = hit_rects[i * 4 + 1], w = hit_rects[i * 4 + 2], h = hit_rects[i * 4 + 3];
            if (px >= x && px < x + w && py >= y && py < y + h && !hit_tiles[i].removed) { hit = hit_tiles[i]; break; }
        }
        hint_a = null; hint_b = null;
        if (hit == null || !game.is_free (hit)) { selected = null; board.queue_draw (); return; }
        if (selected == null || selected == hit) { selected = selected == hit ? null : hit; board.queue_draw (); return; }
        if (game.try_remove (selected, hit)) { selected = null; changed (); }
        else { selected = hit; board.queue_draw (); }
    }

    // ── drawing ──

    private Cairo.ImageSurface? sheet (int i) {
        if (sheets[i] == null) sheets[i] = resource_surface ("/org/redstaros/utilities/mahjongg/%s.png".printf (SETS[i].down ()));
        return sheets[i];
    }

    /// Tiles in drawing order: layer by layer; within one, right to left and top to bottom, so a tile's depth (drawn
    /// on its left and below) doesn't cover its neighbour's face.
    private Tile[] in_order (bool right_to_left) {
        var list = new GenericArray<Tile> ();
        foreach (var t in game.tiles) if (!t.removed) list.add (t);
        if (right_to_left) list.sort ((a, b) => a.layer != b.layer ? a.layer - b.layer : a.x != b.x ? b.x - a.x : a.y - b.y);
        else list.sort ((a, b) => a.layer != b.layer ? a.layer - b.layer : a.y != b.y ? a.y - b.y : a.x - b.x);
        return list.data;
    }

    private void remember (Tile t, double x, double y, double w, double h) {
        hit_tiles += t;
        hit_rects += x; hit_rects += y; hit_rects += w; hit_rects += h;
    }

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int W, int H) {
        hit_tiles = new Tile[0];
        hit_rects = new double[0];
        int which = (int) set_box.selected;
        var s = which < 3 ? sheet (which) : null;
        if (s == null) { draw_classic (area, cr, W, H); return; }

        // GNOME Mahjongg's geometry: a picture is the tile plus 1/7 of its width and 1/10 of its height for the
        // depth; each layer up moves the tiles right by that 1/7 and up by that 1/10
        double cell_w = s.get_width () / 43.0, cell_h = s.get_height () / 2.0;
        double aspect = cell_h / cell_w;
        double tallness = 8 / 7.0 * aspect * 10 / 11.0;
        double tile_w = double.max (16, double.min ((W - 40) / (12 + 3 / 7.0), (H - 40) / (7.3 * tallness)));
        double pat_w = tile_w * 8 / 7.0, pat_h = pat_w * aspect, tile_h = pat_h * 10 / 11.0;
        double off_x = tile_w / 7, off_y = tile_h / 10;
        double board_w = 12 * tile_w + off_x * 3, board_h = 7 * tile_h + off_y * 3;
        double ox = (W - board_w) / 2, oy = (H - board_h) / 2 + off_y * 2;
        double scale = pat_w / cell_w;
        foreach (var t in in_order (true)) {
            double x = ox + t.x * tile_w / 2 + t.layer * off_x, y = oy + t.y * tile_h / 2 - t.layer * off_y;
            bool lit = t == selected || t == hint_a || t == hint_b;
            int idx = Mahjongg.sheet_index (t.face);
            cr.save ();
            cr.rectangle (x, y, pat_w, pat_h);
            cr.clip ();
            cr.translate (x, y);
            cr.scale (scale, scale);
            cr.set_source_surface (s, -idx * cell_w, lit ? -cell_h : 0);
            cr.get_source ().set_filter (Cairo.Filter.GOOD);
            cr.paint ();
            cr.restore ();
            remember (t, x + off_x, y, tile_w, tile_h);           // the face, without the depth
        }
    }

    // Crimson Banner's own tiles: suits (dots, bamboo, characters 1–9), winds and dragons, drawn
    private static void face_of (int f, out string big, out string small, out string ink) {
        if (f < 27) {
            int suit = f / 9;
            big = (f % 9 + 1).to_string ();
            small = suit == 0 ? "●" : suit == 1 ? "‖" : "✶";
            ink = suit == 0 ? "#2B6CB0" : suit == 1 ? "#2F855A" : "#C8102E";
            return;
        }
        string[] bigs = { "E", "S", "W", "N", "◆", "◆", "◇" };
        string[] smalls = { "wind", "wind", "wind", "wind", "red", "green", "white" };
        string[] inks = { "#2D3748", "#2D3748", "#2D3748", "#2D3748", "#C8102E", "#2F855A", "#4A5568" };
        int i = (f - 27).clamp (0, 6);
        big = bigs[i]; small = smalls[i]; ink = inks[i];
    }

    private void text_at (Gtk.Widget w, Cairo.Context cr, string text, double cx, double top, double size) {
        var layout = w.create_pango_layout (text);
        var font = new Pango.FontDescription ();
        font.set_absolute_size (size * Pango.SCALE);
        font.set_weight (Pango.Weight.BOLD);
        layout.set_font_description (font);
        int tw, th;
        layout.get_pixel_size (out tw, out th);
        cr.move_to (cx - tw / 2.0, top);
        Pango.cairo_show_layout (cr, layout);
    }

    private void draw_classic (Gtk.DrawingArea area, Cairo.Context cr, int W, int H) {
        double u = double.max (8, double.min ((W - 40) / 25.0, (H - 40) / 15.0 / 1.3));
        double tw = 2 * u, th = 2 * u * 1.3, lift = u * 0.35;
        double ox = (W - 24 * u) / 2, oy = (H - 14 * u * 1.3) / 2;
        foreach (var t in in_order (false)) {
            double x = ox + t.x * u - t.layer * lift + 1, y = oy + t.y * u * 1.3 - t.layer * lift + 1;
            double w = tw - 4, h = th - 4;
            colour (cr, "#C9B98F");
            rounded (cr, x + lift * 0.8, y + lift * 0.8, w, h, 4);
            cr.fill ();
            colour (cr, "#FBF7EC");
            rounded (cr, x, y, w, h, 4);
            cr.fill_preserve ();
            colour (cr, "#8A7A55");
            cr.set_line_width (1);
            cr.stroke ();
            string big, small, ink;
            face_of (t.face, out big, out small, out ink);
            colour (cr, ink);
            text_at (area, cr, big, x + w / 2, y + h * 0.1, th * 0.38);
            text_at (area, cr, small, x + w / 2, y + h * 0.6, th * 0.17);
            if (!game.is_free (t)) { cr.set_source_rgba (0, 0, 0, 0.18); rounded (cr, x, y, w, h, 4); cr.fill (); }
            if (t == selected || t == hint_a || t == hint_b) {
                colour (cr, t == selected ? Crimson.Theme.accent : "#D69E2E");
                cr.set_line_width (3);
                rounded (cr, x, y, w, h, 4);
                cr.stroke ();
            }
            remember (t, x, y, w, h);
        }
    }
}

// SPDX-License-Identifier: GPL-3.0-or-later
// Blocks: the falling-blocks puzzle. Left/Right move, Up or X turns, Z turns back, Down drops faster, Space drops,
// M toggles music, P pauses, F2 starts again. It pauses when the window loses focus.
using Utility;
using Games;

int main (string[] args) {
    return Utility.run ("org.redstaros.Blocks", args, (app, sample) => new BlocksWindow (app, sample));
}

class BlocksWindow : Gtk.ApplicationWindow {
    private Blocks game = new Blocks ();
    private Scores scores = new Scores ();
    private Gtk.DrawingArea well = new Gtk.DrawingArea ();
    private Gtk.DrawingArea next = new Gtk.DrawingArea ();
    private Gtk.Label score = new Gtk.Label ("0");
    private Gtk.Label level = new Gtk.Label ("");
    private Gtk.Label lines = new Gtk.Label ("");
    private Gtk.DrawingArea progress = new Gtk.DrawingArea ();
    private Gtk.Button pause = game_key ("Pause", true);
    private Gtk.Button music = game_key ("♫  Music off");
    private Gtk.MediaFile? track;
    private bool music_on;
    private Gtk.Label best = new Gtk.Label ("");
    private bool paused;
    private bool down;
    private double last_step;
    private double flash_until;

    public BlocksWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Blocks");
        set_default_size (600, 720);

        var root = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        well.hexpand = true;
        well.vexpand = true;
        well.set_draw_func (draw_well);
        var case_ = cabinet (well);
        case_.margin_start = 12; case_.margin_end = 12; case_.margin_top = 12; case_.margin_bottom = 12;
        Crimson.glass_window (this);
        root.append (Crimson.deck_sheet (case_));

        var side = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        side.width_request = 184;
        side.hexpand = false;
        well.width_request = 180;
        Crimson.on_glass (side);
        side.margin_start = 8; side.margin_end = 16; side.margin_top = 16; side.margin_bottom = 16;
        side.append (score_lcd ("Score", score));
        side.append (row ("Best", best));
        side.append (row ("Level", level));
        side.append (row ("Lines", lines));
        progress.height_request = 6;
        progress.set_draw_func ((area, cr, w, h) => {
            double step = w / 10.0;
            for (int i = 0; i < 10; i++) {
                if (i < game.lines % 10) colour (cr, "#29BD96");
                else cr.set_source_rgba (0.5, 0.5, 0.55, 0.35);
                rounded (cr, i * step, 0, step - 3, h, 2);
                cr.fill ();
            }
        });
        progress.tooltip_text = "Lines toward the next level";
        side.append (progress);

        var preview = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        preview.margin_top = 6;

        var title = Crimson.kicker ("Next piece");
        title.margin_bottom = 6;
        title.margin_top = 6;
        preview.append (title);
        next.height_request = 88;
        next.set_draw_func (draw_next);
        var display = cabinet (next);
        display.hexpand = false;
        display.vexpand = false;
        preview.append (display);
        side.append (preview);

        pause.margin_top = 6;
        pause.clicked.connect (toggle_pause);
        side.append (pause);
        var again = game_key ("New game");
        again.clicked.connect (new_game);
        side.append (again);
        music.tooltip_text = "Smuglyanka · 8-bit (M)";
        music.clicked.connect (toggle_music);
        side.append (music);

        var help = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        help.vexpand = true;
        help.valign = Gtk.Align.END;
        help.margin_top = 6;
        help.append (row ("Move", new Gtk.Label ("←  →")));
        help.append (row ("Turn", new Gtk.Label ("↑  /  X  /  Z")));
        help.append (row ("Fall faster", new Gtk.Label ("↓")));
        help.append (row ("Drop", new Gtk.Label ("Space")));
        help.append (row ("Pause", new Gtk.Label ("P")));
        help.append (row ("New game", new Gtk.Label ("F2")));
        help.append (row ("Music", new Gtk.Label ("M")));
        side.append (help);
        root.append (side);
        child = root;

        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect (on_key);
        keys.key_released.connect ((kv, c, m) => { if (kv == Gdk.Key.Down) down = false; });
        ((Gtk.Widget) this).add_controller (keys);
        notify["is-active"].connect (() => { if (!is_active && !paused && !game.over) toggle_pause (); });
        well.add_tick_callback ((w, clock) => { tick (); return GLib.Source.CONTINUE; });

        if (sample) {
            game = new Blocks (7);
            for (int i = 0; i < 9; i++) {
                for (int m = 0; m < (i % 5); m++) game.move (i % 2 == 0 ? -1 : 1);
                if (i % 3 == 0) game.rotate (1);
                game.hard_drop ();
            }
            for (int i = 0; i < 6; i++) game.step ();
        }
        last_step = now ();
        refresh ();
    }

    private static Gtk.Box row (string name, Gtk.Label value) {
        var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var label = Crimson.muted (name);
        label.hexpand = true;
        label.xalign = 0;
        box.append (label);
        value.add_css_class ("heading");
        box.append (value);
        return box;
    }

    private void toggle_music () {
        if (track == null) {
            track = Gtk.MediaFile.for_resource ("/org/redstaros/blocks/smuglyanka-8bit.mp3");
            track.loop = true;
            track.volume = 0.5;
            track.notify["error"].connect (sync_music);
        }
        music_on = !music_on;
        sync_music ();
    }

    private void sync_music () {
        if (track == null) return;
        if (track.error != null) {
            music.label = "Music unavailable";
            music.tooltip_text = track.error.message;
            music.sensitive = false;
            return;
        }
        music.label = music_on ? "♫  Music on" : "♫  Music off";
        track.playing = music_on && !paused && !game.over;
    }

    private double now () { return get_monotonic_time () / 1000000.0; }

    private void new_game () {
        game = new Blocks ();
        paused = false;
        down = false;
        sync_music ();
        last_step = now ();
        refresh ();
    }

    private void toggle_pause () {
        if (game.over) return;
        paused = !paused;
        down = false;
        sync_music ();
        last_step = now ();
        refresh ();
    }

    private void tick () {
        if (now () < flash_until + 0.05) well.queue_draw ();
        if (paused || game.over) return;
        double step = down ? double.min (0.05, game.step_seconds) : game.step_seconds;
        if (now () - last_step < step) return;
        last_step = now ();
        game.step (down);
        landed ();
        refresh ();
    }

    private void landed () {
        if (game.last_cleared > 0) { flash_until = now () + 0.18; game.last_cleared = 0; }
        if (game.over) {
            sync_music ();
            scores.best ("BlocksBest", game.score);
        }
    }

    private bool on_key (uint key, uint code, Gdk.ModifierType mods) {
        if (key == Gdk.Key.m || key == Gdk.Key.M) { toggle_music (); return true; }
        if (key == Gdk.Key.F2) { new_game (); return true; }
        if (key == Gdk.Key.p || key == Gdk.Key.P || key == Gdk.Key.Escape) { toggle_pause (); return true; }
        if (paused || game.over) return false;
        switch (key) {
        case Gdk.Key.Left: game.move (-1); break;
        case Gdk.Key.Right: game.move (1); break;
        case Gdk.Key.Up: case Gdk.Key.x: case Gdk.Key.X: game.rotate (1); break;
        case Gdk.Key.z: case Gdk.Key.Z: game.rotate (-1); break;
        case Gdk.Key.Down: down = true; break;
        case Gdk.Key.space: game.hard_drop (); last_step = now (); landed (); break;
        default: return false;
        }
        refresh ();
        return true;
    }

    private void refresh () {
        score.label = grouped (game.score);
        level.label = game.level.to_string ();
        lines.label = game.lines.to_string ();
        progress.queue_draw ();
        pause.sensitive = !game.over;
        pause.label = paused ? "Resume" : "Pause";
        pause.tooltip_text = pause.label + " (P)";
        best.label = grouped (int.max (scores.number ("BlocksBest"), game.score));
        well.queue_draw ();
        next.queue_draw ();
    }

    // ── drawing ──

    private static void block (Cairo.Context cr, double x, double y, double cell, string hex, double alpha = 1) {
        colour (cr, hex, alpha);
        double size = cell - 2;
        rounded (cr, x + 1, y + 1, size, size, 5);
        if (alpha < 1) {
            cr.fill_preserve ();
            colour (cr, hex, 0.8);
            cr.set_line_width (1.5);
            cr.stroke ();
            return;
        }
        cr.fill ();
        var bevel = new Cairo.Pattern.linear (x, y, x, y + cell);
        bevel.add_color_stop_rgba (0, 1, 1, 1, 0.6);
        bevel.add_color_stop_rgba (0.16, 1, 1, 1, 0.12);
        bevel.add_color_stop_rgba (0.78, 0, 0, 0, 0.04);
        bevel.add_color_stop_rgba (0.85, 0, 0, 0, 0.24);
        bevel.add_color_stop_rgba (1, 0, 0, 0, 0.37);
        cr.set_source (bevel);
        rounded (cr, x + 1, y + 1, size, size, 5);
        cr.fill ();
    }

    private void draw_well (Gtk.DrawingArea area, Cairo.Context cr, int w, int h) {
        double cell = Math.floor (double.min (w / (double) Blocks.COLS, h / (double) Blocks.ROWS));
        double ww = cell * Blocks.COLS, wh = cell * Blocks.ROWS;
        double ox = Math.floor ((w - ww) / 2), oy = Math.floor ((h - wh) / 2);
        colour (cr, "#10192E");
        rounded (cr, ox, oy, ww, wh, 6);
        cr.fill ();
        colour (cr, "#21304B");
        cr.set_line_width (1);
        for (int x = 1; x < Blocks.COLS; x++) { cr.move_to (ox + x * cell + 0.5, oy); cr.line_to (ox + x * cell + 0.5, oy + wh); }
        for (int y = 1; y < Blocks.ROWS; y++) { cr.move_to (ox, oy + y * cell + 0.5); cr.line_to (ox + ww, oy + y * cell + 0.5); }
        cr.stroke ();

        for (int x = 0; x < Blocks.COLS; x++)
            for (int y = 0; y < Blocks.ROWS; y++) {
                int k = game.well[x, y];
                if (k > 0) block (cr, ox + x * cell, oy + y * cell, cell, Blocks.COLOURS[k - 1]);
            }
        if (!game.over) {
            int gy = game.ghost_y ();
            for (int i = 0; i < 4; i++) {
                int cx, cy;
                Blocks.cell (game.piece, game.rotation, i, out cx, out cy);
                if (gy + cy >= 0) block (cr, ox + (game.x + cx) * cell, oy + (gy + cy) * cell, cell, Blocks.COLOURS[game.piece], 0.22);
            }
            for (int i = 0; i < 4; i++) {
                int cx, cy;
                Blocks.cell (game.piece, game.rotation, i, out cx, out cy);
                if (game.y + cy >= 0) block (cr, ox + (game.x + cx) * cell, oy + (game.y + cy) * cell, cell, Blocks.COLOURS[game.piece]);
            }
        }
        if (now () < flash_until) {
            cr.set_source_rgba (1, 1, 1, 0.2);
            rounded (cr, ox, oy, ww, wh, 6);
            cr.fill ();
        }
        string? text = game.over ? "Game over\n%s points\nF2 to play again".printf (grouped (game.score))
                     : paused ? "Paused\nP to carry on" : null;
        if (text != null) {
            cr.set_source_rgba (10 / 255.0, 10 / 255.0, 14 / 255.0, 0.67);
            rounded (cr, ox, oy, ww, wh, 6);
            cr.fill ();
            over_board (area, cr, text, ox, oy, ww, wh, 22, false);
        }
    }

    private void draw_next (Gtk.DrawingArea area, Cairo.Context cr, int w, int h) {
        double cell = double.min (w / 4.5, h / 2.5);
        int min_x = 9, max_x = -9, min_y = 9, max_y = -9;
        for (int i = 0; i < 4; i++) {
            int cx, cy;
            Blocks.cell (game.next, 0, i, out cx, out cy);
            min_x = int.min (min_x, cx); max_x = int.max (max_x, cx); min_y = int.min (min_y, cy); max_y = int.max (max_y, cy);
        }
        double ox = (w - (max_x - min_x + 1) * cell) / 2 - min_x * cell, oy = (h - (max_y - min_y + 1) * cell) / 2 - min_y * cell;
        for (int i = 0; i < 4; i++) {
            int cx, cy;
            Blocks.cell (game.next, 0, i, out cx, out cy);
            block (cr, ox + cx * cell, oy + cy * cell, cell, Blocks.COLOURS[game.next]);
        }
    }
}

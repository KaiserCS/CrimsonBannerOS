// SPDX-License-Identifier: GPL-3.0-or-later
using Games;

int main (string[] args) {
    return Utility.run ("org.redstaros.Breaker", args, (app, sample) => new BreakerWindow (app, sample));
}

class BreakerWindow : Gtk.ApplicationWindow {
    private Breaker b = new Breaker ();
    private BreakerArt art = new BreakerArt ();
    private Gtk.DrawingArea field = new Gtk.DrawingArea ();
    private Gtk.Label score = new Gtk.Label ("");
    private Gtk.Label level = new Gtk.Label ("");
    private Gtk.Label lives = new Gtk.Label ("");
    private Gtk.Button pause = game_key ("Pause");
    private Scores scores = new Scores ();
    private Gtk.Label status = new Gtk.Label ("");
    private Gtk.Label hint = new Gtk.Label ("");
    private bool left;
    private bool right;
    private bool sample;
    private uint tick;
    private int64 last;

    public BreakerWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Brick Breaker");
        this.sample = sample;
        set_default_size (1000, 784);
        var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        bar.add_css_class ("game-bar");
        var start = game_key ("New game", true);
        start.tooltip_text = "New game (F1)";
        start.clicked.connect (reset);
        bar.append (start);
        pause.clicked.connect (toggle);
        pause.tooltip_text = "Pause or resume (P)";
        bar.append (pause);
        var title_label = new Gtk.Label ("Brick Breaker");
        title_label.hexpand = true;
        title_label.set_markup ("<big><b>Brick Breaker</b></big>");
        bar.append (title_label);
        bar.append (score_lcd ("Score", score));
        bar.append (score_lcd ("Level", level));
        bar.append (score_lcd ("Lives", lives));
        root.append (bar);
        field.set_size_request (420, 280);
        field.update_property (Gtk.AccessibleProperty.LABEL, "Brick Breaker playfield", -1);
        field.set_draw_func (draw);
        field.hexpand = field.vexpand = true;
        var frame = new Gtk.AspectFrame (0.5f, 0.5f, 1.49f, false);
        frame.child = cabinet (field);
        frame.vexpand = true;
        frame.margin_start = frame.margin_end = frame.margin_top = 12;
        root.append (frame);
        status.margin_top = 8;
        status.wrap = true;
        root.append (status);
        hint.margin_top = 4;
        hint.margin_bottom = 8;
        hint.wrap = true;
        root.append (hint);
        child = Crimson.glass_page (this, root, bar);

        var mouse = new Gtk.EventControllerMotion ();
        mouse.motion.connect ((x, y) => {
            if (sample) return;
            b.move_to (x * Breaker.WIDTH / field.get_width ());
            field.queue_draw ();
        });
        field.add_controller (mouse);
        var click = new Gtk.GestureClick ();
        click.pressed.connect (() => { action (); });
        field.add_controller (click);
        var keys = new Gtk.EventControllerKey ();
        keys.set_propagation_phase (Gtk.PropagationPhase.CAPTURE);
        keys.key_pressed.connect ((key, code, mods) => {
            switch (key) {
                case Gdk.Key.Left: left = true; break;
                case Gdk.Key.Right: right = true; break;
                case Gdk.Key.space: action (); break;
                case Gdk.Key.p: case Gdk.Key.P: toggle (); break;
                case Gdk.Key.F1: reset (); break;
                case Gdk.Key.Escape: close (); break;
                default: return false;
            }
            animate ();
            return true;
        });
        keys.key_released.connect ((key, code, mods) => {
            if (key == Gdk.Key.Left) left = false;
            if (key == Gdk.Key.Right) right = false;
        });
        ((Gtk.Widget) this).add_controller (keys);
        notify["is-active"].connect (() => {
            if (is_active) return;
            left = right = false;
            if (!this.sample && b.phase == Breaker.Phase.PLAYING) toggle ();
        });
        close_request.connect (() => {
            save_best ();
            if (tick != 0) field.remove_tick_callback (tick);
            return false;
        });
        if (sample) preview ();
        refresh ();
    }

    private void preview () {
        b.level = 5;
        b.combo = 3;
        b.drop = Breaker.Bonus.WIDE;
        b.drop_x = 365;
        b.drop_y = 385;
        b.shield = true;
        b.lives = 2;
        b.score = 2480;
        b.move_to (330);
        b.serve ();
        b.x = 567;
        b.y = 455;
        foreach (int i in new int[] { 40, 41, 51, 52, 53, 55, 64, 65, 68, 75, 76, 77, 78, 79 }) {
            b.bricks[i] = false;
            b.left--;
        }
        b.last_hit = 79;
        b.flash = 0.12;
    }

    private void save_best () {
        if (!sample && b.score > scores.number ("BreakerBest")) scores.best ("BreakerBest", b.score);
    }

    private void reset () {
        save_best ();
        sample = false;
        b = new Breaker ();
        refresh ();
    }

    private void action () {
        if (b.phase == Breaker.Phase.OVER) reset ();
        if (b.phase == Breaker.Phase.PAUSED) b.pause ();
        else b.serve ();
        refresh ();
        animate ();
    }

    private void toggle () {
        b.pause ();
        refresh ();
        animate ();
    }

    private void animate () {
        if (tick != 0 || sample) return;
        last = 0;
        tick = field.add_tick_callback ((widget, clock) => {
            int64 now = clock.get_frame_time ();
            int old_score = b.score;
            int old_combo = b.combo;
            int seconds = (int) Math.ceil (b.wide);
            var drop = b.drop;
            bool shield = b.shield;
            var phase = b.phase;
            if (last != 0) b.step (double.min (0.05, (now - last) / 1000000.0), (right ? 1 : 0) - (left ? 1 : 0));
            last = now;
            if (phase != b.phase) save_best ();
            if (phase != b.phase || old_score != b.score || old_combo != b.combo || drop != b.drop ||
                shield != b.shield || seconds != (int) Math.ceil (b.wide)) refresh ();
            field.queue_draw ();
            if (b.phase == Breaker.Phase.PLAYING || (b.phase == Breaker.Phase.READY && (left || right)))
                return GLib.Source.CONTINUE;
            tick = 0;
            return GLib.Source.REMOVE;
        });
    }

    private void refresh () {
        score.label = "%05d".printf (b.score);
        level.label = "%02d".printf (b.level);
        lives.label = "%02d".printf (b.lives);
        pause.sensitive = b.phase == Breaker.Phase.PLAYING || b.phase == Breaker.Phase.PAUSED;
        pause.label = b.phase == Breaker.Phase.PAUSED ? "Resume" : "Pause";
        string[] layouts = { "Wall", "Steps", "Columns", "Hourglass" };
        int best = sample ? b.score : int.max (b.score, scores.number ("BreakerBest"));
        string info = "%s   ·   Best %s".printf (layouts[b.layout], grouped (best));
        if (b.combo > 1) info += "   ·   Combo ×%d".printf (b.combo);
        if (b.shield) info += "   ·   Shield ready";
        if (b.wide > 0) info += "   ·   Wide paddle %ds".printf ((int) Math.ceil (b.wide));
        switch (b.drop) {
            case Breaker.Bonus.WIDE: info += "   ·   Catch for a wider paddle"; break;
            case Breaker.Bonus.SHIELD: info += "   ·   Catch for a shield"; break;
            case Breaker.Bonus.LIFE: info += "   ·   Catch for an extra life"; break;
            default: break;
        }
        status.label = info;
        hint.label = "Mouse or ← → to move      ·      Space to serve      ·      P to pause";
        if (b.phase == Breaker.Phase.PAUSED) hint.label = "Paused   ·   Press P or Space to resume";
        if (b.phase == Breaker.Phase.OVER) hint.label = "Game over   ·   Press Space to play again";
        field.queue_draw ();
    }

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int w, int h) {
        bool plain = has_css_class ("high-contrast");
        cr.save ();
        cr.scale ((double) w / Breaker.WIDTH, (double) h / Breaker.HEIGHT);
        art.paint (cr, b, plain, !plain && Gtk.Settings.get_default ().gtk_enable_animations);
        cr.restore ();
        if (b.phase == Breaker.Phase.PAUSED || b.phase == Breaker.Phase.OVER)
            over_board (area, cr, b.phase == Breaker.Phase.OVER ? "Game over" : "Paused", 0, h / 2, w, h / 3);
    }
}

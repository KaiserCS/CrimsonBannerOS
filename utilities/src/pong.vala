// SPDX-License-Identifier: GPL-3.0-or-later
// Ping Pong. The field scales with the window. Solo: keep the rally going. Versus: first to 7 against the computer.
// The mouse or Left/Right/A/D move the racket, Space serves and pauses, P pauses, F1 starts again, Esc closes. It
// pauses when the window loses focus.
using Utility;
using Games;

int main (string[] args) {
    return Utility.run ("org.redstaros.Pong", args, (app, sample) => new PongWindow (app, sample));
}

class PongWindow : Gtk.ApplicationWindow {
    private enum State { READY, SERVING, PLAYING, PAUSED, OVER }
    private const int WIN = 7;

    private Scores scores = new Scores ();
    private PongLevel[] levels = pong_levels ();
    private Gtk.DrawingArea field = new Gtk.DrawingArea ();
    private Gtk.DropDown mode = choice ({ "Solo, keep the rally going", "Versus the computer, first to 7" }, 250);
    private Gtk.DropDown level_box = choice ({ "Easy", "Normal", "Hard", "Expert" }, 120);
    private Cairo.ImageSurface? ball_picture = resource_surface ("/org/redstaros/utilities/ball.png");
    private Rand rng = new Rand ();

    private State state = State.READY;
    private State before = State.READY;
    private bool vs_ai;
    private bool left;
    private bool right;
    private double last;
    private double serve_until;
    private double bx;
    private double by;
    private double vx;
    private double vy;
    private double speed;
    private double racket = 0.5;          // the player's racket's centre, as a share of the width
    private double ai = 0.5;
    private double ai_target = 0.5;
    private double ai_retarget;
    private int score;
    private int ai_score;
    private string? overlay;
    private uint tick;

    private PongLevel level { get { return levels[((int) level_box.selected).clamp (0, levels.length - 1)]; } }
    private double W { get { return double.max (1, field.get_width ()); } }
    private double H { get { return double.max (1, field.get_height ()); } }
    private double ball_r { get { return (double.min (W, H) * 0.035).clamp (14, 30); } }
    private double racket_w { get { return double.max (90, W * 0.2); } }
    private double base_speed { get { return double.max (260, H * 0.7); } }
    private double player_y { get { return H - 40; } }
    private const double AI_Y = 26;

    public PongWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Ping Pong");
        set_default_size (780, 640);
        level_box.selected = (uint) scores.number ("PongLevel", 1).clamp (0, 3);

        var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        bar.add_css_class ("game-bar");
        var newgame = game_key ("New game", true);
        newgame.tooltip_text = "F1";
        newgame.clicked.connect (new_game);
        bar.append (newgame);
        mode.focusable = false;
        level_box.focusable = false;
        bar.append (mode);
        bar.append (level_box);
        root.append (bar);
        field.add_css_class ("game-field");
        field.hexpand = true;
        field.vexpand = true;
        field.set_draw_func (draw);
        var case_ = cabinet (field);
        case_.margin_start = 12; case_.margin_end = 12; case_.margin_top = 12; case_.margin_bottom = 12;
        root.append (case_);
        child = Crimson.glass_page (this, root, bar);

        mode.notify["selected"].connect (() => { vs_ai = mode.selected == 1; new_game (); });
        level_box.notify["selected"].connect (() => { scores.put ("PongLevel", (int) level_box.selected); new_game (); });
        var motion = new Gtk.EventControllerMotion ();
        motion.motion.connect ((x, y) => { set_racket (x); });
        field.add_controller (motion);
        var click = new Gtk.GestureClick ();
        click.pressed.connect (() => {
            if (state == State.READY) serve ();
            else if (state == State.OVER) new_game ();
        });
        field.add_controller (click);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect (on_key);
        keys.key_released.connect ((k, c, m) => {
            if (k == Gdk.Key.Left || k == Gdk.Key.a || k == Gdk.Key.A) left = false;
            else if (k == Gdk.Key.Right || k == Gdk.Key.d || k == Gdk.Key.D) right = false;
        });
        ((Gtk.Widget) this).add_controller (keys);
        notify["is-active"].connect (() => { if (!is_active && (state == State.PLAYING || state == State.SERVING)) toggle_pause (); });
        field.resize.connect (() => { if (state == State.READY || state == State.OVER) reset_ball (); });
        close_request.connect (() => { stop_ticking (); return false; });

        new_game ();
        if (sample) {
            mode.selected = 1;
            score = 3; ai_score = 2;
            overlay = "Point for you\nClick or press Space to serve";
        }
    }

    // ── the game ──

    private void set_racket (double x) {
        racket = (x / W).clamp (racket_w / 2 / W, 1 - racket_w / 2 / W);
        field.queue_draw ();
    }

    private void new_game () {
        score = 0; ai_score = 0;
        left = false; right = false;
        racket = 0.5; ai = 0.5;
        speed = base_speed * level.ball;
        reset_ball ();
        state = State.READY;
        stop_ticking ();
        overlay = vs_ai ? "Versus the computer, first to 7\nClick or press Space to serve"
                        : "Solo, keep the ball in play\nClick or press Space to start";
        field.queue_draw ();
    }

    private void reset_ball () {
        bx = W / 2;
        by = vs_ai ? H / 2 : H * 0.25;
        vx = 0; vy = 0;
        field.queue_draw ();
    }

    private double now () { return get_monotonic_time () / 1000000.0; }

    private void serve () {
        reset_ball ();
        speed = base_speed * level.ball;
        double angle = (rng.next_double () - 0.5) * 0.9;
        bool down = !vs_ai || rng.boolean ();
        vx = speed * Math.sin (angle);
        vy = (down ? 1 : -1) * speed * Math.cos (angle);
        last = now ();
        serve_until = last + 0.8;                     // a moment before the ball moves
        state = State.SERVING;
        overlay = null;
        start_ticking ();
    }

    private void start_ticking () {
        if (tick == 0) tick = field.add_tick_callback ((wd, clock) => { step (); return GLib.Source.CONTINUE; });
    }

    private void stop_ticking () {
        if (tick != 0) { field.remove_tick_callback (tick); tick = 0; }
    }

    private void toggle_pause () {
        if (state == State.PAUSED) {
            state = before;
            last = now ();
            overlay = null;
            start_ticking ();
        } else if (state == State.PLAYING || state == State.SERVING) {
            before = state;
            state = State.PAUSED;
            stop_ticking ();
            overlay = "Paused\nPress P or Space to carry on";
        }
        field.queue_draw ();
    }

    private void game_over (string text) {
        state = State.OVER;
        stop_ticking ();
        var t = text;
        if (!vs_ai && scores.best ("PongBest", score)) t += "\nNew best!";
        overlay = t + "\nF1 or click for a new game";
        field.queue_draw ();
    }

    private void step () {
        double t = now ();
        double dt = double.min (t - last, 0.05);
        last = t;
        int move = (right ? 1 : 0) - (left ? 1 : 0);
        if (move != 0) set_racket (racket * W + move * W * 1.1 * dt);
        if (vs_ai) move_ai (t, dt);
        field.queue_draw ();
        if (t < serve_until) return;
        state = State.PLAYING;

        double r = ball_r, rc = racket * W, ac = ai * W;
        bx += vx * dt;
        by += vy * dt;
        if (bx - r <= 0) { bx = r; vx = vx.abs (); }
        else if (bx + r >= W) { bx = W - r; vx = -vx.abs (); }

        if (vy > 0 && by + r >= player_y && by - r <= player_y + 14 && (bx - rc).abs () <= racket_w / 2 + r * 0.6) {
            by = player_y - r;
            bounce (rc, -1);
            if (!vs_ai) score++;
        } else if (vs_ai && vy < 0 && by - r <= AI_Y + 14 && by + r >= AI_Y && (bx - ac).abs () <= racket_w / 2 + r * 0.6) {
            by = AI_Y + 14 + r;
            bounce (ac, 1);
        }
        if (!vs_ai && by - r <= 0) { by = r; vy = vy.abs (); }

        if (by - r >= H) {                            // past the player
            if (!vs_ai) { game_over ("Game over\nRally: %d".printf (score)); return; }
            ai_score++;
            point (false);
        } else if (vs_ai && by + r <= 0) {            // past the computer
            score++;
            point (true);
        }
    }

    /// Where the ball meets the racket decides its angle; every return is a little faster.
    private void bounce (double centre, int direction) {
        double offset = ((bx - centre) / (racket_w / 2)).clamp (-1, 1);
        speed = double.min (speed * level.speedup, base_speed * level.max_ball);
        vx = speed * Math.sin (offset);
        vy = direction * speed * Math.cos (offset);
    }

    private void point (bool mine) {
        if (score >= WIN || ai_score >= WIN) {
            if (score >= WIN) scores.increment ("PongAiWins");
            game_over (score >= WIN ? "You win!" : "The computer wins");
            return;
        }
        reset_ball ();
        stop_ticking ();
        state = State.READY;
        overlay = (mine ? "Point for you" : "Point for the computer") + "\nClick or press Space to serve";
        field.queue_draw ();
    }

    /// The computer aims again a few times a second, a little off, and its racket has a top speed: it can be beaten.
    private void move_ai (double t, double dt) {
        if (t >= ai_retarget) {
            ai_retarget = t + level.ai_look;
            ai_target = vy <= 0 ? (bx + (rng.next_double () - 0.5) * racket_w * level.ai_error) / W : 0.5;
        }
        double max_step = level.ai_speed * dt;
        ai = (ai + (ai_target - ai).clamp (-max_step, max_step)).clamp (racket_w / 2 / W, 1 - racket_w / 2 / W);
    }

    private bool on_key (uint key, uint code, Gdk.ModifierType mods) {
        switch (key) {
        case Gdk.Key.Escape: close (); return true;
        case Gdk.Key.F1: new_game (); return true;
        case Gdk.Key.p: case Gdk.Key.P: toggle_pause (); return true;
        case Gdk.Key.space:
            if (state == State.READY) serve ();
            else if (state == State.OVER) new_game ();
            else toggle_pause ();
            return true;
        case Gdk.Key.Left: case Gdk.Key.a: case Gdk.Key.A: left = true; return true;
        case Gdk.Key.Right: case Gdk.Key.d: case Gdk.Key.D: right = true; return true;
        }
        return false;
    }

    // ── drawing ──

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int w, int h) {
        bool dark = is_dark (area);
        var fg = area.get_color ();
        double rw = racket_w;
        if (vs_ai) {
            cr.set_source_rgba (fg.red, fg.green, fg.blue, 0.18);
            cr.rectangle (0, h / 2.0 - 1, w, 2);
            cr.fill ();
            colour (cr, Crimson.Theme.accent);
            rounded (cr, ai * w - rw / 2, AI_Y, rw, 14, 7);
            cr.fill ();
        }
        colour (cr, dark ? "#F2F2F5" : "#1A1A22");
        rounded (cr, racket * w - rw / 2, player_y, rw, 14, 7);
        cr.fill ();

        double r = ball_r;
        if (ball_picture != null) {
            cr.save ();
            cr.translate (bx - r, by - r);
            cr.scale (2 * r / ball_picture.get_width (), 2 * r / ball_picture.get_height ());
            cr.set_source_surface (ball_picture, 0, 0);
            cr.get_source ().set_filter (Cairo.Filter.GOOD);
            cr.paint ();
            cr.restore ();
        } else {
            colour (cr, "#F2F2F5");
            cr.arc (bx, by, r, 0, 2 * Math.PI);
            cr.fill ();
        }

        // the score on the left, the best on the right
        var layout = area.create_pango_layout (vs_ai ? "%d  :  %d".printf (score, ai_score) : score.to_string ());
        var big = new Pango.FontDescription ();
        big.set_absolute_size (24 * Pango.SCALE);
        big.set_weight (Pango.Weight.BOLD);
        layout.set_font_description (big);
        cr.set_source_rgba (fg.red, fg.green, fg.blue, 1);
        cr.move_to (16, vs_ai ? 48 : 10);
        Pango.cairo_show_layout (cr, layout);
        var info = area.create_pango_layout ((vs_ai ? "Wins against the computer: %d".printf (scores.number ("PongAiWins"))
                                                     : "Best rally: %d".printf (scores.number ("PongBest"))) + "  ·  " + level.name);
        var small = new Pango.FontDescription ();
        small.set_absolute_size (12 * Pango.SCALE);
        info.set_font_description (small);
        int iw, ih;
        info.get_pixel_size (out iw, out ih);
        cr.set_source_rgba (fg.red, fg.green, fg.blue, 0.65);
        cr.move_to (w - iw - 16, vs_ai ? 54 : 16);
        Pango.cairo_show_layout (cr, info);

        if (overlay != null) over_board (area, cr, overlay, 0, 0, w, h);
    }
}

// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;
using Games;

int main (string[] args) {
    return Utility.run ("org.redstaros.Chess", args, (app, sample) => new ChessWindow (app, sample));
}

class ChessWindow : Gtk.ApplicationWindow {
    // Narrower or lower than this, the column gives way to a line under the board and a Moves key.
    private const int WIDE = 820;
    private const int TALL = 540;
    private const string[] MODES = {"Two players", "Computer · Easy", "Computer · Normal"};
    private Chess game = new Chess ();
    private ChessMove[] legal;
    private Gtk.DrawingArea board = new Gtk.DrawingArea ();
    private Gtk.Label status = new Gtk.Label ("");
    private Gtk.Label info = new Gtk.Label ("");
    private ChessPanel side = new ChessPanel ();
    private Gtk.Box footer = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
    private Gtk.Button start_key;
    private Gtk.Button moves_key;
    private Gtk.Button undo_key;
    private Gtk.Button hint_key;
    private Cairo.ImageSurface? wood = resource_surface (ChessArt.PATH + "board.png");
    // The artwork resampled once for the current size, so each frame copies pixels instead of filtering them.
    private Cairo.ImageSurface?[] sized = new Cairo.ImageSurface?[13];
    private double sized_for;
    private bool contrast;
    private bool narrow;
    private Scores prefs = new Scores ();
    private int mode = 2;
    private int human = 1;
    private bool flipped;
    private bool sample;
    private bool ended;
    private bool show_moves = true;
    private bool coords = true;
    private bool sound = true;
    private int selected = -1;
    private int focus_square = -1;
    private int hint_end = -1;
    private int pressed = -1;
    private double zoom = 1;
    private double left;
    private double top;
    private double drag_x;
    private double drag_y;
    private bool dragging;
    private uint pending;
    private uint animation;
    private double progress = 1;
    private Gtk.MediaFile? click;

    public ChessWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Chess");
        this.sample = sample;
        set_default_size (1020, 740);
        if (!sample) {
            mode = prefs.number ("ChessMode", 2).clamp (0, 2);
            human = mode != 0 && prefs.number ("ChessSide", 1) == -1 ? -1 : 1;
            show_moves = prefs.number ("ChessMoves", 1) != 0;
            coords = prefs.number ("ChessCoordinates", 1) != 0;
            sound = prefs.number ("ChessSound", 1) != 0;
        }
        flipped = human < 0;
        var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        bar.add_css_class ("game-bar");
        start_key = game_key ("New game");
        start_key.tooltip_text = "F2";
        start_key.clicked.connect (setup_game);
        side.again.clicked.connect (setup_game);
        undo_key = game_key ("Undo");
        undo_key.tooltip_text = "Ctrl+Z";
        undo_key.clicked.connect (undo);
        hint_key = game_key ("Hint");
        hint_key.tooltip_text = "H";
        hint_key.clicked.connect (hint);
        var flip = game_key ("Flip");
        flip.tooltip_text = "F";
        flip.clicked.connect (flip_board);
        moves_key = game_key ("Moves");
        moves_key.tooltip_text = "M";
        moves_key.clicked.connect (show_moves_list);
        var options = game_key ("Settings");
        options.tooltip_text = "S";
        options.clicked.connect (preferences);
        options.hexpand = true;
        options.halign = Gtk.Align.END;
        bar.append (start_key); bar.append (undo_key); bar.append (hint_key);
        bar.append (flip); bar.append (moves_key); bar.append (options);
        root.append (bar);
        board.focusable = true;
        board.hexpand = board.vexpand = true;
        board.set_size_request (340, 260);
        board.add_css_class ("game-baize");
        board.set_draw_func (draw);
        var table = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        table.append (board);
        table.append (side);
        root.append (table);
        footer.add_css_class ("game-bar");
        status.hexpand = true;
        status.xalign = 0;
        status.ellipsize = Pango.EllipsizeMode.END;
        info.add_css_class ("caption");
        info.ellipsize = Pango.EllipsizeMode.END;
        footer.append (status);
        footer.append (info);
        root.append (footer);
        child = Crimson.glass_page (this, root, bar, footer);
        arrange ();
        notify["css-classes"].connect (() => board.queue_draw ());

        var drag = new Gtk.GestureDrag ();
        drag.drag_begin.connect ((x, y) => {
            board.grab_focus ();
            focus_square = -1;
            pressed = pending == 0 && !ended ? hit (x, y) : -1;
        });
        drag.drag_update.connect ((dx, dy) => {
            if (pressed < 0 || game.cells[pressed] * game.turn <= 0 || dx * dx + dy * dy < 25) return;
            double x, y;
            drag.get_start_point (out x, out y);
            dragging = true;
            selected = pressed;
            hint_end = -1;
            drag_x = (x + dx - left) / zoom;
            drag_y = (y + dy - top) / zoom + 55;
            board.queue_draw ();
        });
        drag.drag_end.connect ((dx, dy) => {
            double x, y;
            drag.get_start_point (out x, out y);
            int target = dragging ? hit (x + dx, y + dy) : pressed;
            dragging = false;
            pressed = -1;
            activate_square (target);
        });
        board.add_controller (drag);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if (k == Gdk.Key.q && (m & Gdk.ModifierType.CONTROL_MASK) != 0) close ();
            else if (k == Gdk.Key.F2) setup_game ();
            else if (k == Gdk.Key.F11) { if (fullscreened) unfullscreen (); else fullscreen (); }
            else if (k == Gdk.Key.h) hint ();
            else if (k == Gdk.Key.f) flip_board ();
            else if (k == Gdk.Key.m) show_moves_list ();
            else if (k == Gdk.Key.c && (m & Gdk.ModifierType.CONTROL_MASK) != 0) copy_moves ();
            else if (k == Gdk.Key.s) preferences ();
            else if (k == Gdk.Key.z && (m & Gdk.ModifierType.CONTROL_MASK) != 0) undo ();
            else if (k == Gdk.Key.Escape) { focus_square = selected = hint_end = -1; board.grab_focus (); refresh (); }
            else if (k == Gdk.Key.Return || k == Gdk.Key.space) activate_square (focus_square);
            else if (k == Gdk.Key.Left || k == Gdk.Key.Right || k == Gdk.Key.Up || k == Gdk.Key.Down) {
                int i = focus_square < 0 ? 52 : view (focus_square);
                int x = i % 8, y = i / 8;
                if (k == Gdk.Key.Left) x--;
                if (k == Gdk.Key.Right) x++;
                if (k == Gdk.Key.Up) y--;
                if (k == Gdk.Key.Down) y++;
                focus_square = view (y.clamp (0, 7) * 8 + x.clamp (0, 7));
                refresh ();
            } else return false;
            return true;
        });
        ((Gtk.Widget) this).add_controller (keys);
        close_request.connect (() => { cancel_reply (); return false; });
        if (sample) {
            game = new Chess.after (game, ChessMove (12, 28));
            game = new Chess.after (game, ChessMove (52, 36));
        }
        changed ();
    }

    public override void size_allocate (int width, int height, int baseline) {
        base.size_allocate (width, height, baseline);
        bool small = width < WIDE || height < TALL;
        if (small == narrow) return;
        narrow = small;
        Idle.add (() => { arrange (); return Source.REMOVE; });     // not while the window is being laid out
    }

    private void arrange () {
        side.visible = !narrow;
        footer.visible = moves_key.visible = narrow;
        Crimson.sheet_place (footer.get_prev_sibling (), narrow ? "under-bar over-foot" : "under-bar");
        mark_start ();
    }

    // The one accent key is New game, once a game is over: in the column, or on the bar without one.
    private void mark_start () {
        if (ended && narrow) start_key.add_css_class ("accent"); else start_key.remove_css_class ("accent");
        if (ended && narrow) status.add_css_class ("heading"); else status.remove_css_class ("heading");
    }

    private Gtk.Box panel (string title, out Gtk.Window window) {
        window = new Gtk.Window ();
        window.title = title;
        window.modal = true;
        window.transient_for = this;
        window.destroy_with_parent = true;
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        box.margin_top = box.margin_bottom = box.margin_start = box.margin_end = 18;
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if (k != Gdk.Key.Escape) return false;
            ((Gtk.Window) keys.get_widget ()).close ();
            return true;
        });
        ((Gtk.Widget) window).add_controller (keys);
        return box;
    }

    private void setup_game () {
        Gtk.Window w;
        var box = panel ("New game", out w);
        var opponent = choice (MODES);
        opponent.selected = mode;
        var side = choice ({"White", "Black"});
        side.selected = human == 1 ? 0 : 1;
        side.sensitive = mode != 0;
        opponent.notify["selected"].connect (() => side.sensitive = opponent.selected != 0);
        box.append (form_row ("Opponent", opponent));
        box.append (form_row ("Play as", side));
        var start = raised_key ("Start game", true);
        start.clicked.connect (() => {
            mode = (int) opponent.selected;
            human = mode != 0 && side.selected == 1 ? -1 : 1;
            if (!sample) { prefs.put ("ChessMode", mode); prefs.put ("ChessSide", human); }
            game = new Chess ();
            flipped = human == -1;
            focus_square = -1;
            changed ();
            w.close ();
        });
        start.halign = Gtk.Align.END;
        box.append (start);
        w.child = Crimson.glass_page (w, box, null, start);
        w.present ();
    }

    private void preferences () {
        Gtk.Window w;
        var box = panel ("Chess settings", out w);
        var dots = new Gtk.CheckButton.with_label ("Show legal moves");
        var labels = new Gtk.CheckButton.with_label ("Board coordinates");
        var audio = new Gtk.CheckButton.with_label ("Move sounds");
        dots.active = show_moves;
        labels.active = coords;
        audio.active = sound;
        box.append (dots); box.append (labels); box.append (audio);
        var done = raised_key ("Apply", true);
        done.clicked.connect (() => {
            show_moves = dots.active;
            coords = labels.active;
            sound = audio.active;
            if (!sample) {
                prefs.put ("ChessMoves", show_moves ? 1 : 0);
                prefs.put ("ChessCoordinates", coords ? 1 : 0);
                prefs.put ("ChessSound", sound ? 1 : 0);
            }
            board.queue_draw ();
            w.close ();
        });
        done.halign = Gtk.Align.END;
        box.append (done);
        w.child = Crimson.glass_page (w, box, null, done);
        w.present ();
    }

    private void show_moves_list () {
        if (!narrow) { side.moves.focus_last (); return; }
        Gtk.Window w;
        var box = panel ("Moves", out w);
        var moves = new ChessMoves ();
        moves.update (game);
        moves.set_size_request (260, 300);
        box.append (moves);
        var done = raised_key ("Close");
        done.clicked.connect (() => w.close ());
        done.halign = Gtk.Align.END;
        box.append (done);
        w.child = Crimson.glass_page (w, box, null, done);
        w.present ();
        done.grab_focus ();
    }

    private void copy_moves () {
        var text = new StringBuilder ();
        var moves = game.score ();
        for (int i = 0; i < moves.length; i++) {
            if (i % 2 == 0) text.append_printf ("%d. ", i / 2 + 1);
            text.append (moves[i] + (i == moves.length - 1 ? "" : " "));
        }
        get_clipboard ().set_text (text.str);
    }

    private void cancel_reply () {
        if (pending != 0) Source.remove (pending);
        pending = 0;
        if (animation != 0) board.remove_tick_callback (animation);
        animation = 0;
        progress = 1;
    }

    private void changed () {
        cancel_reply ();
        selected = hint_end = pressed = -1;
        dragging = false;
        legal = game.moves ();
        string result = game.outcome (legal);
        ended = result != "";
        bool computer = !ended && mode != 0 && human != game.turn;
        undo_key.sensitive = game.previous != null && (mode == 0 || human == 1 || game.previous.previous != null);
        hint_key.sensitive = !ended && !computer;
        if (computer) {
            pending = Timeout.add (470, () => {
                pending = 0;
                play_move (game.choose (legal, mode == 1));
                return Source.REMOVE;
            });
        }
        status.label = ended ? result : (game.turn == 1 ? "White to move" : "Black to move");
        if (computer) status.label = "Computer thinking…";
        if (!ended && game.check (game.turn)) status.label += " · Check";
        side.moves.update (game);
        show_players (result, computer);
        mark_start ();
        refresh ();
    }

    private void show_players (string result, bool thinking) {
        int near = flipped ? -1 : 1;
        for (int who = -1; who <= 1; who += 2) {
            string name = mode == 0 ? (who == 1 ? "White" : "Black") : who == human ? "You" : "Computer";
            string detail = mode == 0 ? "" : who == 1 ? "White" : "Black";
            if (mode != 0 && who != human) detail += mode == 1 ? " · Easy" : " · Normal";
            string turn = "";
            if (!ended && game.turn == who) {
                turn = thinking ? "Thinking…" : mode == 0 ? "To move" : "Your move";
                if (game.check (who)) turn = "Check · " + turn.down ();
            }
            (who == near ? side.near : side.far).update (name, detail, turn, game.taken (-who));
        }
        if (!ended) { side.show_result ("", ""); return; }
        if (!result.has_suffix ("checkmate")) {
            bool draw = result.has_prefix ("Draw ");
            side.show_result (draw ? "Draw" : result, draw ? result.substring (5, 1).up () + result.substring (6) : "Nobody wins");
            return;
        }
        int moves = (game.score ().length + 1) / 2;
        string winner = mode == 0 ? (game.turn == 1 ? "Black wins" : "White wins") : game.turn == human ? "The computer wins" : "You win";
        side.show_result ("Checkmate", "%s in %d moves".printf (winner, moves));
    }

    private void refresh () {
        string detail = MODES[mode];
        if (game.previous != null) detail += "   " + game.san ();
        if (focus_square >= 0) {
            int p = game.cells[focus_square];
            detail = Chess.square (focus_square) + " " + (p > 0 ? "White " : p < 0 ? "Black " : "") + ChessArt.NAMES[p.abs ()];
        }
        if (selected >= 0) {
            detail = Chess.square (selected) + " selected";
            if (hint_end >= 0) detail += " → " + Chess.square (hint_end);
            else if (focus_square >= 0) detail += " · " + Chess.square (focus_square);
        }
        info.label = detail;
        board.update_property (Gtk.AccessibleProperty.LABEL, status.label + ". " + detail + ". Use arrows and Enter to move.", -1);
        board.queue_draw ();
    }

    private void undo () {
        if (!undo_key.sensitive) return;
        game = game.previous;
        if (mode != 0 && game.turn != human && game.previous != null) game = game.previous;
        changed ();
    }

    private void hint () {
        if (!hint_key.sensitive) return;
        var move = game.choose (legal);
        selected = move.start;
        hint_end = move.end;
        refresh ();
    }

    private void flip_board () {
        flipped = !flipped;
        show_players (ended ? game.outcome (legal) : "", pending != 0);
        board.queue_draw ();
    }

    private void play_move (ChessMove m) {
        game = new Chess.after (game, m);
        if (sound && !sample) {
            // Opening a media stream builds a pipeline, so the sound is opened once and rewound.
            if (click == null) click = Gtk.MediaFile.for_resource (ChessArt.PATH + "move.wav");
            // GTK can be installed without a media backend.
            if (click.get_error () == null) {
                if (click.playing || click.ended) click.seek (0);
                click.play_now ();
            }
        }
        changed ();
        if (board.get_settings ().gtk_enable_animations) {
            progress = 0;
            int64 began = get_monotonic_time ();
            animation = board.add_tick_callback ((w, clock) => {
                progress = ((clock.get_frame_time () - began) / 200000.0).clamp (0, 1);
                board.queue_draw ();
                if (progress < 1) return Source.CONTINUE;
                animation = 0;
                return Source.REMOVE;
            });
        }
    }

    private void activate_square (int i) {
        if (ended || pending != 0) return;
        foreach (var m in legal) {
            if (m.start != selected || m.end != i) continue;
            if (m.promotion == 0) play_move (m);
            else promote (m);
            return;
        }
        selected = i >= 0 && i != selected && game.cells[i] * game.turn > 0 ? i : -1;
        hint_end = -1;
        refresh ();
    }

    private void promote (ChessMove m) {
        Gtk.Window w;
        var box = panel ("Promote the pawn to", out w);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        for (int piece = Chess.QUEEN; piece >= Chess.KNIGHT; piece--) {
            var move = ChessMove (m.start, m.end, piece);
            var key = raised_key ("");
            key.add_css_class ("chess-choice");
            var face = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            var figure = new ChessTray (92);
            figure.width_request = 76;
            figure.show_pieces ({ piece * game.turn });
            figure.accessible_role = Gtk.AccessibleRole.PRESENTATION;
            face.append (figure);
            face.append (new Gtk.Label (ChessArt.NAMES[piece]));
            key.child = face;
            key.clicked.connect (() => { w.close (); play_move (move); });
            row.append (key);
        }
        box.append (row);
        w.child = Crimson.glass_page (w, box, null);
        w.present ();
    }

    // The artwork's perspective in a 2140 × 1780 frame. Both drawing and input
    // use the same projection. view() exchanges display and game indices.
    private const double WIDTH = 206;      // a piece's picture, on squares of 200
    private int view (int i) { return flipped ? i ^ 7 : i ^ 56; }
    private double scale_at (double y) { return 1 / (1 - 0.034 * (y - 4)); }
    private double px (double x, double y) { return 1070 + (x - 4) * 200 * scale_at (y); }
    private double py (double y) { return 772 + (y - 4) * 178 * scale_at (y); }

    private int hit (double x, double y) {
        double dy = (y - top) / zoom - 772;
        double rank = 4 + dy / (178 + 0.034 * dy);
        double file = 4 + ((x - left) / zoom - 1070) / (200 * scale_at (rank));
        int cell = -1;
        if (rank >= 0 && rank < 8 && file >= 0 && file < 8) cell = view ((int) rank * 8 + (int) file);
        if (dragging || (cell >= 0 && game.cells[cell] != 0)) return cell;
        foreach (var m in legal) if (m.start == selected && m.end == cell) return cell;
        // A piece may extend into the empty square behind its base.
        if (file >= 0 && file < 8 && rank >= -1 && rank < 7) {
            int front = view (((int) Math.floor (rank) + 1) * 8 + (int) file);
            int p = game.cells[front];
            if (p * game.turn > 0) {
                double row = view (front) / 8 + 0.5;
                double dx = (x - left) / zoom - px (view (front) % 8 + 0.5, row);
                double height = (py (row) - ((y - top) / zoom)) / scale_at (row);
                if (dx.abs () < 42 * scale_at (row) && height < (p.abs () == Chess.PAWN ? 105 : 165)) return front;
            }
        }
        return cell;
    }

    private void trace (Cairo.Context cr, int x, int y, double inset = 0) {
        double a = x + inset, b = x + 1 - inset, c = y + inset, d = y + 1 - inset;
        cr.move_to (px (a, c), py (c));
        cr.line_to (px (b, c), py (c));
        cr.line_to (px (b, d), py (d));
        cr.line_to (px (a, d), py (d));
        cr.close_path ();
    }

    /// A wash over a square, and an edge inside it for what needs to stand out. High contrast has the edge alone.
    private void highlight (Cairo.Context cr, int x, int y, string tint, double wash, string? edge = null) {
        if (!contrast) {
            trace (cr, x, y);
            colour (cr, tint, wash);
            cr.fill ();
        }
        if (edge == null && !contrast) return;
        trace (cr, x, y, 0.035);
        colour (cr, edge ?? tint);
        cr.set_line_width (contrast ? 11 : 8);
        cr.stroke ();
    }

    /// The board for high contrast: flat squares in black and grey with a white edge.
    private void flat_board (Cairo.Context cr) {
        for (int j = 0; j < 64; j++) {
            trace (cr, j % 8, j / 8);
            colour (cr, (j / 8 + j % 8) % 2 == 0 ? "#6E6E6E" : "#000000");
            cr.fill ();
        }
        cr.move_to (px (0, 0), py (0));
        cr.line_to (px (8, 0), py (0));
        cr.line_to (px (8, 8), py (8));
        cr.line_to (px (0, 8), py (8));
        cr.close_path ();
        colour (cr, "#FFFFFF");
        cr.set_line_width (5);
        cr.stroke ();
    }

    private void piece (Cairo.Context cr, int p, double x, double y, double k) {
        var image = sized[ChessArt.index (p)];
        if (image == null) return;
        cr.save ();
        cr.translate (x, y);
        cr.scale (x < 1070 && p.abs () == Chess.KNIGHT ? -k : k, k);
        cr.scale (WIDTH / image.get_width (), WIDTH * 1.5 / image.get_height ());
        cr.set_source_surface (image, -image.get_width () / 2, -image.get_height () * ChessArt.FOOT);
        cr.paint ();
        cr.restore ();
    }

    private void coordinate (Cairo.Context cr, string text, double x, double y) {
        cr.save ();
        cr.translate (px (x, y), py (y));
        cr.set_font_size (40 * scale_at (y));
        cr.move_to (-13 * scale_at (y), 14 * scale_at (y));
        cr.show_text (text);
        cr.restore ();
    }

    private static Cairo.ImageSurface? resample (Cairo.ImageSurface? image, double width, double height) {
        if (image == null) return null;
        int w = int.max (1, (int) Math.ceil (width)), h = int.max (1, (int) Math.ceil (height));
        var result = new Cairo.ImageSurface (Cairo.Format.ARGB32, w, h);
        var cr = new Cairo.Context (result);
        cr.scale ((double) w / image.get_width (), (double) h / image.get_height ());
        cr.set_source_surface (image, 0, 0);
        cr.paint ();
        return result;
    }

    // Pieces nearest the viewer are drawn about 1.2 times their nominal size.
    private void resize_art (double pixels) {
        bool plain = has_css_class ("high-contrast");
        if (pixels == sized_for && plain == contrast) return;
        sized_for = pixels;
        contrast = plain;
        sized[0] = resample (wood, 2140 * pixels, 1780 * pixels);
        for (int p = -6; p <= 6; p++)
            if (p != 0) sized[ChessArt.index (p)] = resample (ChessArt.picture (p, contrast), WIDTH * 1.2 * pixels, WIDTH * 1.8 * pixels);
    }

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int w, int h) {
        zoom = double.min (w / 2140.0, h / 1780.0);
        left = Math.round ((w - 2140 * zoom) / 2);
        top = Math.round ((h - 1780 * zoom) / 2);
        double device = area.get_scale_factor ();
        var surface = area.get_native ()?.get_surface ();
        if (surface != null) device = surface.get_scale ();
        resize_art (zoom * device);
        cr.translate (left, top);
        cr.scale (zoom, zoom);
        if (sized[0] == null) return;
        if (contrast) flat_board (cr);
        else {
            cr.save ();
            cr.scale (2140.0 / sized[0].get_width (), 1780.0 / sized[0].get_height ());
            cr.set_source_surface (sized[0], 0, 0);
            cr.paint ();
            cr.restore ();
        }
        if (coords) {
            colour (cr, contrast ? "#FFFFFF" : "#ffe2b0");
            cr.select_font_face ("Sans", Cairo.FontSlant.NORMAL, Cairo.FontWeight.BOLD);
            for (int j = 0; j < 8; j++) {
                string file = Chess.square (view (j)).substring (0, 1).up ();
                string rank = Chess.square (view (j * 8)).substring (1);
                coordinate (cr, file, j + 0.5, 8.19);
                coordinate (cr, rank, -0.19, j + 0.5);
                coordinate (cr, rank, 8.19, j + 0.5);
            }
        }
        bool check = game.check (game.turn);
        for (int j = 0; j < 64; j++) {
            int i = view (j), x = j % 8, y = j / 8;
            if (game.previous != null && (game.last.start == i || game.last.end == i)) highlight (cr, x, y, contrast ? "#FFFFFF" : "#ffcd46", 0.41);
            if (check && game.cells[i] == Chess.KING * game.turn) highlight (cr, x, y, "#e81123", 0.47, "#ff4650");
            if (selected == i || hint_end == i) highlight (cr, x, y, "#ffd65a", 0.5, contrast ? "#FFD700" : "#ffe282");
            if (focus_square == i) {
                // White inside a dark line, so that it shows on either wood and round any mark.
                trace (cr, x, y);
                colour (cr, "#1a0d05");
                cr.set_line_width (14);
                cr.stroke_preserve ();
                colour (cr, "#ffffff");
                cr.set_line_width (8);
                cr.stroke ();
            }
        }
        // A piece that can be taken is ringed, under the pieces; the free squares' dots go over them, below.
        if (show_moves) mark_moves (cr, true);
        var shadow = new Cairo.Pattern.radial (0, 0, 0, 0, 0, 1);
        shadow.add_color_stop_rgba (0, 0.08, 0.03, 0, 1);
        shadow.add_color_stop_rgba (0.55, 0.08, 0.03, 0, 0.69);
        shadow.add_color_stop_rgba (1, 0.08, 0.03, 0, 0);
        for (int j = 0; j < 64; j++) {
            int i = view (j), p = game.cells[i];
            if (p == 0 || (dragging && i == selected)) continue;
            double row = j / 8 + 0.5, file = j % 8 + 0.5;
            double lift = 0;
            if (progress < 1 && i == game.last.end) {
                int from = view (game.last.start);
                double t = progress * progress * (3 - 2 * progress);
                row += (from / 8 - j / 8) * (1 - t);
                file += (from % 8 - j % 8) * (1 - t);
                lift = 55 * Math.sin (Math.PI * t);
            }
            double k = scale_at (row);
            double x = px (file, row), y = py (row);
            if (!contrast) {
                cr.save ();
                cr.translate (x + 14 * k, y);
                cr.scale (104 * k, 74 * k);
                cr.set_source (shadow);
                // The gradient ends at radius 1; painting without a path would cover the whole window.
                cr.arc (0, 0, 1, 0, 2 * Math.PI);
                cr.fill ();
                cr.restore ();
            }
            piece (cr, p, x, y - lift, k);
        }
        if (show_moves) mark_moves (cr, false);
        if (dragging && selected >= 0) piece (cr, game.cells[selected], drag_x, drag_y, 1.05);
    }
    private void mark_moves (Cairo.Context cr, bool taking) {
        foreach (var m in legal) {
            if (selected != m.start || m.promotion != 0 && m.promotion != Chess.QUEEN) continue;
            // a pawn taken in passing isn't on the square: that one is marked with a dot
            if ((game.cells[m.end] != 0) != taking) continue;
            int j = view (m.end);
            double y = j / 8 + 0.5, k = scale_at (y);
            cr.save ();
            cr.translate (px (j % 8 + 0.5, y), py (y));
            cr.scale (k, k * 0.86);
            cr.arc (0, 0, taking ? 86 : 25, 0, 2 * Math.PI);
            colour (cr, contrast ? "#000000" : "#3c1c0a");
            cr.set_line_width (taking ? 21 : 14);
            cr.stroke_preserve ();
            colour (cr, contrast ? "#FFD700" : "#fff0cd");
            if (taking) {
                cr.set_line_width (14);
                cr.stroke ();
            } else cr.fill ();
            cr.restore ();
        }
    }
}

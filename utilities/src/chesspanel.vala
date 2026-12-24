// SPDX-License-Identifier: GPL-3.0-or-later
// The column beside the Chess board: both players with what they've taken, and the moves as a score sheet.
namespace Games {

/// The pieces' pictures, loaded once. In high contrast the black ones have a white edge, to show on black.
public class ChessArt {
    public const string PATH = "/org/redstaros/utilities/chess/";
    public const string[] NAMES = {"Empty", "Pawn", "Knight", "Bishop", "Rook", "Queen", "King"};
    // Where a piece stands in its picture, from the top (pieces.py has the camera it follows from).
    public const double FOOT = 246.0 / 336;
    // Vala sets up static fields with the class's first object, so the pictures belong to one.
    private static ChessArt? shared;
    private Cairo.ImageSurface?[] plain = new Cairo.ImageSurface?[13];
    private Cairo.ImageSurface?[] edged = new Cairo.ImageSurface?[13];

    public static int index (int piece) { return piece.abs () + (piece < 0 ? 6 : 0); }

    public static unowned Cairo.ImageSurface? picture (int piece, bool contrast) {
        if (shared == null) shared = new ChessArt ();
        return shared.load (piece, contrast);
    }

    private unowned Cairo.ImageSurface? load (int piece, bool contrast) {
        int i = index (piece);
        if (plain[i] == null) plain[i] = resource_surface (PATH + (piece > 0 ? "w" : "b") + " pnbrqk".substring (piece.abs (), 1) + ".png");
        if (!contrast || piece > 0 || plain[i] == null) return plain[i];
        if (edged[i] == null) {
            edged[i] = new Cairo.ImageSurface (Cairo.Format.ARGB32, plain[i].get_width (), plain[i].get_height ());
            var cr = new Cairo.Context (edged[i]);
            cr.set_source_rgb (1, 1, 1);
            for (int n = 0; n < 16; n++) cr.mask_surface (plain[i], 5 * Math.cos (n * Math.PI / 8), 5 * Math.sin (n * Math.PI / 8));
            cr.set_source_surface (plain[i], 0, 0);
            cr.paint ();
        }
        return edged[i];
    }

    public static bool contrast (Gtk.Widget w) {
        return w.get_root () != null && ((Gtk.Widget) w.get_root ()).has_css_class ("high-contrast");
    }
}

/// Pieces standing side by side on green baize, closer together when there are many.
public class ChessTray : Gtk.DrawingArea {
    private int[] pieces = {};

    public ChessTray (int height) {
        height_request = height;
        add_css_class ("game-baize");
        add_css_class ("chess-tray");
        accessible_role = Gtk.AccessibleRole.IMG;
        set_draw_func (draw);
    }

    public void show_pieces (int[] pieces) {
        this.pieces = pieces;
        string[] names = {};
        foreach (int p in pieces) names += ChessArt.NAMES[p.abs ()].down ();
        update_property (Gtk.AccessibleProperty.LABEL, names.length == 0 ? "Nothing taken" : "Taken: " + string.joinv (", ", names), -1);
        queue_draw ();
    }

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int w, int h) {
        double tall = h * 1.22, wide = tall * 2 / 3;
        double step = double.min (wide * 0.56, pieces.length < 2 ? wide : (w - wide) / (pieces.length - 1));
        double x = pieces.length == 1 && w < wide * 1.6 ? (w - wide) / 2 : 0;
        bool contrast = ChessArt.contrast (this);
        foreach (int p in pieces) {
            unowned var art = ChessArt.picture (p, contrast);
            if (art == null) continue;
            cr.save ();
            cr.translate (x, h * 0.80 - tall * ChessArt.FOOT);
            cr.scale (wide / art.get_width (), tall / art.get_height ());
            cr.set_source_surface (art, 0, 0);
            cr.get_source ().set_filter (Cairo.Filter.BEST);
            cr.paint ();
            cr.restore ();
            x += step;
        }
    }
}

/// One player: the name, whose turn it is, the colour, and the pieces taken from the other side.
public class ChessPlayer : Gtk.Box {
    private Gtk.Label name_label = new Gtk.Label ("");
    private Gtk.Label turn = new Gtk.Label ("");
    private Gtk.Label detail = new Gtk.Label ("");
    private ChessTray tray = new ChessTray (38);

    public ChessPlayer () {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 2);
        add_css_class ("chess-player");
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        name_label.add_css_class ("heading");
        name_label.xalign = 0;
        name_label.hexpand = true;
        turn.add_css_class ("chess-turn");
        row.append (name_label);
        row.append (turn);
        detail.add_css_class ("caption");
        detail.xalign = 0;
        tray.margin_top = 6;
        append (row);
        append (detail);
        append (tray);
    }

    public void update (string name, string detail, string turn, int[] taken) {
        name_label.label = name;
        this.detail.label = detail;
        this.detail.visible = detail != "";
        this.turn.label = turn;
        if (turn != "") add_css_class ("on"); else remove_css_class ("on");
        tray.show_pieces (taken);
    }
}

/// The moves in pairs on paper, the last one marked and kept in view.
public class ChessMoves : Gtk.Box {
    private Gtk.ListBox list = new Gtk.ListBox ();

    public ChessMoves () {
        Object (orientation: Gtk.Orientation.VERTICAL);
        list.add_css_class ("till-roll");
        list.selection_mode = Gtk.SelectionMode.NONE;
        list.update_property (Gtk.AccessibleProperty.LABEL, "Moves", -1);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.child = list;
        scroll.vadjustment.changed.connect ((a) => a.value = a.upper - a.page_size);
        append (scroll);
    }

    /// Puts the keyboard on the last row, so that the arrows go through the moves.
    public void focus_last () {
        var row = list.get_last_child ();
        if (row != null && row is Gtk.ListBoxRow) row.grab_focus ();
    }

    public void update (Chess game) {
        list.remove_all ();
        var moves = game.score ();
        if (moves.length == 0) {
            var none = new Gtk.Label ("No moves yet");
            none.add_css_class ("muted");
            list.append (none);
        }
        for (int i = 0; i < moves.length; i += 2) {
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            var number = new Gtk.Label ("%d.".printf (i / 2 + 1));
            number.add_css_class ("muted");
            number.width_chars = 4;
            number.xalign = 0;
            row.append (number);
            var pair = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            pair.homogeneous = true;
            pair.hexpand = true;
            for (int j = i; j < i + 2; j++) {
                var move = new Gtk.Label (j < moves.length ? moves[j] : "");
                move.halign = Gtk.Align.START;
                move.add_css_class ("chess-move");
                if (j == moves.length - 1) move.add_css_class ("latest");
                pair.append (move);
            }
            row.append (pair);
            list.append (row);
        }
    }
}

/// The whole column: the far player, the moves, the result once there is one, and the near player.
public class ChessPanel : Gtk.Box {
    public ChessPlayer far = new ChessPlayer ();
    public ChessPlayer near = new ChessPlayer ();
    public ChessMoves moves = new ChessMoves ();
    public Gtk.Button again;
    private Gtk.Box result = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Label title = new Gtk.Label ("");
    private Gtk.Label detail = new Gtk.Label ("");

    public ChessPanel () {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 10);
        add_css_class ("chess-panel");
        width_request = 236;
        hexpand = false;            // the moves expand within it, not it within the window
        moves.vexpand = true;
        result.add_css_class ("chess-player");
        title.add_css_class ("chess-result");
        detail.add_css_class ("caption");
        detail.wrap = true;
        detail.justify = Gtk.Justification.CENTER;
        again = game_key ("New game", true);
        again.halign = Gtk.Align.CENTER;
        again.margin_top = 10;
        result.append (title);
        result.append (detail);
        result.append (again);
        append (far);
        append (moves);
        append (result);
        append (near);
    }

    public void show_result (string title, string detail) {
        this.title.label = title;
        this.detail.label = detail;
        result.visible = title != "";
    }
}
}

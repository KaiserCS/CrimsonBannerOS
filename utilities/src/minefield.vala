// SPDX-License-Identifier: GPL-3.0-or-later
using Games;
using Utility;

int main (string[] args) {
    return Utility.run ("org.redstaros.Minefield", args, (app, sample) => new MineWindow (app, sample));
}

class MineWindow : Gtk.ApplicationWindow {
    private Minefield board;
    private Gtk.Button[] tiles = new Gtk.Button[Minefield.SIZE];
    private Gtk.DropDown level = choice ({ "Easy", "Normal", "Hard" }, 110);
    private Gtk.Label remaining = new Gtk.Label ("");
    private Gtk.Label status = new Gtk.Label ("");
    private Gtk.Button scan = game_key ("Scan");

    public MineWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Minefield");
        set_default_size (530, 640);
        var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        bar.add_css_class ("game-bar");
        var restart = game_key ("New game", true);
        restart.tooltip_text = "New game (F1)";
        restart.clicked.connect (reset);
        bar.append (restart);
        level.update_property (Gtk.AccessibleProperty.LABEL, "Difficulty", -1);
        level.notify["selected"].connect (reset);
        bar.append (level);
        scan.tooltip_text = "Reveal one safe square per game (S)";
        scan.clicked.connect (use_scan);
        bar.append (scan);
        var counter = score_lcd ("Mines − flags", remaining);
        counter.hexpand = true;
        counter.halign = Gtk.Align.END;
        bar.append (counter);
        root.append (bar);
        var grid = new Gtk.Grid ();
        grid.margin_top = grid.margin_bottom = grid.margin_start = grid.margin_end = 6;
        grid.column_homogeneous = grid.row_homogeneous = true;
        grid.column_spacing = grid.row_spacing = 3;
        for (int i = 0; i < tiles.length; i++) {
            int cell = i;
            var tile = new Gtk.Button.with_label ("");
            tiles[i] = tile;
            tile.set_size_request (28, 28);
            tile.clicked.connect (() => { board.reveal (cell); refresh (); });
            var right = new Gtk.GestureClick ();
            right.button = Gdk.BUTTON_SECONDARY;
            right.pressed.connect (() => { board.flag (cell); refresh (); });
            tile.add_controller (right);
            grid.attach (tile, i % Minefield.SIDE, i / Minefield.SIDE);
        }
        var frame = new Gtk.AspectFrame (0.5f, 0.5f, 1, false);
        frame.child = grid;
        frame.vexpand = true;
        var bezel = cabinet (frame);
        bezel.margin_start = bezel.margin_end = bezel.margin_top = 12;
        root.append (bezel);
        root.append (status);
        var help = new Gtk.Label ("Right-click or F to flag   ·   S to scan   ·   F1 for a new game");
        help.wrap = true;
        help.justify = Gtk.Justification.CENTER;
        help.margin_bottom = 10;
        root.append (help);
        child = Crimson.glass_page (this, root, bar);
        var keys = new Gtk.EventControllerKey ();
        keys.set_propagation_phase (Gtk.PropagationPhase.CAPTURE);
        keys.key_pressed.connect (on_key);
        root.add_controller (keys);
        reset ();
        if (sample) {
            board.reveal (44);
            refresh ();
        }
    }

    private void reset () {
        board = new Minefield (level.selected == 0 ? 10 : level.selected == 1 ? 16 : 22);
        refresh ();
        tiles[0].grab_focus ();
    }

    private void use_scan () {
        int cell = board.scan ();
        refresh ();
        if (cell >= 0) tiles[cell].grab_focus ();
        else if (!board.finished && !board.scanned && board.cleared > 0)
            status.label = "Remove a flag to make room for a scan.";
    }

    private bool on_key (uint key, uint code, Gdk.ModifierType mods) {
        if (key == Gdk.Key.F1) { reset (); return true; }
        if (key == Gdk.Key.s) { use_scan (); return true; }
        for (int i = 0; i < tiles.length; i++) {
            if (!tiles[i].has_focus) continue;
            int side = Minefield.SIDE;
            switch (key) {
                case Gdk.Key.Left: if (i % side > 0) tiles[i - 1].grab_focus (); break;
                case Gdk.Key.Right: if (i % side < side - 1) tiles[i + 1].grab_focus (); break;
                case Gdk.Key.Up: if (i >= side) tiles[i - side].grab_focus (); break;
                case Gdk.Key.Down: if (i + side < tiles.length) tiles[i + side].grab_focus (); break;
                case Gdk.Key.f: board.flag (i); refresh (); break;
                case Gdk.Key.Return:
                case Gdk.Key.space: board.reveal (i); refresh (); break;
                default: return false;
            }
            return true;
        }
        return false;
    }

    private void refresh () {
        remaining.label = (board.count - board.flags).to_string ();
        scan.sensitive = board.cleared > 0 && !board.scanned && !board.finished;
        if (board.won) status.label = "Field cleared! All safe squares found.";
        else if (board.hit >= 0) status.label = "Mine hit! × marks a misplaced flag.";
        else if (board.cleared == 0) status.label = "Choose a square. Your first move is safe.";
        else status.label = "%d safe squares left".printf (Minefield.SIZE - board.count - board.cleared);
        for (int i = 0; i < tiles.length; i++) {
            string face = "";
            string name = "Covered";
            if (board.opened[i]) {
                int n = board.clue (i);
                face = n == 0 ? "" : n.to_string ();
                name = "%d adjacent mines".printf (n);
            } else if (board.finished && board.mined[i]) {
                face = board.hit == i ? "!" : board.flagged[i] || board.won ? "⚑" : "✹";
                name = board.hit == i ? "Mine hit" : "Mine";
            } else if (board.flagged[i]) {
                face = board.finished ? "×" : "⚑";
                name = board.finished ? "Misplaced flag" : "Flagged";
            }
            var tile = tiles[i];
            tile.label = face;
            tile.tooltip_text = board.opened[i] && face != "" ?
                "Click to clear neighbours when adjacent flags match this number" : null;
            tile.set_css_classes (board.opened[i] ? new string[] { "mine-tile", "flat" } : new string[] { "mine-tile", "raised-key" });
            if (board.flagged[i] || board.hit == i) tile.add_css_class ("flagged");
            tile.update_property (Gtk.AccessibleProperty.LABEL,
                "Row %d, column %d. %s".printf (i / Minefield.SIDE + 1, i % Minefield.SIDE + 1, name), -1);
        }
    }
}

// SPDX-License-Identifier: GPL-3.0-or-later
// Whiteboard's window: the list of boards, or one board with its tools beside it, the pages under it and a timer over it.
// What's drawn is saved as it's drawn.
namespace Whiteboard {

public class BoardWindow : Gtk.ApplicationWindow {
    private const int COMPACT = 700;

    private Board? board;
    private bool persist;                   // false: the example
    private string message = "";
    private uint save_timer = 0;
    private bool unsaved = false;
    private bool told = false;              // that saving fails
    private bool compact = false;
    private bool filling = false;           // the keys are being set, not pressed

    private Gtk.Stack stack = new Gtk.Stack ();
    private Gtk.ScrolledWindow list = new Gtk.ScrolledWindow ();
    private Canvas canvas = new Canvas ();
    private Gtk.Box bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    private Gtk.Entry title_entry = new Gtk.Entry ();
    private Gtk.Button full = Crimson.pill ("Full screen");
    private Gtk.ToggleButton[] tools = {};
    private Gtk.ToggleButton[] colours = {};
    private Gtk.ToggleButton[] weights = {};
    private Gtk.Button undo;
    private Gtk.Button redo;
    private Gtk.Button back;
    private Gtk.Button next;
    private Gtk.Button zoom;
    private Gtk.Button smaller;
    private Gtk.Button larger;
    private Gtk.Label place = new Gtk.Label ("");
    private Gtk.CheckButton dots = new Gtk.CheckButton.with_label ("Dots to line things up");
    private Gtk.CheckButton dark = new Gtk.CheckButton.with_label ("Dark board");

    private Countdown countdown = new Countdown ();
    private Gtk.Box clock = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
    private Gtk.Label face = new Gtk.Label ("");
    private Gtk.Label over = Crimson.kicker ("Time's up", true);
    private Gtk.Button start = Crimson.pill ("Start", true);
    private Gtk.SpinButton minutes = new Gtk.SpinButton.with_range (1, 180, 1);
    private uint tick = 0;

    public static string home () {
        var docs = Environment.get_user_special_dir (UserDirectory.DOCUMENTS) ?? Path.build_filename (Environment.get_home_dir (), "Documents");
        return Path.build_filename (docs, "Whiteboards");
    }

    /// example: a board to try, never saved; null: the list of the person's own.
    public BoardWindow (Gtk.Application app, Board? example) {
        Object (application: app, title: "Whiteboard");
        set_default_size (1080, 780);
        Crimson.glass_window (this);
        list.hscrollbar_policy = Gtk.PolicyType.NEVER;
        stack.add_named (Crimson.deck_sheet (list), "list");
        stack.add_named (board_page (), "board");
        // lets the window go narrower than its keys need, so the narrow arrangement can take over (as Weather's)
        var spread = new Gtk.ScrolledWindow ();
        spread.vscrollbar_policy = Gtk.PolicyType.NEVER;
        spread.kinetic_scrolling = false;
        spread.child = stack;
        child = spread;
        ((Gtk.Widget) this).realize.connect (() => {
            get_surface ().layout.connect ((w, h) => {
                if (compact != (w < COMPACT)) Idle.add (() => { compact = w < COMPACT; full.visible = smaller.visible = larger.visible = !compact; return Source.REMOVE; });
            });
        });

        canvas.changed.connect (() => changed ());
        canvas.moved.connect (() => refresh ());
        canvas.write.connect ((x, y, m) => write (x, y, m));
        key ("<Control>z", () => { if (board.undo ()) turned (true); });
        key ("<Control><Shift>z", () => { if (board.redo ()) turned (true); });
        key ("<Control>y", () => { if (board.redo ()) turned (true); });
        key ("<Control>plus|<Control>equal|<Control>KP_Add", () => canvas.zoom_by (1.25));
        key ("<Control>minus|<Control>KP_Subtract", () => canvas.zoom_by (0.8));
        key ("<Control>0", () => canvas.zoom_fit ());
        key ("Page_Down", () => go_page (1));
        key ("Page_Up", () => go_page (-1));
        key ("<Control>n", () => { board.add_page (); turned (); changed (); });
        key ("<Control>p", () => print_board ());
        key ("F11", () => { if (fullscreened) unfullscreen (); else fullscreen (); });
        var o = new Gtk.ShortcutController ();
        o.scope = Gtk.ShortcutScope.GLOBAL;
        o.add_shortcut (new Gtk.Shortcut (Gtk.ShortcutTrigger.parse_string ("<Control>o"), new Gtk.CallbackAction (() => { open_board.begin (); return true; })));
        ((Gtk.Widget) this).add_controller (o);
        var esc = new Gtk.EventControllerKey ();
        esc.key_pressed.connect ((k, c, m) => {
            if (k != Gdk.Key.Escape || !fullscreened) return false;
            unfullscreen ();
            return true;
        });
        ((Gtk.Widget) this).add_controller (esc);
        notify["fullscreened"].connect (() => { bar.visible = !fullscreened; });

        close_request.connect (() => {
            if (flush ()) return false;
            leave_unsaved.begin ();
            return true;
        });

        if (example != null) use_board (example, false); else show_list ();
    }

    private delegate void Act ();

    /// A shortcut for when a board is open; what's typed in a field or a text comes first.
    private void key (string trigger, owned Act act) {
        var c = new Gtk.ShortcutController ();
        c.scope = Gtk.ShortcutScope.MANAGED;
        c.add_shortcut (new Gtk.Shortcut (Gtk.ShortcutTrigger.parse_string (trigger), new Gtk.CallbackAction (() => {
            if (board == null || stack.visible_child_name != "board" || get_focus () is Gtk.Text) return false;
            act ();
            return true;
        })));
        ((Gtk.Widget) this).add_controller (c);
    }

    // ── one board ──

    private Gtk.Widget board_page () {
        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        bar.margin_start = bar.margin_end = 14;
        bar.margin_top = bar.margin_bottom = 10;
        var boards = Crimson.pill ("Boards");
        boards.tooltip_text = "Your boards";
        boards.clicked.connect (() => { if (flush ()) show_list (); else tell_unsaved (); });
        bar.append (boards);
        title_entry.hexpand = true;
        title_entry.width_chars = 6;
        title_entry.placeholder_text = "Title";
        title_entry.update_property (Gtk.AccessibleProperty.LABEL, "Title of the board", -1);
        title_entry.changed.connect (() => { if (!filling && board != null) { board.title = title_entry.text; changed (); } });
        title_entry.activate.connect (() => canvas.grab_focus ());
        bar.append (title_entry);
        var timer = Crimson.pill ("Timer");
        timer.clicked.connect (() => { clock.visible = !clock.visible; if (clock.visible) start.grab_focus (); });
        bar.append (timer);
        full.tooltip_text = "Full screen (F11)";
        full.clicked.connect (() => { fullscreen (); canvas.grab_focus (); });
        bar.append (full);
        bar.append (more_key ());
        Crimson.on_glass (bar);
        page.append (bar);

        var over_board = new Gtk.Overlay ();
        over_board.child = canvas;
        over_board.add_overlay (clock_panel ());
        over_board.hexpand = over_board.vexpand = true;
        var middle = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        middle.append (tool_rail ());
        middle.append (over_board);
        page.append (Crimson.deck_sheet (middle, "over-foot"));

        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        foot.margin_start = foot.margin_end = 14;
        foot.margin_top = 8;
        foot.margin_bottom = 12;
        undo = small ("edit-undo-symbolic", "Undo (Ctrl+Z)", () => { if (board.undo ()) turned (true); });
        redo = small ("edit-redo-symbolic", "Redo (Ctrl+Shift+Z)", () => { if (board.redo ()) turned (true); });
        back = small ("go-previous-symbolic", "Page before (Page Up)", () => go_page (-1));
        next = small ("go-next-symbolic", "Next page (Page Down)", () => go_page (1));
        var add = small ("list-add-symbolic", "New page (Ctrl+N)", () => { board.add_page (); turned (); changed (); });
        zoom = Crimson.pill ("100%");
        zoom.tooltip_text = "Show the whole page (Ctrl+0)";
        zoom.valign = Gtk.Align.CENTER;
        zoom.clicked.connect (() => canvas.zoom_fit ());
        smaller = small ("zoom-out-symbolic", "Smaller (Ctrl+−)", () => canvas.zoom_by (0.8));
        larger = small ("zoom-in-symbolic", "Larger (Ctrl++)", () => canvas.zoom_by (1.25));
        var gap = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        gap.hexpand = true;
        var gap2 = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        gap2.hexpand = true;
        foreach (var w in new Gtk.Widget[] { undo, redo, gap, back, place, next, add, gap2, smaller, zoom, larger }) foot.append (w);
        Crimson.on_glass (foot);
        page.append (foot);
        return page;
    }

    private Gtk.Button small (string icon, string tip, owned Act act) {
        var b = new Gtk.Button.from_icon_name (icon);
        b.add_css_class ("flat");
        b.valign = Gtk.Align.CENTER;
        b.tooltip_text = tip;
        b.update_property (Gtk.AccessibleProperty.LABEL, tip, -1);
        b.clicked.connect (() => act ());
        return b;
    }

    /// The tools, colours and widths, two across.
    private Gtk.Widget tool_rail () {
        var grid = new Gtk.Grid ();
        grid.row_spacing = grid.column_spacing = 4;
        grid.margin_start = grid.margin_end = 8;
        grid.margin_top = grid.margin_bottom = 10;
        string[] names = { "Choose and move (V)", "Move about (H)", "Pen (P)", "Rubber (E)", "Line (L)", "Arrow (A)", "Box (B)", "Oval (O)", "Text (T)" };
        for (int i = 0; i < names.length; i++) {
            var t = (Tool) i;
            var b = tool_key (names[i], tools.length > 0 ? tools[0] : null, (cr, r, g, bl) => tool_picture (cr, t));
            b.toggled.connect (() => { if (b.active && !filling) canvas.choose_tool (t); });
            tools += b;
            grid.attach (b, i % 2, i / 2);
        }
        for (int i = 0; i < Mark.COLOURS.length; i++) {
            var c = Mark.COLOURS[i];
            var b = tool_key ("%s (%d)".printf (i == 0 ? "Black, or white on a dark board" : c.substring (0, 1).up () + c.substring (1), i + 1), colours.length > 0 ? colours[0] : null, (cr) => {
                double r, g, bl;
                Drawing.rgb (c, board != null && board.dark, out r, out g, out bl);
                cr.arc (12, 12, 8, 0, 2 * Math.PI);
                cr.set_source_rgb (r, g, bl);
                cr.fill_preserve ();
                cr.set_source_rgba (0.5, 0.5, 0.5, 1);
                cr.set_line_width (1);
                cr.stroke ();
            });
            if (i == 0) b.margin_top = 10;
            b.toggled.connect (() => { if (b.active && !filling) canvas.choose_colour (c); });
            colours += b;
            grid.attach (b, i % 2, 5 + i / 2);
        }
        colours[1].margin_top = 10;
        string[] sizes = { "Thin", "Medium", "Thick" };
        for (int i = 0; i < 3; i++) {
            int n = i;
            var b = tool_key (sizes[i], weights.length > 0 ? weights[0] : null, (cr) => {
                cr.set_line_width (2 + n * 3);
                cr.move_to (5, 12);
                cr.line_to (19, 12);
                cr.stroke ();
            });
            if (i < 2) b.margin_top = 10;
            b.toggled.connect (() => { if (b.active && !filling) canvas.choose_weight (n); });
            weights += b;
            grid.attach (b, i % 2, 8 + i / 2);
        }
        var s = new Gtk.ScrolledWindow ();
        s.hscrollbar_policy = Gtk.PolicyType.NEVER;
        s.child = grid;
        return s;
    }

    private delegate void Picture (Cairo.Context cr, double r, double g, double b);

    /// One of a group of keys with a picture 24 across.
    private Gtk.ToggleButton tool_key (string name, Gtk.ToggleButton? group, owned Picture picture) {
        var b = new Gtk.ToggleButton ();
        var d = new Gtk.DrawingArea ();
        d.content_width = d.content_height = 24;
        d.set_draw_func ((a, cr, w, h) => {
            var c = d.get_color ();
            cr.set_source_rgba (c.red, c.green, c.blue, c.alpha);
            cr.set_line_width (2);
            cr.set_line_cap (Cairo.LineCap.ROUND);
            cr.set_line_join (Cairo.LineJoin.ROUND);
            picture (cr, c.red, c.green, c.blue);
        });
        b.child = d;
        b.add_css_class ("deck-key");
        b.tooltip_text = name;
        b.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        if (group != null) b.group = group;
        return b;
    }

    private static void tool_picture (Cairo.Context cr, Tool t) {
        switch (t) {
        case Tool.CHOOSE:
            cr.move_to (7, 4); cr.line_to (7, 18); cr.line_to (10.5, 14.5); cr.line_to (13, 20); cr.line_to (15.5, 19); cr.line_to (13, 13.5); cr.line_to (18, 13.5); cr.close_path ();
            cr.fill ();
            return;
        case Tool.HAND:                 // four ways
            cr.move_to (12, 3); cr.line_to (12, 21); cr.move_to (3, 12); cr.line_to (21, 12);
            cr.move_to (9.5, 5.5); cr.line_to (12, 3); cr.line_to (14.5, 5.5); cr.move_to (9.5, 18.5); cr.line_to (12, 21); cr.line_to (14.5, 18.5);
            cr.move_to (5.5, 9.5); cr.line_to (3, 12); cr.line_to (5.5, 14.5); cr.move_to (18.5, 9.5); cr.line_to (21, 12); cr.line_to (18.5, 14.5);
            break;
        case Tool.PEN:
            cr.move_to (4, 20); cr.line_to (5.5, 15); cr.line_to (16, 4.5); cr.line_to (19.5, 8); cr.line_to (9, 18.5); cr.close_path ();
            break;
        case Tool.RUBBER:
            cr.move_to (4, 14); cr.line_to (13, 5); cr.line_to (20, 12); cr.line_to (13, 19); cr.line_to (9, 19); cr.close_path ();
            cr.move_to (8.5, 9.5); cr.line_to (15.5, 16.5);
            break;
        case Tool.LINE: cr.move_to (5, 19); cr.line_to (19, 5); break;
        case Tool.ARROW: cr.move_to (5, 19); cr.line_to (19, 5); cr.move_to (11, 5); cr.line_to (19, 5); cr.line_to (19, 13); break;
        case Tool.BOX: cr.rectangle (4, 6, 16, 12); break;
        case Tool.OVAL:
            cr.save (); cr.translate (12, 12); cr.scale (9, 6.5); cr.arc (0, 0, 1, 0, 2 * Math.PI); cr.restore ();
            break;
        case Tool.TEXT: cr.move_to (5, 5); cr.line_to (19, 5); cr.move_to (12, 5); cr.line_to (12, 20); break;
        }
        cr.stroke ();
    }

    private Gtk.Widget more_key () {
        var b = new Gtk.MenuButton ();
        b.label = "More";
        b.add_css_class ("pill");
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        var pop = new Gtk.Popover ();
        pop.child = box;
        b.popover = pop;
        box.append (menu_row (pop, "Print…", () => print_board ()));
        box.append (menu_row (pop, "Save as PDF…", () => save_pdf.begin ()));
        box.append (menu_row (pop, "Save a copy…", () => save_copy.begin ()));
        box.append (menu_row (pop, "Full screen", () => { fullscreen (); canvas.grab_focus (); }));
        box.append (menu_row (pop, "Delete this page", () => { board.remove_page (); turned (); changed (); }));
        foreach (var c in new Gtk.CheckButton[] { dots, dark }) { c.margin_start = 10; c.margin_top = c.margin_bottom = 6; box.append (c); }
        dots.toggled.connect (() => { if (!filling) { board.dots = dots.active; canvas.redraw (); changed (); } });
        dark.toggled.connect (() => { if (!filling) { board.dark = dark.active; canvas.redraw (); changed (); } });
        return b;
    }

    private Gtk.Widget menu_row (Gtk.Popover pop, string name, owned Act act) {
        var k = Crimson.nav (name);
        k.clicked.connect (() => { pop.popdown (); act (); });
        return k;
    }

    private void use_board (Board b, bool keep) {
        board = b;
        persist = keep;
        stack.visible_child_name = "board";
        canvas.show_board (b);
        filling = true;
        title_entry.text = b.title;
        filling = false;
        refresh ();
        canvas.grab_focus ();
    }

    /// Sets the keys to what the board and the canvas are.
    private void refresh () {
        if (board == null) return;
        filling = true;
        tools[(int) canvas.tool].active = true;
        for (int i = 0; i < colours.length; i++) {
            if (Mark.COLOURS[i] == canvas.colour) colours[i].active = true;
            colours[i].child.queue_draw ();
        }
        weights[canvas.weight].active = true;
        dots.active = board.dots;
        dark.active = board.dark;
        undo.sensitive = board.can_undo;
        redo.sensitive = board.can_redo;
        back.sensitive = board.at > 0;
        next.sensitive = board.at + 1 < board.pages.length;
        place.label = "%d of %d".printf (board.at + 1, board.pages.length);
        zoom.label = "%d%%".printf ((int) Math.round (canvas.zoom * 100));
        filling = false;
    }

    /// Another page is open, or this one is as it was or will be.
    private void turned (bool undone = false) {
        canvas.show_page (undone);
        if (undone) changed ();
    }

    private void go_page (int by) {
        int to = board.at + by;
        if (to < 0 || to >= board.pages.length) return;
        board.at = to;
        turned ();
    }

    /// Asks for the words of a text, where they'll be.
    private void write (double x, double y, Mark? mark) {
        var view = new Gtk.TextView ();
        view.buffer.text = mark == null ? "" : mark.text;
        view.wrap_mode = Gtk.WrapMode.NONE;
        view.left_margin = view.right_margin = view.top_margin = view.bottom_margin = 8;
        view.accepts_tab = false;
        view.update_property (Gtk.AccessibleProperty.LABEL, "Words to put on the board", -1);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.set_size_request (260, 90);
        scroll.child = view;
        var ok = Crimson.pill ("Put on the board", true);
        ok.tooltip_text = "Put on the board (Ctrl+Enter)";
        ok.halign = Gtk.Align.END;
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        box.append (scroll);
        box.append (ok);
        var pop = new Gtk.Popover ();
        pop.child = box;
        pop.set_parent (canvas);
        pop.pointing_to = canvas.on_screen (x, y);
        ok.clicked.connect (() => pop.popdown ());
        var keys = new Gtk.EventControllerKey ();
        keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        keys.key_pressed.connect ((k, c, m) => {
            if ((k != Gdk.Key.Return && k != Gdk.Key.KP_Enter) || (m & Gdk.ModifierType.CONTROL_MASK) == 0) return false;
            pop.popdown ();
            return true;
        });
        view.add_controller (keys);
        var on = board;
        var page = board.page;
        // closed any way, the words are kept: undo takes them back
        pop.closed.connect (() => {
            if (board == on && board.page == page) canvas.put_text (x, y, view.buffer.text, mark);
            Idle.add (() => { pop.unparent (); canvas.grab_focus (); return Source.REMOVE; });
        });
        pop.popup ();
        view.grab_focus ();
    }

    // ── the timer ──

    private Gtk.Widget clock_panel () {
        clock.halign = Gtk.Align.END;
        clock.valign = Gtk.Align.START;
        clock.margin_top = clock.margin_end = 14;
        clock.visible = false;
        var a = new Pango.AttrList ();
        a.insert (new Pango.AttrSize (54 * Pango.SCALE));
        a.insert (Pango.attr_weight_new (Pango.Weight.BOLD));
        a.insert (new Pango.AttrFontFeatures ("tnum=1"));
        face.attributes = a;
        over.halign = Gtk.Align.CENTER;
        over.visible = false;
        clock.append (over);
        clock.append (face);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        row.halign = Gtk.Align.CENTER;
        minutes.value = countdown.minutes;
        minutes.update_property (Gtk.AccessibleProperty.LABEL, "Minutes", -1);
        minutes.value_changed.connect (() => { countdown.set_to (minutes.get_value_as_int ()); show_clock (); });
        start.valign = Gtk.Align.CENTER;
        start.clicked.connect (() => {
            int64 now = get_monotonic_time ();
            if (countdown.running) countdown.pause (now); else countdown.start (now);
            show_clock ();
        });
        var again = small ("view-refresh-symbolic", "Start over", () => { countdown.reset (); show_clock (); });
        var shut = small ("window-close-symbolic", "Put the timer away", () => { countdown.reset (); show_clock (); clock.visible = false; canvas.grab_focus (); });
        minutes.halign = Gtk.Align.CENTER;
        clock.append (minutes);
        row.append (start);
        row.append (again);
        row.append (shut);
        clock.append (row);
        show_clock ();
        return clock;
    }

    private void show_clock () {
        int left = countdown.seconds (get_monotonic_time ());
        face.label = Countdown.face (left);
        over.visible = left == 0;
        start.label = countdown.running ? "Pause" : "Start";
        if (countdown.running && tick == 0) tick = Timeout.add (100, () => {
            if (countdown.finish (get_monotonic_time ())) {
                get_display ().beep ();
                clock.visible = true;
                start.update_property (Gtk.AccessibleProperty.DESCRIPTION, "Time's up", -1);
            }
            if (!countdown.running) tick = 0;
            show_clock ();
            return countdown.running;
        });
        if (countdown.running) start.reset_property (Gtk.AccessibleProperty.DESCRIPTION);
    }

    // ── saving ──

    private void changed () {
        refresh ();
        if (!persist) return;
        unsaved = true;
        if (save_timer != 0) Source.remove (save_timer);
        save_timer = Timeout.add (700, () => { save_timer = 0; if (!flush ()) tell_unsaved (); return Source.REMOVE; });
    }

    /// Saves what's waiting. False, with the reason in words, when it can't be.
    private bool flush () {
        if (save_timer != 0) { Source.remove (save_timer); save_timer = 0; }
        if (!unsaved || board == null) return true;
        try {
            board.write_to (board.path);
            unsaved = false;
            told = false;
            return true;
        } catch (Error e) {
            message = "Your changes couldn't be saved: %s. Save a copy, under More, to keep them somewhere else.".printf (e.message);
            return false;
        }
    }

    /// Said once, not at every try.
    private void tell_unsaved () {
        if (!told) Crimson.tell.begin (this, "Your changes aren't saved", message);
        told = true;
        message = "";
    }

    private async void leave_unsaved () {
        int a = yield Crimson.ask (this, "Close without saving?", message, { "Close without saving", "Cancel" }, 1, 0, true);
        if (a == 0) { unsaved = false; close (); } else message = "";
    }

    // ── your boards ──

    public void open_path (string path) {
        if (!flush ()) { tell_unsaved (); return; }          // what's open stays open until it's safe
        try {
            use_board (Board.load (path), true);
        } catch (Error e) {
            message = "%s can't be opened. %s.".printf (Path.get_basename (path), e.message);
            show_list ();
        }
    }

    private void show_list () {
        board = null;
        countdown.reset ();
        show_clock ();
        clock.visible = false;
        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
        col.margin_start = col.margin_end = 22;
        col.margin_top = col.margin_bottom = 20;
        col.append (Crimson.display ("Your boards"));
        col.append (Crimson.muted ("Draw and write with a group on pages without edges. Boards are kept in Documents, in the Whiteboards folder."));
        if (message != "") {
            var p = Crimson.panel ();
            p.append (plain (message));
            col.append (p);
            message = "";
        }
        var make = Crimson.panel ();
        make.append (Crimson.kicker ("New board"));
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var name = new Gtk.Entry ();
        name.placeholder_text = "What it's about";
        name.hexpand = true;
        name.update_property (Gtk.AccessibleProperty.LABEL, "Title of the new board", -1);
        var go = Crimson.pill ("Start drawing", true);
        go.valign = Gtk.Align.CENTER;
        name.activate.connect (() => new_board (name.text.strip ()));
        go.clicked.connect (() => new_board (name.text.strip ()));
        row.append (name);
        row.append (go);
        make.append (row);
        col.append (make);

        var there = Crimson.panel ();
        there.append (Crimson.kicker ("On this computer"));
        var files = new GenericArray<string> ();
        try {
            var dir = Dir.open (home ());
            string? f;
            while ((f = dir.read_name ()) != null) if (f.has_suffix (".board") && !f.has_prefix (".")) files.add (Path.build_filename (home (), f));
        } catch (Error e) { }               // no folder yet
        files.sort ((a, b) => Path.get_basename (a).collate (Path.get_basename (b)));
        for (int i = 0; i < files.length; i++) there.append (board_row (files[i]));
        if (files.length == 0) there.append (Crimson.empty_state ("text-x-generic-symbolic", "No boards yet", "Start one above, or open a board you've been given."));
        var open = Crimson.pill ("Open a board…");
        open.halign = Gtk.Align.START;
        open.clicked.connect (() => open_board.begin ());
        there.append (open);
        col.append (there);
        list.child = col;
        stack.visible_child_name = "list";
        name.grab_focus ();
    }

    private Gtk.Widget board_row (string path) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        words.hexpand = true;
        row.append (words);
        try {
            var b = Board.load (path);
            words.append (plain (b.name, true));
            words.append (Crimson.muted (b.pages.length == 1 ? "1 page" : "%d pages".printf (b.pages.length)));
            var k = Crimson.pill ("Open");
            k.valign = Gtk.Align.CENTER;
            k.update_property (Gtk.AccessibleProperty.LABEL, "Open " + b.name, -1);
            k.clicked.connect (() => open_path (path));
            row.append (k);
        } catch (Error e) {
            words.append (plain (Path.get_basename (path), true));
            words.append (Crimson.muted (e.message + "."));
        }
        return row;
    }

    private static Gtk.Label plain (string text, bool strong = false) {
        var l = new Gtk.Label (text);
        l.wrap = true;
        l.wrap_mode = Pango.WrapMode.WORD_CHAR;
        l.xalign = 0;
        if (strong) l.add_css_class ("h2");
        return l;
    }

    private void new_board (string title) {
        var b = new Board (title);
        try {
            DirUtils.create_with_parents (home (), 0755);
            b.path = Board.free_path (home (), title);
            b.write_to (b.path);
            use_board (b, true);
        } catch (Error e) {
            message = "The board couldn't be started: %s.".printf (e.message);
            show_list ();
        }
    }

    private async void open_board () {
        var f = yield choose ("Open a board", "Whiteboards", { "*.board" });
        if (f != null) open_path (f);
    }

    /// A file on this computer the person picks, or null.
    private async string? choose (string title, string kind, string[] patterns) {
        var d = new Gtk.FileDialog ();
        d.title = title;
        var filter = new Gtk.FileFilter ();
        filter.name = kind;
        foreach (var p in patterns) filter.add_pattern (p);
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (filter);
        d.filters = filters;
        try {
            var f = yield d.open (this, null);
            if (f.get_path () != null) return f.get_path ();
            yield Crimson.tell (this, "That file isn't on this computer", "Copy it here first, then open the copy.");
        } catch (Error e) { }                // cancelled
        return null;
    }

    private async string? choose_new (string title, string name) {
        var d = new Gtk.FileDialog ();
        d.title = title;
        d.initial_name = name;
        try {
            var f = yield d.save (this, null);
            if (f.get_path () != null) return f.get_path ();
            yield Crimson.tell (this, "That place isn't on this computer", "Save it here first, then copy it there.");
        } catch (Error e) { }                // cancelled
        return null;
    }

    // ── printing and passing on ──

    private void print_board () {
        var op = new Gtk.PrintOperation ();
        op.unit = Gtk.Unit.POINTS;
        op.use_full_page = true;            // the pages have margins of their own
        op.job_name = board.name;
        op.n_pages = board.pages.length;
        var setup = new Gtk.PageSetup ();
        setup.set_orientation (Gtk.PageOrientation.LANDSCAPE);
        op.default_page_setup = setup;
        var b = board;
        op.draw_page.connect ((c, n) => Drawing.sheet (c.get_cairo_context (), b.pages[n], c.get_width (), c.get_height ()));
        try {
            op.run (Gtk.PrintOperationAction.PRINT_DIALOG, this);
        } catch (Error e) {
            Crimson.tell.begin (this, "It couldn't be printed", e.message);
        }
    }

    private async void save_pdf () {
        var b = board;
        var path = yield choose_new ("Save as PDF", Board.clean (b.name) + ".pdf");
        if (path == null) return;
        var paper = new Gtk.PaperSize (Gtk.PaperSize.get_default ());
        try {
            Drawing.write_pdf (path, b, paper.get_height (Gtk.Unit.POINTS), paper.get_width (Gtk.Unit.POINTS));
        } catch (Error e) {
            yield Crimson.tell (this, "The PDF wasn't saved", e.message);
        }
    }

    private async void save_copy () {
        var b = board;
        var path = yield choose_new ("Save a copy", Board.clean (b.name) + ".board");
        if (path == null) return;
        // it's known by its name; one that's there already is never written over without being asked about
        if (!path.has_suffix (".board") && !FileUtils.test (path + ".board", FileTest.EXISTS)) path += ".board";
        try {
            b.write_to (path);
        } catch (Error e) {
            yield Crimson.tell (this, "The copy wasn't saved", e.message);
        }
    }

    // ── for pictures (--page) ──

    public void start_on (string page) {
        if (page == "timer") clock.visible = true;
        else if (page == "full") fullscreen ();
        else if (page == "dark" && board != null) { board.dark = true; canvas.redraw (); }
    }
}

}

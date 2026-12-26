// SPDX-License-Identifier: GPL-3.0-or-later
// One open document: its bar, the tools for what's being done, the pages with what's beside them, and saving.
namespace Folio {

public enum Doing {
    READ, COMMENT, SIGN, PAGES, REDACT;

    public unowned string words () {
        switch (this) {
        case COMMENT: return "Comment";
        case SIGN: return "Fill and sign";
        case PAGES: return "Pages";
        case REDACT: return "Redact";
        default: return "Read";
        }
    }
}

public class DocumentPage : Gtk.Box {
    private const string[] COLOURS = { "#C8102E", "#F08000", "#FFD400", "#2E9E4F", "#1F6FD0", "#101010" };
    private const string[] COLOUR_NAMES = { "Red", "Orange", "Yellow", "Green", "Blue", "Black" };
    private const double[] WIDTHS = { 1, 2, 5 };
    private const string[] STAMPS = { "Approved", "Not approved", "Draft", "Paid", "Received", "Copy", "Void" };

    public Work work { get; private set; }
    public PageView view { get; private set; }
    public string called { get; private set; }
    public Doing mode { get; private set; default = Doing.READ; }
    private Gtk.Window window;
    private Tools tools;
    private File? file;
    private File? near = null;              // what it was opened from or saved to last, for where a copy goes
    private string? etag = null;
    private string beside = "";             // what a copy is to be called, once the file itself isn't to be saved over
    private string? lock_with = null;       // a password given since it was opened
    private bool unlocked = false;
    private bool lock_changed = false;
    private bool vouched = false;            // someone's certificate signature is on it, and saving breaks that
    private string signatures = "";
    private bool compact = false;
    private bool filling = false;           // the keys are being set, not pressed
    private int busy = 0;

    private Thumbs thumbs;
    private PageTable table;
    private BookmarkList bookmarks;
    private Gtk.ScrolledWindow scroller = new Gtk.ScrolledWindow ();
    private Gtk.Stack middle = new Gtk.Stack ();
    private Gtk.Box side = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Stack side_stack = new Gtk.Stack ();
    private Gtk.ToggleButton[] side_keys = {};
    private Gtk.Overlay stage = new Gtk.Overlay ();
    private Gtk.Box bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    private Gtk.Box low_bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    private Gtk.Box foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
    private Gtk.Box sheet;
    private Gtk.Label title = new Gtk.Label ("");
    private Gtk.Label status = new Gtk.Label ("");
    private Gtk.Box modes = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.ScrolledWindow modes_scroll = new Gtk.ScrolledWindow ();
    private Gtk.ToggleButton[] mode_keys = {};
    private Gtk.Button save_key;
    private Gtk.Stack strips = new Gtk.Stack ();
    private Gtk.ScrolledWindow strip_scroll = new Gtk.ScrolledWindow ();
    private GenericArray<Gtk.ToggleButton> tool_keys = new GenericArray<Gtk.ToggleButton> ();
    private Tool[] tool_of = {};
    private Gtk.ToggleButton[] colour_keys = {};
    private Gtk.ToggleButton[] width_keys = {};
    private Gtk.SpinButton letters = new Gtk.SpinButton.with_range (6, 96, 1);
    private Gtk.Label marked = Crimson.muted ("");
    private Gtk.Button redact_key;
    private Gtk.Label picked = Crimson.muted ("");
    private Gtk.Widget[] page_keys = {};
    private Gtk.Box kept = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
    private Gtk.MenuButton sign_key = new Gtk.MenuButton ();
    private Gtk.Widget? form_notice = null;
    private Gtk.Box notices = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Button undo;
    private Gtk.Button redo;
    private Gtk.ToggleButton side_key = new Gtk.ToggleButton ();
    private Gtk.Button back;
    private Gtk.Button next;
    private Gtk.Button smaller;
    private Gtk.Button larger;
    private Gtk.Entry page_entry = new Gtk.Entry ();
    private Gtk.Label page_count = new Gtk.Label ("");
    private Gtk.MenuButton zoom = new Gtk.MenuButton ();
    private Gtk.CheckButton two = new Gtk.CheckButton.with_label ("Two pages side by side");
    private Gtk.Spinner spinner = new Gtk.Spinner ();
    private FindBar find;
    private string pen = "#C8102E";
    private string felt = "#FFD400";

    public signal void home ();
    public signal void retitled ();

    /// <file>: where it's saved, or null while it has no place of its own yet; <beside> is then what to call it.
    public DocumentPage (Gtk.Window window, Tools tools, Work work, string name, File? file, string? etag) {
        Object (orientation: Gtk.Orientation.VERTICAL);
        this.window = window;
        this.tools = tools;
        this.work = work;
        this.called = name;
        this.file = near = file;
        this.etag = etag;
        view = new PageView (work, scroller);
        view.who = Kept.name ();
        thumbs = new Thumbs (work, view);
        table = new PageTable (work, thumbs);
        bookmarks = new BookmarkList (work, view, window);
        find = new FindBar (work, view);
        // (the pages say for themselves where to scroll to)
        var port = new Gtk.Viewport (null, null);
        port.scroll_to_focus = false;
        port.child = view;
        scroller.child = port;
        build ();
        work.changed.connect (() => refresh ());
        view.moved.connect (() => refresh ());
        view.write.connect ((m, fresh, at) => write (m, fresh, at));
        view.follow.connect ((web) => follow.begin (web));
        view.menu.connect ((x, y) => menu (x, y));
        view.trouble.connect ((words) => Crimson.tell.begin (window, "Not yet", words));
        table.picked.connect (() => refresh ());
        table.open.connect ((n) => { switch_to (Doing.READ); view.go (n); });
        table.none_left.connect (() => Crimson.tell.begin (window, "A PDF has to have a page", "To start afresh, put a blank page in first."));
        find.mark_all.connect (() => mark_found ());
        look_over.begin ();
        refresh ();
    }

    /// Stops the readers and puts the working copies away.
    public void close () {
        foreach (var s in work.sources) s.stop ();
        tools.clear ();
    }

    public bool unsaved { get { return work.unsaved || lock_changed; } }

    // ── how it's laid out ──

    private void build () {
        bar.margin_start = bar.margin_end = 14;
        bar.margin_top = bar.margin_bottom = 10;
        bar.append (Parts.key ("Home", "Open, combine or make a PDF", () => home ()));
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        words.hexpand = true;
        words.valign = Gtk.Align.CENTER;
        title.xalign = 0;
        title.ellipsize = Pango.EllipsizeMode.MIDDLE;
        title.add_css_class ("app-name");
        status.xalign = 0;
        status.ellipsize = Pango.EllipsizeMode.END;
        status.add_css_class ("caption");
        words.append (title);
        words.append (status);
        bar.append (words);
        bar.append (spinner);
        modes.add_css_class ("deck-seg");
        modes.valign = Gtk.Align.CENTER;
        for (int i = 0; i <= (int) Doing.REDACT; i++) {
            var m = (Doing) i;
            var b = new Gtk.ToggleButton.with_label (m.words ());
            if (i > 0) b.group = mode_keys[0];
            b.toggled.connect (() => { if (b.active && !filling) switch_to (m); });
            mode_keys += b;
            modes.append (b);
        }
        modes.update_property (Gtk.AccessibleProperty.LABEL, "What to do", -1);
        bar.append (modes);
        bar.append (save_key = Parts.key ("Save", "Save (Ctrl+S)", () => save.begin (), true));
        bar.append (more_key ());
        Crimson.on_glass (bar);
        append (bar);

        modes_scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
        modes_scroll.hexpand = true;
        low_bar.append (modes_scroll);
        low_bar.margin_start = low_bar.margin_end = 14;
        low_bar.margin_bottom = 10;
        low_bar.visible = false;
        Crimson.on_glass (low_bar);
        append (low_bar);

        strips.hhomogeneous = strips.vhomogeneous = false;
        strips.add_named (new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0), "0");
        strips.add_named (comment_strip (), "1");
        strips.add_named (sign_strip (), "2");
        strips.add_named (pages_strip (), "3");
        strips.add_named (redact_strip (), "4");
        strip_scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
        strip_scroll.child = strips;
        strip_scroll.add_css_class ("folio-strip");
        side.add_css_class ("folio-list");
        table.add_css_class ("folio-list");

        build_side ();
        middle.add_named (scroller, "view");
        middle.add_named (table, "table");
        middle.hexpand = middle.vexpand = true;
        stage.child = middle;
        find.halign = Gtk.Align.END;
        find.valign = Gtk.Align.START;
        find.margin_top = 10;
        find.margin_end = 18;
        find.margin_start = 10;
        find.visible = false;
        stage.add_overlay (find);
        var across = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        across.append (side);
        across.append (stage);
        across.vexpand = true;
        var all = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        all.append (notices);
        all.append (strip_scroll);
        all.append (across);
        sheet = Crimson.deck_sheet (all, "under-bar over-foot");
        append (sheet);
        append (build_foot ());
        strip_scroll.visible = false;
    }

    private void build_side () {
        var seg = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        seg.add_css_class ("deck-seg");
        seg.halign = Gtk.Align.CENTER;
        seg.margin_top = 10;
        seg.margin_bottom = 6;
        seg.margin_start = seg.margin_end = 8;
        string[] names = { "Pages", "Bookmarks", "Comments" };
        Gtk.Widget[] what = { new PageList (work, view, thumbs), bookmarks, new CommentList (work, view) };
        for (int i = 0; i < 3; i++) {
            var b = new Gtk.ToggleButton.with_label (names[i]);
            if (i > 0) b.group = side_keys[0];
            var n = names[i];
            b.toggled.connect (() => { if (b.active) side_stack.visible_child_name = n; });
            side_keys += b;
            seg.append (b);
            side_stack.add_named (what[i], n);
        }
        side.append (seg);
        side_stack.vexpand = true;
        side.append (side_stack);
        side.set_size_request (264, -1);
        side_keys[0].active = true;
    }

    /// Opens what's beside the pages: "Pages", "Bookmarks" or "Comments".
    public void show_side (string name) {
        side_key.active = true;
        foreach (var k in side_keys) if (k.label == name) k.active = true;
    }

    private Gtk.Widget build_foot () {
        foot.margin_start = foot.margin_end = 14;
        foot.margin_top = 8;
        foot.margin_bottom = 12;
        side_key.icon_name = "sidebar-show-symbolic";
        side_key.add_css_class ("flat");
        side_key.valign = Gtk.Align.CENTER;
        side_key.tooltip_text = "Pages, bookmarks and comments (F9)";
        side_key.update_property (Gtk.AccessibleProperty.LABEL, "Pages, bookmarks and comments", -1);
        side_key.focus_on_click = false;
        side_key.active = true;
        side_key.toggled.connect (() => arrange ());
        undo = Parts.small ("edit-undo-symbolic", "Undo (Ctrl+Z)", () => { view.commit (); work.undo (); });
        redo = Parts.small ("edit-redo-symbolic", "Redo (Ctrl+Shift+Z)", () => { view.commit (); work.redo (); });
        back = Parts.small ("go-previous-symbolic", "Page before (Page Up)", () => view.go (view.current - 1));
        next = Parts.small ("go-next-symbolic", "Next page (Page Down)", () => view.go (view.current + 1));
        page_entry.width_chars = page_entry.max_width_chars = 4;
        page_entry.xalign = 0.5f;
        page_entry.valign = Gtk.Align.CENTER;
        page_entry.input_purpose = Gtk.InputPurpose.DIGITS;
        page_entry.update_property (Gtk.AccessibleProperty.LABEL, "Page", -1);
        page_entry.activate.connect (() => {
            int n;
            if (int.try_parse (page_entry.text.strip (), out n)) view.go (n - 1);
            view.grab_focus ();
            refresh ();
        });
        var look = Parts.small ("edit-find-symbolic", "Find words (Ctrl+F)", () => open_find ());
        smaller = Parts.small ("zoom-out-symbolic", "Smaller (Ctrl+−)", () => view.zoom_to (view.zoom / 1.2));
        larger = Parts.small ("zoom-in-symbolic", "Larger (Ctrl++)", () => view.zoom_to (view.zoom * 1.2));
        zoom.label = "100%";
        zoom.add_css_class ("pill");
        zoom.valign = Gtk.Align.CENTER;
        zoom.tooltip_text = "How large the pages are";
        zoom.direction = Gtk.ArrowType.UP;
        var pop = new Gtk.Popover ();
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        box.append (Parts.menu_row (pop, "As wide as the window  (Ctrl+0)", () => view.fit_to (Fit.WIDTH)));
        box.append (Parts.menu_row (pop, "Whole page  (Ctrl+9)", () => view.fit_to (Fit.PAGE)));
        box.append (Parts.menu_row (pop, "Actual size  (Ctrl+1)", () => view.zoom_to (1)));
        two.margin_start = 10;
        two.margin_top = two.margin_bottom = 6;
        two.toggled.connect (() => { if (!filling) view.pair_pages (two.active); });
        box.append (two);
        box.append (Parts.menu_row (pop, "Full screen  (F11)", () => full_screen ()));
        pop.child = box;
        zoom.popover = pop;
        foreach (var w in new Gtk.Widget[] { side_key, undo, redo, Parts.gap (), back, page_entry, page_count, next, Parts.gap (), look, smaller, zoom, larger }) foot.append (w);
        Crimson.on_glass (foot);
        return foot;
    }

    private Gtk.Widget more_key () {
        var b = new Gtk.MenuButton ();
        b.label = "More";
        b.add_css_class ("pill");
        b.valign = Gtk.Align.CENTER;
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        var pop = new Gtk.Popover ();
        pop.child = box;
        b.popover = pop;
        box.append (Parts.menu_row (pop, "Print…", () => print.begin ()));
        box.append (Parts.menu_row (pop, "Save as…", () => save_as.begin ()));
        box.append (Parts.menu_row (pop, "Save a smaller copy…", () => { var o = options (); o.smaller = true; save_copy.begin (o, "smaller"); }));
        box.append (Parts.menu_row (pop, "Save a copy nobody can change back…", () => { var o = options (); o.flat = true; save_copy.begin (o, "final"); }));
        box.append (Parts.menu_row (pop, "Extract or split pages…", () => extract.begin (false)));
        box.append (Parts.menu_row (pop, "Save the pages as pictures…", () => export_pictures.begin ()));
        box.append (Parts.menu_row (pop, "Save the words as text…", () => export_text.begin ()));
        box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        box.append (Parts.menu_row (pop, "Password…", () => protect.begin ()));
        box.append (Parts.menu_row (pop, "Details…", () => details.begin ()));
        box.append (Parts.menu_row (pop, "Your name on comments…", () => ask_name.begin ()));
        return b;
    }

    /// Everything where it goes for the window's width.
    public void set_compact (bool on) {
        if (compact == on) return;
        compact = on;
        if (on) { bar.remove (modes); modes_scroll.child = modes; side_key.active = false; }
        else { modes_scroll.child = null; bar.insert_child_after (modes, spinner); side_key.active = true; }
        low_bar.visible = on && !window.fullscreened;
        smaller.visible = larger.visible = redo.visible = back.visible = next.visible = !on;
        arrange ();
    }

    private void arrange () {
        side.visible = side_key.active && mode != Doing.PAGES && !window.fullscreened;
        notices.visible = !window.fullscreened;
        side.hexpand = compact;
        stage.visible = !(compact && side.visible);
        strip_scroll.visible = mode != Doing.READ && !window.fullscreened;
        bar.visible = foot.visible = !window.fullscreened;
        low_bar.visible = compact && !window.fullscreened;
        Crimson.sheet_place (sheet, window.fullscreened ? "bare" : "under-bar over-foot");
    }

    public void full_screen () {
        if (window.fullscreened) window.unfullscreen (); else window.fullscreen ();
        view.grab_focus ();
    }

    public void screen_changed () { arrange (); }

    // ── the tools ──

    private void add_tools (Gtk.Box to, Tool[] which, string[] names) {
        for (int i = 0; i < which.length; i++) {
            var t = which[i];
            var b = Parts.tool_key (names[i], null, (cr) => Parts.tool_picture (cr, t));
            // (the same tool has a key in more than one strip, so they're no group of GTK's)
            b.clicked.connect (() => { if (!filling) choose_tool (t); });
            tool_keys.add (b);
            tool_of += t;
            to.append (b);
        }
    }

    private Gtk.Box strip () {
        var b = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        b.margin_start = b.margin_end = 12;
        b.margin_top = b.margin_bottom = 8;
        return b;
    }

    private Gtk.Widget comment_strip () {
        var b = strip ();
        add_tools (b, { Tool.CHOOSE, Tool.HIGHLIGHT, Tool.UNDERLINE, Tool.STRIKE, Tool.NOTE, Tool.TEXT, Tool.PEN, Tool.LINE, Tool.ARROW, Tool.BOX, Tool.OVAL },
            { "Choose, move and change (V)", "Highlight (H)", "Underline (U)", "Strike through (K)", "Note (N)", "Text (T)", "Pen (P)", "Line (L)", "Arrow (A)", "Box (B)", "Oval (O)" });
        b.append (stamp_key ());
        add_tools (b, { Tool.RUBBER }, { "Rubber (E)" });
        b.append (Parts.rule ());
        for (int i = 0; i < COLOURS.length; i++) {
            var c = COLOURS[i];
            var k = Parts.tool_key (COLOUR_NAMES[i], colour_keys.length > 0 ? colour_keys[0] : null, (cr) => {
                double r, g, bl;
                Drawing.rgb (c, out r, out g, out bl);
                cr.arc (12, 12, 8, 0, 2 * Math.PI);
                cr.set_source_rgb (r, g, bl);
                cr.fill_preserve ();
                cr.set_source_rgba (0.5, 0.5, 0.5, 1);
                cr.set_line_width (1);
                cr.stroke ();
            });
            k.toggled.connect (() => { if (k.active && !filling) use_colour (c); });
            colour_keys += k;
            b.append (k);
        }
        b.append (Parts.rule ());
        string[] sizes = { "Thin lines", "Medium lines", "Thick lines" };
        for (int i = 0; i < 3; i++) {
            double w = WIDTHS[i];
            var k = Parts.tool_key (sizes[i], width_keys.length > 0 ? width_keys[0] : null, (cr) => {
                cr.set_line_width (w * 1.4 + 0.6);
                cr.move_to (5, 12);
                cr.line_to (19, 12);
                cr.stroke ();
            });
            k.toggled.connect (() => { if (k.active && !filling) use_width (w); });
            width_keys += k;
            b.append (k);
        }
        letters.value = view.letters;
        letters.valign = Gtk.Align.CENTER;
        letters.tooltip_text = "Size of the letters, in points";
        letters.update_property (Gtk.AccessibleProperty.LABEL, "Size of the letters", -1);
        letters.value_changed.connect (() => { if (!filling) use_letters (letters.value); });
        b.append (letters);
        return b;
    }

    private Gtk.Widget stamp_key () {
        var b = new Gtk.MenuButton ();
        var d = new Gtk.DrawingArea ();
        d.content_width = d.content_height = 24;
        d.set_draw_func ((a, cr, w, h) => {
            var c = d.get_color ();
            cr.set_source_rgba (c.red, c.green, c.blue, c.alpha);
            cr.set_line_width (2);
            cr.set_line_join (Cairo.LineJoin.ROUND);
            Parts.tool_picture (cr, Tool.STAMP);
        });
        b.child = d;
        b.valign = Gtk.Align.CENTER;
        b.add_css_class ("flat");
        b.tooltip_text = "Stamp";
        b.update_property (Gtk.AccessibleProperty.LABEL, "Stamp", -1);
        var pop = new Gtk.Popover ();
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        foreach (var s in STAMPS) { var words = s; box.append (Parts.menu_row (pop, s, () => use_stamp (words))); }
        box.append (Parts.menu_row (pop, "Today’s date", () => use_stamp (new DateTime.now_local ().format ("%e %B %Y").strip ())));
        box.append (Parts.menu_row (pop, "Words of your own…", () => own_stamp.begin ()));
        pop.child = box;
        b.popover = pop;
        return b;
    }

    private void use_stamp (string words) { view.stamp = words; choose_tool (Tool.STAMP); }

    private async void own_stamp () {
        var w = yield Dialogs.words (window, "A stamp of your own", "Words", "", "Use it");
        if (w != null) use_stamp (w);
    }

    private Gtk.Widget sign_strip () {
        var b = strip ();
        add_tools (b, { Tool.CHOOSE, Tool.TEXT, Tool.TICK, Tool.CROSS }, { "Fill in the form (V)", "Write anywhere (T)", "Tick (M)", "Cross (X)" });
        sign_key.label = "Signature";
        sign_key.add_css_class ("pill");
        sign_key.valign = Gtk.Align.CENTER;
        sign_key.margin_start = 6;
        var pop = new Gtk.Popover ();
        kept.set_size_request (240, -1);
        pop.child = kept;
        pop.map.connect (() => list_signatures (pop));
        sign_key.popover = pop;
        b.append (sign_key);
        var step = Parts.key ("Next field", "Go to the next field of the form (Tab)", () => view.step_field (1));
        step.margin_start = 6;
        b.append (step);
        return b;
    }

    private void list_signatures (Gtk.Popover pop) {
        while (kept.get_first_child () != null) kept.remove (kept.get_first_child ());
        foreach (var path in Kept.signatures ()) {
            var m = Kept.signature (path);
            if (m == null) continue;
            var d = new Gtk.DrawingArea ();
            d.content_width = 190;
            d.content_height = 52;
            d.set_draw_func ((a, cr, w, h) => {
                cr.set_source_rgb (1, 1, 1);
                cr.paint ();
                var c = m.copy ();
                double s = double.min ((w - 12) / m.box.w, (h - 10) / m.box.h);
                c.box = Rect ((w - m.box.w * s) / 2, (h - m.box.h * s) / 2, m.box.w * s, m.box.h * s);
                Drawing.draw (cr, c);
            });
            var use = new Gtk.Button ();
            use.child = d;
            use.add_css_class ("flat");
            use.update_property (Gtk.AccessibleProperty.LABEL, m.text == "" ? "Use this signature" : "Use the signature " + m.text, -1);
            use.clicked.connect (() => { pop.popdown (); use_signature (m); });
            var where = path;
            kept.append (Parts.row ({ use, Parts.small ("user-trash-symbolic", "Delete this signature from this computer", () => { FileUtils.unlink (where); list_signatures (pop); }) }));
        }
        kept.append (Parts.menu_row (pop, "New signature…", () => new_signature.begin ()));
    }

    private void use_signature (Mark m) {
        view.signature = m;
        choose_tool (Tool.SIGNATURE);
    }

    private async void new_signature () {
        var s = yield Dialogs.signature (window);
        if (s == null) return;
        if (s.keep) try { Kept.keep_signature (s.mark); } catch (Error e) { yield Crimson.tell (window, "The signature wasn’t kept", e.message); }
        use_signature (s.mark);
    }

    private Gtk.Widget pages_strip () {
        var b = strip ();
        b.append (Parts.key ("Add…", "Put in a PDF or pictures after what’s chosen", () => insert.begin ()));
        b.append (Parts.key ("Blank page", "Put in an empty page after what’s chosen", () => insert_blank.begin ()));
        b.append (Parts.rule ());
        Gtk.Widget[] on_chosen = {
            Parts.small ("object-rotate-left-symbolic", "Turn left", () => turn (-1)),
            Parts.small ("object-rotate-right-symbolic", "Turn right", () => turn (1)),
            Parts.key ("Duplicate", "", () => work.repeat (table.chosen ())),
            Parts.key ("Extract…", "Make a new PDF of the pages chosen", () => extract.begin (false)),
            Parts.key ("Delete", "Delete the pages chosen (Delete)", () => table.remove_chosen ())
        };
        foreach (var w in on_chosen) b.append (w);
        page_keys = on_chosen;
        b.append (Parts.rule ());
        b.append (Parts.key ("Split…", "Make several PDFs of this one", () => extract.begin (true)));
        picked.margin_start = 10;
        picked.wrap = false;
        b.append (picked);
        return b;
    }

    private Gtk.Widget redact_strip () {
        var b = strip ();
        add_tools (b, { Tool.CHOOSE, Tool.REDACT }, { "Choose and move (V)", "Mark words or an area to redact (R)" });
        b.append (Parts.key ("Find…", "Find words and mark every one", () => open_find ()));
        redact_key = Parts.key ("Redact…", "Take what’s marked out for good", () => redact.begin (), true);
        redact_key.margin_start = redact_key.margin_end = 6;
        b.append (redact_key);
        marked.wrap = false;
        b.append (marked);
        return b;
    }

    public void switch_to (Doing m) {
        view.commit ();
        mode = m;
        strips.visible_child_name = "%d".printf ((int) m);
        middle.visible_child_name = m == Doing.PAGES ? "table" : "view";
        view.filling = m == Doing.SIGN;
        if (view.filling && form_notice != null && form_notice.parent != null) notices.remove (form_notice);
        if (m == Doing.PAGES) {
            find.shut ();
            int at = view.current;
            // (the table has to be on the screen to take the keys)
            Idle.add (() => { if (mode == Doing.PAGES) table.start_at (at); return GLib.Source.REMOVE; });
        }
        find.redacting = m == Doing.REDACT;
        view.use_tool (m == Doing.REDACT ? Tool.REDACT : Tool.CHOOSE);
        arrange ();
        if (m != Doing.PAGES) view.grab_focus ();
        refresh ();
    }

    private void choose_tool (Tool t) {
        if (t == Tool.SIGNATURE && view.signature == null) { new_signature.begin (); refresh (); return; }
        view.colour = t == Tool.HIGHLIGHT ? felt : t == Tool.REDACT ? "#000000" : t == Tool.TEXT && mode == Doing.SIGN || t == Tool.TICK || t == Tool.CROSS ? "#101A4A" : pen;
        if (t != Tool.CHOOSE && t.on_words () && view.has_words) view.mark_words (t.kind ());
        view.use_tool (t);
        view.grab_focus ();
        refresh ();
    }

    private void use_colour (string c) {
        if (view.tool == Tool.HIGHLIGHT) felt = c; else if (view.chosen.length == 0) pen = c;
        view.colour = c;
        alter ((m) => { m.colour = c; }, "colour");
    }

    private void use_width (double w) {
        view.thick = w;
        alter ((m) => { if (m.kind != Kind.TEXT) m.width = w; }, "line width");
    }

    private void use_letters (double n) {
        view.letters = n;
        alter ((m) => {
            if (m.kind != Kind.TEXT) return;
            m.size = n;
            double w, h;
            bool across = m.turn % 2 == 0;
            Drawing.text_size (m, across ? m.box.w : m.box.h, out w, out h);
            if (across) m.box.h = h; else m.box.w = h;
        }, "size of letters");
    }

    private delegate void Change (Mark m);

    /// Does it to every mark chosen that can be changed.
    private void alter (Change c, string did) {
        foreach (var id in view.chosen) {
            var m = work.now.mark (id);
            if (m == null || m.still) continue;
            var n = m.copy ();
            c (n);
            work.change (n, did);
        }
    }

    /// Sets the keys to how things are.
    private void refresh () {
        filling = true;
        int n = work.now.places.length, at = view.current;
        title.label = called;
        title.tooltip_text = called;
        if (busy == 0) {
            if (unsaved) status.label = "Not saved"; else status.label = n == 1 ? "1 page" : "%d pages".printf (n);
        }
        mode_keys[(int) mode].active = true;
        for (int i = 0; i < tool_keys.length; i++) tool_keys[i].active = tool_of[i] == view.tool;
        string colour = view.colour;
        double width = view.thick;
        if (view.chosen.length == 1) { var m = work.now.mark (view.chosen[0]); if (m != null) { colour = m.colour; if (m.kind != Kind.TEXT) width = m.width; else letters.value = m.size; } }
        bool any = false;
        for (int i = 0; i < COLOURS.length; i++) if (COLOURS[i] == colour) { colour_keys[i].active = true; any = true; }
        if (!any) foreach (var k in colour_keys) k.active = false;
        for (int i = 0; i < 3; i++) if (WIDTHS[i] == width) width_keys[i].active = true;
        undo.sensitive = work.can_undo;
        redo.sensitive = work.can_redo;
        undo.tooltip_text = work.can_undo ? "Undo %s (Ctrl+Z)".printf (work.undo_name) : "Undo (Ctrl+Z)";
        redo.tooltip_text = work.can_redo ? "Redo %s (Ctrl+Shift+Z)".printf (work.redo_name) : "Redo (Ctrl+Shift+Z)";
        back.sensitive = at > 0;
        next.sensitive = at + 1 < n;
        if (!page_entry.has_focus && !(window.get_focus () != null && window.get_focus ().is_ancestor (page_entry))) page_entry.text = "%d".printf (at + 1);
        page_count.label = "of %d".printf (n);
        zoom.label = "%d%%".printf ((int) Math.round (view.zoom * 100));
        two.active = view.side_by_side;
        int to_go = 0;
        foreach (var m in work.now.marks) if (m.kind == Kind.REDACT) to_go++;
        redact_key.sensitive = to_go > 0;
        marked.label = to_go == 0 ? "Mark what has to go. Nothing is taken out until you press Redact." : "%d place%s marked".printf (to_go, to_go == 1 ? "" : "s");
        int c = mode == Doing.PAGES ? table.chosen ().length : 0;
        foreach (var k in page_keys) k.sensitive = c > 0;
        picked.label = c == 0 ? "Choose pages, then drag them into order" : "%d of %d chosen".printf (c, n);
        filling = false;
        retitled ();
    }

    /// The keys that work anywhere in the document. False: not one of them.
    public bool key (uint v, Gdk.ModifierType state) {
        var m = state & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK | Gdk.ModifierType.SHIFT_MASK);
        bool typing = window.get_focus () is Gtk.Text || window.get_focus () is Gtk.TextView;
        uint k = Gdk.keyval_to_lower (v);
        bool shift = (m & Gdk.ModifierType.SHIFT_MASK) != 0;
        if ((m & Gdk.ModifierType.CONTROL_MASK) != 0) {
            switch (k) {
            case Gdk.Key.s: if (shift) save_as.begin (); else save.begin (); return true;
            case Gdk.Key.p: print.begin (); return true;
            case Gdk.Key.f: open_find (); return true;
            case Gdk.Key.g: find.step (shift ? -1 : 1); return true;
            case Gdk.Key.d: if (mode != Doing.PAGES) { show_side ("Bookmarks"); bookmarks.add.begin (); } return true;
            case Gdk.Key.plus: case Gdk.Key.equal: case Gdk.Key.KP_Add: view.zoom_to (view.zoom * 1.2); return true;
            case Gdk.Key.minus: case Gdk.Key.KP_Subtract: view.zoom_to (view.zoom / 1.2); return true;
            case Gdk.Key.@0: view.fit_to (Fit.WIDTH); return true;
            case Gdk.Key.@9: view.fit_to (Fit.PAGE); return true;
            case Gdk.Key.@1: view.zoom_to (1); return true;
            }
            if (typing) return false;
            switch (k) {
            case Gdk.Key.z: if (shift) work.redo (); else work.undo (); return true;
            case Gdk.Key.y: work.redo (); return true;
            case Gdk.Key.c: copy.begin (); return true;
            case Gdk.Key.a: if (mode == Doing.PAGES) table.choose_all (); else view.choose_page (); return true;
            }
            return false;
        }
        if (v == Gdk.Key.F11) { full_screen (); return true; }
        if (v == Gdk.Key.F9) { side_key.active = !side_key.active; return true; }
        if (v == Gdk.Key.Escape && !typing && window.fullscreened) { window.unfullscreen (); return true; }
        if (typing || m != 0 || mode == Doing.READ || mode == Doing.PAGES || !view.has_focus) return false;
        // a letter for a tool, where its strip shows it
        var strip = strips.visible_child;
        uint[] letters = { Gdk.Key.v, Gdk.Key.h, Gdk.Key.u, Gdk.Key.k, Gdk.Key.n, Gdk.Key.t, Gdk.Key.p, Gdk.Key.l, Gdk.Key.a, Gdk.Key.b, Gdk.Key.o, Gdk.Key.e, Gdk.Key.m, Gdk.Key.x, Gdk.Key.r };
        Tool[] tools = { Tool.CHOOSE, Tool.HIGHLIGHT, Tool.UNDERLINE, Tool.STRIKE, Tool.NOTE, Tool.TEXT, Tool.PEN, Tool.LINE, Tool.ARROW, Tool.BOX, Tool.OVAL, Tool.RUBBER, Tool.TICK, Tool.CROSS, Tool.REDACT };
        for (int i = 0; i < letters.length; i++) if (letters[i] == k)
            for (int n = 0; n < tool_keys.length; n++) if (tool_of[n] == tools[i] && tool_keys[n].is_ancestor (strip)) { choose_tool (tools[i]); return true; }
        return false;
    }

    // ── words, links and what's said ──

    private async void copy () {
        if (!view.has_words) return;
        var w = yield view.words ();
        if (w != "") get_clipboard ().set_text (w);
    }

    /// Where the pointer was pressed: what can be done with what's there.
    private void menu (double x, double y) {
        var pop = new Gtk.Popover ();
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        if (view.has_words) {
            box.append (Parts.menu_row (pop, "Copy", () => copy.begin ()));
            box.append (Parts.menu_row (pop, "Highlight", () => { view.colour = felt; view.mark_words (Kind.HIGHLIGHT); }));
            box.append (Parts.menu_row (pop, "Underline", () => { view.colour = pen; view.mark_words (Kind.UNDERLINE); }));
            box.append (Parts.menu_row (pop, "Strike through", () => { view.colour = pen; view.mark_words (Kind.STRIKE); }));
            box.append (Parts.menu_row (pop, "Mark to redact", () => view.mark_words (Kind.REDACT)));
        } else if (view.chosen.length > 0) {
            var m = work.now.mark (view.chosen[0]);
            if (view.chosen.length == 1 && m != null) {
                if (m.kind == Kind.TEXT && !m.still) box.append (Parts.menu_row (pop, "Change the words", () => view.open_mark (m)));
                else if (m.commented) box.append (Parts.menu_row (pop, m.text == "" ? "Say something about it" : "Open the comment", () => view.open_mark (m)));
            }
            box.append (Parts.menu_row (pop, "Delete", () => work.remove (view.chosen)));
        } else {
            box.append (Parts.menu_row (pop, "Choose all the words on this page", () => view.choose_page ()));
            box.append (Parts.menu_row (pop, "Bookmark this page…", () => bookmarks.add.begin ()));
            box.append (Parts.menu_row (pop, "Turn this page right", () => work.turn_pages ({ view.current }, 1)));
            if (work.can_undo) box.append (Parts.menu_row (pop, "Undo " + work.undo_name, () => work.undo ()));
        }
        pop.child = box;
        pop.has_arrow = false;
        pop.halign = Gtk.Align.START;
        pop.set_parent (view);
        pop.pointing_to = { (int) x, (int) y, 1, 1 };
        pop.closed.connect (() => Idle.add (() => { pop.unparent (); return GLib.Source.REMOVE; }));
        pop.popup ();
    }

    private async void follow (string web) {
        // (a PDF can come from anyone: it says where it goes before it goes)
        var scheme = Uri.parse_scheme (web) ?? "";
        if (scheme != "http" && scheme != "https" && scheme != "mailto") { yield Crimson.tell (window, "That link isn’t opened", "It goes to %s, and Folio opens only web pages and letters.".printf (web)); return; }
        if (0 != yield Crimson.ask (window, scheme == "mailto" ? "Write to this address?" : "Open this web page?", web, { "Open", "Cancel" }, 1, 0)) return;
        try { yield new Gtk.UriLauncher (web).launch (window, null); } catch (Error e) { if (!(e is Gtk.DialogError.DISMISSED)) yield Crimson.tell (window, "The link couldn’t be opened", e.message); }
    }

    /// What a mark says, with the answers to it, beside it.
    private void write (Mark m, bool fresh, Gdk.Rectangle at) {
        var pop = new Gtk.Popover ();
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        var when = m.when == "" ? null : new DateTime.from_iso8601 (m.when, new TimeZone.utc ());
        var head = new Gtk.Label ("%s%s%s".printf (m.kind.words (), m.who == "" ? "" : " · " + m.who, when == null ? "" : " · " + when.to_local ().format ("%e %b %Y, %H:%M").strip ()));
        head.add_css_class ("caption");
        head.xalign = 0;
        head.wrap = true;
        box.append (head);
        var view_of = new Gtk.TextView ();
        view_of.buffer.text = m.text;
        view_of.wrap_mode = Gtk.WrapMode.WORD_CHAR;
        view_of.left_margin = view_of.right_margin = view_of.top_margin = view_of.bottom_margin = 8;
        view_of.accepts_tab = false;
        view_of.editable = !m.still;
        view_of.update_property (Gtk.AccessibleProperty.LABEL, "What to say", -1);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.set_size_request (280, 90);
        scroll.max_content_height = 260;
        scroll.propagate_natural_height = true;
        scroll.child = view_of;
        box.append (scroll);
        Gtk.Entry? answer = null;
        if (!fresh) {
            foreach (var r in CommentList.replies (work.now, m.id)) {
                var l = Parts.plain ((r.who == "" ? "" : r.who + ": ") + r.text);
                l.max_width_chars = 36;
                l.margin_start = 10;
                l.hexpand = true;
                var id = r.id;
                box.append (Parts.row ({ l, Parts.small ("user-trash-symbolic", "Delete this answer", () => { pop.popdown (); work.remove ({ id }); }) }));
            }
            answer = new Gtk.Entry ();
            answer.placeholder_text = "Answer";
            answer.update_property (Gtk.AccessibleProperty.LABEL, "Answer", -1);
            answer.activate.connect (() => pop.popdown ());
            box.append (answer);
        }
        var done = Parts.key ("Done", "Done (Ctrl+Enter)", () => pop.popdown (), true);
        var drop = Parts.key ("Delete", "", () => { view_of.buffer.text = ""; if (answer != null) answer.text = ""; if (!fresh) { m = null; } pop.popdown (); });
        box.append (Parts.row ({ drop, Parts.gap (), done }));
        pop.child = box;
        pop.set_parent (view);
        pop.pointing_to = at;
        var keys = new Gtk.EventControllerKey ();
        keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        keys.key_pressed.connect ((k, c, s) => {
            if ((k != Gdk.Key.Return && k != Gdk.Key.KP_Enter) || (s & Gdk.ModifierType.CONTROL_MASK) == 0) return false;
            pop.popdown ();
            return true;
        });
        box.add_controller (keys);
        var id = m.id;
        // closed any way, the words are kept: undo takes them back
        pop.closed.connect (() => {
            var text = view_of.buffer.text.strip ();
            var is = work.now.mark (id);
            if (m == null) { if (is != null) work.remove ({ id }); }
            else if (fresh) { if (text != "") { m.text = text; work.add (m); } }
            else if (is != null && is.text != text && !is.still) { var n = is.copy (); n.text = text; work.change (n, "comment"); }
            if (m != null && answer != null && answer.text.strip () != "") {
                var r = new Mark (Kind.REPLY, m.on);
                r.box = m.box;
                r.reply_to = id;
                r.text = answer.text.strip ();
                r.who = view.who;
                work.add (r);
            }
            Idle.add (() => { pop.unparent (); view.grab_focus (); return GLib.Source.REMOVE; });
        });
        pop.popup ();
        view_of.grab_focus ();
    }

    private async void ask_name () {
        var e = new Gtk.Entry ();
        e.text = view.who;
        e.activates_default = true;
        if (!yield Dialogs.put (window, "Your name on comments", "It goes into the PDF with each comment you make, so everyone who gets it can read it. Leave it empty to put none.", Parts.named ("Name", e), "Use it")) return;
        view.who = e.text.strip ();
        Kept.set_name (view.who);
    }

    // ── finding ──

    public void open_find () {
        if (mode == Doing.PAGES) switch_to (Doing.READ);
        if (compact) side_key.active = false;
        find.open ();
    }

    public void find_words (string words) { open_find (); find.find (words); }

    private void mark_found () {
        var all = new GenericArray<Mark> ();
        foreach (var h in view.hits) {
            var m = new Mark (Kind.REDACT, h.place);
            m.colour = "#000000";
            var b = h.box.grown (1);
            m.runs.add (new Run ({ b.x, b.y, b.w, b.h }));
            m.measure ();
            all.add (m);
        }
        work.add_all (all);
        find.shut ();
    }

    // ── pages ──

    private int after_chosen () {
        var c = table.chosen ();
        return c.length == 0 ? work.now.places.length : c[c.length - 1] + 1;
    }

    private void turn (int by) {
        var c = table.chosen ();
        work.turn_pages (c, by);
        table.choose (c);
    }

    private async void insert () {
        var files = yield Files.choose_many (window, "Add to this PDF");
        if (files.length > 0) yield insert_files (files);
    }

    public async void insert_files (File[] files) {
        int to = after_chosen ();
        begin_busy ("Adding…");
        try {
            var from = yield Files.sources (window, tools, files);
            int[] landed = {};
            foreach (var s in from) foreach (var i in work.insert (s, to + landed.length)) landed += i;
            if (landed.length > 0 && mode == Doing.PAGES) table.choose (landed);
        } catch (Error e) { yield Crimson.tell (window, "That couldn’t be added", Files.why (e)); }
        end_busy ();
    }

    private async void insert_blank () {
        int to = after_chosen ();
        var like = work.now.places[int.max (0, to - 1)];
        try { table.choose (work.insert (yield Make.blank (tools, like.w, like.h), to)); }
        catch (Error e) { yield Crimson.tell (window, "A page couldn’t be made", Files.why (e)); }
    }

    private async void extract (bool split) {
        view.commit ();
        var p = yield Dialogs.extract (window, work.now.places.length, mode == Doing.PAGES && !split ? table.chosen () : new int[0], split);
        if (p == null) return;
        var state = work.now;
        if (p.each == 0) {
            var o = options ();
            o.only = p.which;
            yield save_copy (o, "pages");
            return;
        }
        var folder = yield Files.choose_folder (window, "Where to put the PDFs");
        if (folder == null) return;
        int count = 0;
        begin_busy ("Splitting…");
        try {
            for (int i = 0; i < p.which.length; i += p.each) {
                var o = options ();
                o.only = p.which[i:int.min (i + p.each, p.which.length)];
                var made = yield new Writer (work, tools, state, o).write ();
                var words = o.only.length == 1 ? "page %d".printf (o.only[0] + 1) : "pages %d-%d".printf (o.only[0] + 1, o.only[o.only.length - 1] + 1);
                yield Files.put_new (tools.at (made), folder, "%s, %s".printf (stem (), words), ".pdf");
                FileUtils.unlink (tools.at (made));
                count++;
            }
            end_busy ();
            yield Crimson.tell (window, "%d PDF%s made".printf (count, count == 1 ? "" : "s"), "They’re in %s.".printf (folder.get_basename ()));
        } catch (Error e) {
            end_busy ();
            yield Crimson.tell (window, "The document couldn’t be split", "%s %d of the PDFs were made.".printf (Files.why (e), count));
        }
    }

    private async void redact () {
        view.commit ();
        if (0 != yield Crimson.ask (window, "Redact what’s marked?", "Each of those pages becomes a picture with black where the words were, so nothing is left under the black. The words on those pages can’t be found or copied any more. The PDF’s title, author and other details are cleared too.\n\nThe PDF you opened isn’t changed: the redacted one is saved as a new file.",
            { "Redact", "Cancel" }, 1, 0, true)) return;
        begin_busy ("Redacting…");
        try {
            yield Make.redact (tools, work);
            if (file != null || beside == "") beside = stem () + " (redacted)";
            file = null;
            etag = null;
            end_busy ();
            yield Crimson.tell (window, "Redacted", "Look the pages over before you pass the PDF on. Comments and bookmarks can repeat what was taken out, so read those as well.");
        } catch (Error e) {
            end_busy ();
            yield Crimson.tell (window, "Nothing was redacted", Files.why (e));
        }
    }

    // ── the file ──

    private void begin_busy (string words) {
        busy++;
        status.label = words;
        spinner.spinning = true;
        save_key.sensitive = false;
    }

    private void end_busy () {
        busy--;
        if (busy > 0) return;
        spinner.spinning = false;
        save_key.sensitive = true;
        refresh ();
    }

    private Options options () {
        var o = new Options ();
        o.lock_with = lock_with;
        o.unlock = unlocked;
        return o;
    }

    private string stem () {
        var n = called;
        return n.down ().has_suffix (".pdf") ? n.substring (0, n.length - 4) : n;
    }

    /// Whether it can be read only, who has signed it, and whether there's a form.
    private async void look_over () {
        var s = work.sources[0];
        if (s.locked_why != "") notice ("Folio can show this PDF and not change it: %s.".printf (s.locked_why), null, null);
        try {
            var a = yield s.ask (Source.question ("signatures"));
            string[] who = {};
            a.said.get_array_member ("signatures").foreach_element ((x, i, n) => {
                var o = n.get_object ();
                int st = (int) o.get_int_member ("status");
                var name = o.get_string_member_with_default ("who", "");
                who += "%s: %s".printf (name == "" ? "Someone" : name, st == 0 ? "not changed since" : st == 2 ? "changed since it was signed" : "can’t be checked");
            });
            vouched = who.length > 0;
            signatures = string.joinv ("\n", who);
            if (vouched) notice ("Signed with a certificate. " + string.joinv (". ", who) + ".", null, null);
        } catch (Error e) { debug ("signatures: %s", e.message); }
        if (view.has_fields && s.locked_why == "" && mode != Doing.SIGN) form_notice = notice ("There’s a form in this PDF.", "Fill it in", () => switch_to (Doing.SIGN));
    }

    private Gtk.Widget notice (string words, string? act_name, owned Parts.Act? act) {
        var b = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        b.margin_start = 14;
        b.margin_end = 8;
        b.margin_top = b.margin_bottom = 6;
        var l = Parts.plain (words);
        l.hexpand = true;
        b.append (l);
        if (act_name != null) b.append (Parts.key (act_name, "", () => { notices.remove (b); act (); }));
        b.append (Parts.small ("window-close-symbolic", "Put this away", () => notices.remove (b)));
        notices.append (b);
        return b;
    }

    /// Saves it where it was. True once it's safe.
    public async bool save () {
        if (busy > 0) return false;
        view.commit ();
        if (file == null) return yield save_as ();
        if (!unsaved) return true;
        if (vouched) {
            int a = yield Crimson.ask (window, "Save over a signed PDF?", "Its certificate signature vouches for the PDF as it was, and stops being valid once it’s changed. A copy leaves the signed one alone.", { "Save a copy…", "Save over it", "Cancel" }, 2, 0);
            if (a == 2) return false;
            if (a == 0) return yield save_as ();
        }
        return yield write_to (file, etag);
    }

    private async bool write_to (File to, string? had) {
        var state = work.now;
        begin_busy ("Saving…");
        string? made = null;
        try {
            made = yield new Writer (work, tools, state, options ()).write ();
            string now;
            try { now = yield Files.put (tools.at (made), to, had); }
            catch (IOError.WRONG_ETAG e) {
                end_busy ();
                int a = yield Crimson.ask (window, "It has changed since you opened it", "Something else has saved %s meanwhile. Saving over it loses that.".printf (to.get_basename ()), { "Save a copy…", "Save over it", "Cancel" }, 2, 0);
                if (a == 0) return yield save_as ();
                return a == 1 && yield write_to (to, null);
            }
            file = near = to;
            etag = now;
            beside = "";
            vouched = false;
            called = to.get_basename ();
            lock_changed = false;
            work.saved (state);
            Kept.remember (to);
            end_busy ();
            return !work.unsaved;
        } catch (Error e) {
            end_busy ();
            yield Crimson.tell (window, "It couldn’t be saved", "%s Your changes are still here: try Save as, under More, to put them somewhere else.".printf (Files.why (e)));
            return false;
        } finally { if (made != null) FileUtils.unlink (tools.at (made)); }
    }

    public async bool save_as () {
        view.commit ();
        var to = yield Files.choose_new (window, "Save as", (beside != "" ? beside : stem ()) + ".pdf", near);
        return to != null && yield write_to (to, null);
    }

    /// A PDF made of this one that isn't what's being worked on.
    private async void save_copy (Options o, string kind) {
        view.commit ();
        var state = work.now;
        var to = yield Files.choose_new (window, "Save a copy", "%s (%s).pdf".printf (stem (), kind), near);
        if (to == null) return;
        if (near != null && to.equal (near)) { yield Crimson.tell (window, "That’s the document itself", "Give the copy a name of its own."); return; }
        begin_busy ("Saving…");
        string? made = null;
        string? wrong = null, size = null;
        try {
            made = yield new Writer (work, tools, state, o).write ();
            yield Files.put (tools.at (made), to, null);
            if (o.smaller) {
                Posix.Stat a, b;
                Posix.stat (tools.at (work.sources[0].file), out a);
                Posix.stat (tools.at (made), out b);
                size = b.st_size < a.st_size ? "It’s %s, and was %s.".printf (format_size (b.st_size), format_size (a.st_size)) : "It’s %s: this PDF can’t be made smaller without spoiling it.".printf (format_size (b.st_size));
            }
        } catch (Error e) { wrong = Files.why (e); }
        if (made != null) FileUtils.unlink (tools.at (made));
        end_busy ();
        if (wrong != null) yield Crimson.tell (window, "The copy couldn’t be saved", wrong);
        else if (size != null) yield Crimson.tell (window, "A smaller copy is saved", size);
    }

    private async void export_pictures () {
        view.commit ();
        var state = work.now;
        int dots = yield Dialogs.picture_dots (window);
        if (dots == 0) return;
        var folder = yield Files.choose_folder (window, "Where to put the pictures");
        if (folder == null) return;
        begin_busy ("Saving the pictures…");
        string? wrong = null;
        try {
            for (int i = 0; i < state.places.length; i++) {
                var name = tools.at (tools.fresh ("picture") + ".png");
                yield Make.picture_of (state, state.places[i], dots, name);
                yield Files.put_new (name, folder, "%s, page %d".printf (stem (), i + 1), ".png");
                FileUtils.unlink (name);
            }
        } catch (Error e) { wrong = Files.why (e); }
        end_busy ();
        if (wrong != null) yield Crimson.tell (window, "Not every page was saved", wrong);
        else yield Crimson.tell (window, "The pictures are saved", "There’s one for each page in %s.".printf (folder.get_basename ()));
    }

    private async void export_text () {
        var state = work.now;
        var to = yield Files.choose_new (window, "Save the words", stem () + ".txt", near);
        if (to == null) return;
        begin_busy ("Saving the words…");
        string? wrong = null;
        var s = new StringBuilder ();
        try {
            foreach (var p in state.places) { s.append ((yield p.source.words (p.page)).text.strip ()); s.append ("\n\n\f"); }
            if (s.str.replace ("\f", "").strip () == "") wrong = "There are no words in this PDF, only pictures of them.";
            else {
                s.truncate (s.len - 1);
                yield to.replace_contents_bytes_async (new Bytes (s.str.data), null, false, FileCreateFlags.NONE, null, null);
            }
        } catch (Error e) { wrong = Files.why (e); }
        end_busy ();
        if (wrong != null) yield Crimson.tell (window, "The words weren’t saved", wrong);
    }

    public async void print () {
        view.commit ();
        if (busy > 0) return;
        begin_busy ("Getting it ready to print…");
        string? made = null;
        try {
            // what's on the pages is printed with them, and the printer isn't asked for a password
            var o = new Options ();
            o.flat = o.unlock = true;
            made = yield new Writer (work, tools, work.now, o).write ();
            end_busy ();
        } catch (Error e) {
            end_busy ();
            yield Crimson.tell (window, "It couldn’t be made ready to print", Files.why (e));
            return;
        }
        yield Crimson.print_pages (window, new Crimson.PrintFile (stem (), tools.at (made)));
        FileUtils.unlink (tools.at (made));
    }

    private async void protect () {
        bool has = lock_with != null || (!unlocked && work.sources[0].password != null);
        var p = yield Dialogs.protect (window, has);
        if (p == null) return;
        lock_with = p == "" ? null : p;
        unlocked = p == "";
        lock_changed = true;
        refresh ();
    }

    private async void details () {
        view.commit ();
        Posix.Stat s;
        Posix.stat (tools.at (work.sources[0].file), out s);
        yield Dialogs.details (window, work, format_size (s.st_size), signatures);
    }
}

/// The words to find, and the way through what was found.
public class FindBar : Gtk.Box {
    private Work work;
    private PageView view;
    private Gtk.Entry entry = new Gtk.Entry ();
    private Gtk.Label count = new Gtk.Label ("");
    private Gtk.CheckButton capitals = new Gtk.CheckButton.with_label ("Same capitals");
    private Gtk.CheckButton whole = new Gtk.CheckButton.with_label ("Whole words");
    private Gtk.Button all;
    private int round = 0;
    private uint wait = 0;
    private bool looking = false;
    public bool redacting { get; set; default = false; }
    public signal void mark_all ();

    public FindBar (Work work, PageView view) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 6);
        add_css_class ("panel");
        add_css_class ("find-bar");
        this.work = work;
        this.view = view;
        entry.placeholder_text = "Find words";
        entry.width_chars = 16;
        entry.hexpand = true;
        entry.update_property (Gtk.AccessibleProperty.LABEL, "Find words", -1);
        entry.changed.connect (() => again ());
        entry.activate.connect (() => step (1));
        capitals.toggled.connect (() => again ());
        whole.toggled.connect (() => again ());
        count.add_css_class ("caption");
        append (Parts.row ({ entry, Parts.small ("go-up-symbolic", "The one before (Ctrl+Shift+G)", () => step (-1)), Parts.small ("go-down-symbolic", "The next (Ctrl+G)", () => step (1)),
            Parts.small ("window-close-symbolic", "Stop finding", () => shut ()) }, 4));
        append (Parts.row ({ capitals, whole, Parts.gap (), count }, 10));
        all = Parts.key ("Mark all to redact", "", () => mark_all ());
        all.halign = Gtk.Align.END;
        append (all);
        bind_property ("redacting", all, "visible", BindingFlags.SYNC_CREATE);
        var keys = new Gtk.EventControllerKey ();
        keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        keys.key_pressed.connect ((k, c, m) => { if (k != Gdk.Key.Escape) return false; shut (); return true; });
        add_controller (keys);
        // what was found is out of date when the pages change
        var pages = work.now.places;
        work.changed.connect (() => { if (visible && work.now.places != pages) { pages = work.now.places; if (!same (pages)) again (); } });
        tell ();
    }

    private int[] searched = {};
    private bool same (GenericArray<Place> p) {
        if (searched.length != p.length) return false;
        for (int i = 0; i < p.length; i++) if (searched[i] != p[i].source.id * 100000 + p[i].page) return false;
        return true;
    }

    public void open () {
        visible = true;
        entry.grab_focus ();
        entry.select_region (0, -1);
        if (entry.text != "") again ();
    }

    public void find (string words) { visible = true; entry.text = words; }

    public void shut () {
        round++;
        looking = false;
        bool was = visible;
        visible = false;
        view.hits = new GenericArray<Hit> ();
        view.hit = -1;
        view.queue_draw ();
        if (was) view.grab_focus ();
    }

    private void again () {
        if (wait != 0) GLib.Source.remove (wait);
        wait = Timeout.add (180, () => { wait = 0; look.begin (); return GLib.Source.REMOVE; });
    }

    private async void look () {
        int mine = ++round;
        view.hits = new GenericArray<Hit> ();
        view.hit = -1;
        view.queue_draw ();
        var words = entry.text.strip ();
        looking = words != "";
        tell ();
        if (words == "") return;
        int from = view.current;
        bool shown = false;
        var pages = work.now.places;
        int[] s = {};
        foreach (var p in pages) s += p.source.id * 100000 + p.page;
        searched = s;
        for (int i = 0; i < pages.length; i++) {
            try {
                var found = yield pages[i].source.find (pages[i].page, words, capitals.active, whole.active);
                if (mine != round) return;
                foreach (var r in found) view.hits.add (new Hit (pages[i].id, r));
            } catch (Error e) { if (mine != round) return; }
            if (!shown && i >= from && view.hits.length > 0 && view.hits[view.hits.length - 1].place == pages[i].id) {
                // the first from where the person is
                int n = view.hits.length - 1;
                while (n > 0 && view.hits[n - 1].place == pages[i].id) n--;
                shown = true;
                view.show_hit (n);
            }
            if (i % 20 == 0) tell ();
        }
        looking = false;
        if (!shown && view.hits.length > 0) view.show_hit (0);
        view.queue_draw ();
        tell ();
    }

    public void step (int by) {
        int n = view.hits.length;
        if (n == 0) return;
        view.show_hit (view.hit < 0 ? 0 : (view.hit + by + n) % n);
        tell ();
    }

    private void tell () {
        int n = view.hits.length;
        if (entry.text.strip () == "") count.label = "";
        else if (n > 0) count.label = "%d of %d%s".printf (view.hit + 1, n, looking ? "…" : "");
        else count.label = looking ? "Looking…" : "Not found";
        all.sensitive = n > 0 && !looking;
        all.label = n > 0 ? "Mark all %d to redact".printf (n) : "Mark all to redact";
    }
}

}

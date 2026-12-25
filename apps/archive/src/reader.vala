// SPDX-License-Identifier: GPL-3.0-or-later
// The reading room: one book, a chapter at a time, set in a book face on paper, sepia or night, at the size chosen.
// Its contents are beside it; the place reached is remembered on the shelf, so the book opens there next time.
namespace PeoplesArchive {

public class ReaderWindow : Gtk.ApplicationWindow {
    private Library lib;
    private ShelfBook entry;
    private Book book;
    private ArchiveSettings settings;
    private int chapter;
    private Gtk.TextView text = new Gtk.TextView ();
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();
    private Gtk.ListBox contents = new Gtk.ListBox ();
    private Gtk.Label where = new Gtk.Label ("");
    private Gtk.Label chapter_title = new Gtk.Label ("");
    private Gtk.Button prev;
    private Gtk.Button next;
    private Gtk.Button mark;
    private SummaryPanel summary = new SummaryPanel ();
    private Gtk.Box tones = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
    private uint save_timer;
    /// While a chapter is laid out: the place (0–1) to show once its height is known.
    private double pending = -1;
    private uint pending_timer;
    private bool picking;

    private static Gtk.CssProvider? tone_css;

    public ReaderWindow (Gtk.Application app, Library lib, ShelfBook entry, ArchiveSettings settings) throws Error {
        Object (application: app, title: entry.title + " — People's Archive");
        set_default_size (1100, 840);
        this.lib = lib; this.entry = entry; this.settings = settings;
        book = Book.open (lib.path_of (entry));
        add_tone_css ();
        Crimson.glass_window (this);

        // the contents
        var side = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        side.width_request = 270;
        side.margin_start = 12; side.margin_top = 12; side.margin_bottom = 12;
        var head = new Gtk.Box (Gtk.Orientation.VERTICAL, 3);
        head.margin_start = 8; head.margin_end = 8; head.margin_top = 4; head.margin_bottom = 12;
        head.append (Crimson.kicker ("CONTENTS", true));
        var t = ArchiveWindow.plain (book.title, true);
        t.max_width_chars = 28;
        head.append (t);
        if (book.author.length > 0) {
            var a = ArchiveWindow.muted (book.author);
            a.add_css_class ("caption");
            a.max_width_chars = 30;
            head.append (a);
        }
        if (entry.licence.length > 0) {
            var l = ArchiveWindow.muted (entry.licence);
            l.add_css_class ("caption");
            l.max_width_chars = 34;
            l.margin_top = 4;
            head.append (l);
        }
        side.append (head);
        contents.add_css_class ("navigation-sidebar");
        contents.add_css_class ("contents-list");
        for (int i = 0; i < book.contents.length; i++) {
            var c = book.contents[i];
            var row = new Gtk.Label (c.title);
            row.xalign = 0;
            row.wrap = true;
            row.max_width_chars = 30;
            row.margin_start = 8 + c.depth * 14;
            row.margin_top = 4; row.margin_bottom = 4; row.margin_end = 6;
            contents.append (row);
        }
        contents.row_selected.connect ((r) => {
            if (picking || r == null) return;
            var c = book.contents[r.get_index ()];
            if (c.chapter != chapter) go (c.chapter, 0);
            if (c.fragment != null) {
                var frag = c.fragment;
                Timeout.add (120, () => { scroll_to (frag); return GLib.Source.REMOVE; });
            }
        });
        var cs = new Gtk.ScrolledWindow ();
        cs.hscrollbar_policy = Gtk.PolicyType.NEVER;
        cs.vexpand = true;
        cs.child = contents;
        side.append (cs);

        // the bar: where you are, the type, the paper
        prev = Crimson.pill ("‹ Previous");
        next = Crimson.pill ("Next ›");
        prev.clicked.connect (() => go (chapter - 1, 0));
        next.clicked.connect (() => go (chapter + 1, 0));
        var smaller = Crimson.pill ("A−");
        var larger = Crimson.pill ("A+");
        smaller.tooltip_text = "Smaller type (Ctrl −)";
        larger.tooltip_text = "Larger type (Ctrl +)";
        smaller.clicked.connect (() => resize (-1));
        larger.clicked.connect (() => resize (+1));
        string[] tone_names = { "paper", "Paper", "sepia", "Sepia", "night", "Night" };
        for (int i = 0; i < tone_names.length; i += 2) {
            var id = tone_names[i];
            var b = Crimson.pill (tone_names[i + 1], settings.tone == id);
            b.set_data<string> ("tone", id);
            b.clicked.connect (() => {
                settings.tone = id;
                settings.save ();
                for (var x = tones.get_first_child (); x != null; x = x.get_next_sibling ())
                    if (x.get_data<string> ("tone") == id) x.add_css_class ("accent"); else x.remove_css_class ("accent");
                draw (true);
            });
            tones.append (b);
        }
        mark = Crimson.pill ("Bookmark");
        mark.clicked.connect (() => {
            entry.toggle_bookmark (chapter);
            remember ();
            show_mark ();
        });
        var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        bar.margin_start = 16; bar.margin_end = 16; bar.margin_top = 10; bar.margin_bottom = 10;
        bar.append (prev);
        bar.append (next);
        var middle = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        middle.hexpand = true;
        middle.valign = Gtk.Align.CENTER;
        middle.margin_start = 14; middle.margin_end = 14;
        chapter_title.add_css_class ("h2");
        chapter_title.xalign = 0;
        chapter_title.ellipsize = Pango.EllipsizeMode.END;
        where.add_css_class ("caption");
        where.add_css_class ("muted");
        where.xalign = 0;
        middle.append (chapter_title);
        middle.append (where);
        bar.append (middle);
        bar.append (smaller);
        bar.append (larger);
        bar.append (tones);
        bar.append (mark);
        var summarise = Crimson.pill ("Summarise");
        summarise.tooltip_text = "Summarise the passage selected, with a model on this computer (Ctrl+Shift+S)";
        summarise.clicked.connect (summarise_selection);
        bar.append (summarise);

        // the page
        text.editable = false;
        text.cursor_visible = false;
        text.wrap_mode = Gtk.WrapMode.WORD_CHAR;
        text.add_css_class ("reading");
        text.top_margin = 20; text.bottom_margin = 60;
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.hexpand = true;
        // the page is a column in the middle of the paper, about 70 characters wide (measure)
        text.halign = Gtk.Align.CENTER;
        text.hexpand = false;
        var column = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        column.halign = Gtk.Align.CENTER;
        column.append (text);
        scroll.child = column;
        scroll.add_css_class ("reading-paper");
        scroll.overflow = Gtk.Overflow.HIDDEN;
        // a measure of about 70 characters, centred, whatever the window's width
        text.add_tick_callback ((w, clock) => { measure (); return GLib.Source.CONTINUE; });
        var main = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        main.hexpand = true;
        Crimson.on_glass (bar);
        main.append (bar);
        main.append (Crimson.deck_sheet (scroll, "under-bar beside"));
        var root = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        Crimson.on_glass (side);
        root.append (side);
        root.append (main);
        summary.visible = false;
        summary.follow.connect (show_line);
        Crimson.on_glass (summary);
        root.append (summary);
        child = root;
        // in the page's own menu too, beside Copy
        var menu = new Menu ();
        menu.append ("Summarise the passage", "reader.summarise");
        text.extra_menu = menu;
        var actions = new SimpleActionGroup ();
        var action = new SimpleAction ("summarise", null);
        action.activate.connect (() => summarise_selection ());
        actions.add_action (action);
        insert_action_group ("reader", actions);

        scroll.vadjustment.value_changed.connect (() => {
            if (pending >= 0) return;
            if (save_timer != 0) GLib.Source.remove (save_timer);
            save_timer = Timeout.add_seconds (2, () => { save_timer = 0; remember (); return GLib.Source.REMOVE; });
        });
        scroll.vadjustment.changed.connect (() => { if (pending >= 0) place_at (pending); });

        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((val, code, state) => {
            bool ctrl = (state & Gdk.ModifierType.CONTROL_MASK) != 0;
            if (ctrl && (state & Gdk.ModifierType.SHIFT_MASK) != 0 && Gdk.keyval_to_lower (val) == Gdk.Key.s) { summarise_selection (); return true; }
            if (val == Gdk.Key.Escape && summary.visible) { summary.shut (); text.grab_focus (); return true; }
            if (!ctrl && val == Gdk.Key.Right) { go (chapter + 1, 0); return true; }
            if (!ctrl && val == Gdk.Key.Left) { go (chapter - 1, 0); return true; }
            if (ctrl && (val == Gdk.Key.plus || val == Gdk.Key.equal || val == Gdk.Key.KP_Add)) { resize (+1); return true; }
            if (ctrl && (val == Gdk.Key.minus || val == Gdk.Key.KP_Subtract)) { resize (-1); return true; }
            return false;
        });
        ((Gtk.Widget) this).add_controller (keys);
        close_request.connect (() => { summary.shut (); remember (); return false; });

        chapter = entry.chapter.clamp (0, int.max (0, book.chapters.length - 1));
        go (chapter, entry.position);
    }

    /// Opens the summary beside the page, for the passage selected (its lines are the chapter's paragraphs).
    public void summarise_selection () {
        Gtk.TextIter a, b;
        if (!text.buffer.get_selection_bounds (out a, out b)) { summary.offer (null, "", 0); return; }
        summary.offer (new Passage (a.get_text (b), a.get_line ()), book.chapters[chapter].title, chapter);
    }

    /// The whole chapter selected and summarised at once (main.vala's --sample summary, for the pictures).
    public void sample_summary () {
        Gtk.TextIter a, b;
        text.buffer.get_bounds (out a, out b);
        text.buffer.select_range (a, b);
        summary.ask_at_once = true;
        summarise_selection ();
    }

    /// Shows a paragraph a summary refers to, selected.
    private void show_line (int in_chapter, int line) {
        bool here = in_chapter == chapter;
        if (!here) go (in_chapter, 0);
        // another chapter has to be laid out before a place in it is known (hold)
        Timeout.add (here ? 0 : 700, () => {
            Gtk.TextIter a, b;
            if (!text.buffer.get_iter_at_line (out a, line)) return GLib.Source.REMOVE;
            b = a;
            if (!b.ends_line ()) b.forward_to_line_end ();
            text.buffer.select_range (a, b);
            Gdk.Rectangle r;
            text.get_iter_location (a, out r);
            int wx, wy;
            text.buffer_to_window_coords (Gtk.TextWindowType.WIDGET, r.x, r.y, out wx, out wy);
            scroll.vadjustment.value = double.max (0, wy - 40);
            return GLib.Source.REMOVE;
        });
    }

    /// The tones' colours (the paper is the book's, not the desktop's: it stays as chosen in light or dark).
    /// The reading room's and the shelf's own styles.
    internal static void add_tone_css () {
        if (tone_css != null) return;
        tone_css = new Gtk.CssProvider ();
        tone_css.load_from_string ("""
            scrolledwindow.reading-paper { border-radius: 10px; }
            textview.reading, textview.reading text { background-color: transparent; }
            scrolledwindow.reading-paper.paper { background-color: #FBF8F1; }
            scrolledwindow.reading-paper.sepia { background-color: #F1E7D0; }
            scrolledwindow.reading-paper.night { background-color: #141418; }
            textview.reading text selection { background-color: alpha(@accent, 0.25); }
            .paper textview.reading text selection { color: #1D1D1F; }
            .sepia textview.reading text selection { color: #3B2F22; }
            .night textview.reading text selection { color: #D9D9DE; }
            .cover-button { padding: 0; border-radius: 6px; }
            .book-cover { border-radius: 6px; }
            .contents-list, .contents-list > row:not(:selected):not(:hover) { background-color: transparent; }
        """);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), tone_css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
    }

    private void measure () {
        int w = scroll.get_width ();
        // about 70 characters of the book face, less on a narrow window
        int column = int.max (200, int.min ((int) (settings.font_size * 36), w - 80));
        if (text.width_request != column) text.width_request = column;
    }

    private void resize (int step) {
        settings.font_size = (settings.font_size + step * 1.5).clamp (12, 34);
        settings.save ();
        draw (true);
    }

    /// Opens a chapter at a place in it (0–1 of the way down).
    public void go (int c, double position) {
        if (c < 0 || c >= book.chapters.length) return;
        chapter = c;
        draw (false);
        picking = true;
        for (int i = 0; i < book.contents.length; i++)
            if (book.contents[i].chapter == c) { contents.select_row (contents.get_row_at_index (i)); break; }
        picking = false;
        hold (position);
        Timeout.add (600, () => { remember (); return GLib.Source.REMOVE; });
    }

    /// Keeps the page at a place while the chapter is laid out (its height grows as GTK measures it).
    private void hold (double place) {
        pending = place.clamp (0, 1);
        place_at (pending);
        if (pending_timer != 0) GLib.Source.remove (pending_timer);
        pending_timer = Timeout.add (500, () => { pending_timer = 0; place_at (pending); pending = -1; return GLib.Source.REMOVE; });
    }

    private void place_at (double p) {
        var adj = scroll.vadjustment;
        var extent = adj.upper - adj.page_size;
        adj.value = extent > 0 ? extent * p : 0;
    }

    private void show_mark () {
        mark.label = entry.has_bookmark (chapter) ? "Bookmarked" : "Bookmark";
        if (entry.has_bookmark (chapter)) mark.add_css_class ("accent"); else mark.remove_css_class ("accent");
    }

    /// Draws the chapter (again, after a change of type or paper; then at the same place).
    private void draw (bool keep_place) {
        double was = place ();
        foreach (var tone in new string[] { "paper", "sepia", "night" }) scroll.remove_css_class (tone);
        scroll.add_css_class (settings.tone);
        string ink, soft;
        switch (settings.tone) {
        case "sepia": ink = "#3B2F22"; soft = "#7A6A55"; break;
        case "night": ink = "#D9D9DE"; soft = "#8C8C96"; break;
        default: ink = "#1D1D1F"; soft = "#6B6B70"; break;
        }
        var buf = new Gtk.TextBuffer (null);
        double size = settings.font_size;
        var body = buf.create_tag (null, "family", "Noto Serif, DejaVu Serif, Liberation Serif, serif", "size-points", size * 0.75,
            "foreground", ink, "pixels-inside-wrap", (int) (size * 0.5), "pixels-below-lines", (int) (size * 0.8));
        var italic = buf.create_tag (null, "style", Pango.Style.ITALIC);
        var bold = buf.create_tag (null, "weight", 700);
        var mono = buf.create_tag (null, "family", "Noto Sans Mono, DejaVu Sans Mono, Liberation Mono, monospace", "scale", 0.85);
        var small = buf.create_tag (null, "scale", 0.72, "rise", (int) (size * 0.3 * Pango.SCALE));
        var link = buf.create_tag (null, "underline", Pango.Underline.SINGLE);
        var soft_tag = buf.create_tag (null, "foreground", soft);
        double[] heading_scale = { 1.8, 1.5, 1.3, 1.12 };

        var blocks = book.chapter_blocks (chapter);
        Gtk.TextIter end;
        for (int i = 0; i < blocks.length; i++) {
            var b = blocks[i];
            buf.get_end_iter (out end);
            int start_offset = end.get_offset ();
            if (b.anchor != null && buf.get_mark ("#" + b.anchor) == null) buf.create_mark ("#" + b.anchor, end, true);
            if (b.kind == BlockKind.RULE) {
                buf.insert (ref end, "⁂\n", -1);
                apply (buf, start_offset, body, soft_tag, buf.create_tag (null, "justification", Gtk.Justification.CENTER,
                    "pixels-above-lines", (int) size, "pixels-below-lines", (int) size));
                continue;
            }
            if (b.kind == BlockKind.IMAGE) {
                var tex = picture (b.image, (int) (size * 36));
                if (tex != null) {
                    buf.insert_paintable (end, tex);
                    buf.get_end_iter (out end);
                    buf.insert (ref end, "\n", -1);
                    apply (buf, start_offset, body, buf.create_tag (null, "justification", Gtk.Justification.CENTER,
                        "pixels-above-lines", (int) (size * 0.6), "pixels-below-lines", (int) (size * 0.6)));
                } else {
                    buf.insert (ref end, "(a picture that couldn't be shown)\n", -1);
                    apply (buf, start_offset, body, soft_tag, italic);
                }
                continue;
            }
            for (int k = 0; k < b.runs.length; k++) {
                var r = b.runs[k];
                buf.get_end_iter (out end);
                int s = end.get_offset ();
                buf.insert (ref end, r.text, -1);
                if (r.italic) apply (buf, s, italic);
                if (r.bold) apply (buf, s, bold);
                if (r.mono) apply (buf, s, mono);
                if (r.small) apply (buf, s, small);
                if (r.link != null && !r.link.has_prefix ("#")) apply (buf, s, link);
            }
            buf.get_end_iter (out end);
            buf.insert (ref end, "\n", -1);
            apply (buf, start_offset, body);
            switch (b.kind) {
            case BlockKind.HEADING:
                var hs = heading_scale[int.min (int.max (b.level, 1), 4) - 1];
                apply (buf, start_offset, bold, buf.create_tag (null, "scale", hs, "pixels-above-lines", (int) (size * 1.4),
                    "pixels-below-lines", (int) (size * 0.6), "pixels-inside-wrap", (int) (size * 0.2)));
                break;
            case BlockKind.QUOTE:
                apply (buf, start_offset, buf.create_tag (null, "left-margin", (int) (size * 1.5 * b.level), "right-margin", (int) (size * 1.5),
                    "foreground", soft, "style", Pango.Style.ITALIC));
                break;
            case BlockKind.LIST_ITEM:
                apply (buf, start_offset, buf.create_tag (null, "left-margin", (int) (size * 1.1 * b.level), "pixels-below-lines", (int) (size * 0.35)));
                break;
            case BlockKind.PREFORMATTED:
                apply (buf, start_offset, mono, buf.create_tag (null, "left-margin", (int) size, "wrap-mode", Gtk.WrapMode.CHAR,
                    "pixels-inside-wrap", 2));
                break;
            case BlockKind.CAPTION:
                apply (buf, start_offset, soft_tag, buf.create_tag (null, "scale", 0.85, "justification", Gtk.Justification.CENTER));
                break;
            default:
                break;
            }
        }
        if (blocks.length == 0) {
            buf.get_end_iter (out end);
            buf.insert (ref end, "(This part of the book is empty.)", -1);
            apply (buf, 0, body, soft_tag);
        }
        text.buffer = buf;
        measure ();
        chapter_title.label = book.chapters[chapter].title;
        where.label = "%d of %d".printf (chapter + 1, book.chapters.length);
        prev.sensitive = chapter > 0;
        next.sensitive = chapter < book.chapters.length - 1;
        show_mark ();
        hold (keep_place ? was : 0);
    }

    private static void apply (Gtk.TextBuffer buf, int from, Gtk.TextTag t1, Gtk.TextTag? t2 = null, Gtk.TextTag? t3 = null) {
        Gtk.TextIter a, b;
        buf.get_iter_at_offset (out a, from);
        buf.get_end_iter (out b);
        buf.apply_tag (t1, a, b);
        if (t2 != null) buf.apply_tag (t2, a, b);
        if (t3 != null) buf.apply_tag (t3, a, b);
    }

    /// A picture from the book, no wider than the measure.
    private Gdk.Paintable? picture (string? path, int max_width) {
        if (path == null) return null;
        var bytes = book.read_bytes (path);
        if (bytes == null) return null;
        try {
            var pb = new Gdk.Pixbuf.from_stream (new MemoryInputStream.from_bytes (bytes));
            int w = pb.width, h = pb.height;
            double k = double.min (1, double.min ((double) max_width / w, 900.0 / h));
            if (k < 1) pb = pb.scale_simple ((int) (w * k), (int) (h * k), Gdk.InterpType.BILINEAR);
            return Gdk.Texture.for_pixbuf (pb);
        } catch (Error e) { return null; }
    }

    private void scroll_to (string anchor) {
        var m = text.buffer.get_mark ("#" + anchor);
        if (m == null) return;
        // the page isn't scrolled itself (the paper is): the mark's place in the page is its place on the paper
        Gtk.TextIter at;
        text.buffer.get_iter_at_mark (out at, m);
        Gdk.Rectangle r;
        text.get_iter_location (at, out r);
        int wx, wy;
        text.buffer_to_window_coords (Gtk.TextWindowType.WIDGET, r.x, r.y, out wx, out wy);
        scroll.vadjustment.value = double.max (0, wy - 12);
    }

    /// How far down the chapter the reader is (0–1).
    private double place () {
        var adj = scroll.vadjustment;
        var extent = adj.upper - adj.page_size;
        return extent > 1 ? (adj.value / extent).clamp (0, 1) : 0;
    }

    /// The place reached, on the shelf.
    private void remember () {
        entry.chapter = chapter;
        entry.position = pending >= 0 ? pending : place ();
        entry.chapters = book.chapters.length;
        entry.last_read = new DateTime.now_utc ();
        if (settings.keep) lib.save ();
    }
}

}

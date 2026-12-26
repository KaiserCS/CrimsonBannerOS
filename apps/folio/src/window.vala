// SPDX-License-Identifier: GPL-3.0-or-later
// Folio's window: where a PDF is opened or put together, or one that's open.
namespace Folio {

public class FolioWindow : Gtk.ApplicationWindow {
    private const int COMPACT = 860;

    private Gtk.Stack stack = new Gtk.Stack ();
    private Gtk.ScrolledWindow start = new Gtk.ScrolledWindow ();
    private Gtk.Spinner spinner = new Gtk.Spinner ();
    private DocumentPage? page = null;
    private bool compact = false;
    private bool opening = false;

    private const string STYLE = """
        .folio-strip button { min-width: 0; padding: 6px; }
        .folio-strip button.pill, .folio-strip menubutton.pill > button { padding: 7px 14px; }
        .folio-list, .folio-list listview, .folio-list gridview { background: none; }
        .folio-list listview > row { padding: 2px 14px; }
        .folio-list listview > row:selected, .folio-list gridview > child:selected { background: alpha(@accent, 0.30); color: @fg; }
        .folio-list gridview > child { border-radius: 10px; }
        .folio-list gridview .drop-before { box-shadow: -3px 0 @accent; }
        .folio-list gridview .drop-after { box-shadow: 3px 0 @accent; }""";
    private static bool styled = false;

    public FolioWindow (Gtk.Application app) {
        Object (application: app, title: "Folio");
        if (!styled) {
            var css = new Gtk.CssProvider ();
            css.load_from_string (STYLE);
            Gtk.StyleContext.add_provider_for_display (get_display (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 5);
            styled = true;
        }
        set_default_size (1180, 820);
        Crimson.glass_window (this);
        start.hscrollbar_policy = Gtk.PolicyType.NEVER;
        stack.add_named (Crimson.deck_sheet (start), "home");
        // lets the window go narrower than its keys need, so the narrow arrangement can take over (as Whiteboard's)
        var spread = new Gtk.ScrolledWindow ();
        spread.vscrollbar_policy = Gtk.PolicyType.NEVER;
        spread.hscrollbar_policy = Gtk.PolicyType.EXTERNAL;
        spread.kinetic_scrolling = false;
        spread.child = stack;
        child = spread;
        ((Gtk.Widget) this).realize.connect (() => {
            get_surface ().layout.connect ((w, h) => {
                if (compact != (w < COMPACT)) { compact = w < COMPACT; Idle.add (() => { if (page != null) page.set_compact (compact); return GLib.Source.REMOVE; }); }
            });
        });
        notify["fullscreened"].connect (() => { if (page != null) page.screen_changed (); });

        var keys = new Gtk.EventControllerKey ();
        keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        keys.key_pressed.connect ((k, c, m) => {
            if ((m & Gdk.ModifierType.CONTROL_MASK) != 0 && Gdk.keyval_to_lower (k) == Gdk.Key.o) { choose.begin (); return true; }
            if ((m & Gdk.ModifierType.CONTROL_MASK) != 0 && Gdk.keyval_to_lower (k) == Gdk.Key.w) { close (); return true; }
            return page != null && page.key (k, m);
        });
        stack.add_controller (keys);

        var drop = new Gtk.DropTarget (typeof (Gdk.FileList), Gdk.DragAction.COPY);
        drop.drop.connect ((v, x, y) => {
            File[] files = {};
            foreach (var f in ((Gdk.FileList) v.get_boxed ()).get_files ()) files += f;
            if (page != null && page.mode == Doing.PAGES) page.insert_files.begin (files);
            else foreach (var f in files) open_or_new (f);
            return true;
        });
        stack.add_controller (drop);

        close_request.connect (() => {
            if (page == null) return false;
            page.view.commit ();
            if (!page.unsaved) { page.close (); return false; }
            leave.begin ((o, r) => { if (leave.end (r)) destroy (); });
            return true;
        });
        show_home ("");
    }

    /// Asks about changes that aren't saved, and puts the document away. False when it stays.
    private async bool leave () {
        if (page == null) return true;
        page.view.commit ();
        if (page.unsaved) {
            int a = yield Crimson.ask (this, "Save the changes to %s?".printf (page.called), "They’re lost if you don’t.", { "Don’t save", "Cancel", "Save" }, 1, 2);
            if (a == 1 || (a == 2 && !(yield page.save ()))) return false;
        }
        page.close ();
        stack.visible_child_name = "home";
        stack.remove (page);
        page = null;
        title = "Folio";
        return true;
    }

    // ── where it starts ──

    private void show_home (string message) {
        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
        col.margin_start = col.margin_end = 22;
        col.margin_top = col.margin_bottom = 20;
        spinner = new Gtk.Spinner ();
        var top = Parts.row ({ Crimson.display ("Folio"), spinner }, 12);
        col.append (top);
        col.append (Crimson.muted ("Read PDFs, comment on them, fill in and sign forms, redact, and put pages together. Everything stays on this computer."));
        if (message != "") {
            var p = Crimson.panel ();
            var l = Parts.plain (message);
            l.accessible_role = Gtk.AccessibleRole.ALERT;
            p.append (l);
            col.append (p);
        }
        var make = Crimson.panel ();
        make.append (Crimson.kicker ("Start"));
        var open = Parts.key ("Open a PDF…", "Open a PDF (Ctrl+O)", () => choose.begin (), true);
        var keys = new Gtk.FlowBox ();
        keys.selection_mode = Gtk.SelectionMode.NONE;
        keys.max_children_per_line = 4;
        keys.min_children_per_line = 1;
        keys.row_spacing = keys.column_spacing = 8;
        keys.homogeneous = false;
        foreach (var k in new Gtk.Widget[] { open, Parts.key ("Combine files…", "Make one PDF of several PDFs and pictures", () => combine.begin (false)),
                Parts.key ("From pictures…", "Make a PDF with a picture on each page", () => combine.begin (true)), Parts.key ("Blank page", "Start with an empty page", () => blank.begin ()) }) {
            keys.append (k);
            k.get_parent ().focusable = false;
        }
        make.append (keys);
        make.append (Crimson.muted ("Or drop files here."));
        col.append (make);

        var there = Crimson.panel ();
        there.append (Crimson.kicker ("Opened lately"));
        var all = Kept.recent ();
        foreach (var i in all) {
            var f = File.new_for_uri (i.get_uri ());
            var name = Parts.plain (f.get_basename (), true);
            var where = Crimson.muted (f.get_parent () == null ? "" : f.get_parent ().get_parse_name ());
            where.ellipsize = Pango.EllipsizeMode.START;
            where.wrap = false;
            var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            words.hexpand = true;
            words.append (name);
            words.append (where);
            var k = Parts.key ("Open", "", () => open_file.begin (f));
            k.update_property (Gtk.AccessibleProperty.LABEL, "Open " + f.get_basename (), -1);
            there.append (Parts.row ({ words, k }, 10));
        }
        if (all.length == 0) there.append (Crimson.muted ("PDFs you open in Folio are listed here."));
        else {
            var forget = Parts.key ("Clear the list", "The files stay where they are", () => { Kept.forget (); Timeout.add (100, () => { if (page == null) show_home (""); return GLib.Source.REMOVE; }); });
            forget.halign = Gtk.Align.START;
            there.append (forget);
        }
        col.append (there);
        start.child = col;
        stack.visible_child_name = "home";
        open.grab_focus ();
    }

    private async void choose () {
        var f = yield Files.choose (this);
        if (f != null) open_or_new (f);
    }

    /// In this window, or another when this one has a document.
    private void open_or_new (File f) {
        if (page == null && !opening) { open_file.begin (f); return; }
        var w = new FolioWindow (application);
        w.present ();
        w.open_file.begin (f);
    }

    private bool begin_opening () {
        if (opening) return false;
        opening = true;
        spinner.spinning = true;
        return true;
    }

    private void failed (string what, Error? e, Tools? tools) {
        if (tools != null) tools.clear ();
        opening = false;
        show_home (e == null ? "" : "%s %s".printf (what, Files.why (e)));
    }

    public async void open_file (File f) {
        if (!begin_opening ()) return;
        Tools? tools = null;
        try {
            tools = new Tools ();
            var info = yield f.query_info_async (FileAttribute.ETAG_VALUE + "," + FileAttribute.STANDARD_TYPE, FileQueryInfoFlags.NONE, Priority.DEFAULT, null);
            if (info.get_file_type () == FileType.DIRECTORY) throw new Trouble.BROKEN ("it’s a folder");
            var s = yield Files.open (this, tools, f);
            if (s == null) { failed ("", null, tools); return; }
            var w = new Work ();
            w.sources.add (s);
            w.begin (first_state (w, s), true);
            Kept.remember (f);
            show_document (tools, w, f.get_basename (), f, info.get_etag ());
        } catch (Error e) { failed ("%s can’t be opened.".printf (f.get_basename () ?? "That file"), e, tools); }
    }

    public async void open_example (string? page_name) {
        if (!begin_opening ()) return;
        Tools? tools = null;
        try {
            tools = new Tools ();
            var s = new Source (tools, yield Example.make (tools), "Tenants’ handbook.pdf");
            yield s.open (null);
            var w = new Work ();
            w.sources.add (s);
            w.begin (first_state (w, s), true);
            show_document (tools, w, s.name, null, null);
            if (page_name != null) yield Show.on (page, page_name);
        } catch (Error e) { failed ("The example can’t be shown.", e, tools); }
    }

    private async void combine (bool pictures) {
        var files = yield Files.choose_many (this, pictures ? "Pictures to make a PDF of" : "PDFs and pictures to combine", pictures);
        if (files.length == 0 || !begin_opening ()) return;
        Tools? tools = null;
        try {
            tools = new Tools ();
            var all = yield Files.sources (this, tools, files);
            if (all.length == 0) { failed ("", null, tools); return; }
            var w = new Work ();
            w.begin (combined (w, all), false);
            show_document (tools, w, pictures ? "Pictures.pdf" : "Combined.pdf", null, null);
            page.switch_to (Doing.PAGES);
        } catch (Error e) { failed ("Those files can’t be put together.", e, tools); }
    }

    private async void blank () {
        if (!begin_opening ()) return;
        Tools? tools = null;
        try {
            tools = new Tools ();
            var paper = new Gtk.PaperSize (Gtk.PaperSize.get_default ());
            var w = new Work ();
            var s = yield Make.blank (tools, paper.get_width (Gtk.Unit.POINTS), paper.get_height (Gtk.Unit.POINTS));
            w.sources.add (s);
            w.begin (first_state (w, s), false);
            show_document (tools, w, "New.pdf", null, null);
            page.switch_to (Doing.COMMENT);
        } catch (Error e) { failed ("A page couldn’t be made.", e, tools); }
    }

    private void show_document (Tools tools, Work w, string name, File? f, string? etag) {
        opening = false;
        spinner.spinning = false;
        page = new DocumentPage (this, tools, w, name, f, etag);
        page.home.connect (() => leave.begin ((o, r) => { if (leave.end (r)) show_home (""); }));
        page.retitled.connect (() => { if (page != null) title = "%s%s – Folio".printf (page.unsaved ? "• " : "", page.called); });
        stack.add_named (page, "document");
        stack.visible_child_name = "document";
        page.set_compact (compact);
        title = "%s – Folio".printf (name);
        page.view.grab_focus ();
    }
}

/// Puts the example into a state worth a picture, for --page.
namespace Show {

public async void on (DocumentPage p, string name) throws Error {
    var w = p.work;
    var first = w.now.places[0];
    var m = new Mark (Kind.HIGHLIGHT, first.id);
    m.colour = "#FFD400";
    var t = yield first.source.words (0);
    int at = t.text.index_of ("meet"), n = at < 0 ? 0 : t.text.char_count (at), a, b;
    t.line (n, out a, out b);
    m.runs.add (new Run (t.boxes (a, b)));
    m.measure ();
    m.text = "Can we say which room?";
    m.who = "Rosa";
    if (name == "comment" || name == "comments") {
        w.add (m);
        var r = new Mark (Kind.REPLY, first.id);
        r.reply_to = m.id;
        r.box = m.box;
        r.who = "Eugene";
        r.text = "The hall on the ground floor.";
        w.add (r);
        var s = new Mark (Kind.STAMP, first.id);
        s.text = "Draft";
        s.box = Rect (first.w - 200, 84, 40 * Drawing.stamp_shape ("Draft"), 40);
        w.add (s);
        var o = new Mark (Kind.ARROW, first.id);
        o.runs.add (new Run ({ m.box.x + m.box.w + 52, m.box.y + 60, m.box.x + m.box.w + 8, m.box.y + 12 }));
        o.measure ();
        w.add (o);
        p.switch_to (Doing.COMMENT);
        p.show_side ("Comments");
    } else if (name == "sign") {
        var last = w.now.places[3];
        foreach (var f in last.source.fields) {
            if (f.name == "name") w.answer (f.key, "Lucy Parsons");
            if (f.name == "flat") w.answer (f.key, "12B");
            if (f.name == "block") w.answer (f.key, "b");
            if (f.name == "help") w.answer (f.key, "Yes");
            if (f.name == "subscription") w.answer (f.key, "full");
        }
        p.switch_to (Doing.SIGN);
        p.view.go (3);
    } else if (name == "pages") {
        w.turn_pages ({ 2 }, 1);
        p.switch_to (Doing.PAGES);
    } else if (name == "redact") {
        p.switch_to (Doing.REDACT);
        m.kind = Kind.REDACT;
        m.text = "";
        w.add (m);
    } else if (name == "bookmarks") p.show_side ("Bookmarks");
    else if (name == "find") p.find_words ("the");
    else if (name == "signature") Dialogs.signature.begin ((Gtk.Window) p.get_root ());
    else if (name == "details") Dialogs.details.begin ((Gtk.Window) p.get_root (), w, "24 kB", "");
}

}

}

// SPDX-License-Identifier: GPL-3.0-or-later
// Writer, as agreed on the design canvas (A): the document's name and state with Documents, Print and Save as; one
// row of tools; an outline of the headings beside real pages; find and replace; a strip of a table's or a
// picture's tools while one is in hand; a start page of templates and recent documents. Its own format is .cbdoc;
// OpenDocument and Word open and save too, Markdown, web pages and text as words. Spelling through libspelling.
//   crimson-writer [FILE…] [--sample [doc|letter|layout|start|find|save|revise]] [--screenshot FILE] [--light]
using Utility;

int main (string[] args) {
    string page = "doc";
    string[] rest = {};
    for (int i = 0; i < args.length; i++) {
        if (args[i] == "--sample") {
            rest += args[i];
            if (i + 1 < args.length && !args[i + 1].has_prefix ("-")) page = args[++i];
            continue;
        }
        rest += args[i];
    }
    return Utility.run ("org.redstaros.Writer", rest, (app, s) => {
        Spelling.init ();
        var w = new WriterWindow (app, s, s ? page : "start");
        if (s && page == "save") return w.save_window (true);
        if (s && page == "revise") return w.revise_window (true);
        return w;
    });
}

const string[] FONTS = { "Default", "Noto Serif", "Noto Sans", "Noto Sans Mono", "DejaVu Serif", "DejaVu Sans", "Liberation Serif", "Liberation Sans" };
const string[] SIZES = { "8", "9", "10", "11", "12", "14", "16", "18", "20", "24", "28", "32", "36", "48", "72" };
const string[] PALETTE = { "#1c1c1f", "#c8102e", "#e8590c", "#e0a800", "#2b8a3e", "#0b7285", "#1864ab", "#5f3dc4", "#868e96", "#ffffff" };
const string[] MARKS = { "#ffe08a", "#ffc9c9", "#b2f2bb", "#a5d8ff", "#d0bfff", "#ffd8a8" };

delegate void WAction ();

class WriterWindow : Gtk.ApplicationWindow, ManyOpener {
    private bool sample;
    private string? path;
    private WriterView view = new WriterView ();
    private Gtk.Stack stack = new Gtk.Stack ();
    private Gtk.Label doc_name = new Gtk.Label ("");
    private Gtk.Label doc_state = new Gtk.Label ("");
    private Gtk.DropDown style_box;
    private Gtk.DropDown font_box;
    private Gtk.DropDown size_box;
    private Gtk.ToggleButton bold_btn;
    private Gtk.ToggleButton italic_btn;
    private Gtk.ToggleButton under_btn;
    private Gtk.Box colour_bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.Image align_icon = new Gtk.Image.from_icon_name ("format-justify-left-symbolic");
    private Gtk.ToggleButton bullets_btn;
    private Gtk.ToggleButton numbers_btn;
    private Gtk.Button undo_btn;
    private Gtk.Button redo_btn;
    private Gtk.MenuButton layout_btn;
    private Gtk.Revealer find_bar = new Gtk.Revealer ();
    private Gtk.SearchEntry find_entry = new Gtk.SearchEntry ();
    private Gtk.Entry replace_entry = new Gtk.Entry ();
    private Gtk.Label find_count = new Gtk.Label ("");
    private Gtk.CheckButton match_case = new Gtk.CheckButton.with_label ("Match case");
    private Gtk.CheckButton whole_words = new Gtk.CheckButton.with_label ("Whole words");
    private Gtk.Stack strip = new Gtk.Stack ();
    private Gtk.ToggleButton header_row_btn;
    private Gtk.ListBox outline = new Gtk.ListBox ();
    private Gtk.Box outline_box;
    private Gtk.Label st_page = new Gtk.Label ("");
    private Gtk.Label st_words = new Gtk.Label ("");
    private Gtk.Label st_spell = new Gtk.Label ("");
    private Gtk.Label st_paper = new Gtk.Label ("");
    private Gtk.Label st_zoom = new Gtk.Label ("100%");
    private Gtk.ListBox recent_list = new Gtk.ListBox ();
    private Gtk.SearchEntry recent_find = new Gtk.SearchEntry ();
    private Gtk.Popover menu_pop = new Gtk.Popover ();
    private bool syncing;
    private uint counts_pending;
    private uint autosave;
    private string recovery_id = Uuid.string_random ();
    private string saved_note = "";
    // Belongs to the open file. Undo swaps the document model.
    private string import_loss = "";
    private Spelling.Checker? checker;
    private bool spelling_on = true;

    private static bool css_added;

    public WriterWindow (Gtk.Application app, bool sample, string page) {
        Object (application: app, title: "Writer");
        this.sample = sample;
        set_default_size (1180, 800);
        Crimson.glass_window (this);
        add_css_class ("writer-window");
        writer_css ();
        checker = sample ? null : Spelling.Checker.get_default ();

        stack.add_named (build_start (), "start");
        stack.add_named (build_doc (), "doc");
        stack.transition_type = Gtk.StackTransitionType.CROSSFADE;
        child = stack;

        view.changed.connect (on_changed);
        view.accessible_role = Gtk.AccessibleRole.DOCUMENT;
        view.update_property (Gtk.AccessibleProperty.LABEL, "Document text", -1);
        view.selection_changed.connect (() => {
            sync_tools ();
            var para = view.caret_para;
            if (para == null) return;
            var words = para.text ();
            // Writer stores UTF-8 byte offsets. Report the character position to readers.
            int column = words.char_count (view.caret_offset) + 1;
            view.update_property (Gtk.AccessibleProperty.DESCRIPTION,
                "%sColumn %d. %s".printf (view.has_selection ? "Selection. " : "", column,
                                          words == "" ? "Blank paragraph" : words), -1);
        });
        view.zoom_changed.connect (() => { st_zoom.label = "%d%%".printf ((int) Math.round (view.zoom * 100)); });
        view.link_activated.connect ((url) => { try { AppInfo.launch_default_for_uri (url, null); } catch (Error e) { } });
        view.context_menu.connect (show_context_menu);
        if (sample) view.set_spelling ((w) => w != "commitee");
        else if (checker != null) view.set_spelling ((w) => !spelling_on || checker.check_word (w, w.length));

        var keys = new Gtk.EventControllerKey ();
        keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        keys.key_pressed.connect (on_key);
        ((Gtk.Widget) this).add_controller (keys);
        var drop = new Gtk.DropTarget (typeof (Gdk.FileList), Gdk.DragAction.COPY);
        drop.drop.connect ((v, x, y) => {
            string[] paths = {};
            foreach (var f in ((Gdk.FileList) v.get_boxed ()).get_files ()) if (f.get_path () != null) paths += f.get_path ();
            drop_files (paths);
            return true;
        });
        ((Gtk.Widget) this).add_controller (drop);
        close_request.connect (on_close);

        if (sample) fill_sample (page);
        else {
            fill_recent ();
            autosave = Timeout.add_seconds (5, () => { keep_recovery (); return GLib.Source.CONTINUE; });
            show_start ();
            check_recovery.begin ();
        }
    }

    private static void writer_css () {
        if (css_added) return;
        css_added = true;
        var p = new Gtk.CssProvider ();
        p.load_from_string ("""
            .writer-tools { background-color: alpha(@fg, 0.03); border-top: 1px solid @rule; border-bottom: 1px solid @rule; padding: 5px 10px; }
            .writer-strip { background-color: alpha(@fg, 0.02); border-bottom: 1px solid @rule; padding: 4px 14px; }
            .writer-tools button.tool, .writer-strip button.tool, .writer-tools menubutton.tool > button { min-width: 30px; min-height: 30px; padding: 0 4px; border-radius: 7px; }
            .writer-sep { min-width: 1px; min-height: 20px; background-color: @rule; margin: 0 6px; }
            /* Page layout beside Print and Save as: a menu's key in the pills' own shape */
            .writer-window menubutton.pill > button { border-radius: 999px; padding: 6px 14px; min-height: 16px; font-size: 11.5px; font-weight: bold; }
            .writer-outline { border-right: 1px solid @rule; }
            .writer-outline row { border-radius: 6px; padding: 5px 8px; margin: 0 6px; }
            .writer-outline row:selected { background-color: alpha(@fg, 0.08); box-shadow: inset 3px 0 @accent; color: @fg; }
            .writer-status { padding: 2px 16px 8px; }
            .writer-swatch { min-width: 22px; min-height: 22px; padding: 0; border-radius: 5px; border: 1px solid alpha(@fg, 0.25); }
            .template button { padding: 0; border-radius: 4px; background: none; }
            .template-sheet { background-color: #FFFFFF; border-radius: 4px; }
            .writer-recent row { border-radius: 8px; padding: 8px 8px; }
            .colour-line { min-height: 3px; border-radius: 1px; margin: 0 7px; }
            /* on the deck (DESIGN.md, "Deck keys"): the tools as small raised keys on a raised bar, a format that is on
               pressed in with an accent edge, separators cut into the bar, the contextual strip and the side list sunk.
               Made of the theme's own backdrop, so it follows dark and light. */
            .writer-tools { border: none; padding: 7px 10px 8px; background-color: mix(@backdrop_top, @fg, 0.03);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.08), rgba(255, 255, 255, 0.0) 50%, rgba(0, 0, 0, 0.06));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.10), 0 1px rgba(0, 0, 0, 0.40), 0 2px 4px rgba(0, 0, 0, 0.18), 0 -1px rgba(0, 0, 0, 0.25); }
            .writer-strip { border: none; background-color: alpha(@fg, 0.03); box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.25), inset 0 -1px rgba(0, 0, 0, 0.20); }
            .writer-tools button.tool, .writer-strip button.tool, .writer-tools menubutton.tool > button, .writer-strip menubutton.tool > button, .writer-tools dropdown > button, .writer-strip dropdown > button {
                min-width: 30px; min-height: 28px; padding: 0 5px; margin: 1px 1px 3px; border: none; border-radius: 7px; color: @fg;
                background-color: mix(@backdrop_top, @fg, 0.04);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.16), rgba(255, 255, 255, 0.03) 55%, rgba(0, 0, 0, 0.10));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), 0 0 0 1px rgba(0, 0, 0, 0.36), 0 2px rgba(0, 0, 0, 0.30), 0 3px 4px rgba(0, 0, 0, 0.18); }
            .writer-tools button.tool:hover, .writer-strip button.tool:hover, .writer-tools menubutton.tool > button:hover, .writer-strip menubutton.tool > button:hover, .writer-tools dropdown > button:hover, .writer-strip dropdown > button:hover {
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.22), rgba(255, 255, 255, 0.07) 55%, rgba(0, 0, 0, 0.06)); }
            .writer-tools button.tool:active, .writer-strip button.tool:active, .writer-tools menubutton.tool > button:active, .writer-strip menubutton.tool > button:active, .writer-tools dropdown > button:active, .writer-strip dropdown > button:active, .writer-tools button.tool:checked, .writer-strip button.tool:checked {
                background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.16), rgba(0, 0, 0, 0.04));
                box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.40), 0 0 0 1px rgba(0, 0, 0, 0.36); transform: translateY(1px); }
            .writer-tools button.tool:checked, .writer-strip button.tool:checked { color: @accent_text; box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.40), inset 0 0 0 1px alpha(@accent, 0.75), 0 0 6px alpha(@accent, 0.30); }
            .writer-tools button.tool.accent, .writer-strip button.tool.accent { color: @accent_text; box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), 0 0 0 1px alpha(@accent, 0.75), 0 2px rgba(0, 0, 0, 0.30); }
            .writer-strip entry, .writer-strip spinbutton { border: none; background-color: alpha(@fg, 0.04); box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.30), inset 0 0 0 1px rgba(0, 0, 0, 0.22), 0 1px alpha(@fg, 0.07); }
            .writer-sep { min-width: 2px; min-height: 22px; margin: 0 7px; background-color: transparent;
                box-shadow: inset 1px 0 rgba(0, 0, 0, 0.40), inset -1px 0 alpha(@fg, 0.10); }
            .writer-outline { border-right: none; background-color: alpha(@fg, 0.03); box-shadow: inset -2px 0 4px rgba(0, 0, 0, 0.22), inset -1px 0 rgba(0, 0, 0, 0.30); }
            .writer-outline row { border-radius: 9px; margin: 2px 6px; }
            .writer-outline row:selected { color: @fg; background-color: mix(@backdrop_top, @fg, 0.04);
                background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.18), rgba(0, 0, 0, 0.05));
                box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.40), inset 0 0 0 1px alpha(@accent, 0.70); }
            .high-contrast .writer-tools, .high-contrast .writer-strip, .high-contrast .writer-outline, .high-contrast .writer-tools button.tool,
            .high-contrast .writer-strip button.tool, .high-contrast .writer-tools menubutton.tool > button, .high-contrast .writer-tools dropdown > button,
            .high-contrast .writer-strip dropdown > button, .high-contrast .writer-outline row:selected {
                background-image: none; box-shadow: none; transform: none; }
            .high-contrast .writer-tools button.tool, .high-contrast .writer-strip button.tool, .high-contrast .writer-tools menubutton.tool > button,
            .high-contrast .writer-tools dropdown > button, .high-contrast .writer-strip dropdown > button { border: 1px solid white; }
            .high-contrast .writer-tools button.tool:checked, .high-contrast .writer-strip button.tool:checked, .high-contrast .writer-outline row:selected { border: 2px solid #FFD700; }
        """);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), p, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 2);
    }

    // ── small builders ──

    private static Gtk.Label text (string t, string? css = null, float x = 0) {
        var l = new Gtk.Label (t);
        l.xalign = x;
        if (css != null) foreach (var c in css.split (" ")) l.add_css_class (c);
        return l;
    }

    private Gtk.Button tool (string icon, string tip, owned WAction act) {
        var b = new Gtk.Button.from_icon_name (icon);
        b.add_css_class ("flat");
        b.add_css_class ("tool");
        b.tooltip_text = tip;
        b.update_property (Gtk.AccessibleProperty.LABEL, tip, -1);
        b.clicked.connect (() => { act (); view.grab_focus (); });
        return b;
    }

    private Gtk.ToggleButton toggle_tool (string label, string tip, string css, owned WAction act) {
        var b = new Gtk.ToggleButton ();
        var l = new Gtk.Label (label);
        foreach (var c in css.split (" ")) if (c != "") l.add_css_class (c);
        b.child = l;
        b.add_css_class ("tool");
        b.tooltip_text = tip;
        b.update_property (Gtk.AccessibleProperty.LABEL, tip, -1);
        b.toggled.connect (() => { if (!syncing) { act (); view.grab_focus (); } });
        return b;
    }

    private static Gtk.Widget sep () {
        var s = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        s.add_css_class ("writer-sep");
        s.valign = Gtk.Align.CENTER;
        return s;
    }

    private Gtk.Button menu_item (string label, owned WAction act, Gtk.Popover? pop = null) {
        var b = new Gtk.Button.with_label (label);
        b.add_css_class ("flat");
        ((Gtk.Label) b.child).xalign = 0;
        b.clicked.connect (() => { if (pop != null) pop.popdown (); act (); });
        return b;
    }

    private Gtk.MenuButton menu_tool (string? icon, string? label, string tip, out Gtk.Box inside) {
        var m = new Gtk.MenuButton ();
        if (icon != null) m.icon_name = icon;
        if (label != null) m.label = label;
        m.add_css_class ("flat");
        m.add_css_class ("tool");
        m.tooltip_text = tip;
        var pop = new Gtk.Popover ();
        inside = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        inside.margin_start = 6; inside.margin_end = 6; inside.margin_top = 6; inside.margin_bottom = 6;
        pop.child = inside;
        m.popover = pop;
        return m;
    }

    // ── the document's page ──

    private Gtk.Widget build_doc () {
        var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        // the name, its state, and what's done with the whole document
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        head.margin_start = 16; head.margin_end = 12; head.margin_top = 10; head.margin_bottom = 10;
        Crimson.on_glass (head);
        var names = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        names.hexpand = true;
        doc_name.xalign = 0;
        doc_name.add_css_class ("heading");
        doc_name.ellipsize = Pango.EllipsizeMode.END;
        names.append (doc_name);
        doc_state.xalign = 0;
        doc_state.add_css_class ("caption");
        doc_state.add_css_class ("dim-label");
        doc_state.ellipsize = Pango.EllipsizeMode.MIDDLE;
        names.append (doc_state);
        head.append (names);
        var docs = Crimson.pill ("Documents");
        docs.tooltip_text = "New documents and recent ones";
        docs.clicked.connect (show_start);
        head.append (docs);
        head.append (layout_menu ());
        var print = Crimson.pill ("Print");
        print.tooltip_text = "Print (Ctrl+P)";
        print.clicked.connect (do_print);
        head.append (print);
        var save_as = Crimson.pill ("Save as…", true);
        save_as.tooltip_text = "Save with a name, in a format (Ctrl+Shift+S)";
        save_as.clicked.connect (() => save_window (false).present ());
        head.append (save_as);
        var more = new Gtk.MenuButton ();
        more.icon_name = "view-more-symbolic";
        more.add_css_class ("flat");
        more.tooltip_text = "Open, export as PDF, spelling";
        var mb = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        mb.margin_start = 6; mb.margin_end = 6; mb.margin_top = 6; mb.margin_bottom = 6;
        menu_pop.child = mb;
        more.popover = menu_pop;
        mb.append (menu_item ("New document", () => new_window ().present (), menu_pop));
        mb.append (menu_item ("Open…", () => open_dialog.begin (), menu_pop));
        mb.append (menu_item ("Save", () => save.begin (false), menu_pop));
        mb.append (menu_item ("Export as PDF…", () => export_pdf.begin (), menu_pop));
        mb.append (menu_item ("Revise with a local model…", () => revise (), menu_pop));
        mb.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        var spell = new Gtk.CheckButton.with_label ("Check spelling as I type");
        spell.active = true;
        menu_pop.show.connect (() => {
            syncing = true;
            spell.active = spelling_on;
            syncing = false;
        });
        spell.toggled.connect (() => { if (!syncing) { spelling_on = spell.active; view.respell (); update_counts (); } });
        spell.margin_start = 6;
        mb.append (spell);
        mb.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        mb.append (menu_item ("Close document", () => close (), menu_pop));
        head.append (more);
        root.append (head);
        var work = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        root.append (Crimson.deck_sheet (work, "under-bar over-foot"));

        // one row of tools
        var t = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
        t.add_css_class ("writer-tools");
        undo_btn = tool ("edit-undo-symbolic", "Undo (Ctrl+Z)", () => view.undo ());
        redo_btn = tool ("edit-redo-symbolic", "Redo (Ctrl+Y)", () => view.redo ());
        t.append (undo_btn);
        t.append (redo_btn);
        t.append (sep ());
        string[] styles = {};
        for (int i = 0; i <= WStyle.CODE; i++) styles += wstyle_label ((WStyle) i);
        style_box = new Gtk.DropDown.from_strings (styles);
        style_box.width_request = 130;
        style_box.tooltip_text = "Paragraph style (Ctrl+0, 1, 2, 3)";
        style_box.notify["selected"].connect (() => { if (!syncing) { view.set_style ((WStyle) style_box.selected); view.grab_focus (); } });
        t.append (style_box);
        font_box = choice (FONTS, 150);
        font_box.tooltip_text = "Font";
        font_box.notify["selected"].connect (() => {
            if (syncing) return;
            string? f = font_box.selected == 0 ? null : FONTS[font_box.selected];
            view.format_runs ("font", (r) => { r.font = f; });
            view.grab_focus ();
        });
        t.append (font_box);
        size_box = choice (SIZES, -1);
        size_box.width_request = 72;
        size_box.tooltip_text = "Size, in points";
        size_box.notify["selected"].connect (() => {
            if (syncing) return;
            double s = double.parse (SIZES[size_box.selected]);
            view.format_runs ("size", (r) => { r.size = s; });
            view.grab_focus ();
        });
        t.append (size_box);
        t.append (sep ());
        bold_btn = toggle_tool ("B", "Bold (Ctrl+B)", "writer-b", () => view.toggle ("bold"));
        ((Gtk.Label) bold_btn.child).set_markup ("<b>B</b>");
        italic_btn = toggle_tool ("I", "Italic (Ctrl+I)", "", () => view.toggle ("italic"));
        ((Gtk.Label) italic_btn.child).set_markup ("<i>I</i>");
        under_btn = toggle_tool ("U", "Underline (Ctrl+U)", "", () => view.toggle ("underline"));
        ((Gtk.Label) under_btn.child).set_markup ("<u>U</u>");
        t.append (bold_btn);
        t.append (italic_btn);
        t.append (under_btn);
        t.append (colour_button (false));
        t.append (colour_button (true));
        Gtk.Box more_fmt;
        var mf = menu_tool ("pan-down-symbolic", null, "Strikethrough, superscript, subscript, clear formatting", out more_fmt);
        more_fmt.append (menu_item ("Strikethrough", () => view.toggle ("strike"), mf.popover));
        more_fmt.append (menu_item ("Superscript", () => view.toggle ("sup"), mf.popover));
        more_fmt.append (menu_item ("Subscript", () => view.toggle ("sub"), mf.popover));
        more_fmt.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        more_fmt.append (menu_item ("Clear formatting", () => view.clear_formatting (), mf.popover));
        t.append (mf);
        t.append (sep ());
        Gtk.Box al;
        var am = menu_tool (null, null, "Alignment (Ctrl+L, E, R, J), line spacing", out al);
        var ab = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        ab.append (align_icon);
        ab.append (new Gtk.Image.from_icon_name ("pan-down-symbolic"));
        am.child = ab;
        string[] an = { "Left", "Centre", "Right", "Justified" };
        for (int i = 0; i < 4; i++) { var a = (WAlign) i; al.append (menu_item (an[i], () => view.set_align (a), am.popover)); }
        al.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        foreach (var sp in new double[] { 1.0, 1.5, 2.0 }) {
            var v = sp;
            al.append (menu_item ("Line spacing %g".printf (sp), () => view.set_spacing (v), am.popover));
        }
        t.append (am);
        bullets_btn = new Gtk.ToggleButton ();
        bullets_btn.icon_name = "view-list-bullet-symbolic";
        bullets_btn.add_css_class ("tool");
        bullets_btn.tooltip_text = "Bulleted list (or type “- ”)";
        bullets_btn.toggled.connect (() => { if (!syncing) { view.toggle_list (WList.BULLET); view.grab_focus (); } });
        t.append (bullets_btn);
        numbers_btn = toggle_tool ("1.", "Numbered list (or type “1. ”)", "caption-heading", () => view.toggle_list (WList.NUMBER));
        t.append (numbers_btn);
        t.append (tool ("format-indent-less-symbolic", "Indent less (Shift+Tab)", () => view.indent (-1)));
        t.append (tool ("format-indent-more-symbolic", "Indent more (Tab in a list)", () => view.indent (1)));
        t.append (sep ());
        Gtk.Box ins;
        var im = menu_tool (null, "Insert", "Insert a table, picture, link, line or page break", out ins);
        ins.append (table_picker (im.popover));
        ins.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        ins.append (menu_item ("Picture…", () => insert_picture.begin (), im.popover));
        ins.append (menu_item ("Link… (Ctrl+K)", () => ask_link (), im.popover));
        ins.append (menu_item ("Horizontal line", () => { var b = new WBlock (); b.kind = WKind.RULE; view.insert_block (b); }, im.popover));
        ins.append (menu_item ("Page break (Ctrl+Enter)", () => insert_break (), im.popover));
        t.append (im);
        var gap = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        gap.hexpand = true;
        t.append (gap);
        t.append (tool ("edit-find-symbolic", "Find and replace (Ctrl+F, Ctrl+H)", () => show_find (false)));
        work.append (t);

        work.append (build_find ());
        work.append (build_strips ());

        // the outline beside the pages
        var body = new Gtk.Paned (Gtk.Orientation.HORIZONTAL);
        body.vexpand = true;
        outline_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        outline_box.add_css_class ("writer-outline");
        outline_box.width_request = 220;
        var ok = text ("OUTLINE", "caption-heading dim-label");
        ok.margin_start = 16; ok.margin_top = 14; ok.margin_bottom = 4;
        outline_box.append (ok);
        outline.add_css_class ("writer-outline");
        outline.add_css_class ("navigation-sidebar");
        outline.selection_mode = Gtk.SelectionMode.SINGLE;
        outline.row_activated.connect ((r) => { var p = r.get_data<WPara> ("para"); if (p != null) view.go_to (p); });
        var os = new Gtk.ScrolledWindow ();
        os.child = outline;
        os.vexpand = true;
        os.hscrollbar_policy = Gtk.PolicyType.NEVER;
        outline_box.append (os);
        var oh = text ("Click a heading to go to it; drag one to move its section.", "caption dim-label");
        oh.wrap = true;
        oh.margin_start = 16; oh.margin_end = 12; oh.margin_bottom = 12;
        outline_box.append (oh);
        body.start_child = outline_box;
        body.resize_start_child = false;
        body.shrink_start_child = false;
        var scroll = new Gtk.ScrolledWindow ();
        scroll.child = view;
        view.use_scroller (scroll);
        scroll.hexpand = true;
        body.end_child = scroll;
        body.position = 220;
        work.append (body);

        // the status line
        var st = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);
        st.add_css_class ("writer-status");
        Crimson.on_glass (st);
        foreach (var l in new Gtk.Label[] { st_page, st_words, st_spell }) { l.add_css_class ("caption"); l.add_css_class ("dim-label"); st.append (l); }
        var sgap = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        sgap.hexpand = true;
        st.append (sgap);
        st_paper.add_css_class ("caption");
        st_paper.add_css_class ("dim-label");
        st.append (st_paper);
        var zo = new Gtk.Button.from_icon_name ("zoom-out-symbolic");
        zo.add_css_class ("flat");
        zo.tooltip_text = "Zoom out (Ctrl+−)";
        zo.clicked.connect (() => view.zoom = view.zoom / 1.1);
        st.append (zo);
        st_zoom.add_css_class ("caption");
        st_zoom.width_chars = 5;
        st.append (st_zoom);
        var zi = new Gtk.Button.from_icon_name ("zoom-in-symbolic");
        zi.add_css_class ("flat");
        zi.tooltip_text = "Zoom in (Ctrl++)";
        zi.clicked.connect (() => view.zoom = view.zoom * 1.1);
        st.append (zi);
        root.append (st);
        return root;
    }

    private Gtk.Widget colour_button (bool mark) {
        var m = new Gtk.MenuButton ();
        m.add_css_class ("flat");
        m.add_css_class ("tool");
        m.tooltip_text = mark ? "Highlight" : "Text colour";
        var inner = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
        inner.valign = Gtk.Align.CENTER;
        if (mark) inner.append (new Gtk.Image.from_icon_name ("marker-symbolic"));
        else { var a = new Gtk.Label ("A"); a.add_css_class ("heading"); inner.append (a); }
        var line = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        line.add_css_class ("colour-line");
        line.width_request = 14;
        set_swatch (line, mark ? "#ffe08a" : "#c8102e");
        inner.append (line);
        m.child = inner;
        var pop = new Gtk.Popover ();
        var grid = new Gtk.Grid ();
        grid.row_spacing = 4;
        grid.column_spacing = 4;
        grid.margin_start = 8; grid.margin_end = 8; grid.margin_top = 8; grid.margin_bottom = 8;
        var list = mark ? MARKS : PALETTE;
        for (int i = 0; i < list.length; i++) {
            var c = list[i];
            var b = new Gtk.Button ();
            b.add_css_class ("writer-swatch");
            set_swatch (b, c);
            b.tooltip_text = c;
            b.clicked.connect (() => {
                pop.popdown ();
                set_swatch (line, c);
                if (mark) view.format_runs ("mark", (r) => { r.highlight = c; });
                else view.format_runs ("colour", (r) => { r.color = c == "#1c1c1f" ? null : c; });
                view.grab_focus ();
            });
            grid.attach (b, i % 5, i / 5);
        }
        var none = new Gtk.Button.with_label (mark ? "No highlight" : "Automatic");
        none.add_css_class ("flat");
        none.clicked.connect (() => {
            pop.popdown ();
            if (mark) view.format_runs ("mark", (r) => { r.highlight = null; });
            else view.format_runs ("colour", (r) => { r.color = null; });
            view.grab_focus ();
        });
        grid.attach (none, 0, 3, 5, 1);
        pop.child = grid;
        m.popover = pop;
        return m;
    }

    private static void set_swatch (Gtk.Widget w, string colour) {
        var p = new Gtk.CssProvider ();
        p.load_from_string ("* { background-color: %s; background-image: none; }".printf (colour));
        // (over the glass's own sheet, which draws a menu's buttons)
        w.get_style_context ().add_provider (p, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 11);
    }

    private Gtk.Widget table_picker (Gtk.Popover? pop) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        box.margin_start = 6; box.margin_end = 6; box.margin_top = 4; box.margin_bottom = 4;
        box.append (text ("Table", "heading"));
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        var rows = new Gtk.SpinButton.with_range (1, 50, 1);
        rows.value = 3;
        var cols = new Gtk.SpinButton.with_range (1, 12, 1);
        cols.value = 3;
        row.append (rows);
        row.append (text ("rows by"));
        row.append (cols);
        row.append (text ("columns"));
        box.append (row);
        var go = Crimson.pill ("Insert the table", true);
        go.halign = Gtk.Align.START;
        go.clicked.connect (() => {
            if (pop != null) pop.popdown ();
            var b = new WBlock.table ((int) rows.value, (int) cols.value);
            b.header_row = true;
            view.insert_block (b);
            view.grab_focus ();
        });
        box.append (go);
        return box;
    }

    /// The page's own settings: its paper, which way it lies, its numbers. Each is one step of Undo.
    private Gtk.Widget layout_menu () {
        Gtk.Box box;
        layout_btn = menu_tool (null, "Page layout", "Paper size, orientation, page numbers", out box);
        layout_btn.remove_css_class ("flat");
        layout_btn.remove_css_class ("tool");
        layout_btn.add_css_class ("pill");
        var letter = new Gtk.CheckButton.with_label ("US Letter (8.5 × 11 in)");
        var a4 = new Gtk.CheckButton.with_label ("A4 (210 × 297 mm)");
        a4.group = letter;
        var portrait = new Gtk.CheckButton.with_label ("Portrait");
        var landscape = new Gtk.CheckButton.with_label ("Landscape");
        landscape.group = portrait;
        var numbers = new Gtk.CheckButton.with_label ("Page numbers");
        box.append (text ("PAPER SIZE", "caption-heading dim-label"));
        box.append (letter);
        box.append (a4);
        var turn = text ("ORIENTATION", "caption-heading dim-label");
        turn.margin_top = 8;
        box.append (turn);
        box.append (portrait);
        box.append (landscape);
        box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        box.append (numbers);
        layout_btn.popover.show.connect (() => {
            syncing = true;
            letter.active = view.doc.letter;
            a4.active = !view.doc.letter;
            portrait.active = !view.doc.landscape;
            landscape.active = view.doc.landscape;
            numbers.active = view.doc.page_numbers;
            syncing = false;
        });
        // back to the text, so that Ctrl+Z takes the change back (after GTK has given the focus to the key)
        layout_btn.popover.closed.connect (() => Idle.add (() => { view.grab_focus (); return GLib.Source.REMOVE; }));
        foreach (var c in new Gtk.CheckButton[] { letter, a4, portrait, landscape, numbers })
            c.toggled.connect (() => {
                // (of a pair, only the one that's chosen speaks)
                if (syncing || (c != numbers && !c.active)) return;
                view.set_page (letter.active, landscape.active, numbers.active);
                update_counts ();
            });
        return layout_btn;
    }

    private Gtk.Widget build_find () {
        var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        bar.add_css_class ("writer-tools");
        find_entry.placeholder_text = "Find";
        find_entry.width_chars = 22;
        find_entry.search_changed.connect (run_find);
        find_entry.activate.connect (() => view.find_step (1));
        find_entry.stop_search.connect (hide_find);
        var fk = new Gtk.EventControllerKey ();
        fk.key_pressed.connect ((k, c, m) => {
            if ((k == Gdk.Key.Return || k == Gdk.Key.KP_Enter) && (m & Gdk.ModifierType.SHIFT_MASK) != 0) { view.find_step (-1); update_find_count (); return true; }
            return false;
        });
        find_entry.add_controller (fk);
        bar.append (find_entry);
        find_count.add_css_class ("caption");
        find_count.add_css_class ("dim-label");
        find_count.width_chars = 9;
        bar.append (find_count);
        var prev = tool ("go-up-symbolic", "Previous (Shift+Enter)", () => { view.find_step (-1); update_find_count (); });
        var next = tool ("go-down-symbolic", "Next (Enter)", () => { view.find_step (1); update_find_count (); });
        bar.append (prev);
        bar.append (next);
        replace_entry.placeholder_text = "Replace with";
        replace_entry.width_chars = 22;
        replace_entry.margin_start = 10;
        replace_entry.activate.connect (() => { view.replace_one (replace_entry.text); update_find_count (); });
        bar.append (replace_entry);
        var rep = Crimson.pill ("Replace");
        rep.clicked.connect (() => { view.replace_one (replace_entry.text); update_find_count (); });
        bar.append (rep);
        var all = Crimson.pill ("Replace all");
        all.clicked.connect (() => {
            int n = view.replace_all (replace_entry.text);
            run_find ();
            find_count.label = n == 1 ? "1 replaced" : "%d replaced".printf (n);
        });
        bar.append (all);
        match_case.toggled.connect (run_find);
        whole_words.toggled.connect (run_find);
        bar.append (match_case);
        bar.append (whole_words);
        var gap = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        gap.hexpand = true;
        bar.append (gap);
        bar.append (tool ("window-close-symbolic", "Close find (Esc)", hide_find));
        find_bar.child = bar;
        find_bar.transition_type = Gtk.RevealerTransitionType.SLIDE_DOWN;
        return find_bar;
    }

    private Gtk.Widget build_strips () {
        strip.add_named (new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0), "none");
        // a table's tools, while the cursor is in one
        var t = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        t.add_css_class ("writer-strip");
        var tk = text ("TABLE", "caption-heading dim-label");
        tk.margin_end = 8;
        t.append (tk);
        string[] ops = { "row-above", "row-below", "col-left", "col-right", "", "row-delete", "col-delete" };
        string[] names = { "Row above", "Row below", "Column left", "Column right", "", "Delete row", "Delete column" };
        for (int i = 0; i < ops.length; i++) {
            if (ops[i] == "") { t.append (sep ()); continue; }
            var op = ops[i];
            var b = new Gtk.Button.with_label (names[i]);
            b.add_css_class ("flat");
            b.clicked.connect (() => { view.table_op (op); view.grab_focus (); });
            t.append (b);
        }
        t.append (sep ());
        header_row_btn = new Gtk.ToggleButton.with_label ("Header row");
        header_row_btn.add_css_class ("flat");
        header_row_btn.toggled.connect (() => { if (!syncing) { view.table_op ("header"); view.grab_focus (); } });
        t.append (header_row_btn);
        var del = new Gtk.Button.with_label ("Delete the table");
        del.add_css_class ("flat");
        del.clicked.connect (() => { view.table_op ("delete"); view.grab_focus (); });
        t.append (del);
        var tg = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        tg.hexpand = true;
        t.append (tg);
        t.append (text ("Tab goes to the next cell; past the last, a new row", "caption dim-label"));
        strip.add_named (t, "table");
        // a picture's, while one is picked
        var p = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        p.add_css_class ("writer-strip");
        var pk = text ("PICTURE", "caption-heading dim-label");
        pk.margin_end = 8;
        p.append (pk);
        string[] pops = { "smaller", "larger", "full", "", "left", "center", "right", "", "delete" };
        string[] pnames = { "Smaller", "Larger", "Full width", "", "Left", "Centre", "Right", "", "Delete" };
        for (int i = 0; i < pops.length; i++) {
            if (pops[i] == "") { p.append (sep ()); continue; }
            var op = pops[i];
            var b = new Gtk.Button.with_label (pnames[i]);
            b.add_css_class ("flat");
            b.clicked.connect (() => { view.picture_op (op); });
            p.append (b);
        }
        strip.add_named (p, "picture");
        strip.transition_type = Gtk.StackTransitionType.NONE;
        strip.vhomogeneous = false;
        strip.visible_child_name = "none";
        return strip;
    }

    // ── the start page ──

    private Gtk.Widget build_start () {
        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
        page.margin_start = 28; page.margin_end = 28; page.margin_top = 22; page.margin_bottom = 16;
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var t = text ("Start a document", "title-2");
        t.hexpand = true;
        head.append (t);
        var back = Crimson.pill ("Back to the document");
        back.clicked.connect (() => { stack.visible_child_name = "doc"; view.grab_focus (); });
        back.visible = false;
        stack.notify["visible-child-name"].connect (() => { back.visible = view.modified || path != null; });
        head.append (back);
        var open = Crimson.pill ("Open…");
        open.tooltip_text = "Open a document (Ctrl+O)";
        open.clicked.connect (() => open_dialog.begin ());
        head.append (open);
        page.append (head);
        var grid = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 16);
        grid.homogeneous = true;
        string[] ids = { "blank", "letter", "minutes", "report", "notice", "agenda" };
        string[] names = { "Blank", "Letter", "Minutes", "Report", "Notice", "Agenda" };
        for (int i = 0; i < ids.length; i++) {
            var id = ids[i];
            var b = new Gtk.Button ();
            b.add_css_class ("flat");
            b.add_css_class ("template");
            var v = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
            var sheet = new TemplateSheet (id);
            sheet.height_request = 150;
            v.append (sheet);
            v.append (text (names[i], "heading"));
            b.child = v;
            b.update_property (Gtk.AccessibleProperty.LABEL, names[i], -1);
            b.tooltip_text = id == "blank" ? "An empty page" : "A %s to fill in".printf (names[i].down ());
            b.clicked.connect (() => start_from (id));
            grid.append (b);
        }
        page.append (grid);
        var rh = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        rh.margin_top = 14;
        var rt = text ("Recent", "title-4");
        rt.hexpand = true;
        rh.append (rt);
        recent_find.placeholder_text = "Find a document";
        recent_find.width_chars = 26;
        recent_find.search_changed.connect (() => recent_list.invalidate_filter ());
        rh.append (recent_find);
        page.append (rh);
        recent_list.add_css_class ("writer-recent");
        recent_list.add_css_class ("navigation-sidebar");
        recent_list.selection_mode = Gtk.SelectionMode.NONE;
        recent_list.activate_on_single_click = true;
        recent_list.set_filter_func ((r) => {
            var p = r.get_data<string> ("path");
            var q = recent_find.text.strip ().down ();
            return p == null || q == "" || Path.get_basename (p).down ().contains (q);
        });
        recent_list.row_activated.connect ((r) => { var p = r.get_data<string> ("path"); if (p != null) open_paths ({ p }); });
        var rs = new Gtk.ScrolledWindow ();
        rs.child = recent_list;
        rs.vexpand = true;
        rs.hscrollbar_policy = Gtk.PolicyType.NEVER;
        page.append (rs);
        return Crimson.glass_page (this, page, head);
    }

    private static string recent_file () { return Path.build_filename (Environment.get_user_config_dir (), "redstar-writer", "recent.json"); }

    private static string[] recent_paths () {
        string[] list = {};
        try {
            string t;
            FileUtils.get_contents (recent_file (), out t);
            var parser = new Json.Parser ();
            parser.load_from_data (t);
            var root = parser.get_root ();
            if (root != null && root.get_node_type () == Json.NodeType.ARRAY)
                foreach (var n in root.get_array ().get_elements ()) if (n.get_value_type () == typeof (string)) list += n.get_string ();
        } catch (Error e) { }
        return list;
    }

    private static void remember_recent (string p) {
        var b = new Json.Builder ();
        b.begin_array ();
        b.add_string_value (p);
        int n = 1;
        foreach (var x in recent_paths ()) if (x != p && n++ < 40) b.add_string_value (x);
        b.end_array ();
        try {
            DirUtils.create_with_parents (Path.get_dirname (recent_file ()), 0700);
            FileUtils.set_contents (recent_file (), json_text (b.get_root (), true));
        } catch (Error e) { }
    }

    private void fill_recent (string[]? sample_list = null) {
        var c = recent_list.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); recent_list.remove (c); c = n; }
        var list = sample_list ?? recent_paths ();
        int shown = 0;
        var now = new DateTime.now_local ();
        foreach (var p in list) {
            if (sample_list == null && (!FileUtils.test (p, FileTest.IS_REGULAR) || !writer_opens (p))) continue;
            var row = new Gtk.ListBoxRow ();
            var h = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
            h.append (new Gtk.Image.from_icon_name ("x-office-document-symbolic"));
            var name = Path.get_basename (p);
            int dot = name.last_index_of_char ('.');
            var nb = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            nb.hexpand = true;
            nb.append (text (dot > 0 ? name.substring (0, dot) : name, "heading"));
            var kind = format_name (p);
            if (kind != "") { var k = text (kind, "caption dim-label"); nb.append (k); }
            h.append (nb);
            var folder = text (Path.get_dirname (p).replace (Environment.get_home_dir (), "~"), "caption dim-label");
            folder.width_request = 260;
            folder.ellipsize = Pango.EllipsizeMode.START;
            h.append (folder);
            string when = "";
            if (sample_list == null) {
                try {
                    var info = File.new_for_path (p).query_info (FileAttribute.TIME_MODIFIED, FileQueryInfoFlags.NONE);
                    var dt = info.get_modification_date_time ();
                    if (dt != null) when = video_when_text (dt.to_unix (), now.to_unix ());
                } catch (Error e) { }
            } else if (shown == 0) when = "Today, 18:40";
            else if (shown == 1) when = "Yesterday";
            else when = "%d Nov".printf (13 - shown * 3);
            var w = text (when, "caption dim-label", 1);
            w.width_request = 120;
            h.append (w);
            row.child = h;
            row.set_data<string> ("path", p);
            row.tooltip_text = p;
            recent_list.append (row);
            if (++shown >= 30) break;
        }
        if (shown == 0) {
            var e = text ("Documents you open or save show here.", "dim-label");
            e.margin_top = 12;
            recent_list.append (e);
        }
    }

    private static string format_name (string p) {
        switch (wfile_ext (p)) {
        case ".odt": return "OpenDocument";
        case ".docx": return "Word";
        case ".md": case ".markdown": return "Markdown";
        case ".html": case ".htm": return "Web page";
        case ".txt": case ".text": return "Text";
        default: return "";
        }
    }

    private void show_start () {
        if (!sample) fill_recent ();
        stack.visible_child_name = "start";
        title = "Writer";
    }

    private void start_from (string template) {
        // the document in this window when it's untouched, else a new window
        var w = (view.modified || path != null) ? new_window () : this;
        w.load_doc (template_doc (template), null);
        w.present ();
    }

    private WriterWindow new_window () {
        var w = new WriterWindow (application, false, "doc");
        w.load_doc (WDoc.empty (), null);
        return w;
    }

    // ── documents in and out ──

    public void open_paths (string[] paths) {
        foreach (var p in paths) {
            if (FileUtils.test (p, FileTest.IS_DIR)) continue;
            var target = (stack.visible_child_name == "start" || (!view.modified && path == null)) && !opened_here ? this : new_window ();
            target.open_file (p);
            target.present ();
            opened_here = true;
        }
    }

    private bool opened_here;

    private void drop_files (string[] paths) {
        string[] docs = {};
        foreach (var p in paths) {
            var e = wfile_ext (p);
            if (e == ".png" || e == ".jpg" || e == ".jpeg" || e == ".gif" || e == ".webp") insert_picture_file (p);
            else docs += p;
        }
        if (docs.length > 0) open_paths (docs);
    }

    private void open_file (string p) {
        try {
            var d = wdoc_open (p);
            load_doc (d, p);
            remember_recent (p);
        } catch (Error e) {
            Crimson.tell.begin (this, "Writer can't open %s".printf (Path.get_basename (p)), e.message);
        }
    }

    public void load_doc (WDoc d, string? p) {
        path = p;
        import_loss = d.import_loss;
        view.show_doc (d);
        if (d.landscape) view.fit_width ();
        saved_note = p != null ? "Opened" : "Not saved yet";
        stack.visible_child_name = "doc";
        update_names ();
        update_counts ();
        fill_outline ();
        sync_tools ();
        view.grab_focus ();
    }

    private void update_names () {
        string name = path != null ? Path.get_basename (path) : (view.doc.title != "" ? view.doc.title : "Untitled");
        int dot = name.last_index_of_char ('.');
        if (path != null && dot > 0) name = name.substring (0, dot);
        doc_name.label = name;
        title = (view.modified ? "● " : "") + name + " — Writer";
        var where = path != null ? Path.get_dirname (path).replace (Environment.get_home_dir (), "~") : "";
        string fmt = "";
        if (path != null) fmt = format_name (path) == "" ? "Writer document (.cbdoc)" : format_name (path) + " (%s)".printf (wfile_ext (path));
        string[] bits = {};
        if (import_loss != "") bits += "Save a copy to protect " + import_loss;
        bits += view.modified ? "Edited" : saved_note;
        if (fmt != "") bits += fmt;
        if (where != "") bits += where;
        doc_state.label = string.joinv (" · ", bits);
    }

    private async void open_dialog () {
        var d = new Gtk.FileDialog ();
        d.title = "Open a document";
        var f = new Gtk.FileFilter ();
        f.name = "Documents";
        foreach (var e in WRITER_OPENS) f.add_suffix (e.substring (1));
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (f);
        d.filters = filters;
        d.initial_folder = File.new_for_path (documents_dir ());
        try {
            var files = yield d.open_multiple (this, null);
            string[] paths = {};
            for (uint i = 0; i < files.get_n_items (); i++) { var x = (File) files.get_item (i); if (x.get_path () != null) paths += x.get_path (); }
            if (paths.length > 0) open_paths (paths);
        } catch (Error e) { }
    }

    private static string documents_dir () {
        return Environment.get_user_special_dir (UserDirectory.DOCUMENTS) ?? Environment.get_home_dir ();
    }

    /// Saves where it was, or asks where. True when it's saved.
    private async bool save (bool ask_where) {
        if (path == null || ask_where || import_loss != "") {
            var w = save_window (false);
            w.present ();
            return false;
        }
        return write_to (path);
    }

    private bool write_to (string p) {
        try {
            view.doc.import_loss = import_loss;
            wdoc_save (view.doc, p);
        } catch (Error e) {
            Crimson.tell.begin (this, "It couldn't be saved", e.message);
            return false;
        }
        path = p;
        import_loss = view.doc.import_loss = "";
        view.modified = false;
        saved_note = "Saved " + new DateTime.now_local ().format ("%H:%M");
        drop_recovery ();
        remember_recent (p);
        update_names ();
        return true;
    }

    /// Save as: a name, a folder, and the format, Writer's own first.
    public Gtk.Window save_window (bool as_main, bool close_after = false) {
        var w = new Gtk.Window ();
        w.title = import_loss == "" ? "Save as" : "Save a copy";
        if (as_main) w.application = application; else { w.transient_for = this; w.modal = true; }
        w.set_default_size (560, 520);
        w.resizable = false;
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        box.margin_start = 22; box.margin_end = 22; box.margin_top = 18; box.margin_bottom = 16;
        if (import_loss != "") {
            var notice = text ("Writer cannot preserve " + import_loss +
                ". The copy will omit these features. Your original will stay unchanged.", "caption");
            notice.wrap = true;
            notice.max_width_chars = 62;
            box.append (notice);
        }
        box.append (text ("Name", "caption dim-label"));
        var name = new Gtk.Entry ();
        name.update_property (Gtk.AccessibleProperty.LABEL, "Document name", -1);
        string base_name = path != null ? Path.get_basename (path) : view.doc.suggested_name ();
        int dot = base_name.last_index_of_char ('.');
        name.text = path != null && dot > 0 ? base_name.substring (0, dot) : base_name;
        if (import_loss != "") name.text += " - copy";
        box.append (name);
        string folder = path != null ? Path.get_dirname (path) : documents_dir ();
        var where = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        var wl = text ("In " + folder.replace (Environment.get_home_dir (), "~"), "caption");
        wl.ellipsize = Pango.EllipsizeMode.START;
        where.append (wl);
        var change = new Gtk.Button.with_label ("Change…");
        change.add_css_class ("flat");
        change.add_css_class ("caption");
        change.clicked.connect (() => {
            var fd = new Gtk.FileDialog ();
            fd.title = "Where to save it";
            fd.initial_folder = File.new_for_path (folder);
            fd.select_folder.begin (w, null, (o, r) => {
                try {
                    var f = fd.select_folder.end (r);
                    if (f != null && f.get_path () != null) { folder = f.get_path (); wl.label = "In " + folder.replace (Environment.get_home_dir (), "~"); }
                } catch (Error e) { }
            });
        });
        where.append (change);
        box.append (where);
        box.append (text ("As", "caption dim-label"));
        string[] exts = { ".cbdoc", ".odt", ".docx", ".md" };
        string[] titles = { "Writer document (.cbdoc)", "OpenDocument (.odt)", "Word (.docx)", "Markdown, web page or plain text" };
        string[] notes = { "Writer's own: keeps everything, exactly as you see it.",
                           "An open standard: opens in LibreOffice and most office programs.",
                           "For someone who uses Microsoft Word.",
                           "Words, headings, lists and tables only." };
        Gtk.CheckButton? first = null;
        var radios = new Gtk.CheckButton[4];
        var words = new Gtk.DropDown.from_strings ({ "Markdown (.md)", "Web page (.html)", "Plain text (.txt)" });
        words.width_request = 190;
        string cur = path != null ? wfile_ext (path) : ".cbdoc";
        for (int i = 0; i < 4; i++) {
            var r = new Gtk.CheckButton ();
            if (first == null) first = r; else r.group = first;
            var v = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            v.append (text (titles[i], "heading"));
            v.append (text (notes[i], "caption dim-label"));
            if (i == 3) { words.margin_top = 4; words.halign = Gtk.Align.START; v.append (words); }
            r.child = v;
            radios[i] = r;
            box.append (r);
        }
        int pick = cur == ".odt" ? 1 : cur == ".docx" ? 2 : (cur == ".md" || cur == ".markdown" || cur == ".html" || cur == ".htm" || cur == ".txt") ? 3 : 0;
        radios[pick].active = true;
        if (cur == ".html" || cur == ".htm") words.selected = 1; else if (cur == ".txt") words.selected = 2;
        var pdf = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        pdf.append (text ("A copy to send or print as it looks:", "caption dim-label"));
        var pdfb = new Gtk.Button.with_label ("Export as PDF…");
        pdfb.add_css_class ("flat");
        pdfb.add_css_class ("caption");
        pdfb.clicked.connect (() => { w.close (); export_pdf.begin (); });
        pdf.append (pdfb);
        box.append (pdf);
        var said = text ("", "caption");
        said.wrap = true;
        box.append (said);
        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        foot.halign = Gtk.Align.END;
        var cancel = Crimson.pill ("Cancel");
        cancel.clicked.connect (() => w.close ());
        foot.append (cancel);
        var ok = Crimson.pill (import_loss == "" ? "Save" : "Save a copy", true);
        ok.clicked.connect (() => {
            var n = name.text.strip ().replace ("/", "-");
            if (n == "") { said.label = "Give it a name."; return; }
            int sel = 0;
            for (int i = 0; i < 4; i++) if (radios[i].active) sel = i;
            var ext = sel < 3 ? exts[sel] : words.selected == 1 ? ".html" : words.selected == 2 ? ".txt" : ".md";
            if (n.down ().has_suffix (ext)) n = n.substring (0, n.length - ext.length);
            var target = Path.build_filename (folder, n + ext);
            if (sample) { w.close (); return; }
            if (import_loss != "" && FileUtils.test (target, FileTest.EXISTS | FileTest.IS_SYMLINK)) {
                said.label = "Choose a new name. Saving a copy cannot replace an existing file.";
                return;
            }
            if (FileUtils.test (target, FileTest.EXISTS) && target != path) {
                Crimson.ask.begin (w, "Replace %s?".printf (Path.get_basename (target)), "A file with that name is already there.", { "Cancel", "Replace" }, 0, 1, true, (o, r) => {
                    if (Crimson.ask.end (r) == 1 && write_to (target)) w.close ();
                });
                return;
            }
            if (write_to (target)) {
                w.close ();
                if (close_after) close ();
            }
        });
        foot.append (ok);
        box.append (foot);
        w.child = Crimson.glass_page (w, box, null, foot);
        name.activate.connect (() => ok.clicked ());
        return w;
    }

    private async void export_pdf () {
        if (import_loss != "" && (yield Crimson.ask (this, "Export a PDF copy?",
                "The PDF will omit " + import_loss + ". Your original will stay unchanged.",
                { "Cancel", "Export" }, 0, 0)) != 1) return;
        var d = new Gtk.FileDialog ();
        d.title = "Export as PDF";
        var n = path != null ? Path.get_basename (path) : view.doc.suggested_name ();
        int dot = n.last_index_of_char ('.');
        d.initial_name = (path != null && dot > 0 ? n.substring (0, dot) : n) + ".pdf";
        d.initial_folder = File.new_for_path (path != null ? Path.get_dirname (path) : documents_dir ());
        try {
            var f = yield d.save (this, null);
            if (f == null || f.get_path () == null) return;
            if (wfile_ext (f.get_path ()) != ".pdf" || (import_loss != "" && f.query_exists ()))
                throw new IOError.INVALID_ARGUMENT ("Choose a new file with a .pdf extension.");
            view.write_pdf (f.get_path ());
            saved_note = "Exported as PDF";
            update_names ();
        } catch (Error e) {
            if (!(e is Gtk.DialogError.DISMISSED)) Crimson.tell.begin (this, "The PDF couldn't be made", e.message);
        }
    }

    private void do_print () {
        var source = new Crimson.PrintDrawing (doc_name.label, () => view.pages, (cr, n, w, h) => view.print_page (cr, n, w));
        source.keep_size (Crimson.Paper.named (view.doc.letter ? "na_letter" : "iso_a4"), view.doc.landscape);
        Crimson.print_pages.begin (this, source);
    }

    // ── inserting ──

    private async void insert_picture () {
        var d = new Gtk.FileDialog ();
        d.title = "Insert a picture";
        var f = new Gtk.FileFilter ();
        f.name = "Pictures";
        f.add_mime_type ("image/png");
        f.add_mime_type ("image/jpeg");
        f.add_mime_type ("image/gif");
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (f);
        d.filters = filters;
        var pics = Environment.get_user_special_dir (UserDirectory.PICTURES);
        if (pics != null) d.initial_folder = File.new_for_path (pics);
        try {
            var file = yield d.open (this, null);
            if (file != null && file.get_path () != null) insert_picture_file (file.get_path ());
        } catch (Error e) { }
    }

    private void insert_picture_file (string p) {
        try {
            uint8[] raw;
            FileUtils.get_data (p, out raw);
            var b = new WBlock ();
            b.kind = WKind.IMAGE;
            b.image = new Bytes (raw);
            b.image_type = wtype_of_name (p);
            int w, h;
            if (!wimage_size (b.image, out w, out h)) {
                // another kind of picture: made into a PNG
                var tex = Gdk.Texture.from_bytes (b.image);
                b.image = tex.save_to_png_bytes ();
                b.image_type = "image/png";
            }
            b.img_align = WAlign.CENTER;
            view.insert_block (b);
        } catch (Error e) {
            Crimson.tell.begin (this, "That picture can't be used", e.message);
        }
    }

    private void insert_break () {
        var b = new WBlock ();
        b.kind = WKind.BREAK;
        view.insert_block (b);
    }

    private void ask_link () {
        var pop = new Gtk.Popover ();
        pop.set_parent (view);
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        box.margin_start = 10; box.margin_end = 10; box.margin_top = 10; box.margin_bottom = 10;
        box.append (text ("Link to", "heading"));
        var e = new Gtk.Entry ();
        e.placeholder_text = "https://…";
        e.width_chars = 36;
        e.text = view.link_here () ?? "";
        box.append (e);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        var remove = Crimson.pill ("Remove the link");
        remove.clicked.connect (() => { pop.popdown (); view.set_link (null); });
        remove.sensitive = e.text != "";
        row.append (remove);
        var ok = Crimson.pill ("Link", true);
        WAction go = () => {
            var u = e.text.strip ();
            if (u == "") return;
            if (!u.contains (":") && !u.has_prefix ("#")) u = (u.contains ("@") ? "mailto:" : "https://") + u;
            pop.popdown ();
            view.set_link (u);
        };
        ok.clicked.connect (() => go ());
        e.activate.connect (() => go ());
        row.append (ok);
        box.append (row);
        pop.child = box;
        pop.pointing_to = { view.get_width () / 2 - 10, 60, 20, 1 };
        pop.closed.connect (() => { Idle.add (() => { pop.unparent (); view.grab_focus (); return GLib.Source.REMOVE; }); });
        pop.popup ();
        e.grab_focus ();
    }

    // ── a revision by a model on this computer ──

    private ReviseWindow? revising;

    private void revise () {
        if (revising != null) { revising.present (); return; }
        revise_window (false).present ();
    }

    public Gtk.Window revise_window (bool as_main) {
        // the picture's: three paragraphs of the minutes, asked at once
        if (as_main) view.select_between (view.doc.blocks[4].para, view.doc.blocks[6].para);
        var w = new ReviseWindow (view, as_main);
        if (as_main) w.application = application; else w.transient_for = this;
        revising = w;
        w.close_request.connect (() => { revising = null; view.grab_focus (); return false; });
        return w;
    }

    // ── find ──

    private void show_find (bool replace) {
        find_bar.reveal_child = true;
        var sel = view.selected_text ();
        if (sel != "" && !sel.contains ("\n") && sel.length < 80) find_entry.text = sel;
        if (replace) replace_entry.grab_focus (); else { find_entry.grab_focus (); find_entry.select_region (0, -1); }
        run_find ();
    }

    private void hide_find () {
        find_bar.reveal_child = false;
        view.clear_find ();
        view.grab_focus ();
    }

    private void run_find () {
        if (!find_bar.reveal_child) return;
        view.find (find_entry.text, match_case.active, whole_words.active);
        update_find_count ();
        if (find_entry.has_focus || find_entry.get_focus_child () != null) { } else find_entry.grab_focus ();
    }

    private void update_find_count () {
        int n = view.match_count;
        if (find_entry.text == "") find_count.label = "";
        else if (n == 0) find_count.label = "Not found";
        else find_count.label = "%d of %d".printf (view.match_cur + 1, n);
    }

    // ── keeping in step ──

    private void on_changed () {
        update_names ();
        if (counts_pending == 0) counts_pending = Timeout.add (300, () => { counts_pending = 0; update_counts (); fill_outline (); return GLib.Source.REMOVE; });
    }

    private void update_counts () {
        int w, c;
        view.doc.counts (out w, out c);
        st_words.label = w == 1 ? "1 word" : "%d words".printf (w);
        st_page.label = "Page %d of %d".printf (view.caret_page (), view.pages);
        string lang = checker != null && checker.get_language () != null ? lang_name (checker.get_language ()) : "English";
        int bad = spelling_on ? view.misspelt_count () : 0;
        if (!spelling_on) st_spell.label = "Spelling off";
        else if (bad == 0) st_spell.label = lang;
        else if (bad == 1) st_spell.label = lang + " · 1 spelling";
        else st_spell.label = "%s · %d spellings".printf (lang, bad);
        st_paper.label = view.doc.paper_label ();
    }

    private static string lang_name (string code) {
        switch (code.split ("_")[0]) {
        case "en": return code.has_suffix ("GB") ? "English (UK)" : code.has_suffix ("US") ? "English (US)" : "English";
        case "de": return "German";
        case "fr": return "French";
        case "es": return "Spanish";
        case "it": return "Italian";
        case "pt": return "Portuguese";
        case "ru": return "Russian";
        default: return code;
        }
    }

    private void fill_outline () {
        var c = outline.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); outline.remove (c); c = n; }
        var heads = view.headings ();
        foreach (var p in heads) {
            var r = new Gtk.ListBoxRow ();
            var l = text (p.text ().replace ("\n", " "));
            l.ellipsize = Pango.EllipsizeMode.END;
            l.margin_start = p.style == WStyle.H1 ? 0 : p.style == WStyle.H2 ? 12 : 24;
            if (p.style == WStyle.H1) l.add_css_class ("heading");
            r.child = l;
            r.set_data<WPara> ("para", p);
            // drag a heading onto another to move its section before it
            var src = new Gtk.DragSource ();
            var para = p;
            src.prepare.connect ((x, y) => { dragging = para; return new Gdk.ContentProvider.for_value ("writer-section"); });
            r.add_controller (src);
            var dt = new Gtk.DropTarget (typeof (string), Gdk.DragAction.COPY | Gdk.DragAction.MOVE);
            dt.drop.connect ((v, x, y) => { if (dragging != null && dragging != para) view.move_section (dragging, para); dragging = null; return true; });
            r.add_controller (dt);
            outline.append (r);
        }
        if (heads.length == 0) {
            var e = text ("Headings show here as you write them.", "caption dim-label");
            e.wrap = true;
            e.margin_start = 10; e.margin_top = 6;
            outline.append (e);
        }
        highlight_outline ();
    }

    private WPara? dragging;

    private void highlight_outline () {
        // the heading the caret is under
        var caret = view.caret_para;
        WPara? under = null;
        foreach (var b in view.doc.blocks) {
            if (b.kind == WKind.PARA && (b.para.style == WStyle.H1 || b.para.style == WStyle.H2 || b.para.style == WStyle.H3)) under = b.para;
            if (b.para == caret) break;
            if (b.kind == WKind.TABLE) { bool found = false; foreach (var row in b.rows) foreach (var cell in row) if (cell == caret) found = true; if (found) break; }
        }
        var c = outline.get_first_child ();
        while (c != null) {
            var r = c as Gtk.ListBoxRow;
            if (r != null && r.get_data<WPara> ("para") == under) { outline.select_row (r); return; }
            c = c.get_next_sibling ();
        }
        outline.unselect_all ();
    }

    private void sync_tools () {
        syncing = true;
        var p = view.caret_para;
        var f = view.current_format ();
        if (p != null) style_box.selected = p.style;
        int fi = 0;
        for (int i = 1; i < FONTS.length; i++) if (f.font == FONTS[i]) fi = i;
        font_box.selected = fi;
        double size = f.size > 0 ? f.size : (p != null ? wstyle_size (p.style) : 11);
        uint si = 3;
        for (int i = 0; i < SIZES.length; i++) if (double.parse (SIZES[i]) == size) si = i;
        size_box.selected = si;
        bold_btn.active = view.flag_on ("bold");
        italic_btn.active = view.flag_on ("italic");
        under_btn.active = view.flag_on ("underline");
        if (p != null) {
            align_icon.icon_name = p.align == WAlign.CENTER ? "format-justify-center-symbolic" : p.align == WAlign.RIGHT ? "format-justify-right-symbolic" : p.align == WAlign.JUSTIFY ? "format-justify-fill-symbolic" : "format-justify-left-symbolic";
            bullets_btn.active = p.list == WList.BULLET;
            numbers_btn.active = p.list == WList.NUMBER;
        }
        undo_btn.sensitive = view.can_undo;
        redo_btn.sensitive = view.can_redo;
        int r, c;
        var t = view.current_table (out r, out c);
        if (view.picked != null && view.picked.kind == WKind.IMAGE) strip.visible_child_name = "picture";
        else if (t != null) { strip.visible_child_name = "table"; header_row_btn.active = t.header_row; }
        else strip.visible_child_name = "none";
        syncing = false;
        st_page.label = "Page %d of %d".printf (view.caret_page (), view.pages);
        highlight_outline ();
    }

    // ── right-click: spelling and the clipboard ──

    private void show_context_menu (double x, double y, string? word, WPara? p, int start, int end) {
        var pop = new Gtk.Popover ();
        pop.set_parent (view);
        pop.has_arrow = false;
        pop.pointing_to = { (int) x, (int) y, 1, 1 };
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        box.margin_start = 4; box.margin_end = 4; box.margin_top = 4; box.margin_bottom = 4;
        bool wrong = word != null && p != null && spelling_on && (sample ? word == "commitee" : checker != null && !checker.check_word (word, word.length));
        if (wrong) {
            string[] fixes = sample ? new string[] { "committee", "committees" } : (checker != null ? checker.list_corrections (word) : new string[0]);
            int shown = 0;
            foreach (var fx in fixes) {
                if (shown++ >= 6) break;
                var fix = fx;
                var b = menu_item (fix, () => view.replace_range (p, start, end, fix), pop);
                b.add_css_class ("heading");
                box.append (b);
            }
            if (shown == 0) box.append (text ("No suggestions", "caption dim-label"));
            box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            var w = word;
            box.append (menu_item ("Add to the dictionary", () => { if (checker != null) checker.add_word (w); view.respell (); update_counts (); }, pop));
            box.append (menu_item ("Ignore here", () => { if (checker != null) checker.ignore_word (w); view.respell (); update_counts (); }, pop));
            box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        }
        box.append (menu_item ("Cut", () => view.cut (), pop));
        box.append (menu_item ("Copy", () => view.copy (), pop));
        box.append (menu_item ("Paste", () => view.paste (), pop));
        box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        box.append (menu_item ("Link…", () => ask_link (), pop));
        if (view.has_selection) box.append (menu_item ("Revise with a local model…", () => revise (), pop));
        pop.child = box;
        pop.closed.connect (() => { Idle.add (() => { pop.unparent (); return GLib.Source.REMOVE; }); });
        pop.popup ();
    }

    // ── keys ──

    private bool on_key (uint k, uint code, Gdk.ModifierType mods) {
        bool ctrl = (mods & Gdk.ModifierType.CONTROL_MASK) != 0, shift = (mods & Gdk.ModifierType.SHIFT_MASK) != 0;
        if (k == Gdk.Key.Escape && find_bar.reveal_child) { hide_find (); return true; }
        if (k == Gdk.Key.F6 && stack.visible_child_name == "doc") return view.grab_focus ();
        if (!ctrl) return false;
        switch (Gdk.keyval_to_lower (k)) {
        case Gdk.Key.n:
            if (stack.visible_child_name == "start") start_from ("blank");
            else new_window ().present ();
            return true;
        case Gdk.Key.o: open_dialog.begin (); return true;
        case Gdk.Key.s: save.begin (shift); return true;
        case Gdk.Key.p: if (stack.visible_child_name == "doc") do_print (); return true;
        case Gdk.Key.w: close (); return true;
        default: break;
        }
        if (stack.visible_child_name != "doc") return false;
        switch (Gdk.keyval_to_lower (k)) {
        case Gdk.Key.f: show_find (false); return true;
        case Gdk.Key.h: show_find (true); return true;
        case Gdk.Key.k: ask_link (); return true;
        case Gdk.Key.l: view.set_align (WAlign.LEFT); return true;
        case Gdk.Key.e: view.set_align (WAlign.CENTER); return true;
        case Gdk.Key.r: if (shift) revise (); else view.set_align (WAlign.RIGHT); return true;
        case Gdk.Key.j: view.set_align (WAlign.JUSTIFY); return true;
        case Gdk.Key.@0: view.set_style (WStyle.NORMAL); return true;
        case Gdk.Key.@1: view.set_style (WStyle.H1); return true;
        case Gdk.Key.@2: view.set_style (WStyle.H2); return true;
        case Gdk.Key.@3: view.set_style (WStyle.H3); return true;
        case Gdk.Key.plus: case Gdk.Key.equal: case Gdk.Key.KP_Add: view.zoom = view.zoom * 1.1; return true;
        case Gdk.Key.minus: case Gdk.Key.KP_Subtract: view.zoom = view.zoom / 1.1; return true;
        case Gdk.Key.Return: case Gdk.Key.KP_Enter: insert_break (); return true;
        default: return false;
        }
    }

    // ── closing, and what's kept if Writer stops ──

    private bool closing_ok;

    private bool on_close () {
        if (closing_ok || sample || !view.modified) { drop_recovery (); stop (); return false; }
        ask_close.begin ();
        return true;
    }

    private async void ask_close () {
        var a = yield Crimson.ask (this, "Save the changes to “%s”?".printf (doc_name.label), "If you don't, they're lost.", { "Cancel", "Don't save", "Save" }, 0, 2);
        if (a == 1) { closing_ok = true; close (); }
        else if (a == 2) {
            if (path == null || import_loss != "") { save_window (false, true).present (); return; }
            if (write_to (path)) { closing_ok = true; close (); }
        }
    }

    private void stop () {
        if (revising != null) revising.close ();
        if (autosave != 0) { Source.remove (autosave); autosave = 0; }
    }

    private static string recovery_dir () { return Path.build_filename (Environment.get_user_data_dir (), "redstaros", "writer-recovery"); }

    private void keep_recovery () {
        if (!view.modified || sample) return;
        try {
            DirUtils.create_with_parents (recovery_dir (), 0700);
            FileUtils.set_contents (Path.build_filename (recovery_dir (), recovery_id + ".cbdoc"), cbdoc_text (view.doc));
            FileUtils.set_contents (Path.build_filename (recovery_dir (), recovery_id + ".path"), path ?? "");
        } catch (Error e) { }
    }

    private void drop_recovery () {
        FileUtils.remove (Path.build_filename (recovery_dir (), recovery_id + ".cbdoc"));
        FileUtils.remove (Path.build_filename (recovery_dir (), recovery_id + ".path"));
    }

    /// Documents left unsaved when Writer last stopped, offered back.
    private async void check_recovery () {
        Dir? dir = null;
        try { dir = Dir.open (recovery_dir ()); } catch (Error e) { return; }
        string? n;
        string[] found = {};
        while ((n = dir.read_name ()) != null) if (n.has_suffix (".cbdoc")) found += n;
        if (found.length == 0) return;
        var a = yield Crimson.ask (this, found.length == 1 ? "A document wasn't saved when Writer last stopped" : "%d documents weren't saved when Writer last stopped".printf (found.length),
            "Writer kept a copy. Open it to save it, or let it go.", { "Let it go", "Open" }, 0, 1);
        foreach (var f in found) {
            var file = Path.build_filename (recovery_dir (), f);
            var id = f.substring (0, f.length - 6);
            if (a == 1) {
                try {
                    string t, orig = "";
                    FileUtils.get_contents (file, out t);
                    try { FileUtils.get_contents (Path.build_filename (recovery_dir (), id + ".path"), out orig); } catch (Error e) { }
                    var d = cbdoc_parse (t);
                    if (d != null) {
                        var w = (stack.visible_child_name == "start" && !view.modified && path == null) ? this : new_window ();
                        var ext = wfile_ext (orig);
                        if (ext == ".docx" || ext == ".odt") {
                            try { d.import_loss = new WriterLoss ().scan (wzip_read (orig), ext == ".docx"); }
                            catch (Error e) { d.import_loss = "unverified content from the original"; }
                        }
                        w.load_doc (d, orig != "" ? orig : null);
                        w.view.modified = true;
                        w.saved_note = "Recovered";
                        w.update_names ();
                        w.present ();
                    }
                } catch (Error e) { }
            }
            FileUtils.remove (file);
            FileUtils.remove (Path.build_filename (recovery_dir (), id + ".path"));
        }
    }

    // ── templates ──

    private static WDoc template_doc (string id) {
        var d = new WDoc ();
        var today = new DateTime.now_local ().format ("%-d %B %Y");
        WAct nothing = () => { };
        nothing ();
        switch (id) {
        case "letter":
            add (d, "[Your name]\n[Your address]", WStyle.NORMAL, WAlign.RIGHT);
            add (d, today, WStyle.NORMAL, WAlign.RIGHT);
            add (d, "[Their name]\n[Their address]");
            add (d, "Dear [name],");
            add (d, "[What you're writing about.]");
            add (d, "Yours sincerely,");
            add (d, "[Your name]");
            break;
        case "minutes":
            add (d, "Minutes of the [name] meeting", WStyle.H1);
            add (d, "%s, [place]. Chair: [name]. Minutes: [name].".printf (today));
            add (d, "Present", WStyle.H2);
            add (d, "[Names, or how many]");
            add (d, "1. [The first item]", WStyle.H2);
            add (d, "[What was said, and what was agreed.]");
            add (d, "Next meeting", WStyle.H2);
            add (d, "[Date, time and place]");
            break;
        case "report":
            add (d, "[The report's title]", WStyle.H1);
            add (d, "[Who it's from] · %s".printf (today));
            add (d, "Summary", WStyle.H2);
            add (d, "[The findings in a few lines.]");
            add (d, "Background", WStyle.H2);
            add (d, "[Why this report.]");
            add (d, "Findings", WStyle.H2);
            add (d, "[What was found.]");
            add (d, "Recommendations", WStyle.H2);
            var l = new WPara.of_text ("[The first]");
            l.list = WList.NUMBER;
            d.blocks.add (new WBlock.of (l));
            break;
        case "notice":
            add (d, "[WHAT'S HAPPENING]", WStyle.H1, WAlign.CENTER);
            add (d, "[Day, date and time]", WStyle.H2, WAlign.CENTER);
            add (d, "[Where]", WStyle.NORMAL, WAlign.CENTER);
            add (d, "[A line or two on why it matters, and who's welcome.]", WStyle.NORMAL, WAlign.CENTER);
            break;
        case "agenda":
            add (d, "Agenda: [the meeting]", WStyle.H1);
            add (d, "%s, [time], [place]".printf (today));
            var t = new WBlock.table (4, 3);
            t.header_row = true;
            t.rows[0][0] = new WPara.of_text ("Item");
            t.rows[0][1] = new WPara.of_text ("Who");
            t.rows[0][2] = new WPara.of_text ("Time");
            d.blocks.add (t);
            break;
        default:
            break;
        }
        d.ensure_valid ();
        return d;
    }

    private static void add (WDoc d, string t, WStyle s = WStyle.NORMAL, WAlign a = WAlign.LEFT) {
        var p = new WPara.of_text (t, s);
        p.align = a;
        d.blocks.add (new WBlock.of (p));
    }

    // ── the samples CI draws ──

    private void fill_sample (string page) {
        if (page == "letter") {
            // lines on the right and lines on the left, all selected: the words and their marking in the same place
            load_doc (template_doc ("letter"), null);
            view.select_all ();
            return;
        }
        var d = new WDoc ();
        var k = new WPara.of_text ("EASTSIDE TENANTS’ ASSOCIATION");
        k.format (0, k.length (), (r) => { r.font = "Noto Sans"; r.size = 9; r.color = "#6b6e76"; });
        d.blocks.add (new WBlock.of (k));
        d.blocks.add (new WBlock.of (new WPara.of_text ("Minutes of the general meeting", WStyle.H1)));
        var when = new WPara.of_text ("Thursday 14 November 2026, the community room, 41 Mill Street. Chair: R. Okafor. Minutes: J. Lind.");
        when.format (0, when.length (), (r) => { r.color = "#45474d"; });
        d.blocks.add (new WBlock.of (when));
        d.blocks.add (new WBlock.of (new WPara.of_text ("Present", WStyle.H2)));
        d.blocks.add (new WBlock.of (new WPara.of_text ("Thirty-one members from nine buildings, and two members of the housing commitee of the city council.")));
        d.blocks.add (new WBlock.of (new WPara.of_text ("1. Repairs at 41 Mill Street", WStyle.H2)));
        var rp = new WPara.of_text ("The landlord has answered none of the eleven repair requests made since August. The meeting agreed:");
        rp.align = WAlign.JUSTIFY;
        d.blocks.add (new WBlock.of (rp));
        foreach (var item in new string[] { "to send one letter for all eleven, signed by every tenant;", "to ask the council’s inspector to visit before 1 December." }) {
            var li = new WPara.of_text (item);
            li.list = WList.BULLET;
            d.blocks.add (new WBlock.of (li));
        }
        var t = new WBlock.table (4, 4);
        t.header_row = true;
        string[,] cells = { { "Flat", "Repair", "Asked for", "From the landlord" }, { "2B", "Damp in the bedroom", "4 Aug", "Nothing" },
                            { "4A", "No heating since October", "2 Oct", "“Next week”" }, { "5C", "Broken entry door", "19 Sep", "Nothing" } };
        for (int r = 0; r < 4; r++) for (int c = 0; c < 4; c++) t.rows[r][c] = new WPara.of_text (cells[r, c]);
        d.blocks.add (t);
        d.blocks.add (new WBlock.of (new WPara.of_text ("2. The strike fund", WStyle.H2)));
        var fund = new WPara.of_text ("The fund stands at £2,140, raised from forty-two households since the spring. Members asked that the treasurer’s report be read at every meeting from now on.");
        fund.format (19, 6, (r) => { r.bold = true; });
        d.blocks.add (new WBlock.of (fund));
        d.blocks.add (new WBlock.of (new WPara.of_text ("No money will be spent from the fund without a vote of the general meeting.", WStyle.QUOTE)));
        d.blocks.add (new WBlock.of (new WPara.of_text ("3. Next meeting", WStyle.H2)));
        d.blocks.add (new WBlock.of (new WPara.of_text ("Thursday 12 December, 19:00, the same room. Everyone in the nine buildings is welcome.")));
        d.landscape = page == "layout";
        path = Path.build_filename (Environment.get_home_dir (), "Documents", "Association", "Minutes, 14 November.cbdoc");
        load_doc (d, path);
        saved_note = "Saved a moment ago";
        update_names ();
        fill_recent ({ path, "/home/ana/Documents/Association/Letter to the landlord, repairs.cbdoc", "/home/ana/Downloads/Treasurer’s report, autumn.docx",
                       "/home/ana/Documents/Association/Notice: general meeting.odt", "/home/ana/Notes/Reading list.md" });
        if (page == "start") { show_start (); return; }
        if (page == "layout") {
            // the page on its side, and the menu that turned it
            Timeout.add (600, () => { layout_btn.popup (); return GLib.Source.REMOVE; });
            return;
        }
        if (page == "find") {
            // in the table, with "landlord" found (once the window has its size, so the page can scroll to it)
            find_entry.text = "landlord";
            replace_entry.text = "owner";
            whole_words.active = true;
            find_bar.reveal_child = true;
            Timeout.add (500, () => {
                view.find ("landlord", false, true);
                view.find_step (1);
                update_find_count ();
                sync_tools ();
                return GLib.Source.REMOVE;
            });
            return;
        }
        // on the heading of the repairs, the cursor in the word that's spelt wrong
        view.go_to (d.blocks[5].para);
        sync_tools ();
        Timeout.add (600, () => {
            var pr = d.blocks[4].para;
            int s = pr.text ().index_of ("commitee");
            show_context_menu (380, 290, "commitee", pr, s, s + 8);
            return GLib.Source.REMOVE;
        });
    }
}

/// A template's first page, drawn small.
class TemplateSheet : Gtk.Widget {
    private string id;
    public TemplateSheet (string id) { this.id = id; }

    public override void snapshot (Gtk.Snapshot s) {
        float w = get_width (), h = get_height ();
        Graphene.Rect all = { { 0, 0 }, { w, h } };
        var cr = s.append_cairo (all);
        cr.set_source_rgb (1, 1, 1);
        rounded (cr, 0, 0, w, h, 4);
        cr.fill ();
        double x = 12, y = 14, cw = w - 24;
        Bar bar = (frac, hh, grey, right) => {
            cr.set_source_rgb (grey, grey, grey + 0.02);
            double bw = cw * frac;
            cr.rectangle (right ? x + cw - bw : x, y, bw, hh);
            cr.fill ();
            y += hh + 5;
        };
        switch (id) {
        case "blank":
            cr.set_source_rgb (0.42, 0.43, 0.46);
            cr.set_line_width (2);
            cr.move_to (w / 2 - 10, h / 2); cr.line_to (w / 2 + 10, h / 2);
            cr.move_to (w / 2, h / 2 - 10); cr.line_to (w / 2, h / 2 + 10);
            cr.stroke ();
            break;
        case "letter":
            bar (0.4, 4, 0.79, true); bar (0.45, 4, 0.79, false); y += 4; bar (0.3, 4, 0.79, false); y += 4;
            bar (1, 3, 0.89, false); bar (1, 3, 0.89, false); bar (0.8, 3, 0.89, false);
            break;
        case "minutes":
            bar (0.7, 7, 0.27, false); bar (0.5, 3, 0.79, false); y += 4; bar (0.35, 4, 0.54, false); bar (1, 3, 0.89, false);
            y += 2; bar (0.35, 4, 0.54, false); bar (1, 3, 0.89, false); bar (0.7, 3, 0.89, false);
            break;
        case "report":
            y += 26; bar (0.8, 8, 0.27, false); bar (0.55, 4, 0.79, false); y = h - 26; bar (1, 3, 0.89, false); bar (0.6, 3, 0.89, false);
            break;
        case "notice":
            cr.set_source_rgb (0.78, 0.06, 0.18);
            cr.rectangle (12, 12, w - 24, 40);
            cr.fill ();
            y = 60; x = 22; cw = w - 44; bar (1, 9, 0.11, false); bar (0.75, 3, 0.79, false); bar (0.85, 3, 0.79, false);
            break;
        case "agenda":
            bar (0.5, 6, 0.27, false); y += 4;
            for (int r = 0; r < 3; r++) for (int c = 0; c < 3; c++) {
                cr.set_source_rgb (r == 0 ? 0.89 : 0.95, r == 0 ? 0.89 : 0.95, r == 0 ? 0.91 : 0.96);
                cr.rectangle (x + c * (cw / 3), y + r * 13, cw / 3 - 3, 10);
                cr.fill ();
            }
            break;
        default: break;
        }
    }

    private delegate void Bar (double frac, double h, double grey, bool right);

    private static void rounded (Cairo.Context cr, double x, double y, double w, double h, double r) {
        cr.new_sub_path ();
        cr.arc (x + w - r, y + r, r, -Math.PI / 2, 0);
        cr.arc (x + w - r, y + h - r, r, 0, Math.PI / 2);
        cr.arc (x + r, y + h - r, r, Math.PI / 2, Math.PI);
        cr.arc (x + r, y + r, r, Math.PI, 3 * Math.PI / 2);
        cr.close_path ();
    }
}

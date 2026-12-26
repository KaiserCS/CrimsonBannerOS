// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;
namespace Utility {
delegate void SlidesAction ();
// Same office palette and small colour indicator as the original OfficeChrome.
class SlidesColour : Gtk.Box {
    private Gtk.MenuButton control = new Gtk.MenuButton ();
    private Gtk.Box line = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.CssProvider line_style = new Gtk.CssProvider ();
    private string current_colour = "";
    public signal void picked (string value);
    public void configure (string? label, string? icon, string tip, string? none, Gtk.Window owner) {
        control.add_css_class ("flat"); control.add_css_class ("tool"); control.add_css_class ("slides-colour");
        tooltip_text = tip; control.tooltip_text = tip; control.always_show_arrow = false;
        control.update_property (Gtk.AccessibleProperty.LABEL, tip, -1);
        append (control);
        var face = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
        face.valign = Gtk.Align.CENTER; face.halign = Gtk.Align.CENTER;
        if (label != null) face.append (new Gtk.Label (label));
        else if (icon != null) face.append (new Gtk.Image.from_icon_name (icon));
        line.add_css_class ("office-colour-line"); line.get_style_context ().add_provider (line_style, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 3);
        face.append (line); control.child = face;
        var pop = new Gtk.Popover (); pop.has_arrow = false;
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        box.margin_start = 6; box.margin_end = 6; box.margin_top = 6; box.margin_bottom = 6;
        var grid = new Gtk.Grid (); grid.column_spacing = 4; grid.row_spacing = 4;
        string[] palette = {"#000000","#404040","#7F7F7F","#BFBFBF","#FFFFFF","#C8102E","#E8590C","#F2C200","#2F9E44","#0B7285","#1C7ED6","#5F3DC4","#A61E4D","#8B4513","#FFD8A8","#FFF3BF","#D3F9D8","#C5F6FA","#D0EBFF","#E5DBFF"};
        for (int i = 0; i < palette.length; i++) {
            string colour = palette[i];
            var swatch = new Gtk.Button (); swatch.add_css_class ("office-swatch"); swatch.tooltip_text = colour;
            swatch.update_property (Gtk.AccessibleProperty.LABEL, colour, -1);
            var css = new Gtk.CssProvider (); css.load_from_string ("* { background-color: %s; background-image: none; }".printf (colour));
            // (over the glass's own sheet, which draws a menu's buttons)
            swatch.get_style_context ().add_provider (css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 11);
            swatch.clicked.connect (() => { pop.popdown (); set_colour (colour); picked (colour); });
            grid.attach (swatch, i % 5, i / 5);
        }
        box.append (grid);
        if (none != null) {
            var clear = new Gtk.Button.with_label (none); clear.add_css_class ("flat");
            clear.clicked.connect (() => { pop.popdown (); set_colour (""); picked (""); }); box.append (clear);
        }
        var custom = new Gtk.Entry (); custom.placeholder_text = "#RRGGBB"; custom.width_chars = 9;
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        var apply = new Gtk.Button.with_label ("Apply"); apply.add_css_class ("flat");
        custom.tooltip_text = "Custom colour";
        apply.clicked.connect (() => { if (apply_custom (custom.text)) pop.popdown (); });
        custom.activate.connect (() => { if (apply_custom (custom.text)) pop.popdown (); });
        row.append (custom); row.append (apply); box.append (row);
        pop.child = box; control.popover = pop; set_colour ("");
    }
    private bool apply_custom (string value) {
        Gdk.RGBA rgba = Gdk.RGBA (); if (!rgba.parse (value)) return false;
        string hex = "#%02X%02X%02X".printf ((int) (rgba.red * 255 + 0.5), (int) (rgba.green * 255 + 0.5), (int) (rgba.blue * 255 + 0.5));
        set_colour (hex); picked (hex); return true;
    }
    public void set_colour (string value) {
        current_colour = value;
        Gdk.RGBA rgba = Gdk.RGBA ();
        string style = "* { background: transparent; border: 1px solid @border; }";
        if (value != "" && rgba.parse (value)) style = "* { background: %s; border: none; }".printf (rgba.to_string ());
        line_style.load_from_string (style);
    }
}

private class SlidesTab : Object {
    public SlidesDocument document;
    public string? path;
    public bool dirty;
    public bool imported;
    public int slide;
    public int zoom = 100;
    public Json.Object? selected;
    public GenericArray<string> undo = new GenericArray<string> ();
    public GenericArray<string> redo = new GenericArray<string> ();
    public Gtk.Label? label;
    public SlidesTab (SlidesDocument document) { this.document = document; }
}
class SlidesWindow : Gtk.ApplicationWindow, Opener {
    private GenericArray<SlidesTab> documents = new GenericArray<SlidesTab> ();
    private Gtk.Box tab_strip = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
    private int active_tab;
    private bool tab_busy;
    private SlidesDocument doc = new SlidesDocument ();
    private SlidesRender render = new SlidesRender ();
    private Gtk.DrawingArea canvas = new Gtk.DrawingArea ();
    private Gtk.ListBox thumbnails = new Gtk.ListBox ();
    private Gtk.Button? tray_remove;
    private Gtk.TextView notes = new Gtk.TextView ();
    private Gtk.TextView words = new Gtk.TextView ();
    private Gtk.Label status = new Gtk.Label ("");
    private Gtk.Label name_label = new Gtk.Label ("");
    private Gtk.DropDown layouts = choice ({"Title slide", "Title and content", "Section header", "Two content", "Blank"}, 160);
    private Gtk.DropDown transition = choice ({"None", "Fade", "Push"}, 96);
    private Gtk.DropDown shapes = choice ({"Line", "Oval", "Rectangle", "Triangle", "Diamond"}, 128);
    private Gtk.DropDown themes = choice ({"Crimson Banner", "Dark", "Ocean", "Forest", "Sunset", "Midnight", "Paper"}, 120);
    private Gtk.DropDown vertical_align_box = choice ({"Top", "Middle", "Bottom"}, 96);
    private Gtk.ToggleButton bullets = new Gtk.ToggleButton ();
    private SlidesColour stroke = new SlidesColour ();
    private Gtk.SpinButton stroke_width = new Gtk.SpinButton.with_range (0, 12, 1);
    private Gtk.Box note_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
    private Gtk.Overlay stage = new Gtk.Overlay ();
    private Gtk.ScrolledWindow stage_scroll = new Gtk.ScrolledWindow ();
    private Gtk.Label zoom_label = new Gtk.Label ("100%");
    private int zoom = 100;
    private Gtk.Label state_label = new Gtk.Label ("");
    private Gtk.Box tab_bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.Revealer object_strip = new Gtk.Revealer ();
    private Gtk.Label object_kicker;
    private Gtk.Label valign_label;
    private Gtk.Widget valign_sep;
    private Gtk.Popover text_editor = new Gtk.Popover ();
    private string? clipboard_item;
    private string? clipboard_image;
    private string? clipboard_id;
    private Gtk.DropDown size = choice ({"12", "14", "16", "18", "20", "24", "28", "32", "36", "40", "44", "48", "54", "60", "66", "72", "88", "96", "120"}, 68);
    private int[] font_sizes = {12,14,16,18,20,24,28,32,36,40,44,48,54,60,66,72,88,96,120};
    private Gtk.DropDown font = new Gtk.DropDown.from_strings ({"DejaVu Sans"});
    private string[] font_names = {"DejaVu Sans"};
    private Gtk.ToggleButton bold = new Gtk.ToggleButton.with_label ("B");
    private Gtk.ToggleButton italic = new Gtk.ToggleButton.with_label ("I");
    private Gtk.ToggleButton underline = new Gtk.ToggleButton.with_label ("U");
    private Gtk.ToggleButton align_left = new Gtk.ToggleButton ();
    private Gtk.ToggleButton align_center = new Gtk.ToggleButton ();
    private Gtk.ToggleButton align_right = new Gtk.ToggleButton ();
    private Gtk.SpinButton rotation = new Gtk.SpinButton.with_range (-360, 360, 1);
    private SlidesColour ink = new SlidesColour ();
    private SlidesColour background = new SlidesColour ();
    private SlidesColour fill = new SlidesColour ();
    private Json.Object? selected;
    private int at;
    private string? path;
    private bool syncing;
    private bool dirty;
    private bool imported;   // an approximation of the file at path, which is never saved over
    private bool closing;
    private bool dragging;
    private double guide_x = -1;
    private double guide_y = -1;
    private double ox;
    private double oy;
    private double scale = 1;
    private double left;
    private double top;
    private GenericArray<string> undo = new GenericArray<string> ();
    private GenericArray<string> redo = new GenericArray<string> ();
    private Json.Object current () { return doc.slides.get_object_element ((uint) at); }
    private Json.Array items () { return current ().get_array_member ("Items"); }

    public SlidesWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Slides");
        set_default_size (1320, 820);
        Crimson.glass_window (this);
        Office.install_css ();
        var css = new Gtk.CssProvider ();
        css.load_from_string ("""
            .slides-thumbs row { padding: 6px 8px 6px 6px; }
            .slides-num { min-width: 16px; }
            .slides-tray { padding: 6px 6px 8px; }
            .slides-notes { border-top: 1px solid @rule; padding: 8px 14px 10px; background-color: alpha(@fg, 0.02); }
            .slides-notes textview, .slides-notes textview text { background: transparent; color: @fg; }
            .slides-notes scrolledwindow { border: 1px solid @rule; border-radius: 7px; padding: 4px 6px; }
            .slides-colour arrow { -gtk-icon-size: 0; min-width: 0; margin: 0; }
            .slides-row-label { min-width: 82px; }
        """);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 3);
        var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);

        // Open presentations, shown only once there are two or more; the header names the one in front.
        tab_bar.add_css_class ("office-tabs"); Crimson.on_glass (tab_bar);
        var tab_scroll = new Gtk.ScrolledWindow ();
        tab_scroll.hscrollbar_policy = Gtk.PolicyType.AUTOMATIC; tab_scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
        tab_scroll.propagate_natural_height = true; tab_scroll.hexpand = true; tab_scroll.child = tab_strip; tab_bar.append (tab_scroll);
        root.append (tab_bar);

        // Everything done with the whole presentation lives in ⋯, as in Writer.
        var menu = new GLib.Menu ();
        var section = new GLib.Menu ();
        register_menu (section, "New presentation", "new", "document-new-symbolic", () => new_deck ());
        register_menu (section, "Open…", "open", "document-open-symbolic", () => choose_open.begin ());
        register_menu (section, "Save", "save", "document-save-symbolic", () => save.begin (false));
        register_menu (section, "Save as…", "save-as", "document-save-as-symbolic", () => save.begin (true));
        register_menu (section, "Save as PowerPoint (.pptx)…", "save-pptx", "document-save-as-symbolic", () => save.begin (true, true));
        menu.append_section (null, section); section = new GLib.Menu ();
        register_menu (section, "Export as OpenDocument (.odp)…", "odp", "document-send-symbolic", () => export_odp.begin ());
        register_menu (section, "Export as PDF…", "pdf", "document-send-symbolic", () => export_pdf.begin ());
        register_menu (section, "Export slides as images…", "images", "image-x-generic-symbolic", () => export_images.begin ());
        menu.append_section (null, section); section = new GLib.Menu ();
        var edit = new GLib.Menu (); var slide = new GLib.Menu (); var insert = new GLib.Menu ();
        var sub = new GLib.Menu ();
        register_menu (sub, "Undo", "undo", "edit-undo-symbolic", () => restore (undo, redo));
        register_menu (sub, "Redo", "redo", "edit-redo-symbolic", () => restore (redo, undo)); edit.append_section (null, sub);
        sub = new GLib.Menu ();
        register_menu (sub, "Cut", "cut", "edit-cut-symbolic", () => { if (selected != null) { copy_object (); remove_object (); } });
        register_menu (sub, "Copy", "copy", "edit-copy-symbolic", () => copy_object ());
        register_menu (sub, "Paste", "paste", "edit-paste-symbolic", () => paste_object ());
        register_menu (sub, "Duplicate", "duplicate-object", "edit-copy-symbolic", () => duplicate_object ());
        register_menu (sub, "Delete", "delete-object", "user-trash-symbolic", () => remove_object ()); edit.append_section (null, sub);
        sub = new GLib.Menu ();
        register_menu (sub, "New slide", "new-slide", "list-add-symbolic", () => add_slide ());
        register_menu (sub, "Duplicate slide", "duplicate-slide", "edit-copy-symbolic", () => duplicate_slide ());
        register_menu (sub, "Delete slide", "delete-slide", "user-trash-symbolic", () => remove_slide ()); slide.append_section (null, sub);
        sub = new GLib.Menu ();
        register_menu (sub, "Move up", "slide-up", "go-up-symbolic", () => move_slide (-1));
        register_menu (sub, "Move down", "slide-down", "go-down-symbolic", () => move_slide (1)); slide.append_section (null, sub);
        register_menu (insert, "Text box", "insert-text", "insert-text-symbolic", () => add_object ("text"));
        register_menu (insert, "Picture…", "insert-picture", "insert-image-symbolic", () => insert_image.begin ());
        register_menu (insert, "Shape", "insert-shape", "insert-object-symbolic", () => add_object ("shape"));
        section.append_submenu ("Edit", edit); section.append_submenu ("Slide", slide); section.append_submenu ("Insert", insert);
        menu.append_section (null, section); section = new GLib.Menu ();
        register_menu (section, "Present from the beginning (F5)", "present", "media-playback-start-symbolic", () => present_deck (0));
        register_menu (section, "Present from this slide (Shift+F5)", "present-current", "media-playback-start-symbolic", () => present_deck (at));
        var notes_action = new GLib.SimpleAction.stateful ("speaker-notes", null, new Variant.boolean (true));
        notes_action.activate.connect (() => { note_box.visible = !note_box.visible; notes_action.set_state (new Variant.boolean (note_box.visible)); });
        add_action (notes_action); section.append ("Speaker notes", "win.speaker-notes");
        menu.append_section (null, section); section = new GLib.Menu ();
        register_menu (section, "Close presentation", "close", "window-close-symbolic", () => close_tab.begin (active_tab));
        menu.append_section (null, section);

        var save_as = Crimson.pill ("Save as…");
        save_as.tooltip_text = "Save with a name (Ctrl+Shift+S)";
        save_as.clicked.connect (() => save.begin (true));
        var present = Crimson.pill ("Present", true);
        present.tooltip_text = "Present from the beginning (F5)";
        present.clicked.connect (() => present_deck (0));
        root.append (Office.header (name_label, state_label, new Gtk.Widget[] { save_as, present }, menu, "Open, export, edit, slide show, close"));

        // The work, on the sheet set into the window's glass.
        var work = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        root.append (Crimson.deck_sheet (work, "under-bar over-foot"));

        // One row of tools: history, slides, text, insert; the slide's own look sits at the end.
        var t = Office.tools_row ();
        t.append (tool ("edit-undo-symbolic", "Undo (Ctrl+Z)", () => restore (undo, redo)));
        t.append (tool ("edit-redo-symbolic", "Redo (Ctrl+Y)", () => restore (redo, undo)));
        t.append (Office.sep ());
        Gtk.Box layout_list;
        var add_btn = menu_tool ("New slide", "New slide, with a layout (Ctrl+M)", out layout_list);
        string[] layout_names = {"Title slide", "Title and content", "Section header", "Two content", "Blank"};
        for (uint i = 0; i < layout_names.length; i++) {
            uint li = i;
            layout_list.append (menu_item (layout_names[i], () => { layouts.selected = li; add_slide (); }, add_btn.popover));
        }
        layouts.selected = 1;
        t.append (add_btn);
        t.append (Office.sep ());
        Pango.FontFamily[] families;
        get_pango_context ().list_families (out families);
        font_names = {}; foreach (var f in families) font_names += f.get_name ();
        if (font_names.length == 0) font_names = {"DejaVu Sans"};
        font.model = new Gtk.StringList (font_names); font.width_request = 150; font.tooltip_text = "Font"; t.append (font);
        for (uint i = 0; i < font_names.length; i++) if (font_names[i] == "DejaVu Sans") font.selected = i;
        size.selected = 7; size.width_request = 72;
        size.tooltip_text = "Size, in points"; t.append (size);
        t.append (Office.sep ());
        Office.toggle_face (bold, "<b>B</b>", null, "Bold");
        Office.toggle_face (italic, "<i>I</i>", null, "Italic");
        Office.toggle_face (underline, "<u>U</u>", null, "Underline");
        Office.toggle_face (align_left, null, "format-justify-left-symbolic", "Align left");
        Office.toggle_face (align_center, null, "format-justify-center-symbolic", "Centre");
        Office.toggle_face (align_right, null, "format-justify-right-symbolic", "Align right");
        Office.toggle_face (bullets, null, "view-list-bullet-symbolic", "Bulleted list");
        t.append (bold); t.append (italic); t.append (underline);
        ink.configure ("A", null, "Text colour", null, this); t.append (ink);
        t.append (Office.sep ());
        t.append (align_left); t.append (align_center); t.append (align_right); t.append (bullets);
        t.append (Office.sep ());
        Gtk.Box ins;
        var im = menu_tool ("Insert", "Insert a text box, picture or shape", out ins);
        ins.append (menu_item ("Text box", () => add_object ("text"), im.popover));
        ins.append (menu_item ("Picture…", () => insert_image.begin (), im.popover));
        ins.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        string[] shape_names = {"Line", "Oval", "Rectangle", "Triangle", "Diamond"};
        for (uint i = 0; i < shape_names.length; i++) {
            uint si = i;
            ins.append (menu_item (shape_names[i], () => { shapes.selected = si; add_object ("shape"); }, im.popover));
        }
        shapes.selected = 1;
        t.append (im);
        t.append (Office.gap ());
        Gtk.Box look;
        var sm = menu_tool ("Slide", "This slide: theme, background, transition, order", out look);
        themes.tooltip_text = "Theme of the whole presentation";
        look.append (labelled ("Theme", themes));
        background.configure (null, "preferences-desktop-wallpaper-symbolic", "Slide background", null, this);
        look.append (labelled ("Background", background));
        transition.tooltip_text = "Transition to this slide";
        look.append (labelled ("Transition", transition));
        look.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        look.append (menu_item ("Duplicate slide", () => duplicate_slide (), sm.popover));
        look.append (menu_item ("Move up", () => move_slide (-1), sm.popover));
        look.append (menu_item ("Move down", () => move_slide (1), sm.popover));
        look.append (menu_item ("Delete slide", () => remove_slide (), sm.popover));
        t.append (sm);
        work.append (t);

        // The selected object's own tools, while one is picked.
        var strip = Office.strip ("SHAPE");
        object_kicker = (Gtk.Label) strip.get_first_child ();
        strip.append (Office.dim ("Fill"));
        fill.configure (null, "color-select-symbolic", "Fill colour", "No colour", this); strip.append (fill);
        strip.append (Office.dim ("Outline"));
        stroke.configure (null, "draw-freehand-symbolic", "Outline colour", "No outline", this); strip.append (stroke);
        stroke_width.tooltip_text = "Outline width"; strip.append (stroke_width);
        strip.append (Office.sep ());
        valign_label = Office.dim ("Text");
        strip.append (valign_label);
        vertical_align_box.tooltip_text = "Where the text sits in its box"; strip.append (vertical_align_box);
        valign_sep = Office.sep (); strip.append (valign_sep);
        strip.append (tool ("go-top-symbolic", "Bring to front", () => reorder_object (true)));
        strip.append (tool ("go-up-symbolic", "Bring forward", () => step_object (1)));
        strip.append (tool ("go-down-symbolic", "Send backward", () => step_object (-1)));
        strip.append (tool ("go-bottom-symbolic", "Send to back", () => reorder_object (false)));
        strip.append (Office.sep ());
        strip.append (Office.dim ("Rotation"));
        rotation.tooltip_text = "Rotation, in degrees"; strip.append (rotation);
        strip.append (Office.gap ());
        strip.append (Office.dim ("Double-click to edit text; drag to move"));
        strip.append (tool ("user-trash-symbolic", "Delete (Del)", () => remove_object ()));
        object_strip.child = strip;
        object_strip.transition_type = Gtk.RevealerTransitionType.SLIDE_DOWN;
        work.append (object_strip);

        // The slides beside the stage, as Writer's outline sits beside its pages.
        var body = new Gtk.Paned (Gtk.Orientation.HORIZONTAL); body.vexpand = true;
        var side = new Gtk.Box (Gtk.Orientation.VERTICAL, 4); side.add_css_class ("office-side"); side.width_request = 210;
        var sk = Office.kicker ("SLIDES");
        sk.margin_start = 16; sk.margin_top = 14; sk.margin_bottom = 4;
        side.append (sk);
        thumbnails.add_css_class ("office-side"); thumbnails.add_css_class ("navigation-sidebar"); thumbnails.add_css_class ("slides-thumbs");
        var scroll = new Gtk.ScrolledWindow (); scroll.vexpand = true; scroll.hscrollbar_policy = Gtk.PolicyType.NEVER; scroll.child = thumbnails;
        side.append (scroll);
        var tray_actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        tray_actions.add_css_class ("slides-tray");
        var tray_add = tool ("list-add-symbolic", "Add slide (Ctrl+M)", () => add_slide ());
        tray_remove = tool ("list-remove-symbolic", "Remove selected slide", () => remove_slide ());
        tray_actions.append (tray_add);
        tray_actions.append (tray_remove);
        tray_actions.append (Office.gap ());
        tray_actions.append (tool ("go-up-symbolic", "Move slide up", () => move_slide (-1)));
        tray_actions.append (tool ("go-down-symbolic", "Move slide down", () => move_slide (1)));
        side.append (tray_actions);
        body.start_child = side; body.resize_start_child = false; body.shrink_start_child = false;
        var editor = new Gtk.Box (Gtk.Orientation.VERTICAL, 0); editor.hexpand = true;
        canvas.accessible_role = Gtk.AccessibleRole.GROUP;
        canvas.hexpand = true; canvas.vexpand = true; canvas.focusable = true;
        canvas.set_draw_func ((a, c, w, h) => {
            scale = double.max (0.001, double.min ((w - 64.0) / doc.width, (h - 64.0) / doc.height)) * double.min (1, zoom / 100.0);
            left = (w - doc.width * scale) / 2; top = (h - doc.height * scale) / 2;
            // Writer's desk: the slide sits on it like a page, with the same soft shadow.
            c.set_source_rgb (0.165, 0.165, 0.18); c.paint ();
            c.set_source_rgba (0, 0, 0, 0.35); c.rectangle (left + 2, top + 3, doc.width * scale, doc.height * scale); c.fill ();
            c.translate (left, top); c.scale (scale, scale); render.draw (c, doc, current (), true, selected);
            // Smart guides are editor overlays, not document content.
            if (guide_x >= 0 || guide_y >= 0) {
                Crimson.Mode mode; string accent; Crimson.Theme.from_settings (out mode, out accent);
                Gdk.RGBA rgba = Gdk.RGBA (); rgba.parse (accent);
                c.set_source_rgba (rgba.red, rgba.green, rgba.blue, 0.65);
                c.set_line_width (1.0 / scale); c.set_dash ({4.0 / scale, 3.0 / scale}, 0);
                if (guide_x >= 0) { c.move_to (guide_x, 0); c.line_to (guide_x, doc.height); }
                if (guide_y >= 0) { c.move_to (0, guide_y); c.line_to (doc.width, guide_y); }
                c.stroke (); c.set_dash ({}, 0);
            }
        });
        stage.child = canvas;
        stage_scroll.child = stage; stage_scroll.vexpand = true; stage_scroll.hexpand = true;
        stage_scroll.hscrollbar_policy = Gtk.PolicyType.AUTOMATIC; stage_scroll.vscrollbar_policy = Gtk.PolicyType.AUTOMATIC;
        editor.append (stage_scroll);
        stage_scroll.get_hadjustment ().changed.connect (resize_stage);
        stage_scroll.get_vadjustment ().changed.connect (resize_stage);
        note_box.add_css_class ("slides-notes");
        note_box.append (Office.kicker ("SPEAKER NOTES"));
        notes.wrap_mode = Gtk.WrapMode.WORD_CHAR;
        var note_scroll = new Gtk.ScrolledWindow (); note_scroll.min_content_height = 64; note_scroll.child = notes;
        note_box.append (note_scroll); editor.append (note_box);
        body.end_child = editor; body.position = 210;
        work.append (body);
        // Inline editing is attached to the stage, rather than a permanent inspector.
        notes.update_property (Gtk.AccessibleProperty.LABEL, "Speaker notes", -1);
        words.update_property (Gtk.AccessibleProperty.LABEL, "Slide text", -1);
        words.wrap_mode = Gtk.WrapMode.WORD_CHAR;
        var text_scroll = new Gtk.ScrolledWindow (); text_scroll.min_content_height = 100; text_scroll.min_content_width = 300; text_scroll.child = words;
        text_editor.child = text_scroll; text_editor.set_parent (canvas);

        // The status line.
        var footer = Office.status_row ();
        status.xalign = 0; status.add_css_class ("caption"); status.add_css_class ("dim-label"); footer.append (status);
        footer.append (Office.gap ());
        Office.zoom_controls (footer, zoom_label, (d) => set_zoom (zoom + d * 10));
        root.append (footer); child = root;
        thumbnails.row_selected.connect ((row) => { if (!syncing && row != null) { at = row.get_index (); selected = null; refresh (false); } });
        notes.buffer.changed.connect (() => { if (!syncing) { remember (); current ().set_string_member ("Notes", notes.buffer.text); changed (); } });
        words.buffer.changed.connect (() => { if (!syncing && selected != null) { remember (); selected.set_string_member ("Text", words.buffer.text); describe_slide (); changed (); } });
        bullets.toggled.connect (() => set_flag ("Bullets", bullets.active));
        stroke.picked.connect ((value) => set_word ("Stroke", value));
        stroke_width.value_changed.connect (() => set_number ("StrokeW", stroke_width.value));
        vertical_align_box.notify["selected"].connect (() => { string[] values = {"top", "middle", "bottom"}; if (vertical_align_box.selected < values.length) set_word ("VAlign", values[vertical_align_box.selected]); });
        themes.notify["selected"].connect (() => { if (!syncing) apply_theme (); });
        font.notify["selected"].connect (() => { if (font.selected < font_names.length) set_word ("Font", font_names[font.selected]); });
        ink.picked.connect ((value) => set_word ("Color", value)); fill.picked.connect ((value) => set_word ("Fill", value));
        background.picked.connect ((value) => { if (!syncing) { remember (); current ().set_string_member ("Background", value); changed (); } });
        size.notify["selected"].connect (() => { if (size.selected < font_sizes.length) set_number ("Size", font_sizes[size.selected]); });
        rotation.value_changed.connect (() => set_number ("Rot", rotation.value));
        bold.toggled.connect (() => set_flag ("Bold", bold.active)); italic.toggled.connect (() => set_flag ("Italic", italic.active));
        underline.toggled.connect (() => set_flag ("Underline", underline.active));
        align_left.clicked.connect (() => choose_alignment ("left")); align_center.clicked.connect (() => choose_alignment ("center")); align_right.clicked.connect (() => choose_alignment ("right"));
        transition.notify["selected"].connect (() => { string[] values = {"None", "Fade", "Push"}; if (!syncing && transition.selected < values.length) { remember (); current ().set_string_member ("Transition", values[transition.selected]); changed (); } });
        var click = new Gtk.GestureClick (); click.button = Gdk.BUTTON_PRIMARY;
        click.pressed.connect ((n, x, y) => { select_at (x, y); if (n == 2 && selected != null) edit_text (x, y); else canvas.grab_focus (); });
        canvas.add_controller (click);
        var secondary = new Gtk.GestureClick (); secondary.button = Gdk.BUTTON_SECONDARY;
        secondary.pressed.connect ((n, x, y) => canvas_menu (x, y)); canvas.add_controller (secondary);
        var drag = new Gtk.GestureDrag (); drag.button = Gdk.BUTTON_PRIMARY;
        drag.drag_begin.connect ((x, y) => { select_at (x, y); dragging = false; if (selected != null) { ox = SlidesDocument.number (selected, "X"); oy = SlidesDocument.number (selected, "Y"); } });
        drag.drag_update.connect ((dx, dy) => {
            if (selected == null || (!dragging && Math.fabs (dx) < 4 && Math.fabs (dy) < 4)) return;
            if (!dragging) { remember (); dragging = true; }
            guide_x = -1; guide_y = -1;
            selected.set_double_member ("X", snap_axis (ox + dx / scale, SlidesDocument.number (selected, "W", 400), doc.width, true));
            selected.set_double_member ("Y", snap_axis (oy + dy / scale, SlidesDocument.number (selected, "H", 100), doc.height, false));
            canvas.queue_draw ();
        });
        drag.drag_end.connect (() => { if (dragging) changed (); dragging = false; guide_x = -1; guide_y = -1; canvas.queue_draw (); }); 
        drag.cancel.connect (() => { if (dragging) changed (); dragging = false; guide_x = -1; guide_y = -1; canvas.queue_draw (); });
        canvas.add_controller (drag);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, code, mod) => {
            if (k == Gdk.Key.F6 && !text_editor.visible) return canvas.grab_focus ();
            if (canvas.has_focus && (mod & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.ALT_MASK)) == 0) {
                if (k == Gdk.Key.Right || k == Gdk.Key.Left) {
                    cycle_object (k == Gdk.Key.Right ? 1 : -1);
                    return true;
                }
                if (k == Gdk.Key.Return || k == Gdk.Key.KP_Enter || k == Gdk.Key.F2) {
                    if (selected == null) cycle_object (1);
                    edit_text (canvas.get_width () / 2, canvas.get_height () / 2);
                    return true;
                }
            }
            if (k == Gdk.Key.Delete && canvas.has_focus) { remove_object (); return true; }
            if ((mod & Gdk.ModifierType.CONTROL_MASK) != 0) {
                if (Gdk.keyval_to_lower (k) == Gdk.Key.s) { save.begin ((mod & Gdk.ModifierType.SHIFT_MASK) != 0); return true; }
                if (k == Gdk.Key.o) { choose_open.begin (); return true; }
                if (k == Gdk.Key.n) { new_deck (); return true; }
                if (k == Gdk.Key.m) { add_slide (); return true; }
                if (canvas.has_focus && k == Gdk.Key.y) { restore (redo, undo); return true; }
                if (canvas.has_focus && k == Gdk.Key.c) { copy_object (); return true; }
                if (canvas.has_focus && k == Gdk.Key.x) { copy_object (); remove_object (); return true; }
                if (canvas.has_focus && k == Gdk.Key.v) { paste_object (); return true; }
                if (canvas.has_focus && k == Gdk.Key.d) { duplicate_object (); return true; }
                if (k == Gdk.Key.z && canvas.has_focus) { restore (undo, redo); return true; }
            }
            if (k == Gdk.Key.F5) { present_deck ((mod & Gdk.ModifierType.SHIFT_MASK) != 0 ? at : 0); return true; }
            return false;
        });
        ((Gtk.Widget) this).add_controller (keys);
        close_request.connect (() => { if (closing) return false; if (!tab_busy) confirm_close.begin (); return true; });
        if (sample) {
            var first = items ().get_object_element (0); first.set_string_member ("Text", "A more refined Linux experience");
            items ().get_object_element (2).set_string_member ("Text", "A modern, open platform for creative work.");
            doc.slides.add_object_element (doc.make_slide ("Two content"));
            current ().set_string_member ("Notes", "Introduce the design principles.");
        }
        documents.add (new SlidesTab (doc)); rebuild_tabs (); refresh (true);
    }
    private static void set_colour (SlidesColour b, string value) { b.set_colour (value); }
    private void choose_alignment (string value) { set_word ("Align", value); sync_object (); }
    private Gtk.Button tool (string icon, string tip, owned SlidesAction action) {
        var b = new Gtk.Button.from_icon_name (icon); b.add_css_class ("flat"); b.add_css_class ("tool"); b.tooltip_text = tip;
        b.update_property (Gtk.AccessibleProperty.LABEL, tip, -1); b.clicked.connect (() => action ()); return b;
    }
    private void separator (Gtk.Box box) { box.append (new Gtk.Separator (Gtk.Orientation.VERTICAL)); }
    private void register_menu (GLib.Menu menu, string label, string name, string icon, owned SlidesAction action) {
        var a = new GLib.SimpleAction (name, null);
        a.activate.connect (() => action ()); add_action (a);
        var item = new GLib.MenuItem (label, "win." + name);
        item.set_icon (new ThemedIcon (icon)); menu.append_item (item);
    }
    private void context_item (GLib.Menu menu, string label, string action, string icon) {
        var item = new GLib.MenuItem (label, "win." + action);
        item.set_icon (new ThemedIcon (icon)); menu.append_item (item);
    }
    private void canvas_menu (double x, double y) {
        select_at (x, y);
        var menu = new GLib.Menu (); var section = new GLib.Menu ();
        bool has_item = selected != null;
        if (has_item) {
            if (SlidesDocument.word (selected, "Type") != "image") {
                // A single reusable window action; the current selection determines its target.
                if (lookup_action ("edit-text") == null) {
                    var edit = new GLib.SimpleAction ("edit-text", null);
                    edit.activate.connect (() => { if (selected != null) edit_text (left + SlidesDocument.number (selected, "X") * scale, top + SlidesDocument.number (selected, "Y") * scale); });
                    add_action (edit);
                }
                context_item (section, "Edit text", "edit-text", "insert-text-symbolic");
            }
            context_item (section, "Cut", "cut", "edit-cut-symbolic");
            context_item (section, "Copy", "copy", "edit-copy-symbolic");
        }
        context_item (section, "Paste", "paste", "edit-paste-symbolic");
        if (has_item) {
            context_item (section, "Duplicate", "duplicate-object", "edit-copy-symbolic");
            menu.append_section (null, section); section = new GLib.Menu ();
            if (lookup_action ("object-front") == null) {
                var front = new GLib.SimpleAction ("object-front", null); front.activate.connect (() => reorder_object (true)); add_action (front);
                var back = new GLib.SimpleAction ("object-back", null); back.activate.connect (() => reorder_object (false)); add_action (back);
            }
            context_item (section, "Bring to front", "object-front", "go-top-symbolic");
            context_item (section, "Send to back", "object-back", "go-bottom-symbolic");
            menu.append_section (null, section); section = new GLib.Menu ();
            context_item (section, "Delete", "delete-object", "user-trash-symbolic");
        } else {
            menu.append_section (null, section); section = new GLib.Menu ();
            context_item (section, "Text box", "insert-text", "insert-text-symbolic");
            context_item (section, "Picture…", "insert-picture", "insert-image-symbolic");
            context_item (section, "Shape", "insert-shape", "insert-object-symbolic");
        }
        menu.append_section (null, section);
        var pop = new Gtk.PopoverMenu.from_model (menu); pop.set_parent (canvas); pop.has_arrow = false;
        Gdk.Rectangle rect = {(int) x, (int) y, 1, 1}; pop.pointing_to = rect;
        pop.closed.connect (() => { Idle.add (() => { pop.unparent (); return GLib.Source.REMOVE; }); });
        pop.popup ();
    }
    private void edit_text (double x, double y) {
        if (selected == null || SlidesDocument.word (selected, "Type") == "image") return;
        Gdk.Rectangle r = {(int) x, (int) y, 1, 1}; text_editor.set_pointing_to (r); text_editor.popup (); words.grab_focus ();
    }
    private void resize_stage () {
        int w = (int) stage_scroll.get_hadjustment ().get_page_size ();
        int h = (int) stage_scroll.get_vadjustment ().get_page_size ();
        int nw = zoom > 100 ? int.max (1, w * zoom / 100) : 1;
        int nh = zoom > 100 ? int.max (1, h * zoom / 100) : 1;
        if (stage.width_request != nw || stage.height_request != nh) stage.set_size_request (nw, nh);
        canvas.queue_draw ();
    }
    private void set_zoom (int value) { zoom = int.max (50, int.min (300, value)); zoom_label.label = "%d%%".printf (zoom); resize_stage (); }
    private Gtk.MenuButton menu_tool (string label, string tip, out Gtk.Box inside) {
        var m = new Gtk.MenuButton ();
        var face = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        face.append (new Gtk.Label (label));
        face.append (new Gtk.Image.from_icon_name ("pan-down-symbolic"));
        m.child = face;
        m.add_css_class ("flat"); m.add_css_class ("tool"); m.tooltip_text = tip;
        m.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
        var pop = new Gtk.Popover ();
        inside = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        inside.margin_start = 6; inside.margin_end = 6; inside.margin_top = 6; inside.margin_bottom = 6;
        pop.child = inside; m.popover = pop;
        return m;
    }
    private Gtk.Button menu_item (string label, owned SlidesAction action, Gtk.Popover? pop) {
        var b = new Gtk.Button.with_label (label); b.add_css_class ("flat");
        ((Gtk.Label) b.child).xalign = 0;
        b.clicked.connect (() => { if (pop != null) pop.popdown (); action (); });
        return b;
    }
    private static Gtk.Widget labelled (string label, Gtk.Widget control) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        row.margin_start = 6; row.margin_end = 2; row.margin_top = 2; row.margin_bottom = 2;
        var l = Office.dim (label); l.add_css_class ("slides-row-label"); row.append (l);
        control.hexpand = true; row.append (control);
        return row;
    }
    private void remember () { undo.add (doc.serialize ()); if (undo.length > 40) undo.remove_index (0); redo.remove_range (0, redo.length); }
    private void restore (GenericArray<string> from, GenericArray<string> to) {
        if (from.length == 0) return;
        try { var d = SlidesDocument.parse (from[from.length - 1]); to.add (doc.serialize ()); from.remove_index (from.length - 1); doc = d; at = int.min (at, (int) doc.slides.get_length () - 1); selected = null; render.clear (); dirty = true; refresh (true); }
        catch (Error e) { Crimson.tell.begin (this, "Couldn't restore the edit", e.message); }
    }
    private void changed () { dirty = true; canvas.queue_draw (); for (var w = thumbnails.get_first_child (); w != null; w = w.get_next_sibling ()) w.queue_draw (); update_status (); }
    private void update_status () {
        sync_menu_actions ();
        if (tray_remove != null) tray_remove.sensitive = doc.slides.get_length () > 1;
        string file = path == null ? "Untitled" : Path.get_basename (path);
        string name = file;
        int dot = name.last_index_of_char ('.');
        if (path != null && dot > 0) name = name.substring (0, dot);
        name_label.label = name;
        uint count = doc.slides.get_length ();
        string[] bits = {};
        if (is_odp (path)) bits += "ODP import · Save creates a native copy";
        else if (imported) bits += "PowerPoint import · Save creates a copy";
        bits += dirty ? "Edited" : (path == null ? "Not saved yet" : "Saved");
        bits += count == 1 ? "1 slide" : "%u slides".printf (count);
        if (path != null) bits += Path.get_dirname (path).replace (Environment.get_home_dir (), "~");
        state_label.label = string.joinv (" · ", bits);
        if (documents.length > 0 && documents[active_tab].label != null) documents[active_tab].label.label = (dirty ? "• " : "") + file;
        status.label = "Slide %d of %u · %s theme".printf (at + 1, doc.slides.get_length (), SlidesDocument.word (doc.root, "Theme", "Crimson Banner"));
        title = (dirty ? "● " : "") + name + " — Slides";
    }
    private void refresh (bool rebuild) {
        syncing = true;
        if (rebuild) {
            var child = thumbnails.get_first_child (); while (child != null) { var next = child.get_next_sibling (); thumbnails.remove (child); child = next; }
            for (uint i = 0; i < doc.slides.get_length (); i++) {
                uint index = i;
                var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
                var number = new Gtk.Label ("%u".printf (i + 1)); number.valign = Gtk.Align.START; number.xalign = 1;
                number.add_css_class ("caption"); number.add_css_class ("dim-label"); number.add_css_class ("slides-num");
                box.append (number);
                var a = new Gtk.DrawingArea (); a.content_width = 150; a.content_height = 85;
                a.set_draw_func ((area, c, w, h) => {
                    if (index >= doc.slides.get_length ()) return;
                    double z = double.min ((double) w / doc.width, (double) h / doc.height);
                    c.save (); c.scale (z, z); render.draw (c, doc, doc.slides.get_object_element (index)); c.restore ();
                    // a hairline edge, so a white slide still reads as a sheet on a light panel
                    c.set_source_rgba (0, 0, 0, 0.22); c.set_line_width (1);
                    c.rectangle (0.5, 0.5, doc.width * z - 1, doc.height * z - 1); c.stroke ();
                });
                box.append (a); thumbnails.append (box);
            }
        }
        thumbnails.select_row (thumbnails.get_row_at_index (at));
        notes.buffer.text = SlidesDocument.word (current (), "Notes");
        set_colour (background, SlidesDocument.word (current (), "Background", "#FFFFFF"));
        string trans = SlidesDocument.word (current (), "Transition");
        transition.selected = trans == "Fade" ? 1 : trans == "Push" ? 2 : 0;
        string[] names = {"Crimson Banner", "Dark", "Ocean", "Forest", "Sunset", "Midnight", "Paper"};
        for (uint i = 0; i < names.length; i++) if (names[i] == SlidesDocument.word (doc.root, "Theme")) themes.selected = i;
        syncing = false; sync_object (); canvas.queue_draw (); update_status ();
    }
    private void sync_menu_actions () {
        foreach (string name in new string[] {"cut", "copy", "duplicate-object", "delete-object", "object-front", "object-back", "edit-text"}) {
            var a = lookup_action (name) as GLib.SimpleAction; if (a != null) a.set_enabled (selected != null);
        }
        var paste = lookup_action ("paste") as GLib.SimpleAction; if (paste != null) paste.set_enabled (clipboard_item != null);
        var remove = lookup_action ("delete-slide") as GLib.SimpleAction; if (remove != null) remove.set_enabled (doc.slides.get_length () > 1);
    }
    private int object_index () {
        for (uint i = 0; i < items ().get_length (); i++)
            if (items ().get_object_element (i) == selected) return (int) i;
        return -1;
    }

    private void cycle_object (int delta) {
        int count = (int) items ().get_length ();
        if (count == 0) return;
        int index = object_index ();
        if (index < 0 && delta < 0) index = 0;
        selected = items ().get_object_element ((uint) ((index + delta + count) % count));
        sync_object ();
        canvas.queue_draw ();
    }

    private void describe_slide () {
        string label = "Slide %d".printf (at + 1);
        string description = "Use Left or Right to select an object and Enter to edit text.";
        if (selected != null) {
            label += ", object %d of %u".printf (object_index () + 1, items ().get_length ());
            string content = SlidesDocument.word (selected, "Text");
            if (content == "") content = SlidesDocument.word (selected, "Placeholder");
            description = (SlidesDocument.word (selected, "Type", "text") + " " + content).strip ();
        }
        canvas.update_property (Gtk.AccessibleProperty.LABEL, label,
                                Gtk.AccessibleProperty.DESCRIPTION, description, -1);
    }

    private void sync_object () {
        describe_slide ();
        sync_menu_actions ();
        syncing = true;
        foreach (var w in new Gtk.Widget[] {font, size, bold, italic, underline, bullets, align_left, align_center, align_right, vertical_align_box, ink, fill, stroke, stroke_width, rotation}) w.sensitive = selected != null;
        object_strip.reveal_child = selected != null;
        if (selected != null) {
            string kind = SlidesDocument.word (selected, "Type", "text");
            object_kicker.label = kind == "image" ? "PICTURE" : kind == "shape" ? "SHAPE" : "TEXT BOX";
            valign_label.visible = kind == "text"; vertical_align_box.visible = kind == "text"; valign_sep.visible = kind == "text";
        }
        if (selected != null) {
            words.buffer.text = SlidesDocument.word (selected, "Text");
            string family = SlidesDocument.word (selected, "Font", "DejaVu Sans"); for (uint i = 0; i < font_names.length; i++) if (font_names[i] == family) font.selected = i;
            double fs = SlidesDocument.number (selected, "Size", 32); uint best = 0; for (uint i = 1; i < font_sizes.length; i++) if (Math.fabs (font_sizes[i] - fs) < Math.fabs (font_sizes[best] - fs)) best = i; size.selected = best;
            rotation.value = SlidesDocument.number (selected, "Rot");
            bold.active = SlidesDocument.flag (selected, "Bold"); italic.active = SlidesDocument.flag (selected, "Italic"); underline.active = SlidesDocument.flag (selected, "Underline");
            string a = SlidesDocument.word (selected, "Align"); align_left.active = a == "left" || a == ""; align_center.active = a == "center"; align_right.active = a == "right";
            set_colour (ink, SlidesDocument.word (selected, "Color", "#1A1A1A")); set_colour (fill, SlidesDocument.word (selected, "Fill"));
            set_colour (stroke, SlidesDocument.word (selected, "Stroke")); stroke_width.value = SlidesDocument.number (selected, "StrokeW", 2);
            bullets.active = SlidesDocument.flag (selected, "Bullets");
            string v = SlidesDocument.word (selected, "VAlign"); vertical_align_box.selected = v == "middle" ? 1 : v == "bottom" ? 2 : 0;
        } else words.buffer.text = "";
        syncing = false;
    }
    // Match the original editor: compare all three edges/centres against the
    // slide and every other object, using an eight-screen-pixel tolerance.
    private double snap_axis (double pos, double extent, double total, bool horizontal) {
        double[] targets = {0, total / 2, total};
        string axis = horizontal ? "X" : "Y";
        string dimension = horizontal ? "W" : "H";
        foreach (var n in items ().get_elements ()) {
            var o = n.get_object (); if (o == selected) continue;
            double p = SlidesDocument.number (o, axis);
            double e = SlidesDocument.number (o, dimension, horizontal ? 400 : 100);
            targets += p; targets += p + e / 2; targets += p + e;
        }
        double tolerance = 8 / double.max (0.01, scale);
        double best = tolerance + 1;
        double delta = 0;
        double guide = -1;
        foreach (double feature in new double[] {pos, pos + extent / 2, pos + extent}) {
            foreach (double t in targets) {
                double d = t - feature;
                if (Math.fabs (d) <= tolerance && Math.fabs (d) < best) { best = Math.fabs (d); delta = d; guide = t; }
            }
        }
        if (horizontal) guide_x = guide; else guide_y = guide;
        return pos + delta;
    }
    private void select_at (double sx, double sy) {
        double x = (sx - left) / scale, y = (sy - top) / scale; selected = null;
        for (int i = (int) items ().get_length () - 1; i >= 0; i--) {
            var o = items ().get_object_element ((uint) i);
            double w = SlidesDocument.number (o, "W", 400), h = SlidesDocument.number (o, "H", 100);
            double dx = x - SlidesDocument.number (o, "X") - w / 2, dy = y - SlidesDocument.number (o, "Y") - h / 2;
            double r = -SlidesDocument.number (o, "Rot") * Math.PI / 180;
            double lx = dx * Math.cos (r) - dy * Math.sin (r), ly = dx * Math.sin (r) + dy * Math.cos (r);
            if (Math.fabs (lx) <= w / 2 && Math.fabs (ly) <= h / 2) { selected = o; break; }
        }
        sync_object (); canvas.queue_draw ();
    }
    private void set_word (string key, string v) { if (!syncing && selected != null) { remember (); selected.set_string_member (key, v); changed (); } }
    private void set_number (string key, double v) { if (!syncing && selected != null) { remember (); selected.set_double_member (key, v); changed (); } }
    private void set_flag (string key, bool v) { if (!syncing && selected != null) { remember (); selected.set_boolean_member (key, v); changed (); } }
    private void add_slide () {
        remember (); string[] names = {"Title slide", "Title and content", "Section header", "Two content", "Blank"};
        doc.slides.add_object_element (doc.make_slide (names[layouts.selected < names.length ? layouts.selected : 0]));
        at = (int) doc.slides.get_length () - 1; selected = null; dirty = true; refresh (true);
    }
    private void duplicate_slide () {
        remember (); // copy through JSON to avoid sharing mutable objects
        var gen = new Json.Generator (); var n = new Json.Node (Json.NodeType.OBJECT); n.set_object (current ()); gen.set_root (n);
        try { var p = new Json.Parser (); p.load_from_data (gen.to_data (null)); doc.slides.add_object_element (p.get_root ().get_object ()); at = (int) doc.slides.get_length () - 1; selected = null; dirty = true; refresh (true); } catch (Error e) {}
    }
    private void remove_slide () { if (doc.slides.get_length () <= 1) return; remember (); doc.slides.remove_element ((uint) at); at = int.min (at, (int) doc.slides.get_length () - 1); selected = null; dirty = true; refresh (true); }
    private void move_slide (int delta) {
        int target = at + delta; if (target < 0 || target >= doc.slides.get_length ()) return;
        remember (); var array = new Json.Array ();
        for (int i = 0; i < doc.slides.get_length (); i++) array.add_object_element (doc.slides.get_object_element ((uint) (i == at ? target : i == target ? at : i)));
        doc.root.set_array_member ("Slides", array); at = target; dirty = true; refresh (true);
    }
    private void add_object (string kind) {
        remember (); var o = doc.item (kind, doc.width * 0.25, doc.height * 0.25, doc.width * 0.40, doc.height * 0.20);
        if (kind == "shape") { string[] names = {"Line", "Oval", "Rectangle", "Triangle", "Diamond"}; o.set_string_member ("Shape", names[shapes.selected < names.length ? shapes.selected : 0]); o.set_string_member ("Fill", "#C8102E"); }
        else o.set_string_member ("Placeholder", "Click to add text");
        items ().add_object_element (o); selected = o; sync_object (); changed (); if (kind == "text") edit_text (canvas.get_width () / 2, canvas.get_height () / 2);
    }
    private void remove_object () {
        if (selected == null) return;
        for (uint i = 0; i < items ().get_length (); i++) if (items ().get_object_element (i) == selected) { remember (); items ().remove_element (i); break; }
        selected = null; sync_object (); changed ();
    }
    private void reorder_object (bool front) {
        if (selected == null) return; remember (); var a = new Json.Array ();
        if (!front) a.add_object_element (selected);
        foreach (var n in items ().get_elements ()) if (n.get_object () != selected) a.add_object_element (n.get_object ());
        if (front) a.add_object_element (selected); current ().set_array_member ("Items", a); changed ();
    }
    private void step_object (int delta) {
        if (selected == null) return;
        int index = -1;
        for (int i = 0; i < items ().get_length (); i++) if (items ().get_object_element ((uint) i) == selected) index = i;
        int target = index + delta; if (index < 0 || target < 0 || target >= items ().get_length ()) return;
        remember (); var a = new Json.Array ();
        for (int i = 0; i < items ().get_length (); i++) a.add_object_element (items ().get_object_element ((uint) (i == index ? target : i == target ? index : i)));
        current ().set_array_member ("Items", a); changed ();
    }
    private void copy_object () {
        if (selected == null) return;
        var n = new Json.Node (Json.NodeType.OBJECT); n.set_object (selected); var g = new Json.Generator (); g.set_root (n);
        clipboard_item = g.to_data (null); clipboard_id = SlidesDocument.word (selected, "ImageId");
        clipboard_image = SlidesDocument.word (doc.images, clipboard_id); sync_menu_actions ();
    }
    private void paste_object () {
        if (clipboard_item == null) return;
        try {
            var p = new Json.Parser (); p.load_from_data (clipboard_item); var o = p.get_root ().get_object ();
            remember ();
            if (clipboard_id != null && clipboard_image != null && clipboard_image != "") doc.images.set_string_member (clipboard_id, clipboard_image);
            o.set_double_member ("X", SlidesDocument.number (o, "X") + 20); o.set_double_member ("Y", SlidesDocument.number (o, "Y") + 20);
            items ().add_object_element (o); selected = o; sync_object (); changed ();
        } catch (Error e) { Crimson.tell.begin (this, "Couldn't paste object", e.message); }
    }
    private void duplicate_object () { if (selected != null) { copy_object (); paste_object (); } }
    private void apply_theme () {
        string[] names = {"Crimson Banner", "Dark", "Ocean", "Forest", "Sunset", "Midnight", "Paper"};
        string[] bgs = {"#FFFFFF", "#1E1E1E", "#E8F1FA", "#F2F7F0", "#FFF4E8", "#0B1D3A", "#F7F3EA"};
        string[] inks = {"#1A1A1A", "#F2F2F2", "#0B2545", "#1B3A2A", "#3A1F0B", "#FFFFFF", "#2B2B2B"};
        string[] accents = {"#C8102E", "#4FA3FF", "#1E6FD9", "#2F855A", "#DD6B20", "#FFC90E", "#6B46C1"};
        if (themes.selected >= names.length) return;
        uint next = themes.selected, old = 0;
        for (uint i = 0; i < names.length; i++) if (names[i] == SlidesDocument.word (doc.root, "Theme")) old = i;
        if (old == next) return;
        remember (); doc.root.set_string_member ("Theme", names[next]);
        foreach (var n in doc.slides.get_elements ()) {
            var s = n.get_object ();
            if (SlidesDocument.word (s, "Background") == bgs[old]) s.set_string_member ("Background", bgs[next]);
            foreach (var item in s.get_array_member ("Items").get_elements ()) {
                var o = item.get_object ();
                if (SlidesDocument.word (o, "Color") == inks[old]) o.set_string_member ("Color", inks[next]);
                if (SlidesDocument.word (o, "Fill") == accents[old]) o.set_string_member ("Fill", accents[next]);
            }
        }
        refresh (false); changed ();
    }
    private async void export_images () {
        try {
            var d = new Gtk.FileDialog (); d.title = "Export slides to…"; var dir = yield d.select_folder (this, null);
            if (dir.get_path () == null) return;
            int w = 1920, h = int.max (1, (int) (1920.0 * doc.height / doc.width));
            for (uint i = 0; i < doc.slides.get_length (); i++) {
                var surface = new Cairo.ImageSurface (Cairo.Format.ARGB32, w, h); var cr = new Cairo.Context (surface);
                cr.scale ((double) w / doc.width, (double) h / doc.height); render.draw (cr, doc, doc.slides.get_object_element (i));
                if (surface.write_to_png (Path.build_filename (dir.get_path (), "slide-%02u.png".printf (i + 1))) != Cairo.Status.SUCCESS)
                    throw new IOError.FAILED ("PNG export failed");
            }
        } catch (Error e) { if (!(e is Gtk.DialogError.DISMISSED)) Crimson.tell.begin (this, "Couldn't export images", e.message); }
    }
    private async void insert_image () {
        try {
            var dialog = new Gtk.FileDialog (); dialog.title = "Insert a picture"; var f = yield dialog.open (this, null);
            if (f.get_path () == null) return;
            var p = new Gdk.Pixbuf.from_file (f.get_path ());
            uint8[] bytes; p.save_to_buffer (out bytes, "png");
            remember (); string id = Uuid.string_random (); doc.images.set_string_member (id, Base64.encode (bytes));
            double w = double.min (doc.width * 0.6, p.width), h = w * p.height / p.width;
            var o = doc.item ("image", (doc.width - w) / 2, (doc.height - h) / 2, w, h);
            o.set_string_member ("ImageId", id); items ().add_object_element (o); selected = o; sync_object (); changed ();
        } catch (Error e) { if (!(e is Gtk.DialogError.DISMISSED)) Crimson.tell.begin (this, "Couldn't insert picture", e.message); }
    }
    private async bool confirm () {
        if (!dirty) return true;
        int answer = yield Crimson.ask (this, "Save changes?", "The presentation has unsaved edits.", {"Cancel", "Don't save", "Save"}, 0, 2);
        if (answer == 2) return yield save (false); return answer == 1;
    }
    private void stash_tab () {
        var t = documents[active_tab]; t.document = doc; t.path = path; t.dirty = dirty; t.imported = imported;
        t.slide = at; t.selected = selected; t.undo = undo; t.redo = redo; t.zoom = zoom;
    }
    private void load_tab (int index) {
        active_tab = index; var t = documents[index]; doc = t.document; path = t.path; dirty = t.dirty; imported = t.imported;
        at = t.slide; selected = t.selected; undo = t.undo; redo = t.redo;
        dragging = false; guide_x = -1; guide_y = -1; render.clear ();
        set_zoom (t.zoom); rebuild_tabs (); refresh (true);
    }
    private void switch_tab (int index) {
        if (index == active_tab) return;
        text_editor.popdown (); stash_tab (); load_tab (index);
    }
    private void rebuild_tabs () {
        while (tab_strip.get_first_child () != null) tab_strip.remove (tab_strip.get_first_child ());
        for (int i = 0; i < documents.length; i++) {
            int index = i; var t = documents[i];
            var tab = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2); tab.add_css_class ("deck-tab"); tab.add_css_class ("office-tab");
            if (i == active_tab) tab.add_css_class ("on");
            var select = new Gtk.Button (); select.add_css_class ("flat"); select.add_css_class ("tab-select");
            var face = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 5);
            var icon = new Gtk.Image.from_paintable (picture ("slides")); icon.pixel_size = 18; face.append (icon);
            var label = new Gtk.Label ((t.dirty ? "• " : "") + (t.path == null ? "Untitled" : Path.get_basename (t.path)));
            label.ellipsize = Pango.EllipsizeMode.END; label.max_width_chars = 24; label.add_css_class ("caption");
            t.label = label; face.append (label); select.child = face;
            select.clicked.connect (() => { if (!tab_busy) switch_tab (index); }); tab.append (select);
            var shut = tool ("window-close-symbolic", "Close presentation tab", () => { if (!tab_busy) close_tab.begin (index); });
            shut.add_css_class ("tab-close"); shut.valign = Gtk.Align.CENTER; tab.append (shut);
            tab_strip.append (tab);
        }
        tab_strip.append (tool ("list-add-symbolic", "New presentation tab (Ctrl+N)", () => new_deck ()));
        tab_bar.visible = documents.length > 1;
    }
    private async void close_tab (int index) {
        if (tab_busy) return; tab_busy = true;
        int previous = active_tab; switch_tab (index);
        if (!(yield confirm ())) { switch_tab (previous); tab_busy = false; return; }
        if (documents.length == 1) { closing = true; close (); return; }
        documents.remove_index (index);
        int next = previous == index ? int.min (index, (int) documents.length - 1) : previous > index ? previous - 1 : previous;
        load_tab (next); tab_busy = false;
    }
    private async void confirm_close () {
        if (tab_busy) return; tab_busy = true;
        int previous = active_tab;
        for (int i = 0; i < documents.length; i++) {
            switch_tab (i);
            if (!(yield confirm ())) { switch_tab (previous); tab_busy = false; return; }
        }
        closing = true; close ();
    }
    private void new_deck () {
        if (tab_busy) return;
        text_editor.popdown (); stash_tab ();
        documents.add (new SlidesTab (new SlidesDocument ())); load_tab ((int) documents.length - 1);
    }
    private static bool is_odp (string? name) {
        return name != null && name.down ().has_suffix (".odp");
    }
    private static bool is_pptx (string? name) {
        return name != null && name.down ().has_suffix (".pptx");
    }

    public void open_path (string p) {
        // Present the import question after the launching window has received focus.
        if ((is_odp (p) || is_pptx (p)) && !is_active) {
            ulong handler = 0;
            handler = notify["is-active"].connect (() => {
                if (!is_active) return;
                disconnect (handler);
                open_document.begin (p);
            });
        } else open_document.begin (p);
    }
    private async void open_document (string p) {
        if (tab_busy) return;
        try {
            SlidesDocument loaded;
            bool approximate = false;
            if (is_odp (p)) {
                approximate = true;
                loaded = Odp.read (p);
                int answer = yield Crimson.ask (this, "Open an editable copy?",
                    "Slides imports basic text, shapes, pictures and notes. Layouts and formatting may change. " +
                    "Charts, tables, animations and other unsupported objects may be omitted. Your original ODP stays unchanged.",
                    {"Cancel", "Open copy"}, 0, 0);
                if (answer != 1) return;
            } else if (is_pptx (p)) {
                var found = Pptx.read (p, SlidesRender.edit_picture);
                loaded = found.deck;
                // One that Slides wrote opens and saves like its own files.
                approximate = !found.own;
                if (found.lost.length > 0) {
                    string[] lost = {};
                    foreach (var s in found.lost) lost += s;
                    int answer = yield Crimson.ask (this, "Open an editable copy?",
                        "Slides can't keep everything in this presentation. It will leave out or simplify: " + string.joinv (", ", lost) +
                        ". Your original PowerPoint file stays unchanged.", {"Cancel", "Open copy"}, 0, 0);
                    if (answer != 1) return;
                }
            } else {
                string data;
                FileUtils.get_contents (p, out data);
                loaded = SlidesDocument.parse (data);
            }
            stash_tab ();
            for (int i = 0; i < documents.length; i++) if (documents[i].path == p) { switch_tab (i); return; }
            var t = new SlidesTab (loaded); t.path = p; t.imported = approximate;
            if (documents.length == 1 && path == null && !dirty && undo.length == 0) {
                documents.remove_index (0); documents.add (t); load_tab (0);
            } else { documents.add (t); load_tab ((int) documents.length - 1); }
            shell_call ("AddRecentDocument", new Variant ("(s)", p));
        } catch (Error e) { Crimson.tell.begin (this, "Couldn't open presentation", e.message); }
    }
    private async void choose_open () {
        try { var d = new Gtk.FileDialog (); d.title = "Open presentation"; var f = yield d.open (this, null); if (f.get_path () != null) yield open_document (f.get_path ()); }
        catch (Error e) { if (!(e is Gtk.DialogError.DISMISSED)) Crimson.tell.begin (this, "Couldn't open presentation", e.message); }
    }
    private async bool save (bool as_new, bool powerpoint = false) {
        try {
            string kind = powerpoint || is_pptx (path) ? ".pptx" : ".cbslides";
            string? dest = as_new || imported ? null : path;
            if (dest == null) {
                var d = new Gtk.FileDialog ();
                d.title = imported ? "Save imported slides as a copy" : "Save presentation";
                d.initial_name = path == null ? "Presentation" + kind : stem (path) + (imported ? " - copy" : "") + kind;
                if (path != null) d.initial_folder = File.new_for_path (Path.get_dirname (path));
                var f = yield d.save (this, null);
                dest = f.get_path ();
            }
            if (dest == null) return false;
            if (is_odp (dest)) throw new IOError.INVALID_ARGUMENT ("Use Export as OpenDocument to make an ODP copy.");
            // one saved before as .rsslides keeps its name
            if (!dest.down ().has_suffix (".cbslides") && !dest.down ().has_suffix (".rsslides") && !is_pptx (dest)) {
                dest += kind;
                if (FileUtils.test (dest, FileTest.EXISTS)) throw new IOError.EXISTS ("Choose a new presentation name.");
            }
            if (imported && FileUtils.test (dest, FileTest.EXISTS | FileTest.IS_SYMLINK))
                throw new IOError.EXISTS ("Choose a new name for the imported copy.");
            if (is_pptx (dest)) Pptx.save (doc, dest); else doc.save (dest);
            path = dest; dirty = false; imported = false; update_status (); shell_call ("AddRecentDocument", new Variant ("(s)", dest)); return true;
        } catch (Error e) { if (!(e is Gtk.DialogError.DISMISSED)) Crimson.tell.begin (this, "Couldn't save presentation", e.message); return false; }
    }
    private static string stem (string path) {
        string name = Path.get_basename (path);
        int dot = name.last_index_of_char ('.');
        return dot > 0 ? name.substring (0, dot) : name;
    }
    private async void export_odp () {
        try {
            int answer = yield Crimson.ask (this, "Export an OpenDocument copy?",
                "The copy keeps basic text, rectangles, ellipses, pictures and speaker notes. " +
                "Other shapes may become rectangles. Rotations, transitions, theme details and some formatting may be lost. " +
                "Save the native presentation to keep all edits.",
                {"Cancel", "Export copy"}, 0, 0);
            if (answer != 1) return;
            var d = new Gtk.FileDialog ();
            d.title = "Export OpenDocument presentation";
            d.initial_name = "Presentation.odp";
            var f = yield d.save (this, null);
            string? dest = f.get_path ();
            if (dest == null) return;
            if (!is_odp (dest)) dest += ".odp";
            Odp.export_copy (doc, dest);
        } catch (IOError.EXISTS e) {
            Crimson.tell.begin (this, "Choose a new name", "Exporting a copy cannot replace an existing presentation.");
        } catch (Error e) {
            if (!(e is Gtk.DialogError.DISMISSED)) Crimson.tell.begin (this, "Couldn't export OpenDocument", e.message);
        }
    }

    private async void export_pdf () {
        try {
            var d = new Gtk.FileDialog (); d.title = "Export PDF"; d.initial_name = "Presentation.pdf"; var f = yield d.save (this, null);
            string? p = f.get_path (); if (p == null) return;
            if (!p.down ().has_suffix (".pdf")) throw new IOError.INVALID_ARGUMENT ("Choose a file with a .pdf extension.");
            var surface = new Cairo.PdfSurface (p, 960, 960.0 * doc.height / doc.width);
            var c = new Cairo.Context (surface);
            for (uint i = 0; i < doc.slides.get_length (); i++) { c.save (); c.scale (960.0 / doc.width, 960.0 / doc.width); render.draw (c, doc, doc.slides.get_object_element (i)); c.restore (); c.show_page (); }
            surface.finish ();
            if (surface.status () != Cairo.Status.SUCCESS) throw new IOError.FAILED ("PDF export failed");
        } catch (Error e) { if (!(e is Gtk.DialogError.DISMISSED)) Crimson.tell.begin (this, "Couldn't export PDF", e.message); }
    }
    private void present_deck (int start) {
        var show = new Gtk.Window (); show.application = application; show.transient_for = this; show.title = "Presentation";
        var area = new Gtk.DrawingArea (); int index = start;
        area.set_draw_func ((a, c, w, h) => { c.set_source_rgb (0, 0, 0); c.paint (); double z = double.min ((double) w / doc.width, (double) h / doc.height); c.translate ((w - doc.width * z) / 2, (h - doc.height * z) / 2); c.scale (z, z); render.draw (c, doc, doc.slides.get_object_element ((uint) index)); });
        show.child = area;
        var keys = new Gtk.EventControllerKey (); keys.key_pressed.connect ((k, code, mods) => {
            if (k == Gdk.Key.Escape) { show.close (); return true; }
            if (k == Gdk.Key.Right || k == Gdk.Key.space || k == Gdk.Key.Page_Down) index = int.min (index + 1, (int) doc.slides.get_length () - 1);
            else if (k == Gdk.Key.Left || k == Gdk.Key.Page_Up) index = int.max (0, index - 1); else return false;
            area.queue_draw (); return true;
        }); ((Gtk.Widget) show).add_controller (keys); show.fullscreen (); show.present ();
    }
}
}
int main (string[] args) { return Utility.run ("org.redstaros.Slides", args, (app, sample) => new Utility.SlidesWindow (app, sample)); }

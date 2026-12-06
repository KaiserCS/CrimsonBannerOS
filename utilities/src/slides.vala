// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;
namespace Utility {
delegate void SlidesAction ();
class SlidesWindow : Gtk.ApplicationWindow, Opener {
    private SlidesDocument doc = new SlidesDocument ();
    private SlidesRender render = new SlidesRender ();
    private Gtk.DrawingArea canvas = new Gtk.DrawingArea ();
    private Gtk.ListBox thumbnails = new Gtk.ListBox ();
    private Gtk.TextView notes = new Gtk.TextView ();
    private Gtk.TextView words = new Gtk.TextView ();
    private Gtk.Label status = new Gtk.Label ("");
    private Gtk.Label name_label = new Gtk.Label ("");
    private Gtk.Box inspector = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.Box object_fields = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    private Gtk.DropDown layouts = choice ({"Title slide", "Title and content", "Two content", "Blank"}, 160);
    private Gtk.DropDown transition = choice ({"None", "Fade", "Push"}, 130);
    private Gtk.SpinButton size = new Gtk.SpinButton.with_range (8, 200, 1);
    private Gtk.Entry font = new Gtk.Entry ();
    private Gtk.CheckButton bold = new Gtk.CheckButton.with_label ("Bold");
    private Gtk.CheckButton italic = new Gtk.CheckButton.with_label ("Italic");
    private Gtk.CheckButton underline = new Gtk.CheckButton.with_label ("Underline");
    private Gtk.DropDown align = choice ({"Left", "Center", "Right"}, 130);
    private Gtk.SpinButton rotation = new Gtk.SpinButton.with_range (-360, 360, 1);
    private Gtk.SpinButton obj_width = new Gtk.SpinButton.with_range (1, 16384, 1);
    private Gtk.SpinButton obj_height = new Gtk.SpinButton.with_range (1, 16384, 1);
    private Gtk.Entry ink = new Gtk.Entry ();
    private Gtk.Entry background = new Gtk.Entry ();
    private Gtk.Entry fill = new Gtk.Entry ();
    private Json.Object? selected;
    private int at;
    private string? path;
    private bool syncing;
    private bool dirty;
    private bool closing;
    private bool dragging;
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
        set_default_size (1280, 800);
        var css = new Gtk.CssProvider ();
        css.load_from_string ("""
            .slides-tools { padding: 6px 10px; border-bottom: 1px solid @rule; }
            .slides-side { padding: 10px; border-right: 1px solid @rule; }
            .slides-inspector { padding: 12px; border-left: 1px solid @rule; }
            .slides-stage { background-color: @field; }
            .slides-status { padding: 6px 12px; border-top: 1px solid @rule; }
            .slides-thumbs row { padding: 6px; border-radius: 6px; }
            .slides-thumbs row:selected { background-color: alpha(@accent, 0.23); }
        """);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 2);
        var root = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        Gtk.Box actions;
        var header = Crimson.app_header (picture ("slides"), "Slides", null, out actions);
        header.margin_start = 12; header.margin_end = 12; header.margin_top = 10; header.margin_bottom = 8;
        name_label.add_css_class ("caption"); name_label.hexpand = true; name_label.xalign = 0;
        actions.append (name_label);
        var present = Crimson.pill ("Present", true);
        present.clicked.connect (() => present_deck ());
        actions.append (present); root.append (header);
        var tools = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        tools.add_css_class ("slides-tools");
        tools.append (button ("New", () => new_deck.begin ()));
        tools.append (button ("Open…", () => choose_open.begin ()));
        tools.append (button ("Save", () => save.begin (false)));
        tools.append (button ("Undo", () => restore (undo, redo)));
        tools.append (button ("Redo", () => restore (redo, undo)));
        tools.append (button ("Add slide", () => add_slide ()));
        tools.append (button ("Text", () => add_object ("text")));
        tools.append (button ("Image…", () => insert_image.begin ()));
        tools.append (button ("Shape", () => add_object ("shape")));
        tools.append (button ("Export PDF…", () => export_pdf.begin ()));
        var tool_scroll = new Gtk.ScrolledWindow ();
        tool_scroll.hscrollbar_policy = Gtk.PolicyType.AUTOMATIC; tool_scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
        tool_scroll.child = tools; tool_scroll.propagate_natural_height = true; root.append (tool_scroll);
        var main = new Gtk.Paned (Gtk.Orientation.HORIZONTAL);
        main.vexpand = true; main.position = 214;
        var side = new Gtk.Box (Gtk.Orientation.VERTICAL, 8); side.add_css_class ("slides-side");
        side.append (Crimson.kicker ("Slides"));
        thumbnails.add_css_class ("slides-thumbs");
        var scroll = new Gtk.ScrolledWindow (); scroll.vexpand = true; scroll.hscrollbar_policy = Gtk.PolicyType.NEVER; scroll.child = thumbnails;
        side.append (scroll);
        var slide_actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
        slide_actions.append (button ("↑", () => move_slide (-1)));
        slide_actions.append (button ("↓", () => move_slide (1)));
        slide_actions.append (button ("Copy", () => duplicate_slide ()));
        slide_actions.append (button ("Remove", () => remove_slide ()));
        side.append (slide_actions); main.start_child = side; main.resize_start_child = false;
        var work = new Gtk.Paned (Gtk.Orientation.HORIZONTAL); work.position = 780;
        var editor = new Gtk.Paned (Gtk.Orientation.VERTICAL); editor.position = 500;
        canvas.add_css_class ("slides-stage"); canvas.hexpand = true; canvas.vexpand = true; canvas.focusable = true;
        canvas.set_draw_func ((a, c, w, h) => {
            scale = double.max (0.001, double.min ((w - 32.0) / doc.width, (h - 32.0) / doc.height));
            left = (w - doc.width * scale) / 2; top = (h - doc.height * scale) / 2;
            c.translate (left, top); c.scale (scale, scale); render.draw (c, doc, current (), true, selected);
        });
        editor.start_child = canvas;
        var note_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        var note_toggle = new Gtk.ToggleButton.with_label ("Speaker notes");
        note_toggle.active = true; note_toggle.add_css_class ("flat"); note_box.append (note_toggle);
        notes.wrap_mode = Gtk.WrapMode.WORD_CHAR;
        var note_scroll = new Gtk.ScrolledWindow (); note_scroll.min_content_height = 80; note_scroll.vexpand = true; note_scroll.child = notes;
        note_box.append (note_scroll); note_toggle.toggled.connect (() => note_scroll.visible = note_toggle.active);
        editor.end_child = note_box; editor.resize_end_child = false;
        work.start_child = editor;
        inspector.add_css_class ("slides-inspector"); inspector.width_request = 250;
        var tabs = new Gtk.Notebook (); tabs.vexpand = true;
        var design = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        design.append (Crimson.kicker ("Layout for a new slide")); design.append (layouts);
        design.append (button ("Add with this layout", () => add_slide ()));
        design.append (Crimson.kicker ("Slide background")); background.placeholder_text = "#FFFFFF"; design.append (background);
        design.append (Crimson.kicker ("Selected object")); design.append (object_fields);
        words.wrap_mode = Gtk.WrapMode.WORD_CHAR;
        var text_scroll = new Gtk.ScrolledWindow (); text_scroll.min_content_height = 90; text_scroll.child = words;
        object_fields.append (text_scroll);
        object_fields.append (form_row ("Font", font)); font.width_chars = 10;
        object_fields.append (form_row ("Size", size));
        object_fields.append (bold); object_fields.append (italic); object_fields.append (underline);
        object_fields.append (form_row ("Alignment", align)); object_fields.append (form_row ("Text colour", ink)); ink.width_chars = 9;
        object_fields.append (form_row ("Fill", fill)); fill.width_chars = 9;
        var anim = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        anim.append (Crimson.kicker ("Slide transition")); anim.append (transition);
        anim.append (new Gtk.Label ("Transition is saved with the slide."));
        var arrange = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        arrange.append (Crimson.kicker ("Position and size")); arrange.append (form_row ("Width", obj_width));
        arrange.append (form_row ("Height", obj_height)); arrange.append (form_row ("Rotation", rotation));
        arrange.append (button ("Bring to front", () => reorder_object (true)));
        arrange.append (button ("Send to back", () => reorder_object (false)));
        arrange.append (button ("Remove object", () => remove_object ()));
        tabs.append_page (design, new Gtk.Label ("Design")); tabs.append_page (anim, new Gtk.Label ("Animate"));
        tabs.append_page (arrange, new Gtk.Label ("Arrange")); inspector.append (tabs);
        var prop_scroll = new Gtk.ScrolledWindow (); prop_scroll.child = inspector; prop_scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        work.end_child = prop_scroll; work.resize_end_child = false; main.end_child = work; root.append (main);
        status.add_css_class ("slides-status"); status.xalign = 0; root.append (status); child = root;
        thumbnails.row_selected.connect ((row) => { if (!syncing && row != null) { at = row.get_index (); selected = null; refresh (false); } });
        notes.buffer.changed.connect (() => { if (!syncing) { remember (); current ().set_string_member ("Notes", notes.buffer.text); changed (); } });
        words.buffer.changed.connect (() => { if (!syncing && selected != null) { remember (); selected.set_string_member ("Text", words.buffer.text); changed (); } });
        font.activate.connect (() => set_word ("Font", font.text));
        ink.activate.connect (() => set_word ("Color", ink.text)); fill.activate.connect (() => set_word ("Fill", fill.text));
        background.activate.connect (() => { remember (); current ().set_string_member ("Background", background.text); changed (); });
        size.value_changed.connect (() => set_number ("Size", size.value));
        rotation.value_changed.connect (() => set_number ("Rot", rotation.value));
        obj_width.value_changed.connect (() => set_number ("W", obj_width.value)); obj_height.value_changed.connect (() => set_number ("H", obj_height.value));
        bold.toggled.connect (() => set_flag ("Bold", bold.active)); italic.toggled.connect (() => set_flag ("Italic", italic.active));
        underline.toggled.connect (() => set_flag ("Underline", underline.active));
        align.notify["selected"].connect (() => { string[] values = {"left", "center", "right"}; if (align.selected < values.length) set_word ("Align", values[align.selected]); });
        transition.notify["selected"].connect (() => { string[] values = {"None", "Fade", "Push"}; if (!syncing && transition.selected < values.length) { remember (); current ().set_string_member ("Transition", values[transition.selected]); changed (); } });
        var click = new Gtk.GestureClick (); click.button = Gdk.BUTTON_PRIMARY;
        click.pressed.connect ((n, x, y) => { select_at (x, y); if (n == 2 && selected != null) words.grab_focus (); else canvas.grab_focus (); });
        canvas.add_controller (click);
        var drag = new Gtk.GestureDrag (); drag.button = Gdk.BUTTON_PRIMARY;
        drag.drag_begin.connect ((x, y) => { select_at (x, y); dragging = false; if (selected != null) { ox = SlidesDocument.number (selected, "X"); oy = SlidesDocument.number (selected, "Y"); } });
        drag.drag_update.connect ((dx, dy) => {
            if (selected == null || (!dragging && Math.fabs (dx) < 4 && Math.fabs (dy) < 4)) return;
            if (!dragging) { remember (); dragging = true; }
            selected.set_double_member ("X", ox + dx / scale); selected.set_double_member ("Y", oy + dy / scale); canvas.queue_draw ();
        });
        drag.drag_end.connect (() => { if (dragging) changed (); dragging = false; }); canvas.add_controller (drag);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, code, mod) => {
            if (k == Gdk.Key.Delete && canvas.has_focus) { remove_object (); return true; }
            if ((mod & Gdk.ModifierType.CONTROL_MASK) != 0) {
                if (k == Gdk.Key.s) { save.begin ((mod & Gdk.ModifierType.SHIFT_MASK) != 0); return true; }
                if (k == Gdk.Key.o) { choose_open.begin (); return true; }
                if (k == Gdk.Key.z && canvas.has_focus) { restore (undo, redo); return true; }
            }
            if (k == Gdk.Key.F5) { present_deck (); return true; }
            return false;
        });
        ((Gtk.Widget) this).add_controller (keys);
        close_request.connect (() => { if (closing || !dirty) return false; confirm_close.begin (); return true; });
        if (sample) {
            var first = items ().get_object_element (0); first.set_string_member ("Text", "A more refined Linux experience");
            items ().get_object_element (1).set_string_member ("Text", "A modern, open platform for creative work.");
            doc.slides.add_object_element (doc.make_slide ("Two content"));
            current ().set_string_member ("Notes", "Introduce the design principles.");
        }
        refresh (true);
    }
    private Gtk.Button button (string label, owned SlidesAction action) {
        var b = new Gtk.Button.with_label (label); b.add_css_class ("flat"); b.clicked.connect (() => action ()); return b;
    }
    private void remember () { undo.add (doc.serialize ()); if (undo.length > 40) undo.remove_index (0); redo.remove_range (0, redo.length); }
    private void restore (GenericArray<string> from, GenericArray<string> to) {
        if (from.length == 0) return;
        try { var d = SlidesDocument.parse (from[from.length - 1]); to.add (doc.serialize ()); from.remove_index (from.length - 1); doc = d; at = int.min (at, (int) doc.slides.get_length () - 1); selected = null; render.clear (); dirty = true; refresh (true); }
        catch (Error e) { Crimson.tell.begin (this, "Couldn't restore the edit", e.message); }
    }
    private void changed () { dirty = true; canvas.queue_draw (); for (var w = thumbnails.get_first_child (); w != null; w = w.get_next_sibling ()) w.queue_draw (); update_status (); }
    private void update_status () {
        name_label.label = (path == null ? "Untitled" : Path.get_basename (path)) + (dirty ? " · Edited" : "");
        status.label = "Slide %d of %u".printf (at + 1, doc.slides.get_length ());
    }
    private void refresh (bool rebuild) {
        syncing = true;
        if (rebuild) {
            var child = thumbnails.get_first_child (); while (child != null) { var next = child.get_next_sibling (); thumbnails.remove (child); child = next; }
            for (uint i = 0; i < doc.slides.get_length (); i++) {
                uint index = i;
                var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
                box.append (new Gtk.Label ("%u".printf (i + 1)));
                var a = new Gtk.DrawingArea (); a.content_width = 150; a.content_height = 85;
                a.set_draw_func ((area, c, w, h) => {
                    if (index >= doc.slides.get_length ()) return;
                    double z = double.min ((double) w / doc.width, (double) h / doc.height);
                    c.scale (z, z); render.draw (c, doc, doc.slides.get_object_element (index));
                });
                box.append (a); thumbnails.append (box);
            }
        }
        thumbnails.select_row (thumbnails.get_row_at_index (at));
        notes.buffer.text = SlidesDocument.word (current (), "Notes");
        background.text = SlidesDocument.word (current (), "Background", "#FFFFFF");
        string trans = SlidesDocument.word (current (), "Transition");
        transition.selected = trans == "Fade" ? 1 : trans == "Push" ? 2 : 0;
        syncing = false; sync_object (); canvas.queue_draw (); update_status ();
    }
    private void sync_object () {
        syncing = true; object_fields.sensitive = selected != null;
        if (selected != null) {
            words.buffer.text = SlidesDocument.word (selected, "Text"); font.text = SlidesDocument.word (selected, "Font", "Sans");
            size.value = SlidesDocument.number (selected, "Size", 32); rotation.value = SlidesDocument.number (selected, "Rot");
            obj_width.value = SlidesDocument.number (selected, "W", 400); obj_height.value = SlidesDocument.number (selected, "H", 100);
            bold.active = SlidesDocument.flag (selected, "Bold"); italic.active = SlidesDocument.flag (selected, "Italic"); underline.active = SlidesDocument.flag (selected, "Underline");
            string a = SlidesDocument.word (selected, "Align"); align.selected = a == "center" ? 1 : a == "right" ? 2 : 0;
            ink.text = SlidesDocument.word (selected, "Color", "#1A1A1A"); fill.text = SlidesDocument.word (selected, "Fill");
        } else words.buffer.text = "";
        syncing = false;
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
        remember (); string[] names = {"Title slide", "Title and content", "Two content", "Blank"};
        doc.slides.add_object_element (doc.make_slide (names[layouts.selected < names.length ? layouts.selected : 0]));
        at = (int) doc.slides.get_length () - 1; selected = null; dirty = true; refresh (true);
    }
    private void duplicate_slide () {
        remember (); var node = items (); // copy through JSON to avoid sharing mutable objects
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
        if (kind == "shape") { o.set_string_member ("Shape", "Rectangle"); o.set_string_member ("Fill", "#C8102E"); }
        else o.set_string_member ("Placeholder", "Click to add text");
        items ().add_object_element (o); selected = o; sync_object (); changed (); if (kind == "text") words.grab_focus ();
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
    private async void confirm_close () { if (yield confirm ()) { closing = true; close (); } }
    private async void new_deck () {
        if (!(yield confirm ())) return;
        doc = new SlidesDocument (); path = null; reset_document ();
    }
    private void reset_document () { undo.remove_range (0, undo.length); redo.remove_range (0, redo.length); selected = null; at = 0; dirty = false; render.clear (); refresh (true); }
    public void open_path (string p) { open_document.begin (p); }
    private async void open_document (string p) {
        if (!(yield confirm ())) return;
        try { string data; FileUtils.get_contents (p, out data); doc = SlidesDocument.parse (data); path = p; reset_document (); }
        catch (Error e) { Crimson.tell.begin (this, "Couldn't open presentation", e.message); }
    }
    private async void choose_open () {
        try { var d = new Gtk.FileDialog (); d.title = "Open presentation"; var f = yield d.open (this, null); if (f.get_path () != null) yield open_document (f.get_path ()); }
        catch (Error e) { if (!(e is Gtk.DialogError.DISMISSED)) Crimson.tell.begin (this, "Couldn't open presentation", e.message); }
    }
    private async bool save (bool as_new) {
        try {
            string? dest = as_new ? null : path;
            if (dest == null) { var d = new Gtk.FileDialog (); d.title = "Save presentation"; d.initial_name = "Presentation.rsslides"; var f = yield d.save (this, null); dest = f.get_path (); }
            if (dest == null) return false;
            if (!dest.down ().has_suffix (".rsslides")) dest += ".rsslides";
            doc.save (dest); path = dest; dirty = false; update_status (); return true;
        } catch (Error e) { if (!(e is Gtk.DialogError.DISMISSED)) Crimson.tell.begin (this, "Couldn't save presentation", e.message); return false; }
    }
    private async void export_pdf () {
        try {
            var d = new Gtk.FileDialog (); d.title = "Export PDF"; d.initial_name = "Presentation.pdf"; var f = yield d.save (this, null);
            string? p = f.get_path (); if (p == null) return;
            var surface = new Cairo.PdfSurface (p, 960, 960.0 * doc.height / doc.width);
            var c = new Cairo.Context (surface);
            for (uint i = 0; i < doc.slides.get_length (); i++) { c.save (); c.scale (960.0 / doc.width, 960.0 / doc.width); render.draw (c, doc, doc.slides.get_object_element (i)); c.restore (); c.show_page (); }
            surface.finish ();
            if (surface.status () != Cairo.Status.SUCCESS) throw new IOError.FAILED ("PDF export failed");
        } catch (Error e) { if (!(e is Gtk.DialogError.DISMISSED)) Crimson.tell.begin (this, "Couldn't export PDF", e.message); }
    }
    private void present_deck () {
        var show = new Gtk.Window (); show.application = application; show.transient_for = this; show.title = "Presentation";
        var area = new Gtk.DrawingArea (); int index = at;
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

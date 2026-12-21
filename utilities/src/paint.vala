// SPDX-License-Identifier: GPL-3.0-or-later
// Paint's native GTK workspace. Drawing is kept in image pixels independently of the view zoom.
private class PaintWindow : Gtk.ApplicationWindow, Utility.Opener {
    private enum Tool { BRUSH, PENCIL, ERASER, FILL, SELECT, FREE, PICKER, TEXT, LINE, RECTANGLE, ELLIPSE, SHAPES, ZOOM }
    private const string[] TOOL_NAMES = { "Brush", "Pencil", "Eraser", "Fill", "Select", "Free-form select", "Colour picker",
        "Text", "Line", "Rectangle", "Ellipse", "Shapes", "Magnifier" };
    private const string[] TOOL_CAPTIONS = { "Brush", "Pencil", "Eraser", "Fill", "Select", "Lasso", "Picker", "Text",
        "Line", "Box", "Oval", "Shapes", "Zoom" };
    private const string[] TOOL_ICONS = { "brush", "pencil", "eraser", "fill", "select", "free", "picker", "text",
        "line", "rectangle", "ellipse", "shapes", "zoom" };

    private Cairo.ImageSurface image = new Cairo.ImageSurface (Cairo.Format.ARGB32, 800, 480);
    private PaintHistory undo_stack = new PaintHistory ();
    private PaintHistory redo_stack = new PaintHistory ();
    private Gtk.DrawingArea canvas = new Gtk.DrawingArea ();
    private Gtk.ScrolledWindow scroller = new Gtk.ScrolledWindow ();
    private Gtk.Label size_label = new Gtk.Label ("");
    private Gtk.Label zoom_label = new Gtk.Label ("");
    private Gtk.Label tool_label = new Gtk.Label ("");
    private Gtk.Label tool_hint = new Gtk.Label ("");
    private Gtk.SpinButton width_control = new Gtk.SpinButton.with_range (1, 60, 1);
    private Gtk.DropDown fill_mode = new Gtk.DropDown.from_strings ({"Outline", "Outline + fill", "Solid fill"});
    private Gtk.DropDown brushes = new Gtk.DropDown.from_strings ({"Round", "Square", "Calligraphy", "Airbrush", "Marker", "Crayon"});
    private Gtk.DropDown shapes = new Gtk.DropDown.from_strings ({"Curve", "Rounded rectangle", "Polygon", "Triangle",
        "Right triangle", "Diamond", "Pentagon", "Hexagon", "Right arrow", "Left arrow", "Up arrow", "Down arrow",
        "4-point star", "5-point star", "6-point star", "Heart", "Lightning"});
    private Gtk.CheckButton smooth = new Gtk.CheckButton.with_label ("Smooth edges");
    private Gtk.CheckButton transparent = new Gtk.CheckButton.with_label ("Transparent selection");
    private Gtk.Scale zoom_slider = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, -3, 3, 0.1);
    private bool grid = false;
    private bool changing_zoom = false;
    private string cursor_position = "";
    private Gdk.ModifierType modifiers;
    private Tool previous_tool = Tool.BRUSH;
    private Gdk.RGBA secondary_ink;
    private GLib.Array<Graphene.Point> points = new GLib.Array<Graphene.Point> ();
    private Cairo.ImageSurface? floating;
    private Gdk.Rectangle drag_rect;
    private bool move_selection;
    private bool resize_selection;
    private bool selection_drag_changed;
    private bool copy_on_drag;
    private bool resize_canvas;
    private Cairo.ImageSurface? stroke_overlay;
    private bool save_prompt;
    private Gtk.ColorButton[] colours = {};
    private Gtk.ToggleButton[] tools = {};
    private SimpleAction undo_action;
    private SimpleAction redo_action;
    private Tool tool = Tool.BRUSH;
    private File? file;
    private bool modified = false;
    private bool dragging = false;
    private double zoom = 1;
    private double start_x;
    private double start_y;
    private double last_x;
    private double last_y;
    private Gdk.RGBA ink;
    private Gdk.Rectangle selection;
    private SimpleAction crop_action;
    private SimpleAction delete_action;
    private SimpleAction cut_action;
    private SimpleAction copy_action;
    private Gtk.Button crop_button = new Gtk.Button.with_label ("Crop");

    public PaintWindow (Gtk.Application app, bool sample) {
        Object (application: app, default_width: 1140, default_height: 760);
        paint_css ();
        reset_background ();
        smooth.active = true;
        width_control.value = 4;
        width_control.tooltip_text = "Stroke width in pixels";
        var primary = Gdk.RGBA ();
        var secondary = Gdk.RGBA ();
        primary.parse ("#26384a");
        secondary.parse ("#ffffff");
        for (int i = 0; i < 2; i++) {
            var swatch = new Gtk.ColorButton ();
            swatch.title = "Colour %d".printf (i + 1);
            swatch.rgba = i == 0 ? primary : secondary;
            swatch.tooltip_text = swatch.title;
            swatch.update_property (Gtk.AccessibleProperty.LABEL, swatch.title, -1);
            colours += swatch;
        }

        var layout = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        var bar = new Menu ();
        var file_menu = new Menu ();
        item (app, file_menu, "New", "new", "<Control>n", () => confirm_discard (() => new_image ()));
        item (app, file_menu, "Open…", "open", "<Control>o", () => choose_file (false));
        item (app, file_menu, "Save", "save", "<Control>s", () => {
            if (file == null) choose_file (true); else save_path (file);
        });
        item (app, file_menu, "Save as…", "save-as", "<Control><Shift>s", () => choose_file (true));
        item (app, file_menu, "Paste from file…", "paste-file", "", () => choose_file (false, null, true));
        item (app, file_menu, "Close", "close", "<Control>q", () => close ());
        bar.append_submenu ("File", file_menu);
        var edit = new Menu ();
        undo_action = item (app, edit, "Undo", "undo", "<Control>z", () => restore (undo_stack, redo_stack));
        redo_action = item (app, edit, "Redo", "redo", "<Control>y", () => restore (redo_stack, undo_stack));
        cut_action = item (app, edit, "Cut", "cut", "<Control>x", () => {
            if (copy_selection ()) delete_selection ();
        });
        copy_action = item (app, edit, "Copy", "copy", "<Control>c", () => { copy_selection (); });
        item (app, edit, "Paste", "paste", "<Control>v", () => paste_clipboard.begin ());
        item (app, edit, "Select all", "select-all", "<Control>a", () => {
            clear_selection ();
            tools[(int) Tool.SELECT].active = true;
            selection = { 0, 0, image.get_width (), image.get_height () };
            refresh ();
        });
        item (app, edit, "Clear selection", "deselect", "Escape", () => {
            if (tool == Tool.SHAPES && points.length > 0) points.set_size (0);
            else clear_selection ();
            refresh ();
        });
        delete_action = item (app, edit, "Delete selection", "delete-selection", "Delete", delete_selection);
        bar.append_submenu ("Edit", edit);
        var view = new Menu ();
        item (app, view, "Fit to window", "fit", "", () => fit ());
        item (app, view, "Actual size", "actual", "<Control>0", () => set_zoom (1));
        item (app, view, "Zoom in", "zoom-in", "<Control>plus", () => set_zoom (zoom * 1.25));
        item (app, view, "Zoom out", "zoom-out", "<Control>minus", () => set_zoom (zoom / 1.25));
        toggle_item (app, view, "Pixel grid", "grid", "<Control>g", false, on => {
            grid = on;
            canvas.queue_draw ();
        });
        var image_menu = new Menu ();
        crop_action = item (app, image_menu, "Crop to selection", "crop", "<Control><Shift>x", () => crop ());
        item (app, image_menu, "Invert colours", "invert", "<Control><Shift>i", invert_colours);
        item (app, image_menu, "Resize and skew…", "resize", "<Control>w", () => dimensions_dialog (true));
        item (app, image_menu, "Canvas size…", "canvas-size", "<Control>e", () => dimensions_dialog (false));
        item (app, image_menu, "Rotate right", "rotate-right", "", () => transform_image (1));
        item (app, image_menu, "Rotate left", "rotate-left", "", () => transform_image (3));
        item (app, image_menu, "Rotate 180°", "rotate-half", "", () => transform_image (2));
        item (app, image_menu, "Flip horizontally", "flip-horizontal", "", () => transform_image (4));
        item (app, image_menu, "Flip vertically", "flip-vertical", "", () => transform_image (5));
        item (app, image_menu, "Clear image", "clear-image", "<Control><Shift>n", clear_image);
        bar.append_submenu ("Image", image_menu);
        bar.append_submenu ("View", view);
        var menus = new Gtk.PopoverMenuBar.from_model (bar);
        menus.hexpand = true;
        top.add_css_class ("paint-bar");
        top.append (menus);
        top.append (action_button ("document-new-symbolic", "New", "win.new"));
        top.append (action_button ("document-open-symbolic", "Open", "win.open"));
        top.append (action_button ("document-save-symbolic", "Save", "win.save"));
        top.append (new Gtk.Separator (Gtk.Orientation.VERTICAL));
        top.append (action_button ("edit-undo-symbolic", "Undo", "win.undo"));
        top.append (action_button ("edit-redo-symbolic", "Redo", "win.redo"));
        top.margin_end = 8;
        layout.append (top);
        layout.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));

        // the taboret beside the canvas: the tools in a tray, the chosen tool's settings, and a palette of paints
        var workspace = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        workspace.vexpand = true;
        var taboret = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        taboret.add_css_class ("paint-taboret");

        var tray = new Gtk.Grid ();
        tray.add_css_class ("paint-tray");
        tray.row_spacing = 6;
        tray.column_spacing = 6;
        tray.column_homogeneous = true;
        Gtk.IconTheme.get_for_display (get_display ()).add_resource_path ("/org/redstaros/paint/icons");
        for (int i = 0; i < TOOL_NAMES.length; i++) {
            Tool selected = (Tool) i;
            var button = new Gtk.ToggleButton ();
            var glyph = new Gtk.Image.from_icon_name ("crimson-paint-" + TOOL_ICONS[i]);
            var key = new Gtk.Box (selected == Tool.ZOOM ? Gtk.Orientation.HORIZONTAL : Gtk.Orientation.VERTICAL,
                selected == Tool.ZOOM ? 6 : 1);
            glyph.pixel_size = selected == Tool.ZOOM ? 22 : 32;
            key.valign = Gtk.Align.CENTER;
            key.append (glyph);
            key.append (new Gtk.Label (TOOL_CAPTIONS[i]));
            button.child = key;
            button.tooltip_text = TOOL_NAMES[i];
            button.update_property (Gtk.AccessibleProperty.LABEL, TOOL_NAMES[i], -1);
            button.add_css_class ("paint-tool");
            if (i > 0) button.set_group (tools[0]);
            tools += button;
            button.toggled.connect (() => {
                if (button.active) select_tool (selected);
                else button.remove_css_class ("on");
            });
            if (selected == Tool.ZOOM) {
                button.add_css_class ("flat");
                top.append (new Gtk.Separator (Gtk.Orientation.VERTICAL));
                top.append (button);
            } else {
                button.add_css_class ("raised-key");
                tray.attach (button, i % 4, i / 4);
            }
        }
        taboret.append (tray);

        // the chosen tool's settings, under its name, one above the other
        var settings = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        settings.add_css_class ("paint-settings");
        tool_label.add_css_class ("heading");
        tool_label.xalign = 0;
        settings.append (tool_label);
        tool_hint.add_css_class ("caption");
        tool_hint.xalign = 0;
        tool_hint.wrap = true;
        tool_hint.max_width_chars = 28;
        settings.append (tool_hint);
        var width_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var width_name = new Gtk.Label ("Size");
        width_name.add_css_class ("caption");
        width_name.hexpand = true;
        width_name.xalign = 0;
        width_row.append (width_name);
        width_row.append (width_control);
        width_control.bind_property ("visible", width_row, "visible", BindingFlags.SYNC_CREATE);
        settings.append (width_row);
        settings.append (brushes);
        settings.append (shapes);
        shapes.notify["selected"].connect (() => {
            points.set_size (0);
            canvas.queue_draw ();
        });
        settings.append (fill_mode);
        settings.append (smooth);
        settings.append (transparent);
        transparent.toggled.connect (() => canvas.queue_draw ());
        crop_button.add_css_class ("raised-key");
        crop_button.add_css_class ("word-key");
        crop_button.action_name = "win.crop";
        settings.append (crop_button);
        taboret.append (settings);

        var room = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        room.vexpand = true;
        taboret.append (room);
        taboret.append (palette_of_paints ());

        var taboret_scroll = new Gtk.ScrolledWindow ();
        taboret_scroll.set_policy (Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC);
        taboret_scroll.child = taboret;
        taboret_scroll.add_css_class ("paint-taboret-wood");
        taboret_scroll.hexpand = false;                  // the Size row's spring mustn't widen it
        taboret_scroll.propagate_natural_width = true;
        workspace.append (taboret_scroll);
        canvas.add_css_class ("paint-canvas");
        canvas.halign = Gtk.Align.CENTER;
        canvas.valign = Gtk.Align.CENTER;
        canvas.margin_start = 18;
        canvas.margin_end = 18;
        canvas.margin_top = 18;
        canvas.margin_bottom = 18;
        canvas.set_draw_func ((area, cr, width, height) => {
            cr.scale (zoom, zoom);
            cr.set_source_surface (image, 0, 0);
            cr.get_source ().set_filter (Cairo.Filter.NEAREST);
            cr.paint ();
            if (stroke_overlay != null) {
                cr.set_source_surface (stroke_overlay, 0, 0);
                cr.paint_with_alpha (0.42);
            }
            draw_floating (cr);
            if (grid && zoom >= 4) draw_grid (cr);
            if (dragging && is_shape () && (tool != Tool.SHAPES || (shapes.selected != 2 && points.length == 0))) draw_mark (cr, start_x, start_y, last_x, last_y);
            draw_shape_points (cr);
            draw_canvas_grip (cr);
            if (selection.width > 0 && selection.height > 0) draw_selection (cr);
        });
        var drag = new Gtk.GestureDrag ();
        drag.button = 0;
        drag.drag_begin.connect ((x, y) => {
            modifiers = drag.get_current_event_state ();
            begin_drag (drag.get_current_button (), x, y);
        });
        drag.drag_update.connect ((dx, dy) => {
            modifiers = drag.get_current_event_state ();
            update_drag (start_x + dx / zoom, start_y + dy / zoom);
        });
        drag.drag_end.connect ((dx, dy) => finish_drag (start_x + dx / zoom, start_y + dy / zoom));
        canvas.add_controller (drag);
        var motion = new Gtk.EventControllerMotion ();
        motion.motion.connect ((x, y) => {
            cursor_position = "%d, %d px".printf ((int) (x / zoom), (int) (y / zoom));
            update_selection_status ();
        });
        motion.leave.connect (() => {
            cursor_position = "";
            update_selection_status ();
        });
        canvas.add_controller (motion);
        var scroll = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.VERTICAL);
        scroll.scroll.connect ((dx, dy) => {
            if ((scroll.get_current_event_state () & Gdk.ModifierType.CONTROL_MASK) == 0 || dy == 0) return false;
            double x = 0;
            double y = 0;
            var event = scroll.get_current_event ();
            if (event != null && event.get_position (out x, out y)) {
                Graphene.Point local;
                Graphene.Point point = { (float) x, (float) y };
                if (compute_point (canvas, point, out local))
                    zoom_at (zoom * (dy < 0 ? 1.25 : 0.8), local.x / zoom, local.y / zoom);
                else set_zoom (zoom * (dy < 0 ? 1.25 : 0.8));
            }
            return true;
        });
        canvas.add_controller (scroll);
        scroller.add_css_class ("paint-desk");
        scroller.set_policy (Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.AUTOMATIC);
        scroller.hexpand = true;
        scroller.child = canvas;
        workspace.append (scroller);
        layout.append (workspace);
        layout.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));

        var status = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        status.margin_start = 12;
        status.margin_end = 12;
        size_label.add_css_class ("caption");
        size_label.xalign = 0;
        size_label.hexpand = true;
        status.append (size_label);
        var fit_button = new Gtk.Button.with_label ("Fit");
        fit_button.add_css_class ("flat");
        fit_button.action_name = "win.fit";
        status.append (fit_button);
        status.append (action_button ("zoom-out-symbolic", "Zoom out", "win.zoom-out"));
        zoom_label.set_width_chars (5);
        zoom_slider.draw_value = false;
        zoom_slider.has_origin = false;
        zoom_slider.set_size_request (90, -1);
        zoom_slider.update_property (Gtk.AccessibleProperty.LABEL, "Zoom", -1);
        zoom_slider.value_changed.connect (() => {
            if (!changing_zoom) set_zoom (Math.pow (2, zoom_slider.get_value ()));
        });
        status.append (zoom_slider);
        status.append (zoom_label);
        status.append (action_button ("zoom-in-symbolic", "Zoom in", "win.zoom-in"));
        layout.append (status);
        toggle_item (app, view, "Status bar", "status", "", true, on => status.visible = on);
        var keys = new Gtk.EventControllerKey ();
        keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        keys.key_pressed.connect ((key, code, state) => {
            if (key != Gdk.Key.Return || points.length == 0 || tool != Tool.SHAPES) return false;
            commit_shape_points ();
            return true;
        });
        layout.add_controller (keys);
        child = layout;

        close_request.connect (() => {
            commit_shape_points ();
            if (!modified) return false;
            confirm_discard (() => destroy ());
            return true;
        });
        tools[0].active = true;
        set_focus (tools[0]);
        if (sample) draw_sample ();
        refresh ();
    }

    private SimpleAction item (Gtk.Application app, Menu menu, string label, string name, string shortcut,
                               owned Action activate) {
        var action = new SimpleAction (name, null);
        action.activate.connect (() => activate ());
        add_action (action);
        menu.append (label, "win." + name);
        if (shortcut != "") app.set_accels_for_action ("win." + name, { shortcut });
        return action;
    }

    private delegate void Toggle (bool active);

    private void toggle_item (Gtk.Application app, Menu menu, string label, string name,
                              string shortcut, bool initial, owned Toggle update) {
        var action = new SimpleAction.stateful (name, null, new Variant.boolean (initial));
        action.activate.connect (() => {
            bool active = !action.get_state ().get_boolean ();
            action.set_state (new Variant.boolean (active));
            update (active);
        });
        add_action (action);
        menu.append (label, "win." + name);
        if (shortcut != "") app.set_accels_for_action ("win." + name, { shortcut });
    }

    private delegate void Action ();

    private static void draw_drop (Cairo.Context cr, int w, int h, Gdk.RGBA colour) {
        double r = double.min (w, h) / 2.0, cx = w / 2.0, cy = h / 2.0;
        cr.arc (cx, cy, r, 0, 2 * Math.PI);
        Gdk.cairo_set_source_rgba (cr, colour);
        cr.fill ();
        var shine = new Cairo.Pattern.radial (cx - r * 0.35, cy - r * 0.4, 0, cx - r * 0.35, cy - r * 0.4, r * 0.8);
        shine.add_color_stop_rgba (0, 1, 1, 1, 0.45);
        shine.add_color_stop_rgba (1, 1, 1, 1, 0);
        cr.set_source (shine);
        cr.arc (cx, cy, r, 0, 2 * Math.PI);
        cr.fill ();
        cr.arc (cx, cy, r - 0.5, 0, 2 * Math.PI);
        cr.set_source_rgba (0, 0, 0, 0.3);
        cr.set_line_width (1);
        cr.stroke ();
    }

    private Gtk.Button preset (string name, string value) {
        var colour = Gdk.RGBA ();
        colour.parse (value);
        var button = new Gtk.Button ();
        button.add_css_class ("paint-well");
        button.tooltip_text = name;
        button.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        var drop = new Gtk.DrawingArea ();
        drop.set_size_request (18, 18);
        drop.can_target = false;
        drop.set_draw_func ((area, cr, w, h) => draw_drop (cr, w, h, colour));
        button.child = drop;
        button.clicked.connect (() => colours[0].rgba = colour);
        return button;
    }

    private static string hex_colour (Gdk.RGBA colour) {
        return "#%02X%02X%02X".printf ((int) Math.round (colour.red * 255),
            (int) Math.round (colour.green * 255), (int) Math.round (colour.blue * 255));
    }

    /// A colour in use as a round well of paint: the colour button keeps the colour, and this shows it as a circle and
    /// opens the same chooser.
    private Gtk.Button colour_well (int i) {
        var source = colours[i];
        var b = new Gtk.Button ();
        b.add_css_class ("paint-well");
        b.halign = Gtk.Align.CENTER;
        b.tooltip_text = source.title;
        b.update_property (Gtk.AccessibleProperty.LABEL, source.title, -1);
        var drop = new Gtk.DrawingArea ();
        drop.set_size_request (32, 32);
        drop.can_target = false;
        drop.set_draw_func ((area, cr, w, h) => draw_drop (cr, w, h, source.rgba));
        b.child = drop;
        source.notify["rgba"].connect (() => drop.queue_draw ());
        b.clicked.connect (() => {
            var dialog = new Gtk.ColorDialog ();
            dialog.title = source.title;
            dialog.with_alpha = false;
            dialog.choose_rgba.begin (this, source.rgba, null, (o, res) => {
                try { source.rgba = dialog.choose_rgba.end (res); } catch (Error e) { }   // dismissed
            });
        });
        return b;
    }

    /// The wooden palette: the two colours in use and the swap, then the colour wheel and its brightness.
    private Gtk.Widget palette_of_paints () {
        var palette = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        palette.add_css_class ("paint-palette");
        var now = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 3);
        for (int i = 0; i < colours.length; i++) {
            var colour = colours[i];
            var well = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 3);
            var details = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            var label = new Gtk.Label (colour.title);
            label.add_css_class ("caption");
            details.append (label);
            var readout = new Gtk.Label (hex_colour (colour.rgba));
            readout.add_css_class ("paint-hex");
            readout.selectable = true;
            readout.update_property (Gtk.AccessibleProperty.LABEL, colour.title + " hex code", -1);
            colour.notify["rgba"].connect (() => readout.label = hex_colour (colour.rgba));
            details.append (readout);
            well.append (colour_well (i));
            well.append (details);
            now.append (well);
        }
        var swap = new Gtk.Button.from_icon_name ("object-flip-horizontal-symbolic");
        swap.add_css_class ("flat");
        swap.tooltip_text = "Swap colours";
        swap.update_property (Gtk.AccessibleProperty.LABEL, "Swap colours", -1);
        swap.valign = Gtk.Align.CENTER;
        swap.hexpand = true;
        swap.add_css_class ("paint-swap");
        swap.clicked.connect (() => {
            var colour = colours[0].rgba;
            colours[0].rgba = colours[1].rgba;
            colours[1].rgba = colour;
        });
        now.insert_child_after (swap, now.get_first_child ());
        palette.append (now);
        var presets = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        presets.halign = Gtk.Align.CENTER;
        presets.append (preset ("Black", "#151921"));
        presets.append (preset ("White", "#FFFFFF"));
        presets.append (preset ("Crimson", "#DA153B"));
        presets.append (preset ("Orange", "#FF8024"));
        presets.append (preset ("Yellow", "#FFDA23"));
        presets.append (preset ("Green", "#32AD50"));
        presets.append (preset ("Blue", "#1674DB"));
        presets.append (preset ("Violet", "#843AC6"));
        palette.append (presets);

        // the colour wheel, and under it its brightness; both follow colour 1 when it's chosen another way
        var wheel = new ColourWheel ();
        wheel.halign = Gtk.Align.CENTER;
        var light = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0, 1, 0.01);
        light.draw_value = false;
        light.add_css_class ("paint-brightness");
        light.tooltip_text = "Brightness";
        light.update_property (Gtk.AccessibleProperty.LABEL, "Brightness", -1);
        bool following = false;
        wheel.picked.connect ((c, second) => colours[second ? 1 : 0].rgba = c);
        light.value_changed.connect (() => {
            if (following) return;
            wheel.brightness = light.get_value ();
            wheel.queue_draw ();
            colours[0].rgba = wheel.colour ();
        });
        colours[0].notify["rgba"].connect (() => {
            following = true;
            wheel.show_colour (colours[0].rgba);
            light.set_value (wheel.brightness);
            following = false;
        });
        wheel.show_colour (colours[0].rgba);
        light.set_value (wheel.brightness);
        palette.append (wheel);
        palette.append (light);
        return palette;
    }

    private Gtk.Box icon_label (string icon, string label) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        row.append (new Gtk.Image.from_icon_name (icon));
        row.append (new Gtk.Label (label));
        return row;
    }

    private Gtk.Button action_button (string icon, string label, string action) {
        var button = new Gtk.Button ();
        button.child = icon_label (icon, label);
        button.tooltip_text = label;
        button.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
        button.add_css_class ("flat");
        button.set_size_request (32, 32);
        button.action_name = action;
        return button;
    }

    private static bool css_added;

    /// Paint's own look (DESIGN.md, "Deck keys"): a walnut taboret beside the canvas with the tools as raised keys in
    /// its tray, the chosen tool's settings, and a maple palette of paints; the picture as a canvas on dark felt. The
    /// wood keeps its colours in both themes.
    private static void paint_css () {
        if (css_added) return;
        css_added = true;
        var p = new Gtk.CssProvider ();
        p.load_from_string ("""
            .paint-bar { padding: 4px 0; background-image: linear-gradient(rgba(255,255,255,0.06), transparent); }
            .paint-bar separator { margin: 3px 4px; }
            .paint-bar button.flat { padding: 0 9px; min-height: 30px; }
            .paint-tool image { -gtk-icon-style: regular; }
            .high-contrast .paint-tool image { -gtk-icon-style: symbolic; }
            scrolledwindow.paint-taboret-wood { background-color: #4A3221;
                background-image: repeating-linear-gradient(92deg, transparent 0px, rgba(255,198,118,0.045) 3px, transparent 4px, rgba(0,0,0,0.08) 9px, transparent 11px),
                    linear-gradient(90deg, #5C3E28, #432C1C 30%, #573A25 62%, #3E2919);
                box-shadow: inset -1px 0 rgba(0, 0, 0, 0.55), inset -3px 0 6px rgba(0, 0, 0, 0.25); }
            .paint-taboret { padding: 12px; }
            .paint-settings > label.caption, .paint-settings > box > label, .paint-settings > checkbutton > label { color: #F1E6D4; }
            .paint-settings > label.heading { color: #FFF6E6; text-shadow: 0 1px rgba(0, 0, 0, 0.5); }
            .paint-tray { padding: 8px; border-radius: 12px; background-color: rgba(0, 0, 0, 0.22);
                box-shadow: inset 0 2px 6px rgba(0, 0, 0, 0.55), inset 0 0 0 1px rgba(0, 0, 0, 0.45), 0 1px rgba(255, 255, 255, 0.10); }
            .paint-tray button.paint-tool { padding: 0; border-radius: 8px; min-width: 49px; min-height: 54px; }
            .paint-tray button.paint-tool label { font-size: 11px; font-weight: 700; color: #382716; text-shadow: none; }
            .paint-tray button.paint-tool:checked label { color: #9F102B; }
            .paint-tray button.paint-tool:checked, .paint-tray button.paint-tool.on, .paint-settings button:active {
                background-image: linear-gradient(to bottom, #EBD5B8, #FFF1D9); color: @accent;
                box-shadow: inset 0 2px 4px rgba(50, 30, 10, 0.45), 0 0 0 1px rgba(50, 30, 10, 0.60), inset 0 0 0 2px @accent;
                transform: translateY(1px); }
            .paint-settings { padding: 4px 2px; }
            .paint-palette { padding: 9px; border-radius: 16px; background-color: #C89A64;
                background-image: linear-gradient(160deg, #DDB27C, #C2925C 45%, #A87A45);
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.40), inset 0 -2px 4px rgba(60, 35, 10, 0.40), 0 0 0 1px rgba(40, 25, 10, 0.6),
                    0 4px 10px rgba(0, 0, 0, 0.45); }
            .paint-palette label { color: #2E1F10; }
            .paint-palette label.paint-hex { font-family: monospace; font-size: 11px; font-weight: 700;
                padding: 5px 3px; background: rgba(255,244,216,0.64); border-radius: 5px; box-shadow: inset 0 1px 3px rgba(45,20,0,0.45); }
            .paint-palette button.paint-swap { min-width: 20px; padding: 0 2px; }
            .paint-palette button.flat { color: #2E1F10; }
            .paint-palette button.flat:hover { background-color: rgba(255, 255, 255, 0.18); }
            .paint-wheel:focus-visible { outline: 2px solid #2E1F10; outline-offset: 2px; border-radius: 999px; }
            scale.paint-brightness trough { min-height: 8px; border-radius: 4px; background-color: #222222;
                background-image: linear-gradient(to right, #000000, #FFFFFF); box-shadow: inset 0 1px 2px rgba(0, 0, 0, 0.6); }
            scale.paint-brightness highlight { background: none; border: none; padding: 0; margin: 0; min-width: 0; min-height: 0; }
            .paint-palette scale.paint-brightness slider { min-width: 16px; min-height: 16px; margin: -5px; border-radius: 999px; background-color: #F3EEE1; background-image: linear-gradient(#FFFFFF, #E4DCC8);
                border: 1px solid rgba(40, 25, 10, 0.7); box-shadow: 0 1px 2px rgba(0, 0, 0, 0.45); }
            .paint-palette button.paint-well { border-radius: 999px; padding: 3px; min-height: 0; min-width: 0; border: none;
                background: rgba(255, 255, 255, 0.35); box-shadow: inset 0 1px 2px rgba(60, 35, 10, 0.5), 0 1px rgba(255, 255, 255, 0.35); }
            .paint-palette button.paint-well:hover { background-color: rgba(255, 255, 255, 0.55); }
            .paint-palette button.paint-well:focus-visible { outline: 2px solid #2E1F10; outline-offset: 1px; }
            /* the taboret's keys and fields in ivory, to sit with the wood in both themes */
            .paint-tray button.paint-tool, .paint-settings button, .paint-settings spinbutton, .paint-settings dropdown > button {
                color: #2E1F10; border: none; background-color: #F3EDDF;
                background-image: linear-gradient(to bottom, #FFFCF4, #F1E9D6 55%, #E2D6BC);
                box-shadow: inset 0 1px #FFFFFF, 0 0 0 1px rgba(50, 30, 10, 0.60), 0 2px rgba(50, 30, 10, 0.45), 0 3px 5px rgba(0, 0, 0, 0.30); }
            .paint-tray button.paint-tool:hover, .paint-settings button:hover, .paint-settings dropdown > button:hover {
                background-image: linear-gradient(to bottom, #FFFFFA, #F6EFDF 55%, #E9DEC6); }
            .paint-settings spinbutton { padding: 0; }
            .paint-settings spinbutton > text { color: #2E1F10; background: none; padding: 0 8px; }
            .paint-settings spinbutton > button { box-shadow: inset 1px 0 rgba(50, 30, 10, 0.25); border-radius: 0; background-image: none;
                background-color: transparent; }
            .paint-settings spinbutton > button:hover { background-color: rgba(50, 30, 10, 0.08); }
            .paint-settings dropdown > button label, .paint-settings button label { color: #2E1F10; }
            .paint-desk { background-color: #23262A;
                background-image: radial-gradient(ellipse at center, rgba(255, 255, 255, 0.06), rgba(0, 0, 0, 0.30)),
                    repeating-linear-gradient(45deg, rgba(255, 255, 255, 0.018) 0px, rgba(255, 255, 255, 0.018) 2px, rgba(0, 0, 0, 0.03) 2px, rgba(0, 0, 0, 0.03) 4px); }
            .paint-canvas { box-shadow: 0 0 0 1px rgba(0, 0, 0, 0.55), 0 2px 3px rgba(0, 0, 0, 0.40), 0 10px 24px rgba(0, 0, 0, 0.45); }
            .high-contrast scrolledwindow.paint-taboret-wood, .high-contrast .paint-tray, .high-contrast .paint-palette { background: black; box-shadow: none; border: 1px solid white; }
            .high-contrast .paint-settings label, .high-contrast .paint-palette label, .high-contrast .paint-palette button.flat { color: white; text-shadow: none; }
            .high-contrast .paint-palette label.paint-hex { background: black; color: white; }
            .high-contrast .paint-tray button.paint-tool label { color: white; }
            .high-contrast .paint-tray button.paint-tool:checked label { color: #FFD700; }
            .high-contrast .paint-desk { background: black; }
            .high-contrast .paint-canvas { box-shadow: 0 0 0 1px white; }
            .high-contrast .paint-tray button.paint-tool, .high-contrast .paint-settings button, .high-contrast .paint-settings spinbutton,
            .high-contrast .paint-settings dropdown > button { background: black; color: white; box-shadow: none; border: 1px solid white; }
            .high-contrast .paint-settings spinbutton > text, .high-contrast .paint-settings button label { color: white; }
            .high-contrast .paint-tray button.paint-tool:checked { background-image: none; border: 2px solid #FFD700; box-shadow: none; transform: none; }
        """);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), p, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 2);
    }

    private void select_tool (Tool selected) {
        if (tool != selected) {
            if (tool == Tool.SHAPES) commit_shape_points ();
            clear_selection ();
            if (tool != Tool.PICKER && tool != Tool.ZOOM) previous_tool = tool;
        }
        tool = selected;
        tool_label.label = TOOL_NAMES[(int) tool];
        tool_hint.visible = tool == Tool.PICKER || tool == Tool.ZOOM;
        if (tool == Tool.PICKER) tool_hint.label = "Click for colour 1. Right-click for colour 2.";
        if (tool == Tool.ZOOM) tool_hint.label = "Click to zoom in. Right-click to zoom out.";
        tools[(int) tool].add_css_class ("on");
        bool selecting = tool == Tool.SELECT || tool == Tool.FREE;
        width_control.visible = tool == Tool.BRUSH || tool == Tool.ERASER || is_shape ();
        brushes.visible = tool == Tool.BRUSH;
        shapes.visible = tool == Tool.SHAPES;
        smooth.visible = is_shape ();
        crop_button.visible = selecting;
        transparent.visible = selecting;
        fill_mode.visible = is_shape () && tool != Tool.LINE;
        canvas.set_cursor_from_name (tool == Tool.TEXT ? "text" : tool == Tool.ZOOM ? "zoom-in" : "crosshair");
        canvas.queue_draw ();
        tools[(int) tool].grab_focus ();
    }

    private bool is_shape () {
        return tool == Tool.LINE || tool == Tool.RECTANGLE || tool == Tool.ELLIPSE || tool == Tool.SHAPES;
    }

    private void begin_drag (uint button, double x, double y) {
        if (button != 1 && button != 3) return;
        start_x = x / zoom;
        last_x = start_x;
        start_y = y / zoom;
        last_y = start_y;
        int colour_index = button == 3 ? 1 : 0;
        if (start_x >= image.get_width () || start_y >= image.get_height ()) {
            if (button == 1 && start_x >= image.get_width () && start_y >= image.get_height ()) {
                clear_selection ();
                resize_canvas = true;
                dragging = true;
            }
            return;
        }
        if (tool == Tool.SELECT || tool == Tool.FREE) {
            begin_selection ();
            return;
        }
        if (tool == Tool.ZOOM) {
            zoom_at (zoom * (button == 1 ? 1.25 : 0.8), start_x, start_y);
            return;
        }
        if (tool == Tool.TEXT) {
            dragging = true;
            return;
        }
        if (tool == Tool.FILL) {
            flood_fill ((int) start_x, (int) start_y, colours[colour_index].rgba);
            return;
        }
        if (tool == Tool.PICKER) {
            var picked = PaintDocument.sample (image, (int) start_x, (int) start_y);
            if (picked != null) colours[colour_index].rgba = picked;
            tools[(int) previous_tool].active = true;
            return;
        }
        clear_selection (tool != Tool.SHAPES);
        if (tool != Tool.SHAPES || points.length == 0) {
            ink = colours[tool == Tool.ERASER ? 1 : colour_index].rgba;
            secondary_ink = colours[1 - colour_index].rgba;
        }
        dragging = true;
        if (!is_shape ()) {
            checkpoint ();
            if (tool == Tool.BRUSH && brushes.selected == 4)
                stroke_overlay = new Cairo.ImageSurface (Cairo.Format.ARGB32, image.get_width (), image.get_height ());
            draw_mark (new Cairo.Context (stroke_overlay ?? image), start_x, start_y, start_x + 0.01, start_y);
            canvas.queue_draw ();
        }
    }

    private void update_drag (double x, double y) {
        if (!dragging) return;
        if (resize_canvas) {
            last_x = x;
            last_y = y;
        } else if (tool == Tool.SELECT || tool == Tool.FREE) {
            update_selection (x, y);
        } else if (!is_shape () && tool != Tool.TEXT) {
            draw_mark (new Cairo.Context (stroke_overlay ?? image), last_x, last_y, x, y);
        }
        last_x = x;
        last_y = y;
        canvas.queue_draw ();
    }

    private void finish_drag (double x, double y) {
        if (!dragging) return;
        update_drag (x, y);
        dragging = false;
        if (tool == Tool.FREE && !resize_canvas && !move_selection && !resize_selection && points.length < 3)
            clear_selection ();
        if (resize_canvas) {
            resize_canvas = false;
            resize_image (rounded (x).clamp (1, 16384), rounded (y).clamp (1, 16384), false, 0, 0);
        } else if (tool == Tool.TEXT) {
            text_dialog (double.min (start_x, x), double.min (start_y, y), (x - start_x).abs ());
        } else if (tool == Tool.SHAPES && shapes.selected <= 2 && shapes.selected != 1) {
            finish_shape_gesture (x, y);
        } else if (is_shape ()) {
            checkpoint ();
            draw_mark (new Cairo.Context (image), start_x, start_y, x, y);
        }
        if (stroke_overlay != null) {
            var cr = new Cairo.Context (image);
            cr.set_source_surface (stroke_overlay, 0, 0);
            cr.paint_with_alpha (0.42);
            stroke_overlay = null;
        }
        refresh ();
    }

    private void update_selection (double x, double y) {
        if (move_selection || resize_selection) {
            int dx = rounded (x - start_x);
            int dy = rounded (y - start_y);
            if (!selection_drag_changed) {
                if (dx == 0 && dy == 0) return;
                if (floating == null) lift_selection (move_selection && copy_on_drag);
                else checkpoint ();
                selection_drag_changed = true;
            }
            selection = drag_rect;
            if (resize_selection) {
                selection.width = (drag_rect.width + dx).clamp (1, image.get_width () - drag_rect.x);
                selection.height = (drag_rect.height + dy).clamp (1, image.get_height () - drag_rect.y);
                if ((modifiers & Gdk.ModifierType.SHIFT_MASK) != 0)
                    selection.height = rounded (selection.width * (double) drag_rect.height / drag_rect.width)
                        .clamp (1, image.get_height () - drag_rect.y);
            } else {
                selection.x = (drag_rect.x + dx).clamp (0, int.max (0, image.get_width () - drag_rect.width));
                selection.y = (drag_rect.y + dy).clamp (0, int.max (0, image.get_height () - drag_rect.height));
            }
            update_selection_status ();
            return;
        }
        if (tool == Tool.FREE && ((x - last_x).abs () + (y - last_y).abs () >= 0.5)) append_point (x, y);
        int left = ((int) Math.floor (double.min (start_x, x))).clamp (0, image.get_width ());
        int top = ((int) Math.floor (double.min (start_y, y))).clamp (0, image.get_height ());
        int right = ((int) Math.ceil (double.max (start_x, x))).clamp (0, image.get_width ());
        int bottom = ((int) Math.ceil (double.max (start_y, y))).clamp (0, image.get_height ());
        if (tool == Tool.FREE) {
            for (uint i = 0; i < points.length; i++) {
                var point = points.index (i);
                left = int.min (left, ((int) Math.floor (point.x)).clamp (0, image.get_width ()));
                top = int.min (top, ((int) Math.floor (point.y)).clamp (0, image.get_height ()));
                right = int.max (right, ((int) Math.ceil (point.x)).clamp (0, image.get_width ()));
                bottom = int.max (bottom, ((int) Math.ceil (point.y)).clamp (0, image.get_height ()));
            }
        }
        selection = { left, top, right - left, bottom - top };
        update_selection_status ();
    }

    private void draw_selection (Cairo.Context cr) {
        cr.save ();
        cr.set_line_width (1 / zoom);
        selection_path (cr);
        cr.set_source_rgb (0, 0, 0);
        cr.stroke_preserve ();
        cr.set_dash ({ 4 / zoom, 4 / zoom }, 0);
        cr.set_source_rgb (1, 1, 1);
        cr.stroke ();
        cr.rectangle (selection.x + selection.width - 4 / zoom, selection.y + selection.height - 4 / zoom, 8 / zoom, 8 / zoom);
        cr.fill ();
        cr.restore ();
    }

    private void clear_selection (bool clear_points = true) {
        flush_floating ();
        selection = {};
        if (clear_points) points.set_size (0);
        update_selection_status ();
    }

    private void crop () {
        if (selection.width <= 0 || selection.height <= 0) return;
        flush_floating ();
        checkpoint ();
        var cropped = new Cairo.ImageSurface (Cairo.Format.ARGB32, selection.width, selection.height);
        var cr = new Cairo.Context (cropped);
        cr.set_source_surface (image, -selection.x, -selection.y);
        cr.paint ();
        image = cropped;
        clear_selection (false);
        refresh ();
    }

    private int rounded (double coordinate) {
        return (int) Math.round (coordinate);
    }

    private bool has_selection () {
        return selection.width > 0 && selection.height > 0;
    }

    private bool near_grip (double x, double y, int right, int bottom) {
        return (x - right).abs () <= 9 / zoom && (y - bottom).abs () <= 9 / zoom;
    }

    private void begin_selection () {
        move_selection = false;
        resize_selection = false;
        selection_drag_changed = false;
        copy_on_drag = (modifiers & Gdk.ModifierType.CONTROL_MASK) != 0;
        if (has_selection ()) {
            resize_selection = near_grip (start_x, start_y, selection.x + selection.width, selection.y + selection.height);
            move_selection = !resize_selection && start_x >= selection.x && start_y >= selection.y
                && start_x < selection.x + selection.width && start_y < selection.y + selection.height;
        }
        if (move_selection || resize_selection) drag_rect = selection;
        else {
            clear_selection ();
            if (tool == Tool.FREE) append_point (start_x, start_y);
        }
        dragging = true;
    }

    private void append_point (double x, double y) {
        Graphene.Point point = { (float) x, (float) y };
        points.append_val (point);
    }

    private void trace_polygon (Cairo.Context cr, bool close) {
        for (uint i = 0; i < points.length; i++) {
            var point = points.index (i);
            if (i == 0) cr.move_to (point.x, point.y);
            else cr.line_to (point.x, point.y);
        }
        if (close) cr.close_path ();
    }

    private void selection_path (Cairo.Context cr) {
        if (tool == Tool.FREE && points.length >= 3 && floating == null) trace_polygon (cr, true);
        else cr.rectangle (selection.x, selection.y, selection.width, selection.height);
    }

    private Cairo.ImageSurface selection_pixels () {
        if (floating != null) {
            if (floating.get_width () == selection.width && floating.get_height () == selection.height) return floating;
            var resized = new Cairo.ImageSurface (Cairo.Format.ARGB32, selection.width, selection.height);
            var resize_cr = new Cairo.Context (resized);
            resize_cr.scale ((double) selection.width / floating.get_width (),
                (double) selection.height / floating.get_height ());
            resize_cr.set_source_surface (floating, 0, 0);
            resize_cr.paint ();
            return resized;
        }
        var pixels = new Cairo.ImageSurface (Cairo.Format.ARGB32, selection.width, selection.height);
        var cr = new Cairo.Context (pixels);
        cr.translate (-selection.x, -selection.y);
        selection_path (cr);
        cr.clip ();
        cr.set_source_surface (image, 0, 0);
        cr.paint ();
        return pixels;
    }

    private Cairo.ImageSurface keyed_pixels (Cairo.ImageSurface source) {
        if (!transparent.active) return source;
        var keyed = new Cairo.ImageSurface (Cairo.Format.ARGB32, source.get_width (), source.get_height ());
        var cr = new Cairo.Context (keyed);
        cr.set_source_surface (source, 0, 0);
        cr.paint ();
        keyed.flush ();
        uint32* pixels = (uint32*) keyed.get_data ();
        int stride = keyed.get_stride () / 4;
        var colour = colours[1].rgba;
        uint32 key = 0xff000000U | ((uint32) rounded (255 * colour.red) << 16)
            | ((uint32) rounded (255 * colour.green) << 8) | (uint32) rounded (255 * colour.blue);
        for (int y = 0; y < keyed.get_height (); y++) {
            for (int x = 0; x < keyed.get_width (); x++) {
                if (pixels[y * stride + x] == key) pixels[y * stride + x] = 0;
            }
        }
        keyed.mark_dirty ();
        return keyed;
    }

    private void lift_selection (bool copy = false) {
        if (floating != null) return;
        checkpoint ();
        var pixels = selection_pixels ();
        if (!copy) erase_selection ();
        floating = pixels;
        points.set_size (0);
    }

    private void draw_floating (Cairo.Context cr) {
        if (floating == null || !has_selection ()) return;
        var pixels = keyed_pixels (floating);
        cr.save ();
        cr.translate (selection.x, selection.y);
        cr.scale ((double) selection.width / pixels.get_width (), (double) selection.height / pixels.get_height ());
        cr.set_source_surface (pixels, 0, 0);
        cr.rectangle (0, 0, pixels.get_width (), pixels.get_height ());
        cr.fill ();
        cr.restore ();
    }

    private void flush_floating () {
        if (floating == null) return;
        draw_floating (new Cairo.Context (image));
        floating = null;
    }

    private void erase_selection () {
        var cr = new Cairo.Context (image);
        cr.set_operator (Cairo.Operator.SOURCE);
        Gdk.cairo_set_source_rgba (cr, colours[1].rgba);
        selection_path (cr);
        cr.fill ();
    }

    private void delete_selection () {
        if (!has_selection ()) return;
        checkpoint ();
        if (floating == null) erase_selection ();
        floating = null;
        clear_selection ();
        refresh ();
    }

    private bool copy_selection () {
        if (!has_selection ()) return false;
        var pixels = new Cairo.ImageSurface (Cairo.Format.ARGB32, selection.width, selection.height);
        var cr = new Cairo.Context (pixels);
        var selected = keyed_pixels (selection_pixels ());
        cr.scale ((double) selection.width / selected.get_width (), (double) selection.height / selected.get_height ());
        cr.set_source_surface (selected, 0, 0);
        cr.paint ();
        var bitmap = Gdk.pixbuf_get_from_surface (pixels, 0, 0, selection.width, selection.height);
        if (bitmap == null) return false;
        get_clipboard ().set_texture (Gdk.Texture.for_pixbuf (bitmap));
        return true;
    }

    private async void paste_clipboard () {
        try {
            var texture = yield get_clipboard ().read_texture_async (null);
            if (texture != null) {
                var bitmap = Gdk.pixbuf_get_from_texture (texture);
                if (bitmap != null) paste_pixels (bitmap);
            }
        } catch (Error error) {
            message ("Could not paste the image", error.message);
        }
    }

    private void paste_pixels (Gdk.Pixbuf bitmap) {
        commit_shape_points ();
        var content = new Cairo.ImageSurface (Cairo.Format.ARGB32, bitmap.width, bitmap.height);
        if (content.status () != Cairo.Status.SUCCESS) {
            message ("Could not paste the image", "The image is too large.");
            return;
        }
        clear_selection ();
        if (bitmap.width > image.get_width () || bitmap.height > image.get_height ()) {
            var expanded = new Cairo.ImageSurface (Cairo.Format.ARGB32,
                int.max (bitmap.width, image.get_width ()), int.max (bitmap.height, image.get_height ()));
            if (expanded.status () != Cairo.Status.SUCCESS) {
                message ("Could not paste the image", "The expanded canvas is too large.");
                return;
            }
            checkpoint ();
            var expand_cr = new Cairo.Context (expanded);
            Gdk.cairo_set_source_rgba (expand_cr, colours[1].rgba);
            expand_cr.paint ();
            PaintDocument.copy_pixels (expand_cr, image);
            image = expanded;
        } else checkpoint ();
        var cr = new Cairo.Context (content);
        Gdk.cairo_set_source_pixbuf (cr, bitmap, 0, 0);
        cr.paint ();
        tools[(int) Tool.SELECT].active = true;
        floating = content;
        selection = { 0, 0, bitmap.width, bitmap.height };
        refresh ();
    }

    private void draw_grid (Cairo.Context cr) {
        cr.save ();
        cr.set_line_width (0.5 / zoom);
        cr.set_source_rgba (0.5, 0.5, 0.5, 0.55);
        double left, top, right, bottom;
        cr.clip_extents (out left, out top, out right, out bottom);
        for (int x = int.max (1, (int) left); x < int.min (image.get_width (), (int) Math.ceil (right)); x++) {
            cr.move_to (x, 0);
            cr.line_to (x, image.get_height ());
        }
        for (int y = int.max (1, (int) top); y < int.min (image.get_height (), (int) Math.ceil (bottom)); y++) {
            cr.move_to (0, y);
            cr.line_to (image.get_width (), y);
        }
        cr.stroke ();
        cr.restore ();
    }

    private void draw_canvas_grip (Cairo.Context cr) {
        cr.save ();
        cr.set_source_rgb (0.55, 0.55, 0.55);
        cr.rectangle (image.get_width (), image.get_height (), 7 / zoom, 7 / zoom);
        cr.fill ();
        if (resize_canvas) {
            cr.set_line_width (1 / zoom);
            cr.rectangle (0, 0, double.max (1, last_x), double.max (1, last_y));
            cr.stroke ();
        }
        cr.restore ();
    }

    private void zoom_at (double requested, double x, double y) {
        var horizontal = scroller.hadjustment;
        var vertical = scroller.vadjustment;
        double old_zoom = zoom;
        double left = horizontal.value;
        double top = vertical.value;
        set_zoom (requested);
        Timeout.add (25, () => {
            if (zoom == requested.clamp (0.125, 8)) {
                horizontal.value = left + x * (zoom - old_zoom);
                vertical.value = top + y * (zoom - old_zoom);
            }
            return Source.REMOVE;
        });
    }

    private void dimensions_dialog (bool scale) {
        var area = scale && has_selection () ? selection : Gdk.Rectangle () {
            width = image.get_width (), height = image.get_height ()
        };
        var dialog = new Gtk.Dialog.with_buttons (scale ? "Resize and skew" : "Canvas size", this,
            Gtk.DialogFlags.MODAL, "Apply", Gtk.ResponseType.ACCEPT, "Cancel", Gtk.ResponseType.CANCEL);
        dialog.set_default_response (Gtk.ResponseType.ACCEPT);
        var box = dialog.get_content_area ();
        var width = new Gtk.SpinButton.with_range (1, 16384, 1);
        var height = new Gtk.SpinButton.with_range (1, 16384, 1);
        var horizontal = new Gtk.SpinButton.with_range (-89, 89, 1);
        var vertical = new Gtk.SpinButton.with_range (-89, 89, 1);
        var percent = new Gtk.CheckButton.with_label ("Use percentages");
        var preserve_ratio = new Gtk.CheckButton.with_label ("Maintain aspect ratio");
        horizontal.value = 0;
        vertical.value = 0;
        width.value = area.width;
        height.value = area.height;
        var width_label = new Gtk.Label ("Width (px)");
        var height_label = new Gtk.Label ("Height (px)");
        foreach (var row in new Gtk.Widget[] { dimension_row (width_label, width), dimension_row (height_label, height) })
            box.append (row);
        bool syncing = false;
        width.value_changed.connect (() => {
            if (syncing || !preserve_ratio.active) return;
            syncing = true;
            height.value = width.value * (percent.active ? 1 : (double) area.height / area.width);
            syncing = false;
        });
        height.value_changed.connect (() => {
            if (syncing || !preserve_ratio.active) return;
            syncing = true;
            width.value = height.value * (percent.active ? 1 : (double) area.width / area.height);
            syncing = false;
        });
        if (scale) {
            box.append (Utility.form_row ("Horizontal skew (°)", horizontal));
            box.append (Utility.form_row ("Vertical skew (°)", vertical));
            box.append (percent);
            percent.toggled.connect (() => {
                syncing = true;
                width.value = percent.active ? 100 : area.width;
                height.value = percent.active ? 100 : area.height;
                width_label.label = percent.active ? "Width (%)" : "Width (px)";
                height_label.label = percent.active ? "Height (%)" : "Height (px)";
                syncing = false;
            });
        }
        box.append (preserve_ratio);
        dialog.response.connect ((response) => {
            if (response == Gtk.ResponseType.ACCEPT) {
                width.update ();
                height.update ();
                horizontal.update ();
                vertical.update ();
                int w = percent.active ? rounded (area.width * width.value / 100) : width.get_value_as_int ();
                int h = percent.active ? rounded (area.height * height.value / 100) : height.get_value_as_int ();
                resize_image (int.max (1, w), int.max (1, h), scale, horizontal.value, vertical.value);
            }
            dialog.destroy ();
        });
        dialog.present ();
    }

    private Gtk.Box dimension_row (Gtk.Label label, Gtk.SpinButton spin) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        label.xalign = 0;
        label.hexpand = true;
        label.set_mnemonic_widget (spin);
        row.append (label);
        row.append (spin);
        return row;
    }

    private void resize_image (int width, int height, bool scale, double horizontal, double vertical) {
        bool selected = scale && has_selection ();
        var source = selected ? selection_pixels () : image;
        double sx = scale ? Math.tan (horizontal * Math.PI / 180) : 0;
        double sy = scale ? Math.tan (vertical * Math.PI / 180) : 0;
        double bounds_w = width + Math.ceil ((sx * height).abs ());
        double bounds_h = height + Math.ceil ((sy * width).abs ());
        if (bounds_w > 16384 || bounds_h > 16384) {
            message ("Image is too large", "Use dimensions and skew that keep both sides at or below 16,384 px.");
            return;
        }
        int output_w = (int) bounds_w;
        int output_h = (int) bounds_h;
        if (sx == 0 && sy == 0 && output_w == source.get_width () && output_h == source.get_height ()) return;
        var result = new Cairo.ImageSurface (Cairo.Format.ARGB32, output_w, output_h);
        if (result.status () != Cairo.Status.SUCCESS) return;
        if (selected && floating == null) lift_selection ();
        else if (selected) checkpoint ();
        else {
            clear_selection ();
            checkpoint ();
        }
        var cr = new Cairo.Context (result);
        if (!selected) {
            Gdk.cairo_set_source_rgba (cr, colours[1].rgba);
            cr.paint ();
        }
        if (scale) {
            var matrix = Cairo.Matrix (1, sy, sx, 1, double.max (0, -sx * height), double.max (0, -sy * width));
            cr.transform (matrix);
            cr.scale ((double) width / source.get_width (), (double) height / source.get_height ());
        }
        PaintDocument.copy_pixels (cr, source);
        if (selected) {
            floating = result;
            selection.width = output_w;
            selection.height = output_h;
        } else image = result;
        refresh ();
    }

    private void transform_image (int operation) {
        bool selected = has_selection ();
        var source = selected ? selection_pixels () : image;
        int width = source.get_width ();
        int height = source.get_height ();
        bool quarter = operation == 1 || operation == 3;
        var result = new Cairo.ImageSurface (Cairo.Format.ARGB32, quarter ? height : width, quarter ? width : height);
        if (result.status () != Cairo.Status.SUCCESS) return;
        var cr = new Cairo.Context (result);
        switch (operation) {
        case 1: cr.translate (height, 0); cr.rotate (Math.PI / 2); break;
        case 2: cr.translate (width, height); cr.rotate (Math.PI); break;
        case 3: cr.translate (0, width); cr.rotate (-Math.PI / 2); break;
        case 4: cr.translate (width, 0); cr.scale (-1, 1); break;
        case 5: cr.translate (0, height); cr.scale (1, -1); break;
        }
        cr.set_source_surface (source, 0, 0);
        cr.paint ();
        if (selected) {
            if (floating == null) lift_selection (); else checkpoint ();
            floating = result;
            selection.width = result.get_width ();
            selection.height = result.get_height ();
        } else {
            checkpoint ();
            image = result;
        }
        refresh ();
    }

    private void clear_image () {
        clear_selection ();
        checkpoint ();
        var cr = new Cairo.Context (image);
        cr.set_operator (Cairo.Operator.SOURCE);
        Gdk.cairo_set_source_rgba (cr, colours[1].rgba);
        cr.paint ();
        refresh ();
    }

    private void text_dialog (double x, double y, double width) {
        var dialog = new Gtk.Dialog.with_buttons ("Add text", this, Gtk.DialogFlags.MODAL,
            "Add", Gtk.ResponseType.ACCEPT, "Cancel", Gtk.ResponseType.CANCEL);
        var box = dialog.get_content_area ();
        var font = new Gtk.FontButton.with_font ("Sans 16");
        var bold = new Gtk.CheckButton.with_label ("Bold");
        var italic = new Gtk.CheckButton.with_label ("Italic");
        var underline = new Gtk.CheckButton.with_label ("Underline");
        var opaque = new Gtk.CheckButton.with_label ("Opaque background");
        var text = new Gtk.TextView ();
        text.wrap_mode = Gtk.WrapMode.WORD_CHAR;
        text.update_property (Gtk.AccessibleProperty.LABEL, "Text to draw", -1);
        var scrolling = new Gtk.ScrolledWindow ();
        scrolling.set_size_request (380, 130);
        scrolling.child = text;
        box.append (Utility.form_row ("Font", font));
        var styles = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        styles.append (bold);
        styles.append (italic);
        styles.append (underline);
        styles.append (opaque);
        box.append (styles);
        box.append (scrolling);
        dialog.response.connect ((response) => {
            if (response == Gtk.ResponseType.ACCEPT && text.buffer.text.length > 0) {
                checkpoint ();
                var cr = new Cairo.Context (image);
                var layout = Pango.cairo_create_layout (cr);
                var description = font.get_font_desc ();
                if (bold.active) description.set_weight (Pango.Weight.BOLD);
                if (italic.active) description.set_style (Pango.Style.ITALIC);
                layout.set_font_description (description);
                layout.set_text (text.buffer.text, -1);
                if (width > 4) {
                    layout.set_width ((int) (width * Pango.SCALE));
                    layout.set_wrap (Pango.WrapMode.WORD_CHAR);
                }
                if (underline.active) {
                    var attributes = new Pango.AttrList ();
                    attributes.insert (Pango.attr_underline_new (Pango.Underline.SINGLE));
                    layout.set_attributes (attributes);
                }
                if (opaque.active) {
                    int w, h;
                    layout.get_pixel_size (out w, out h);
                    Gdk.cairo_set_source_rgba (cr, colours[1].rgba);
                    cr.rectangle (x, y, w, h);
                    cr.fill ();
                }
                Gdk.cairo_set_source_rgba (cr, colours[0].rgba);
                cr.move_to (x, y);
                Pango.cairo_show_layout (cr, layout);
                refresh ();
            }
            dialog.destroy ();
        });
        dialog.set_focus (text);
        dialog.present ();
    }

    private void finish_shape_gesture (double x, double y) {
        if (shapes.selected == 2) {
            if (points.length >= 3) {
                var first = points.index (0);
                if (Math.hypot (x - first.x, y - first.y) <= 8 / zoom) {
                    commit_shape_points ();
                    return;
                }
            }
            append_point (x, y);
        } else if (points.length == 0) {
            append_point (start_x, start_y);
            append_point (x, y);
        } else {
            append_point (x, y);
            if (points.length == 4) commit_shape_points ();
        }
    }

    private void draw_shape_points (Cairo.Context cr, bool commit = false) {
        if (tool != Tool.SHAPES || points.length == 0 || shapes.selected > 2 || shapes.selected == 1) return;
        cr.save ();
        cr.set_line_width (width_control.value);
        cr.set_line_join (Cairo.LineJoin.ROUND);
        cr.set_line_cap (Cairo.LineCap.ROUND);
        cr.set_antialias (smooth.active ? Cairo.Antialias.DEFAULT : Cairo.Antialias.NONE);
        bool curve = shapes.selected == 0;
        if (curve) {
            var start = points.index (0);
            var end = points.index (1);
            Graphene.Point pointer = { (float) last_x, (float) last_y };
            var first = points.length > 2 ? points.index (2) : (dragging ? pointer : start);
            var second = points.length > 3 ? points.index (3) : (dragging && points.length > 2 ? pointer : first);
            cr.move_to (start.x, start.y);
            cr.curve_to (first.x, first.y, second.x, second.y, end.x, end.y);
        } else {
            trace_polygon (cr, commit);
            if (!commit && dragging) cr.line_to (last_x, last_y);
        }
        paint_shape (cr, !curve && commit);
        cr.restore ();
    }

    private void commit_shape_points () {
        if (tool != Tool.SHAPES || points.length == 0) return;
        if ((shapes.selected == 0 && points.length >= 2) || (shapes.selected == 2 && points.length >= 3)) {
            checkpoint ();
            draw_shape_points (new Cairo.Context (image), true);
        }
        points.set_size (0);
        refresh ();
    }

    private void paint_shape (Cairo.Context cr, bool closed) {
        Gdk.cairo_set_source_rgba (cr, ink);
        if (closed && fill_mode.selected == 2) cr.fill ();
        else {
            if (closed && fill_mode.selected == 1) {
                Gdk.cairo_set_source_rgba (cr, secondary_ink);
                cr.fill_preserve ();
                Gdk.cairo_set_source_rgba (cr, ink);
            }
            cr.stroke ();
        }
    }

    private void gallery_path (Cairo.Context cr, double x, double y, double width, double height) {
        cr.save ();
        cr.translate (x, y);
        cr.scale (width, height);
        switch (shapes.selected) {
        case 1:
            cr.arc (0.85, 0.15, 0.15, -Math.PI / 2, 0);
            cr.arc (0.85, 0.85, 0.15, 0, Math.PI / 2);
            cr.arc (0.15, 0.85, 0.15, Math.PI / 2, Math.PI);
            cr.arc (0.15, 0.15, 0.15, Math.PI, Math.PI * 1.5);
            break;
        case 4: normalised_polygon (cr, {0, 0, 1, 1, 0, 1}); break;
        case 5: normalised_polygon (cr, {0.5, 0, 1, 0.5, 0.5, 1, 0, 0.5}); break;
        case 8: case 9: case 10: case 11:
            double angle = 0;
            if (shapes.selected == 9) angle = Math.PI;
            if (shapes.selected == 10) angle = -Math.PI / 2;
            if (shapes.selected == 11) angle = Math.PI / 2;
            cr.translate (0.5, 0.5);
            cr.rotate (angle);
            cr.translate (-0.5, -0.5);
            normalised_polygon (cr, {0, 0.3, 0.55, 0.3, 0.55, 0, 1, 0.5, 0.55, 1, 0.55, 0.7, 0, 0.7});
            break;
        case 15:
            cr.move_to (0.5, 0.95);
            cr.curve_to (0.3, 0.7, 0, 0.55, 0, 0.3);
            cr.curve_to (0, 0.02, 0.35, 0, 0.5, 0.24);
            cr.curve_to (0.65, 0, 1, 0.02, 1, 0.3);
            cr.curve_to (1, 0.55, 0.7, 0.7, 0.5, 0.95);
            break;
        case 16:
            normalised_polygon (cr, {0.55, 0, 0.17, 0.57, 0.47, 0.57, 0.38, 1, 0.86, 0.4, 0.57, 0.4, 0.74, 0});
            break;
        default:
            int count = 3;
            bool star = shapes.selected >= 12;
            if (shapes.selected == 6 || shapes.selected == 7) count = (int) shapes.selected - 1;
            if (star) count = 2 * ((int) shapes.selected - 8);
            for (int i = 0; i < count; i++) {
                double angle = -Math.PI / 2 + i * 2 * Math.PI / count;
                double radius = star && i % 2 != 0 ? 0.22 : 0.5;
                double px = 0.5 + radius * Math.cos (angle);
                double py = 0.5 + radius * Math.sin (angle);
                if (i == 0) cr.move_to (px, py);
                else cr.line_to (px, py);
            }
            break;
        }
        cr.close_path ();
        cr.restore ();
    }

    private void normalised_polygon (Cairo.Context cr, double[] vertices) {
        cr.move_to (vertices[0], vertices[1]);
        for (int i = 2; i < vertices.length; i += 2)
            cr.line_to (vertices[i], vertices[i + 1]);
    }

    private void draw_brush (Cairo.Context cr, double x, double y, double end_x, double end_y) {
        double size = tool == Tool.PENCIL ? 1 : width_control.value;
        uint style = tool == Tool.BRUSH ? brushes.selected : 0;
        if (tool == Tool.PENCIL) {
            cr.set_antialias (Cairo.Antialias.NONE);
            x = Math.floor (x) + 0.5;
            y = Math.floor (y) + 0.5;
            end_x = Math.floor (end_x) + 0.5;
            end_y = Math.floor (end_y) + 0.5;
        }
        cr.set_line_width (size);
        if (style == 1 || style == 2 || tool == Tool.ERASER) cr.set_line_cap (Cairo.LineCap.SQUARE);
        if (style == 1 || style == 2 || style == 3 || style == 5 || tool == Tool.ERASER) {
            int steps = int.max (1, (int) Math.ceil (Math.hypot (end_x - x, end_y - y) / double.max (1, size / 5)));
            for (int i = 0; i <= steps; i++) {
                double t = (double) i / steps;
                double px = x + t * (end_x - x);
                double py = y + t * (end_y - y);
                if (style == 3 || style == 5) {
                    int dots = style == 3 ? 12 : 7;
                    for (int j = 0; j < dots; j++) {
                        double angle = Random.next_double () * 2 * Math.PI;
                        double radius = Math.sqrt (Random.next_double ()) * size / 2;
                        cr.rectangle (px + radius * Math.cos (angle), py + radius * Math.sin (angle), 1, 1);
                    }
                    cr.fill ();
                } else if (style == 2) {
                    cr.save ();
                    cr.translate (px, py);
                    cr.rotate (-Math.PI / 4);
                    cr.rectangle (-size / 2, -size / 8, size, size / 4);
                    cr.fill ();
                    cr.restore ();
                } else {
                    cr.rectangle (px - size / 2, py - size / 2, size, size);
                    cr.fill ();
                }
            }
        } else {
            cr.arc (x, y, size / 2, 0, 2 * Math.PI);
            cr.fill ();
            cr.move_to (x, y);
            cr.line_to (end_x, end_y);
            cr.stroke ();
        }
    }

    private void draw_mark (Cairo.Context cr, double x, double y, double end_x, double end_y) {
        cr.save ();
        Gdk.cairo_set_source_rgba (cr, ink);
        cr.set_line_cap (Cairo.LineCap.ROUND);
        cr.set_line_join (Cairo.LineJoin.ROUND);
        cr.set_line_width (width_control.value);
        if (!is_shape ()) {
            draw_brush (cr, x, y, end_x, end_y);
            cr.restore ();
            return;
        }
        cr.set_antialias (smooth.active ? Cairo.Antialias.DEFAULT : Cairo.Antialias.NONE);
        double w = (end_x - x).abs ();
        double h = (end_y - y).abs ();
        if ((modifiers & Gdk.ModifierType.SHIFT_MASK) != 0) {
            if (tool == Tool.LINE || (tool == Tool.SHAPES && shapes.selected == 0)) {
                double angle = Math.round (Math.atan2 (end_y - y, end_x - x) / (Math.PI / 4)) * Math.PI / 4;
                double length = Math.hypot (w, h);
                end_x = x + length * Math.cos (angle);
                end_y = y + length * Math.sin (angle);
            } else {
                w = double.max (w, h);
                h = w;
                end_x = x + (end_x < x ? -w : w);
                end_y = y + (end_y < y ? -h : h);
            }
        }
        bool closed = false;
        if (tool == Tool.RECTANGLE) {
            cr.rectangle (double.min (x, end_x), double.min (y, end_y), w, h);
            closed = true;
        } else if (tool == Tool.ELLIPSE && w > 0 && h > 0) {
            cr.save ();
            cr.translate ((x + end_x) / 2, (y + end_y) / 2);
            cr.scale (w / 2, h / 2);
            cr.arc (0, 0, 1, 0, 2 * Math.PI);
            cr.restore ();
            closed = true;
        } else if (tool == Tool.SHAPES && shapes.selected != 0 && shapes.selected != 2 && w > 0 && h > 0) {
            gallery_path (cr, double.min (x, end_x), double.min (y, end_y), w, h);
            closed = true;
        } else {
            cr.move_to (x, y);
            cr.line_to (end_x, end_y);
        }
        paint_shape (cr, closed);
        cr.restore ();
    }

    // Cairo ARGB32 pixels are native-endian words with premultiplied channels.
    private void flood_fill (int x, int y, Gdk.RGBA colour) {
        int w = image.get_width ();
        int h = image.get_height ();
        if (x < 0 || y < 0 || x >= w || y >= h) return;
        image.flush ();
        uint32* pixels = (uint32*) image.get_data ();
        int stride = image.get_stride () / 4;
        uint32 target = pixels[y * stride + x];
        uint32 replacement = 0xff000000U | ((uint32) Math.round (255 * colour.red) << 16)
            | ((uint32) Math.round (255 * colour.green) << 8) | (uint32) Math.round (255 * colour.blue);
        if (target == replacement) return;
        checkpoint ();
        clear_selection ();
        var pending = new GLib.Array<int> ();
        int first = y * stride + x;
        pending.append_val (first);
        while (pending.length > 0) {
            int seed = pending.index (pending.length - 1);
            pending.set_size (pending.length - 1);
            if (pixels[seed] != target) continue;
            int row = seed / stride;
            int left = seed % stride;
            int right = left;
            while (left > 0 && pixels[row * stride + left - 1] == target) left--;
            while (right + 1 < w && pixels[row * stride + right + 1] == target) right++;
            for (int i = left; i <= right; i++) pixels[row * stride + i] = replacement;
            for (int dy = -1; dy <= 1; dy += 2) {
                int neighbour = row + dy;
                if (neighbour < 0 || neighbour >= h) continue;
                bool in_span = false;
                for (int i = left; i <= right; i++) {
                    int offset = neighbour * stride + i;
                    bool matches = pixels[offset] == target;
                    if (matches && !in_span) pending.append_val (offset);
                    in_span = matches;
                }
            }
        }
        image.mark_dirty ();
        refresh ();
    }

    private void invert_colours () {
        bool selected = has_selection ();
        if (selected && floating == null) lift_selection ();
        else checkpoint ();
        var surface = selected ? selection_pixels () : image;
        surface.flush ();
        uint32* pixels = (uint32*) surface.get_data ();
        int stride = surface.get_stride () / 4;
        for (int y = 0; y < surface.get_height (); y++) {
            for (int x = 0; x < surface.get_width (); x++) {
                uint32 pixel = pixels[y * stride + x];
                uint32 alpha = pixel >> 24;
                uint32 red = alpha - ((pixel >> 16) & 255);
                uint32 green = alpha - ((pixel >> 8) & 255);
                uint32 blue = alpha - (pixel & 255);
                pixels[y * stride + x] = (alpha << 24) | (red << 16) | (green << 8) | blue;
            }
        }
        surface.mark_dirty ();
        if (selected) floating = surface;
        refresh ();
    }

    private void reset_background () {
        var cr = new Cairo.Context (image);
        cr.set_source_rgb (1, 1, 1);
        cr.paint ();
    }

    private Cairo.ImageSurface copy_image () {
        var copy = new Cairo.ImageSurface (Cairo.Format.ARGB32, image.get_width (), image.get_height ());
        var cr = new Cairo.Context (copy);
        cr.set_source_surface (image, 0, 0);
        cr.paint ();
        draw_floating (cr);
        return copy;
    }

    private void checkpoint () {
        undo_stack.push (copy_image (), !modified);
        redo_stack.clear ();
        modified = true;
    }

    private void restore (PaintHistory from, PaintHistory to) {
        if (tool == Tool.SHAPES && points.length > 0) {
            points.set_size (0);
            refresh ();
            return;
        }
        if (!from.available) return;
        flush_floating ();
        to.push (image, !modified);
        bool clean;
        floating = null;
        image = from.pop (out clean);
        modified = !clean;
        clear_selection ();
        refresh ();
    }

    private void new_image () {
        image = new Cairo.ImageSurface (Cairo.Format.ARGB32, image.get_width (), image.get_height ());
        reset_background ();
        set_document (null);
    }

    private void set_document (File? target) {
        file = target;
        floating = null;
        clear_selection (false);
        undo_stack.clear ();
        redo_stack.clear ();
        modified = false;
        set_zoom (1);
    }

    public void open_path (string path) {
        confirm_discard (() => {
            try {
                var pixels = new Gdk.Pixbuf.from_file (path);
                var opened = new Cairo.ImageSurface (Cairo.Format.ARGB32, pixels.width, pixels.height);
                if (opened.status () != Cairo.Status.SUCCESS) {
                    message ("Could not open the image", "The image is too large.");
                    return;
                }
                var cr = new Cairo.Context (opened);
                Gdk.cairo_set_source_pixbuf (cr, pixels, 0, 0);
                cr.paint ();
                image = opened;
                set_document (File.new_for_path (path));
            } catch (Error error) {
                message ("Could not open the image", error.message);
            }
        });
    }

    private void choose_file (bool save, owned Action? after = null, bool paste = false) {
        var dialog = new Gtk.FileDialog ();
        if (save) {
            dialog.title = "Save image";
            dialog.initial_name = file != null ? file.get_basename () : "Untitled.png";
            var formats = new ListStore (typeof (Gtk.FileFilter));
            foreach (string ext in new string[] {"png", "jpeg", "bmp"}) {
                var format = new Gtk.FileFilter ();
                format.name = ext.up () + " image";
                format.add_suffix (ext);
                if (ext == "jpeg") format.add_suffix ("jpg");
                formats.append (format);
            }
            dialog.filters = formats;
            dialog.default_filter = (Gtk.FileFilter) formats.get_item (0);
            dialog.save.begin (this, null, (object, result) => {
                try {
                    var chosen = dialog.save.end (result);
                    var target = PaintDocument.save_target (chosen);
                    // The chooser only confirmed overwrites of the exact name it returned.
                    if (!target.equal (chosen) && target.query_exists ()) {
                        Crimson.ask.begin (this, "Replace %s?".printf (target.get_basename ()),
                            "A file with that name already exists.", { "Cancel", "Replace" }, 0, 1, true, (o, r) => {
                            if (Crimson.ask.end (r) == 1 && save_path (target) && after != null) after ();
                        });
                    } else if (save_path (target) && after != null) after ();
                } catch (Error error) { }
            });
        } else {
            dialog.title = paste ? "Paste from file" : "Open image";
            var filter = new Gtk.FileFilter ();
            filter.name = "Images";
            filter.add_pixbuf_formats ();
            var filters = new ListStore (typeof (Gtk.FileFilter));
            filters.append (filter);
            dialog.filters = filters;
            dialog.open.begin (this, null, (object, result) => {
                try {
                    var path = dialog.open.end (result).get_path ();
                    if (path == null) {
                        message ("Could not open the image", "Choose a file on this computer.");
                    } else if (paste) {
                        try {
                            paste_pixels (new Gdk.Pixbuf.from_file (path));
                        } catch (Error error) {
                            message ("Could not paste the image", error.message);
                        }
                    } else open_path (path);
                } catch (Error error) { }
            });
        }
    }

    private bool save_path (File target) {
        var path = target.get_path ();
        if (path == null) {
            message ("Could not save the image", "Choose a file on this computer.");
            return false;
        }
        var name = path.down ();
        string format;
        if (name.has_suffix (".jpg") || name.has_suffix (".jpeg")) format = "jpeg";
        else if (name.has_suffix (".bmp")) format = "bmp";
        else if (name.has_suffix (".png")) format = "png";
        else {
            message ("Could not save the image", "Use a .png, .jpg or .bmp file name.");
            return false;
        }
        commit_shape_points ();
        flush_floating ();
        try {
            var pixels = Gdk.pixbuf_get_from_surface (image, 0, 0, image.get_width (), image.get_height ());
            if (pixels == null) throw new IOError.FAILED ("The image could not be read.");
            uint8[] bytes;
            pixels.save_to_bufferv (out bytes, format, {}, {});
            target.replace_contents (bytes, null, false, FileCreateFlags.NONE, null);
            file = target;
            modified = false;
            undo_stack.forget_saved ();
            redo_stack.forget_saved ();
            refresh ();
            return true;
        } catch (Error error) {
            message ("Could not save the image", error.message);
            return false;
        }
    }

    private void confirm_discard (owned Action proceed) {
        commit_shape_points ();
        if (!modified) {
            proceed ();
            return;
        }
        if (save_prompt) return;
        save_prompt = true;
        var alert = new Gtk.AlertDialog ("Save changes?");
        alert.set_buttons ({ "Save", "Discard changes", "Cancel" });
        alert.default_button = 0;
        alert.cancel_button = 2;
        alert.choose.begin (this, null, (obj, result) => {
            save_prompt = false;
            try {
                int response = alert.choose.end (result);
                if (response == 1) proceed ();
                else if (response == 0) {
                    if (file == null) choose_file (true, (owned) proceed);
                    else if (save_path (file)) proceed ();
                }
            } catch (Error error) { }
        });
    }

    private void message (string title, string detail) {
        var alert = new Gtk.AlertDialog (title);
        alert.detail = detail;
        alert.show (this);
    }

    private void set_zoom (double requested) {
        zoom = requested.clamp (0.125, 8);
        refresh ();
    }

    private void fit () {
        double w = (scroller.get_width () - 40.0) / image.get_width ();
        double h = (scroller.get_height () - 40.0) / image.get_height ();
        set_zoom (double.min (w, h));
    }

    private void update_selection_status () {
        size_label.label = "%d × %d px".printf (image.get_width (), image.get_height ());
        bool has_selection = selection.width > 0 && selection.height > 0;
        crop_action.set_enabled (has_selection);
        delete_action.set_enabled (has_selection);
        cut_action.set_enabled (has_selection);
        copy_action.set_enabled (has_selection);
        if (cursor_position != "") size_label.label += "     " + cursor_position;
        if (has_selection)
            size_label.label += "     Selection %d × %d px".printf (selection.width, selection.height);
    }

    private void refresh () {
        canvas.content_width = (int) Math.ceil (image.get_width () * zoom) + 9;
        canvas.content_height = (int) Math.ceil (image.get_height () * zoom) + 9;
        zoom_label.label = "%.0f%%".printf (zoom * 100);
        changing_zoom = true;
        zoom_slider.set_value (Math.log2 (zoom));
        changing_zoom = false;
        title = "%s%s — Paint".printf (file == null ? "Untitled" : file.get_basename (), modified ? " •" : "");
        undo_action.set_enabled (undo_stack.available || (tool == Tool.SHAPES && points.length > 0));
        redo_action.set_enabled (redo_stack.available);
        update_selection_status ();
        canvas.queue_draw ();
    }

    // A file-free example for the shared GTK screenshot runner.
    private void draw_sample () {
        var cr = new Cairo.Context (image);
        var sky = new Cairo.Pattern.linear (0, 0, 0, 480);
        sky.add_color_stop_rgb (0, 0.22, 0.32, 0.43);
        sky.add_color_stop_rgb (1, 0.95, 0.69, 0.52);
        cr.set_source (sky);
        cr.paint ();
        cr.set_source_rgb (1, 0.83, 0.58);
        cr.arc (580, 145, 55, 0, 2 * Math.PI);
        cr.fill ();
        ridge (cr, { 298, 267, 280, 194, 249, 174, 250, 222, 278, 263, 296 }, 0.32, 0.35, 0.43);
        ridge (cr, { 342, 296, 313, 284, 314, 252, 235, 284, 272, 328, 315 }, 0.23, 0.29, 0.37);
        ridge (cr, { 378, 366, 343, 358, 385, 379, 354, 338, 350, 326, 344 }, 0.13, 0.20, 0.26);
        ridge (cr, { 416, 390, 410, 421, 426, 421, 414, 438, 425, 389, 386 }, 0.08, 0.14, 0.19);
    }

    private void ridge (Cairo.Context cr, int[] y, double r, double g, double b) {
        cr.set_source_rgb (r, g, b);
        cr.move_to (0, y[0]);
        for (int i = 1; i < y.length; i++) cr.line_to (800.0 * i / (y.length - 1), y[i]);
        cr.line_to (800, 480);
        cr.line_to (0, 480);
        cr.close_path ();
        cr.fill ();
    }
}

private class PaintHistory {
    private const int MAX_FRAMES = 60;
    private const int64 MAX_BYTES = 400 * 1024 * 1024;
    private int64 bytes = 0;
    private Cairo.ImageSurface[] frames = {};
    private bool[] saved_frames = {};
    public bool available { get { return frames.length > 0; } }

    public void push (Cairo.ImageSurface image, bool saved) {
        frames += image;
        saved_frames += saved;
        bytes += (int64) image.get_stride () * image.get_height ();
        while (frames.length > 1 && (frames.length > MAX_FRAMES || bytes > MAX_BYTES)) {
            bytes -= (int64) frames[0].get_stride () * frames[0].get_height ();
            frames = frames[1:frames.length];
            saved_frames = saved_frames[1:saved_frames.length];
        }
    }

    public Cairo.ImageSurface pop (out bool saved) {
        int last = frames.length - 1;
        var image = frames[last];
        saved = saved_frames[last];
        bytes -= (int64) image.get_stride () * image.get_height ();
        frames = frames[0:last];
        saved_frames = saved_frames[0:last];
        return image;
    }

    public void clear () {
        bytes = 0;
        frames = {};
        saved_frames = {};
    }

    public void forget_saved () {
        for (int i = 0; i < saved_frames.length; i++) saved_frames[i] = false;
    }
}

int main (string[] args) {
    return Utility.run ("org.redstaros.Paint", args, (app, sample) => new PaintWindow (app, sample));
}

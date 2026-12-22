// SPDX-License-Identifier: GPL-3.0-or-later
// Settings' pictures: the screens as they stand beside each other, the battery, the microphone's level and a mouse to
// try. Each shows what the controls beside it say, so nothing here is the only way to do or to read something.

private void round_box (Cairo.Context cr, double x, double y, double w, double h, double r) {
    r = double.min (r, double.min (w, h) / 2);
    cr.new_sub_path ();
    cr.arc (x + w - r, y + r, r, -Math.PI / 2, 0);
    cr.arc (x + w - r, y + h - r, r, 0, Math.PI / 2);
    cr.arc (x + r, y + h - r, r, Math.PI / 2, Math.PI);
    cr.arc (x + r, y + r, r, Math.PI, 3 * Math.PI / 2);
    cr.close_path ();
}

// High contrast: black with white edges, no light on anything, and yellow on what's chosen or on.
private bool settings_plain (Gtk.Widget from) {
    var root = from.get_root () as Gtk.Widget;
    return root != null && root.has_css_class ("high-contrast");
}

private Gdk.RGBA settings_colour (Gtk.Widget from, string name) {
    Gdk.RGBA found = { 1.0f, 0.843f, 0.0f, 1.0f };
    if (settings_plain (from)) return found;
    if (!from.get_style_context ().lookup_color (name, out found)) found = from.get_color ();
    return found;
}

/// The screens, to scale. One is chosen by a click, and any but the main one can be dragged to another side of it.
private class ScreensPicture : Gtk.DrawingArea {
    public ScreenInfo[] screens = {};
    public ScreenInfo? main_screen = null;
    public string chosen = "";
    public signal void picked (string name);
    public signal void put (string name, string side);

    private double zoom = 1;
    private double left;
    private double top;
    private string held = "";
    private double dx;
    private double dy;

    public ScreensPicture () {
        set_content_height (210);
        hexpand = true;
        add_css_class ("settings-stage");
        accessible_role = Gtk.AccessibleRole.IMG;
        set_draw_func (draw);
        var drag = new Gtk.GestureDrag ();
        drag.drag_begin.connect ((x, y) => {
            held = "";
            foreach (var s in screens) if (s.on && inside (s, x, y)) held = s.name;
            dx = dy = 0;
            if (held != "") picked (held);
        });
        drag.drag_update.connect ((x, y) => {
            if (held == "" || main_screen == null || held == main_screen.name) return;
            dx = x;
            dy = y;
            queue_draw ();
        });
        drag.drag_end.connect ((x, y) => {
            var name = held;
            held = "";
            string side = "";
            foreach (var s in screens)
                if (main_screen != null && s.name == name && name != main_screen.name && Math.fabs (x) + Math.fabs (y) > 12)
                    side = DisplayArrange.nearest_side (s, main_screen, (int) (x / zoom), (int) (y / zoom));
            dx = dy = 0;
            if (side != "") put (name, side);          // changes the list just looked through
            queue_draw ();
        });
        add_controller (drag);
    }

    private bool inside (ScreenInfo s, double x, double y) {
        double sx = left + s.x * zoom, sy = top + s.y * zoom;
        return x >= sx && y >= sy && x < sx + s.logical_width () * zoom && y < sy + s.logical_height () * zoom;
    }

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int width, int height) {
        int x0 = int.MAX, y0 = int.MAX, x1 = int.MIN, y1 = int.MIN;
        foreach (var s in screens) if (s.on) {
            x0 = int.min (x0, s.x);
            y0 = int.min (y0, s.y);
            x1 = int.max (x1, s.x + s.logical_width ());
            y1 = int.max (y1, s.y + s.logical_height ());
        }
        if (x1 <= x0 || y1 <= y0) return;
        if (held == "") {                  // the picture stays still under a screen being dragged
            zoom = double.min ((width - 48.0) / (x1 - x0), (height - 40.0) / (y1 - y0));
            left = (width - (x1 - x0) * zoom) / 2 - x0 * zoom;
            top = (height - (y1 - y0) * zoom) / 2 - y0 * zoom;
        }
        foreach (var s in screens) if (s.on && s.name != held) draw_screen (cr, s, 0, 0);
        foreach (var s in screens) if (s.on && s.name == held) draw_screen (cr, s, dx, dy);
    }

    private void draw_screen (Cairo.Context cr, ScreenInfo s, double by_x, double by_y) {
        double x = left + s.x * zoom + by_x + 2, y = top + s.y * zoom + by_y + 2;
        double w = s.logical_width () * zoom - 4, h = s.logical_height () * zoom - 4;
        bool on = s.name == chosen, plain = settings_plain (this);
        var accent = settings_colour (this, "accent");
        // the case, then the glass with the light on its upper half
        round_box (cr, x, y, w, h, 7);
        cr.set_source_rgb (0.05, 0.05, 0.06);
        cr.fill ();
        round_box (cr, x + 4, y + 4, w - 8, h - 8, 4);
        var glass = new Cairo.Pattern.linear (x, y, x + w * 0.4, y + h);
        glass.add_color_stop_rgb (0, 0.27, 0.27, 0.30);
        glass.add_color_stop_rgb (0.5, 0.17, 0.17, 0.19);
        glass.add_color_stop_rgb (1, 0.11, 0.11, 0.13);
        if (plain) cr.set_source_rgb (0, 0, 0);
        else cr.set_source (glass);
        cr.fill ();
        if (main_screen != null && s.name == main_screen.name) {        // the taskbar is on the main one
            cr.rectangle (x + 4, y + h - 13, w - 8, 9);
            cr.set_source_rgba (0, 0, 0, 0.55);
            cr.fill ();
            cr.arc (x + 12, y + h - 8.5, 2.5, 0, 2 * Math.PI);
            Gdk.cairo_set_source_rgba (cr, accent);
            cr.fill ();
        }
        round_box (cr, x + 0.5, y + 0.5, w - 1, h - 1, 7);
        if (on) Gdk.cairo_set_source_rgba (cr, accent);
        else cr.set_source_rgba (1, 1, 1, plain ? 1 : 0.22);
        cr.set_line_width (on ? 2 : 1);
        cr.stroke ();
        var words = create_pango_layout (s.description != "" ? s.description : s.name);
        words.set_width ((int) ((w - 20) * Pango.SCALE));
        words.set_ellipsize (Pango.EllipsizeMode.END);
        words.set_alignment (Pango.Alignment.CENTER);
        var bold = new Pango.AttrList ();
        bold.insert (Pango.attr_weight_new (Pango.Weight.SEMIBOLD));
        words.set_attributes (bold);
        int tw, th;
        words.get_pixel_size (out tw, out th);
        if (w < 40 || h < th + 10) return;
        cr.set_source_rgba (1, 1, 1, 0.95);
        cr.move_to (x + 10, y + (h - th) / 2);
        Pango.cairo_show_layout (cr, words);
    }
}

/// The battery: how full it is, and a bolt while it's charging.
private class BatteryPicture : Gtk.DrawingArea {
    private int percent;
    private bool charging;

    public BatteryPicture (int percent, bool charging) {
        this.percent = percent.clamp (0, 100);
        this.charging = charging;
        set_content_width (132);
        set_content_height (64);
        valign = Gtk.Align.CENTER;
        accessible_role = Gtk.AccessibleRole.PRESENTATION;
        set_draw_func (draw);
    }

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int width, int height) {
        double w = width - 10, h = height - 4;
        bool plain = settings_plain (this);
        round_box (cr, w + 1, h / 2 - 9 + 2, 7, 18, 3);
        cr.set_source_rgb (0.45, 0.45, 0.48);
        cr.fill ();
        round_box (cr, 1, 2, w, h, 12);
        cr.set_source_rgb (0.05, 0.05, 0.06);
        cr.fill_preserve ();
        if (plain) cr.set_source_rgb (1, 1, 1);
        else cr.set_source_rgba (0.6, 0.6, 0.64, 0.8);
        cr.set_line_width (1.5);
        cr.stroke ();
        double full = (w - 12) * percent / 100.0;
        if (percent > 0) {
            cr.save ();
            round_box (cr, 7, 8, w - 12, h - 12, 7);
            cr.clip ();
            cr.rectangle (7, 8, double.max (full, 4), h - 12);
            // the accent marks what's on, so the charge is chrome until it's time to plug in
            if (percent <= 20 && !charging) Gdk.cairo_set_source_rgba (cr, settings_colour (this, "warning"));
            else if (plain) cr.set_source_rgb (1, 1, 1);
            else cr.set_source_rgb (0.80, 0.81, 0.83);
            cr.fill ();
            var light = new Cairo.Pattern.linear (0, 8, 0, h - 4);
            light.add_color_stop_rgba (0, 1, 1, 1, 0.45);
            light.add_color_stop_rgba (0.45, 1, 1, 1, 0.05);
            light.add_color_stop_rgba (1, 0, 0, 0, 0.35);
            cr.rectangle (7, 8, double.max (full, 4), h - 12);
            cr.set_source (light);
            if (!plain) cr.fill ();
            cr.new_path ();
            cr.restore ();
        }
        if (!charging) return;
        double x = w / 2 + 1, y = h / 2 + 2;
        cr.move_to (x + 4, y - 17);
        cr.line_to (x - 10, y + 3);
        cr.line_to (x - 1, y + 3);
        cr.line_to (x - 4, y + 17);
        cr.line_to (x + 10, y - 4);
        cr.line_to (x + 1, y - 4);
        cr.close_path ();
        cr.set_source_rgb (1, 1, 1);
        cr.fill_preserve ();
        cr.set_source_rgba (0, 0, 0, 0.7);
        cr.set_line_width (1.5);
        cr.stroke ();
    }
}

/// How loud the microphone hears: a row of lamps, 0 to 1.
private class LevelPicture : Gtk.DrawingArea {
    private const int LAMPS = 24;
    private double level;

    public LevelPicture () {
        set_content_height (14);
        hexpand = true;
        valign = Gtk.Align.CENTER;
        accessible_role = Gtk.AccessibleRole.PRESENTATION;
        set_draw_func (draw);
    }

    public void show_level (double heard) {
        level = double.max (heard.clamp (0, 1), level * 0.8);        // up at once, down gently
        queue_draw ();
    }

    public void clear () { level = 0; queue_draw (); }

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int width, int height) {
        var ink = get_color ();
        var lit = settings_colour (this, "accent");
        bool plain = settings_plain (this);
        double step = (double) width / LAMPS;
        for (int i = 0; i < LAMPS; i++) {
            round_box (cr, i * step + 1, 1, step - 3, height - 2, 2);
            if (level * LAMPS > i) Gdk.cairo_set_source_rgba (cr, lit);
            else cr.set_source_rgba (ink.red, ink.green, ink.blue, plain ? 0.35 : 0.14);
            cr.fill ();
        }
    }
}

/// A mouse to try the settings on: its keys light as they're pressed and its wheel shows which way it scrolls.
private class MousePad : Gtk.Box {
    private Gtk.DrawingArea picture = new Gtk.DrawingArea ();
    private Gtk.Label said = new Gtk.Label ("Click, double-click or scroll here");
    private uint pressed = 0;
    private int turned = 0;
    private double travel = 0;
    private uint settle = 0;

    public MousePad () {
        Object (orientation: Gtk.Orientation.HORIZONTAL, spacing: 24);
        add_css_class ("settings-stage");
        halign = Gtk.Align.FILL;
        picture.set_content_width (86);
        picture.set_content_height (128);
        picture.margin_start = 28;
        picture.margin_top = picture.margin_bottom = 14;
        picture.accessible_role = Gtk.AccessibleRole.PRESENTATION;
        picture.set_draw_func (draw);
        append (picture);
        said.xalign = 0;
        said.wrap = true;
        said.hexpand = true;
        said.accessible_role = Gtk.AccessibleRole.STATUS;
        append (said);
        var click = new Gtk.GestureClick ();
        click.button = 0;
        click.pressed.connect ((n, x, y) => {
            pressed = click.get_current_button ();
            string name = "Button %u".printf (pressed);
            if (pressed == 1) name = "Left button";
            else if (pressed == 2) name = "Wheel button";
            else if (pressed == 3) name = "Right button";
            said.label = n == 2 ? name + ", double-click" : name;
            picture.queue_draw ();
        });
        click.released.connect (() => lift ());
        click.cancel.connect (() => lift ());
        add_controller (click);
        var wheel = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.VERTICAL);
        wheel.scroll.connect ((x, y) => {
            if (y == 0) return false;
            turned = y > 0 ? 1 : -1;
            travel += y > 0 ? 3 : -3;
            said.label = turned > 0 ? "Scrolling down" : "Scrolling up";
            picture.queue_draw ();
            if (settle != 0) Source.remove (settle);
            settle = Timeout.add (600, () => { settle = 0; turned = 0; picture.queue_draw (); return Source.REMOVE; });
            return true;                   // the page stays where it is
        });
        add_controller (wheel);
        unmap.connect (() => { if (settle != 0) { Source.remove (settle); settle = 0; } });
    }

    private void lift () { pressed = 0; picture.queue_draw (); }

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int width, int height) {
        var accent = settings_colour (this, "accent");
        bool plain = settings_plain (this);
        double x = 6, y = 3, w = width - 12, h = height - 8, split = y + h * 0.42, middle = x + w / 2;
        round_box (cr, x, y + 3, w, h, w / 2);
        cr.set_source_rgba (0, 0, 0, 0.35);
        cr.fill ();
        round_box (cr, x, y, w, h, w / 2);
        var shell = new Cairo.Pattern.linear (0, y, 0, y + h);
        shell.add_color_stop_rgb (0, 0.42, 0.42, 0.46);
        shell.add_color_stop_rgb (0.4, 0.25, 0.25, 0.28);
        shell.add_color_stop_rgb (1, 0.10, 0.10, 0.12);
        if (plain) cr.set_source_rgb (0, 0, 0);
        else cr.set_source (shell);
        cr.fill_preserve ();
        cr.save ();
        cr.clip ();
        if (pressed == 1 || pressed == 3) {
            cr.rectangle (pressed == 1 ? x : middle, y, w / 2, split - y);
            Gdk.cairo_set_source_rgba (cr, accent);
            cr.fill ();
        }
        if (plain) cr.set_source_rgb (1, 1, 1);
        else cr.set_source_rgba (0, 0, 0, 0.6);
        cr.set_line_width (1.5);
        cr.move_to (middle, y);
        cr.line_to (middle, split);
        cr.move_to (x, split);
        cr.line_to (x + w, split);
        cr.stroke ();
        cr.restore ();
        round_box (cr, x + 0.5, y + 0.5, w - 1, h - 1, w / 2);
        cr.set_source_rgba (1, 1, 1, plain ? 1 : 0.25);
        cr.set_line_width (1);
        cr.stroke ();
        // the wheel, its ridges moving with the turn
        double wx = middle - 6, wy = y + 16, wh = split - y - 24;
        round_box (cr, wx, wy, 12, wh, 6);
        if (pressed == 2) Gdk.cairo_set_source_rgba (cr, accent);
        else cr.set_source_rgb (0.05, 0.05, 0.06);
        cr.fill_preserve ();
        cr.save ();
        cr.clip ();
        cr.set_source_rgba (1, 1, 1, 0.35);
        cr.set_line_width (1.5);
        double first = travel % 6;
        for (double at = wy + first - 6; at < wy + wh + 6; at += 6) {
            cr.move_to (wx, at);
            cr.line_to (wx + 12, at);
        }
        cr.stroke ();
        cr.restore ();
        if (turned == 0) return;
        double tip = turned > 0 ? split + 30 : split + 14, foot = turned > 0 ? split + 20 : split + 24;
        cr.move_to (middle - 9, foot);
        cr.line_to (middle, tip);
        cr.line_to (middle + 9, foot);
        Gdk.cairo_set_source_rgba (cr, accent);
        cr.set_line_width (3);
        cr.set_line_cap (Cairo.LineCap.ROUND);
        cr.set_line_join (Cairo.LineJoin.ROUND);
        cr.stroke ();
    }
}

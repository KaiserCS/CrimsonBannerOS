// SPDX-License-Identifier: GPL-3.0-or-later
// Paint's colour wheel: hue round the wheel and saturation out from the middle, at the brightness its slider sets.
// A click or a drag picks colour 1, the right button colour 2. From the keyboard, the arrows move round the wheel and
// in and out, and Enter or Space takes the colour; the two colour buttons beside it open the full chooser too.

class ColourWheel : Gtk.DrawingArea {
    public double hue;              // 0–1, round the wheel from red
    public double saturation;       // 0 at the middle, 1 at the rim
    public double brightness = 1;
    public signal void picked (Gdk.RGBA colour, bool second);

    private Cairo.ImageSurface? disc;
    private int disc_size;
    private double disc_brightness = -1;

    construct {
        focusable = true;
        set_size_request (168, 168);
        add_css_class ("paint-wheel");
        tooltip_text = "Colour wheel: click for colour 1, right-click for colour 2";
        update_property (Gtk.AccessibleProperty.LABEL, "Colour wheel", -1);
        set_draw_func (draw);
        var click = new Gtk.GestureDrag ();
        click.button = 0;
        click.drag_begin.connect ((x, y) => {
            grab_focus ();
            if (choose (x, y)) picked (colour (), click.get_current_button () == Gdk.BUTTON_SECONDARY);
        });
        click.drag_update.connect ((dx, dy) => {
            double sx, sy;
            click.get_start_point (out sx, out sy);
            if (choose (sx + dx, sy + dy)) picked (colour (), click.get_current_button () == Gdk.BUTTON_SECONDARY);
        });
        add_controller (click);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((key, code, mods) => {
            switch (key) {
            case Gdk.Key.Left: hue = (hue + 1 - 1.0 / 36) % 1; break;
            case Gdk.Key.Right: hue = (hue + 1.0 / 36) % 1; break;
            case Gdk.Key.Up: saturation = double.min (1, saturation + 0.1); break;
            case Gdk.Key.Down: saturation = double.max (0, saturation - 0.1); break;
            case Gdk.Key.Return: case Gdk.Key.KP_Enter: case Gdk.Key.space:
                picked (colour (), (mods & Gdk.ModifierType.SHIFT_MASK) != 0);
                return true;
            default: return false;
            }
            queue_draw ();
            return true;
        });
        add_controller (keys);
    }

    public Gdk.RGBA colour () {
        float r, g, b;
        Gtk.hsv_to_rgb ((float) hue, (float) saturation, (float) brightness, out r, out g, out b);
        return { r, g, b, 1 };
    }

    /// Shows where a colour chosen elsewhere sits on the wheel.
    public void show_colour (Gdk.RGBA c) {
        float h, s, v;
        Gtk.rgb_to_hsv (c.red, c.green, c.blue, out h, out s, out v);
        if (s > 0.001) hue = h;
        saturation = s;
        brightness = v;
        queue_draw ();
    }

    private void geometry (out double cx, out double cy, out double r) {
        cx = get_width () / 2.0;
        cy = get_height () / 2.0;
        r = double.min (cx, cy) - 6;
    }

    /// The hue and saturation under (x, y); false outside the wheel's reach.
    private bool choose (double x, double y) {
        double cx, cy, r;
        geometry (out cx, out cy, out r);
        double dx = x - cx, dy = y - cy, d = Math.sqrt (dx * dx + dy * dy);
        if (d > r + 8) return false;
        hue = (Math.atan2 (dy, dx) / (2 * Math.PI) + 1) % 1;
        saturation = double.min (1, d / r);
        queue_draw ();
        return true;
    }

    /// The disc's pixels, made again only when its size or brightness changes.
    private void make_disc (int size, int scale) {
        int px = size * scale;
        disc = new Cairo.ImageSurface (Cairo.Format.ARGB32, px, px);
        disc.set_device_scale (scale, scale);
        unowned uchar[] data = disc.get_data ();
        int stride = disc.get_stride ();
        double c = px / 2.0, r = px / 2.0;
        for (int y = 0; y < px; y++)
            for (int x = 0; x < px; x++) {
                double dx = x + 0.5 - c, dy = y + 0.5 - c, d = Math.sqrt (dx * dx + dy * dy);
                double alpha = (r - d).clamp (0, 1);                 // a soft edge, one pixel wide
                if (alpha <= 0) continue;
                float rr, gg, bb;
                Gtk.hsv_to_rgb ((float) ((Math.atan2 (dy, dx) / (2 * Math.PI) + 1) % 1), (float) double.min (1, d / r),
                                (float) brightness, out rr, out gg, out bb);
                int i = y * stride + x * 4;                          // premultiplied BGRA
                data[i] = (uchar) (bb * 255 * alpha);
                data[i + 1] = (uchar) (gg * 255 * alpha);
                data[i + 2] = (uchar) (rr * 255 * alpha);
                data[i + 3] = (uchar) (255 * alpha);
            }
        disc.mark_dirty ();
        disc_size = size;
        disc_brightness = brightness;
    }

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int w, int h) {
        double cx, cy, r;
        geometry (out cx, out cy, out r);
        int size = (int) (2 * r);
        if (size <= 0) return;
        if (disc == null || disc_size != size || disc_brightness != brightness) make_disc (size, get_scale_factor ());
        // the wheel set into the palette: a shadow under it, the disc, and glass over it
        cr.arc (cx, cy + 1.5, r + 1.5, 0, 2 * Math.PI);
        cr.set_source_rgba (0, 0, 0, 0.35);
        cr.fill ();
        cr.set_source_surface (disc, cx - r, cy - r);
        cr.paint ();
        var shine = new Cairo.Pattern.linear (cx - r, cy - r, cx + r * 0.3, cy + r * 0.3);
        shine.add_color_stop_rgba (0, 1, 1, 1, 0.28);
        shine.add_color_stop_rgba (0.5, 1, 1, 1, 0);
        cr.set_source (shine);
        cr.arc (cx, cy, r, 0, 2 * Math.PI);
        cr.fill ();
        cr.set_source_rgba (0.18, 0.12, 0.06, 0.6);
        cr.set_line_width (1);
        cr.arc (cx, cy, r, 0, 2 * Math.PI);
        cr.stroke ();
        // where the colour is: a ring, white round dark colours and dark round light ones
        double a = hue * 2 * Math.PI, mx = cx + Math.cos (a) * saturation * r, my = cy + Math.sin (a) * saturation * r;
        cr.arc (mx, my, 6, 0, 2 * Math.PI);
        if (brightness > 0.6) cr.set_source_rgb (0.1, 0.1, 0.1); else cr.set_source_rgb (1, 1, 1);
        cr.set_line_width (2);
        cr.stroke ();
        if (has_focus) {
            cr.arc (mx, my, 9, 0, 2 * Math.PI);
            cr.set_line_width (1);
            cr.stroke ();
        }
    }
}

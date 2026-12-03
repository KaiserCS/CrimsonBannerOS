// SPDX-License-Identifier: GPL-3.0-or-later
// What Screenshot and Screen Recorder share: a picture of the whole screen (grim inside redstar-comp, scrot, maim or
// ImageMagick on X11), and a full-screen copy of it to drag a rectangle on ("An area I select"). Esc cancels.
namespace Utility {

/// Takes a picture of every screen into `file`. Null when it worked, else why not.
public async string? capture_screen (string file) {
    bool wayland = in_redstar_comp ();
    var cmd = screenshot_command (file, null, wayland, on_path);
    if (cmd == null) return screenshot_missing (wayland);
    DirUtils.create_with_parents (Path.get_dirname (file), 0755);
    string said;
    int code = yield run_to_end (cmd, 20, out said);
    if (code != 0 || !FileUtils.test (file, FileTest.EXISTS))
        return "The screenshot didn't work: " + (said.length > 0 ? said : Path.get_basename (cmd[0]) + " failed");
    return null;
}

/// The whole screen, in the coordinates programs record it in (GTK's, logical pixels on Wayland).
public Area screen_area () {
    var monitors = Gdk.Display.get_default ().get_monitors ();
    int x0 = int.MAX, y0 = int.MAX, x1 = int.MIN, y1 = int.MIN;
    for (uint i = 0; i < monitors.get_n_items (); i++) {
        var m = (Gdk.Monitor) monitors.get_item (i);
        var g = m.geometry;
        x0 = int.min (x0, g.x); y0 = int.min (y0, g.y);
        x1 = int.max (x1, g.x + g.width); y1 = int.max (y1, g.y + g.height);
    }
    Area a = { 0, 0, 1920, 1080 };
    if (x0 < x1) { a.x = x0; a.y = y0; a.width = x1 - x0; a.height = y1 - y0; }
    return a;
}

/// A picture of the screen, full screen, to drag a rectangle on. `chosen` gives the rectangle in the picture's
/// pixels; `cancelled`, nothing.
public class AreaPicker : Gtk.Window {
    public signal void chosen (Area area);
    public signal void cancelled ();

    private Gdk.Pixbuf shot;
    private Gtk.DrawingArea canvas = new Gtk.DrawingArea ();
    private bool dragging;
    private double fx;
    private double fy;
    private double tx;
    private double ty;
    private bool finished;

    public AreaPicker (Gdk.Pixbuf shot) {
        Object (title: "Select an area", decorated: false);
        this.shot = shot;
        canvas.set_draw_func (draw);
        canvas.cursor = new Gdk.Cursor.from_name ("crosshair", null);
        var drag = new Gtk.GestureDrag ();
        drag.drag_begin.connect ((x, y) => { dragging = true; fx = tx = x; fy = ty = y; canvas.queue_draw (); });
        drag.drag_update.connect ((dx, dy) => { tx = fx + dx; ty = fy + dy; canvas.queue_draw (); });
        drag.drag_end.connect ((dx, dy) => {
            tx = fx + dx; ty = fy + dy;
            if ((tx - fx).abs () < 4 || (ty - fy).abs () < 4) { dragging = false; canvas.queue_draw (); return; }   // a click: again
            finish (to_pixels ());
        });
        canvas.add_controller (drag);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => { if (k == Gdk.Key.Escape) { finish (null); return true; } return false; });
        ((Gtk.Widget) this).add_controller (keys);
        close_request.connect (() => { if (!finished) { finished = true; cancelled (); } return false; });
        child = canvas;
        fullscreen ();
    }

    private void finish (Area? a) {
        if (finished) return;
        finished = true;
        if (a != null) chosen ((Area) a); else cancelled ();
        close ();
    }

    /// Where the picture sits in the window (all of it, when the window is the screen's size).
    private void image_rect (out double x, out double y, out double w, out double h) {
        double W = canvas.get_width (), H = canvas.get_height ();
        double s = double.min (W / shot.width, H / shot.height);
        w = shot.width * s; h = shot.height * s;
        x = (W - w) / 2; y = (H - h) / 2;
    }

    private Area to_pixels () {
        double ix, iy, iw, ih;
        image_rect (out ix, out iy, out iw, out ih);
        double s = shot.width / iw;
        double l = double.min (fx, tx), t = double.min (fy, ty);
        int x = ((int) Math.round ((l - ix) * s)).clamp (0, shot.width - 1);
        int y = ((int) Math.round ((t - iy) * s)).clamp (0, shot.height - 1);
        int w = ((int) Math.round ((fx - tx).abs () * s)).clamp (1, shot.width - x);
        int h = ((int) Math.round ((fy - ty).abs () * s)).clamp (1, shot.height - y);
        Area a = { x, y, w, h };
        return a;
    }

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int W, int H) {
        cr.set_source_rgb (0, 0, 0);
        cr.paint ();
        double ix, iy, iw, ih;
        image_rect (out ix, out iy, out iw, out ih);
        cr.save ();
        cr.translate (ix, iy);
        cr.scale (iw / shot.width, ih / shot.height);
        Gdk.cairo_set_source_pixbuf (cr, shot, 0, 0);
        cr.paint ();
        cr.restore ();
        cr.set_source_rgba (0, 0, 0, 0.43);
        double l = double.min (fx, tx), t = double.min (fy, ty), w = (fx - tx).abs (), h = (fy - ty).abs ();
        if (!dragging || w < 1 || h < 1) {
            cr.rectangle (ix, iy, iw, ih);
            cr.fill ();
            label (cr, "Drag to select an area · Esc to cancel", W / 2.0, 40, 20, true);
            return;
        }
        // all but the selection darkened
        cr.rectangle (ix, iy, iw, ih);
        cr.rectangle (l + w, t, -w, h);
        cr.set_fill_rule (Cairo.FillRule.EVEN_ODD);
        cr.fill ();
        cr.set_source_rgb (1, 1, 1);
        cr.set_line_width (2);
        cr.set_dash ({ 4.0, 3.0 }, 0);
        cr.rectangle (l, t, w, h);
        cr.stroke ();
        cr.set_dash (null, 0);
        var px = to_pixels ();
        label (cr, "%d × %d".printf (px.width, px.height), l, double.max (0, t - 28), 13, false);
    }

    /// Words on a dark plate: centred on x, or starting at it.
    private void label (Cairo.Context cr, string text, double x, double y, int size, bool centred) {
        var layout = canvas.create_pango_layout (text);
        var font = new Pango.FontDescription ();
        font.set_absolute_size (size * Pango.SCALE);
        if (centred) font.set_weight (Pango.Weight.SEMIBOLD);
        layout.set_font_description (font);
        int tw, th;
        layout.get_pixel_size (out tw, out th);
        double pad = centred ? 16 : 6;
        double bx = centred ? x - tw / 2.0 - pad : x;
        cr.set_source_rgba (20 / 255.0, 20 / 255.0, 24 / 255.0, 0.8);
        rounded (cr, bx, y, tw + pad * 2, th + (centred ? 16 : 6), centred ? 10 : 4);
        cr.fill ();
        cr.set_source_rgb (1, 1, 1);
        cr.move_to (bx + pad, y + (centred ? 8 : 3));
        Pango.cairo_show_layout (cr, layout);
    }

    private static void rounded (Cairo.Context cr, double x, double y, double w, double h, double r) {
        cr.new_sub_path ();
        cr.arc (x + w - r, y + r, r, -Math.PI / 2, 0);
        cr.arc (x + w - r, y + h - r, r, 0, Math.PI / 2);
        cr.arc (x + r, y + h - r, r, Math.PI / 2, Math.PI);
        cr.arc (x + r, y + r, r, Math.PI, 3 * Math.PI / 2);
        cr.close_path ();
    }
}

/// Asks for an area on a picture of the screen: in the picture's pixels, or null when cancelled.
public async Area? pick_area (Gdk.Pixbuf shot) {
    var picker = new AreaPicker (shot);
    Area? result = null;
    bool done = false;
    picker.chosen.connect ((a) => { result = a; if (!done) { done = true; pick_area.callback (); } });
    picker.cancelled.connect (() => { if (!done) { done = true; pick_area.callback (); } });
    picker.present ();
    yield;
    return result;
}

}

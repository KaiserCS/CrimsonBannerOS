// SPDX-License-Identifier: GPL-3.0-or-later
// What the four games share when drawing: whether the theme is dark, rounded shapes, colours, a message over the
// board, and a top bar of buttons that don't take the keys the games use.
namespace Games {

/// Dark when the text is light.
public bool is_dark (Gtk.Widget w) {
    var c = w.get_color ();
    return c.red * 0.3 + c.green * 0.59 + c.blue * 0.11 > 0.5;
}

public void rounded (Cairo.Context cr, double x, double y, double w, double h, double r) {
    r = double.min (r, double.min (w, h) / 2);
    cr.new_sub_path ();
    cr.arc (x + w - r, y + r, r, -Math.PI / 2, 0);
    cr.arc (x + w - r, y + h - r, r, 0, Math.PI / 2);
    cr.arc (x + r, y + h - r, r, Math.PI / 2, Math.PI);
    cr.arc (x + r, y + r, r, Math.PI, 3 * Math.PI / 2);
    cr.close_path ();
}

public void colour (Cairo.Context cr, string hex, double alpha = 1) {
    var c = Gdk.RGBA ();
    c.parse (hex);
    cr.set_source_rgba (c.red, c.green, c.blue, alpha);
}

/// Lines of text over the board on a dark plate, centred in (x, y, w, h).
public void over_board (Gtk.Widget w, Cairo.Context cr, string text, double x, double y, double width, double height, double size = 20, bool plate = true) {
    var layout = w.create_pango_layout (null);
    layout.set_markup (Markup.escape_text (text), -1);
    var font = new Pango.FontDescription ();
    font.set_absolute_size (size * Pango.SCALE);
    font.set_weight (Pango.Weight.SEMIBOLD);
    layout.set_font_description (font);
    layout.set_alignment (Pango.Alignment.CENTER);
    int tw, th;
    layout.get_pixel_size (out tw, out th);
    double px = x + (width - tw) / 2, py = y + (height - th) / 2;
    if (plate) {
        cr.set_source_rgba (30 / 255.0, 30 / 255.0, 36 / 255.0, 0.92);
        rounded (cr, px - 24, py - 16, tw + 48, th + 32, 14);
        cr.fill_preserve ();
        cr.set_source_rgba (1, 1, 1, 0.12);
        cr.set_line_width (1);
        cr.stroke ();
    }
    cr.set_source_rgb (1, 1, 1);
    cr.move_to (px, py);
    Pango.cairo_show_layout (cr, layout);
}

/// A button that leaves the keyboard to the game (Space must not press it).
public Gtk.Button key_free (Gtk.Button b) {
    b.focusable = false;
    b.focus_on_click = false;
    return b;
}

/// One of the deck's raised keys (DESIGN.md, "Deck keys") that leaves the keyboard to the game.
public Gtk.Button game_key (string label, bool accent = false) {
    return key_free (Utility.raised_key (label, accent));
}

/// A score under LCD glass: its name small over the figure, which stays an ordinary label for screen readers.
public Gtk.Box score_lcd (string name, Gtk.Label value) {
    var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    box.add_css_class ("lcd-glass");
    box.add_css_class ("game-lcd");
    box.valign = Gtk.Align.CENTER;
    var l = new Gtk.Label (name.up ());
    l.add_css_class ("lcd-label");
    l.xalign = 0;
    value.add_css_class ("lcd-digits");
    value.xalign = 1;
    box.append (l);
    box.append (value);
    return box;
}

/// The board in an arcade cabinet's bezel, sunk into the window.
public Gtk.Box cabinet (Gtk.Widget board) {
    var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    box.add_css_class ("game-cabinet");
    box.hexpand = true;
    box.vexpand = true;
    box.overflow = Gtk.Overflow.HIDDEN;
    box.append (board);
    return box;
}

/// A picture built in, as a cairo surface made once.
public Cairo.ImageSurface? resource_surface (string path) {
    try {
        var pb = new Gdk.Pixbuf.from_resource (path);
        var s = new Cairo.ImageSurface (Cairo.Format.ARGB32, pb.width, pb.height);
        var cr = new Cairo.Context (s);
        Gdk.cairo_set_source_pixbuf (cr, pb, 0, 0);
        cr.paint ();
        return s;
    } catch (Error e) {
        warning ("%s: %s", path, e.message);
        return null;
    }
}

}

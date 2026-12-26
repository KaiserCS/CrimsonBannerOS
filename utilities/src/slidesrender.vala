// SPDX-License-Identifier: GPL-3.0-or-later
// One drawing path for the canvas, thumbnails, presentation and exports.
namespace Utility {
public class SlidesRender : Object {
    private HashTable<string, Gdk.Pixbuf> pictures = new HashTable<string, Gdk.Pixbuf> (str_hash, str_equal);
    private static void colour (Cairo.Context c, string value, string fallback = "#000000") {
        Gdk.RGBA rgba = Gdk.RGBA ();
        if (!rgba.parse (value)) rgba.parse (fallback);
        c.set_source_rgba (rgba.red, rgba.green, rgba.blue, rgba.alpha);
    }
    private Gdk.Pixbuf? picture_for (SlidesDocument d, string id) {
        string encoded = SlidesDocument.word (d.images, id);
        if (encoded == "") return null;
        var cached = pictures.lookup (id);
        if (cached != null) return cached;
        try {
            var loader = new Gdk.PixbufLoader ();
            loader.write (Base64.decode (encoded));
            loader.close ();
            var p = loader.get_pixbuf ();
            if (p != null) pictures.insert (id, p);
            return p;
        } catch (Error e) { return null; }
    }
    /// Crops (by parts of the width and height) and mirrors an imported picture, and makes it a PNG; null when it can't be read.
    public static Bytes? edit_picture (Bytes picture, double left, double top, double right, double bottom, bool flip_h, bool flip_v) {
        try {
            var loader = new Gdk.PixbufLoader ();
            bool huge = false;
            loader.size_prepared.connect ((w, h) => { if ((int64) w * h > 64000000) { huge = true; loader.set_size (1, 1); } });
            loader.write (picture.get_data ());
            loader.close ();
            var p = loader.get_pixbuf ();
            if (p == null || huge) return null;
            // A negative crop leaves room around the picture, clear in the result.
            int x = (int) Math.round (left.clamp (-1, 1) * p.width), y = (int) Math.round (top.clamp (-1, 1) * p.height);
            int w = p.width - x - (int) Math.round (right.clamp (-1, 1) * p.width), h = p.height - y - (int) Math.round (bottom.clamp (-1, 1) * p.height);
            if (w < 1 || h < 1) return null;
            var made = new Gdk.Pixbuf (Gdk.Colorspace.RGB, true, 8, w, h);
            if (made == null) return null;
            made.fill (0);
            int from_x = int.max (0, x), from_y = int.max (0, y);
            int wide = int.min (p.width, x + w) - from_x, high = int.min (p.height, y + h) - from_y;
            if (wide > 0 && high > 0) p.add_alpha (false, 0, 0, 0).copy_area (from_x, from_y, wide, high, made, from_x - x, from_y - y);
            if (flip_h) made = made.flip (true);
            if (flip_v) made = made.flip (false);
            uint8[] png;
            made.save_to_buffer (out png, "png");
            return new Bytes (png);
        } catch (Error e) { return null; }
    }
    public void clear () { pictures.remove_all (); }
    public void draw (Cairo.Context c, SlidesDocument d, Json.Object s, bool editing = false, Json.Object? selected = null) {
        c.save ();
        c.rectangle (0, 0, d.width, d.height);
        c.clip ();
        colour (c, SlidesDocument.word (s, "Background"), "#FFFFFF");
        c.paint ();
        foreach (var n in s.get_array_member ("Items").get_elements ()) {
            var o = n.get_object ();
            double x = SlidesDocument.number (o, "X"), y = SlidesDocument.number (o, "Y");
            double w = double.max (1, SlidesDocument.number (o, "W", 400)), h = double.max (1, SlidesDocument.number (o, "H", 100));
            c.save ();
            c.translate (x + w / 2, y + h / 2);
            c.rotate (SlidesDocument.number (o, "Rot") * Math.PI / 180);
            c.translate (-w / 2, -h / 2);
            string kind = SlidesDocument.word (o, "Type", "text");
            string shape = SlidesDocument.word (o, "Shape", "Rectangle");
            string fill = SlidesDocument.word (o, "Fill"), stroke = SlidesDocument.word (o, "Stroke");
            if (kind == "image") {
                var p = picture_for (d, SlidesDocument.word (o, "ImageId"));
                if (p != null) {
                    c.save (); c.scale (w / p.width, h / p.height);
                    Gdk.cairo_set_source_pixbuf (c, p, 0, 0); c.paint (); c.restore ();
                }
            }
            c.new_path ();
            if (kind == "shape" && (shape == "Ellipse" || shape == "Oval")) {
                c.save (); c.translate (w / 2, h / 2); c.scale (w / 2, h / 2);
                c.arc (0, 0, 1, 0, Math.PI * 2); c.restore ();
            } else if (kind == "shape" && shape == "Line") {
                c.move_to (0, 0); c.line_to (w, h);
            } else if (kind == "shape" && shape == "Triangle") {
                c.move_to (w / 2, 0); c.line_to (w, h); c.line_to (0, h); c.close_path ();
            } else if (kind == "shape" && shape == "Diamond") {
                c.move_to (w / 2, 0); c.line_to (w, h / 2); c.line_to (w / 2, h); c.line_to (0, h / 2); c.close_path ();
            } else c.rectangle (0, 0, w, h);
            if (kind != "image" && fill != "" && shape != "Line") { colour (c, fill); c.fill_preserve (); }
            if (stroke != "" || (kind == "shape" && shape == "Line")) {
                colour (c, stroke != "" ? stroke : fill);
                c.set_line_width (double.max (1, SlidesDocument.number (o, "StrokeW", 2))); c.stroke ();
            } else c.new_path ();
            if (kind != "image") {
                string text = SlidesDocument.word (o, "Text");
                bool hint = text == "" && editing;
                if (hint) text = SlidesDocument.word (o, "Placeholder");
                if (text != "") {
                    if (SlidesDocument.flag (o, "Bullets")) text = "•  " + text.replace ("\n", "\n•  ");
                    var layout = Pango.cairo_create_layout (c);
                    var font = new Pango.FontDescription ();
                    font.set_family (SlidesDocument.word (o, "Font", "Sans"));
                    font.set_absolute_size (double.max (1, SlidesDocument.number (o, "Size", 32)) * Pango.SCALE);
                    if (SlidesDocument.flag (o, "Bold")) font.set_weight (Pango.Weight.BOLD);
                    if (SlidesDocument.flag (o, "Italic")) font.set_style (Pango.Style.ITALIC);
                    layout.set_font_description (font);
                    layout.set_text (text, -1);
                    if (SlidesDocument.flag (o, "Underline")) {
                        var attrs = new Pango.AttrList ();
                        attrs.insert (Pango.attr_underline_new (Pango.Underline.SINGLE));
                        layout.set_attributes (attrs);
                    }
                    layout.set_width ((int) (double.max (1, w - 24) * Pango.SCALE));
                    layout.set_wrap (Pango.WrapMode.WORD_CHAR);
                    string align = SlidesDocument.word (o, "Align");
                    layout.set_alignment (align == "center" ? Pango.Alignment.CENTER : align == "right" ? Pango.Alignment.RIGHT : Pango.Alignment.LEFT);
                    int tw, th; layout.get_pixel_size (out tw, out th);
                    string valign = SlidesDocument.word (o, "VAlign");
                    double top = valign == "middle" ? (h - th) / 2 : valign == "bottom" ? h - th - 12 : 12;
                    colour (c, hint ? "#888888" : SlidesDocument.word (o, "Color", "#1A1A1A"));
                    c.save (); c.rectangle (0, 0, w, h); c.clip (); c.move_to (12, top); Pango.cairo_show_layout (c, layout); c.restore ();
                }
            }
            if (editing && o == selected) {
                Crimson.Mode mode; string accent;
                Crimson.Theme.from_settings (out mode, out accent);
                colour (c, accent); c.set_line_width (3); c.rectangle (0, 0, w, h); c.stroke ();
            }
            c.restore ();
        }
        c.restore ();
    }
}
}

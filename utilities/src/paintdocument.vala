// SPDX-License-Identifier: GPL-3.0-or-later
// Paint's pixel and file operations, shared with the headless regression tests.
namespace PaintDocument {
    public Gdk.RGBA? sample (Cairo.ImageSurface image, int x, int y) {
        if (x < 0 || y < 0 || x >= image.get_width () || y >= image.get_height ()) return null;
        var pixel = Gdk.pixbuf_get_from_surface (image, x, y, 1, 1);
        if (pixel == null) return null;
        // The pixbuf owns this memory. get_pixels() alone carries no array length.
        unowned uint8[] rgb = pixel.get_pixels_with_length ();
        if (rgb.length < 3) return null;
        Gdk.RGBA colour = { rgb[0] / 255.0f, rgb[1] / 255.0f, rgb[2] / 255.0f, 1 };
        return colour;
    }

    // Replace pixels inside the original bounds, including their alpha. Only
    // newly exposed canvas outside those bounds keeps the background colour.
    public void copy_pixels (Cairo.Context cr, Cairo.ImageSurface source) {
        cr.save ();
        cr.set_operator (Cairo.Operator.SOURCE);
        cr.set_source_surface (source, 0, 0);
        cr.get_source ().set_extend (Cairo.Extend.PAD);
        cr.rectangle (0, 0, source.get_width (), source.get_height ());
        cr.fill ();
        cr.restore ();
    }

    public File save_target (File chosen) {
        string name = chosen.get_basename ();
        var parent = chosen.get_parent ();
        if (parent != null && !name.contains (".")) return parent.get_child (name + ".png");
        return chosen;
    }
}

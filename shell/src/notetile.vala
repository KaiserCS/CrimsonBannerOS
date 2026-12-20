// SPDX-License-Identifier: GPL-3.0-or-later
// A pocket version of Notes' ruled page (utilities/src/notepaper.vala). The tile is a
// single button, so lay out a read-only preview without putting an editor inside it.
namespace Shell {

namespace NoteTile {
    public Gtk.Widget build (Session.TileSize size, string text) {
        var pad = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        pad.can_target = false;
        var binding = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        binding.add_css_class ("note-binding");
        var stitch = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        stitch.add_css_class ("note-stitch");
        binding.append (stitch);
        pad.append (binding);
        var page = new Gtk.DrawingArea ();
        page.add_css_class ("note-page");
        page.hexpand = page.vexpand = true;
        page.set_draw_func ((area, cr, w, h) => draw (area, cr, w, h, size, text));
        pad.append (page);
        return pad;
    }

    private void draw (Gtk.DrawingArea page, Cairo.Context cr, int w, int h, Session.TileSize size, string text) {
        bool mini = size == Session.TileSize.SMALL;
        int margin = mini ? 5 : size == Session.TileSize.MEDIUM ? 8 : 15;
        int left = margin + (mini ? 3 : size == Session.TileSize.MEDIUM ? 6 : 9);
        int top = size == Session.TileSize.LARGE ? 7 : 4;
        int gap = size == Session.TileSize.LARGE ? 5 : 3;
        int step = 7, last = 0;
        var ink = page.get_color ();
        var root = page.get_root () as Gtk.Widget;
        bool contrast = root != null && root.has_css_class ("high-contrast");
        if (contrast) cr.set_source_rgba (1, 1, 1, 0.35);
        else cr.set_source_rgba (0.43, 0.60, 0.80, 0.45);

        // Align each rule with the actual wrapped line, including the bold heading.
        if (!mini) {
            var layout = page.create_pango_layout (text);
            layout.set_width (int.max (1, w - left - 6) * Pango.SCALE);
            layout.set_height (int.max (1, h - top - 5) * Pango.SCALE);
            layout.set_wrap (Pango.WrapMode.WORD_CHAR);
            layout.set_ellipsize (Pango.EllipsizeMode.END);
            layout.set_spacing (gap * Pango.SCALE);
            var attrs = new Pango.AttrList ();
            var heading = Pango.attr_weight_new (Pango.Weight.BOLD);
            int end = text.index_of_char ('\n');
            heading.end_index = end < 0 ? text.length : end;
            attrs.insert ((owned) heading);
            layout.set_attributes (attrs);
            var it = layout.get_iter ();
            do {
                Pango.Rectangle line;
                it.get_line_extents (null, out line);
                step = line.height / Pango.SCALE + gap;
                last = top + (line.y + line.height) / Pango.SCALE;
                if (last < h - 3) cr.rectangle (0, last, w, 1);
            } while (it.next_line ());
            cr.fill ();
            cr.save ();
            cr.set_source_rgba (ink.red, ink.green, ink.blue, ink.alpha);
            cr.move_to (left, top);
            Pango.cairo_show_layout (cr, layout);
            cr.restore ();
        }
        for (int y = last + step; y < h - 3; y += step) cr.rectangle (0, y, w, 1);
        cr.fill ();
        if (contrast) cr.set_source_rgba (1, 1, 1, 0.5);
        else cr.set_source_rgba (0.86, 0.33, 0.36, 0.55);
        cr.rectangle (margin, 0, 1, h - 3);
        cr.rectangle (margin + (mini ? 2 : 3), 0, 1, h - 3);
        cr.fill ();
    }
}

}

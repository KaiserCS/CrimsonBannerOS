// SPDX-License-Identifier: GPL-3.0-or-later
// A disk drawn from one end to the other, a glossy bar in a sunk trough with each piece as long as it is large, and the
// same in words over it. Colour is never the only sign: free room is hollow, what's formatted is hatched, and the
// words name every piece.
namespace Installer {

public class DiskBar : Gtk.Box {
    const int HEIGHT = 30;
    private Gtk.DrawingArea bar;
    private Gtk.Label words;
    private GenericArray<Piece> pieces = new GenericArray<Piece> ();
    private string title;

    /// title: "Now", "After installing".
    public DiskBar (string title) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 5);
        this.title = title;
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var name = Parts.text (title, "field-label");
        name.wrap = false;
        name.valign = Gtk.Align.START;
        words = Parts.text ("", "note", 56);
        words.hexpand = true;
        words.xalign = 1;
        words.justify = Gtk.Justification.RIGHT;
        top.append (name);
        top.append (words);
        append (top);
        bar = new Gtk.DrawingArea ();
        bar.content_height = HEIGHT;
        bar.hexpand = true;
        bar.accessible_role = Gtk.AccessibleRole.IMG;
        bar.set_draw_func ((a, cr, w, h) => draw (cr, w, h));
        append (bar);
    }

    public void show_pieces (GenericArray<Piece> list) {
        pieces = list;
        words.label = Layout.in_words (list);
        bar.update_property (Gtk.AccessibleProperty.LABEL, title + ": " + words.label, -1);
        bar.queue_draw ();
    }

    private void draw (Cairo.Context cr, int w, int h) {
        bool plain = Parts.high_contrast (this);
        Parts.rounded (cr, 0, 0, w, h, 8);
        Parts.rgb (cr, 0x000000, plain ? 1 : 0.45);
        cr.fill ();
        double left = 3, width = w - 6, top = 3, tall = h - 6;
        cr.save ();
        Parts.rounded (cr, left, top, width, tall, 6);
        cr.clip ();
        var widths = Layout.widths (pieces, width, 9);
        double x = left;
        for (int i = 0; i < pieces.length; i++) {
            draw_piece (cr, pieces[i], x, top, widths[i] - (i + 1 < pieces.length ? 2 : 0), tall, plain);
            x += widths[i];
        }
        cr.restore ();
        if (plain) {
            Parts.rounded (cr, 0.5, 0.5, w - 1, h - 1, 8);
            Parts.rgb (cr, 0xFFFFFF);
        } else {                                    // the trough's shaded top and lit lip
            Parts.rounded (cr, 0.5, 0.5, w - 1, h - 1, 8);
            Parts.rgb (cr, 0x000000, 0.55);
        }
        cr.set_line_width (1);
        cr.stroke ();
    }

    private void draw_piece (Cairo.Context cr, Piece p, double x, double y, double w, double h, bool plain) {
        uint32 fill = p.kind == Kind.SYSTEM ? 0xC8102E : p.kind == Kind.BOOT ? 0x77797F : p.kind == Kind.SWAP ? 0x5E6066 : 0x44464C;
        if (p.kind != Kind.FREE) {
            Parts.rgb (cr, plain && p.kind != Kind.SYSTEM ? 0x000000 : fill);
            cr.rectangle (x, y, w, h);
            cr.fill ();
        }
        if (p.kind == Kind.FORMATTED) {
            cr.save ();
            cr.rectangle (x, y, w, h);
            cr.clip ();
            Parts.rgb (cr, 0xFFFFFF, 0.13);
            cr.set_line_width (3);
            for (double s = x - h; s < x + w; s += 10) { cr.move_to (s, y + h); cr.line_to (s + h, y); }
            cr.stroke ();
            cr.restore ();
        }
        if (plain) {
            Parts.rgb (cr, 0xFFFFFF);
            cr.set_line_width (1);
            cr.rectangle (x + 0.5, y + 0.5, w - 1, h - 1);
            cr.stroke ();
        } else if (p.kind != Kind.FREE) {
            var gloss = new Cairo.Pattern.linear (0, y, 0, y + h);
            Parts.stop (gloss, 0, 0xFFFFFF, 0.30);
            Parts.stop (gloss, 0.48, 0xFFFFFF, 0.04);
            Parts.stop (gloss, 1, 0x000000, 0.22);
            cr.set_source (gloss);
            cr.rectangle (x, y, w, h);
            cr.fill ();
        }
        var said = bar.create_pango_layout (p.text ());
        var font = said.get_context ().get_font_description ().copy ();
        font.set_absolute_size (12 * Pango.SCALE);
        font.set_weight (p.kind == Kind.SYSTEM ? Pango.Weight.BOLD : Pango.Weight.SEMIBOLD);
        said.set_font_description (font);
        int tw, th;
        said.get_pixel_size (out tw, out th);
        if (tw > w - 14) {
            said.set_text (p.name, -1);
            said.get_pixel_size (out tw, out th);
            if (w < 48) return;                     // the words over the bar still name it
            if (tw > w - 14) { said.set_width ((int) ((w - 14) * Pango.SCALE)); said.set_ellipsize (Pango.EllipsizeMode.END); }
        }
        cr.move_to (x + 9, y + (h - th) / 2.0);
        Parts.rgb (cr, p.kind == Kind.FREE && !plain ? 0xA2A5AB : 0xFFFFFF);
        Pango.cairo_show_layout (cr, said);
    }
}

/// A drive as an object on the deck: a solid-state drive, an NVMe stick, a USB stick or a memory card.
public class DrivePicture : Gtk.DrawingArea {
    public DrivePicture (string transport) {
        content_width = 44;
        content_height = 44;
        valign = Gtk.Align.CENTER;
        set_draw_func ((a, cr, w, h) => {
            switch (transport) {
                case "nvme": stick (cr); break;
                case "usb": usb (cr); break;
                case "mmc": card (cr); break;
                default: drive (cr); break;
            }
        });
    }

    // a part lit from above: its shadow, its face, a rim of light
    private static void face (Cairo.Context cr, double x, double y, double w, double h, double r, uint32 top, uint32 foot) {
        Parts.rounded (cr, x, y + 2, w, h, r);
        Parts.rgb (cr, 0x000000, 0.45);
        cr.fill ();
        Parts.rounded (cr, x, y, w, h, r);
        var g = new Cairo.Pattern.linear (0, y, 0, y + h);
        Parts.stop (g, 0, top);
        Parts.stop (g, 1, foot);
        cr.set_source (g);
        cr.fill ();
        Parts.rounded (cr, x + 0.5, y + 0.5, w - 1, h - 1, r);
        Parts.rgb (cr, 0xFFFFFF, 0.28);
        cr.set_line_width (1);
        cr.stroke ();
    }

    private static void flat (Cairo.Context cr, double x, double y, double w, double h, uint32 c, double a = 1) {
        Parts.rgb (cr, c, a);
        cr.rectangle (x, y, w, h);
        cr.fill ();
    }

    private static void drive (Cairo.Context cr) {
        face (cr, 7, 3, 30, 37, 4, 0x6A6C73, 0x2B2C31);
        face (cr, 11, 8, 22, 17, 2, 0xF2F2F4, 0xC4C5CB);
        flat (cr, 11, 21, 22, 4, 0xC8102E);
        flat (cr, 14, 12, 12, 2, 0x6E7078);
        flat (cr, 14, 16, 8, 1.5, 0x9A9CA3);
        for (int i = 0; i < 6; i++) flat (cr, 13 + i * 3.2, 35, 1.8, 4, 0xD9B35A);
    }

    private static void stick (Cairo.Context cr) {
        face (cr, 14, 1, 16, 41, 2, 0x35563F, 0x1B3324);
        face (cr, 16.5, 5, 11, 9, 1, 0x3A3B41, 0x17181B);
        face (cr, 16.5, 17, 11, 9, 1, 0x3A3B41, 0x17181B);
        flat (cr, 16.5, 28, 11, 6, 0xE8E8EB);
        flat (cr, 16.5, 32, 11, 2, 0xC8102E);
        for (int i = 0; i < 5; i++) if (i != 1) flat (cr, 15.6 + i * 2.8, 38, 1.7, 4, 0xD9B35A);
    }

    private static void usb (Cairo.Context cr) {
        face (cr, 16, 2, 12, 12, 1, 0xE4E5E9, 0x8C8E95);
        flat (cr, 18.5, 6, 2.5, 3, 0x2B2C31);
        flat (cr, 23, 6, 2.5, 3, 0x2B2C31);
        face (cr, 12, 13, 20, 28, 4, 0x5B5D64, 0x1F2024);
        flat (cr, 12, 30, 20, 3, 0xC8102E);
    }

    private static void card (Cairo.Context cr) {
        face (cr, 9, 4, 26, 35, 3, 0x565860, 0x1F2024);
        for (int i = 0; i < 5; i++) flat (cr, 13 + i * 4, 7, 2.4, 6, 0xD9B35A);
        face (cr, 12, 18, 20, 16, 2, 0xF2F2F4, 0xC4C5CB);
        flat (cr, 12, 30, 20, 4, 0xC8102E);
    }
}

}

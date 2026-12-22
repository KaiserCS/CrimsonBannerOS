// SPDX-License-Identifier: GPL-3.0-or-later
// Words laid out in points on pages of any size, for a printer or a PDF. What's put in one block stays together on a page
// unless it's longer than one. Shared by the learning suite's apps (README.md).
namespace Learning {

public class Pages : Object {
    public const double MARGIN = 54;

    private class Line : Object {
        public Pango.Layout? layout;     // null: a rule to write on, or a gap when indent is below 0
        public double indent;
        public double height;
    }

    private class Block : Object {
        public GenericArray<Line> lines = new GenericArray<Line> ();
        public double height;
    }

    private class Placed : Object {
        public Line line;
        public double y;
    }

    private double width;
    private double height;
    private GenericArray<Block> blocks = new GenericArray<Block> ();
    private GenericArray<GenericArray<Placed>> laid = new GenericArray<GenericArray<Placed>> ();
    private Pango.Context context;

    public int pages { get { return laid.length; } }

    public Pages (Pango.Context context, double width, double height) {
        this.context = context;
        this.width = width;
        this.height = height;
        Pango.cairo_context_set_resolution (context, 72);       // so a font's points are the page's
        block ();
    }

    /// What's added from here on is kept together.
    public void block () { blocks.add (new Block ()); }

    public void add (string text, string font, double indent = 0, double after = 0) {
        var l = new Line ();
        l.layout = new Pango.Layout (context);
        l.layout.set_font_description (Pango.FontDescription.from_string (font));
        l.layout.set_width ((int) ((width - 2 * MARGIN - indent) * Pango.SCALE));
        l.layout.set_wrap (Pango.WrapMode.WORD_CHAR);
        l.layout.set_text (text, -1);
        int w, h;
        l.layout.get_size (out w, out h);
        put (l, indent, (double) h / Pango.SCALE + after);
    }

    public void gap (double height) { put (new Line (), -1, height); }

    /// A line to write on.
    public void rule () { put (new Line (), 20, 24); }

    private void put (Line l, double indent, double height) {
        l.indent = indent;
        l.height = height;
        var b = blocks[blocks.length - 1];
        b.lines.add (l);
        b.height += height;
    }

    /// Puts the blocks on pages. Nothing is added after this.
    public void finish () {
        double bottom = height - MARGIN - 16;        // the page's number goes under this
        double y = MARGIN;
        var page = new GenericArray<Placed> ();
        for (int i = 0; i < blocks.length; i++) {
            var b = blocks[i];
            if (y + b.height > bottom && y > MARGIN && b.height <= bottom - MARGIN) { laid.add (page); page = new GenericArray<Placed> (); y = MARGIN; }
            for (int k = 0; k < b.lines.length; k++) {
                if (y + b.lines[k].height > bottom && y > MARGIN) {
                    if (b.lines[k].indent < 0) continue;      // no page for a gap alone
                    laid.add (page);
                    page = new GenericArray<Placed> ();
                    y = MARGIN;
                }
                var p = new Placed ();
                p.line = b.lines[k];
                p.y = y;
                page.add (p);
                y += b.lines[k].height;
            }
        }
        laid.add (page);
    }

    public void draw (Cairo.Context cr, int page) {
        cr.set_source_rgb (0, 0, 0);
        var list = laid[page];
        for (int i = 0; i < list.length; i++) {
            var l = list[i].line;
            if (l.layout != null) {
                cr.move_to (MARGIN + l.indent, list[i].y);
                Pango.cairo_show_layout (cr, l.layout);
            } else if (l.indent >= 0) {
                cr.set_line_width (0.5);
                cr.move_to (MARGIN + l.indent, list[i].y + l.height - 4);
                cr.line_to (width - MARGIN, list[i].y + l.height - 4);
                cr.stroke ();
            }
        }
        if (pages > 1) {
            var foot = new Pango.Layout (context);
            foot.set_font_description (Pango.FontDescription.from_string ("Sans 9"));
            foot.set_text ("%d of %d".printf (page + 1, pages), -1);
            int w, h;
            foot.get_pixel_size (out w, out h);
            cr.move_to ((width - w) / 2, height - MARGIN);
            Pango.cairo_show_layout (cr, foot);
        }
    }

    public delegate Pages Lay (Pango.Context context);

    /// The pages `lay` makes, as a PDF, sizes in points. The file is put in its place once it's whole.
    public static void write_pdf (string path, double width, double height, Lay lay) throws Error {
        var part = path + ".part";
        var surface = new Cairo.PdfSurface (part, width, height);
        var cr = new Cairo.Context (surface);
        var p = lay (Pango.cairo_create_context (cr));
        for (int i = 0; i < p.pages; i++) { p.draw (cr, i); cr.show_page (); }
        surface.finish ();
        if (surface.status () != Cairo.Status.SUCCESS || cr.status () != Cairo.Status.SUCCESS) {
            FileUtils.remove (part);
            throw new FileError.FAILED ("The PDF couldn't be written: %s".printf (surface.status ().to_string ()));
        }
        if (FileUtils.rename (part, path) != 0) {
            FileUtils.remove (part);
            throw new FileError.FAILED ("The PDF couldn't be put in its place");
        }
    }
}

}

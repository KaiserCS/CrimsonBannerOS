// SPDX-License-Identifier: GPL-3.0-or-later
// The printed sheet and its answer key, laid out in points for any size of paper. The window prints it, or it's written as
// a PDF. A question is never split across two pages unless it's longer than a page.
namespace Quizzes {

public class Sheet : Object {
    public const double MARGIN = 54;

    private class Line : Object {
        public Pango.Layout? layout;     // null: a rule to write on
        public double indent;
        public double height;
    }

    /// Lines kept together: a question with its choices.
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
    private GenericArray<GenericArray<Placed>> laid = new GenericArray<GenericArray<Placed>> ();
    private Pango.Context context;

    public int pages { get { return laid.length; } }

    /// key: the answers rather than the questions. named: room for a name and the date at the top.
    public Sheet (Pango.Context context, Quiz quiz, bool key, bool named, double width, double height) {
        this.context = context;
        this.width = width;
        this.height = height;
        Pango.cairo_context_set_resolution (context, 72);       // so a font's points are the page's
        var blocks = new GenericArray<Block> ();
        var head = new Block ();
        var title = quiz.title.strip () == "" ? "Quiz" : quiz.title.strip ();
        add (head, key ? title + ": answers" : title, "Sans Bold 17", 0, 6);
        if (!key && quiz.about.strip () != "") add (head, quiz.about.strip (), "Sans 10", 0, 6);
        if (!key && named) add (head, "Name ______________________________     Date ________________", "Sans 10", 0, 10, 12);
        add_space (head, 10);
        blocks.add (head);
        var list = quiz.ready ();
        for (int i = 0; i < list.length; i++) blocks.add (key ? answer_block (list[i], i + 1) : question_block (list[i], i + 1));
        place (blocks);
    }

    private Block question_block (Question q, int n) {
        var b = new Block ();
        add (b, "%d. %s".printf (n, q.prompt.strip ()), "Sans Bold 11", 0, 5);
        if (q.kind == Kind.CHOICE) {
            int at;
            var list = q.written_choices (out at);
            for (int i = 0; i < list.length; i++) add (b, "%s.  %s".printf (letter (i), list[i]), "Sans 11", 20, 4);
        } else {
            for (int i = 0; i < (q.kind == Kind.SHORT ? 2 : 5); i++) rule (b);
        }
        add_space (b, 14);
        return b;
    }

    private Block answer_block (Question q, int n) {
        var b = new Block ();
        add (b, "%d. %s".printf (n, q.prompt.strip ()), "Sans 10", 0, 3);
        var a = q.answer_text ();
        if (a == "") a = "For discussion";
        add (b, a, "Sans Bold 11", 20, 3);
        if (q.source.strip () != "") add (b, "Source: " + q.source.strip (), "Sans Italic 9", 20, 3);
        add_space (b, 10);
        return b;
    }

    private void add (Block b, string text, string font, double indent, double after, double before = 0) {
        if (before > 0) add_space (b, before);
        var l = new Line ();
        l.layout = new Pango.Layout (context);
        l.layout.set_font_description (Pango.FontDescription.from_string (font));
        l.layout.set_width ((int) ((width - 2 * MARGIN - indent) * Pango.SCALE));
        l.layout.set_wrap (Pango.WrapMode.WORD_CHAR);
        l.layout.set_text (text, -1);
        int w, h;
        l.layout.get_size (out w, out h);
        l.indent = indent;
        l.height = (double) h / Pango.SCALE + after;
        b.lines.add (l);
        b.height += l.height;
    }

    private void add_space (Block b, double height) {
        var l = new Line ();
        l.indent = -1;          // drawn as nothing
        l.height = height;
        b.lines.add (l);
        b.height += height;
    }

    private void rule (Block b) {
        var l = new Line ();
        l.indent = 20;
        l.height = 24;
        b.lines.add (l);
        b.height += l.height;
    }

    private void place (GenericArray<Block> blocks) {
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

    /// The whole sheet as a PDF, sizes in points.
    public static void write_pdf (string path, Quiz quiz, bool key, bool named, double width, double height) throws Error {
        var part = path + ".part";
        var surface = new Cairo.PdfSurface (part, width, height);
        var cr = new Cairo.Context (surface);
        var sheet = new Sheet (Pango.cairo_create_context (cr), quiz, key, named, width, height);
        for (int i = 0; i < sheet.pages; i++) { sheet.draw (cr, i); cr.show_page (); }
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

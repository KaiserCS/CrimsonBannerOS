// SPDX-License-Identifier: GPL-3.0-or-later
// A made-up document for --example and the tests: a tenants' association's handbook with a form on its last page.
namespace Folio.Example {

private void words (Cairo.Context cr, string text, double x, ref double y, double w, double size, bool bold = false, string font = "Serif") {
    var l = Drawing.layout (cr, text, font, size, w, bold);
    l.set_spacing ((int) (size * 0.3 * Pango.SCALE));
    cr.set_source_rgb (0.1, 0.1, 0.12);
    cr.move_to (x, y);
    Pango.cairo_show_layout (cr, l);
    Pango.Rectangle r;
    l.get_extents (null, out r);
    y += r.height / (double) Pango.SCALE + size * 0.7;
}

/// Its pages, drawn by Cairo.
public void write (string path) throws Error {
    var s = new Cairo.PdfSurface (path, 595, 842);
    s.set_metadata (Cairo.PdfMetadata.TITLE, "Tenants’ handbook");
    s.set_metadata (Cairo.PdfMetadata.AUTHOR, "Ashford Tenants’ Association");
    var cr = new Cairo.Context (s);
    string[] heads = { "Tenants’ handbook", "Repairs", "Meetings", "Joining" };
    int[] at = new int[4];
    for (int p = 0; p < 4; p++) at[p] = s.add_outline (Cairo.PDF_OUTLINE_ROOT, heads[p], "page=%d pos=[60 60]".printf (p + 1), p == 0 ? Cairo.PdfOutlineFlags.OPEN : 0);
    s.add_outline (at[1], "Urgent repairs", "page=2 pos=[60 330]", 0);

    double y = 70;
    cr.set_source_rgb (0.78, 0.06, 0.18);
    cr.rectangle (60, 52, 475, 6);
    cr.fill ();
    words (cr, heads[0], 60, ref y, 475, 30, true, "Sans");
    words (cr, "Ashford Tenants’ Association, 2027 edition", 60, ref y, 475, 12, false, "Sans");
    y += 16;
    words (cr, "This handbook is for everyone who rents in the Ashford blocks. It says how to get a repair done, how the association decides things, and how to join.", 60, ref y, 475, 13);
    words (cr, "The association belongs to its members. It has no paid staff. Everything in these pages was agreed at a general meeting, and any member can ask for it to be changed at the next one.", 60, ref y, 475, 13);
    words (cr, "What’s inside", 60, ref y, 475, 17, true, "Sans");
    string[] list = { "Repairs: who to tell, and how long it should take", "Meetings: when they are, and how votes are counted", "Joining: the form, and what your subscription pays for" };
    for (int i = 0; i < list.length; i++) {
        double was = y;
        cr.tag_begin (Cairo.TAG_LINK, "page=%d pos=[60 60]".printf (i + 2));
        words (cr, "%d.  %s".printf (i + 1, list[i]), 74, ref y, 450, 13);
        cr.tag_end (Cairo.TAG_LINK);
        if (y < was) break;
    }
    y += 6;
    cr.tag_begin (Cairo.TAG_LINK, "uri='https://example.org/ashford'");
    words (cr, "The latest edition is at example.org/ashford", 60, ref y, 475, 12);
    cr.tag_end (Cairo.TAG_LINK);
    cr.show_page ();

    y = 60;
    words (cr, "Repairs", 60, ref y, 475, 24, true, "Sans");
    words (cr, "Tell the repairs desk first, in writing if you can, and keep a copy. Give your block and flat, what’s wrong, and when somebody can come in. The desk answers within two working days.", 60, ref y, 475, 13);
    words (cr, "If nobody has come after the time in the table, tell your block’s delegate. The delegate takes it to the landlord’s office, and the association keeps a list of every repair that’s late.", 60, ref y, 475, 13);
    y = double.max (y, 318);
    words (cr, "Urgent repairs", 60, ref y, 475, 17, true, "Sans");
    words (cr, "No heat in winter, no water, a gas smell or a door that won’t lock is urgent at any hour. Ring the night number. For gas, leave the flat first.", 60, ref y, 475, 13);
    y += 6;
    string[] rows = { "Kind of repair", "Within", "No heat, water or power", "24 hours", "A leak", "3 days", "Lifts and shared doors", "5 days", "Everything else", "28 days" };
    for (int i = 0; i < rows.length; i += 2) {
        double t = y;
        if (i == 0) { cr.set_source_rgb (0.92, 0.92, 0.94); cr.rectangle (60, t - 5, 475, 26); cr.fill (); }
        words (cr, rows[i], 70, ref t, 300, 12, i == 0, "Sans");
        t = y;
        words (cr, rows[i + 1], 400, ref t, 130, 12, i == 0, "Sans");
        y += 26;
        cr.set_source_rgb (0.75, 0.75, 0.78);
        cr.set_line_width (0.7);
        cr.move_to (60, y - 5);
        cr.line_to (535, y - 5);
        cr.stroke ();
    }
    y += 14;
    words (cr, "Night number: 555 0142. Caretaker: R. Okafor, flat 12, Block C.", 60, ref y, 475, 13);
    cr.show_page ();

    y = 60;
    words (cr, "Meetings", 60, ref y, 475, 24, true, "Sans");
    words (cr, "General meetings are on the first Tuesday of every other month, at 7 in the evening, in the hall under Block A. Every member has one vote, whatever the size of the flat.", 60, ref y, 475, 13);
    words (cr, "A decision needs more votes for it than against it, and at least thirty members in the hall. Changing these rules needs two thirds.", 60, ref y, 475, 13);
    words (cr, "Anybody who can’t come can ask their delegate to read out a letter. Letters are kept with the minutes.", 60, ref y, 475, 13);
    double[] votes = { 41, 12, 5 };
    string[] names = { "For", "Against", "Abstained" };
    y += 12;
    words (cr, "The last vote: a rent strike fund", 60, ref y, 475, 15, true, "Sans");
    for (int i = 0; i < 3; i++) {
        double t = y;
        words (cr, names[i], 60, ref t, 90, 12, false, "Sans");
        cr.set_source_rgb (i == 0 ? 0.78 : 0.62, i == 0 ? 0.06 : 0.62, i == 0 ? 0.18 : 0.66);
        cr.rectangle (150, y - 1, votes[i] * 7.5, 18);
        cr.fill ();
        t = y;
        words (cr, "%d".printf ((int) votes[i]), 158 + votes[i] * 7.5, ref t, 60, 12, true, "Sans");
        y += 28;
    }
    cr.show_page ();

    y = 60;
    words (cr, "Joining", 60, ref y, 475, 24, true, "Sans");
    words (cr, "Fill this in and give it to your delegate, or send it to the association.", 60, ref y, 475, 13);
    string[] asks = { "Name", "Flat", "Block", "Anything we should know" };
    double[] tops = { 150, 200, 250, 300 };
    for (int i = 0; i < 4; i++) { double t = tops[i]; words (cr, asks[i], 60, ref t, 130, 12, true, "Sans"); }
    double t2 = 402;
    words (cr, "Subscription", 60, ref t2, 130, 12, true, "Sans");
    t2 = 402; words (cr, "Full, 4 a month", 224, ref t2, 150, 12, false, "Sans");
    t2 = 402; words (cr, "Reduced, 1 a month", 394, ref t2, 150, 12, false, "Sans");
    t2 = 442; words (cr, "I’d like to help at meetings", 224, ref t2, 300, 12, false, "Sans");
    t2 = 520; words (cr, "Signature", 60, ref t2, 130, 12, true, "Sans");
    cr.set_source_rgb (0.4, 0.4, 0.44);
    cr.set_line_width (0.8);
    cr.move_to (200, 540);
    cr.line_to (460, 540);
    cr.stroke ();
    cr.show_page ();
    s.finish ();
    if (s.status () != Cairo.Status.SUCCESS) throw new Trouble.FAILED ("the example couldn't be made");
}

/// The example with its form's fields, as a file in the working folder.
public async string make (Tools tools) throws Error {
    var plain = tools.fresh ("example") + ".pdf";
    write (tools.at (plain));
    var o = new Objects (tools, plain, null);
    yield o.open ();
    yield o.need_pages (o.pages);
    var root = Objects.ref_of (o.trailer.get_member ("/Root"));
    yield o.need ({ root });
    var last = o.pages[3];
    int n = o.highest + 1;
    var parts = new StringBuilder ("{");
    var refs = new StringBuilder ();
    var kids = new StringBuilder ();
    string look = "\"/MK\":{\"/BC\":[0.55,0.55,0.6],\"/BG\":[0.96,0.96,0.98]},\"/BS\":{\"/W\":1}";
    // name, what's in it, x, y (up from the foot), width, height
    string[,] fields = {
        { "name", "\"/FT\":\"/Tx\",\"/TU\":\"u:Your name\"", "200 674 460 698" },
        { "flat", "\"/FT\":\"/Tx\",\"/TU\":\"u:Flat number\",\"/MaxLen\":4,\"/Ff\":16777216", "200 624 296 648" },
        { "block", "\"/FT\":\"/Ch\",\"/TU\":\"u:Block\",\"/Ff\":131072,\"/Opt\":[[\"u:a\",\"u:Block A\"],[\"u:b\",\"u:Block B\"],[\"u:c\",\"u:Block C\"]]", "200 574 360 598" },
        { "note", "\"/FT\":\"/Tx\",\"/TU\":\"u:Anything we should know\",\"/Ff\":4096", "200 474 535 548" }
    };
    for (int i = 0; i < 4; i++) {
        parts.append ("\"obj:%d 0 R\":{\"value\":{\"/Type\":\"/Annot\",\"/Subtype\":\"/Widget\",\"/F\":4,\"/P\":\"%s\",\"/T\":\"u:%s\",%s,%s,\"/DA\":\"u:0 0 0 rg /Helv 0 Tf\",\"/Rect\":[%s]}},".printf (n, last, fields[i, 0], fields[i, 1], look, fields[i, 2].replace (" ", ",")));
        refs.append ("\"%d 0 R\",".printf (n));
        kids.append ("\"%d 0 R\",".printf (n));
        n++;
    }
    // what a ticked and an empty box look like
    int on = n++, off = n++;
    string frame = "0.96 0.96 0.98 rg 0.5 0.5 13 13 re f 0.55 0.55 0.6 RG 1 w 0.5 0.5 13 13 re S";
    string[] drawn = { frame + " 0.78 0.06 0.18 RG 2 w 3.5 7 m 6 3.8 l 10.5 10.5 l S", frame };
    for (int i = 0; i < 2; i++) parts.append ("\"obj:%d 0 R\":{\"stream\":{\"dict\":{\"/Type\":\"/XObject\",\"/Subtype\":\"/Form\",\"/BBox\":[0,0,14,14]},\"data\":\"%s\"}},".printf (i == 0 ? on : off, Base64.encode (drawn[i].data)));
    int group = n++, full = n++, less = n++, help = n++;
    parts.append ("\"obj:%d 0 R\":{\"value\":{\"/FT\":\"/Btn\",\"/Ff\":49152,\"/T\":\"u:subscription\",\"/TU\":\"u:Subscription\",\"/V\":\"/Off\",\"/Kids\":[\"%d 0 R\",\"%d 0 R\"]}},".printf (group, full, less));
    string[] states = { "full", "reduced", "Yes" }, spots = { "200,426,214,440", "370,426,384,440", "200,386,214,400" };
    int[] who = { full, less, help };
    for (int i = 0; i < 3; i++) {
        var extra = i < 2 ? "\"/Parent\":\"%d 0 R\"".printf (group) : "\"/FT\":\"/Btn\",\"/T\":\"u:help\",\"/TU\":\"u:I'd like to help at meetings\",\"/V\":\"/Off\"";
        parts.append ("\"obj:%d 0 R\":{\"value\":{\"/Type\":\"/Annot\",\"/Subtype\":\"/Widget\",\"/F\":4,\"/P\":\"%s\",%s,\"/AS\":\"/Off\",\"/AP\":{\"/N\":{\"/%s\":\"%d 0 R\",\"/Off\":\"%d 0 R\"}},\"/Rect\":[%s]}},".printf (who[i], last, extra, states[i], on, off, spots[i]));
        refs.append ("\"%d 0 R\",".printf (who[i]));
    }
    kids.append ("\"%d 0 R\",\"%d 0 R\"".printf (group, help));
    refs.truncate (refs.len - 1);
    var page = new Json.Node (Json.NodeType.OBJECT);
    page.set_object (o.object (last));
    var top = new Json.Node (Json.NodeType.OBJECT);
    top.set_object (o.object (root));
    var p = Json.to_string (page, false), r = Json.to_string (top, false);
    parts.append ("\"obj:%s\":{\"value\":%s,\"/Annots\":[%s]}},".printf (last, p.substring (0, p.length - 1), refs.str));
    parts.append ("\"obj:%s\":{\"value\":%s,\"/AcroForm\":{\"/DA\":\"u:0 0 0 rg /Helv 0 Tf\",\"/Fields\":[%s]}}}}".printf (root, r.substring (0, r.length - 1), kids.str));
    var parser = new Json.Parser ();
    parser.load_from_data (parts.str, -1);
    var json = tools.fresh ("example") + ".json";
    FileUtils.set_contents (tools.at (json), o.update (parser.get_root ().get_object ()));
    var made = tools.fresh ("example") + ".pdf";
    yield tools.qpdf ({ plain, "--update-from-json=" + json, made });
    FileUtils.unlink (tools.at (json));
    FileUtils.unlink (tools.at (plain));
    return made;
}

}

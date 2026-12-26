// SPDX-License-Identifier: GPL-3.0-or-later
// Folio's model, tested: marks, pages and undo, and then real PDFs written by qpdf and read back by the reader: marks, a
// form, turned and moved pages, passwords, bookmarks, and that what's redacted or left out is gone from the file.
using Folio;

MainLoop loop;

delegate void End () throws Error;

/// An async test has ended.
void over (End end) {
    try { end (); } catch (Error e) { error ("%s", e.message); }
    loop.quit ();
}

class Desk : Object {
    public Tools tools;
    public Folio.Source first;
    public Work work = new Work ();

    /// The example, or a file of the folder, opened.
    public static async Desk open (Tools? tools = null, string? file = null, string? password = null) throws Error {
        var d = new Desk ();
        d.tools = tools ?? new Tools ();
        d.first = new Folio.Source (d.tools, file ?? yield Example.make (d.tools), "Example");
        yield d.first.open (password);
        assert (d.first.locked_why == "");
        d.work.sources.add (d.first);
        d.work.begin (first_state (d.work, d.first), true);
        return d;
    }

    /// Saved, and what was saved opened.
    public async Desk again (Options? how = null, string? password = null) throws Error {
        var file = yield new Writer (work, tools, work.now, how).write ();
        return yield Desk.open (tools, file, password);
    }

    public int page (int i) { return work.now.places[i].id; }

    public Field field (string name) {
        foreach (var f in first.fields) if (f.name == name) return f;
        error ("no field %s", name);
    }

    /// Everything readable in a file, its streams opened up.
    public async string insides (string file) throws Error {
        var plain = tools.fresh ("plain") + ".pdf";
        yield tools.qpdf ({ file, "--qdf", "--object-streams=disable", "--stream-data=uncompress", plain });
        uint8[] data;
        FileUtils.get_data (tools.at (plain), out data);
        foreach (var b in data) if (b == 0) b = 32;
        var s = new StringBuilder ();
        foreach (var b in data) s.append_c (b == 0 || b > 126 ? '.' : (char) b);
        return s.str;
    }
}

Mark mark (Kind k, int on, Rect box, string text = "") {
    var m = new Mark (k, on);
    m.box = box;
    m.text = text;
    return m;
}

Mark run (Kind k, int on, double[] p) {
    var m = new Mark (k, on);
    m.runs.add (new Run (p));
    m.measure ();
    return m;
}

bool about (double a, double b, double off = 0.6) { return Math.fabs (a - b) <= off; }
bool same (Rect a, Rect b) { return about (a.x, b.x) && about (a.y, b.y) && about (a.w, b.w) && about (a.h, b.h); }

/// How dark a spot on a page is, from 0 (black) to 255, as the reader draws it.
async int shade (Folio.Source s, int page, double x, double y, int[]? hide = null) throws Error {
    var i = yield s.picture (page, 1, (int) x, (int) y, 1, 1, 0, hide ?? new int[0], null);
    i.flush ();
    unowned uint8[] d = i.get_data ();
    return (d[0] + d[1] + d[2]) / 3;
}

async void t_work () throws Error {
    var d = yield Desk.open ();
    var w = d.work;
    assert (!w.unsaved && !w.can_undo && w.now.places.length == 4);
    w.add (mark (Kind.BOX, d.page (0), Rect (1, 2, 30, 40)));
    var id = w.now.marks[0].id;
    assert (w.unsaved && w.undo_name == "box");
    w.change (w.now.marks[0].moved (5, 5), "move");
    assert (w.now.marks.length == 1 && w.now.mark (id).box.x == 6);
    var reply = mark (Kind.REPLY, d.page (0), Rect (0, 0, 0, 0), "Yes");
    reply.reply_to = id;
    w.add (reply);
    w.remove ({ id });
    assert (w.now.marks.length == 0 && w.undo_name == "delete box");
    w.undo ();
    assert (w.now.marks.length == 2 && w.redo_name == "delete box");
    w.undo (); w.undo ();
    assert (w.now.mark (id).box.x == 1);
    w.undo ();
    assert (!w.unsaved && !w.can_undo && w.can_redo);

    // pages
    int a = d.page (0), b = d.page (1), c = d.page (2), e = d.page (3);
    assert (w.move_pages ({ 0, 2 }, 4)[0] == 2);
    assert (d.page (0) == b && d.page (1) == e && d.page (2) == a && d.page (3) == c);
    w.undo ();
    w.move_pages ({ 1 }, 1);
    w.move_pages ({ 1 }, 2);
    assert (!w.can_undo);                       // it's where it was
    w.move_pages ({ 3 }, 0);
    assert (d.page (0) == e);
    assert (!w.remove_pages ({ 0, 1, 2, 3 }) && w.remove_pages ({ 0, 3 }) && w.now.places.length == 2);
    w.turn_pages ({ 0 }, -1);
    assert (w.now.places[0].turn == 3 && w.now.places[0].w == w.now.places[0].file_h);
    double x, y, fx, fy;
    for (int t = 0; t < 4; t++) {
        var p = new Place (99, d.first, 0, t);
        p.outward (10, 20, out x, out y);
        p.inward (x, y, out fx, out fy);
        assert (about (fx, 10, 1e-9) && about (fy, 20, 1e-9) && x >= 0 && y >= 0 && x <= p.w && y <= p.h);
    }
    d.tools.clear ();
}

/// Which letter these words start at. A line may break between any two of them: where depends on this computer's fonts.
int start_of (PageText t, string phrase) {
    int at = t.text.replace ("\n", " ").index_of (phrase);
    assert (at >= 0);
    return t.text.substring (0, at).char_count ();
}

async void t_reader () throws Error {
    var d = yield Desk.open ();
    var t = yield d.first.words (1);
    assert (t.text.has_prefix ("Repairs\n") && t.letters.length * 4 == t.at.length);
    int at = start_of (t, "urgent at any hour"), a, b;
    t.word (at + 2, out a, out b);
    assert (t.between (a, b) == "urgent");
    var box = t.boxes (a, b);
    assert (box.length == 4 && box[2] > 20 && box[2] < 60);
    double off;
    int near = t.nearest (box[0] + 1, box[1] + 5, out off);
    assert (near == a && off == 0);
    t.line (at, out a, out b);
    assert (t.boxes (a, b).length == 4);
    assert (t.boxes (a, b + 30).length >= 8);
    assert ((yield d.first.find (1, "URGENT", false, false)).length == 2);
    assert ((yield d.first.find (1, "Urgent", true, false)).length == 1);
    assert ((yield d.first.find (1, "repair", false, true)).length < (yield d.first.find (1, "repair", false, false)).length);
    var links = yield d.first.links (0);
    assert (links.length >= 4 && links[links.length - 1].page == 1);
    assert (links[0].web == "https://example.org/ashford");
    var outline = d.first.about.get_array_member ("outline");
    assert (outline.get_length () == 4 && outline.get_object_element (1).get_array_member ("inside").get_length () == 1);
    assert (d.work.now.bookmarks.length == 4 && d.work.now.bookmarks[1].inside[0].on == d.page (1));
    // two questions at once are each answered with their own
    string one = "", two = "";
    d.first.words.begin (2, (o, r) => { try { one = d.first.words.end (r).text; } catch (Error e) { } });
    var other = new Folio.Source (d.tools, d.first.file, "x");
    yield other.open (null);
    two = (yield d.first.words (3)).text;
    assert (one.has_prefix ("Meetings") && two.has_prefix ("Joining"));
    // it's started again when it stops
    d.first.stop ();
    assert ((yield d.first.find (1, "caretaker", false, false)).length == 1);
    d.tools.clear ();
}

async void t_reader_refused () throws Error {
    var t = new Tools ();
    FileUtils.set_contents (t.at ("not.pdf"), "This isn't a PDF.");
    try {
        yield new Folio.Source (t, "not.pdf", "x").open (null);
        assert_not_reached ();
    } catch (Trouble.BROKEN e) { }
    t.clear ();
    assert (!FileUtils.test (t.folder, FileTest.EXISTS));
}

async void t_saved_marks () throws Error {
    var d = yield Desk.open ();
    var w = d.work;
    int p = d.page (1);
    var words = yield d.first.words (1);
    int at = start_of (words, "keep a copy");
    w.add (run (Kind.HIGHLIGHT, p, words.boxes (at, at + 10)));
    var text = mark (Kind.TEXT, p, Rect (300, 60, 200, 30), "Größe ✓ Привет");
    text.who = "Zoë";
    w.add (text);
    w.add (run (Kind.PEN, p, { 100, 700, 150, 650, 200, 720 }));
    w.add (run (Kind.ARROW, p, { 300, 600, 400, 560 }));
    var oval = mark (Kind.OVAL, p, Rect (380, 400, 100, 40));
    oval.fill = "#000000";
    w.add (oval);
    w.add (mark (Kind.STAMP, p, Rect (350, 700, 150, 40), "Approved"));
    var note = mark (Kind.NOTE, p, Rect (30, 70, 20, 20), "Is this right?\nI think so");
    w.add (note);
    var reply = mark (Kind.REPLY, p, note.box, "Yes");
    reply.reply_to = note.id;
    w.add (reply);

    var two = yield d.again ();
    var now = two.work.now;
    assert (now.marks.length == 8 && now.marks_on (two.page (1)).length == 8);
    for (int i = 0; i < 8; i++) {
        assert (now.marks[i].kind == w.now.marks[i].kind && now.marks[i].id == w.now.marks[i].id && now.marks[i].text == w.now.marks[i].text);
        assert (!now.marks[i].touched && same (now.marks[i].box, w.now.marks[i].box));
    }
    assert (now.marks[1].who == "Zoë" && now.marks[7].reply_to == note.id && now.marks[0].when != "");
    assert ((yield shade (two.first, 1, 430, 420)) < 10);
    // drawn without some of its annotations, and with them again after an undo
    assert ((yield shade (two.first, 1, 430, 420, { 4 })) > 60 && (yield shade (two.first, 1, 430, 420, { 3, 5 })) < 10);
    assert ((yield shade (two.first, 1, 430, 420, { 3, 4 })) > 60 && (yield shade (two.first, 1, 430, 420)) < 10);

    // changed again after it's saved: moved, reworded and deleted
    two.work.change (now.mark (oval.id).moved (0, 100), "move");
    two.work.remove ({ note.id });
    assert (two.work.now.hidden (two.work.now.places[1]).length == 3);
    var three = yield two.again ();
    assert (three.work.now.marks.length == 6 && three.work.now.mark (oval.id).box.y == 500);
    assert ((yield shade (three.first, 1, 430, 420)) > 60 && (yield shade (three.first, 1, 430, 520)) < 10);

    // made part of the page
    var how = new Options ();
    how.flat = true;
    var flat = yield d.again (how);
    assert (flat.work.now.marks.length == 0 && (yield shade (flat.first, 1, 430, 420)) < 10);
    d.tools.clear ();
}

async void t_saved_others_marks () throws Error {
    // as another program writes them, on a page whose own Rotate is a quarter
    var d = yield Desk.open ();
    d.work.turn_pages ({ 0 }, 1);
    var t = yield d.again ();
    var o = t.first.objects;
    int n = o.highest + 1;
    var page = new Json.Node (Json.NodeType.OBJECT);
    page.set_object (o.object (o.pages[0]));
    var p = Json.to_string (page, false).replace ("\"/Annots\"", "\"/Old\"");
    var json = ("{\"obj:%d 0 R\":{\"value\":{\"/Type\":\"/Annot\",\"/Subtype\":\"/Square\",\"/Rect\":[100,200,150,260],\"/C\":[0,0,1],\"/F\":4,\"/T\":\"b:FEFF005A\",\"/Contents\":\"u:Look\\rhere\"}}," +
        "\"obj:%d 0 R\":{\"value\":{\"/Type\":\"/Annot\",\"/Subtype\":\"/Ink\",\"/Rect\":[0,0,60,60],\"/InkList\":[[10,20,30,40]],\"/BS\":{\"/W\":5}}}," +
        "\"obj:%s\":{\"value\":%s,\"/Annots\":[\"%d 0 R\",\"%d 0 R\",{\"/Type\":\"/Annot\",\"/Subtype\":\"/Popup\",\"/Rect\":[0,0,9,9],\"/Parent\":\"%d 0 R\"}]}}}").printf (n, n + 1, o.pages[0], p.substring (0, p.length - 1), n, n + 1, n);
    var parser = new Json.Parser ();
    parser.load_from_data (json, -1);
    FileUtils.set_contents (t.tools.at ("o.json"), o.update (parser.get_root ().get_object ()));
    yield t.tools.qpdf ({ t.first.file, "--update-from-json=o.json", "others.pdf" });
    var x = yield Desk.open (t.tools, "others.pdf");
    var marks = x.work.now.marks;
    assert (marks.length == 2 && marks[0].kind == Kind.BOX && marks[0].colour == "#0000FF" && marks[0].text == "Look\nhere");
    assert (same (marks[0].box, Rect (200, 100, 60, 50)) && marks[1].width == 5);
    // taken over when it's moved, and the pop-up goes with one that's deleted
    x.work.change (marks[1].moved (10, 0), "move");
    x.work.remove ({ marks[0].id });
    var y = yield x.again ();
    assert (y.work.now.marks.length == 1 && y.work.now.marks[0].kind == Kind.PEN && about (y.work.now.marks[0].runs[0].p[0], 30));
    assert (!("/Popup" in (yield y.insides (y.first.file))));
    d.tools.clear ();
}

async void t_saved_form () throws Error {
    var d = yield Desk.open ();
    assert (d.first.fields.length == 6 && d.field ("subscription").widgets.length == 2);
    var flat = d.field ("flat");
    assert (flat.comb && flat.most == 4 && flat.tip == "Flat number" && d.field ("note").lines);
    assert (d.field ("block").shown ("b") == "Block B");
    d.work.answer (d.field ("name").key, "Zoë Иванова");
    d.work.answer (d.field ("block").key, "b");
    d.work.answer (d.field ("note").key, "One\nTwo");
    d.work.answer (d.field ("subscription").key, "reduced");
    d.work.answer (d.field ("help").key, "Yes");
    d.work.turn_pages ({ 3 }, 1);
    var t = yield d.again ();
    assert (t.field ("name").value == "Zoë Иванова" && t.field ("block").value == "b" && t.field ("note").value == "One\nTwo");
    assert (t.field ("subscription").value == "reduced" && t.field ("help").value == "Yes" && t.field ("flat").value == "");
    // and drawn: the box beside "Reduced" has a tick in it and the other hasn't
    var w = t.field ("subscription").widgets;
    int[] red = { 0, 0 };
    for (int i = 0; i < 2; i++) {
        var pic = yield t.first.picture (3, 2, (int) (w[i].box.x * 2), (int) (w[i].box.y * 2), 28, 28, 0, {}, null);
        pic.flush ();
        unowned uint8[] data = pic.get_data ();
        for (int k = 0; k < 28 * 28; k++) if (data[k * 4 + 2] > 150 && data[k * 4 + 1] < 100) red[i]++;
    }
    assert (red[0] == 0 && red[1] > 5);
    // unticked again
    t.work.answer (t.field ("help").key, "");
    assert ((yield t.again ()).field ("help").value == "");
    d.tools.clear ();
}

async void t_saved_pages () throws Error {
    var d = yield Desk.open ();
    var w = d.work;
    w.add (mark (Kind.STAMP, d.page (1), Rect (350, 700, 150, 40), "Approved"));
    w.move_pages ({ 3 }, 0);                    // Joining, the handbook, Repairs, Meetings
    w.turn_pages ({ 2 }, 1);
    w.repeat ({ 2 });
    w.remove_pages ({ 1 });
    w.insert (yield Make.blank (d.tools, 300, 400), 1);
    var t = yield d.again ();
    assert (t.first.count == 5 && t.first.width (1) == 300 && t.first.width (2) == 842);
    assert ((yield t.first.words (0)).text.has_prefix ("Joining") && (yield t.first.words (4)).text.has_prefix ("Meetings"));
    assert (t.first.fields.length == 6);
    var marks = t.work.now.marks;
    assert (marks.length == 2 && marks[0].id != marks[1].id && marks[0].on != marks[1].on);
    // a mark goes round with its page
    assert (same (marks[0].box, Rect (842 - 740, 350, 40, 150)));
    // the page that was left out isn't in the file, though a bookmark pointed at it
    var inside = yield t.insides (t.first.file);
    assert (inside.split ("/Type /Page\n").length == 6);

    var how = new Options ();
    how.only = { 0, 4 };
    var part = yield d.again (how);
    assert (part.first.count == 2 && (yield part.first.words (1)).text.has_prefix ("Meetings"));
    d.tools.clear ();
}

async void t_saved_joined () throws Error {
    var d = yield Desk.open ();
    var file = yield Example.make (d.tools);
    var other = new Folio.Source (d.tools, file, "Another");
    yield other.open (null);
    d.work.insert (other, 4);
    assert (d.work.now.places.length == 8 && d.work.sources.length == 2);
    d.work.answer (other.fields[0].key, "Second");
    var t = yield d.again ();
    assert (t.first.count == 8);
    int filled = 0;
    foreach (var f in t.first.fields) if (f.value == "Second") filled++;
    assert (filled == 1);
    d.tools.clear ();
}

async void t_saved_redacted () throws Error {
    var d = yield Desk.open ();
    var w = d.work;
    d.work.answer (d.field ("name").key, "Kept");
    var words = yield d.first.words (1);
    int at = start_of (words, "Okafor");
    w.add (run (Kind.REDACT, d.page (1), words.boxes (at, at + 5)));
    var spot = w.now.marks[0].box;
    var before = w.now;
    // saved before it's done, the mark isn't in the file and the words are
    assert ((yield d.again ()).work.now.marks.length == 0);
    assert ((yield Make.redact (d.tools, w)) == 1 && w.undo_name == "redaction");
    var t = yield d.again ();
    assert (t.first.count == 4 && (yield t.first.words (1)).text.strip () == "" && (yield t.first.words (2)).text.has_prefix ("Meetings"));
    assert ((yield shade (t.first, 1, spot.x + spot.w / 2, spot.y + spot.h / 2)) == 0);
    assert ((yield shade (t.first, 1, spot.x + spot.w / 2, spot.y - 20)) > 200);
    assert (t.first.about.get_string_member ("title") == "" && t.field ("name").value == "Kept");
    assert (t.work.now.bookmarks.length == 4 && t.work.now.bookmarks[1].on == t.page (1));
    var inside = yield t.insides (t.first.file);
    assert (inside.split ("/Type /Page\n").length == 5 && inside.split ("Tenants").length == 2);      // (a bookmark says it)
    w.undo ();
    assert (w.now == before);

    // a form on a redacted page: its answers go too
    var f = yield Desk.open (d.tools, yield Example.make (d.tools));
    f.work.answer (f.field ("name").key, "SecretName");
    f.work.add (run (Kind.REDACT, f.page (3), { 190, 140, 300, 40 }));
    yield Make.redact (f.tools, f.work);
    var g = yield f.again ();
    assert (g.first.fields.length == 0 && !("SecretName" in (yield g.insides (g.first.file))));
    d.tools.clear ();
}

async void t_saved_password () throws Error {
    var d = yield Desk.open ();
    var how = new Options ();
    how.lock_with = "röt fahne";
    var file = yield new Writer (d.work, d.tools, d.work.now, how).write ();
    foreach (var wrong in new string?[] { null, "rot" }) {
        try {
            yield new Folio.Source (d.tools, file, "x").open (wrong);
            assert_not_reached ();
        } catch (Trouble.PASSWORD e) { }
    }
    var t = yield Desk.open (d.tools, file, "röt fahne");
    // it keeps its password, however it's changed
    t.work.add (mark (Kind.BOX, t.page (0), Rect (10, 10, 50, 50)));
    assert ((yield t.again (null, "röt fahne")).work.now.marks.length == 1);
    t.work.turn_pages ({ 0 }, 1);
    var u = yield t.again (null, "röt fahne");
    assert (u.first.width (0) == 842);
    how = new Options ();
    how.unlock = true;
    assert ((yield t.again (how)).first.count == 4);
    d.tools.clear ();
}

async void t_saved_bookmarks_and_details () throws Error {
    var d = yield Desk.open ();
    var b = new GenericArray<Bookmark> ();
    b.add (new Bookmark ("Первая", d.page (2), 120));
    b[0].inside.add (new Bookmark ("Inside", d.page (0), 0));
    b.add (new Bookmark ("Last", d.page (3), 0));
    d.work.set_bookmarks (b, "bookmark");
    d.work.set_about ("Handbook", "", "Rents", "a, b");
    var t = yield d.again ();
    var s = t.work.now;
    assert (s.bookmarks.length == 2 && s.bookmarks[0].title == "Первая" && s.bookmarks[0].on == t.page (2) && about (s.bookmarks[0].down, 120, 1));
    assert (s.bookmarks[0].inside[0].on == t.page (0) && s.bookmarks[1].on == t.page (3));
    assert (s.title == "Handbook" && s.author == "" && s.subject == "Rents" && s.keywords == "a, b");
    d.tools.clear ();
}

async void t_pictures () throws Error {
    var t = new Tools ();
    var p = new Gdk.Pixbuf (Gdk.Colorspace.RGB, false, 8, 600, 300);
    p.fill (0x2040C0FF);
    p.save (t.at ("a.jpg"), "jpeg");
    p.save (t.at ("b.png"), "png");
    var s = yield Make.pictures (t, { File.new_for_path (t.at ("a.jpg")), File.new_for_path (t.at ("b.png")) });
    assert (s.count == 2 && s.width (0) == 288 && s.height (1) == 144);
    assert (about (yield shade (s, 0, 100, 100), (0x20 + 0x40 + 0xC0) / 3, 4) && about (yield shade (s, 1, 100, 100), (0x20 + 0x40 + 0xC0) / 3, 1));
    FileUtils.set_contents (t.at ("c.png"), "not a picture");
    try { yield Make.pictures (t, { File.new_for_path (t.at ("c.png")) }); assert_not_reached (); } catch (Trouble.BROKEN e) { }
    t.clear ();
}

async void combining () throws Error {
    var d = yield Desk.open ();
    var second = new Folio.Source (d.tools, yield Example.make (d.tools), "Second.pdf");
    yield second.open (null);
    var all = new GenericArray<Folio.Source> ();
    all.add (d.first);
    all.add (second);
    var w = new Work ();
    w.begin (combined (w, all), false);
    assert (w.unsaved && w.now.places.length == 8 && w.sources.length == 2 && w.now.bookmarks.length == 2);
    assert (w.now.bookmarks[1].title == "Second" && w.now.index_of (w.now.bookmarks[1].on) == 4 && w.now.bookmarks[1].inside.length > 0);
    // the same form twice: an answer in one isn't one in the other
    w.answer (second.fields[0].key, "Only the second");
    var saved = yield Desk.open (d.tools, yield new Writer (w, d.tools, w.now).write ());
    assert (saved.first.count == 8 && saved.work.now.bookmarks.length == 2);
    assert (saved.work.now.index_of (saved.work.now.bookmarks[1].on) == 4);
    int with = 0;
    foreach (var f in saved.first.fields) if (f.value == "Only the second") { with++; assert (f.widgets[0].page == 7); }
    assert (with == 1);
    var png = d.tools.at ("page.png");
    yield Make.picture_of (w.now, w.now.places[0], 72, png);
    var i = new Cairo.ImageSurface.from_png (png);
    assert (i.get_width () == (int) Math.ceil (w.now.places[0].w) && i.get_height () == (int) Math.ceil (w.now.places[0].h));
    second.stop ();
    saved.first.stop ();
    d.first.stop ();
    d.tools.clear ();
}

int main (string[] args) {
    Environment.set_variable ("XDG_CACHE_HOME", "/tmp/folio-test-%d".printf (Posix.getpid ()), true);
    // a container may allow no user namespaces, or none with a /proc of its own (the clean copy of Arch that packages are
    // built in); everywhere else the reader and qpdf are tested as they're shut in
    int status = 1;
    try { Process.spawn_command_line_sync ("bwrap --unshare-all --ro-bind / / --proc /proc --dev /dev --tmpfs /tmp true", null, null, out status); } catch (Error e) { }
    if (status != 0) {
        stderr.printf ("bubblewrap can't run here: tested without it\n");
        Environment.set_variable ("CRIMSON_FOLIO_SANDBOX", "off", true);
    }
    loop = new MainLoop ();
    Test.init (ref args);

    Test.add_func ("/frame", () => {
        for (int t = 0; t < 4; t++) {
            var f = new Frame ({ 10, 20, 110, 220 }, t);
            assert (f.width == (t % 2 == 0 ? 100 : 200) && f.height == (t % 2 == 0 ? 200 : 100));
            double x, y, vx, vy;
            f.to_file (12, 34, out x, out y);
            f.to_view (x, y, out vx, out vy);
            assert (about (vx, 12, 1e-9) && about (vy, 34, 1e-9));
            assert (same (f.rect_to_view (f.rect_to_file (Rect (5, 6, 30, 40))), Rect (5, 6, 30, 40)));
        }
        // the page's lower left is at the top left once it's turned a quarter
        double a, b;
        new Frame ({ 0, 0, 100, 200 }, 1).to_view (0, 0, out a, out b);
        assert (a == 0 && b == 0);
    });

    Test.add_func ("/signature/without-paper", () => {
        // grey paper, a dark stroke on it
        var s = new Cairo.ImageSurface (Cairo.Format.RGB24, 200, 100);
        var cr = new Cairo.Context (s);
        cr.set_source_rgb (0.8, 0.8, 0.78);
        cr.paint ();
        assert (Make.without_paper (s) == null);
        cr.set_source_rgb (0.1, 0.1, 0.3);
        cr.rectangle (50, 40, 60, 10);
        cr.fill ();
        var ink = Make.without_paper (s);
        assert (ink != null && ink.get_width () == 64 && ink.get_height () == 14);
        ink.flush ();
        uint32* a = (uint32*) ink.get_data ();
        int row = ink.get_stride () / 4;
        assert (a[0] == 0 && a[row * 7 + 30] >> 24 == 255);
    });

    Test.add_func ("/saved/combined", () => { combining.begin ((o, r) => over (() => combining.end (r))); loop.run (); });

    Test.add_func ("/marks/near", () => {
        var box = mark (Kind.BOX, 1, Rect (10, 10, 100, 100));
        assert (box.near (10, 50, 2) && !box.near (60, 60, 2) && !box.near (200, 50, 2));
        box.fill = "#FFFFFF";
        assert (box.near (60, 60, 2));
        assert (run (Kind.LINE, 1, { 0, 0, 100, 100 }).near (50, 52, 2) && !run (Kind.LINE, 1, { 0, 0, 100, 100 }).near (80, 20, 2));
        var oval = mark (Kind.OVAL, 1, Rect (0, 0, 100, 50));
        assert (oval.near (50, 1, 2) && !oval.near (50, 25, 2) && !oval.near (2, 2, 1));
    });

    Test.add_func ("/marks/moved-and-fitted", () => {
        var m = run (Kind.PEN, 1, { 10, 10, 20, 30 });
        m.touched = false;
        var n = m.moved (5, -5);
        assert (n.runs[0].p[0] == 15 && n.runs[0].p[3] == 25 && m.runs[0].p[0] == 10 && n.touched && !m.touched);
        var f = m.fitted (Rect (0, 0, 20, 40));
        assert (f.runs[0].p[2] == 20 && f.runs[0].p[3] == 40 && f.box.w == 20);
        var r = run (Kind.REDACT, 1, { 10, 10, 50, 20 }).moved (1, 2);
        assert (r.runs[0].p[0] == 11 && r.runs[0].p[1] == 12 && r.runs[0].p[2] == 50 && r.runs[0].p[3] == 20);
    });

    Test.add_func ("/marks/kept", () => {
        var m = run (Kind.PEN, 3, { 1.234, 2, 3, 4 });
        m.text = "Quotes \" and\nünïcode ✓";
        m.colour = "#123456";
        m.opacity = 0.5;
        m.turn = 3;
        var b = Mark.from_text (m.to_text (), 7);
        assert (b.on == 7 && b.text == m.text && b.colour == "#123456" && b.opacity == 0.5 && b.turn == 3 && b.runs[0].p[0] == 1.23);
        foreach (var bad in new string[] { "", "[]", "{", "4", "{\"v\":2,\"kind\":\"pen\",\"box\":[0,0,1,1]}", "{\"v\":1,\"kind\":\"cube\",\"box\":[0,0,1,1]}", "{\"v\":1,\"kind\":\"pen\"}", "{\"v\":1,\"kind\":\"pen\",\"box\":[0,0,1,1],\"runs\":[3]}" })
            assert (Mark.from_text (bad, 1) == null);
        assert (Mark.from_text ("{\"v\":1,\"kind\":\"box\",\"box\":[0,0,1,1],\"colour\":\"url(x)\"}", 1).colour == "#C8102E");
    });

    Test.add_func ("/pages/named", () => {
        var p = pages_from ("1-3, 7,5–4", 8);
        assert (p.length == 6 && p[2] == 2 && p[3] == 6 && p[4] == 4 && p[5] == 3);
        foreach (var bad in new string[] { "", "0", "9", "1-2-3", "two", "1-", " , " }) assert (pages_from (bad, 8) == null);
    });

    Test.add_func ("/dates", () => {
        assert (Folio.Source.date ("D:20261226094100+01'00'").has_prefix ("2026-12-26T09:41:00"));
        assert (Folio.Source.date ("D:20261226").has_prefix ("2026-12-26T00:00:00") && Folio.Source.date ("yesterday") == "" && Folio.Source.date ("") == "");
        assert (Writer.date ("2026-12-26T09:41:00Z") == "u:D:20261226094100Z");
    });

    Test.add_func ("/work", () => { t_work.begin ((o, r) => over (() => t_work.end (r))); loop.run (); });
    Test.add_func ("/reader", () => { t_reader.begin ((o, r) => over (() => t_reader.end (r))); loop.run (); });
    Test.add_func ("/reader/refused", () => { t_reader_refused.begin ((o, r) => over (() => t_reader_refused.end (r))); loop.run (); });
    Test.add_func ("/saved/marks", () => { t_saved_marks.begin ((o, r) => over (() => t_saved_marks.end (r))); loop.run (); });
    Test.add_func ("/saved/others-marks", () => { t_saved_others_marks.begin ((o, r) => over (() => t_saved_others_marks.end (r))); loop.run (); });
    Test.add_func ("/saved/form", () => { t_saved_form.begin ((o, r) => over (() => t_saved_form.end (r))); loop.run (); });
    Test.add_func ("/saved/pages", () => { t_saved_pages.begin ((o, r) => over (() => t_saved_pages.end (r))); loop.run (); });
    Test.add_func ("/saved/joined", () => { t_saved_joined.begin ((o, r) => over (() => t_saved_joined.end (r))); loop.run (); });
    Test.add_func ("/saved/redacted", () => { t_saved_redacted.begin ((o, r) => over (() => t_saved_redacted.end (r))); loop.run (); });
    Test.add_func ("/saved/password", () => { t_saved_password.begin ((o, r) => over (() => t_saved_password.end (r))); loop.run (); });
    Test.add_func ("/saved/bookmarks-and-details", () => { t_saved_bookmarks_and_details.begin ((o, r) => over (() => t_saved_bookmarks_and_details.end (r))); loop.run (); });
    Test.add_func ("/pictures", () => { t_pictures.begin ((o, r) => over (() => t_pictures.end (r))); loop.run (); });
    return Test.run ();
}

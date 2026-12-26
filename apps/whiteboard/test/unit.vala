// SPDX-License-Identifier: GPL-3.0-or-later
// Whiteboard's model, tested: the file, finding and moving marks, undo and pages, fitting to a view, drawing, and the timer.
using Whiteboard;

string refusal (string data) {
    try { Board.from_text (data); } catch (Error e) { return e.message; }
    return "";
}

string with_mark (string mark) { return """{"format":"crimson-board","version":1,"pages":[[%s]]}""".printf (mark); }

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/file/round-trip", () => {
        try {
            var b = example ();
            b.dark = true;
            b.page.marks.add (new Mark (Kind.TEXT, "red", 24, { -12.34, 0.04 }, "Quotes \" and\nünïcode ✓"));
            b.page.marks.add (new Mark (Kind.PEN, "blue", 2, { 5, 5 }));           // a dot
            var back = Board.from_text (b.to_text ());
            assert (back.to_text () == b.to_text ());
            assert (back.dark && back.dots && back.title == b.title && back.pages.length == 2);
            var t = back.page.marks[back.page.marks.length - 2];
            assert (t.text.has_suffix ("ünïcode ✓") && Math.fabs (t.points[0] + 12.3) < 1e-9 && t.points[1] == 0);
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/file/refused", () => {
        assert (refusal ("") != "" && refusal ("[]") != "" && refusal ("{") != "");
        assert (refusal ("""{"format":"other","version":1,"pages":[]}""") == "It isn't a whiteboard");
        assert (refusal ("""{"format":"crimson-board","version":2,"pages":[]}""").contains ("newer version"));
        assert (refusal ("""{"format":"crimson-board","pages":[]}""").contains ("which version"));
        assert (refusal ("""{"format":"crimson-board","version":1}""") == "It has no pages");
        assert (refusal (with_mark ("""{"kind":"cube","width":"2","points":"1,1"}""")).contains ("isn't known"));
        foreach (var bad in new string[] { "", "1", "1,2", "1,2 3", "1,2 nan,3", "1,2 inf,3", "1,2 3,4x", "1,2 3,4 5,6" })
            assert (refusal (with_mark ("""{"kind":"box","width":"2","points":"%s"}""".printf (bad))).contains ("Page 1"));
        assert (refusal (with_mark ("""{"kind":"box","width":2,"points":"1,2 3,4"}""")).contains ("isn't text"));
        assert (refusal (with_mark ("4")).contains ("Page 1"));
    });

    Test.add_func ("/file/mended", () => {
        try {
            var b = Board.from_text (with_mark ("""{"kind":"line","colour":"mauve","width":"9000","points":"1e300,0 3,4"}"""));
            assert (b.page.marks[0].colour == "ink" && b.page.marks[0].width == 400 && b.page.marks[0].points[0] == Mark.FAR);
            assert (Board.from_text ("""{"format":"crimson-board","version":1,"pages":[]}""").pages.length == 1);
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/file/pressure", () => {
        try {
            var soft = new Mark (Kind.PEN, "ink", 10, { 0, 0, 50, 0, 100, 0 }, "", { 0, 0.254, 1 });
            var b = new Board ("x");
            b.page.marks.add (soft.moved (5, 5));
            var back = Board.from_text (b.to_text ()).page.marks[0];
            assert (back.pressure.length == 3 && back.pressure[0] == 0 && back.pressure[1] == 0.25 && back.pressure[2] == 1);
            assert (soft.width_at (0.5) == 10 && soft.width_at (0) > 0 && soft.bounds.h == soft.width_at (1));
            assert (soft.near (100, 8, 0) && !soft.near (100, 10, 0));
            // a mouse's path says nothing of pressure, in the file or to an older one's reader
            b.page.marks[0] = new Mark (Kind.PEN, "ink", 10, { 0, 0, 50, 0 });
            assert (!b.to_text ().contains ("pressure") && b.page.marks[0].bounds.h == 10);
            assert (Board.from_text (with_mark ("""{"kind":"pen","width":"2","points":"1,1 2,2","pressure":"50"}""")).page.marks[0].pressure.length == 0);
            assert (Board.from_text (with_mark ("""{"kind":"pen","width":"2","points":"1,1 2,2","pressure":"-5 900"}""")).page.marks[0].pressure[1] == 1);
            assert (refusal (with_mark ("""{"kind":"pen","width":"2","points":"1,1 2,2","pressure":"hard 5"}""")).contains ("pressure"));
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/marks/pressure-drawn", () => {
        var s = new Cairo.ImageSurface (Cairo.Format.RGB24, 200, 60);
        var cr = new Cairo.Context (s);
        cr.set_source_rgb (1, 1, 1);
        cr.paint ();
        Drawing.mark (cr, new Mark (Kind.PEN, "ink", 10, { 10, 30, 60, 30, 100, 30, 140, 30, 190, 30 }, "", { 0, 0, 0.5, 1, 1 }), false);
        s.flush ();
        int[] thick = {};
        foreach (int x in new int[] { 30, 180 }) {
            int n = 0;
            for (int y = 0; y < 60; y++) if (s.get_data ()[y * s.get_stride () + x * 4] < 128) n++;
            thick += n;
        }
        assert (thick[0] >= 1 && thick[0] <= 4 && thick[1] >= 16 && thick[1] <= 19);
    });

    Test.add_func ("/file/place", () => {
        try {
            var dir = DirUtils.make_tmp ("whiteboard-XXXXXX");
            var path = Board.free_path (dir, "../a/b");
            assert (Path.get_dirname (path) == dir);
            example ().write_to (path);
            var next = Board.free_path (dir, "../a/b");
            assert (next != path && Board.load (path).title == "How a motion is decided");
            // one from before .cbboard opens, and its name is taken too
            var old = Path.build_filename (dir, "Old one.board");
            example ().write_to (old);
            assert (Board.is_name (old) && Board.is_name (path) && !Board.is_name ("a.json") && Board.load (old).title == "How a motion is decided");
            assert (Path.get_basename (Board.free_path (dir, "Old one")) == "Old one 2.cbboard");
            FileUtils.remove (old);
            var pdf = Path.build_filename (dir, "x.pdf");
            Drawing.write_pdf (pdf, example (), 842, 595);
            assert (FileUtils.test (pdf, FileTest.IS_REGULAR) && !FileUtils.test (pdf + ".part", FileTest.EXISTS));
            bool refused = false;
            try { Drawing.write_pdf (Path.build_filename (dir, "none", "x.pdf"), example (), 842, 595); } catch (Error e) { refused = true; }
            assert (refused);
            FileUtils.remove (path);
            FileUtils.remove (pdf);
            DirUtils.remove (dir);
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/marks/near", () => {
        var box = new Mark (Kind.BOX, "ink", 2, { 100, 100, 0, 0 });            // drawn from its far corner
        assert (box.near (50, 0, 3) && box.near (100, 50, 3) && !box.near (50, 50, 3));
        var oval = new Mark (Kind.OVAL, "ink", 2, { 0, 0, 200, 100 });
        assert (oval.near (100, 0, 3) && oval.near (200, 50, 3) && !oval.near (100, 50, 3) && !oval.near (2, 2, 3));
        var pen = new Mark (Kind.PEN, "ink", 2, { 0, 0, 10, 0, 10, 10 });
        assert (pen.near (5, 1, 2) && !pen.near (0, 10, 2));
        assert (new Mark (Kind.PEN, "ink", 2, { 5, 5 }).near (6, 6, 2));
        var text = new Mark (Kind.TEXT, "ink", 24, { 10, 10 }, "words");
        assert (text.bounds.w > 30 && text.bounds.h > 20 && text.near (20, 20, 1) && !text.near (5, 5, 1));
        var far = text.moved (Mark.FAR * 2, -5);
        assert (far.points[0] == Mark.FAR && far.points[1] == 5 && text.points[0] == 10);
        var page = new Page ();
        page.marks.add (box);
        page.marks.add (new Mark (Kind.LINE, "red", 2, { 0, 0, 100, 0 }));
        assert (page.at (50, 0, 2) == 1 && page.at (0, 50, 2) == 0 && page.at (50, 50, 2) == -1);
        assert (page.words () == "2 drawings" && new Page ().words ().has_prefix ("Nothing"));
        assert (example ().page.words ().contains ("Voted on"));
    });

    Test.add_func ("/board/undo", () => {
        var b = new Board ("x");
        assert (!b.can_undo && !b.undo ());
        b.remember ();
        b.page.marks.add (new Mark (Kind.PEN, "ink", 2, { 1, 1 }));
        b.add_page ();
        b.remember ();
        b.page.marks.add (new Mark (Kind.PEN, "red", 2, { 2, 2 }));
        assert (b.at == 1 && b.pages.length == 2);
        assert (b.undo () && b.page.marks.length == 0 && b.pages.length == 2);
        assert (b.undo () && b.at == 0 && b.pages.length == 1 && b.page.marks.length == 1);
        assert (b.undo () && b.page.marks.length == 0 && !b.can_undo);
        assert (b.redo () && b.redo () && b.redo () && !b.redo ());
        assert (b.at == 1 && b.page.marks[0].colour == "red");
        b.undo ();
        b.remove_page ();                           // a new change: what was undone can't be done again
        assert (!b.can_redo && b.pages.length == 1 && b.at == 0 && b.page.marks.length == 1);
        b.remove_page ();
        assert (b.pages.length == 1 && b.page.marks.length == 0);
        for (int i = 0; i < 500; i++) b.remember ();
        int n = 0;
        while (b.undo ()) n++;
        assert (n == 200);
    });

    Test.add_func ("/drawing", () => {
        double scale, x, y;
        Drawing.fit (new Page (), 800, 600, 20, out scale, out x, out y);
        assert (scale == 1);
        var p = new Page ();
        p.marks.add (new Mark (Kind.LINE, "ink", 2, { 1000, 1000, 5000, 1000 }));
        Drawing.fit (p, 800, 600, 20, out scale, out x, out y);
        assert (scale < 0.2 && x < 1000 && x + 800 / scale > 5000 && y < 1000 && y + 600 / scale > 1000);
        // each kind marks the picture inside its bounds and nowhere else; a flat oval doesn't stop the rest
        Mark[] marks = { new Mark (Kind.OVAL, "ink", 2, { 10, 10, 60, 10 }), new Mark (Kind.PEN, "ink", 6, { 40, 40 }), new Mark (Kind.PEN, "ink", 4, { 10, 10, 50, 20, 30, 60, 70, 70 }),
            new Mark (Kind.LINE, "ink", 2, { 10, 10, 60, 60 }), new Mark (Kind.ARROW, "ink", 2, { 20, 20, 60, 60 }), new Mark (Kind.BOX, "ink", 2, { 60, 60, 20, 20 }), new Mark (Kind.TEXT, "ink", 20, { 20, 20 }, "Ag") };
        foreach (var m in marks) {
            var s = new Cairo.ImageSurface (Cairo.Format.ARGB32, 100, 100);
            var cr = new Cairo.Context (s);
            Drawing.mark (cr, m, false);
            assert (cr.status () == Cairo.Status.SUCCESS);
            s.flush ();
            int inside = 0;
            unowned uchar[] data = s.get_data ();
            for (int py = 0; py < 100; py++) for (int px = 0; px < 100; px++) if (data[py * s.get_stride () + px * 4 + 3] > 40) {
                inside++;
                assert (m.bounds.grown (1.5).meets ({ px, py, 1, 1 }));
            }
            assert (inside > 10);
        }
    });

    Test.add_func ("/countdown", () => {
        const int64 S = 1000000;
        var c = new Countdown ();
        c.set_to (1);
        assert (c.seconds (0) == 60 && !c.finish (S * 1000));
        c.start (S * 10);
        assert (c.seconds (S * 10) == 60 && c.seconds (S * 10 + 1) == 60 && c.seconds (S * 30) == 40);
        c.pause (S * 30);
        assert (c.seconds (S * 500) == 40);
        c.start (S * 100);
        assert (!c.finish (S * 139) && c.seconds (S * 139 + S / 2) == 1);
        assert (c.finish (S * 140) && !c.finish (S * 141) && c.seconds (S * 141) == 0 && !c.running);
        c.start (S * 200);                          // again from the top
        assert (c.seconds (S * 200) == 60);
        c.set_to (999);
        assert (c.minutes == 180 && !c.running && Countdown.face (605) == "10:05");
    });

    return Test.run ();
}

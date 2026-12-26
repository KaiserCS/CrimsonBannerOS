// SPDX-License-Identifier: GPL-3.0-or-later
// Lessons' model, tested: the course's file, the files in its folder, packs (round trip, and ones that are damaged,
// unsafe or too big), dates and Calendar's events, People's Archive's shelf, and the printed pages.
using Lessons;

string scratch;
int made = 0;

string place () { return Path.build_filename (scratch, "%d".printf (++made)); }

string put_file (string name, string text) {
    var path = Path.build_filename (scratch, name);
    try { FileUtils.set_contents (path, text); } catch (Error e) { error ("%s", e.message); }
    return path;
}

string words_in (string path) {
    string text = "";
    try { FileUtils.get_contents (path, out text); } catch (Error e) { error ("%s", e.message); }
    return text;
}

string refusal (string data) {
    try { Course.from_text (data); } catch (Error e) { return e.message; }
    return "";
}

/// A course kept in a folder, with a file in its first session.
Course kept () throws Error {
    var c = example ();
    c.folder = Course.make_folder (place (), c.title);
    c.add_file (c.sessions[0], put_file ("Agenda.txt", "the agenda"));
    c.save ();
    return c;
}

/// A zip of name, text pairs; a name ending in "@" is a symbolic link to the text.
string make_zip (string[] pairs) {
    var path = place () + ".cbcourse";
    var z = new Archive.Write ();
    z.set_format_zip ();
    assert (z.open_filename (path) == Archive.Result.OK);
    for (int i = 0; i < pairs.length; i += 2) {
        var e = new Archive.Entry ();
        bool link = pairs[i].has_suffix ("@");
        e.set_pathname (link ? pairs[i].substring (0, pairs[i].length - 1) : pairs[i]);
        e.set_perm (0644);
        if (link) { e.set_filetype (Archive.FileType.IFLNK); e.set_symlink (pairs[i + 1]); }
        else { e.set_filetype (Archive.FileType.IFREG); e.set_size (pairs[i + 1].length); }
        assert (z.write_header (e) == Archive.Result.OK);
        if (!link) z.write_data (pairs[i + 1].data);
    }
    assert (z.close () == Archive.Result.OK);
    return path;
}

/// Why a pack isn't opened; and that nothing of it is left behind.
string not_opened (string path, int64 most = Pack.MAX_BYTES) {
    var parent = place ();
    string why = "";
    try { Pack.open (path, parent, most); } catch (Error e) { why = e.message; }
    try { assert (Dir.open (parent).read_name () == null); } catch (Error e) { error ("%s", e.message); }
    return why;
}

int main (string[] args) {
    Intl.setlocale (LocaleCategory.ALL, "C.UTF-8");         // as GTK sets the person's: names in a zip go through it
    Test.init (ref args);
    try { scratch = DirUtils.make_tmp ("lessons-XXXXXX"); } catch (Error e) { error ("%s", e.message); }

    Test.add_func ("/course/round-trip", () => {
        try {
            var c = kept ();
            c.sessions[0].aim = "Quotes \" and\nlines, ünïcode ✓";
            c.save ();
            var back = Course.load (c.folder);
            assert (back.to_text () == c.to_text ());
            assert (back.sessions.length == 3 && back.sessions[0].files[0] == "Agenda.txt");
            assert (back.sessions[0].readings.length == 2 && back.sessions[0].question_list ().length == 2);
            c.folder = Path.build_filename (scratch, "not there");
            bool refused = false;
            try { c.save (); } catch (Error e) { refused = true; }
            assert (refused);
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/course/refused", () => {
        assert (refusal ("").length > 0 && refusal ("[]").length > 0 && refusal ("{").length > 0);
        assert (refusal ("""{"format":"other","version":1}""") == "It isn't a course");
        assert (refusal ("""{"format":"crimson-course","version":2}""").contains ("newer version"));
        assert (refusal ("""{"format":"crimson-course","version":1,"sessions":{}}""").contains ("isn't a list"));
        assert (refusal ("""{"format":"crimson-course","version":1,"sessions":[{"title":4}]}""").contains ("session 1"));
        foreach (var bad in new string[] { "../x", "/etc/passwd", "a/b", "..", ".hidden", "" })
            assert (refusal ("""{"format":"crimson-course","version":1,"sessions":[{"files":["%s"]}]}""".printf (bad)).contains ("isn't safe"));
    });

    Test.add_func ("/course/mended", () => {
        try {
            var c = Course.from_text ("""{"format":"crimson-course","version":1,"sessions":[{"id":"a","date":"2027-02-30","time":"25:00","minutes":-4},{"id":"a"}]}""");
            assert (c.sessions[0].date == "" && c.sessions[0].time == "" && c.sessions[0].minutes == 0);
            assert (c.sessions[0].id != c.sessions[1].id);
            assert (c.sessions[1].empty () && !example ().sessions[2].empty ());
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/course/folders", () => {
        try {
            var parent = place ();
            var a = Course.make_folder (parent, "../A/B"), b = Course.make_folder (parent, "../A/B");
            assert (Path.get_dirname (a) == parent && a != b && Path.get_basename (b).has_suffix (" 2"));
            assert (Course.clean (" .. ", 10) == "Untitled");
            assert (Course.clean ("ééééééé", 5) == "éé");
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/course/files", () => {
        try {
            var c = kept ();
            // the same name again is another file, and the first stays as it was
            assert (c.add_file (c.sessions[1], put_file ("Agenda.txt", "another")) == "Agenda 2.txt");
            assert (words_in (c.file_path ("Agenda.txt")) == "the agenda" && words_in (c.file_path ("Agenda 2.txt")) == "another");
            assert (c.uses ("Agenda 2.txt") && !c.uses ("Agenda 3.txt"));
            bool refused = false;
            try { c.add_file (c.sessions[1], scratch); } catch (Error e) { refused = true; }
            assert (refused && c.sessions[1].files.length == 1);
            assert (c.move ("example-1", 1) && !c.move ("example-1", 5) && c.sessions[1].id == "example-1");
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/pack/round-trip", () => {
        try {
            var c = kept ();
            FileUtils.set_contents (c.file_path ("left over.txt"), "not used by any session");
            var big = new StringBuilder ();
            for (int i = 0; i < 20000; i++) big.append ("a line that goes on\n");
            c.add_file (c.sessions[2], put_file ("Größe ✓.txt", big.str));
            var path = place () + ".cbcourse";
            assert (Pack.is_name (path) && Pack.is_name ("from before.course") && !Pack.is_name ("a.zip"));
            Pack.write (c, path, false);
            var parent = place ();
            var back = Course.load (Pack.open (path, parent));
            assert (Path.get_dirname (back.folder) == parent && Path.get_basename (back.folder) == c.title);
            assert (words_in (back.file_path ("Agenda.txt")) == "the agenda" && words_in (back.file_path ("Größe ✓.txt")) == big.str);
            assert (!FileUtils.test (back.file_path ("left over.txt"), FileTest.EXISTS));
            // without the group's own dates and place; a course of its own from then on
            assert (back.sessions[0].date == "" && back.sessions[0].place == "" && back.sessions[0].minutes == 90);
            assert (back.id != c.id && back.sessions[0].id != c.sessions[0].id);
            Pack.write (c, path, true);
            assert (Course.load (Pack.open (path, parent)).sessions[0].date == "2027-01-12");
            assert (!FileUtils.test (path + ".part", FileTest.EXISTS));
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/pack/missing-file", () => {
        try {
            var c = kept ();
            var path = place () + ".cbcourse";
            Pack.write (c, path, false);
            var before = File.new_for_path (path).query_info ("standard::size", FileQueryInfoFlags.NONE).get_size ();
            FileUtils.remove (c.file_path ("Agenda.txt"));
            assert (Pack.missing (c).length == 1);
            string why = "";
            try { Pack.write (c, path, false); } catch (Error e) { why = e.message; }
            assert (why.contains ("Agenda.txt"));
            // the pack written before is as it was
            assert (File.new_for_path (path).query_info ("standard::size", FileQueryInfoFlags.NONE).get_size () == before);
            assert (!FileUtils.test (path + ".part", FileTest.EXISTS));
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/pack/refused", () => {
        var index = example ().to_text ();
        assert (not_opened (put_file ("not a zip.cbcourse", "words")).length > 0);
        assert (not_opened (Path.build_filename (scratch, "none.cbcourse")).length > 0);
        assert (not_opened (make_zip ({ "files/a.txt", "x" })) == "It isn't a course pack");
        assert (not_opened (make_zip ({ "course.json", "{}" })).length > 0);
        foreach (var name in new string[] { "../out.txt", "files/../../out.txt", "/tmp/lessons-out.txt", "files/a/b.txt", "files/.hidden", "other.txt", "files/link@" })
            assert (not_opened (make_zip ({ "course.json", index, name, "/etc/passwd" })).contains ("shouldn't"));
        assert (!FileUtils.test (Path.build_filename (scratch, "out.txt"), FileTest.EXISTS));
        assert (not_opened (make_zip ({ "course.json", index, "files/a.txt", "x", "files/a.txt", "y" })).length > 0);
        assert (not_opened (make_zip ({ "course.json", index, "files/a.txt", string.nfill (5000, 'x') }), 4000).contains ("too big"));
    });

    Test.add_func ("/dates/parse", () => {
        assert (Dates.parse ("2028-02-29") != null && Dates.parse ("2027-02-29") == null);
        assert (Dates.parse ("") == null && Dates.parse ("27-01-2027") == null && Dates.parse ("2027-1-1") == null && Dates.parse ("2027-00-10") == null);
        assert (Dates.time ("9:30") == "09:30" && Dates.time (" ") == "" && Dates.time ("24:00") == null && Dates.time ("half") == null);
        assert (example ().sessions[0].when_and_where () == "Tue 12 January 2027, 18:30, 90 minutes, The library");
    });

    Test.add_func ("/dates/space-out", () => {
        var c = example ();
        assert (Dates.space_out (c, 14));
        assert (c.sessions[1].date == "2027-01-26" && c.sessions[2].date == "2027-02-09");
        assert (c.sessions[2].time == "18:30" && c.sessions[2].place == "The library");
        c.sessions[0].date = "";
        assert (!Dates.space_out (c, 7) && c.sessions[1].date == "2027-01-26");
    });

    Test.add_func ("/dates/calendar", () => {
        try {
            var path = Path.build_filename (place (), "redstaros", "events.json");
            var c = example ();
            assert (Dates.to_calendar (c, path) == 2);
            // someone else's event, with something this version doesn't know, and a reminder already given
            var text = words_in (path).replace ("\"Notified\":false", "\"Notified\":true");
            FileUtils.set_contents (path, "[{\"Id\":\"x\",\"Date\":\"2027-01-01\",\"Title\":\"Mine\",\"Colour\":\"red\"}," + text.substring (1));
            c.sessions[0].date = "2027-01-13";
            c.sessions.remove_index (2);
            assert (Dates.to_calendar (c, path) == 2);
            var p = new Json.Parser ();
            p.load_from_file (path);
            var a = p.get_root ().get_array ();
            assert (a.get_length () == 3);                                                  // changed in place, not added again
            assert (a.get_object_element (0).get_string_member ("Colour") == "red");
            assert (a.get_object_element (1).get_string_member ("Date") == "2027-01-13" && !a.get_object_element (1).get_boolean_member ("Notified"));
            assert (a.get_object_element (2).get_boolean_member ("Notified"));
            assert (a.get_object_element (2).get_string_member ("Title") == "Running our own meetings: Chairing");
            c.sessions[0].date = ""; c.sessions[1].date = "";
            assert (Dates.to_calendar (c, path) == 0);
            p.load_from_file (path);
            assert (p.get_root ().get_array ().get_length () == 1);
            FileUtils.set_contents (path, "damaged");
            bool refused = false;
            try { Dates.to_calendar (c, path); } catch (Error e) { refused = true; }
            assert (refused && words_in (path) == "damaged");
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/shelf", () => {
        var path = put_file ("library.json", """[{"title":"Zebra","author":"B"},{"title":"Apple"},{"author":"Nobody"}]""");
        var books = Shelf.books (path);
        assert (books.length == 2 && books[0].title == "Apple" && books[1].author == "B");
        assert (Shelf.books (path + "none").length == 0);
    });

    Test.add_func ("/handout", () => {
        var surface = new Cairo.ImageSurface (Cairo.Format.ARGB32, 10, 10);
        var context = Pango.cairo_create_context (new Cairo.Context (surface));
        var c = example ();
        assert (Handout.lay (context, c, c.sessions[0], false, 595, 842).pages == 1);
        c.sessions[0].plan = string.nfill (9000, 'x');                  // longer than a page: goes on to the next
        assert (Handout.lay (context, c, null, false, 595, 842).pages < Handout.lay (context, c, null, true, 595, 842).pages);
        assert (Handout.lay (context, new Course (), null, true, 595, 842).pages == 1);
    });

    int status = Test.run ();
    try { new Subprocess.newv ({ "rm", "-rf", scratch }, SubprocessFlags.NONE).wait (); } catch (Error e) { }
    return status;
}

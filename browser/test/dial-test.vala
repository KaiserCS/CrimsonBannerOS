// SPDX-License-Identifier: GPL-3.0-or-later
using Online;

int failed = 0;
void check (bool ok, string what) { print ("%s %s\n", ok ? "ok" : "FAIL", what); if (!ok) failed++; }
int64 local (int day, int hour, int minute) { return new DateTime.local (2026, 12, day, hour, minute, 0).to_unix (); }
string read (string file) { string t = ""; try { FileUtils.get_contents (file, out t); } catch (Error e) { } return t; }

int main () {
    Environment.set_variable ("TZ", "America/New_York", true);
    string dir;
    try { dir = DirUtils.make_tmp ("online-dial-XXXXXX"); } catch (Error e) { return 1; }
    var file = dir + "/data/dial.json";
    var r = new DialRecord (file);
    r.refresh (local (22, 9, 5));
    check (r.moments.length == 0 && !FileUtils.test (file, FileTest.EXISTS), "nothing yet");
    r.note (local (22, 9, 5), { "https://a.example/", "" }, { "", "New tab" });
    r.note (local (22, 9, 6), { "https://a.example/" }, { "A" });
    check (r.moments.length == 1 && r.moments[0].pages[0].title == "A", "the same tabs again only bring their names up to date");
    r.note (local (22, 9, 7), {}, {});
    r.note (local (22, 9, 8), { "data:text/html," + string.nfill (5000, 'x') }, { "Long" });
    check (r.moments.length == 1, "no tabs, or none that can be opened again, isn't a moment");
    r.note (local (22, 14, 30), { "https://a.example/", "https://b.example/" }, { "A", "B" });
    r.note (local (23, 10, 42), { "https://b.example/", "https://c.example/" }, { "B", "C “c”" });
    r.note (local (23, 11, 50), { "https://c.example/" }, { "C “c”" });
    Posix.Stat s;
    check (Posix.stat (file, out s) == 0 && (s.st_mode & 0777) == 0600, "the file is the person's alone");

    var again = new DialRecord (file);
    again.refresh (local (23, 12, 0));
    check (again.moments.length == 4 && again.moments[2].pages.length == 2 && again.moments[2].pages[1].title == "C “c”", "all of it is there next time");
    int first, last;
    again.day_of (3, out first, out last);
    check (first == 2 && last == 3, "a day's moments");
    int64 from, to;
    again.span (3, local (23, 12, 20), out from, out to);
    check (from == local (23, 10, 0) && to == local (23, 12, 20), "today's scale ends now");
    again.span (0, local (23, 12, 20), out from, out to);
    check (from == local (22, 9, 0) && to == local (22, 15, 0), "another day's, on the hour");
    check (again.moment_at (local (23, 11, 0), 3) == 2 && again.moment_at (local (23, 11, 50), 3) == 3 && again.moment_at (local (23, 10, 1), 3) == 2, "what was open at a time");
    check (DialRecord.part_of_day (local (23, 10, 0), local (23, 12, 0)) == "This morning" && DialRecord.part_of_day (local (22, 19, 0), local (23, 12, 0)) == "Yesterday evening"
        && DialRecord.part_of_day (local (21, 14, 0), local (23, 12, 0)) == "Monday afternoon" && DialRecord.part_of_day (local (23, 1, 0), local (23, 12, 0)) == "Early today", "the time of day in words");
    check (DialRecord.clock (local (23, 14, 5), false) == "2:05 PM" && DialRecord.clock (local (23, 14, 5), true) == "14:05", "the clock, both ways");

    r.refresh (local (29, 12, 0));
    check (r.moments.length == 3 && r.moments[0].at == local (22, 14, 30), "a week on, the oldest goes");
    r.refresh (local (30, 9, 0));
    check (r.moments.length == 2 && !read (file).contains ("a.example"), "with the pages only it had");
    r.refresh (local (23, 11, 0));
    check (r.moments.length == 1, "a time that hasn't come yet is dropped");
    again.refresh (local (23, 12, 0));
    check (again.moments.length == 1, "another program's change is seen");

    again.name ("https://c.example/", "Other");
    FileUtils.unlink (file);
    again.save ();
    check (!FileUtils.test (file, FileTest.EXISTS), "deleted from outside, a late save doesn't bring it back");
    again.note (local (23, 12, 1), { "https://d.example/" }, { "D" });
    check (again.moments.length == 1 && again.moments[0].pages[0].url == "https://d.example/", "nor does the next change");
    again.clear ();
    check (again.moments.length == 0 && !FileUtils.test (file, FileTest.EXISTS), "cleared");

    foreach (var bad in new string[] { "", "[]", "{\"Pages\":3,\"Moments\":{}}", "{\"Pages\":[[1],\"x\",null,[\"https://a/\",\"A\"]],\"Moments\":[[5],[\"x\",3],[7,9,-1,0,3],null,[8,1.5]]}" }) {
        try { FileUtils.set_contents (file, bad); } catch (Error e) { check (false, e.message); }
        var b = new DialRecord (file);
        b.refresh (100);
        check (b.moments.length == (bad.length > 60 ? 1 : 0), "a damaged file: " + (bad.length > 60 ? "what's right in it is kept" : bad));
    }
    var some = new DialRecord (dir + "/some.json");
    some.note (local (23, 9, 0), { "https://a.example/" }, { "A" });
    some.note (local (23, 10, 0), { "https://a.example/", "https://b.example/" }, { "A", "B" });
    some.forget ("https://a.example/");
    check (some.moments.length == 1 && some.moments[0].pages.length == 1 && some.moments[0].pages[0].title == "B" && !read (dir + "/some.json").contains ("a.example"), "one page is forgotten, and the rest stays");
    some.clear ();
    var many = new DialRecord (dir + "/many.json");
    for (int i = 0; i < 2100; i += 100) many.note (local (23, 1, 0) + i, { "https://a.example/%d".printf (i) }, { "" });
    check (many.moments.length == 21, "each change is a moment");
    foreach (var f in new string[] { file, dir + "/many.json" }) FileUtils.unlink (f);
    DirUtils.remove (dir + "/data");
    DirUtils.remove (dir);
    return failed > 0 ? 1 : 0;
}

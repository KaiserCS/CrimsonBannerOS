// SPDX-License-Identifier: GPL-3.0-or-later
using Online;

int failed = 0;
void check (bool ok, string what) { print ("%s %s\n", ok ? "ok" : "FAIL", what); if (!ok) failed++; }

Unfinished one (string dir, string name) {
    var u = new Unfinished ();
    u.urls = { "https://a.example/f", "https://b.example/f?t=1" };
    u.path = dir + "/" + name;
    u.part = dir + "/.crimson-" + name + ".part";
    u.learn (10, "application/zip", "\"v1\"", null, null, false);
    try { FileUtils.set_contents (u.part, "01234"); } catch (Error e) { check (false, e.message); }
    return u;
}

int main () {
    string dir;
    try { dir = DirUtils.make_tmp ("online-downloads-XXXXXX"); } catch (Error e) { return 1; }
    var u = one (dir, "a.zip");
    check (u.have == 5 && u.can_resume && !u.whole (), "half a file can go on");

    int64 a, b, t;
    check (read_range ("bytes 5-9/10", out a, out b, out t) && a == 5 && b == 9 && t == 10, "a range is read");
    check (!read_range ("bytes */10", out a, out b, out t) && t == 10, "and one with no place in it");
    check (!read_range ("bytes 5-9/10, 11", out a, out b, out t) && !read_range (null, out a, out b, out t) && !read_range ("bytes -5-9/10", out a, out b, out t), "nonsense isn't");

    check (judge (u, 5, 206, "bytes 5-9/10", "\"v1\"", null) == Reply.GOES_ON, "the rest is taken");
    check (judge (u, 5, 206, "bytes 5-9/*", null, null) == Reply.GOES_ON, "also with its length unsaid");
    check (judge (u, 5, 206, "bytes 0-9/10", null, null) == Reply.NOT_IT, "not from another place");
    check (judge (u, 5, 206, "bytes 5-10/11", null, null) == Reply.NOT_IT, "not of another length");
    check (judge (u, 5, 206, "bytes 5-9/10", "\"v2\"", null) == Reply.NOT_IT, "not of another version");
    check (judge (u, 5, 206, null, null, null) == Reply.REFUSED, "not without saying which part");
    check (judge (u, 5, 200, null, "\"v2\"", "application/zip") == Reply.FROM_THE_START, "a changed file comes whole");
    check (judge (u, 5, 200, null, null, "text/html") == Reply.REFUSED, "a sign-in page isn't the file");
    check (judge (u, 5, 416, "bytes */10", null, null) == Reply.NOT_IT && judge (u, 10, 416, "bytes */10", null, null) == Reply.HAVE_ALL, "nothing left to send is all of it only at the end");
    check (judge (u, 5, 403, null, null, null) == Reply.REFUSED, "a refusal is one");

    var v = new Unfinished ();
    v.learn (10, "a/b", "W/\"v1\"", null, "bytes", false);
    check (!v.ranges, "a weak tag alone won't do");
    v.learn (10, "a/b", "W/\"v1\"", "Mon, 21 Dec 2026 10:00:00 GMT", "bytes", false);
    check (v.ranges && v.version ().has_prefix ("Mon"), "a date will");
    v.learn (10, "a/b", "\"v1\"", null, "none", false);
    check (!v.ranges, "not when the site says it can't");
    v.learn (10, "a/b", "\"v1\"", null, "bytes", true);
    check (!v.ranges && v.total == 0, "not when it's squeezed on the way");

    var file = dir + "/data/list.json";
    var list = new UnfinishedList (file);
    list.add (u);
    var p = one (dir, "private.zip");
    p.secret = true;
    list.add (p);
    string text = "";
    try { FileUtils.get_contents (file, out text); } catch (Error e) { }
    check (!text.contains ("private.zip\""), "a private one's name isn't written down");
    Posix.Stat s;
    check (Posix.stat (file, out s) == 0 && (s.st_mode & 0777) == 0600, "the list is the person's alone");

    // the browser is cut short: WebKit leaves its name for the same bytes, and an empty file
    Posix.link (u.part, u.path + ".wkdownload");
    try { FileUtils.set_contents (u.path, ""); } catch (Error e) { }
    var again = new UnfinishedList (file);
    again.load ();
    check (again.all.length == 1 && again.all[0].can_resume && again.all[0].etag == "\"v1\"" && again.all[0].urls.length == 2 && again.all[0].total == 10, "it's remembered next time");
    check (!FileUtils.test (p.part, FileTest.EXISTS), "a private one's part is deleted");
    check (!FileUtils.test (u.path + ".wkdownload", FileTest.EXISTS) && !FileUtils.test (u.path, FileTest.EXISTS), "and what WebKit left");
    again.remove (again.all[0]);
    check (!FileUtils.test (file, FileTest.EXISTS), "with none left there's no list");

    try {
        FileUtils.set_contents (dir + "/precious", "mine");
        FileUtils.set_contents (file, "[{\"part\":\"" + dir + "/precious\"}, 3, {\"part\":7}]");
    } catch (Error e) { }
    new UnfinishedList (file).load ();
    check (FileUtils.test (dir + "/precious", FileTest.EXISTS), "a list that's been tampered with deletes nothing else");
    // a name an extension wants
    string[] outs = { "/etc/x", "../x", "a/../../x", "a/./b", "a/", "/" };
    foreach (var bad in outs) { bool no = false; try { Wish.clean (bad); } catch (Error e) { no = true; } check (no, "\"%s\" isn't a name in the folder".printf (bad)); }
    try {
        check (Wish.clean ("a//b.txt") == "a/b.txt" && Wish.clean (null) == "", "a folder of its own is");
        check (Wish.clean (".x/.y") == "_x/_y" && Wish.clean ("a\\b\n") == "a_b_", "nothing is hidden or unreadable");
        var long = Wish.clean (string.nfill (400, 'a') + ".webm");
        check (long.length < 200 && long.has_suffix (".webm"), "a long one keeps its kind");
    } catch (Error e) { check (false, e.message); }
    // the browser's button on the taskbar
    var none = add_up ({ Going.OVER, Going.OVER }, { 1, -1 });
    check (none.state == Going.OVER && none.words == "", "nothing under way shows nothing");
    var two = add_up ({ Going.UNDER_WAY, Going.FAILED, Going.UNDER_WAY, Going.PAUSED }, { 0.8, 0.1, 0.405, 0.2 });
    check (two.state == Going.UNDER_WAY && two.part == 0.405 && two.words == "Downloading 2 files, 40%", "the one with the most left says how far");
    var unknown = add_up ({ Going.UNDER_WAY }, { -1 });
    check (unknown.state == Going.UNDER_WAY && unknown.part < 0 && unknown.words == "Downloading", "a length nobody knows isn't made up");
    var stopped = add_up ({ Going.PAUSED, Going.FAILED }, { 0.5, -1 });
    check (stopped.state == Going.FAILED && stopped.part < 0 && stopped.words == "A download stopped", "a failure comes before what the person paused");
    check (add_up ({ Going.PAUSED, Going.OVER }, { 0.64, 1 }).words == "Paused at 64%", "paused");
    print ("%d failed\n", failed);
    return failed;
}

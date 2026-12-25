// SPDX-License-Identifier: GPL-3.0-or-later
// The Library's folder (src/library-model.vala), without the browser.
using Online;

int failed = 0;
void check (bool ok, string what) { print ("%s %s\n", ok ? "PASS" : "FAIL", what); if (!ok) failed++; }

string titles (GenericArray<Found> list) {
    string[] t = {};
    foreach (var f in list) t += f.kept.title;
    return string.joinv ("|", t);
}

int main () {
    try {
        var dir = Path.build_filename (DirUtils.make_tmp ("library-XXXXXX"), "shelf");
        var s = new LibraryShelf (dir);
        check (s.pages ().length == 0 && s.of ("https://a.net/") == null && s.search ("x", 9, true).length == 0, "an empty one has nothing and makes no folder");
        var a = s.add ("https://a.net/bread?x=1", "Bread / \"rye\": how", "", "<p>one", "Flour and water.\nThe Église on the hill sells rye.\nLeave it overnight.", "", "");
        s.add ("https://b.net/", "Église", "", "<p>two", "Nothing about flour", "", "");
        check (s.pages ().length == 2 && FileUtils.test (a.path, FileTest.EXISTS), "pages go in");
        check (!Path.get_basename (a.path).contains ("\"") && !Path.get_basename (a.path).contains (":") && Path.get_basename (a.path).contains ("Bread rye how"), "named by the title, without what a file's name can't have");
        Posix.Stat st;
        Posix.stat (a.path, out st);
        check ((st.st_mode & 0777) == 0600, "and only their owner can read them");
        check (titles (s.search ("eglise", 9, true)) == "Église|Bread / \"rye\": how", "found by a word without its accents, those with it in the title first");
        check (s.search ("RYE overnight", 9, true).length == 1 && s.search ("rye missing", 9, true).length == 0, "every word has to be there");
        check (s.search ("hill", 9, true)[0].line == "The Église on the hill sells rye.", "with the line it's in");
        var far = s.add ("https://c.net/", "Long", "", "x", string.nfill (400, 'a') + " needle " + string.nfill (400, 'b'), "", "");
        var line = s.search ("needle", 9, true)[0].line;
        check (line.contains ("needle") && line.char_count () <= 101 && line.has_prefix ("…"), "cut to a row's length when it's long");
        check (s.search ("flour", 1, false).length == 1, "as many as were asked for");
        check (s.of ("https://a.net/bread?x=1#part").id == a.id && s.of ("https://a.net/bread") == null, "a page is found by its address, wherever on it");
        check (s.opened (a.file_uri + "#part").id == a.id && s.opened ("file:///etc/passwd") == null && s.opened ("https://a.net/") == null, "and by its file");
        var again = new LibraryShelf (dir);
        check (again.pages ().length == 3 && again.find (a.id).title == a.title && again.search ("overnight", 9, false).length == 1, "they're there the next time");
        FileUtils.unlink (far.path);
        FileUtils.set_contents (Path.build_filename (dir, "broken.json"), "{\"Id\": 4, \"Addr");
        FileUtils.set_contents (Path.build_filename (dir, "odd.json"), "{\"Id\": \"x\", \"Address\": [1], \"Kept\": \"y\"}");
        check (again.pages ().length == 2, "a damaged file, or one without its page, is passed over");
        again.remove (again.find (a.id));
        check (!FileUtils.test (a.path, FileTest.EXISTS) && again.pages ().length == 1, "removing one deletes it");
        check (s.pages ().length == 1, "and one put in or taken out elsewhere is noticed");
        var v = s.add ("https://d.net/", "100% film", "", "<p> data-kept-film=\"9\"<video data-kept-film=\"0\"></video><b data-kept-over=\"0\"></b><video data-kept-film=\"1\"></video>", "", "", "");
        var made = Path.build_filename (dir, ".film");
        FileUtils.set_contents (made, "moving");
        s.film (v, 1, made, "webm");
        string html;
        FileUtils.get_contents (v.path, out html);
        var name = Path.get_basename (v.stem), film = Path.build_filename (dir, "videos", name + " 2.webm");
        check (FileUtils.test (film, FileTest.EXISTS) && !FileUtils.test (made, FileTest.EXISTS) && html.contains ("src=\"" + "videos/" + Uri.escape_string (name + " 2.webm") + "\"") && html.contains ("data-kept-film=\"0\"") && html.contains ("data-kept-over"), "a video goes in the folder beside its page, which plays it");
        FileUtils.set_contents (made, "moving");
        s.film (v, 0, made, "mp4");
        FileUtils.get_contents (v.path, out html);
        check (html.contains ("data-kept-off") && !html.contains ("data-kept-over") && v.films.length == 2 && s.find (v.id).size == v.size && v.size > html.length, "and what lay over it is out of the way");
        FileUtils.set_contents (made, "moving");
        try { s.film (v, 5, made, "mp4"); check (false, "a video with no place on the page is refused"); } catch (IOError e) { check (true, "a video with no place on the page is refused"); }
        var later = new LibraryShelf (dir);
        later.remove (later.find (v.id));
        check (!FileUtils.test (film, FileTest.EXISTS) && !FileUtils.test (Path.build_filename (dir, "videos", name + ".mp4"), FileTest.EXISTS), "they're deleted with it");
        try { s.film (v, 0, made, "mp4"); check (false, "and don't come back after it's gone"); } catch (IOError e) { check (true, "and don't come back after it's gone"); }
        check (LibraryShelf.file_name ("..") == "Page" && LibraryShelf.file_name ("../../x\n\0y") == "x" && LibraryShelf.file_name (string.nfill (300, 'x').replace ("x", "é")).length < 110, "no title leads out of the folder or is too long for it");
    } catch (Error e) { check (false, e.message); }
    print ("%d failed\n", failed);
    return failed > 0 ? 1 : 0;
}

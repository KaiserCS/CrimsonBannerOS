// SPDX-License-Identifier: GPL-3.0-or-later
// Shelves (src/shelf-model.vala), without the browser.
using Online;

int failed = 0;
void check (bool ok, string what) { print ("%s %s\n", ok ? "PASS" : "FAIL", what); if (!ok) failed++; }
bool refused (string file) { try { PageShelf.from_file (file); return false; } catch (Error e) { return true; } }

int main () {
    try {
        var dir = Path.build_filename (DirUtils.make_tmp ("shelves-XXXXXX"), "rack");
        var rack = new ShelfRack (dir);
        var s = new PageShelf ();
        s.name = "Bread \"and\" roses";
        s.by = "Ana";
        s.pages.add (new ShelfPage ("https://a.example/x?y=1&z", "Rye", "Read this first.\nThen the rest."));
        s.pages.add (new ShelfPage ("http://b.example/", "", ""));
        rack.save (s);
        Posix.Stat st;
        Posix.stat (Path.build_filename (dir, s.place + ".crimsonshelf"), out st);
        check ((st.st_mode & 0777) == 0600, "only their owner can read them");
        var again = new ShelfRack (dir).all ();
        check (again.length == 1 && again[0].mine && again[0].name == s.name && again[0].pages.length == 2 && again[0].pages[0].note == s.pages[0].note && again[0].made > 0, "a shelf is there the next time");

        var ana = Keys.Soft.make (), eve = Keys.Soft.make ();
        var file = s.to_file (ana);
        var got = PageShelf.from_file (file);
        check (got.key != "" && got.sign.length == 9 && got.pages[1].url == "http://b.example/", "signed, it can be read");
        check (refused (file.replace ("a.example", "e.example")), "changed after that, it's refused");
        check (refused (file.replace ("\"Signature\"", "\"Signed\"")) && refused (file.replace ("\"Key\"", "\"Kay\"")), "so is one with its signature or its key taken away");
        check (PageShelf.from_file (s.to_file (null)).key == "", "one that nobody signed says so");

        var friend = new ShelfRack (dir + "2");
        var one = friend.take (file);
        check (!one.mine && friend.all ().length == 1 && one.place.has_prefix ("given-"), "a friend takes it in");
        s.name = "Newer";
        friend.take (s.to_file (ana));
        check (friend.all ().length == 1 && friend.all ()[0].name == "Newer", "a newer one by the same hand takes its place");
        s.name = "False";
        var bad = friend.take (s.to_file (eve));
        friend.take (s.to_file (null));
        check (friend.all ().length == 3 && friend.same_hand (bad) == null, "one by another hand, or by none, doesn't");
        var second = new PageShelf ();
        second.name = "Second";
        second.pages.add (new ShelfPage ("https://c.example/", "C"));
        check (friend.same_hand (friend.take (second.to_file (ana))).name == "Newer", "two by the same hand are known to be");
        friend.remove (bad);
        check (new ShelfRack (dir + "2").all ().length == 3, "one can be removed");

        var odd = new PageShelf ();
        odd.name = "Odd";
        foreach (unowned string url in new string[] { "file:///etc/passwd", "javascript:alert(1)", "redstar:drop?x", "https:///", "HTTPS://ok.example/" }) odd.pages.add (new ShelfPage (url, "x"));
        got = PageShelf.from_file (odd.to_file (eve));
        check (got.pages.length == 1 && got.pages[0].url == "HTTPS://ok.example/", "only pages on the web are taken from one");
        check (refused ("") && refused ("[]") && refused ("{\"Format\":1,\"Shelf\":7}") && refused ("{\"Format\":1,\"Shelf\":\"[]\"}") && refused (file.replace ("\"Format\" : 1", "\"Format\" : 2")), "what isn't a shelf is refused");
    } catch (Error e) { check (false, e.message); }
    print ("%d failed\n", failed);
    return failed > 0 ? 1 : 0;
}

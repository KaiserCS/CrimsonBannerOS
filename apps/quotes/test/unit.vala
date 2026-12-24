// SPDX-License-Identifier: GPL-3.0-or-later
// Daily Quotes tested: the quotations that come with it, whose day it is, copying, and opening at sign-in in agreement
// with Settings → Apps → Startup. Whether each quotation is in its source is check-sources.py's, which goes online.
using Quotes;

string temp () {
    try { return DirUtils.make_tmp ("quotes-XXXXXX"); } catch (Error e) { error ("%s", e.message); }
}

void put (string path, string text) {
    DirUtils.create_with_parents (Path.get_dirname (path), 0755);
    try { FileUtils.set_contents (path, text); } catch (Error e) { error ("%s", e.message); }
}

string contents (string path) {
    string text;
    try { FileUtils.get_contents (path, out text); } catch (Error e) { return ""; }
    return text;
}

void turn (SignIn s, bool on) {
    try { s.set_on (on); } catch (Error e) { error ("%s", e.message); }
    assert (s.on == on);
}

Collection ours () {
    try { return Collection.built_in (); } catch (Error e) { error ("%s", e.message); }
}

string refusal (string json) {
    try { Collection.parse (json); } catch (Error e) { return e.message; }
    return "";
}

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/quotations/whole", () => {
        var c = ours ();
        assert (c.items.length > 180);
        var seen = new GenericSet<string> (str_hash, str_equal);
        foreach (var q in c.items.data) {
            assert (!seen.contains (q.text));
            seen.add (q.text);
            assert (q.text == q.text.strip () && q.text.char_count () >= 15 && q.text.char_count () <= 300);
            assert (q.text.get_char (0).isupper () || q.text.get_char (0) == '“');
            assert (!("\"" in q.text) && !("'" in q.text));          // typographic marks
            assert (q.title != "" && q.by.name != "" && q.by.years != "" && q.by.about != "");
            assert (q.year == 0 || (q.year >= 1835 && q.year <= 2016));
            assert (q.url.has_prefix ("https://www.marxists.org/") && q.url.has_suffix (".htm"));
        }
    });

    Test.add_func ("/quotations/refused", () => {
        assert (refusal ("[]") != "" && refusal ("{") != "" && refusal ("{}") != "");
        assert (refusal ("""{"people":{},"works":[]}""") == "no quotations");
        assert ("nobody" in refusal ("""{"people":{},"works":[{"by":"nobody","quotes":["x"]}]}"""));
    });

    Test.add_func ("/day/each-once-a-round", () => {
        var c = ours ();
        int n = c.items.length;
        var start = new DateTime.utc (2026, 12, 24, 0, 0, 0);
        var seen = new GenericSet<string> (str_hash, str_equal);
        for (int i = 0; i < n; i++) {
            var q = c.for_day (start.add_days (i));
            assert (!seen.contains (q.text));
            seen.add (q.text);
            // never the same person two days running, over the turn of the round too
            assert (c.for_day (start.add_days (i + 1)).by != q.by);
        }
        assert (c.for_day (start.add_days (n)) == c.for_day (start));
    });

    Test.add_func ("/day/all-day", () => {
        var c = ours ();
        var early = new DateTime.utc (2027, 1, 1, 0, 0, 0), late = new DateTime.utc (2027, 1, 1, 23, 59, 59);
        assert (c.for_day (early) == c.for_day (late));
        assert (c.for_day (late.add_seconds (1)) != c.for_day (late));
        // the person's own calendar day, wherever they are
        assert (c.for_day (new DateTime (new TimeZone.offset (14 * 3600), 2027, 1, 1, 1, 0, 0)) == c.for_day (early));
    });

    Test.add_func ("/copy", () => {
        var q = new Quote ();
        q.by = new Person ();
        q.by.name = "A. Writer";
        q.text = "They said “enough!” and marched.";
        q.title = "A Speech";
        q.year = 1964;
        q.url = "https://www.marxists.org/x.htm";
        assert (q.to_text () == "“They said ‘enough!’ and marched.”\n— A. Writer, A Speech, 1964\nhttps://www.marxists.org/x.htm");
        q.year = 0;
        assert (q.source () == "A Speech");
    });

    Test.add_func ("/sign-in/installed", () => {
        var home = temp (), etc = temp ();
        var mine = home + "/autostart/crimson-quotes.desktop", system = etc + "/autostart/crimson-quotes.desktop";
        var shipped = "[Desktop Entry]\nType=Application\nName=Daily Quotes\nExec=crimson-quotes\n";
        put (system, shipped);
        var s = new SignIn (home, { etc });
        assert (s.on);                                              // on as it's installed, with nothing written
        assert (!FileUtils.test (mine, FileTest.EXISTS));
        turn (s, false);
        assert ("\nHidden=true\n" in contents (mine) && "Exec=crimson-quotes" in contents (mine));
        assert (contents (system) == shipped);
        turn (s, true);
        assert (!FileUtils.test (mine, FileTest.EXISTS));           // back to the system's own
        // as Settings leaves it, and as a bare override
        put (mine, "[Desktop Entry]\nHidden=true\nType=Application\nName=Daily Quotes\nExec=crimson-quotes\n");
        assert (!s.on);
        turn (s, true);
        put (mine, "[Desktop Entry]\nX-GNOME-Autostart-enabled=false\n");
        assert (!s.on);
        // a copy the person changed is kept
        put (mine, "[Desktop Entry]\nHidden=true\nName=Mine\nExec=crimson-quotes --light\n");
        turn (s, true);
        assert ("Exec=crimson-quotes --light" in contents (mine) && "Hidden=false" in contents (mine));
    });

    Test.add_func ("/sign-in/not-installed", () => {
        var home = temp (), etc = temp ();
        var s = new SignIn (home, { etc });
        assert (!s.on);
        turn (s, true);
        assert ("Exec=crimson-quotes\n" in contents (home + "/autostart/crimson-quotes.desktop"));
        turn (s, false);
    });

    Test.add_func ("/sign-in/refused", () => {
        var home = temp ();
        put (home + "/autostart", "a file where the folder goes");
        var s = new SignIn (home, { temp () });
        bool said = false;
        try { s.set_on (true); } catch (Error e) { said = e.message != ""; }
        assert (said && !s.on);
    });

    Test.add_func ("/sign-in/all-off", () => {
        var home = temp ();
        var s = new SignIn (home, { temp () });
        var file = home + "/redstaros/settings.json";
        assert (s.desktop_starts_programs ());
        foreach (var off in new string[] { "false", "\"False\"" }) {
            put (file, "{\"RunAutostart\": %s}".printf (off));
            assert (!s.desktop_starts_programs ());
        }
        foreach (var on in new string[] { "{\"RunAutostart\": true}", "{}", "{\"RunAutostart\": null}", "[]", "broken" }) {
            put (file, on);
            assert (s.desktop_starts_programs ());
        }
    });

    return Test.run ();
}

// SPDX-License-Identifier: GPL-3.0-or-later
// Theme packs (themepack.vala): what a pack may say and what it sets, the packs we ship, installing one from an
// untrusted file, sharing the look as one, and the icons' crimson in another accent.
//   crimson-gtk-themepack-test PACKS_DIR
string packs_dir;

Crimson.ThemePack parse_ok (string text) {
    try { return Crimson.ThemePack.parse (text); }
    catch (Error e) { error ("should have read: %s\n%s", e.message, text); }
}

void refuses (string text, string why) {
    try {
        Crimson.ThemePack.parse (text);
        error ("should have refused (%s):\n%s", why, text);
    } catch (Error e) { /* refused */ }
}

const string HEAD = "[Crimson Banner Theme]\nFormat=1\nName=Test\n";

int main (string[] args) {
    Test.init (ref args);
    packs_dir = args.length > 1 ? args[1] : "data/themes";

    Test.add_func ("/themepack/reads", () => {
        var p = parse_ok (HEAD + "Accent=#0078d4\nGlassTint=#1a2b3c\nGlassOpacity=75\nTitleBars=glass\nMode=Light\n"
                          + "Comment=Blue\nComment[fr]=Bleu\nName[fr]=Essai\nAuthor=Someone\n");
        assert (p.name == "Test" && p.accent == "#0078D4" && p.glass_tint == "#1A2B3C" && p.glass_opacity == 75);
        assert (p.title_bars == "glass" && p.mode == "Light" && p.author == "Someone");
        // the accent first, then what may follow it; light or dark and the title bars only when the pack says
        var s = p.settings ();
        assert (s.length == 5 && s[0] == "Accent\t#0078D4" && s[1] == "Theme\tLight" && s[2] == "TaskbarTint\t#1A2B3C");
        assert (s[3] == "TaskbarOpacity\t75" && s[4] == "WindowChrome\tglass");
        var q = parse_ok (HEAD + "Accent=#C8102E\n");
        assert (q.glass_tint == "" && q.glass_opacity == 60 && q.mode == "" && q.title_bars == "");
        assert (q.settings ().length == 3);
        // written out and read again: the same pack, and the same text
        var again = parse_ok (p.to_text ());
        assert (again.to_text () == p.to_text () && again.accent == p.accent && again.comment == "Blue");
    });

    Test.add_func ("/themepack/refuses", () => {
        refuses ("", "empty");
        refuses ("not a key file at all", "not a key file");
        refuses ("[Something Else]\nFormat=1\nName=x\nAccent=#C8102E\n", "wrong section");
        refuses (HEAD + "Accent=#C8102E\n[Extra]\nA=b\n", "a second section");
        refuses ("[Crimson Banner Theme]\nName=x\nAccent=#C8102E\n", "no format");
        refuses ("[Crimson Banner Theme]\nFormat=one\nName=x\nAccent=#C8102E\n", "format not a number");
        refuses ("[Crimson Banner Theme]\nFormat=1\nAccent=#C8102E\n", "no name");
        refuses ("[Crimson Banner Theme]\nFormat=1\nName=  \nAccent=#C8102E\n", "a blank name");
        refuses (HEAD, "no accent");
        refuses (HEAD + "Accent=red\n", "a named colour");
        refuses (HEAD + "Accent=#FFEB3B\n", "too light for white text");
        refuses (HEAD + "Accent=#101012\n", "too dark to show on the dark backdrop");
        refuses (HEAD + "Accent=#C8102E\nGlassTint=blue\n", "a tint that isn't one");
        refuses (HEAD + "Accent=#C8102E\nGlassOpacity=29\n", "glass too faint");
        refuses (HEAD + "Accent=#C8102E\nGlassOpacity=101\n", "glass over 100");
        refuses (HEAD + "Accent=#C8102E\nGlassOpacity=half\n", "opacity not a number");
        refuses (HEAD + "Accent=#C8102E\nMode=Sepia\n", "an unknown mode");
        refuses (HEAD + "Accent=#C8102E\nTitleBars=wood\n", "unknown title bars");
        refuses (HEAD + "Accent=#C8102E\nWallpaper=/etc/passwd\n", "a setting packs don't have");
        // a translated accent isn't read, and isn't kept
        var t = parse_ok (HEAD + "Accent=#C8102E\nAccent[fr]=#0078D4\n");
        assert (t.accent == "#C8102E" && !t.to_text ().contains ("#0078D4"));
        refuses (HEAD + "Accent=#C8102E\nAuthor=" + string.nfill (61, 'a') + "\n", "a long author");
        refuses (HEAD + "Accent=#C8102E\nComment=a\\tb\n", "a control character");
        refuses (HEAD + "Accent=#C8102E\n#" + string.nfill (Crimson.ThemePack.MAX_BYTES, 'x') + "\n", "too large");
        try {
            Crimson.ThemePack.parse ("[Crimson Banner Theme]\nFormat=2\nName=x\nAccent=#C8102E\n");
            assert_not_reached ();
        } catch (Crimson.ThemePackError e) { assert (e is Crimson.ThemePackError.NEWER); }
    });

    Test.add_func ("/themepack/accents", () => {
        // every accent Settings offers can be a pack's (Session.ShellSettings.ACCENTS)
        foreach (var a in new string[] { "#0078D4", "#C8102E", "#107C10", "#D83B01", "#744DA9", "#00828A", "#5D5A58" }) {
            string? why;
            assert (Crimson.ThemePack.accent_usable (a, out why));
        }
        assert (Crimson.ThemePack.contrast ("#FFFFFF", "#000000") > 20.5);
        assert (Crimson.ThemePack.contrast ("#777777", "#777777") == 1);
    });

    Test.add_func ("/themepack/shipped", () => {
        // the packs we ship read, are in our own form, and the house look is crimson under the smoked glass
        var packs = Crimson.ThemePack.installed ({ packs_dir });
        assert (packs.length >= 4);
        bool house = false;
        foreach (var p in packs) {
            string text;
            try { FileUtils.get_contents (p.path, out text); } catch (Error e) { error (e.message); }
            if (text != p.to_text ()) error ("%s isn't in our own form; write it as:\n%s", p.path, p.to_text ());
            assert (Path.get_basename (p.path) == p.file_name ());
            if (p.name == "Crimson Banner") {
                house = p.accent == "#C8102E" && p.glass_tint == "" && p.glass_opacity == 60 && p.title_bars == "metal"
                        && p.mode == "";
            }
        }
        assert (house);
    });

    Test.add_func ("/themepack/install-and-share", () => {
        string tmp;
        try { tmp = DirUtils.make_tmp ("themepack-XXXXXX"); } catch (Error e) { error (e.message); }
        var shared = Path.build_filename (tmp, "From a friend.crimson-theme");
        var mine = Path.build_filename (tmp, "mine");
        try {
            // a pack as someone might write it: comments, spaces, lower case; installed in our own form
            FileUtils.set_contents (shared, "# made by hand\n[Crimson Banner Theme]\nFormat = 1\nName = Night  Shift!\n"
                                    + "Accent = #744da9\nGlassTint = accent\n");
            var dest = Crimson.ThemePack.install (shared, mine);
            assert (Path.get_basename (dest) == "night-shift.cbtheme");
            string text;
            FileUtils.get_contents (dest, out text);
            assert (text.contains ("Accent=#744DA9\n") && !text.contains ("made by hand"));
            var list = Crimson.ThemePack.installed ({ mine });
            assert (list.length == 1 && list[0].name == "Night  Shift!");
            // one kept from before under the old extension is still found, once, and the new one of its name wins
            FileUtils.set_contents (Path.build_filename (mine, "night-shift.crimson-theme"), text.replace ("#744DA9", "#107C10"));
            list = Crimson.ThemePack.installed ({ mine });
            assert (list.length == 1 && list[0].accent == "#744DA9");
            FileUtils.unlink (dest);
            list = Crimson.ThemePack.installed ({ mine });
            assert (list.length == 1 && list[0].accent == "#107C10");
            // a file that isn't a pack isn't installed
            var bad = Path.build_filename (tmp, "bad.cbtheme");
            FileUtils.set_contents (bad, "[Crimson Banner Theme]\nFormat=1\nName=x\nAccent=#FFFFFF\n");
            try { Crimson.ThemePack.install (bad, mine); assert_not_reached (); } catch (Error e) { }
            assert (Crimson.ThemePack.installed ({ mine }).length == 1);
            // nor a folder
            try { Crimson.ThemePack.install (tmp, mine); assert_not_reached (); } catch (Error e) { }

            // the look now, shared as a pack, matches the settings it came from
            var values = new HashTable<string, string> (str_hash, str_equal);
            values.insert ("Accent", "#00828A");
            values.insert ("Theme", "Light");
            values.insert ("TaskbarTint", "accent");
            values.insert ("TaskbarOpacity", "80");
            values.insert ("WindowChrome", "glass");
            var p = Crimson.ThemePack.from_settings ("Lagoon", values);
            assert (p.mode == "" && p.matches (values));
            assert (Crimson.ThemePack.from_settings ("Lagoon", values, true).mode == "Light");
            values.insert ("TaskbarOpacity", "81");
            assert (!p.matches (values));
            // a custom accent that isn't readable can't be shared either
            values.insert ("Accent", "#FFFF00");
            try { Crimson.ThemePack.from_settings ("Bad", values); assert_not_reached (); } catch (Error e) { }
        } catch (Error e) { error (e.message); }
        Posix.system ("rm -rf '%s'".printf (tmp));
    });

    Test.add_func ("/themepack/icons", () => {
        // crimson becomes the accent exactly; its shades and highlights follow in the accent's hue; the rest stays
        assert (Crimson.ThemePack.accent_shade ("#C8102E", "#0078D4") == "#0078D4");
        assert (Crimson.ThemePack.accent_shade ("#c8102e", "#107C10") == "#107C10");
        foreach (var shade in new string[] { "#7E0A1C", "#5E0614", "#4A0410", "#FF8A96" }) {
            var s = Crimson.ThemePack.accent_shade (shade, "#0078D4");
            assert (s != null && s != shade);
        }
        foreach (var other in new string[] { "#FFFFFF", "#000000", "#2A2A2F", "#FFB347", "#8F8F99", "#F6DF97", "#D99A1E" })
            assert (Crimson.ThemePack.accent_shade (other, "#0078D4") == null);
        var svg = "<rect fill=\"#C8102E\" stroke=\"#2A2A2F\"/><stop stop-color=\"#7E0A1C\"/><path fill=\"#C8102E80\"/>";
        var blue = Crimson.ThemePack.recolour_svg (svg, "#0078D4");
        assert (blue.contains ("fill=\"#0078D4\"") && blue.contains ("#2A2A2F") && !blue.contains ("#7E0A1C"));
        assert (blue.contains ("#C8102E80"));    // eight digits: not a colour this reads
        assert (Crimson.ThemePack.recolour_svg (svg, "#C8102E") == svg);
    });

    return Test.run ();
}

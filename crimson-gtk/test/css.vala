// SPDX-License-Identifier: GPL-3.0-or-later
// The theme's style sheet, read by GTK in both themes and with every accent the shell offers: a line GTK can't read
// would be dropped without a word, so here it fails the test.
int main (string[] args) {
    Test.init (ref args);
    // the widgets below only check colours: without a session bus (CI's container) GTK's accessibility warns, and
    // Test makes every warning fatal
    Environment.set_variable ("GTK_A11Y", "none", false);
    string[] accents = { "#C8102E", "#0078D4", "#107C10", "#D83B01", "#744DA9", "#00828A", "#5D5A58", "not a colour" };
    foreach (var mode in new Crimson.Mode[] { Crimson.Mode.DARK, Crimson.Mode.LIGHT }) {
        var m = mode;
        Test.add_data_func ("/theme/%s".printf (m == Crimson.Mode.DARK ? "dark" : "light"), () => {
            foreach (var a in accents) {
                var css = Crimson.Theme.css_for (m, a);
                assert (css.contains ("@define-color accent ") && css.contains (".pill") && css.contains ("@define-color backdrop_top"));
                assert (css.contains ("filechooser columnview"));
                assert (Crimson.Theme.css_for_gtk3 (m, a).contains ("filechooser treeview.view"));
                var problems = new GenericArray<string> ();
                var p = new Gtk.CssProvider ();
                p.parsing_error.connect ((section, error) => {
                    problems.add ("%s: %s".printf (section.to_string (), error.message));
                });
                p.load_from_string (css);
                for (int i = 0; i < problems.length; i++) printerr ("%s (accent %s)\n", problems[i], a);
                assert (problems.length == 0);
            }
        });
    }
    Test.add_func ("/theme/colours", () => {
        assert (Crimson.Theme.is_colour ("#C8102E"));
        assert (!Crimson.Theme.is_colour ("crimsonish"));
        assert (!Crimson.Theme.is_colour (""));
        // GTK 4's theme sheet: every named colour turned into a variable, dark by media query
        var sheet = Crimson.Theme.gtk4_sheet ("#0078D4");
        assert (!sheet.contains ("@panel") && !sheet.contains ("@accent") && !sheet.contains ("@define-color"));
        assert (sheet.contains ("var(--cb-panel)") && sheet.contains ("@media (prefers-color-scheme: dark)"));
        assert (sheet.contains ("--cb-accent: #0078D4;"));
        assert (sheet.contains ("filechooser columnview"));
        assert (!sheet.contains ("window.deck-look"));
        string soft, text;
        Crimson.Theme.accent_colours (Crimson.Mode.DARK, "#C8102E", out soft, out text);
        assert (soft == "rgba(200, 16, 46, 0.23)" && text == "#E17C8C");   // DESIGN.md's crimson text on dark
        // a bad accent falls back to crimson
        assert (Crimson.Theme.css_for (Crimson.Mode.DARK, "nope").contains ("@define-color accent #C8102E;"));
    });
    // the theme folder other programs use, read by GTK 4 itself: it needs a display, for GTK's own theme to start from
    var folder = args.length > 1 ? args[1] : null;
    if (folder != null) Test.add_data_func ("/theme/folder", () => {
        if (!Gtk.init_check ()) {
            if (Environment.get_variable ("CRIMSON_GTK_REQUIRE_DISPLAY") != null) error ("no display");
            Test.skip ("no display");
            return;
        }
        // Exercise the selectors on GTK widgets as well as parsing the files.
        var window = new Gtk.Window ();
        window.add_css_class ("deck-look");
        var key = Crimson.pill ("Save a copy");
        assert (key.label == "Save a copy");
        key.add_css_class ("on");
        window.child = key;
        foreach (var mode in new Crimson.Mode[] { Crimson.Mode.DARK, Crimson.Mode.LIGHT }) {
            Crimson.Theme.apply_mode (mode, "#0078D4");
            var colour = key.get_color ();
            assert (colour.blue > colour.red && colour.blue > colour.green);
            window.add_css_class ("high-contrast");
            colour = key.get_color ();
            assert (colour.red == 1 && colour.green == 1 && colour.blue == 1);
            window.remove_css_class ("high-contrast");
        }
        window.destroy ();
        foreach (var name in new string[] { "gtk.css", "gtk-dark.css" }) {
            var path = Path.build_filename (folder, "gtk-4.0", name);
            assert (FileUtils.test (path, FileTest.EXISTS));
            var problems = new GenericArray<string> ();
            var p = new Gtk.CssProvider ();
            p.parsing_error.connect ((section, error) => { problems.add ("%s: %s".printf (section.to_string (), error.message)); });
            p.load_from_path (path);
            for (int i = 0; i < problems.length; i++) printerr ("%s\n", problems[i]);
            assert (problems.length == 0);
        }
        assert (FileUtils.test (Path.build_filename (folder, "index.theme"), FileTest.EXISTS));
        assert (FileUtils.test (Path.build_filename (folder, "gtk-3.0", "gtk-dark.css"), FileTest.EXISTS));
    });
    return Test.run ();
}

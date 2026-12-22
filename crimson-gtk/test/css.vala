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
        // GTK 4 marks every widget round the focused one :focus-visible: a ring drawn on :focus-visible alone framed
        // the whole window. And a focused entry keeps GTK's own outline (its blue) unless it's turned off.
        var dark = Crimson.Theme.css_for (Crimson.Mode.DARK, "#C8102E");
        assert (!dark.contains ("*:focus-visible { outline:") && !dark.contains (" :focus-visible { outline:"));
        assert (dark.contains ("*:focus:focus-visible { outline: 2px solid @accent;"));
        assert (dark.contains ("box-shadow: inset 0 0 0 1px @accent; outline: none; }"));
        string soft, text;
        Crimson.Theme.accent_colours (Crimson.Mode.DARK, "#C8102E", out soft, out text);
        assert (soft == "rgba(200, 16, 46, 0.23)" && text == "#E17C8C");   // DESIGN.md's crimson text on dark
        // the taskbar's tint: the smoked glass, a dark colour as it is, the accent, and a pale one deepened in its own hue
        // until the taskbar's white labels keep 4.5:1
        assert (Crimson.Theme.taskbar_tint_hex ("", "#C8102E") == Crimson.Theme.TASKBAR_SMOKE);
        assert (Crimson.Theme.taskbar_tint_hex ("#1A2B3C", "#C8102E") == "#1A2B3C");
        assert (Crimson.Theme.taskbar_tint_hex ("accent", "#C8102E") == "#C8102E");
        assert (Crimson.Theme.taskbar_tint_hex ("red", "#C8102E") == Crimson.Theme.TASKBAR_SMOKE);
        assert (Crimson.Theme.is_taskbar_tint ("#abcdef") && !Crimson.Theme.is_taskbar_tint ("#abc") && !Crimson.Theme.is_taskbar_tint ("blue"));
        foreach (var pale in new string[] { "#FFFFFF", "#FFEB3B", "#00FF00", "#87CEEB", "#FFC0CB" }) {
            int r, g, b;
            Crimson.Theme.taskbar_tint (pale, "#C8102E", out r, out g, out b);
            double l = Crimson.Theme.luminance (r / 255.0, g / 255.0, b / 255.0);
            assert ((1.05 / (l + 0.05)) >= 4.5);
            // still the colour asked for, only darker: not pushed all the way to black
            assert (l > 0.12);
        }
        int yr, yg, yb;
        Crimson.Theme.taskbar_tint ("#FFEB3B", "#C8102E", out yr, out yg, out yb);
        assert (yr > yg && yg > yb);   // yellow stays yellow (an olive gold)
        // a bad accent falls back to crimson
        assert (Crimson.Theme.css_for (Crimson.Mode.DARK, "nope").contains ("@define-color accent #C8102E;"));
    });
    // an app's window as a pane of the desktop's glass (DESIGN.md, "Glass"): GTK reads its sheet, and the words on it keep
    // 4.5:1 over a white window, in every tint and at every opacity the taskbar takes
    Test.add_func ("/theme/window-glass", () => {
        foreach (var tint in new string[] { "", "accent", "#0078D4", "#107C10", "#FFFFFF", "#FFEB3B", "#00FF00" })
            foreach (var opacity in new int[] { 30, 60, 100 }) {
                int r, g, b;
                Crimson.Theme.taskbar_tint (tint, "#C8102E", out r, out g, out b);
                var pane = Gdk.RGBA ();
                assert (pane.parse (Crimson.window_glass_colour (r, g, b, opacity)));
                assert (pane.alpha > 0.755 && (opacity < 100 || pane.alpha == 1));
                double[] ground = {}, muted = {};
                foreach (var c in new double[] { pane.red, pane.green, pane.blue }) {
                    double shown = c * pane.alpha + (1 - pane.alpha);       // a white window behind
                    shown += (1 - shown) * 0.05;                            // the frost
                    shown += (1 - shown) * 0.105;                           // the sheen where a bar's words begin
                    ground += shown;
                    muted += shown + (1 - shown) * 0.84;
                }
                double under = Crimson.Theme.luminance (ground[0], ground[1], ground[2]) + 0.05;
                assert (1.05 / under >= 4.5);
                assert ((Crimson.Theme.luminance (muted[0], muted[1], muted[2]) + 0.05) / under >= 4.5);
                var problems = 0;
                var p = new Gtk.CssProvider ();
                p.parsing_error.connect ((section, error) => { printerr ("%s: %s\n", section.to_string (), error.message); problems++; });
                p.load_from_string (Crimson.Theme.glass_sheet (r, g, b, opacity));
                assert (problems == 0);
            }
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

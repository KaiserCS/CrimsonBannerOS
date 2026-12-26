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
        // the displays' digits: the accent lit up, readable on their glass; our crimson keeps the LCD's red
        assert (Crimson.Theme.lit ("#C8102E") == "#F02028" && Crimson.Theme.lit ("nope") == "#F02028");
        assert (Crimson.Theme.lit ("#107C10") == "#1FF01F");
        foreach (var a in new string[] { "#0078D4", "#107C10", "#D83B01", "#744DA9", "#00828A", "#5D5A58", "#0000FF", "#000000" }) {
            var c = Gdk.RGBA ();
            assert (c.parse (Crimson.Theme.lit (a)));
            assert ((Crimson.Theme.luminance (c.red, c.green, c.blue) + 0.05) / 0.0537 >= 4.5);
            assert (Crimson.Theme.css_for (Crimson.Mode.LIGHT, a).contains ("@define-color lcd_digit " + Crimson.Theme.lit (a) + ";"));
        }
        // a bad accent falls back to crimson
        assert (Crimson.Theme.css_for (Crimson.Mode.DARK, "nope").contains ("@define-color accent #C8102E;"));
    });
    // the wallpapers that follow the accent: the greys stay, the crimson becomes the accent, and the picture given is
    // never changed
    Test.add_data_func ("/theme/accent-picture", () => {
        assert (Crimson.AccentPicture.follows ("/usr/pictures/ember-4k.jpg", "/usr/pictures"));
        assert (Crimson.AccentPicture.follows ("/usr/pictures/cone-nebula-4k.jpg", "/usr/pictures"));
        // the emblem is crimson whatever the accent, and a photograph keeps its colours
        foreach (var own in new string[] { "crimson-banner", "crimson-deck", "crimson-daylight", "flatirons" })
            assert (!Crimson.AccentPicture.follows ("/usr/pictures/" + own + "-4k.jpg", "/usr/pictures"));
        assert (!Crimson.AccentPicture.follows ("/home/comrade/ember-4k.jpg", "/usr/pictures"));
        var drawn = new Gdk.Pixbuf (Gdk.Colorspace.RGB, false, 8, 3, 2);      // 3 wide: its rows are padded
        drawn.fill ((uint32) 0x808080FF);
        new Gdk.Pixbuf.subpixbuf (drawn, 2, 1, 1, 1).fill ((uint32) 0xC81020FF);
        foreach (var a in accents) {
            if (a == "not a colour" || a == "#C8102E") {
                assert (Crimson.AccentPicture.tinted (drawn, a) == drawn);
                continue;
            }
            var made = Crimson.AccentPicture.tinted (drawn, a);
            uint8* p = made.get_pixels ();
            assert (p[0] == 0x80 && p[1] == 0x80 && p[2] == 0x80);
            p += made.rowstride + 6;
            var c = Gdk.RGBA ();
            assert (c.parse (a));
            // the colours in the accent's own order, and lit
            assert ((p[0] > p[2]) == (c.red > c.blue) && (p[1] > p[2]) == (c.green > c.blue));
            assert (int.max (p[0], int.max (p[1], p[2])) > 0x80);
            uint8* before = drawn.get_pixels ();
            before += drawn.rowstride + 6;
            assert (before[0] == 0xC8 && before[1] == 0x10 && before[2] == 0x20);
        }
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
                var sheet = Crimson.Theme.glass_sheet (r, g, b, opacity);
                p.load_from_string (sheet);
                assert (problems == 0);
                // every stand-in in keys.css written out: one left over would be read as a widget nobody has
                foreach (var word in new string[] { "KEY", "QUIET", "PLAIN", "RECESS" }) assert (!sheet.contains (word));
                assert (sheet.contains ("button.pill") && sheet.contains ("switch:checked"));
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
        // a menu GTK could have made itself: glass, so its words are white in the light theme too
        var menu = new Gtk.Popover ();
        var item = new Gtk.Label ("Open");
        menu.child = item;
        menu.set_parent (key);
        foreach (var mode in new Crimson.Mode[] { Crimson.Mode.DARK, Crimson.Mode.LIGHT }) {
            Crimson.Theme.apply_mode (mode, "#0078D4");
            var words = item.get_color ();
            assert (words.red == 1 && words.green == 1 && words.blue == 1);
            // a key that is on is lit at its foot: its words are white in both themes (DESIGN.md, "Glass and chrome keys")
            var colour = key.get_color ();
            assert (colour.red == 1 && colour.green == 1 && colour.blue == 1);
            window.add_css_class ("high-contrast");
            colour = key.get_color ();
            assert (colour.red == 1 && colour.green == 1 && colour.blue == 1);
            window.remove_css_class ("high-contrast");
        }
        menu.unparent ();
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

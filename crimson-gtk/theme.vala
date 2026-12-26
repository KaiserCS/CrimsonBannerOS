// SPDX-License-Identifier: GPL-3.0-or-later
// Crimson Banner's look for GTK 4 programs: the shell's colour tokens and components (the C# shell's Shell.axaml,
// DESIGN.md) as GTK CSS, and the common parts built in code under the same names as the shell's Deck helpers. Every
// program that leaves .NET and Avalonia uses it, so the system stays one piece as it moves (ROADMAP, 5).
//
//   Crimson.Theme.apply ();                  the person's theme and accent, as the shell's settings say
//   Crimson.Theme.apply_mode (Crimson.Mode.DARK, "#C8102E");   a fixed one (the login screen)
//   Crimson.kicker ("SECTION"), Crimson.pill ("Save", true), Crimson.panel (), Crimson.lcd (…)
namespace Crimson {

public enum Mode { DARK, LIGHT }

public class Theme : Object {
    public const string DEFAULT_ACCENT = "#C8102E";
    /// The brand mark's colour, whatever the accent.
    public const string BRAND = "#C8102E";
    public const string DANGER = "#E81123";

    private static Gtk.CssProvider? provider;

    /// The shell's own choice (~/.config/redstaros/settings.json): Light, or Dark (also for System, as the shell's
    /// default is dark), and the accent. Anything missing or unreadable: dark and crimson.
    public static void from_settings (out Mode mode, out string accent) {
        mode = Mode.DARK;
        accent = DEFAULT_ACCENT;
        var path = Path.build_filename (Environment.get_user_config_dir (), "redstaros", "settings.json");
        try {
            var p = new Json.Parser ();
            p.load_from_file (path);
            var root = p.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return;
            var o = root.get_object ();
            if (o.get_string_member_with_default ("Theme", "") == "Light") mode = Mode.LIGHT;
            var a = o.get_string_member_with_default ("Accent", "");
            if (is_colour (a)) accent = a;
        } catch (Error e) { /* the defaults */ }
    }

    public static bool is_colour (string text) {
        var c = Gdk.RGBA ();
        return text.length > 0 && c.parse (text);
    }

    /// The whole style sheet for a theme and an accent: the tokens, the accent and what's made from it, then the
    /// components. Public for the tests, which check GTK reads every line of it.
    public static string css_for (Mode mode, string accent, bool deck = true) {
        var a = is_colour (accent) ? accent : DEFAULT_ACCENT;
        var sb = new StringBuilder ();
        sb.append (resource (mode == Mode.DARK ? "dark.css" : "light.css"));
        sb.append ("\n@define-color accent %s;\n".printf (a));
        sb.append ("@define-color accent_soft alpha(@accent, 0.23);\n");
        sb.append ("@define-color lcd_digit %s;\n".printf (lit (a)));
        // small text in the accent: lightened on dark, where the accent itself is under 3:1 (DESIGN.md)
        sb.append (mode == Mode.DARK ? "@define-color accent_text mix(@accent, #FFFFFF, 0.45);\n" : "@define-color accent_text @accent;\n");
        sb.append ("@define-color brand %s;\n@define-color danger %s;\n".printf (BRAND, DANGER));
        // GTK 4.16 and later colour their own pieces from these variables (GTK's blue, otherwise); an older GTK can't
        // read :root and would warn at every start
        if (Gtk.get_major_version () > 4 || Gtk.get_minor_version () >= 16)
            sb.append (":root { --accent-bg-color: %s; --accent-fg-color: #FFFFFF; --accent-color: %s; }\n".printf (
                a, mode == Mode.DARK ? "mix(%s, #FFFFFF, 0.45)".printf (a) : a));
        sb.append (resource ("base.css"));
        sb.append (resource ("filechooser.css"));
        // the deck look, for a window that asks for it (.deck-look): ours only, not GTK 4's theme folder
        if (deck) sb.append (resource ("deck.css"));
        return sb.str;
    }

    /// An accent as lit digits on a display's black glass (@lcd_glass): its hue at full brightness, then paler until it
    /// reads at 4.5:1. Our crimson is the LCD's own red.
    public static string lit (string accent) {
        const string RED = "#F02028";
        var c = Gdk.RGBA ();
        if (!is_colour (accent) || accent.up () == DEFAULT_ACCENT || !c.parse (accent)) return RED;
        double[] v = { c.red, c.green, c.blue };
        double most = double.max (v[0], double.max (v[1], v[2]));
        for (int i = 0; i < 3; i++) v[i] = most > 0 ? v[i] / most * 0.94 : 0.94;
        const double GLASS = 0.0537;        // the glass's own luminance and WCAG's 0.05 (luminance () is rough this near black)
        while ((luminance (v[0], v[1], v[2]) + 0.05) / GLASS < 4.6) for (int i = 0; i < 3; i++) v[i] += (1 - v[i]) * 0.05;
        return "#%02X%02X%02X".printf ((int) (v[0] * 255 + 0.5), (int) (v[1] * 255 + 0.5), (int) (v[2] * 255 + 0.5));
    }

    /// The same for GTK 3 programs: the tokens, the accent, and the GTK 3 components (no CSS variables there).
    public static string css_for_gtk3 (Mode mode, string accent) {
        var a = is_colour (accent) ? accent : DEFAULT_ACCENT;
        var sb = new StringBuilder ();
        sb.append (resource (mode == Mode.DARK ? "dark.css" : "light.css"));
        sb.append ("\n@define-color accent %s;\n".printf (a));
        sb.append ("@define-color accent_soft alpha(@accent, 0.23);\n");
        sb.append ("@define-color lcd_digit %s;\n".printf (lit (a)));
        sb.append (mode == Mode.DARK ? "@define-color accent_text mix(@accent, #FFFFFF, 0.45);\n" : "@define-color accent_text @accent;\n");
        sb.append ("@define-color brand %s;\n@define-color danger %s;\n".printf (BRAND, DANGER));
        sb.append (resource ("base-gtk3.css"));
        sb.append (resource ("filechooser.css"));
        return sb.str;
    }

    /// The colour tokens of a theme file (dark.css or light.css), by name.
    private static HashTable<string, string> tokens (Mode mode) {
        var map = new HashTable<string, string> (str_hash, str_equal);
        try {
            var re = new Regex ("@define-color\\s+([a-z_]+)\\s+([^;]+);");
            // the match info reads the text as it steps through the matches: the text has to outlive it (a
            // temporary freed after match () left next () reading freed memory)
            var text = resource (mode == Mode.DARK ? "dark.css" : "light.css");
            MatchInfo m;
            if (re.match (text, 0, out m))
                do { map.insert (m.fetch (1), m.fetch (2).strip ()); } while (m.next ());
        } catch (RegexError e) { critical ("crimson-gtk: %s", e.message); }
        return map;
    }

    /// The accent and what's made from it, as plain colours: the soft wash, and small text (lightened on dark).
    public static void accent_colours (Mode mode, string accent, out string soft, out string text) {
        var c = Gdk.RGBA ();
        if (!c.parse (is_colour (accent) ? accent : DEFAULT_ACCENT)) c.parse (DEFAULT_ACCENT);
        // (rounded by hand: Math.round would need libm in every program that uses the theme)
        int r = (int) (c.red * 255 + 0.5), g = (int) (c.green * 255 + 0.5), b = (int) (c.blue * 255 + 0.5);
        soft = "rgba(%d, %d, %d, 0.23)".printf (r, g, b);
        if (mode == Mode.LIGHT) { text = "#%02X%02X%02X".printf (r, g, b); return; }
        // mixed 45% with white, as the shell's ShellAccentTextBrush
        text = "#%02X%02X%02X".printf ((int) (r * 0.55 + 255 * 0.45 + 0.5), (int) (g * 0.55 + 255 * 0.45 + 0.5),
                                       (int) (b * 0.55 + 255 * 0.45 + 0.5));
    }

    /// The taskbar's own smoked glass, when no tint is chosen.
    public const string TASKBAR_SMOKE = "#101014";

    /// Whether `tint` is a value TaskbarTint takes: "" (the smoked glass), "accent", or a colour as #RRGGBB.
    public static bool is_taskbar_tint (string tint) {
        if (tint == "" || tint == "accent") return true;
        if (tint.length != 7 || tint[0] != '#') return false;
        for (int i = 1; i < 7; i++) if (!tint[i].isxdigit ()) return false;
        return true;
    }

    /// The colour the taskbar's glass is drawn in for a TaskbarTint (see is_taskbar_tint) and the accent: the tint
    /// itself, deepened (its hue kept) until the taskbar's white labels have at least 4.5:1 against it, so a pale
    /// choice such as yellow still reads. The smoked glass and anything unreadable give TASKBAR_SMOKE.
    public static void taskbar_tint (string tint, string accent, out int r, out int g, out int b) {
        var chosen = tint == "accent" ? accent : tint;
        var c = Gdk.RGBA ();
        if (tint == "" || !is_taskbar_tint (tint) || !c.parse (chosen)) c.parse (TASKBAR_SMOKE);
        // white text keeps 4.5:1 on a luminance of at most 0.18 (1.05 / 0.23 = 4.57)
        deepen (c.red, c.green, c.blue, 0.18, out r, out g, out b);
    }

    /// The largest share of a colour whose luminance is at most `most`, its hue kept.
    internal static void deepen (double cr, double cg, double cb, double most, out int r, out int g, out int b) {
        double keep = 1;
        if (luminance (cr, cg, cb) > most) {
            double low = 0, high = 1;
            for (int i = 0; i < 16; i++) {
                double mid = (low + high) / 2;
                if (luminance (cr * mid, cg * mid, cb * mid) > most) high = mid; else low = mid;
            }
            keep = low;
        }
        // (rounded by hand, as accent_colours: no libm)
        r = (int) (cr * keep * 255 + 0.5);
        g = (int) (cg * keep * 255 + 0.5);
        b = (int) (cb * keep * 255 + 0.5);
    }

    /// The glass the taskbar, glass title bars and the shell's panels share, as the shell's settings say: TaskbarTint
    /// drawn as taskbar_tint draws it, and TaskbarOpacity (30–100%, 60 when unset or unreadable).
    public static void glass_from_settings (out int r, out int g, out int b, out int opacity) {
        string tint = "", accent = DEFAULT_ACCENT;
        opacity = 60;
        var path = Path.build_filename (Environment.get_user_config_dir (), "redstaros", "settings.json");
        try {
            var p = new Json.Parser ();
            p.load_from_file (path);
            var root = p.get_root ();
            if (root != null && root.get_node_type () == Json.NodeType.OBJECT) {
                var o = root.get_object ();
                tint = o.get_string_member_with_default ("TaskbarTint", "");
                var a = o.get_string_member_with_default ("Accent", "");
                if (is_colour (a)) accent = a;
                if (o.has_member ("TaskbarOpacity")) {
                    var n = o.get_member ("TaskbarOpacity");
                    int64 v = -1;
                    var t = n.get_node_type () == Json.NodeType.VALUE ? n.get_value_type () : Type.INVALID;
                    if (t == typeof (int64)) v = n.get_int ();
                    else if (t == typeof (double)) v = (int64) n.get_double ();
                    else if (t == typeof (string) && !int64.try_parse (n.get_string (), out v)) v = -1;
                    if (v >= 0) opacity = (int) v.clamp (30, 100);
                }
            }
        } catch (Error e) { /* the smoked glass at 60% */ }
        taskbar_tint (tint, accent, out r, out g, out b);
    }

    /// The same as #RRGGBB.
    public static string taskbar_tint_hex (string tint, string accent) {
        int r, g, b;
        taskbar_tint (tint, accent, out r, out g, out b);
        return "#%02X%02X%02X".printf (r, g, b);
    }

    /// Relative luminance (WCAG) of a colour with channels 0–1; sRGB's curve by a cubic that stays within 0.5% of it
    /// (without libm's pow).
    public static double luminance (double r, double g, double b) {
        return 0.2126 * linear (r) + 0.7152 * linear (g) + 0.0722 * linear (b);
    }

    private static double linear (double v) {
        return v * (0.012522878 + v * (0.682171111 + v * 0.305306011));
    }

    /// A theme's tokens and accent as CSS variables (--cb-fg, --cb-panel…), and GTK's own accent variables.
    private static string variables (Mode mode, string accent) {
        var sb = new StringBuilder ();
        var t = tokens (mode);
        foreach (var name in sorted_keys (t)) sb.append ("  --cb-%s: %s;\n".printf (name.replace ("_", "-"), t.get (name)));
        string soft, text;
        accent_colours (mode, accent, out soft, out text);
        var a = is_colour (accent) ? accent : DEFAULT_ACCENT;
        sb.append ("  --cb-accent: %s;\n  --cb-accent-soft: %s;\n  --cb-accent-text: %s;\n".printf (a, soft, text));
        sb.append ("  --cb-brand: %s;\n  --cb-danger: %s;\n".printf (BRAND, DANGER));
        sb.append ("  --accent-bg-color: %s;\n  --accent-fg-color: #FFFFFF;\n  --accent-color: %s;\n".printf (a, text));
        return sb.str;
    }

    private static string[] sorted_keys (HashTable<string, string> t) {
        var list = new GenericArray<string> ();
        foreach (var k in t.get_keys ()) list.add (k);
        list.sort (strcmp);
        string[] keys = {};
        for (int i = 0; i < list.length; i++) keys += list[i];
        return keys;
    }

    /// base.css with its named colours (@panel) as CSS variables (var(--cb-panel)), and its @define-color lines gone
    /// (they're the variables now), so one sheet can be light or dark by media query.
    public static string with_variables (string css) {
        var known = new GenericSet<string> (str_hash, str_equal);
        var dark = tokens (Mode.DARK);      // kept: get_keys () points into the table
        foreach (var k in dark.get_keys ()) known.add (k);
        foreach (var k in new string[] { "accent", "accent_soft", "accent_text", "brand", "danger" }) known.add (k);
        var sb = new StringBuilder ();
        foreach (var line in css.split ("\n")) {
            if (line.strip ().has_prefix ("@define-color")) continue;
            sb.append (line);
            sb.append_c ('\n');
        }
        try {
            var re = new Regex ("@([a-z_]+)\\b");
            return re.replace_eval (sb.str, -1, 0, 0, (m, res) => {
                var name = m.fetch (1);
                res.append (known.contains (name) ? "var(--cb-%s)".printf (name.replace ("_", "-")) : m.fetch (0));
                return false;
            });
        } catch (RegexError e) {
            critical ("crimson-gtk: %s", e.message);
            return sb.str;
        }
    }

    private const string ROOTS = ":root";

    /// A sheet's @names (@menu, @accent…) as the plain colours of one look: for popovers, where GTK doesn't
    /// resolve the theme's variables.
    public static string with_colours (string css, Mode mode, string accent) {
        var values = tokens (mode);
        string soft, text;
        accent_colours (mode, accent, out soft, out text);
        values.insert ("accent", is_colour (accent) ? accent : DEFAULT_ACCENT);
        values.insert ("accent_soft", soft);
        values.insert ("accent_text", text);
        values.insert ("brand", BRAND);
        values.insert ("danger", DANGER);
        try {
            var re = new Regex ("@([a-z_]+)\\b");
            return re.replace_eval (css, -1, 0, 0, (m, res) => {
                var v = values.get (m.fetch (1));
                res.append (v ?? m.fetch (0));
                return false;
            });
        } catch (RegexError e) {
            critical ("crimson-gtk: %s", e.message);
            return css;
        }
    }

    /// The GTK 4 theme's gtk.css: light by default, dark by GTK's colour scheme (GTK 4.20 and later choose this way).
    public static string gtk4_sheet (string accent) {
        var sb = new StringBuilder ();
        sb.append ("@import url(\"%s\");\n".printf (GTK4_LIGHT));
        sb.append (ROOTS + " {\n" + variables (Mode.LIGHT, accent) + "}\n");
        sb.append ("@media (prefers-color-scheme: dark) {\n" + ROOTS + " {\n" + variables (Mode.DARK, accent) + "}\n");
        sb.append (resource ("dark-surfaces.css"));
        sb.append ("}\n");
        sb.append (with_variables (resource ("base.css")));
        sb.append (with_variables (resource ("filechooser.css")));
        // popovers last, in plain colours: light, then dark under the media query (they don't see the variables)
        sb.append (with_colours (resource ("popovers.css"), Mode.LIGHT, accent));
        sb.append ("@media (prefers-color-scheme: dark) {\n");
        sb.append (with_colours (resource ("popovers.css"), Mode.DARK, accent));
        sb.append ("}\n");
        return sb.str;
    }

    /// GTK's own built-in theme each of ours starts from, so anything ours doesn't restyle still looks right.
    public const string GTK4_LIGHT = "resource:///org/gtk/libgtk/theme/Default/Default-light.css";
    public const string GTK4_DARK = "resource:///org/gtk/libgtk/theme/Default/Default-dark.css";
    public const string GTK3_LIGHT = "resource:///org/gtk/libgtk/theme/Adwaita/gtk-contained.css";
    public const string GTK3_DARK = "resource:///org/gtk/libgtk/theme/Adwaita/gtk-contained-dark.css";

    /// The "Crimson Banner" GTK theme for every other program: a theme folder (/usr/share/themes/CrimsonBanner, or a
    /// person's own copy in their accent) with GTK 4's and GTK 3's style sheets, light (gtk.css) and dark
    /// (gtk-dark.css, which GTK picks when dark is preferred).
    public static void write_theme_folder (string dir, string accent = DEFAULT_ACCENT) throws Error {
        DirUtils.create_with_parents (Path.build_filename (dir, "gtk-4.0"), 0755);
        DirUtils.create_with_parents (Path.build_filename (dir, "gtk-3.0"), 0755);
        var head = "/* Crimson Banner OS's GTK theme, made by crimson-gtk-theme (crimson-gtk/). Accent %s. */\n".printf (accent);
        FileUtils.set_contents (Path.build_filename (dir, "index.theme"),
            "[Desktop Entry]\nType=X-GNOME-Metatheme\nName=Crimson Banner\nComment=Crimson Banner OS: graphite, with one accent\nEncoding=UTF-8\n\n"
            + "[X-GNOME-Metatheme]\nGtkTheme=CrimsonBanner\nIconTheme=CrimsonBanner\n# accent: %s\n".printf (accent));
        // GTK before 4.20 rejects @media. It picks a separate sheet for each mode.
        var light = Gtk.get_minor_version () >= 20 ? gtk4_sheet (accent)
            : "@import url(\"%s\");\n".printf (GTK4_LIGHT) + css_for (Mode.LIGHT, accent, false)
              + with_colours (resource ("popovers.css"), Mode.LIGHT, accent);
        FileUtils.set_contents (Path.build_filename (dir, "gtk-4.0", "gtk.css"), head + light);
        FileUtils.set_contents (Path.build_filename (dir, "gtk-4.0", "gtk-dark.css"),
            head + "@import url(\"%s\");\n".printf (GTK4_DARK) + css_for (Mode.DARK, accent));
        FileUtils.set_contents (Path.build_filename (dir, "gtk-3.0", "gtk.css"),
            head + "@import url(\"%s\");\n".printf (GTK3_LIGHT) + css_for_gtk3 (Mode.LIGHT, accent));
        FileUtils.set_contents (Path.build_filename (dir, "gtk-3.0", "gtk-dark.css"),
            head + "@import url(\"%s\");\n".printf (GTK3_DARK) + css_for_gtk3 (Mode.DARK, accent));
    }

    private static string resource (string name) {
        try {
            var bytes = resources_lookup_data ("/org/redstaros/crimson-gtk/" + name, ResourceLookupFlags.NONE);
            var sb = new StringBuilder.sized (bytes.get_size () + 1);
            sb.append_len ((string) bytes.get_data (), (ssize_t) bytes.get_size ());
            return sb.str;
        } catch (Error e) {
            critical ("crimson-gtk: %s is missing: %s", name, e.message);
            return "";
        }
    }

    /// The person's theme and accent, on every window of this program.
    public static void apply () {
        Mode mode;
        string accent;
        from_settings (out mode, out accent);
        glass_from_settings (out glass_r, out glass_g, out glass_b, out glass_opacity);
        high_contrast = high_contrast_from_settings ();
        // high contrast is black with white edges and words, so what it leaves alone has to be the dark theme's
        apply_mode (high_contrast ? Mode.DARK : mode, accent);
        set_high_contrast (high_contrast);
        follows = true;
        watch_glass ();
        watch_touch ();
    }

    // ── the accent, as it's changed ──

    private static bool follows = false;
    private static uint accent_later = 0;

    /// Tells a program that open windows have a new accent, for what isn't drawn from the style sheet or accent_rgba ().
    public class Follower : Object { public signal void accent_changed (); }
    private static Follower? _follower;
    public static Follower follower { get { if (_follower == null) _follower = new Follower (); return _follower; } }

    /// For a program that's always dark, and so calls apply_mode () and not apply (): the accent as it's changed, too.
    public static void follow () {
        follows = true;
        watch_glass ();
    }

    /// The accent this program's windows have now.
    public static string accent { get { return accent_now; } }

    /// The same, to draw with.
    public static Gdk.RGBA accent_rgba () {
        var c = Gdk.RGBA ();
        if (!c.parse (accent_now)) c.parse (DEFAULT_ACCENT);
        return c;
    }

    /// Open windows take a new accent from the settings a moment after it's chosen. Light or dark stays as the window
    /// opened: programs make more than their style sheet from that.
    private static void follow_accent () {
        accent_later = 0;
        Mode mode;
        string accent;
        from_settings (out mode, out accent);
        if (accent == accent_now) return;
        apply_mode (mode_now, accent);
        follower.accent_changed ();
        var windows = Gtk.Window.get_toplevels ();
        for (uint i = 0; i < windows.get_n_items (); i++) draw_again ((Gtk.Widget) windows.get_item (i));
    }

    // what's drawn with Cairo isn't drawn again for a new style sheet by itself
    private static void draw_again (Gtk.Widget w) {
        if (w is Gtk.DrawingArea) w.queue_draw ();
        for (var c = w.get_first_child (); c != null; c = c.get_next_sibling ()) draw_again (c);
    }

    // ── the glass an app's window is made of ──

    private static int glass_r = 0x10;          // the smoked glass at 60%, until the settings say otherwise
    private static int glass_g = 0x10;
    private static int glass_b = 0x14;
    private static int glass_opacity = 60;
    private static Gtk.CssProvider? glass_provider;
    private static FileMonitor? glass_monitor;

    /// The pane's sheet (glass.css) in a tint and an opacity, and the menus' (glass-menus.css), which are panes of the
    /// same glass. What sits on a menu is made as what sits on a window's glass, so it takes the same rules. GTK makes
    /// many menus itself, where on_glass () can't mark them. Public for the tests.
    public static string glass_sheet (int r, int g, int b, int opacity) {
        var css = resource ("glass.css");
        return "@define-color glass_pane %s;\n".printf (window_glass_colour (r, g, b, opacity)) + css
            + css.replace ("window.glass-look .on-glass", "popover.background:not(.own-glass)") + resource ("glass-menus.css") + key_sheet ();
    }

    // the buttons that are keys (keys.css): any with only words or an icon, and those with a class that says so. One marked
    // .flat, a sidebar's place, a drop-down field, a card with more on it, a game's tile and a key with a face of its own
    // (navkeys.vala, which marks it .flat) aren't among them
    private const string[] KEYS = { "button.text-button%s", "button.image-button%s", "button.pill%s", "button.deck-key%s", "button.raised-key%s",
        "button.primary%s", "button.danger%s", "menubutton.pill > button%s", "button.glass-key%s", "menubutton.glass-key > button%s" };
    private const string CROSSES = ":not(.tab-close):not(.tab-select):not(.toast-close):not(.wcard-close):not(.cardclose)";
    private const string PLAIN = ":not(.flat):not(.nav):not(.tool):not(.tile):not(.mine-tile):not(.up):not(.down)" + CROSSES;
    // on glass, in a menu and in a tray
    private const string[] DARK_PLACES = { "window .on-glass ", "popover.background ", "window .deck-seg ", "window .key-tray ", "window stackswitcher " };
    // a choice that isn't chosen, one of a pad or a toolbar's row, a plain icon on the glass and a document that isn't in
    // front are quiet
    private const string[] CHOICES = { "window button.lit-pill%s", "window button.pill.flat", "window menubutton.pill.quiet > button%s", "window button.tool", "window menubutton.tool > button%s",
        "window dropdown > button%s", "window combobox > button%s", "window menubutton.deck-dropdown > button%s",
        "window spinbutton > button.up", "window spinbutton > button.down",
        "window calendar > header > button%s" };
    private const string[] DARK_CHOICES = { "window .on-glass button.lit-pill%s", "window .deck-seg > button%s", "window .deck-seg > button.text-button%s",
        "window stackswitcher.deck-tabs > button.text-button%s", "window .key-tray button.raised-key%s", "window .on-glass button.pill.flat", "popover.background menubutton.pill.quiet > button%s",
        "window .on-glass button.image-button.flat:not(.nav)%x", "window .on-glass button.tool", "window .on-glass menubutton.tool > button%s",
        "window .on-glass dropdown > button%s", "popover.background dropdown > button%s",
        "window .on-glass spinbutton > button.up", "window .on-glass spinbutton > button.down", "popover.background spinbutton > button.up", "popover.background spinbutton > button.down", "window .on-glass menubutton.deck-dropdown > button%s", "window .on-glass .deck-tab:not(.key-box)",
        "window notebook.on-glass > header > tabs > tab", "window notebook > header.on-glass > tabs > tab" };

    /// keys.css with KEY, QUIET and RECESS written out: the glass and chrome for every button of ours.
    private static string key_sheet () {
        const string RECESS = "0 -1px 0 3px @key_recess_shade, 0 1px 0 3px @key_recess_light, 0 0 0 3px @key_recess, ";
        var css = resource ("keys.css");
        for (int from = css.index_of ("/*"); from >= 0; from = css.index_of ("/*")) css = css.splice (from, css.index_of ("*/", from) + 2);
        var keys = new StringBuilder (), rest = new StringBuilder ();
        foreach (var dark in new bool[] { false, true }) {
            string[] every = {}, quiet = {};
            foreach (var place in dark ? DARK_PLACES : new string[] { "window " })
                foreach (var k in KEYS) every += place + k.replace ("%s", PLAIN);
            foreach (var k in every) { quiet += k + ".quiet"; quiet += k + ".mini"; }
            foreach (var k in dark ? DARK_CHOICES : CHOICES) { var one = k.replace ("%s", PLAIN).replace ("%x", CROSSES); quiet += one; every += one; }
            foreach (var rule in css.split ("}")) {
                int at = rule.index_of ("{");
                if (at < 0) continue;
                var who = rule.substring (0, at);
                if (!who.contains ("KEY") && !who.contains ("QUIET")) {
                    if (!dark) rest.append (rule.replace ("PLAIN", PLAIN) + "}");
                    continue;
                }
                string[] all = {};
                foreach (var one in who.strip ().split (", ")) {
                    var part = one.strip ();
                    if (part.has_prefix ("QUIET")) foreach (var k in quiet) all += k + part.substring (5);
                    else foreach (var k in every) all += k + part.substring (3);
                }
                keys.append (string.joinv (",\n", all) + rule.substring (at).replace ("RECESS", dark ? "" : RECESS) + "}\n");
            }
        }
        return keys.str + rest.str;
    }

    /// Puts the pane's sheet above the programs' own (they load theirs at APPLICATION + 1 to + 3), so what sits on the
    /// glass looks the same in all of them. High contrast has no glass: the sheet is left out.
    private static void load_glass () {
        var display = Gdk.Display.get_default ();
        if (display == null) return;
        if (glass_provider == null) {
            glass_provider = new Gtk.CssProvider ();
            Gtk.StyleContext.add_provider_for_display (display, glass_provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 10);
        }
        glass_provider.load_from_string (high_contrast ? "" : glass_sheet (glass_r, glass_g, glass_b, glass_opacity));
    }

    /// Open windows follow the tint and the opacity as they're changed in Settings, as the taskbar does.
    private static void watch_glass () {
        if (glass_monitor != null) return;
        var settings = File.new_for_path (Path.build_filename (Environment.get_user_config_dir (), "redstaros", "settings.json"));
        try {
            glass_monitor = settings.monitor_file (FileMonitorFlags.WATCH_MOVES);
        } catch (Error e) { return; }       // the glass then changes the next time the program starts
        glass_monitor.changed.connect ((file, other, event) => {
            // (the shell writes a new file and renames it over the old one: `file` is then the name that's gone)
            if (event == FileMonitorEvent.DELETED || !settings.query_exists ()) return;
            if (follows && accent_later == 0) accent_later = Timeout.add (150, () => { follow_accent (); return Source.REMOVE; });
            int r, g, b, opacity;
            glass_from_settings (out r, out g, out b, out opacity);
            if (r == glass_r && g == glass_g && b == glass_b && opacity == glass_opacity) return;
            glass_r = r; glass_g = g; glass_b = b; glass_opacity = opacity;
            load_glass ();
        });
    }

    /// Settings' "Use high contrast" (HighContrast in the shell's settings.json).
    public static bool high_contrast_from_settings () {
        var path = Path.build_filename (Environment.get_user_config_dir (), "redstaros", "settings.json");
        try {
            var p = new Json.Parser ();
            p.load_from_file (path);
            var root = p.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return false;
            var o = root.get_object ();
            if (!o.has_member ("HighContrast")) return false;
            var n = o.get_member ("HighContrast");
            if (n.get_value_type () == typeof (bool)) return n.get_boolean ();
            return n.get_value_type () == typeof (string) && n.get_string () == "true";
        } catch (Error e) { return false; }
    }

    // ── sizes for fingers ──

    /// Set before apply () by a program that has sizes of its own for tablet mode (the desktop).
    public static bool own_touch_sizes = false;
    private static bool touch_sizes = false;
    private static Mode mode_now = Mode.DARK;
    private static string accent_now = DEFAULT_ACCENT;
    private static FileMonitor? touch_monitor;

    /// The mark the desktop leaves while tablet mode makes controls larger. It's in the session's own folder, not in
    /// the settings: how things are now, gone with the session.
    public static string touch_mark () {
        return Path.build_filename (Environment.get_user_runtime_dir (), "crimson-tablet-mode");
    }

    /// The desktop's part: larger controls in every program from now on, or not.
    public static void set_touch_sizes (bool on) {
        if (!on) { FileUtils.unlink (touch_mark ()); return; }
        if (FileUtils.test (touch_mark (), FileTest.EXISTS)) return;
        try { FileUtils.set_contents (touch_mark (), ""); } catch (Error e) { warning ("tablet mode: %s", e.message); }
    }

    /// The programs' part: touch.css at the end of the theme's sheet while the mark is there.
    private static void watch_touch () {
        if (own_touch_sizes || touch_monitor != null) return;
        try { touch_monitor = File.new_for_path (touch_mark ()).monitor_file (FileMonitorFlags.NONE); }
        catch (Error e) { return; }         // the sizes then change the next time the program starts
        touch_monitor.changed.connect (() => {
            if (touch_asked () != touch_sizes) apply_mode (mode_now, accent_now);
        });
    }

    private static bool touch_asked () { return !own_touch_sizes && FileUtils.test (touch_mark (), FileTest.EXISTS); }

    private static bool high_contrast = false;
    private static bool watching_windows = false;

    /// High contrast on every window of this program, now and as they open: the .high-contrast class that base.css,
    /// deck.css and the programs' own sheets flatten their gloss and shadows under (DESIGN.md, Accessibility).
    public static void set_high_contrast (bool on) {
        high_contrast = on;
        load_glass ();
        var windows = Gtk.Window.get_toplevels ();
        for (uint i = 0; i < windows.get_n_items (); i++) mark ((Gtk.Widget) windows.get_item (i));
        if (watching_windows) return;
        watching_windows = true;
        windows.items_changed.connect ((list, at, removed, added) => {
            for (uint i = at; i < at + added; i++) mark ((Gtk.Widget) list.get_item (i));
        });
    }

    private static void mark (Gtk.Widget w) {
        if (high_contrast) w.add_css_class ("high-contrast");
        else w.remove_css_class ("high-contrast");
    }

    public static void apply_mode (Mode mode, string accent = DEFAULT_ACCENT) {
        var display = Gdk.Display.get_default ();
        if (display == null) return;
        if (provider != null) Gtk.StyleContext.remove_provider_for_display (display, provider);
        provider = new Gtk.CssProvider ();
        mode_now = mode;
        accent_now = accent;
        touch_sizes = touch_asked ();
        provider.load_from_string (css_for (mode, accent) + (touch_sizes ? resource ("touch.css") : ""));
        Gtk.StyleContext.add_provider_for_display (display, provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION);
        load_glass ();
        // GTK's own pieces in the same light: GTK 4.20's colour scheme where it's there, else the older switch
        var settings = Gtk.Settings.get_default ();
        if (settings == null) return;
        if (Environment.get_variable ("REDSTAR_REDUCE_MOTION") == "1")
            settings.gtk_enable_animations = false;
        if (settings.get_class ().find_property ("gtk-interface-color-scheme") != null)
            settings.set ("gtk-interface-color-scheme", mode == Mode.DARK ? 2 : 3);   // DARK, LIGHT
        else
            settings.gtk_application_prefer_dark_theme = mode == Mode.DARK;
    }
}

// ── glass over an app's own picture ──

/// A pane an app lays over a picture of its own (Weather's sky, Atlas's map), in the manner of the desktop's own glass: a gloss <gloss> pixels deep with a hard edge, a
/// leaning reflection, a dark edge outside and a lit one inside. Its colour is glass_colour's; its corners and padding
/// are the caller's.
public string glass_css (string selector, int gloss) {
    return """%s { border: 1px solid rgba(0, 0, 0, 0.55); color: #FFFFFF;
        background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.22), rgba(255, 255, 255, 0.08) %dpx, transparent %dpx),
            linear-gradient(123deg, transparent 20%%, rgba(255, 255, 255, 0.07) 38%%, transparent 38.3%%,
                transparent 66%%, rgba(255, 255, 255, 0.05) 80%%, transparent 94%%);
        box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.18), inset 0 1px rgba(255, 255, 255, 0.46), 0 3px 8px rgba(0, 0, 0, 0.30); }
    """.printf (selector, gloss, gloss + 1);
}

/// That pane's colour, from the taskbar's tint (as Theme.taskbar_tint draws it) and opacity in per cent: never
/// under half opaque, and a coloured tint, lighter than the smoked glass, deeper and less clear, so the white words on
/// it keep 4.5:1 over the lightest sky. A pane that holds more words asks for a more solid one (DESIGN.md, "Glass").
public string glass_colour (int r, int g, int b, int opacity) {
    int solid = int.max (opacity, 50);
    if (Theme.luminance (r / 255.0, g / 255.0, b / 255.0) > 0.05) {
        r = r * 5 / 8; g = g * 5 / 8; b = b * 5 / 8;
        solid = int.max (solid, 76);
    }
    var alpha = solid >= 100 ? "1" : "0.%02d".printf (solid);     // (%f would follow the locale: "0,60")
    return "rgba(%d, %d, %d, %s)".printf (r, g, b, alpha);
}

/// The pane an app's window is made of: as Start's (halfway from the taskbar's opacity to solid) and never under 76%. A
/// coloured tint is deepened further than the taskbar's and never under 88%, because a window holds more small words:
/// white and the muted white on it (glass.css) keep 4.5:1 over a white window, under the pane's own sheen.
public string window_glass_colour (int r, int g, int b, int opacity) {
    int solid = int.max ((opacity + 100) / 2, 76);
    if (Theme.luminance (r / 255.0, g / 255.0, b / 255.0) > 0.03) {
        Theme.deepen (r / 255.0, g / 255.0, b / 255.0, 0.03, out r, out g, out b);
        solid = int.max (solid, 88);
    }
    var alpha = solid >= 100 ? "1" : "0.%02d".printf (solid);     // (%f would follow the locale: "0,60")
    return "rgba(%d, %d, %d, %s)".printf (r, g, b, alpha);
}

// ── an app's window: a pane of glass with the work set into it ──

/// Makes a window one pane of the desktop's glass, with the deck's parts in it. Put what steers the app on the glass
/// (on_glass) and the work on a sheet (deck_sheet): nothing else in the window has a ground of its own.
public void glass_window (Gtk.Window w) {
    w.add_css_class ("deck-look");
    w.add_css_class ("glass-look");
}

/// Marks a sidebar, a bar or a foot as sitting straight on its window's glass: white words, keys of raised glass.
public void on_glass (Gtk.Widget w) {
    w.add_css_class ("on-glass");
}

/// The solid sheet of deck the app's work is on, set into the glass. `place` says what it's next to, so the gap isn't
/// doubled: "under-bar", "over-foot" and "beside" (places on its left), with spaces between.
public Gtk.Box deck_sheet (Gtk.Widget child, string place = "") {
    var s = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    s.add_css_class ("deck-sheet");
    sheet_place (s, place);
    s.overflow = Gtk.Overflow.HIDDEN;       // the sheet's round corners cut what fills it
    s.hexpand = true;
    s.vexpand = true;
    child.hexpand = true;
    child.vexpand = true;
    s.append (child);
    return s;
}

/// Tells a sheet what it's next to now, where a narrow window moves its places or shows a bar. "bare" is the work alone,
/// edge to edge (full screen).
public void sheet_place (Gtk.Widget sheet, string place) {
    foreach (var p in new string[] { "under-bar", "over-foot", "beside", "bare" })
        if (p in place.split (" ")) sheet.add_css_class (p); else sheet.remove_css_class (p);
}

/// A whole window laid out so, from the box it was going to show: `head` and `foot`, two of the box's own children, stay
/// on the glass, and everything else moves onto the sheet, with the margins the box had. Returns the same box, so what
/// listens on it still hears the bars.
public Gtk.Box glass_page (Gtk.Window w, Gtk.Box page, Gtk.Widget? head, Gtk.Widget? foot = null) {
    glass_window (w);
    // held here while they're out of the box: its reference may be the only one
    Gtk.Widget? top = head, bottom = foot;
    var work = new Gtk.Box (Gtk.Orientation.VERTICAL, page.spacing);
    work.margin_start = page.margin_start; work.margin_end = page.margin_end;
    work.margin_top = page.margin_top; work.margin_bottom = page.margin_bottom;
    page.margin_start = 0; page.margin_end = 0; page.margin_top = 0; page.margin_bottom = 0;
    page.spacing = 0;
    var c = page.get_first_child ();
    while (c != null) {
        var next = c.get_next_sibling ();
        page.remove (c);
        if (c != top && c != bottom) work.append (c);
        c = next;
    }
    // glass.css draws the keys inside a bar, so a lone button is put in one
    if (bottom is Gtk.Button) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        bottom.margin_top = 0; bottom.margin_bottom = 0; bottom.margin_start = 0; bottom.margin_end = 0;
        bottom.hexpand = true;
        row.append (bottom);
        bottom = row;
    }
    foreach (var bar in new Gtk.Widget?[] { top, bottom }) {
        if (bar == null) continue;
        bar.margin_start = 18; bar.margin_end = 16;
        on_glass (bar);
    }
    if (top != null) { top.margin_top = 12; top.margin_bottom = 12; page.append (top); }
    page.append (deck_sheet (work, (top != null ? "under-bar" : "") + (bottom != null ? " over-foot" : "")));
    if (bottom != null) { bottom.margin_top = 12; bottom.margin_bottom = 14; page.append (bottom); }
    return page;
}

// ── the common parts, as the shell's Deck builds them ──

/// A section's label: small spaced capitals (written in capitals here, as the shell does).
public Gtk.Label kicker (string text, bool accent = false) {
    var l = new Gtk.Label (text.up ());
    l.add_css_class ("kicker");
    if (accent) l.add_css_class ("accent");
    l.xalign = 0;
    l.wrap = true;
    return l;
}

/// Secondary text: muted, wrapped, left-aligned.
public Gtk.Label muted (string text) {
    var l = new Gtk.Label (text);
    l.add_css_class ("muted");
    l.xalign = 0;
    l.wrap = true;
    l.max_width_chars = 80;
    return l;
}

/// A page's title.
public Gtk.Label display (string text) {
    var l = new Gtk.Label (text);
    l.add_css_class ("display");
    l.xalign = 0;
    l.wrap = true;
    return l;
}

/// A panel lifted off the backdrop, holding what's appended to it.
public Gtk.Box panel (Gtk.Orientation orientation = Gtk.Orientation.VERTICAL, int spacing = 10) {
    var b = new Gtk.Box (orientation, spacing);
    b.add_css_class ("panel");
    return b;
}

/// What makes a program's pills, its questions' among them, when they aren't the deck's: navkeys.vala's glass_pills () sets it.
[CCode (has_target = false)]
public delegate Gtk.Button PillMaker (string text, bool accent);
public PillMaker? pill_maker = null;

/// What makes a button that has words or an icon already one of those (glass_pills () sets it too). Without it, it stays as it is.
[CCode (has_target = false)]
public delegate void KeyDresser (Gtk.Button b);
public KeyDresser? key_dresser = null;
public void dress_key (Gtk.Button b) { if (key_dresser != null) key_dresser (b); }

/// A pill button; accent: the one filled with the accent. Keep the caller’s sentence case.
public Gtk.Button pill (string text, bool accent = false) {
    if (pill_maker != null) return pill_maker (text, accent);
    var b = new Gtk.Button.with_label (text);
    b.add_css_class ("pill");
    if (accent) b.add_css_class ("accent");
    return b;
}

/// One of a set to choose from, lit while it's the one chosen (class "on").
public Gtk.Button pill_choice (string text, bool on) {
    var b = pill (text);
    b.add_css_class ("quiet");
    if (on) b.add_css_class ("on");
    return b;
}

/// A question in Crimson Banner's own style: a heading, the details, and the buttons on the right, the one that acts
/// filled with the accent. (GTK's own alert dialog comes out narrow and tall, and untitled in redstar-comp's frame.)
/// The answer is the chosen button's index; closing the window or Escape answers `cancel`. With `careful` (deleting,
/// ending, emptying), Enter doesn't act: the focus starts on Cancel.
/// The question showing now (for the samples CI draws).
public Gtk.Window? last_ask = null;

public async int ask (Gtk.Window? parent, string heading, string? detail, string[] buttons, int cancel = 0, int act = -1, bool careful = false) {
    int answer = cancel;
    int acting = act < 0 ? buttons.length - 1 : act;
    SourceFunc done = ask.callback;
    var w = new Gtk.Window ();
    w.transient_for = parent;
    w.modal = parent != null;
    w.resizable = false;
    w.title = parent != null && parent.title != null && parent.title != "" ? parent.title : heading;
    w.default_width = 460;
    w.add_css_class ("crimson-ask");
    var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    box.margin_start = 24; box.margin_end = 24; box.margin_top = 22; box.margin_bottom = 20;
    var h = new Gtk.Label (heading);
    h.add_css_class ("ask-heading");
    h.xalign = 0;
    h.wrap = true;
    h.wrap_mode = Pango.WrapMode.WORD_CHAR;
    h.max_width_chars = 44;
    h.width_chars = 30;
    box.append (h);
    if (detail != null && detail != "") {
        var d = muted (detail);
        d.xalign = 0;
        d.wrap = true;
        d.wrap_mode = Pango.WrapMode.WORD_CHAR;
        d.max_width_chars = 56;
        box.append (d);
    }
    var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    row.halign = Gtk.Align.END;
    Gtk.Button? first = null;
    for (int i = 0; i < buttons.length; i++) {
        var b = pill (buttons[i], i == acting);
        int index = i;
        b.clicked.connect (() => { answer = index; w.close (); });
        row.append (b);
        if (careful ? i == cancel : i == acting) first = b;
    }
    box.append (row);
    var keys = new Gtk.EventControllerKey ();
    keys.key_pressed.connect ((k, c, m) => {
        if (k == Gdk.Key.Escape) { answer = cancel; w.close (); return true; }
        return false;
    });
    box.add_controller (keys);          // (the window's own add_controller takes only shortcut controllers here)
    w.close_request.connect (() => { Idle.add (() => { done (); return GLib.Source.REMOVE; }); return false; });
    w.child = glass_page (w, box, null, row);
    last_ask = w;
    w.present ();
    if (first != null) first.grab_focus ();
    yield;
    if (last_ask == w) last_ask = null;
    return answer;
}

/// Something to know (an error, mostly), with OK.
public async void tell (Gtk.Window? parent, string heading, string? detail) {
    yield ask (parent, heading, detail, { "OK" }, 0, 0);
}

/// A state word in a small pill.
public Gtk.Label badge (string text, bool accent = false) {
    var l = new Gtk.Label (text.up ());
    l.add_css_class ("badge");
    if (accent) l.add_css_class ("accent");
    l.halign = Gtk.Align.START;
    l.valign = Gtk.Align.CENTER;
    return l;
}

/// Figures that matter, in the display's lit digits: labels[i] above values[i].
public Gtk.Box lcd (string[] labels, string[] values) {
    var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 28);
    row.add_css_class ("lcd");
    row.halign = Gtk.Align.START;
    for (int i = 0; i < labels.length && i < values.length; i++) {
        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
        var l = new Gtk.Label (labels[i].up ());
        l.add_css_class ("lcd-label");
        l.xalign = 0;
        var v = new Gtk.Label (values[i]);
        v.add_css_class ("lcd-digits");
        v.xalign = 0;
        col.append (l);
        col.append (v);
        row.append (col);
    }
    return row;
}

/// A sidebar's place; add the class "on" to the chosen one.
public Gtk.Button nav (string text) {
    var b = new Gtk.Button ();
    b.add_css_class ("nav");
    var l = new Gtk.Label (text);
    l.xalign = 0;
    b.child = l;
    return b;
}

/// The top of a small app: its picture at 30, its name, a line under it; the app's own actions go in `actions`.
public Gtk.Box app_header (Gdk.Paintable? picture, string name, string? subtitle, out Gtk.Box actions) {
    var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
    row.add_css_class ("app-header");
    if (picture != null) {
        var img = new Gtk.Image.from_paintable (picture);
        img.pixel_size = 30;
        img.valign = Gtk.Align.CENTER;
        row.append (img);
    }
    var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    words.valign = Gtk.Align.CENTER;
    words.hexpand = true;
    var n = new Gtk.Label (name);
    n.add_css_class ("app-name");
    n.xalign = 0;
    words.append (n);
    if (subtitle != null) {
        var s = new Gtk.Label (subtitle);
        s.add_css_class ("caption");
        s.xalign = 0;
        words.append (s);
    }
    row.append (words);
    actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    actions.valign = Gtk.Align.CENTER;
    row.append (actions);
    return row;
}

/// An empty list or preview: what goes here, and how to put it there.
public Gtk.Box empty_state (string icon_name, string title, string body) {
    var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    b.add_css_class ("empty-state");
    b.halign = Gtk.Align.CENTER;
    b.valign = Gtk.Align.CENTER;
    var img = new Gtk.Image.from_icon_name (icon_name);
    img.pixel_size = 26;
    b.append (img);
    var t = new Gtk.Label (title);
    t.add_css_class ("title");
    b.append (t);
    var c = new Gtk.Label (body);
    c.add_css_class ("caption");
    c.wrap = true;
    c.justify = Gtk.Justification.CENTER;
    c.max_width_chars = 44;
    b.append (c);
    return b;
}

/// The window as it's drawn, to a PNG (CI has no one to look at the screen).
public bool save_screenshot (Gtk.Window win, string file) {
    return save_drawing (win, file);
}

/// Any surface as it's drawn (a window, or a popover, which is a surface of its own), to a PNG.
public bool save_drawing (Gtk.Widget win, string file) {
    int w = win.get_width (), h = win.get_height ();
    var paintable = new Gtk.WidgetPaintable (win);
    var snap = new Gtk.Snapshot ();
    paintable.snapshot (snap, w, h);
    var node = snap.to_node ();
    if (node == null) { printerr ("crimson-gtk: nothing was drawn\n"); return false; }
    var texture = win.get_native ().get_renderer ().render_texture (node, null);
    if (!texture.save_to_png (file)) { printerr ("crimson-gtk: couldn't write %s\n", file); return false; }
    print ("drew %dx%d to %s\n", w, h, file);
    return true;
}

}

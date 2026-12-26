// SPDX-License-Identifier: GPL-3.0-or-later
// Theme packs: the accent, the glass and light or dark in one small file a person can share (THEME-PACKS.md).
// Applying one sets the desktop's own settings (Accent, TaskbarTint, TaskbarOpacity, WindowChrome, Theme), and what
// already follows those follows the pack: the GTK theme (crimson-gtk-theme), GNOME's and Qt's accent, Firefox's
// accent keys (AccentColor) and, through recolour_svg, the icon theme.
//
// GLib only, so the desktop's session code and its tests use it without GTK. A pack is read as untrusted text: only
// colours, a few words and numbers, each checked, and written back out in our own form when it is installed.
namespace Crimson {

public errordomain ThemePackError { INVALID, NEWER }

public class ThemePack : Object {
    public const string GROUP = "Crimson Banner Theme";
    public const int FORMAT = 1;
    public const string EXTENSION = ".cbtheme";
    /// What a pack's name ended in before: those still open.
    public const string OLD_EXTENSION = ".crimson-theme";
    /// The largest pack read: a real one is a few hundred bytes.
    public const int MAX_BYTES = 16384;
    public const int MAX_NAME = 60;
    public const int MAX_COMMENT = 200;
    /// The faintest glass (Session.ShellSettings.TASKBAR_OPACITY_MIN): below it the taskbar's labels wash out.
    public const int GLASS_OPACITY_MIN = 30;
    public const string CRIMSON = "#C8102E";
    /// The dark theme's backdrop (dark.css, backdrop_top): a custom accent has to show against it.
    public const string DARK_BACKDROP = "#1C1C1F";

    private const string[] KEYS = { "Format", "Name", "Comment", "Author", "Accent", "Mode", "GlassTint", "GlassOpacity",
                                    "TitleBars" };

    public string name = "";
    public string comment = "";
    public string author = "";
    /// #RRGGBB, in capitals.
    public string accent = CRIMSON;
    /// "" (leave light or dark as the person has it), "Light", "Dark" or "System".
    public string mode = "";
    /// The glass's tint (TaskbarTint): "" the smoked glass, "accent", or #RRGGBB in capitals.
    public string glass_tint = "";
    public int glass_opacity = 60;
    /// "" (leave the title bars as they are), "metal" or "glass" (WindowChrome).
    public string title_bars = "";
    /// Where it was read from, and whether that is the system's folder (not the person's own).
    public string? path = null;
    public bool system = false;

    /// Reads a pack: every key known and every value checked. Name and Comment may have translations (Name[fr]).
    public static ThemePack parse (string text) throws ThemePackError {
        if (text.length > MAX_BYTES) throw new ThemePackError.INVALID ("The file is too large to be a theme pack.");
        if (!text.validate ()) throw new ThemePackError.INVALID ("The file isn't text.");
        var kf = new KeyFile ();
        try { kf.load_from_data (text, text.length, KeyFileFlags.NONE); }
        catch (KeyFileError e) { throw new ThemePackError.INVALID ("The file isn't a theme pack: %s", e.message); }
        if (!kf.has_group (GROUP)) throw new ThemePackError.INVALID ("The file has no [%s] section.", GROUP);
        foreach (var g in kf.get_groups ())
            if (g != GROUP) throw new ThemePackError.INVALID ("Unknown section [%s].", g);
        try {
            foreach (var k in kf.get_keys (GROUP)) {
                var bare = k.index_of ("[") > 0 && k.has_suffix ("]") ? k[0:k.index_of ("[")] : k;
                if (!(bare in KEYS) || (bare != k && bare != "Name" && bare != "Comment"))
                    throw new ThemePackError.INVALID ("Unknown setting %s.", k);
            }
            if (!kf.has_key (GROUP, "Format")) throw new ThemePackError.INVALID ("The file doesn't say its Format.");
            var format = kf.get_value (GROUP, "Format").strip ();
            int64 f;
            if (!int64.try_parse (format, out f) || f < 1) throw new ThemePackError.INVALID ("Format %s isn't a number.", format);
            if (f > FORMAT) throw new ThemePackError.NEWER ("This theme pack is for a newer version of Crimson Banner OS.");

            var p = new ThemePack ();
            p.name = kf.has_key (GROUP, "Name") ? kf.get_locale_string (GROUP, "Name", null).strip () : "";
            check_words (p.name, "Name", MAX_NAME);
            if (p.name == "") throw new ThemePackError.INVALID ("The theme pack has no Name.");
            if (kf.has_key (GROUP, "Comment")) p.comment = kf.get_locale_string (GROUP, "Comment", null).strip ();
            check_words (p.comment, "Comment", MAX_COMMENT);
            if (kf.has_key (GROUP, "Author")) p.author = kf.get_string (GROUP, "Author").strip ();
            check_words (p.author, "Author", MAX_NAME);

            if (!kf.has_key (GROUP, "Accent")) throw new ThemePackError.INVALID ("The theme pack has no Accent.");
            p.accent = kf.get_string (GROUP, "Accent").strip ().up ();
            string? why;
            if (!accent_usable (p.accent, out why)) throw new ThemePackError.INVALID ("Accent %s: %s", p.accent, why);

            if (kf.has_key (GROUP, "Mode")) {
                p.mode = kf.get_string (GROUP, "Mode").strip ();
                if (!(p.mode in new string[] { "", "Light", "Dark", "System" }))
                    throw new ThemePackError.INVALID ("Mode is Light, Dark or System, not %s.", p.mode);
            }
            if (kf.has_key (GROUP, "GlassTint")) {
                var t = kf.get_string (GROUP, "GlassTint").strip ();
                if (!is_tint (t)) throw new ThemePackError.INVALID ("GlassTint is empty, accent or a colour as #RRGGBB, not %s.", t);
                p.glass_tint = t.has_prefix ("#") ? t.up () : t;
            }
            if (kf.has_key (GROUP, "GlassOpacity")) {
                var o = kf.get_string (GROUP, "GlassOpacity").strip ();
                int64 n;
                if (!int64.try_parse (o, out n) || n < GLASS_OPACITY_MIN || n > 100)
                    throw new ThemePackError.INVALID ("GlassOpacity is a whole number from %d to 100, not %s.", GLASS_OPACITY_MIN, o);
                p.glass_opacity = (int) n;
            }
            if (kf.has_key (GROUP, "TitleBars")) {
                p.title_bars = kf.get_string (GROUP, "TitleBars").strip ();
                if (!(p.title_bars in new string[] { "", "metal", "glass" }))
                    throw new ThemePackError.INVALID ("TitleBars is metal or glass, not %s.", p.title_bars);
            }
            return p;
        } catch (KeyFileError e) {
            throw new ThemePackError.INVALID ("The theme pack can't be read: %s", e.message);
        }
    }

    private static void check_words (string text, string what, int most) throws ThemePackError {
        if (text.char_count () > most) throw new ThemePackError.INVALID ("%s is longer than %d characters.", what, most);
        unichar c;
        for (int i = 0; text.get_next_char (ref i, out c);)
            if (c.iscntrl ()) throw new ThemePackError.INVALID ("%s has a control character in it.", what);
    }

    /// Reads a pack from a file (at most MAX_BYTES).
    public static ThemePack load (string file) throws Error {
        var f = File.new_for_path (file);
        var info = f.query_info (FileAttribute.STANDARD_SIZE + "," + FileAttribute.STANDARD_TYPE, FileQueryInfoFlags.NONE);
        if (info.get_file_type () != FileType.REGULAR) throw new ThemePackError.INVALID ("%s isn't a file.", file);
        if (info.get_size () > MAX_BYTES) throw new ThemePackError.INVALID ("The file is too large to be a theme pack.");
        string text;
        FileUtils.get_contents (file, out text);
        var p = parse (text);
        p.path = file;
        return p;
    }

    /// The pack in our own form: the same text for the same pack, whatever it was read from.
    public string to_text () {
        var kf = new KeyFile ();
        kf.set_integer (GROUP, "Format", FORMAT);
        kf.set_string (GROUP, "Name", name);
        if (comment != "") kf.set_string (GROUP, "Comment", comment);
        if (author != "") kf.set_string (GROUP, "Author", author);
        kf.set_string (GROUP, "Accent", accent);
        if (mode != "") kf.set_string (GROUP, "Mode", mode);
        kf.set_string (GROUP, "GlassTint", glass_tint);
        kf.set_integer (GROUP, "GlassOpacity", glass_opacity);
        if (title_bars != "") kf.set_string (GROUP, "TitleBars", title_bars);
        return "# A Crimson Banner OS theme pack. Open it in Settings, Appearance, Theme packs.\n" + kf.to_data ();
    }

    /// What applying it sets, in order ("Key\tvalue"): the accent first, as a glass tinted "accent" follows it.
    public string[] settings () {
        string[] s = { "Accent\t" + accent };
        if (mode != "") s += "Theme\t" + mode;
        s += "TaskbarTint\t" + glass_tint;
        s += "TaskbarOpacity\t" + glass_opacity.to_string ();
        if (title_bars != "") s += "WindowChrome\t" + title_bars;
        return s;
    }

    /// Whether the desktop's settings (as GetSettings gives them) are this pack's.
    public bool matches (HashTable<string, string> values) {
        foreach (var line in settings ()) {
            var kv = line.split ("\t", 2);
            var now = values.lookup (kv[0]) ?? "";
            if (now.ascii_casecmp (kv[1]) != 0) return false;
        }
        return true;
    }

    /// The desktop's look as it is now, as a pack called <name> (to share it). Light or dark goes in only when asked.
    public static ThemePack from_settings (string name, HashTable<string, string> values, bool with_mode = false) throws ThemePackError {
        var kf = new KeyFile ();
        kf.set_integer (GROUP, "Format", FORMAT);
        kf.set_string (GROUP, "Name", name);
        kf.set_string (GROUP, "Accent", values.lookup ("Accent") ?? CRIMSON);
        if (with_mode && values.lookup ("Theme") != null) kf.set_string (GROUP, "Mode", values.lookup ("Theme"));
        kf.set_string (GROUP, "GlassTint", values.lookup ("TaskbarTint") ?? "");
        kf.set_string (GROUP, "GlassOpacity", values.lookup ("TaskbarOpacity") ?? "60");
        var chrome = values.lookup ("WindowChrome");
        if (chrome != null && chrome != "") kf.set_string (GROUP, "TitleBars", chrome);
        return parse (kf.to_data ());
    }

    /// A file name for it: its name in lower case, letters and digits, words joined by "-".
    public string file_name () {
        var sb = new StringBuilder ();
        bool dash = false;
        var lower = name.down ();       // kept: .data of a temporary points into freed memory
        foreach (var c in lower.data) {
            if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')) {
                if (dash && sb.len > 0) sb.append_c ('-');
                sb.append_c ((char) c);
                dash = false;
            } else dash = true;
            if (sb.len >= 48) break;
        }
        return (sb.len > 0 ? sb.str : "theme") + EXTENSION;
    }

    public static bool is_name (string file) { return file.has_suffix (EXTENSION) || file.has_suffix (OLD_EXTENSION); }

    /// A pack's file name without its extension, the present one or the one before.
    public static string stem (string file) {
        if (file.has_suffix (EXTENSION)) return file[0:file.length - EXTENSION.length];
        return file.has_suffix (OLD_EXTENSION) ? file[0:file.length - OLD_EXTENSION.length] : file;
    }

    // ── where packs are ──

    /// The person's own packs: ~/.local/share/crimson-banner/themes.
    public static string user_dir () {
        return Path.build_filename (Environment.get_user_data_dir (), "crimson-banner", "themes");
    }

    /// The folders packs are read from, the person's first (theirs win over the system's of the same file name).
    public static string[] dirs () {
        string[] d = { user_dir () };
        foreach (var s in Environment.get_system_data_dirs ()) d += Path.build_filename (s, "crimson-banner", "themes");
        return d;
    }

    /// Every pack that reads, by name; one that doesn't is skipped with a warning.
    public static ThemePack[] installed (string[]? from = null) {
        var seen = new GenericSet<string> (str_hash, str_equal);
        var list = new GenericArray<ThemePack> ();
        var folders = from ?? dirs ();
        for (int i = 0; i < folders.length; i++) {
            Dir dir;
            try { dir = Dir.open (folders[i]); } catch (FileError e) { continue; }
            string? n;
            var names = new GenericArray<string> ();
            while ((n = dir.read_name ()) != null) if (is_name (n)) names.add (n);
            names.sort (strcmp);            // (.cbtheme comes before .crimson-theme, so it wins)
            foreach (var file in names.data) {
                if (seen.contains (stem (file))) continue;
                seen.add (stem (file));
                try {
                    var p = load (Path.build_filename (folders[i], file));
                    p.system = from == null && i > 0;
                    list.add (p);
                } catch (Error e) { warning ("theme pack %s: %s", file, e.message); }
            }
        }
        list.sort ((a, b) => strcmp (a.name.collate_key (), b.name.collate_key ()));
        ThemePack[] all = {};
        foreach (var p in list.data) all += p;
        return all;
    }

    /// Puts a pack in the person's folder, in our own form, under its file name (replacing an older one of that
    /// name), and returns where. The original file is left as it was.
    public static string install (string file, string? into = null) throws Error {
        var p = load (file);
        var dir = into ?? user_dir ();
        DirUtils.create_with_parents (dir, 0755);
        var dest = Path.build_filename (dir, p.file_name ());
        FileUtils.set_contents (dest, p.to_text ());
        return dest;
    }

    // ── colours ──

    public static bool is_hex (string s) {
        if (s.length != 7 || s[0] != '#') return false;
        for (int i = 1; i < 7; i++) if (!s[i].isxdigit ()) return false;
        return true;
    }

    /// TaskbarTint's values: "", "accent" or #RRGGBB.
    public static bool is_tint (string s) { return s == "" || s == "accent" || is_hex (s); }

    private static void rgb (string hex, out double r, out double g, out double b) {
        r = g = b = 0;
        if (!is_hex (hex)) return;
        int64 v;
        if (!int64.try_parse (hex.substring (1), out v, null, 16)) return;
        r = ((v >> 16) & 0xff) / 255.0;
        g = ((v >> 8) & 0xff) / 255.0;
        b = (v & 0xff) / 255.0;
    }

    private static string to_hex (double r, double g, double b) {
        return "#%02X%02X%02X".printf ((int) (r.clamp (0, 1) * 255 + 0.5), (int) (g.clamp (0, 1) * 255 + 0.5),
                                       (int) (b.clamp (0, 1) * 255 + 0.5));
    }

    /// WCAG's relative luminance, with sRGB's curve by the cubic Crimson.Theme uses (within 0.5%, no libm).
    public static double luminance (string hex) {
        double r, g, b;
        rgb (hex, out r, out g, out b);
        return 0.2126 * linear (r) + 0.7152 * linear (g) + 0.0722 * linear (b);
    }

    private static double linear (double v) { return v * (0.012522878 + v * (0.682171111 + v * 0.305306011)); }

    /// WCAG's contrast ratio between two colours.
    public static double contrast (string a, string b) {
        double la = luminance (a), lb = luminance (b);
        return la > lb ? (la + 0.05) / (lb + 0.05) : (lb + 0.05) / (la + 0.05);
    }

    /// Whether a colour can be the accent (DESIGN.md): the white text on an accent button keeps 4.5:1, as every
    /// accent Settings lists does, and the accent stands out from the dark backdrop at 2:1 at least, so a ring or a
    /// lamp in it still shows.
    public static bool accent_usable (string hex, out string? why) {
        why = null;
        if (!is_hex (hex)) { why = "write it as #RRGGBB"; return false; }
        if (contrast (hex, "#FFFFFF") < 4.5) { why = "too light for white text on it"; return false; }
        if (contrast (hex, DARK_BACKDROP) < 2.0) { why = "too dark to show on the dark theme"; return false; }
        return true;
    }

    // HSV, 0–1 each (hue as a fraction of the turn)
    private static void hsv (double r, double g, double b, out double h, out double s, out double v) {
        double max = double.max (r, double.max (g, b)), min = double.min (r, double.min (g, b)), d = max - min;
        v = max;
        s = max == 0 ? 0 : d / max;
        if (d == 0) h = 0;
        else if (max == r) { h = (g - b) / d / 6; if (h < 0) h += 1; }
        else if (max == g) h = ((b - r) / d + 2) / 6;
        else h = ((r - g) / d + 4) / 6;
    }

    private static void from_hsv (double h, double s, double v, out double r, out double g, out double b) {
        double x = h * 6;
        int i = (int) x;
        double f = x - i, p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f));
        switch (i % 6) {
            case 0: r = v; g = t; b = p; break;
            case 1: r = q; g = v; b = p; break;
            case 2: r = p; g = v; b = t; break;
            case 3: r = p; g = q; b = v; break;
            case 4: r = t; g = p; b = v; break;
            default: r = v; g = p; b = q; break;
        }
    }

    /// A colour of the icons' crimson family (crimson itself, its shades and its highlights) in the accent's: the
    /// accent's hue, and the colour's saturation and brightness in the same proportion to crimson's as before, so
    /// crimson becomes the accent exactly and a dark crimson edge a dark edge of the accent. Any other colour is null.
    public static string? accent_shade (string hex, string accent) {
        double r, g, b, h, s, v, ch, cs, cv;
        rgb (hex, out r, out g, out b);
        hsv (r, g, b, out h, out s, out v);
        rgb (CRIMSON, out r, out g, out b);
        hsv (r, g, b, out ch, out cs, out cv);
        double dh = h > ch ? h - ch : ch - h;
        if (double.min (dh, 1 - dh) > 14.0 / 360 || s < 0.4 || v < 0.12) return null;
        double ah, as, av;
        rgb (accent, out r, out g, out b);
        hsv (r, g, b, out ah, out as, out av);
        from_hsv (ah, (as * s / cs).clamp (0, 1), (av * v / cv).clamp (0, 1), out r, out g, out b);
        return to_hex (r, g, b);
    }

    /// An SVG with its crimson family of colours (#RRGGBB, as branding/icon-theme.py writes them) in the accent's.
    public static string recolour_svg (string svg, string accent) {
        if (!is_hex (accent) || accent.up () == CRIMSON) return svg;
        try {
            var re = new Regex ("#[0-9A-Fa-f]{6}(?![0-9A-Fa-f])");
            return re.replace_eval (svg, -1, 0, 0, (m, res) => {
                var shade = accent_shade (m.fetch (0), accent);
                res.append (shade ?? m.fetch (0));
                return false;
            });
        } catch (RegexError e) {
            critical ("theme pack: %s", e.message);
            return svg;
        }
    }
}

}

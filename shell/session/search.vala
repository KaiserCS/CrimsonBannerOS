// SPDX-License-Identifier: GPL-3.0-or-later
// Start's search (the C# shell's SearchIndex.cs): programs first, Crimson Banner's own before any other, best match first; a sum worked out ("12*7");
// files and folders in the home folder by name, from a list built in the background. Each hit says what it is and
// what to open; the desktop does the opening.
namespace Session {

public class Hit : Object {
    /// "app", "calc", "setting", "file", "folder", "web", "software".
    public string kind { get; construct; }
    public string title { get; construct; }
    public string subtitle { get; construct; }
    /// The app's id, the file's path, the sum's answer, the Settings page, or what to look up on the web or in Software.
    public string target { get; construct; }
    public int score { get; set; }

    public Hit (string kind, string title, string subtitle, string target) {
        Object (kind: kind, title: title, subtitle: subtitle, target: target);
    }
}

namespace Search {

    /// How well a program matches what was typed (0: not at all). The name counts most: all of it, its start, a word's
    /// start, anywhere in it; then what it's called generally, its keywords, its program, what it says it does.
    public int score (App app, string query) {
        var q = query.strip ().casefold ();
        if (q == "") return 0;
        var name = app.name.casefold ();
        if (name == q) return 100;
        if (name.has_prefix (q)) return 80;
        foreach (var w in name.split_set (" -_.")) if (w != "" && w.has_prefix (q)) return 60;
        if (name.contains (q)) return 40;
        if (app.generic_name.casefold ().contains (q)) return 30;
        foreach (var k in app.keywords.casefold ().split (";")) if (k != "" && k.has_prefix (q)) return 25;
        var t = Apps.tokenize (app.exec);
        if (t.length > 0 && Path.get_basename (t[0]).casefold ().has_prefix (q)) return 20;
        if (q.length >= 3 && app.comment.casefold ().contains (q)) return 10;
        return 0;
    }

    /// Search's order: Crimson Banner's own apps before any other program, however well that one matches; then the
    /// better match; then by name.
    public int order (App a, int a_score, App b, int b_score) {
        bool oa = Apps.is_ours (a), ob = Apps.is_ours (b);
        if (oa != ob) return oa ? -1 : 1;
        if (a_score != b_score) return b_score - a_score;
        return strcmp (a.name.casefold (), b.name.casefold ());
    }

    private class Match {
        public App app;
        public int score;
        public Match (App app, int score) { this.app = app; this.score = score; }
    }

    /// The programs that match, ours first, then best first (then by name), at most <max>.
    public Hit[] apps (App[] all, string query, int max = 8) {
        var found = new GenericArray<Match> ();
        foreach (var a in all) {
            int s = score (a, query);
            if (s > 0) found.add (new Match (a, s));
        }
        found.sort_with_data ((x, y) => order (x.app, x.score, y.app, y.score));
        Hit[] r = {};
        for (int i = 0; i < found.length && i < max; i++) {
            var a = found[i].app;
            var h = new Hit ("app", a.name, a.generic_name != "" ? a.generic_name : (Apps.is_ours (a) ? "Crimson Banner app" : "Program"), a.id);
            h.score = found[i].score;
            r += h;
        }
        return r;
    }

    /// Settings' pages (crimson-settings, the same list as the C# shell's SettingsLauncher.cs): name, then words
    /// that find it.
    public const string[] SETTINGS_PAGES = {
        "Appearance", "theme dark light accent colour color font",
        "Desktop & Taskbar", "taskbar pinned labels desktop icons virtual desktops task view start banner",
        "Wallpapers", "background picture slideshow wallpaper search download",
        "Wi-Fi & Network", "wifi wi-fi internet ethernet wired airplane network vpn hidden",
        "Sound", "volume speaker headphones microphone audio output input",
        "Bluetooth", "headphones pair device mouse keyboard",
        "Mouse", "pointer cursor speed wheel natural scrolling size theme",
        "Displays", "screen monitor resolution rotate mirror projector scale night light warm blue light",
        "Printers", "print printer cups queue test page",
        "Default apps", "open with browser default program",
        "Startup apps", "sign in autostart programs",
        "Power & battery", "idle sleep lock power mode",
        "Date & time", "timezone clock date",
        "Users", "accounts login password add user administrator",
        "Region & keyboard", "language layout locale",
        "Crimson Online", "web browser privacy history bookmarks cookies cache permissions zoom import",
        "Accessibility", "size scale bigger text zoom contrast motion animation cursor pointer sounds keyboard screen reader",
        "Account", "password user photo child parental lock screen",
        "Software Updates", "update upgrade version release channel testing packages",
        "Diagnostics", "crash log error bug report system info toolbox tools memory uptime kernel storage disks processes task manager software",
        "Games", "pong blocks mahjongg gems scores",
        "About", "version licence license source code suggestion feedback committee"
    };

    /// The Settings pages whose name or words hold what was typed.
    public Hit[] settings (string query) {
        var q = query.strip ().casefold ();
        Hit[] r = {};
        if (q.length < 2) return r;
        for (int i = 0; i < SETTINGS_PAGES.length; i += 2)
            if (SETTINGS_PAGES[i].casefold ().contains (q) || SETTINGS_PAGES[i + 1].casefold ().contains (q))
                r += new Hit ("setting", SETTINGS_PAGES[i], "Settings", SETTINGS_PAGES[i]);
        return r;
    }

    /// What was typed, for Crimson Online: a site to open ("gnu.org"), else a search with its own search engine.
    public Hit web (string query) {
        var q = query.strip ();
        bool site = !q.contains (" ") && q.contains (".") && !q.has_prefix (".") && !q.has_suffix (".")
                    && q.index_of_char ('+') < 0 && q.index_of_char ('*') < 0 && q.index_of_char ('(') < 0
                    && q.index_of_char ('=') < 0 && !double.try_parse (q.replace (",", "."));
        return site ? new Hit ("web", "Open " + q, "Crimson Online", q)
                    : new Hit ("web", "Search the web for “%s”".printf (q), "Crimson Online", q);
    }

    // ── sums: + - * / % (remainder), brackets, a comma or a point for decimals ──

    private class Sum {
        string s;
        int i = 0;
        public bool bad = false;
        public Sum (string s) { this.s = s.replace (",", ".").replace (" ", "").replace ("×", "*").replace ("÷", "/"); }

        public double run () {
            var v = add ();
            if (i != s.length) bad = true;
            return v;
        }
        double add () {
            var v = mul ();
            while (!bad && i < s.length && (s[i] == '+' || s[i] == '-')) { var op = s[i++]; var r = mul (); v = op == '+' ? v + r : v - r; }
            return v;
        }
        double mul () {
            var v = unary ();
            while (!bad && i < s.length && (s[i] == '*' || s[i] == '/' || s[i] == '%')) {
                var op = s[i++];
                var r = unary ();
                if (op == '*') v *= r;
                else if (r == 0) bad = true;
                else v = op == '/' ? v / r : Math.fmod (v, r);
            }
            return v;
        }
        double unary () {
            if (i < s.length && s[i] == '-') { i++; return -unary (); }
            if (i < s.length && s[i] == '+') { i++; return unary (); }
            if (i < s.length && s[i] == '(') {
                i++;
                var v = add ();
                if (i < s.length && s[i] == ')') i++; else bad = true;
                return v;
            }
            int start = i;
            while (i < s.length && (s[i].isdigit () || s[i] == '.')) i++;
            if (i == start) { bad = true; return 0; }
            return double.parse (s.substring (start, i - start));
        }
    }

    /// A sum's answer, when what was typed is a sum (numbers with at least one operation between them).
    public bool calculate (string text, out string answer) {
        answer = "";
        var t = text.strip ();
        if (t == "") return false;
        bool op = false, digit = false;
        for (int i = 0; i < t.length; i++) {
            char c = t[i];
            if (c.isdigit ()) { digit = true; continue; }
            if ("+-*/%".index_of_char (c) >= 0) { if (digit) op = true; continue; }
            if ("().,  ".index_of_char (c) >= 0) continue;
            if ((uchar) c >= 0x80) continue;                         // × and ÷, checked by the parser
            return false;
        }
        if (!op && !t.contains ("×") && !t.contains ("÷")) return false;
        var sum = new Sum (t);
        var v = sum.run ();
        if (sum.bad || v.is_nan () || v.is_infinity () != 0) return false;
        answer = format (v);
        return true;
    }

    /// A number as people write it: no trailing zeros, at most ten decimals.
    public string format (double v) {
        if (Math.fabs (v - Math.round (v)) < 1e-10 && Math.fabs (v) < 1e15) return "%.0f".printf (Math.round (v)).replace ("-0", "0");
        var s = "%.10f".printf (v);
        while (s.has_suffix ("0")) s = s[0:s.length - 1];
        return s.has_suffix (".") ? s[0:s.length - 1] : s;
    }
}

/// The files and folders in the home folder, by name, for Start's search: built in the background, read again at
/// most every five minutes; hidden folders and build and cache folders are left out.
public class FileIndex : Object {
    private string root;
    private string[] files = {};
    private Mutex guard;
    private int64 built = 0;
    private bool building = false;
    public const int MAX = 40000;
    private const string[] SKIP = { "node_modules", "bin", "obj", "target", "build", "dist", "__pycache__", "venv",
                                    ".venv", "snap", "go", "Trash" };

    public FileIndex (string? root = null) { this.root = root ?? Environment.get_home_dir (); }

    /// Every file and folder under dir (folders end in "/"), at most six deep and MAX in all.
    public static string[] walk (string dir) {
        var list = new GenericArray<string> ();
        walk_into (dir, 0, list);
        return list.data;
    }

    private static void walk_into (string dir, int depth, GenericArray<string> list) {
        if (depth > 6 || list.length >= MAX) return;
        Dir d;
        try { d = Dir.open (dir); } catch (FileError e) { return; }
        string? name;
        while ((name = d.read_name ()) != null && list.length < MAX) {
            if (name.has_prefix (".")) continue;
            var p = Path.build_filename (dir, name);
            bool is_dir = FileUtils.test (p, FileTest.IS_DIR) && !FileUtils.test (p, FileTest.IS_SYMLINK);
            list.add (is_dir ? p + "/" : p);
            if (is_dir && !(name in SKIP)) walk_into (p, depth + 1, list);
        }
    }

    /// Builds the list (again) in the background, unless it's under five minutes old.
    public void warm () {
        guard.lock ();
        bool go = !building && (built == 0 || GLib.get_monotonic_time () - built > 300 * 1000000L);
        if (go) building = true;
        guard.unlock ();
        if (!go) return;
        new Thread<bool> ("file-index", () => {
            var list = walk (root);
            guard.lock ();
            files = list;
            built = GLib.get_monotonic_time ();
            building = false;
            guard.unlock ();
            return true;
        });
    }

    /// Builds it now (the tests).
    public void build_now () { files = walk (root); built = GLib.get_monotonic_time (); }

    /// Files and folders whose name holds what was typed: names that start with it first, then the shortest paths.
    public Hit[] find (string query, int max = 8) {
        var q = query.strip ().casefold ();
        if (q.length < 2) return {};
        guard.lock ();
        var all = files;
        guard.unlock ();
        var found = new GenericArray<string> ();
        foreach (var f in all) {
            var name = Path.get_basename (f.has_suffix ("/") ? f[0:f.length - 1] : f).casefold ();
            if (name.contains (q)) found.add (f);
        }
        found.sort_with_data ((a, b) => {
            bool sa = Path.get_basename (a.has_suffix ("/") ? a[0:a.length - 1] : a).casefold ().has_prefix (q);
            bool sb = Path.get_basename (b.has_suffix ("/") ? b[0:b.length - 1] : b).casefold ().has_prefix (q);
            if (sa != sb) return sa ? -1 : 1;
            return a.length != b.length ? a.length - b.length : strcmp (a, b);
        });
        Hit[] r = {};
        var home = Environment.get_home_dir ();
        for (int i = 0; i < found.length && r.length < max; i++) {
            var f = found[i];
            bool dir = f.has_suffix ("/");
            var full = dir ? f[0:f.length - 1] : f;
            var parent = Path.get_dirname (full);
            if (parent.has_prefix (home)) parent = "~" + parent.substring (home.length);
            r += new Hit (dir ? "folder" : "file", Path.get_basename (full), (dir ? "Folder · " : "File · ") + parent, full);
        }
        return r;
    }
}

}

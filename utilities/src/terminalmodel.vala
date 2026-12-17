// SPDX-License-Identifier: GPL-3.0-or-later
// Terminal's rules, without GTK or VTE: its profiles (~/.config/redstaros/terminal.json, the file the shell's
// Terminal kept, read and written in the same form), its colour schemes, what a profile starts and where, its
// command line, and whether a program is running in a shell (so closing it asks first).
namespace Utility {

/// One way of opening a terminal: font, colours, cursor, what it starts and where.
public class TermProfile : Object {
    public string name = "Default";
    public string font_family = "";                 // empty: the first of DEFAULT_FONTS that's there
    public double font_size = 14;
    public string scheme = "Amber Phosphor";         // a new profile's; a saved one keeps its own
    public string cursor_shape = "Block";           // Block, Underline or Bar
    public bool cursor_blink = true;
    public string command = "";                     // empty: the person's shell
    public string start_in = "Current";             // Current (the tab it opened from), Home or Custom
    public string custom_dir = "";
    public int scrollback = 10000;
    public bool visual_bell = true;
    public bool bold_is_bright = true;

    public TermProfile copy_as (string new_name) {
        var p = new TermProfile ();
        p.name = new_name; p.font_family = font_family; p.font_size = font_size; p.scheme = scheme;
        p.cursor_shape = cursor_shape; p.cursor_blink = cursor_blink; p.command = command; p.start_in = start_in;
        p.custom_dir = custom_dir; p.scrollback = scrollback; p.visual_bell = visual_bell; p.bold_is_bright = bold_is_bright;
        return p;
    }
}

public const string DEFAULT_FONTS = "JetBrains Mono, Cascadia Mono, DejaVu Sans Mono, Liberation Mono, Noto Sans Mono, Ubuntu Mono, monospace";

/// A colour scheme: the 16 ANSI colours and the foreground, background and cursor (0xRRGGBB); none for the one that
/// follows Crimson Banner's own theme. A phosphor scheme also draws the screen as a CRT's (scan lines and its glow).
public class TermScheme : Object {
    public string name;
    public uint32[]? ansi;
    public uint32 fg;
    public uint32 bg;
    public int64 cursor = -1;
    public bool follows_theme { get { return ansi == null; } }
    public bool phosphor { get { return name.has_suffix (" Phosphor"); } }
    public TermScheme (string name, uint32[]? ansi, uint32 fg, uint32 bg, int64 cursor = -1) {
        this.name = name; this.ansi = ansi; this.fg = fg; this.bg = bg; this.cursor = cursor;
    }
}

public const uint32[] TERM_DARK = {
    0x1C1C1C, 0xF4707C, 0x7BD88F, 0xF2C811, 0x5AA9F5, 0xC792EA, 0x56D4DD, 0xD8D8D8,
    0x6B6B6B, 0xFF99A4, 0xA5E8B5, 0xFCE66D, 0x8CC4FF, 0xDDB3F5, 0x8FE8EE, 0xFFFFFF
};
public const uint32[] TERM_LIGHT = {
    0x1A1A1A, 0xC50F1F, 0x107C10, 0x946B00, 0x0050B3, 0x881798, 0x0E7C86, 0x8A8A8A,
    0x5F5F5F, 0xE81123, 0x13A10E, 0xB88700, 0x0078D4, 0xB146C2, 0x2AA7B3, 0xC8C8C8
};
private const uint32[] SOLARIZED = {
    0x073642, 0xDC322F, 0x859900, 0xB58900, 0x268BD2, 0xD33682, 0x2AA198, 0xEEE8D5,
    0x002B36, 0xCB4B16, 0x586E75, 0x657B83, 0x839496, 0x6C71C4, 0x93A1A1, 0xFDF6E3
};
private const uint32[] TANGO = { 0x2E3436, 0xCC0000, 0x4E9A06, 0xC4A000, 0x3465A4, 0x75507B, 0x06989A, 0xD3D7CF, 0x555753, 0xEF2929, 0x8AE234, 0xFCE94F, 0x729FCF, 0xAD7FA8, 0x34E2E2, 0xEEEEEC };
private const uint32[] DRACULA = { 0x21222C, 0xFF5555, 0x50FA7B, 0xF1FA8C, 0xBD93F9, 0xFF79C6, 0x8BE9FD, 0xF8F8F2, 0x6272A4, 0xFF6E6E, 0x69FF94, 0xFFFFA5, 0xD6ACFF, 0xFF92DF, 0xA4FFFF, 0xFFFFFF };
private const uint32[] GRUVBOX = { 0x282828, 0xCC241D, 0x98971A, 0xD79921, 0x458588, 0xB16286, 0x689D6A, 0xA89984, 0x928374, 0xFB4934, 0xB8BB26, 0xFABD2F, 0x83A598, 0xD3869B, 0x8EC07C, 0xEBDBB2 };
// The phosphor screens, as cool-retro-term draws them but kept legible: each ANSI colour drawn 45% of the way to the
// phosphor, so the hues still tell apart, on a screen tinted by it
private const uint32[] AMBER = {
    0x30220C, 0xF99061, 0xB6CA6B, 0xF8C126, 0xA4B0A4, 0xE0A39E, 0xA2C796, 0xFFB840,
    0x72511D, 0xFFA777, 0xCED280, 0xFDD159, 0xC0BFA9, 0xECB5A4, 0xC1D2A0, 0xFFD183
};
private const uint32[] PHOSPHOR_GREEN = {
    0x102E18, 0xB0B082, 0x6DEA8D, 0xAFE147, 0x5BD0C5, 0x97C3BF, 0x59E7B8, 0x5CFF8A,
    0x28713D, 0xB6C798, 0x84F2A2, 0xB4F17A, 0x76DFCA, 0xA3D5C5, 0x78F2C1, 0x95FFB3
};
private const uint32[] NORD = { 0x3B4252, 0xBF616A, 0xA3BE8C, 0xEBCB8B, 0x81A1C1, 0xB48EAD, 0x88C0D0, 0xE5E9F0, 0x4C566A, 0xBF616A, 0xA3BE8C, 0xEBCB8B, 0x81A1C1, 0xB48EAD, 0x8FBCBB, 0xECEFF4 };

/// The schemes, the theme's own first.
public GenericArray<TermScheme> term_schemes () {
    var l = new GenericArray<TermScheme> ();
    l.add (new TermScheme ("Crimson Banner", null, 0, 0));
    l.add (new TermScheme ("Amber Phosphor", AMBER, 0xFFB840, 0x140D05, 0xFFC860));
    l.add (new TermScheme ("Green Phosphor", PHOSPHOR_GREEN, 0x5CFF8A, 0x061209, 0x7CFFA0));
    l.add (new TermScheme ("Crimson Dark", TERM_DARK, 0xE6E6E6, 0x1C1C1C));
    l.add (new TermScheme ("Crimson Light", TERM_LIGHT, 0x1A1A1A, 0xFFFFFF));
    l.add (new TermScheme ("Solarized Dark", SOLARIZED, 0x839496, 0x002B36, 0x93A1A1));
    l.add (new TermScheme ("Solarized Light", SOLARIZED, 0x657B83, 0xFDF6E3, 0x586E75));
    l.add (new TermScheme ("Tango", TANGO, 0xD3D7CF, 0x2E3436));
    l.add (new TermScheme ("Dracula", DRACULA, 0xF8F8F2, 0x282A36, 0xF8F8F2));
    l.add (new TermScheme ("Gruvbox Dark", GRUVBOX, 0xEBDBB2, 0x282828, 0xEBDBB2));
    l.add (new TermScheme ("Nord", NORD, 0xD8DEE9, 0x2E3440, 0xD8DEE9));
    l.add (new TermScheme ("Green on Black", TERM_DARK, 0x33FF66, 0x000000, 0x33FF66));
    return l;
}

/// A scheme by name (the names from before the rename to Crimson Banner OS too), else the theme's own.
public TermScheme term_scheme (string name) {
    string n = name == "Red Star" ? "Crimson Banner" : name == "Red Star Dark" ? "Crimson Dark" : name == "Red Star Light" ? "Crimson Light" : name;
    var all = term_schemes ();
    foreach (var s in all) if (s.name == n) return s;
    return all[0];
}

/// Every profile, which one new tabs use, and the zoom added to every profile's font size.
public class TermSettings : Object {
    public GenericArray<TermProfile> profiles = new GenericArray<TermProfile> ();
    public string default_name = "Default";
    public double zoom;

    public TermProfile? find (string? n) {
        foreach (var p in profiles) if (p.name == n) return p;
        return null;
    }

    public TermProfile get_or_default (string? n) { return find (n) ?? default_profile; }

    public TermProfile default_profile {
        owned get { return find (default_name) ?? profiles[0]; }
    }

    public string unique_name (string base_name) {
        string n = base_name;
        int i = 2;
        while (find (n) != null) n = "%s %d".printf (base_name, i++);
        return n;
    }

    /// The file, or a single default profile when there's none (an older file with only "fontSize" keeps its size).
    public static TermSettings load (string path) {
        var s = new TermSettings ();
        try {
            var p = new Json.Parser ();
            p.load_from_file (path);
            var root = p.get_root ();
            if (root != null && root.get_node_type () == Json.NodeType.OBJECT) {
                var o = root.get_object ();
                if (o.has_member ("Profiles") && o.get_member ("Profiles").get_node_type () == Json.NodeType.ARRAY) {
                    foreach (var n in o.get_array_member ("Profiles").get_elements ())
                        if (n.get_node_type () == Json.NodeType.OBJECT) s.profiles.add (profile_from (n.get_object ()));
                    s.default_name = o.get_string_member_with_default ("Default", "Default");
                    s.zoom = o.has_member ("Zoom") ? o.get_double_member_with_default ("Zoom", 0) : 0;
                } else if (o.has_member ("fontSize")) {
                    var d = new TermProfile ();
                    d.font_size = double.max (7, double.min (40, o.get_double_member_with_default ("fontSize", 14)));
                    s.profiles.add (d);
                }
            }
        } catch (Error e) { }
        if (s.profiles.length == 0) s.profiles.add (new TermProfile ());
        if (s.find (s.default_name) == null) s.default_name = s.profiles[0].name;
        return s;
    }

    private static TermProfile profile_from (Json.Object o) {
        var p = new TermProfile ();
        p.name = o.get_string_member_with_default ("Name", "Default");
        p.font_family = o.get_string_member_with_default ("FontFamily", "");
        p.font_size = double.max (6, double.min (72, o.get_double_member_with_default ("FontSize", 14)));
        p.scheme = o.get_string_member_with_default ("Scheme", "Crimson Banner");
        p.cursor_shape = o.get_string_member_with_default ("CursorShape", "Block");
        p.cursor_blink = o.get_boolean_member_with_default ("CursorBlink", true);
        p.command = o.get_string_member_with_default ("Command", "");
        p.start_in = o.get_string_member_with_default ("StartIn", "Current");
        p.custom_dir = o.get_string_member_with_default ("CustomDir", "");
        p.scrollback = (int) o.get_int_member_with_default ("Scrollback", 10000);
        p.visual_bell = o.get_boolean_member_with_default ("VisualBell", true);
        p.bold_is_bright = o.get_boolean_member_with_default ("BoldIsBright", true);
        return p;
    }

    /// Written in the form the shell's Terminal wrote, so either can read it.
    public string to_json () {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("Profiles");
        b.begin_array ();
        foreach (var p in profiles) {
            b.begin_object ();
            b.set_member_name ("Name"); b.add_string_value (p.name);
            b.set_member_name ("FontFamily"); b.add_string_value (p.font_family);
            b.set_member_name ("FontSize"); b.add_double_value (p.font_size);
            b.set_member_name ("Scheme"); b.add_string_value (p.scheme);
            b.set_member_name ("CursorShape"); b.add_string_value (p.cursor_shape);
            b.set_member_name ("CursorBlink"); b.add_boolean_value (p.cursor_blink);
            b.set_member_name ("Command"); b.add_string_value (p.command);
            b.set_member_name ("StartIn"); b.add_string_value (p.start_in);
            b.set_member_name ("CustomDir"); b.add_string_value (p.custom_dir);
            b.set_member_name ("Scrollback"); b.add_int_value (p.scrollback);
            b.set_member_name ("VisualBell"); b.add_boolean_value (p.visual_bell);
            b.set_member_name ("BoldIsBright"); b.add_boolean_value (p.bold_is_bright);
            b.end_object ();
        }
        b.end_array ();
        b.set_member_name ("Default"); b.add_string_value (default_name);
        b.set_member_name ("Zoom"); b.add_double_value (zoom);
        b.end_object ();
        var g = new Json.Generator ();
        g.pretty = true;
        g.root = b.get_root ();
        return g.to_data (null);
    }

    public void save (string path) {
        try {
            DirUtils.create_with_parents (Path.get_dirname (path), 0700);
            FileUtils.set_contents (path, to_json ());
        } catch (Error e) { }
    }
}

public string term_settings_file () { return Path.build_filename (Environment.get_user_config_dir (), "redstaros", "terminal.json"); }

/// What a profile starts: its command (split as a shell would), else the person's shell ($SHELL, else /bin/sh).
public string[] term_argv (TermProfile p, string? shell) {
    if (p.command.strip ().length > 0) {
        try {
            string[] argv;
            Shell.parse_argv (p.command, out argv);
            if (argv.length > 0) return argv;
        } catch (ShellError e) { }
    }
    return { shell != null && shell.length > 0 ? shell : "/bin/sh" };
}

/// Where a new terminal opens: the folder asked for (a folder opened in Terminal, or the tab it opened from when the
/// profile says Current), the profile's own folder, else home. Folders that aren't there are skipped.
public string term_start_dir (TermProfile p, string? asked, string? current, string home) {
    if (asked != null && FileUtils.test (asked, FileTest.IS_DIR)) return asked;
    if (p.start_in == "Custom" && p.custom_dir.length > 0 && FileUtils.test (p.custom_dir, FileTest.IS_DIR)) return p.custom_dir;
    if (p.start_in == "Current" && current != null && FileUtils.test (current, FileTest.IS_DIR)) return current;
    return home;
}

/// Whether something other than the shell itself runs in the terminal: /proc/PID/stat's foreground process group
/// (tpgid, the 8th field) isn't the shell's own group (the 5th).
public bool term_busy (string stat) {
    int close = stat.last_index_of (")");
    if (close < 0 || close + 2 >= stat.length) return false;
    var f = stat.substring (close + 2).split (" ");
    if (f.length < 6) return false;
    int pgrp = int.parse (f[2]);
    int tpgid = int.parse (f[5]);
    return tpgid > 0 && tpgid != pgrp;
}

/// Terminal's command line: [--dir DIR] [--profile NAME] [--sample [WHAT]] [--screenshot FILE] [--light] [-- CMD ARGS…]
public class TermArgs : Object {
    public string? dir;
    public string? profile;
    public string[] command = {};
    public string? sample;
    public string? shot;
    public bool light;

    public static TermArgs parse (string[] argv) {
        var a = new TermArgs ();
        string[] cmd = {};
        for (int i = 1; i < argv.length; i++) {
            var s = argv[i];
            if (s == "--") { for (int j = i + 1; j < argv.length; j++) cmd += argv[j]; break; }
            else if ((s == "--dir" || s == "--working-directory") && i + 1 < argv.length) a.dir = argv[++i];
            else if (s.has_prefix ("--working-directory=")) a.dir = s.substring (20);
            else if (s == "--profile" && i + 1 < argv.length) a.profile = argv[++i];
            else if (s == "--screenshot" && i + 1 < argv.length) a.shot = argv[++i];
            else if (s == "--light") a.light = true;
            else if (s == "--sample") a.sample = i + 1 < argv.length && !argv[i + 1].has_prefix ("-") ? argv[++i] : "window";
            else if (s == "-e" || s == "-x") { for (int j = i + 1; j < argv.length; j++) cmd += argv[j]; break; }
        }
        a.command = cmd;
        return a;
    }
}

}

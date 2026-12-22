// SPDX-License-Identifier: GPL-3.0-or-later
// crimson-theme: theme packs from a terminal (THEME-PACKS.md), and the icon theme in a person's accent for the shell.
//   crimson-theme list                     the packs installed; * marks the one in use
//   crimson-theme show PACK                what a pack sets (PACK: a file, or an installed pack's name)
//   crimson-theme check FILE…              whether each file is a pack this system can use
//   crimson-theme install FILE             a copy, in our own form, among the person's packs
//   crimson-theme apply PACK               sets it through the desktop (org.redstaros.Shell's SetSetting)
//   crimson-theme export FILE [NAME]       the look now as a pack, to share (--with-mode: light or dark too)
//   crimson-theme icons SYSTEM DIR ACCENT  our icon theme's pictures (SYSTEM) in an accent, in a person's copy (DIR);
//                                          the shell runs this when the accent changes (shell/src/icontiles.vala)
namespace CrimsonThemeTool {

const string USAGE = """usage: crimson-theme list
       crimson-theme show PACK
       crimson-theme check FILE...
       crimson-theme install FILE
       crimson-theme apply PACK
       crimson-theme export FILE [NAME] [--with-mode]
       crimson-theme icons SYSTEM_THEME_DIR USER_THEME_DIR ACCENT
""";

/// The settings a pack touches, from the desktop's settings.json, as text (as GetSettings gives them).
HashTable<string, string> current_settings () {
    var values = new HashTable<string, string> (str_hash, str_equal);
    var path = Path.build_filename (Environment.get_user_config_dir (), "redstaros", "settings.json");
    try {
        var p = new Json.Parser ();
        p.load_from_file (path);
        var root = p.get_root ();
        if (root != null && root.get_node_type () == Json.NodeType.OBJECT) {
            var o = root.get_object ();
            foreach (var k in new string[] { "Accent", "Theme", "TaskbarTint", "TaskbarOpacity", "WindowChrome" }) {
                if (!o.has_member (k)) continue;
                var n = o.get_member (k);
                if (n.get_node_type () != Json.NodeType.VALUE) continue;
                var t = n.get_value_type ();
                if (t == typeof (string)) values.insert (k, n.get_string ());
                else if (t == typeof (int64)) values.insert (k, n.get_int ().to_string ());
            }
        }
    } catch (Error e) { /* the defaults below */ }
    // the desktop's defaults (shell/session/shellsettings.vala)
    if (values.lookup ("Accent") == null) values.insert ("Accent", Crimson.ThemePack.CRIMSON);
    if (values.lookup ("Theme") == null) values.insert ("Theme", "Dark");
    if (values.lookup ("TaskbarTint") == null) values.insert ("TaskbarTint", "");
    if (values.lookup ("TaskbarOpacity") == null) values.insert ("TaskbarOpacity", "60");
    if (values.lookup ("WindowChrome") == null) values.insert ("WindowChrome", "metal");
    return values;
}

/// A pack by file, else by an installed pack's name or file name.
Crimson.ThemePack find (string what) throws Error {
    if (what.contains ("/") || FileUtils.test (what, FileTest.IS_REGULAR)) return Crimson.ThemePack.load (what);
    foreach (var p in Crimson.ThemePack.installed ())
        if (p.name.casefold () == what.casefold () || Path.get_basename (p.path) == what
            || p.file_name () == what + Crimson.ThemePack.EXTENSION) return p;
    throw new Crimson.ThemePackError.INVALID ("no theme pack called %s (crimson-theme list shows them)", what);
}

void describe (Crimson.ThemePack p) {
    print ("%s\n", p.name);
    if (p.comment != "") print ("  %s\n", p.comment);
    if (p.author != "") print ("  by %s\n", p.author);
    if (p.path != null) print ("  %s\n", p.path);
    foreach (var s in p.settings ()) {
        var kv = s.split ("\t", 2);
        print ("  %-15s %s\n", kv[0], kv[1] == "" ? "(the smoked glass)" : kv[1]);
    }
}

int apply (Crimson.ThemePack p) {
    try {
        var bus = Bus.get_sync (BusType.SESSION);
        foreach (var s in p.settings ()) {
            var kv = s.split ("\t", 2);
            bus.call_sync ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell", "SetSetting",
                           new Variant ("(ss)", kv[0], kv[1]), null, DBusCallFlags.NO_AUTO_START, 5000);
        }
    } catch (Error e) {
        printerr ("crimson-theme: the desktop didn't take %s: %s\n", p.name, e.message);
        return 1;
    }
    print ("applied %s\n", p.name);
    return 0;
}

// ── the icon theme in an accent ──

const string MARK = ".crimson-accent";
const int[] SIZES = { 32, 48, 64, 128 };

/// Takes away what an earlier run wrote (the paths its mark lists), and the mark.
void remove_previous (string dir) {
    string text;
    var mark = Path.build_filename (dir, MARK);
    try { if (!FileUtils.get_contents (mark, out text)) return; } catch (FileError e) { return; }
    var lines = text.split ("\n");
    for (int i = 1; i < lines.length; i++) {
        var rel = lines[i].strip ();
        if (rel == "" || rel.has_prefix ("/") || rel.contains ("..")) continue;
        FileUtils.unlink (Path.build_filename (dir, rel));
    }
    FileUtils.unlink (mark);
}

/// An SVG drawn at size × size to a PNG, by librsvg itself (as rsvg-convert draws the installed theme's PNGs:
/// gdk-pixbuf's own loaders differ by system, and Arch's glycin ones refuse SVG from memory).
void render (string svg, int size, string png) throws Error {
    var handle = new Rsvg.Handle.from_data (svg.data);
    var surface = new Cairo.ImageSurface (Cairo.Format.ARGB32, size, size);
    var cr = new Cairo.Context (surface);
    handle.render_document (cr, Rsvg.Rectangle () { x = 0, y = 0, width = size, height = size });
    surface.flush ();
    if (surface.write_to_png (png) != Cairo.Status.SUCCESS) throw new IOError.FAILED ("couldn't write %s", png);
}

/// The theme's folders of pictures: programs, places (folders, the Trash) and files' kinds.
const string[] CONTEXTS = { "apps", "places", "mimetypes" };

/// One picture or link to draw in the copy.
class Picture {
    public string context;
    public string name;
    public string? svg;      // recoloured; null for a link
    public string? link;     // the name it links to
    public string svg_path () { return "scalable/" + context + "/" + name + ".svg"; }
    public string png_path (int size) { return "%dx%d/%s/%s.png".printf (size, size, context, name); }
}

/// The pictures of one context that have crimson in them, recoloured, and the names that link to them.
Picture[] recoloured (string system, string context, string accent) throws Error {
    var src = Path.build_filename (system, "scalable", context);
    // an older installed theme has programs only
    if (!FileUtils.test (src, FileTest.IS_DIR)) return {};
    var changed = new HashTable<string, string> (str_hash, str_equal);   // name -> recoloured SVG
    var links = new HashTable<string, string> (str_hash, str_equal);     // name -> the name it links to
    var d = Dir.open (src);
    string? n;
    while ((n = d.read_name ()) != null) {
        if (!n.has_suffix (".svg")) continue;
        var path = Path.build_filename (src, n);
        var name = n[0:n.length - 4];
        if (FileUtils.test (path, FileTest.IS_SYMLINK)) {
            var target = Path.get_basename (FileUtils.read_link (path));
            if (target.has_suffix (".svg")) links.insert (name, target[0:target.length - 4]);
            continue;
        }
        string text;
        FileUtils.get_contents (path, out text);
        var now = Crimson.ThemePack.recolour_svg (text, accent);
        if (now != text) changed.insert (name, now);
    }
    var names = new GenericArray<string> ();
    foreach (var k in changed.get_keys ()) names.add (k);
    foreach (var k in links.get_keys ()) if (changed.contains (links.lookup (k))) names.add (k);
    names.sort (strcmp);
    Picture[] r = {};
    foreach (var name in names.data) {
        var p = new Picture ();
        p.context = context;
        p.name = name;
        p.link = links.lookup (name);
        p.svg = changed.lookup (name);
        r += p;
    }
    return r;
}

int icons (string system, string dir, string accent) {
    if (!Crimson.ThemePack.is_hex (accent)) { printerr ("crimson-theme: %s isn't #RRGGBB\n", accent); return 2; }
    if (!FileUtils.test (Path.build_filename (system, "scalable", "apps"), FileTest.IS_DIR)) {
        printerr ("crimson-theme: %s has no scalable/apps\n", system);
        return 2;
    }
    remove_previous (dir);
    if (accent.up () == Crimson.ThemePack.CRIMSON) return 0;   // the system's own pictures are crimson

    // a file already in the copy that an earlier run didn't write is someone else's (a tile, or the person's own)
    string[] planned = {};
    Picture[] mine = {};
    int drawn = 0;
    try {
        foreach (var context in CONTEXTS)
            foreach (var p in recoloured (system, context, accent)) {
                if (p.svg != null) drawn++;
                bool free = !FileUtils.test (Path.build_filename (dir, p.svg_path ()), FileTest.EXISTS);
                foreach (var s in SIZES)
                    if (FileUtils.test (Path.build_filename (dir, p.png_path (s)), FileTest.EXISTS)) free = false;
                if (!free) continue;
                mine += p;
                planned += p.svg_path ();
                foreach (var s in SIZES) planned += p.png_path (s);
            }
        // the mark first, so a run cut short is cleaned up by the next; "pending" until every file is there
        foreach (var context in CONTEXTS) {
            DirUtils.create_with_parents (Path.build_filename (dir, "scalable", context), 0755);
            foreach (var s in SIZES) DirUtils.create_with_parents (Path.build_filename (dir, "%dx%d".printf (s, s), context), 0755);
        }
        FileUtils.set_contents (Path.build_filename (dir, MARK), "pending\n" + string.joinv ("\n", planned) + "\n");
        foreach (var p in mine) {
            if (p.link != null) {
                FileUtils.symlink (p.link + ".svg", Path.build_filename (dir, p.svg_path ()));
                foreach (var s in SIZES) FileUtils.symlink (p.link + ".png", Path.build_filename (dir, p.png_path (s)));
                continue;
            }
            FileUtils.set_contents (Path.build_filename (dir, p.svg_path ()), p.svg);
            foreach (var s in SIZES) render (p.svg, s, Path.build_filename (dir, p.png_path (s)));
        }
        FileUtils.set_contents (Path.build_filename (dir, MARK), "accent " + accent.up () + "\n" + string.joinv ("\n", planned) + "\n");
    } catch (Error e) {
        printerr ("crimson-theme: %s\n", e.message);
        return 1;
    }
    print ("%d pictures in %s\n", drawn, accent.up ());
    return 0;
}

int main (string[] args) {
    if (args.length < 2) { printerr (USAGE); return 2; }
    try {
        switch (args[1]) {
        case "list":
            var now = current_settings ();
            foreach (var p in Crimson.ThemePack.installed ())
                print ("%s %-28s %s%s\n", p.matches (now) ? "*" : " ", p.name, p.accent, p.system ? "" : "  (yours)");
            return 0;
        case "show":
            if (args.length != 3) break;
            describe (find (args[2]));
            return 0;
        case "check":
            if (args.length < 3) break;
            int bad = 0;
            for (int i = 2; i < args.length; i++) {
                try { var p = Crimson.ThemePack.load (args[i]); print ("%s: %s\n", args[i], p.name); }
                catch (Error e) { printerr ("%s: %s\n", args[i], e.message); bad++; }
            }
            return bad == 0 ? 0 : 1;
        case "install":
            if (args.length != 3) break;
            print ("%s\n", Crimson.ThemePack.install (args[2]));
            return 0;
        case "apply":
            if (args.length != 3) break;
            return apply (find (args[2]));
        case "export":
            bool with_mode = false;
            string[] rest = {};
            for (int i = 2; i < args.length; i++) {
                if (args[i] == "--with-mode") with_mode = true;
                else rest += args[i];
            }
            if (rest.length < 1 || rest.length > 2) break;
            var name = rest.length == 2 ? rest[1] : Path.get_basename (rest[0]).replace (Crimson.ThemePack.EXTENSION, "");
            var p = Crimson.ThemePack.from_settings (name, current_settings (), with_mode);
            var file = rest[0].has_suffix (Crimson.ThemePack.EXTENSION) ? rest[0] : rest[0] + Crimson.ThemePack.EXTENSION;
            FileUtils.set_contents (file, p.to_text ());
            print ("%s\n", file);
            return 0;
        case "icons":
            if (args.length != 5) break;
            return icons (args[2], args[3], args[4]);
        }
    } catch (Error e) {
        printerr ("crimson-theme: %s\n", e.message);
        return 1;
    }
    printerr (USAGE);
    return 2;
}

}

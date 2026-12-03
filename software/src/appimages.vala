// SPDX-License-Identifier: GPL-3.0-or-later
// AppImages: AppImageHub's catalogue (appimage.github.io/feed.json, a community list) for finding them, each
// program's own latest GitHub release for downloading them, ~/Applications for keeping them, and a Start menu entry
// with the program's own name and icon. A download is checked against the checksum its release or our catalogue
// gives, and must really be an AppImage, before it's kept. Only free software is listed. What's installed is
// recorded in ~/.config/redstaros/appimages.json, in the form the shell's Software wrote, so nothing is lost.
namespace Software {

public const string APPIMAGEHUB_FEED = "https://appimage.github.io/feed.json";
public const string APPIMAGEHUB_BASE = "https://appimage.github.io/database/";

public string applications_folder () { return Path.build_filename (Environment.get_home_dir (), "Applications"); }
public string appimage_desktop_dir () { return Path.build_filename (Environment.get_user_data_dir (), "applications"); }
public string appimage_icon_dir () { return Path.build_filename (Environment.get_user_data_dir (), "icons", "crimson-banner-appimages"); }
public string appimage_records_path () { return Path.build_filename (Environment.get_user_config_dir (), "redstaros", "appimages.json"); }

private bool github_project (string s) {
    try { return new Regex ("^[\\w.-]+/[\\w.-]+$").match (s); } catch (RegexError e) { return false; }
}

/// The first sentence of the first line, at most 140 characters.
public string first_sentence (string s) {
    string line = "";
    foreach (var l in s.split ("\n")) if (l.strip ().length > 0) { line = l.strip (); break; }
    var dot = line.index_of (". ");
    if (dot > 0) line = line.substring (0, dot + 1);
    return line.char_count () > 140 ? line.substring (0, line.index_of_nth_char (137)) + "…" : line;
}

/// HTML as plain text: tags gone, the common entities read, runs of spaces made one.
public string html_text (string html) {
    try {
        var s = new Regex ("<[^>]+>").replace (html, -1, 0, " ");
        s = s.replace ("&lt;", "<").replace ("&gt;", ">").replace ("&quot;", "\"").replace ("&#39;", "'").replace ("&apos;", "'")
             .replace ("&nbsp;", " ").replace ("&amp;", "&");
        return new Regex ("[ \\t]+").replace (s, -1, 0, " ").strip ();
    } catch (RegexError e) { return html; }
}

/// AppImageHub's feed → the programs that name their GitHub project (where the download comes from), by name. Ones
/// that aren't free are left out; ones that don't state a licence are kept, marked, for the window to show or not.
public GenericArray<Item> parse_appimagehub (string json) throws Error {
    var p = new Json.Parser ();
    p.load_from_data (json);
    var list = new GenericArray<Item> ();
    var root = p.get_root ();
    if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return list;
    var o = root.get_object ();
    if (!o.has_member ("items") || o.get_member ("items").get_node_type () != Json.NodeType.ARRAY) return list;
    var seen = new GenericSet<string> (str_hash, str_equal);
    o.get_array_member ("items").foreach_element ((a, i, n) => {
        if (n.get_node_type () != Json.NodeType.OBJECT) return;
        var e = n.get_object ();
        var name = member_text (e, "name");
        if (name == null || name.strip ().length == 0 || seen.contains (name.down ())) return;
        seen.add (name.down ());
        string? github = null;
        if (e.has_member ("links") && e.get_member ("links").get_node_type () == Json.NodeType.ARRAY)
            e.get_array_member ("links").foreach_element ((b, j, ln) => {
                if (github != null || ln.get_node_type () != Json.NodeType.OBJECT) return;
                var l = ln.get_object ();
                var u = member_text (l, "url");
                if (member_text (l, "type") == "GitHub" && u != null && github_project (u)) github = u;
            });
        if (github == null) return;
        var licence = member_text (e, "license");
        if (judge_licence (licence) == Verdict.NOT_FREE) return;
        var item = new Item ();
        item.source = Source.APPIMAGE;
        item.id = name;
        item.name = name;
        var desc = html_text (member_text (e, "description") ?? "");
        item.summary = first_sentence (desc);
        item.description = desc;
        item.license = licence;
        if (e.has_member ("icons") && e.get_member ("icons").get_node_type () == Json.NodeType.ARRAY) {
            var icons = new GenericArray<string> ();
            member_strings (e, "icons", icons);
            foreach (var ic in icons) if (ic.length > 0) { item.icon_url = ic.has_prefix ("http") ? ic : APPIMAGEHUB_BASE + ic; break; }
        }
        if (e.has_member ("authors") && e.get_member ("authors").get_node_type () == Json.NodeType.ARRAY) {
            var authors = e.get_array_member ("authors");
            if (authors.get_length () > 0 && authors.get_element (0).get_node_type () == Json.NodeType.OBJECT) {
                item.developer = member_text (authors.get_object_element (0), "name");
                item.homepage = member_text (authors.get_object_element (0), "url");
            }
        }
        if (item.homepage == null) item.homepage = "https://github.com/" + github;
        member_strings (e, "categories", item.categories);
        var shots = new GenericArray<string> ();
        member_strings (e, "screenshots", shots);
        foreach (var s in shots) if (item.screenshots.length < 6) item.screenshots.add (s.has_prefix ("https://") ? s : APPIMAGEHUB_BASE + s);
        var m = new Method (Method.APPIMAGE);
        m.github = github;
        item.methods.add (m);
        list.add (item);
    });
    list.sort ((x, y) => x.name.casefold ().collate (y.name.casefold ()));
    return list;
}

// ── a release's AppImage ──

public class Asset : Object {
    public string tag = "";
    public string name = "";
    public string url = "";
    public int64 size;
    public string? sha256;
}

private const string[] X64 = { "x86_64", "x86-64", "amd64", "x64" };
private const string[] ARM64 = { "aarch64", "arm64" };
private const string[] OTHER_ARCH = { "i386", "i686", "armhf", "armv7", "armv7l", "arm32" };

/// Whether `word` stands on its own in `name` (not inside a longer word or number).
private bool stands_alone (string name, string word) {
    int at = 0;
    while ((at = name.index_of (word, at)) >= 0) {
        bool before = at == 0 || !name[at - 1].isalnum ();
        int end = at + word.length;
        bool after = end >= name.length || !name[end].isalnum ();
        if (before && after) return true;
        at = end;
    }
    return false;
}

/// From a GitHub release (its JSON): the AppImage for this computer's processor, if there is one. One that names
/// this processor comes first; one that names none is taken as it is; one for another is never taken.
public Asset? pick_asset (string release_json, string arch) throws Error {
    var p = new Json.Parser ();
    p.load_from_data (release_json);
    var root = p.get_root ();
    if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return null;
    var o = root.get_object ();
    var tag = member_text (o, "tag_name") ?? "";
    if (!o.has_member ("assets") || o.get_member ("assets").get_node_type () != Json.NodeType.ARRAY) return null;
    string[] mine = {};
    string[] others = {};
    bool arm = arch == "aarch64";
    foreach (var x in X64) { if (arm) others += x; else mine += x; }
    foreach (var x in ARM64) { if (arm) mine += x; else others += x; }
    foreach (var x in OTHER_ARCH) others += x;
    Asset? best = null;
    int best_score = 0;
    o.get_array_member ("assets").foreach_element ((a, i, n) => {
        if (n.get_node_type () != Json.NodeType.OBJECT) return;
        var e = n.get_object ();
        var name = member_text (e, "name") ?? "";
        if (!name.down ().has_suffix (".appimage")) return;
        var lower = name.down ();
        bool is_mine = false, is_other = false;
        foreach (var m in mine) if (lower.contains (m)) is_mine = true;
        foreach (var x in others) if (stands_alone (lower, x)) is_other = true;
        if (is_other && !is_mine) return;
        var url = member_text (e, "browser_download_url") ?? "";
        if (!url.has_prefix ("https://")) return;
        int score = is_mine ? 2 : 1;
        if (score <= best_score) return;
        var asset = new Asset ();
        asset.tag = tag;
        asset.name = name;
        asset.url = url;
        if (e.has_member ("size") && e.get_member ("size").get_value_type () == typeof (int64)) asset.size = e.get_int_member ("size");
        var digest = member_text (e, "digest");
        if (digest != null && digest.has_prefix ("sha256:")) asset.sha256 = digest.substring (7);
        best = asset;
        best_score = score;
    });
    return best;
}

/// An ELF program with AppImage's mark ("AI" and type 1 or 2 at byte 8).
public bool is_appimage (string path) {
    try {
        var s = File.new_for_path (path).read ();
        uint8[] b = new uint8[11];
        size_t got;
        s.read_all (b, out got);
        if (got < 11) return false;
        return b[0] == 0x7F && b[1] == 'E' && b[2] == 'L' && b[3] == 'F' && b[8] == 'A' && b[9] == 'I' && (b[10] == 1 || b[10] == 2);
    } catch (Error e) { return false; }
}

/// The [Desktop Entry] keys of a .desktop file (no translations).
public HashTable<string, string> read_desktop (string text) {
    var d = new HashTable<string, string> (str_hash, str_equal);
    bool in_entry = false;
    foreach (var raw in text.split ("\n")) {
        var l = raw.strip ();
        if (l.has_prefix ("[")) { in_entry = l == "[Desktop Entry]"; continue; }
        if (!in_entry || l.has_prefix ("#")) continue;
        var eq = l.index_of ("=");
        if (eq <= 0) continue;
        var k = l.substring (0, eq).strip ();
        if (k.contains ("[") || d.contains (k)) continue;
        d.insert (k, l.substring (eq + 1).strip ());
    }
    return d;
}

/// The Start menu entry for an installed AppImage. The file's path is quoted for Exec, as the desktop entry
/// specification asks (and its escapes escaped again, as a string value's are).
private string one_line (string s) { return s.replace ("\n", " ").replace ("\r", " "); }

public string desktop_entry (string name, string file, string? icon, string? categories, string? comment) {
    var quoted = "\"" + file.replace ("\\", "\\\\\\\\").replace ("\"", "\\\\\"").replace ("`", "\\\\`").replace ("$", "\\\\$") + "\"";
    var b = new StringBuilder ("[Desktop Entry]\nType=Application\n");
    b.append ("Name=").append (one_line (name)).append ("\n");
    if (comment != null && comment.strip ().length > 0) b.append ("Comment=").append (one_line (comment)).append ("\n");
    b.append ("Exec=").append (quoted).append (" %U\n");
    b.append ("TryExec=").append (one_line (file)).append ("\n");
    if (icon != null) b.append ("Icon=").append (one_line (icon)).append ("\n");
    b.append ("Categories=").append (categories == null || categories.strip ().length == 0 ? "Utility;" : one_line (categories)).append ("\n");
    b.append ("X-CrimsonBanner-AppImage=true\n");
    return b.str;
}

/// A name safe for a file: letters, digits and ._+- kept, anything else a dash; "app" when nothing is left.
public string safe_name (string s) {
    try {
        var clean = new Regex ("[^\\w.+-]+").replace (s, -1, 0, "-");
        // trimmed of dashes and dots at either end
        int a = 0, z = clean.length;
        while (a < z && (clean[a] == '-' || clean[a] == '.')) a++;
        while (z > a && (clean[z - 1] == '-' || clean[z - 1] == '.')) z--;
        clean = clean.substring (a, z - a);
        if (clean.length == 0) return "app";
        return clean.length > 80 ? clean.substring (0, 80) : clean;
    } catch (RegexError e) { return "app"; }
}

// ── what's installed ──

/// An AppImage Software installed (or was given).
public class Record : Object {
    public string id = "";
    public string name = "";
    public string file = "";
    public string? version;
    public string? github;           // owner/repo, for updates
    public string? origin;           // "appimagehub", "crimson-banner" or "file"
    public string? desktop;
    public string? icon;
    public string installed = "";    // when, as ISO 8601
}

/// The records in appimages.json (System.Text.Json's names, as the shell wrote them).
public GenericArray<Record> load_records (string? path = null) {
    var list = new GenericArray<Record> ();
    try {
        var p = new Json.Parser ();
        p.load_from_file (path ?? appimage_records_path ());
        var root = p.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.ARRAY) return list;
        root.get_array ().foreach_element ((a, i, n) => {
            if (n.get_node_type () != Json.NodeType.OBJECT) return;
            var o = n.get_object ();
            var r = new Record ();
            r.id = member_text (o, "Id") ?? "";
            r.name = member_text (o, "Name") ?? "";
            r.file = member_text (o, "File") ?? "";
            r.version = member_text (o, "Version");
            r.github = member_text (o, "GitHub");
            r.origin = member_text (o, "Source");
            r.desktop = member_text (o, "Desktop");
            r.icon = member_text (o, "Icon");
            r.installed = member_text (o, "Installed") ?? "";
            if (r.file.length > 0) list.add (r);
        });
    } catch (Error e) { }
    return list;
}

private void put (Json.Builder b, string key, string? v) {
    b.set_member_name (key);
    if (v == null) b.add_null_value (); else b.add_string_value (v);
}

public void save_records (GenericArray<Record> list, string? path = null) throws Error {
    var b = new Json.Builder ();
    b.begin_array ();
    foreach (var r in list) {
        b.begin_object ();
        put (b, "Id", r.id); put (b, "Name", r.name); put (b, "File", r.file); put (b, "Version", r.version);
        put (b, "GitHub", r.github); put (b, "Source", r.origin); put (b, "Desktop", r.desktop); put (b, "Icon", r.icon);
        put (b, "Installed", r.installed);
        b.end_object ();
    }
    b.end_array ();
    var g = new Json.Generator ();
    g.pretty = true;
    g.root = b.get_root ();
    var file = path ?? appimage_records_path ();
    DirUtils.create_with_parents (Path.get_dirname (file), 0700);
    FileUtils.set_contents (file, g.to_data (null));     // written to a new file and moved into place
}

/// Installed ones whose file is still there (a file deleted by hand drops out).
public GenericArray<Record> installed_records (string? path = null) {
    var all = load_records (path);
    var here = new GenericArray<Record> ();
    foreach (var r in all) if (FileUtils.test (r.file, FileTest.EXISTS)) here.add (r);
    return here;
}

/// Keeps a record, in place of one with the same id or file.
public void keep_record (Record rec, string? path = null) throws Error {
    var list = new GenericArray<Record> ();
    foreach (var r in load_records (path)) if (r.id != rec.id && r.file != rec.file) list.add (r);
    list.add (rec);
    save_records (list, path);
}

}

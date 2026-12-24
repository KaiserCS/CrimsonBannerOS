// SPDX-License-Identifier: GPL-3.0-or-later
// Wallpapers' model: searching two indexes that need no account, Wallhaven (wallpapers at full resolution; only
// "safe for work" results are ever asked for) and Openverse (Creative Commons and public-domain photos, their credits
// kept beside them), what a result is, where it's saved (~/Pictures/Wallpapers), the recent searches, and the
// pictures in a folder.
namespace Utility {

public const string[] WALL_SOURCES = { "wallhaven", "openverse" };
public const string[] WALL_IMAGE_EXT = { ".jpg", ".jpeg", ".png", ".bmp", ".webp", ".gif" };

public string wall_source_name (string id) { return id == "openverse" ? "Openverse (Creative Commons)" : "Wallhaven"; }

/// One wallpaper found online.
public class WallResult : Object {
    public string source = "";
    public string id = "";
    public string title = "";
    public string thumb_url = "";
    public string full_url = "";
    public int width;
    public int height;
    public string page_url = "";
    public string? creator;
    public string? licence;
    public string? file_type;

    public string resolution { owned get { return width > 0 && height > 0 ? "%d × %d".printf (width, height) : ""; } }

    public string quality {
        owned get {
            if (width >= 3840) return "4K";
            if (width >= 2560) return "QHD";
            if (width >= 1920) return "Full HD";
            return width > 0 ? "HD" : "";
        }
    }
}

/// A page of results, or what went wrong.
public class WallPage : Object {
    public GenericArray<WallResult> items = new GenericArray<WallResult> ();
    public int page = 1;
    public int last_page = 1;
    public int total;
    public string? seed;
    public string? error;
}

/// What to search for.
public class WallQuery : Object {
    public string text = "";
    public string source = "wallhaven";
    public string sort = "relevance";        // relevance, top, latest, random, views
    public int min_width = 1920;
    public int min_height = 1080;
    public bool general = true;
    public bool anime;
    public bool people;
    public string? colour;                   // Wallhaven's palette, without '#'
    public int page = 1;
    public string? seed;

    public WallQuery next_page (WallPage got) {
        var q = new WallQuery ();
        q.text = text; q.source = source; q.sort = sort; q.min_width = min_width; q.min_height = min_height;
        q.general = general; q.anime = anime; q.people = people; q.colour = colour;
        q.page = got.page + 1;
        q.seed = got.seed;
        return q;
    }
}

/// Wallhaven's colours (its search takes exactly these).
public const string[] WALL_PALETTE = { "660000", "cc0000", "ea4c88", "993399", "333399", "0066cc", "66cccc", "77cc33", "336600",
                                       "cccc33", "ffcc33", "ff6600", "996633", "000000", "999999", "ffffff" };

public string wallhaven_url (WallQuery q) {
    string sort;
    switch (q.sort) {
    case "top": sort = "toplist"; break;
    case "latest": sort = "date_added"; break;
    case "random": sort = "random"; break;
    case "views": sort = "views"; break;
    default: sort = q.text.strip () == "" ? "toplist" : "relevance"; break;
    }
    var cats = "%d%d%d".printf (q.general ? 1 : 0, q.anime ? 1 : 0, q.people ? 1 : 0);
    if (cats == "000") cats = "100";
    var u = new StringBuilder ("https://wallhaven.cc/api/v1/search?purity=100");     // 100: safe for work only
    u.append ("&categories=" + cats);
    u.append ("&sorting=%s&order=desc".printf (sort));
    if (sort == "toplist") u.append ("&topRange=1y");
    if (q.min_width > 0 && q.min_height > 0) u.append ("&atleast=%dx%d".printf (q.min_width, q.min_height));
    u.append ("&ratios=landscape");
    if (q.text.strip () != "") u.append ("&q=" + Uri.escape_string (q.text.strip (), null, false));
    if (q.colour != null && q.colour != "") u.append ("&colors=" + q.colour.replace ("#", ""));
    if (q.seed != null && q.seed != "") u.append ("&seed=" + Uri.escape_string (q.seed, null, false));
    u.append ("&page=%d".printf (int.max (1, q.page)));
    return u.str;
}

public string openverse_url (WallQuery q) {
    var text = q.text.strip () == "" ? "landscape" : q.text.strip ();
    return "https://api.openverse.org/v1/images/?q=%s&aspect_ratio=wide&size=large&mature=false&page_size=24&page=%d".printf (
        Uri.escape_string (text, null, false), int.max (1, q.page));
}

private string? jstr (Json.Object o, string name) {
    if (!o.has_member (name)) return null;
    var n = o.get_member (name);
    return n.get_value_type () == typeof (string) ? n.get_string () : null;
}

private int jint (Json.Object o, string name) {
    if (!o.has_member (name)) return 0;
    var n = o.get_member (name);
    if (n.get_node_type () != Json.NodeType.VALUE) return 0;
    if (n.get_value_type () == typeof (int64)) return (int) n.get_int ();
    if (n.get_value_type () == typeof (string)) return int.parse (n.get_string ());
    return 0;
}

private Json.Object? parse_object (string json, out string? problem) {
    problem = null;
    var p = new Json.Parser ();
    try { p.load_from_data (json); } catch (Error e) { problem = "The wallpaper index answered with something unreadable."; return null; }
    var root = p.get_root ();
    if (root == null || root.get_node_type () != Json.NodeType.OBJECT) { problem = "The wallpaper index answered with something unreadable."; return null; }
    return root.get_object ();
}

public WallPage parse_wallhaven (string json, int asked_page) {
    var page = new WallPage ();
    page.page = asked_page;
    page.last_page = asked_page;
    string? problem;
    var root = parse_object (json, out problem);
    if (root == null) { page.error = problem; return page; }
    if (root.has_member ("data") && root.get_member ("data").get_node_type () == Json.NodeType.ARRAY) {
        foreach (var n in root.get_array_member ("data").get_elements ()) {
            if (n.get_node_type () != Json.NodeType.OBJECT) continue;
            var d = n.get_object ();
            var purity = jstr (d, "purity");
            if (purity != null && purity != "sfw") continue;                    // belt and braces
            string thumb = "";
            if (d.has_member ("thumbs") && d.get_member ("thumbs").get_node_type () == Json.NodeType.OBJECT) {
                var t = d.get_object_member ("thumbs");
                thumb = jstr (t, "large") ?? jstr (t, "small") ?? "";
            }
            var full = jstr (d, "path");
            if (full == null || thumb == "") continue;
            var r = new WallResult ();
            r.source = "wallhaven";
            r.id = jstr (d, "id") ?? full;
            var cat = jstr (d, "category") ?? "";
            r.title = cat == "" ? "Wallpaper" : cat.substring (0, 1).up () + cat.substring (1) + " wallpaper";
            r.thumb_url = thumb;
            r.full_url = full;
            r.width = jint (d, "dimension_x");
            r.height = jint (d, "dimension_y");
            r.page_url = jstr (d, "url") ?? "https://wallhaven.cc";
            r.file_type = jstr (d, "file_type");
            page.items.add (r);
        }
    }
    if (root.has_member ("meta") && root.get_member ("meta").get_node_type () == Json.NodeType.OBJECT) {
        var m = root.get_object_member ("meta");
        page.page = jint (m, "current_page") > 0 ? jint (m, "current_page") : asked_page;
        page.last_page = jint (m, "last_page") > 0 ? jint (m, "last_page") : page.page;
        page.total = jint (m, "total");
        page.seed = jstr (m, "seed");
    } else page.total = page.items.length;
    return page;
}

public WallPage parse_openverse (string json, int asked_page, int min_width, int min_height) {
    var page = new WallPage ();
    page.page = asked_page;
    page.last_page = asked_page;
    string? problem;
    var root = parse_object (json, out problem);
    if (root == null) { page.error = problem; return page; }
    if (root.has_member ("results") && root.get_member ("results").get_node_type () == Json.NodeType.ARRAY) {
        foreach (var n in root.get_array_member ("results").get_elements ()) {
            if (n.get_node_type () != Json.NodeType.OBJECT) continue;
            var d = n.get_object ();
            int w = jint (d, "width"), h = jint (d, "height");
            if (w > 0 && h > 0 && (w < int.min (min_width, 1600) || h < int.min (min_height, 900))) continue;   // too small for a screen
            var full = jstr (d, "url");
            if (full == null) continue;
            var r = new WallResult ();
            r.source = "openverse";
            r.id = jstr (d, "id") ?? full;
            r.title = jstr (d, "title") ?? "Photo";
            r.thumb_url = jstr (d, "thumbnail") ?? full;
            r.full_url = full;
            r.width = w;
            r.height = h;
            r.page_url = jstr (d, "foreign_landing_url") ?? "https://openverse.org";
            r.creator = jstr (d, "creator");
            var l = jstr (d, "license");
            if (l != null) {
                var v = jstr (d, "license_version");
                var text = "CC " + l.up () + (v != null ? " " + v : "");
                r.licence = text.replace ("CC PDM", "Public domain").replace ("CC CC0", "CC0");
            }
            page.items.add (r);
        }
    }
    if (jint (root, "page") > 0) page.page = jint (root, "page");
    if (jint (root, "page_count") > 0) page.last_page = jint (root, "page_count");
    page.total = jint (root, "result_count");
    return page;
}

public string wall_save_folder () {
    var pictures = Environment.get_user_special_dir (UserDirectory.PICTURES) ?? Path.build_filename (Environment.get_home_dir (), "Pictures");
    return Path.build_filename (pictures, "Wallpapers");
}

/// Where a result is (or would be) saved: its index and id, made safe, with the picture's own extension.
public string wall_local_path (WallResult r, string folder) {
    string? ext = null;
    if (r.file_type == "image/png") ext = ".png";
    else if (r.file_type == "image/webp") ext = ".webp";
    if (ext == null) {
        var path = r.full_url;
        int q = path.index_of_char ('?');
        if (q >= 0) path = path.substring (0, q);
        int dot = path.last_index_of_char ('.');
        int slash = path.last_index_of_char ('/');
        var e = dot > slash && dot >= 0 ? path.substring (dot).down () : "";
        ext = e == ".jpg" || e == ".jpeg" || e == ".png" || e == ".webp" ? e : ".jpg";
    }
    var safe = new StringBuilder ();
    int i = 0;
    unichar c;
    while (r.id.get_next_char (ref i, out c) && safe.len < 40) if (c.isalnum ()) safe.append_unichar (c);
    return Path.build_filename (folder, "%s-%s%s".printf (r.source, safe.str, ext));
}

/// The line kept in credits.txt for an Openverse picture.
public string wall_credit (WallResult r, string file) {
    return "%s — “%s” by %s, %s, %s\n".printf (Path.get_basename (file), r.title, r.creator ?? "unknown", r.licence ?? "see source", r.page_url);
}

/// The credits kept in a folder's credits.txt (wall_credit's lines), by the picture's file name.
public HashTable<string, string> wall_credits_in (string folder) {
    var t = new HashTable<string, string> (str_hash, str_equal);
    string text;
    try { FileUtils.get_contents (Path.build_filename (folder, "credits.txt"), out text); } catch (Error e) { return t; }
    if (!text.validate ()) return t;
    foreach (var line in text.split ("\n")) {
        int i = line.index_of (" — ");
        if (i > 0) t.insert (line.substring (0, i), line.substring (i + " — ".length).strip ());
    }
    return t;
}

/// A credit without its web address, to show under the picture.
public string wall_credit_short (string credit) {
    int i = credit.last_index_of (", http");
    return i > 0 ? credit.substring (0, i) : credit;
}

/// The recent searches with `query` first (once, in any case), twelve at most.
public string[] wall_remember (string[] recent, string query) {
    var q = query.strip ();
    if (q == "") return recent;
    string[] list = { q };
    foreach (var r in recent) if (r.down () != q.down () && list.length < 12) list += r;
    return list;
}

/// The pictures in a folder, by name, at most `max`.
public string[] wall_images_in (string folder, int max = 300) {
    var names = new GenericArray<string> ();
    try {
        var d = Dir.open (folder);
        string? n;
        while ((n = d.read_name ()) != null) {
            var lower = n.down ();
            foreach (var e in WALL_IMAGE_EXT) if (lower.has_suffix (e)) { names.add (n); break; }
        }
    } catch (Error e) { }
    names.sort ((a, b) => a.collate (b));
    string[] list = {};
    for (int i = 0; i < names.length && i < max; i++) list += Path.build_filename (folder, names[i]);
    return list;
}

}

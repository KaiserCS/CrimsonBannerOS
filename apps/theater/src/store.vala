// SPDX-License-Identifier: GPL-3.0-or-later
// What Theater Mode keeps, in ~/.config/redstaros/theater.json: the folders it looks in, the sites on the wall, and how
// large pages are shown. Where each film was left is Video's own note of it (~/.config/redstaros/video.json), so one
// begun at the desk carries on from the couch, and the other way round. The directory of sites to add comes with the
// program (data/sites.json). No GTK.
namespace Theater {

/// The enamel a site's key is made of until its own picture is known: the desktop's tag colours, by name.
public const string[] ENAMELS = { "blue", "teal", "green", "amber", "orange", "rose", "violet" };

public class Site : Object {
    public string title = "";
    public string url = "";
    public string about = "";       // the directory's
    public string by = "";
    public string colour = "";

    public Site (string title, string url, string colour = "") {
        this.title = title;
        this.url = url;
        this.colour = colour != "" ? colour : ENAMELS[site_host (url).hash () % ENAMELS.length];
    }
}

public class SiteGroup : Object {
    public string title = "";
    public GenericArray<Site> sites = new GenericArray<Site> ();
}

/// A web address's host, without its "www.": what's shown for a site, and what its picture is kept by.
public string site_host (string url) {
    try {
        var h = (Uri.parse (url, UriFlags.NONE).get_host () ?? "").down ();
        return h.has_prefix ("www.") ? h.substring (4) : h;
    } catch (Error e) { return ""; }
}

/// Whether an address can go on the wall or be opened from it: a web page and nothing else.
public bool web_address (string url) {
    var scheme = Uri.parse_scheme (url);
    return scheme != null && (scheme.down () == "https" || scheme.down () == "http") && site_host (url) != "";
}

/// The same page, whether or not its address ends in a slash.
public bool same_page (string a, string b) {
    return a == b || a == b + "/" || a + "/" == b;
}

public GenericArray<SiteGroup> read_directory (string json) throws Error {
    var groups = new GenericArray<SiteGroup> ();
    var p = new Json.Parser ();
    p.load_from_data (json);
    foreach (var gn in p.get_root ().get_array ().get_elements ()) {
        var go = gn.get_object ();
        var g = new SiteGroup ();
        g.title = go.get_string_member ("group");
        foreach (var sn in go.get_array_member ("sites").get_elements ()) {
            var o = sn.get_object ();
            var s = new Site (o.get_string_member ("title"), o.get_string_member ("url"), o.get_string_member ("colour"));
            s.about = o.get_string_member ("about");
            s.by = o.get_string_member ("by");
            g.sites.add (s);
        }
        groups.add (g);
    }
    return groups;
}

public class Choices : Object {
    public const double[] PAGE_SIZES = { 1.0, 1.25, 1.5, 1.75, 2.0 };

    public string file;
    public bool keep = true;                    // false for the samples: nothing is written
    public string[] video_folders = {};         // besides the person's Videos folder
    public GenericArray<Site> sites = new GenericArray<Site> ();
    public double page_size = 1.5;
    /// On web pages the arrows move a cursor; else they go from link to link.
    public bool cursor = true;
    /// Sites on the wall are asked for their pictures.
    public bool site_pictures = true;
    public signal void added ();

    public Choices (string? file = null) {
        this.file = file ?? Path.build_filename (Utility.config_dir (), "theater.json");
    }

    /// The wall before anyone has changed it.
    public void start_wall (GenericArray<SiteGroup> directory) {
        foreach (var name in new string[] { "Internet Archive", "Means TV", "PeerTube", "Blender Films", "NASA+", "SomaFM", "Wikipedia" })
            foreach (var g in directory) foreach (var s in g.sites) if (s.title == name) sites.add (s);
    }

    /// False when there's no file yet, or it can't be read.
    public bool load () {
        try {
            var p = new Json.Parser ();
            p.load_from_file (file);
            var r = p.get_root ();
            if (r == null || r.get_node_type () != Json.NodeType.OBJECT) return false;
            var o = r.get_object ();
            string[] folders = {};
            foreach (var n in list (o, "folders")) if (n.get_value_type () == typeof (string)) folders += n.get_string ();
            video_folders = folders;
            foreach (var n in list (o, "sites")) {
                if (n.get_node_type () != Json.NodeType.OBJECT) continue;
                var so = n.get_object ();
                var url = so.get_string_member_with_default ("url", "");
                if (!web_address (url)) continue;
                var colour = so.get_string_member_with_default ("colour", "");
                sites.add (new Site (so.get_string_member_with_default ("title", site_host (url)), url, colour in ENAMELS ? colour : ""));
            }
            page_size = o.get_double_member_with_default ("page_size", 1.5).clamp (PAGE_SIZES[0], PAGE_SIZES[PAGE_SIZES.length - 1]);
            cursor = o.get_boolean_member_with_default ("cursor", true);
            site_pictures = o.get_boolean_member_with_default ("site_pictures", true);
            return true;
        } catch (Error e) { return false; }
    }

    private static List<unowned Json.Node> list (Json.Object o, string name) {
        var n = o.has_member (name) ? o.get_member (name) : null;
        if (n == null || n.get_node_type () != Json.NodeType.ARRAY) return new List<unowned Json.Node> ();
        return n.get_array ().get_elements ();
    }

    public bool save () {
        if (!keep) return true;
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("folders");
        b.begin_array ();
        foreach (var f in video_folders) b.add_string_value (f);
        b.end_array ();
        b.set_member_name ("sites");
        b.begin_array ();
        foreach (var s in sites) {
            b.begin_object ();
            b.set_member_name ("title"); b.add_string_value (s.title);
            b.set_member_name ("url"); b.add_string_value (s.url);
            b.set_member_name ("colour"); b.add_string_value (s.colour);
            b.end_object ();
        }
        b.end_array ();
        b.set_member_name ("page_size"); b.add_double_value (page_size);
        b.set_member_name ("cursor"); b.add_boolean_value (cursor);
        b.set_member_name ("site_pictures"); b.add_boolean_value (site_pictures);
        b.end_object ();
        var g = new Json.Generator ();
        g.root = b.get_root ();
        g.pretty = true;
        try { return FileUtils.set_contents (file, g.to_data (null)); }
        catch (Error e) { warning ("theater: couldn't save %s: %s", file, e.message); return false; }
    }

    public Site? on_wall (string url) {
        foreach (var s in sites) if (same_page (s.url, url)) return s;
        return null;
    }

    /// Adds a site at the end of the wall, or takes it off when it's there; true when it's there now.
    public bool toggle (Site site) {
        var had = on_wall (site.url);
        if (had != null) sites.remove (had); else sites.add (site);
        save ();
        if (had == null) added ();
        return had == null;
    }

    public void move_first (Site site) {
        if (!sites.remove (site)) return;
        sites.insert (0, site);
        save ();
    }

    /// The Videos folder and the ones added, each once.
    public string[] folders () {
        string[] all = { home_folder (UserDirectory.VIDEOS, "Videos") };
        foreach (var f in video_folders) if (!(f in all)) all += f;
        return all;
    }
}

/// The person's Videos or Pictures folder, as the system knows it. (An unset one is given as the home folder itself.)
public string home_folder (UserDirectory which, string fallback) {
    var d = Environment.get_user_special_dir (which);
    return d != null && d != Environment.get_home_dir () ? d : Path.build_filename (Environment.get_home_dir (), fallback);
}

// ── opening at sign-in ──

private string autostart_file () {
    return Path.build_filename (Environment.get_user_config_dir (), "autostart", "crimson-theater.desktop");
}

public bool opens_at_sign_in () { return FileUtils.test (autostart_file (), FileTest.IS_REGULAR); }

/// The standard way a program starts with the desktop, which Settings → Apps → Startup lists too.
public void open_at_sign_in (bool on) throws Error {
    var file = autostart_file ();
    if (!on) { FileUtils.unlink (file); return; }
    DirUtils.create_with_parents (Path.get_dirname (file), 0700);
    FileUtils.set_contents (file, "[Desktop Entry]\nType=Application\nName=Theater Mode\nExec=crimson-theater\nIcon=crimson-theater\n");
}

}

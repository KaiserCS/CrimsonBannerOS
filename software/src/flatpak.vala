// SPDX-License-Identifier: GPL-3.0-or-later
// Flatpak, through its own command (flatpak), and what Flathub offers, from the AppStream data flatpak keeps on disk
// (no web API). New programs go into your own installation (--user), which needs no administrator password;
// programs already installed system-wide are updated and removed where they are (polkit asks then). Each
// program keeps its stated licence: the window lists free software first.
namespace Software {

public const string FLATHUB = "flathub";
public const string FLATHUB_REPO = "https://dl.flathub.org/repo/flathub.flatpakrepo";

/// flatpak's name for this computer's processor.
public string flatpak_arch () {
    var m = Posix.utsname ().machine;
    return m == "aarch64" || m == "arm64" ? "aarch64" : m;
}

public string flatpak_user_dir () {
    return Path.build_filename (Environment.get_user_data_dir (), "flatpak");
}

public const string FLATPAK_SYSTEM_DIR = "/var/lib/flatpak";

private bool has_lang (Xml.Node* n) { return n->get_prop ("lang") != null; }

private Xml.Node* child (Xml.Node* n, string name, bool plain = true) {
    for (Xml.Node* c = n->children; c != null; c = c->next)
        if (c->type == Xml.ElementType.ELEMENT_NODE && c->name == name && (!plain || !has_lang (c))) return c;
    return null;
}

private string? child_text (Xml.Node* n, string name) {
    var c = child (n, name);
    return c == null ? null : c->get_content ().strip ();
}

private string squash (string s) {
    var b = new StringBuilder ();
    foreach (var w in s.split_set (" \t\n\r")) if (w.length > 0) { if (b.len > 0) b.append_c (' '); b.append (w); }
    return b.str;
}

/// AppStream's description markup (p, ul/ol li) as plain text.
public string description_text (Xml.Node* d) {
    if (d == null) return "";
    var b = new StringBuilder ();
    for (Xml.Node* e = d->children; e != null; e = e->next) {
        if (e->type != Xml.ElementType.ELEMENT_NODE || has_lang (e)) continue;
        if (e->name == "p") b.append (squash (e->get_content ())).append ("\n\n");
        else if (e->name == "ul" || e->name == "ol") {
            for (Xml.Node* li = e->children; li != null; li = li->next)
                if (li->type == Xml.ElementType.ELEMENT_NODE && li->name == "li" && !has_lang (li)) b.append ("• ").append (squash (li->get_content ())).append ("\n");
            b.append ("\n");
        }
    }
    return b.str.strip ();
}

/// AppStream's screenshots: the default one first, each as its source image (else its largest), at most six.
public void appstream_screenshots (Xml.Node* component, GenericArray<string> into) {
    var shots = child (component, "screenshots", false);
    if (shots == null) return;
    for (int pass = 0; pass < 2; pass++)
        for (Xml.Node* s = shots->children; s != null; s = s->next) {
            if (s->type != Xml.ElementType.ELEMENT_NODE || s->name != "screenshot") continue;
            bool is_default = s->get_prop ("type") == "default";
            if ((pass == 0) != is_default) continue;
            string? source = null, largest = null;
            int width = -1;
            for (Xml.Node* img = s->children; img != null; img = img->next) {
                if (img->type != Xml.ElementType.ELEMENT_NODE || img->name != "image") continue;
                var url = img->get_content ().strip ();
                if (img->get_prop ("type") == "source") source = url;
                int w = int.parse (img->get_prop ("width") ?? "0");
                if (w > width) { width = w; largest = url; }
            }
            var pick = source ?? largest;
            if (pick != null && pick.has_prefix ("https://") && into.length < 6) into.add (pick);
        }
}

// libxml borrows the stream for the lifetime of parse_appstream. Report I/O
// failures separately from EOF so a damaged catalogue never yields a partial list.
private int read_catalogue (void* context, char[] buffer, int length) {
    unowned uint8[] bytes = (uint8[]) buffer;
    bytes.length = length;
    try { return (int) ((InputStream) context).read (bytes); }
    catch (IOError e) { return -1; }
}

private InputStream open_catalogue (string path) throws Error {
    var file = File.new_for_path (path).read ();
    if (path.has_suffix (".gz"))
        return new ConverterInputStream (file, new ZlibDecompressor (ZlibCompressorFormat.GZIP));
    return file;
}

/// AppStream's components → programs: only applications, each with its licence. icons: the folder of its cached
/// icons (64x64/, 128x128/…). A Flatpak remote's components carry a flatpak bundle; Arch's (archlinux-appstream-data,
/// arch_repo set) carry the package's name instead, and become Arch's programs.
public GenericArray<Item> parse_appstream (InputStream input, string? icons, string remote, string? arch_repo = null) {
    var list = new GenericArray<Item> ();
    // Expand only one direct child at a time. The reader frees its subtree
    // on advance, after the item has copied the fields it needs.
    var reader = new Xml.TextReader.for_io (read_catalogue, () => 0, input, "catalogue.xml", null,
        (int) (Xml.ParserOption.NONET | Xml.ParserOption.NOERROR | Xml.ParserOption.NOWARNING));
    if (reader == null) return list;
    int status;
    for (status = reader.read (); status == 1; status = reader.depth () == 1 ? reader.next () : reader.read ()) {
        if (reader.depth () != 1 || reader.node_type () != Xml.ReaderType.ELEMENT || reader.const_local_name () != "component") continue;
        Xml.Node* c = reader.expand ();
        if (c == null) return new GenericArray<Item> ();
        var type = c->get_prop ("type");
        if (type != "desktop-application" && type != "desktop") continue;
        var id = child_text (c, "id");
        var name = child_text (c, "name");
        string? bundle = null;
        for (Xml.Node* b = c->children; b != null; b = b->next)
            if (b->type == Xml.ElementType.ELEMENT_NODE && b->name == "bundle" && b->get_prop ("type") == "flatpak") { bundle = b->get_content ().strip (); break; }
        var pkgname = arch_repo != null ? child_text (c, "pkgname") : null;
        if (id == null || id.length == 0 || name == null || name.length == 0 || (bundle == null && pkgname == null)) continue;
        var licence = child_text (c, "project_license");        // judged by the window: free first, the rest marked
        // the app id is the bundle's second part (app/org.example.App/x86_64/stable)
        var parts = (bundle ?? "").split ("/");
        var app_id = parts.length >= 2 ? parts[1] : id;
        if (app_id.has_suffix (".desktop")) app_id = app_id.substring (0, app_id.length - 8);
        var item = new Item ();
        item.source = bundle != null ? Source.FLATPAK : Source.ARCH;
        item.id = bundle != null ? app_id : pkgname;
        item.app_id = app_id;
        if (bundle == null) item.repository = arch_repo;
        item.name = name;
        item.summary = child_text (c, "summary") ?? "";
        item.description = description_text (child (c, "description"));
        item.license = licence;
        var dev = child (c, "developer", false);
        item.developer = dev != null && child_text (dev, "name") != null ? child_text (dev, "name") : child_text (c, "developer_name");
        for (Xml.Node* u = c->children; u != null; u = u->next)
            if (u->type == Xml.ElementType.ELEMENT_NODE && u->name == "url" && u->get_prop ("type") == "homepage") { item.homepage = u->get_content ().strip (); break; }
        var releases = child (c, "releases", false);
        if (releases != null) {
            var first = child (releases, "release", false);
            if (first != null) item.version = first->get_prop ("version");
        }
        if (icons != null) {
            // the largest cached icon that's there
            int best = -1;
            for (Xml.Node* ic = c->children; ic != null; ic = ic->next) {
                if (ic->type != Xml.ElementType.ELEMENT_NODE || ic->name != "icon" || ic->get_prop ("type") != "cached") continue;
                int w = int.parse (ic->get_prop ("width") ?? "64");
                if (w == 0) w = 64;
                var path = Path.build_filename (icons, "%dx%d".printf (w, w), ic->get_content ().strip ());
                if (w > best && FileUtils.test (path, FileTest.EXISTS)) { best = w; item.icon_path = path; }
            }
        }
        var cats = child (c, "categories", false);
        for (Xml.Node* k = cats == null ? null : cats->children; k != null; k = k->next)
            if (k->type == Xml.ElementType.ELEMENT_NODE && k->name == "category") item.categories.add (k->get_content ().strip ());
        appstream_screenshots (c, item.screenshots);
        if (bundle != null) {
            var m = new Method (Method.FLATPAK);
            m.remote = remote;
            m.ref_name = app_id;
            item.methods.add (m);
        } else {
            var m = new Method (Method.ARCH);
            m.package = pkgname;
            item.methods.add (m);
        }
        list.add (item);
    }
    if (status < 0) return new GenericArray<Item> ();
    return list;
}

/// The free programs in a remote's catalogue, from whichever installation has it (yours first), by name.
public GenericArray<Item> flathub_catalogue (string remote = FLATHUB) {
    var by_id = new HashTable<string, Item> (str_hash, str_equal);
    var all = new GenericArray<Item> ();
    foreach (var root in new string[] { flatpak_user_dir (), FLATPAK_SYSTEM_DIR }) {
        var dir = Path.build_filename (root, "appstream", remote, flatpak_arch (), "active");
        var gz = Path.build_filename (dir, "appstream.xml.gz");
        InputStream input;
        try { input = open_catalogue (FileUtils.test (gz, FileTest.EXISTS) ? gz : Path.build_filename (dir, "appstream.xml")); }
        catch (Error e) { continue; }
        foreach (var item in parse_appstream (input, Path.build_filename (dir, "icons"), remote))
            if (!by_id.contains (item.id)) { by_id.insert (item.id, item); all.add (item); }
    }
    all.sort ((a, b) => a.name.casefold ().collate (b.name.casefold ()));
    return all;
}

/// Arch's programs, from archlinux-appstream-data (its AppStream catalogue of the repositories' desktop programs,
/// with icons and screenshots): /usr/share/swcatalog, or /usr/share/app-info before 2023. Empty when it isn't
/// installed. root: for the tests.
public GenericArray<Item> arch_appstream (string? root = null) {
    var all = new GenericArray<Item> ();
    foreach (var base_ in root != null ? new string[] { root } : new string[] { "/usr/share/swcatalog", "/usr/share/app-info" }) {
        var xmls = Path.build_filename (base_, base_.has_suffix ("app-info") ? "xmls" : "xml");
        Dir d;
        try { d = Dir.open (xmls); } catch (FileError e) { continue; }
        string? f;
        while ((f = d.read_name ()) != null) {
            if (!f.has_suffix (".xml.gz") && !f.has_suffix (".xml")) continue;
            var repo = f.substring (0, f.index_of ("."));
            InputStream input;
            try { input = open_catalogue (Path.build_filename (xmls, f)); }
            catch (Error e) { continue; }
            var icons = Path.build_filename (base_, "icons", "archlinux-arch-" + repo);
            foreach (var item in parse_appstream (input, icons, "arch", repo)) all.add (item);
        }
        if (all.length > 0) break;
    }
    return all;
}

/// An installed Flatpak, as `flatpak list` gives it.
public class FlatpakInstalled : Object {
    public string id;
    public string name;
    public string version;
    public string branch;
    public string installation;      // user or system
    public string origin;
}

/// `flatpak list --app --columns=application,name,version,branch,installation,origin` → its rows.
public GenericArray<FlatpakInstalled> parse_flatpak_list (string output) {
    var rows = new GenericArray<FlatpakInstalled> ();
    foreach (var l in output.split ("\n")) {
        var c = l.split ("\t");
        if (c.length < 6 || !c[0].contains (".")) continue;
        var r = new FlatpakInstalled ();
        r.id = c[0].strip (); r.name = c[1].strip (); r.version = c[2].strip ();
        r.branch = c[3].strip (); r.installation = c[4].strip (); r.origin = c[5].strip ();
        rows.add (r);
    }
    return rows;
}

}

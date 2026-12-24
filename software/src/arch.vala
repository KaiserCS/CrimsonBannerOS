// SPDX-License-Identifier: GPL-3.0-or-later
// Arch Linux's own repositories and the AUR (the Arch User Repository: build scripts its users share, which nobody
// reviews): their packages as Software's items, read from `pacman -Si` and from the AUR's web interface (rpc/v5), with
// their licences turned into SPDX expressions so the free-software rule can judge them. Also what a build script
// needs (.SRCINFO) and pacman's lists of what's installed.
namespace Software {

public const string AUR_SITE = "https://aur.archlinux.org";

// Arch's older licence names (the AUR still uses them), and the shortest free reading of each. "GPL" meant any
// version (common-licenses/GPL); Perl's licence is GPL or Artistic, the package's choice.
private const string[] ARCH_NAMES = {
    "gpl", "GPL-2.0-or-later", "gpl1", "GPL-1.0-or-later", "gpl2", "GPL-2.0-only", "gplv2", "GPL-2.0-only",
    "gpl3", "GPL-3.0-only", "gplv3", "GPL-3.0-only", "lgpl", "LGPL-2.1-or-later", "lgpl2", "LGPL-2.0-only",
    "lgpl2.1", "LGPL-2.1-only", "lgpl3", "LGPL-3.0-only", "agpl", "AGPL-3.0-only", "agpl3", "AGPL-3.0-only",
    "fdl", "GFDL-1.3-or-later", "gfdl", "GFDL-1.3-or-later", "fdl1.2", "GFDL-1.2-only", "fdl1.3", "GFDL-1.3-only",
    "apache", "Apache-2.0", "apache2", "Apache-2.0", "mpl", "MPL-1.1", "mpl2", "MPL-2.0", "bsd", "BSD-3-Clause",
    "zlib", "Zlib", "psf", "PSF-2.0", "python", "PSF-2.0", "boost", "BSL-1.0", "php", "PHP-3.01", "cddl", "CDDL-1.0",
    "cpl", "CPL-1.0", "epl", "EPL-1.0", "rubylicense", "Ruby", "w3c", "W3C", "cc0", "CC0-1.0", "ofl", "OFL-1.1",
    "perlartistic", "GPL-1.0-or-later OR Artistic-1.0-Perl", "artistic2.0", "Artistic-2.0",
    "public domain", "LicenseRef-public-domain", "publicdomain", "LicenseRef-public-domain",
    "public-domain", "LicenseRef-public-domain", "unlicense", "Unlicense", "isc", "ISC", "mit", "MIT"
};

/// One licence name as SPDX: an older name translated, "custom:X" read as X when X is a name it knows (a custom
/// licence otherwise, which isn't counted as free), anything else passed on as it is.
private string arch_one (string raw) {
    var name = raw.strip ();
    var low = name.down ();
    for (int i = 0; i + 1 < ARCH_NAMES.length; i += 2) if (ARCH_NAMES[i] == low) return ARCH_NAMES[i + 1];
    if (low.has_prefix ("custom:")) {
        var inner = name.substring (7).strip ();
        var ilow = inner.down ();
        for (int i = 0; i + 1 < ARCH_NAMES.length; i += 2) if (ARCH_NAMES[i] == ilow) return ARCH_NAMES[i + 1];
        return "LicenseRef-custom";
    }
    if (low == "custom" || low == "unknown" || low == "none") return "LicenseRef-" + (low == "custom" ? "custom" : "unknown");
    return name;
}

/// A package's licences (pacman's "Licenses", the AUR's "License") as one SPDX expression, or null when it lists none.
/// Every licence a package lists applies to some of its files, so all of them must be free: "A AND B".
public string? arch_licence (string[] names) {
    string[] parts = {};
    foreach (var n in names) {
        if (n.strip ().length == 0) continue;
        var one = arch_one (n);
        parts += one.contains (" ") ? "(" + one + ")" : one;
    }
    return parts.length == 0 ? null : string.joinv (" AND ", parts);
}

/// A dependency without its version: "foo>=1.2" → "foo".
public string strip_version (string dep) {
    var d = dep.strip ();
    for (int i = 0; i < d.length; i++) if (d[i] == '<' || d[i] == '>' || d[i] == '=' || d[i] == ':') return d.substring (0, i);
    return d;
}

/// `pacman -Si`'s records (Arch's repositories) → items. Fields are "Key : value", lines that begin with spaces carry
/// on the one before, and a blank line ends a record; licences are separated by two spaces.
public GenericArray<Item> parse_pacman_info (string text) {
    var list = new GenericArray<Item> ();
    var fields = new HashTable<string, string> (str_hash, str_equal);
    string? last = null;
    Done done = () => {
        var name = fields.lookup ("Name");
        if (name != null && name.length > 0) {
            var i = new Item ();
            i.source = Source.ARCH;
            i.id = name; i.name = name;
            i.summary = fields.lookup ("Description") ?? "";
            i.version = fields.lookup ("Version");
            i.repository = fields.lookup ("Repository");
            var url = fields.lookup ("URL");
            if (url != null && url != "None") i.homepage = url;
            var lic = fields.lookup ("Licenses");
            if (lic != null && lic != "None") i.license = arch_licence (split_wide (lic));
            var deps = fields.lookup ("Depends On");
            if (deps != null && deps != "None") foreach (var d in split_wide (deps)) add_once (i.needs, strip_version (d));
            var size = fields.lookup ("Installed Size");
            if (size != null) i.size = size.replace ("MiB", "MB").replace ("KiB", "kB").replace ("GiB", "GB");
            var m = new Method (Method.ARCH);
            m.package = name;
            i.methods.add (m);
            list.add (i);
        }
        fields.remove_all ();
        last = null;
    };
    foreach (var line in text.split ("\n")) {
        if (line.strip ().length == 0) { done (); continue; }
        if ((line[0] == ' ' || line[0] == '\t') && last != null) {
            fields.insert (last, fields.lookup (last) + "  " + line.strip ());
            continue;
        }
        int colon = line.index_of (" : ");
        if (colon < 0) { colon = line.index_of (":"); if (colon < 0) continue; }
        last = line.substring (0, colon).strip ();
        var value = line.substring (line.index_of (":", colon) + 1).strip ();
        fields.insert (last, value);
    }
    done ();
    return list;
}

private delegate void Done ();

/// pacman's list cells: separated by two or more spaces.
private string[] split_wide (string s) {
    string[] out_ = {};
    foreach (var p in s.split ("  ")) if (p.strip ().length > 0) out_ += p.strip ();
    return out_;
}

/// `pacman -Q` ("name version" a line) → versions by name.
public HashTable<string, string> parse_pacman_q (string text) {
    var t = new HashTable<string, string> (str_hash, str_equal);
    foreach (var l in text.split ("\n")) {
        var p = l.strip ().split (" ");
        if (p.length >= 2 && p[0].length > 0) t.insert (p[0], p[1]);
    }
    return t;
}

// ── the AUR ──

public string aur_search_url (string words) { return AUR_SITE + "/rpc/v5/search/" + Uri.escape_string (words, null, false) + "?by=name-desc"; }

public string aur_info_url (string[] names) {
    var s = new StringBuilder (AUR_SITE + "/rpc/v5/info?");
    for (int i = 0; i < names.length; i++) s.append ((i > 0 ? "&" : "") + "arg[]=" + Uri.escape_string (names[i], null, false));
    return s.str;
}

public string aur_pkgbuild_url (string name) { return AUR_SITE + "/cgit/aur.git/plain/PKGBUILD?h=" + Uri.escape_string (name, null, false); }
public string aur_srcinfo_url (string name) { return AUR_SITE + "/cgit/aur.git/plain/.SRCINFO?h=" + Uri.escape_string (name, null, false); }
public string aur_snapshot_url (string name) { return AUR_SITE + "/cgit/aur.git/snapshot/" + Uri.escape_string (name, null, false) + ".tar.gz"; }
public string aur_page (string name) { return AUR_SITE + "/packages/" + Uri.escape_string (name, null, false); }

/// A safe AUR package name (what makepkg allows), so it can go into a path or a command line.
public bool aur_name_ok (string name) {
    if (name.length == 0 || name.length > 127 || name[0] == '-' || name[0] == '.') return false;
    for (int i = 0; i < name.length; i++) {
        char c = name[i];
        if (!(c.isalnum () || c == '@' || c == '.' || c == '_' || c == '+' || c == '-')) return false;
    }
    return true;
}

/// The AUR's answer (a search, or info on some packages) → items. Info answers carry licences and dependencies;
/// searches don't. An answer of type "error" (too many results…) is thrown.
public GenericArray<Item> parse_aur (string json) throws Error {
    var list = new GenericArray<Item> ();
    var parser = new Json.Parser ();
    parser.load_from_data (json);
    var root = parser.get_root ();
    if (root == null || root.get_node_type () != Json.NodeType.OBJECT) throw new IOError.INVALID_DATA ("not the AUR's answer");
    var o = root.get_object ();
    if (o.has_member ("type") && o.get_string_member_with_default ("type", "") == "error")
        throw new IOError.FAILED ("%s", o.get_string_member_with_default ("error", "the AUR said no"));
    if (!o.has_member ("results")) return list;
    foreach (var node in o.get_array_member ("results").get_elements ()) {
        if (node.get_node_type () != Json.NodeType.OBJECT) continue;
        var r = node.get_object ();
        var name = text_of (r, "Name");
        if (name == null || !aur_name_ok (name)) continue;
        var i = new Item ();
        i.source = Source.AUR;
        i.id = name; i.name = name;
        i.summary = text_of (r, "Description") ?? "";
        i.version = text_of (r, "Version");
        i.homepage = text_of (r, "URL");
        i.developer = text_of (r, "Maintainer");
        i.votes = r.has_member ("NumVotes") ? (int) r.get_int_member_with_default ("NumVotes", 0) : -1;
        i.popularity = r.has_member ("Popularity") ? r.get_double_member_with_default ("Popularity", 0) : 0;
        var ood = r.get_member ("OutOfDate");
        i.out_of_date = ood != null && ood.get_node_type () == Json.NodeType.VALUE ? ood.get_int () : 0;
        if (r.has_member ("License") && r.get_member ("License").get_node_type () == Json.NodeType.ARRAY) {
            string[] lic = {};
            foreach (var l in r.get_array_member ("License").get_elements ())
                if (l.get_value_type () == typeof (string)) lic += l.get_string ();
            i.license = arch_licence (lic);
        }
        foreach (var key in new string[] { "Depends", "MakeDepends" })
            if (r.has_member (key) && r.get_member (key).get_node_type () == Json.NodeType.ARRAY)
                foreach (var d in r.get_array_member (key).get_elements ())
                    if (d.get_value_type () == typeof (string)) add_once (i.needs, strip_version (d.get_string ()));
        var m = new Method (Method.AUR);
        m.package = name;
        i.methods.add (m);
        list.add (i);
    }
    return list;
}

private string? text_of (Json.Object o, string key) {
    var n = o.get_member (key);
    if (n == null || n.get_node_type () != Json.NodeType.VALUE || n.get_value_type () != typeof (string)) return null;
    var s = n.get_string ();
    return s.length > 0 ? s : null;
}

private void add_once (GenericArray<string> list, string s) {
    if (s.length == 0) return;
    foreach (var x in list) if (x == s) return;
    list.add (s);
}

/// What a build script needs, from its .SRCINFO: depends and makedepends (this machine's architecture's too), no
/// versions.
public string[] srcinfo_needs (string srcinfo, string arch = "x86_64") {
    var found = new GenericArray<string> ();
    foreach (var raw in srcinfo.split ("\n")) {
        var l = raw.strip ();
        int eq = l.index_of ("=");
        if (eq < 0) continue;
        var key = l.substring (0, eq).strip ();
        var value = l.substring (eq + 1).strip ();
        if (key == "depends" || key == "makedepends" || key == "depends_" + arch || key == "makedepends_" + arch)
            add_once (found, strip_version (value));
    }
    return found.data;
}

/// Ranks search results: whole-name matches, then names beginning with the words, then the rest; the more used
/// first (the AUR's popularity).
public void rank_aur (GenericArray<Item> items, string words) {
    var q = words.down ();
    items.sort_with_data ((a, b) => {
        int ra = a.name.down () == q ? 0 : a.name.down ().has_prefix (q) ? 1 : 2;
        int rb = b.name.down () == q ? 0 : b.name.down ().has_prefix (q) ? 1 : 2;
        if (ra != rb) return ra - rb;
        return a.popularity > b.popularity ? -1 : a.popularity < b.popularity ? 1 : strcmp (a.name, b.name);
    });
}

/// Which package each Start menu entry belongs to, from `pacman -Qo FILES`: package → its entries' ids. Files no
/// package owns are left out.
public HashTable<string, GenericArray<string>> parse_owners (string text) {
    var t = new HashTable<string, GenericArray<string>> (str_hash, str_equal);
    foreach (var l in text.split ("\n")) {
        int at = l.index_of (" is owned by ");
        if (at <= 0 || l.has_prefix ("error:")) continue;
        var id = Path.get_basename (l.substring (0, at));
        var pkg = l.substring (at + " is owned by ".length).split (" ")[0];
        if (!id.has_suffix (".desktop") || pkg.length == 0) continue;
        if (!t.contains (pkg)) t.insert (pkg, new GenericArray<string> ());
        t.lookup (pkg).add (id);
    }
    return t;
}

/// Which of a package's Start menu entries opens the program: the one with its AppStream id, its name or the
/// package's, else the first (LibreOffice has one for each of its programs). -1 when there are none.
public int pick_entry (GenericArray<string> ids, GenericArray<string> names, Item item) {
    for (int i = 0; i < ids.length; i++) if (item.app_id != null && app_key (ids[i]) == app_key (item.app_id)) return i;
    for (int i = 0; i < ids.length; i++) if (names[i].casefold () == item.name.casefold ()) return i;
    for (int i = 0; i < ids.length; i++) if (app_key (ids[i]) == item.id.down ()) return i;
    return ids.length > 0 ? 0 : -1;
}

}

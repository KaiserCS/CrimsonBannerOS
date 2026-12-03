// SPDX-License-Identifier: GPL-3.0-or-later
// Crimson Banner OS's own software (apps/README.md): programs made for the system that don't belong in every install.
// tools/publish-app.sh publishes the catalogue, signed with the project's key, on GitHub Releases ("apps"); it's
// only used when its signature checks out (gpgv, with the public key shipped in software/crimson-banner.gpg). Each
// program lists its ways to install: our pacman repository, a Flatpak, or an AppImage with its checksum; the first
// one this computer can use is offered.
namespace Software {

public const string CATALOG_URL = "https://github.com/KaiserCS/CrimsonBannerOS/releases/download/apps/catalog.json";

/// Where the catalogue is fetched from: CRIMSON_CATALOG_URL when set (a copy served elsewhere: tools/publish-app.sh
/// --local), else the project's release.
public string catalog_url () {
    var own = Environment.get_variable ("CRIMSON_CATALOG_URL");
    return own != null && (own.has_prefix ("https://") || own.has_prefix ("http://")) ? own : CATALOG_URL;
}
public const string APPS_REPO = "crimson-banner-apps";

public errordomain CatalogError { NEWER_FORMAT, UNREADABLE }

private string? member_text (Json.Object o, string name) {
    if (!o.has_member (name)) return null;
    var n = o.get_member (name);
    return n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (string) ? n.get_string () : null;
}

private void member_strings (Json.Object o, string name, GenericArray<string> into, bool https_only = false) {
    if (!o.has_member (name) || o.get_member (name).get_node_type () != Json.NodeType.ARRAY) return;
    o.get_array_member (name).foreach_element ((a, i, n) => {
        if (n.get_node_type () != Json.NodeType.VALUE || n.get_value_type () != typeof (string)) return;
        var s = n.get_string ();
        if (!https_only || s.has_prefix ("https://")) into.add (s);
    });
}

/// Reads catalog.json (format 1). Entries without an id, a name or a way to install are left out, as are AppImages
/// without a sha256 or not over https, and programs that aren't free software.
public GenericArray<Item> parse_catalog (string json) throws Error {
    var p = new Json.Parser ();
    p.load_from_data (json);
    var root = p.get_root ();
    if (root == null || root.get_node_type () != Json.NodeType.OBJECT) throw new CatalogError.UNREADABLE ("not a catalogue");
    var o = root.get_object ();
    if (o.has_member ("format") && o.get_member ("format").get_value_type () == typeof (int64) && o.get_int_member ("format") > 1)
        throw new CatalogError.NEWER_FORMAT ("this catalogue is a newer format than this version of Crimson Banner OS reads");
    var list = new GenericArray<Item> ();
    if (!o.has_member ("software") || o.get_member ("software").get_node_type () != Json.NodeType.ARRAY) return list;
    o.get_array_member ("software").foreach_element ((a, i, n) => {
        if (n.get_node_type () != Json.NodeType.OBJECT) return;
        var e = n.get_object ();
        var item = new Item ();
        item.source = Source.CRIMSON_BANNER;
        item.id = member_text (e, "id") ?? "";
        item.name = member_text (e, "name") ?? "";
        item.summary = member_text (e, "summary") ?? "";
        item.description = member_text (e, "description") ?? "";
        item.license = member_text (e, "license");
        item.developer = member_text (e, "developer");
        item.homepage = member_text (e, "homepage");
        item.version = member_text (e, "version");
        item.icon_url = member_text (e, "icon");
        member_strings (e, "categories", item.categories);
        member_strings (e, "screenshots", item.screenshots, true);
        if (e.has_member ("install") && e.get_member ("install").get_node_type () == Json.NodeType.ARRAY)
            e.get_array_member ("install").foreach_element ((b, j, mn) => {
                if (mn.get_node_type () != Json.NodeType.OBJECT) return;
                var m = mn.get_object ();
                var kind = member_text (m, "kind") ?? "";
                Method? method = null;
                if (kind == Method.PACMAN && (member_text (m, "package") ?? "").length > 0) {
                    method = new Method (kind);
                    method.package = member_text (m, "package");
                } else if (kind == Method.FLATPAK && (member_text (m, "ref") ?? "").length > 0) {
                    method = new Method (kind);
                    method.ref_name = member_text (m, "ref");
                    method.remote = member_text (m, "remote") ?? "flathub";
                    method.remote_url = member_text (m, "remoteUrl");
                } else if (kind == Method.APPIMAGE && (member_text (m, "url") ?? "").has_prefix ("https://")
                           && (member_text (m, "sha256") ?? "").length == 64) {
                    method = new Method (kind);
                    method.url = member_text (m, "url");
                    method.sha256 = member_text (m, "sha256").down ();
                }
                if (method != null) item.methods.add (method);
            });
        if (item.id.length == 0 || item.name.length == 0 || item.methods.length == 0 || !is_free (item.license)) return;
        list.add (item);
    });
    return list;
}

/// Whether pacman has [crimson-banner-apps].
public bool apps_repo_enabled (string pacman_conf = "/etc/pacman.conf") {
    try {
        string text;
        FileUtils.get_contents (pacman_conf, out text);
        foreach (var l in text.split ("\n")) if (l.strip () == "[" + APPS_REPO + "]") return true;
    } catch (Error e) { }
    return false;
}

/// Finds a program on PATH (the tests give their own).
public delegate string? Which (string program);

/// The first way to install it that this computer has the tools for. -1 for "not known": pacman.conf is read.
public Method? usable (Item item, Which which, int apps_repo = -1) {
    foreach (var m in item.methods) {
        if (m.kind == Method.PACMAN) {
            // on Arch, from [crimson-banner-apps]: there already, or crimson-apps-repo can add it
            bool repo = apps_repo == -1 ? apps_repo_enabled () : apps_repo == 1;
            if (which ("pacman") != null && (repo || which ("crimson-apps-repo") != null)) return m;
        } else if (m.kind == Method.FLATPAK) {
            if (which ("flatpak") != null) return m;
        } else if (m.kind == Method.APPIMAGE) return m;
        else if (m.kind == Method.ARCH || m.kind == Method.AUR) {
            // Arch's repositories, or the AUR through yay (which Software sets up when it's missing)
            if (which ("pacman") != null && which ("pkexec") != null) return m;
        }
    }
    return null;
}

/// Null when `signature` is a good signature of `data` by the key in `keyring`, else why not. gpgv (GnuPG's
/// verifier, which pacman needs too) checks it, in a folder of its own.
public async string? verify_signature (uint8[] data, uint8[] signature, string keyring) {
    if (!FileUtils.test (keyring, FileTest.IS_REGULAR)) return "this build has no key to check it with";
    var gpgv = Environment.find_program_in_path ("gpgv");
    if (gpgv == null) return "gpgv (GnuPG) isn't installed, so it can't be checked";
    string dir;
    try { dir = DirUtils.make_tmp ("crimson-verify-XXXXXX"); } catch (Error e) { return e.message; }
    var d = Path.build_filename (dir, "catalog.json");
    var s = Path.build_filename (dir, "catalog.json.sig");
    var home = Path.build_filename (dir, "home");
    string? result = null;
    try {
        FileUtils.set_data (d, data);
        FileUtils.set_data (s, signature);
        DirUtils.create (home, 0700);
        string[] argv = { gpgv, "--homedir", home, "--keyring", File.new_for_path (keyring).get_path (), s, d };
        var p = new Subprocess.newv (argv, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_MERGE);
        string? said, err;
        yield p.communicate_utf8_async (null, null, out said, out err);
        if (!p.get_if_exited () || p.get_exit_status () != 0)
            result = "its signature doesn't match the project's key" + ((said ?? "").contains ("BAD signature") ? " (it was changed)" : "");
    } catch (Error e) {
        result = e.message;
    }
    remove_tree (dir);
    return result;
}

/// Deletes a folder and what's in it (a folder of our own in /tmp).
public void remove_tree (string path) {
    try {
        var d = Dir.open (path);
        string? n;
        while ((n = d.read_name ()) != null) {
            var f = Path.build_filename (path, n);
            if (FileUtils.test (f, FileTest.IS_DIR) && !FileUtils.test (f, FileTest.IS_SYMLINK)) remove_tree (f);
            else FileUtils.remove (f);
        }
    } catch (Error e) { }
    DirUtils.remove (path);
}

}

// SPDX-License-Identifier: GPL-3.0-or-later
// Choosing files, putting them where they go, and the little Folio keeps between times: a name for comments and signatures.
namespace Folio.Files {

private const string[] PICTURES = { "image/png", "image/jpeg", "image/webp", "image/gif", "image/bmp", "image/tiff" };

/// What went wrong, as a sentence.
public string why (Error e) {
    var s = e.message.strip ();
    if (s == "") return "It isn’t known why.";
    s = s.get_char (0).toupper ().to_string () + s.substring (s.index_of_nth_char (1));
    return s.has_suffix (".") ? s : s + ".";
}

public async File? choose (Gtk.Window w) {
    var d = new Gtk.FileDialog ();
    d.title = "Open a PDF";
    d.filters = Dialogs.filters ("PDFs", { "application/pdf" });
    try { return yield d.open (w, null); } catch (Error e) { return null; }        // cancelled
}

public async File[] choose_many (Gtk.Window w, string title, bool only_pictures = false) {
    var d = new Gtk.FileDialog ();
    d.title = title;
    string[] kinds = only_pictures ? new string[0] : new string[] { "application/pdf" };
    foreach (var p in PICTURES) kinds += p;
    d.filters = Dialogs.filters (only_pictures ? "Pictures" : "PDFs and pictures", kinds);
    File[] r = {};
    try {
        var l = yield d.open_multiple (w, null);
        for (uint i = 0; i < l.get_n_items (); i++) r += (File) l.get_item (i);
    } catch (Error e) { }                // cancelled
    return r;
}

public async File? choose_new (Gtk.Window w, string title, string name, File? near) {
    var d = new Gtk.FileDialog ();
    d.title = title;
    d.initial_name = name.replace ("/", "-");
    if (near != null && near.get_parent () != null) d.initial_folder = near.get_parent ();
    try { return yield d.save (w, null); } catch (Error e) { return null; }        // cancelled
}

public async File? choose_folder (Gtk.Window w, string title) {
    var d = new Gtk.FileDialog ();
    d.title = title;
    try { return yield d.select_folder (w, null); } catch (Error e) { return null; }        // cancelled
}

/// Puts a finished file where the person wants it, whole or not at all. Gives its new etag. <had>: the one it had when it
/// was read, so something else's changes aren't lost.
public async string? put (string from, File to, string? had) throws Error {
    uint8[] data;
    yield File.new_for_path (from).load_contents_async (null, out data, null);
    string? now;
    yield to.replace_contents_bytes_async (new Bytes.take ((owned) data), had, false, FileCreateFlags.NONE, null, out now);
    return now;
}

/// Into a folder, under a name nothing there has.
public async void put_new (string from, File folder, string stem, string suffix) throws Error {
    uint8[] data;
    yield File.new_for_path (from).load_contents_async (null, out data, null);
    for (int n = 1; ; n++) try {
        var o = yield folder.get_child (stem.replace ("/", "-") + (n == 1 ? "" : " (%d)".printf (n)) + suffix).create_async (FileCreateFlags.NONE, Priority.DEFAULT, null);
        yield o.write_all_async (data, Priority.DEFAULT, null, null);
        yield o.close_async ();
        return;
    } catch (IOError.EXISTS e) { }
}

/// Opens a PDF, asking for its password if it has one. Null when the person gives up.
public async Source? open (Gtk.Window w, Tools tools, File f) throws Error {
    var s = yield Source.take (tools, f);
    string? password = null;
    while (true) try {
        yield s.open (password);
        return s;
    } catch (Trouble.PASSWORD e) {
        password = yield Dialogs.password (w, s.name, password != null);
        if (password == null) { s.stop (); FileUtils.unlink (tools.at (s.file)); return null; }
    }
}

/// PDFs and pictures as sources, in their order; pictures next to each other share one.
public async GenericArray<Source> sources (Gtk.Window w, Tools tools, File[] files) throws Error {
    var r = new GenericArray<Source> ();
    File[] pictures = {};
    for (int i = 0; i <= files.length; i++) {
        bool pdf = i == files.length || !(yield is_picture (files[i]));
        if (!pdf) { pictures += files[i]; continue; }
        if (pictures.length > 0) { r.add (yield Make.pictures (tools, pictures)); pictures = {}; }
        if (i == files.length) break;
        var s = yield open (w, tools, files[i]);
        if (s != null) r.add (s);
    }
    return r;
}

private async bool is_picture (File f) {
    try {
        var i = yield f.query_info_async (FileAttribute.STANDARD_CONTENT_TYPE, FileQueryInfoFlags.NONE, Priority.DEFAULT, null);
        var kind = i.get_content_type () ?? "";
        return (ContentType.get_mime_type (kind) ?? "").has_prefix ("image/");
    } catch (Error e) { return false; }
}

}

/// What Folio keeps between times.
namespace Folio.Kept {

private string settings () { return Path.build_filename (Environment.get_user_config_dir (), "crimson-folio", "name"); }

public string name () {
    string s;
    try { FileUtils.get_contents (settings (), out s); return s.strip (); } catch (Error e) { return ""; }
}

public void set_name (string s) {
    try {
        DirUtils.create_with_parents (Path.get_dirname (settings ()), 0700);
        FileUtils.set_contents (settings (), s);
    } catch (Error e) { warning ("the name wasn't kept: %s", e.message); }
}

private string shelf () { return Path.build_filename (Environment.get_user_data_dir (), "crimson-folio", "signatures"); }

public string[] signatures () {
    string[] r = {};
    try {
        var d = Dir.open (shelf ());
        string? n;
        while ((n = d.read_name ()) != null) if (n.has_suffix (".json")) r += Path.build_filename (shelf (), n);
    } catch (Error e) { }                // none kept
    return r;
}

public Mark? signature (string path) {
    string s;
    try { FileUtils.get_contents (path, out s); } catch (Error e) { return null; }
    var m = Mark.from_text (s, 0);
    return m == null || m.kind != Kind.SIGNATURE || m.box.w <= 0 || m.box.h <= 0 ? null : m;
}

/// Only this person can read it.
public void keep_signature (Mark m) throws Error {
    DirUtils.create_with_parents (shelf (), 0700);
    FileUtils.set_contents_full (Path.build_filename (shelf (), Uuid.string_random () + ".json"), m.to_text (), -1, FileSetContentsFlags.CONSISTENT, 0600);
}

/// In the desktop's list of recent files, which Folio's own is taken from.
public void remember (File f) {
    var d = Gtk.RecentData ();
    d.display_name = null;
    d.description = null;
    d.mime_type = "application/pdf";
    d.app_name = "crimson-folio";
    d.app_exec = "crimson-folio %f";
    d.groups = null;
    d.is_private = false;
    Gtk.RecentManager.get_default ().add_full (f.get_uri (), d);
}

public GenericArray<Gtk.RecentInfo> recent () {
    var r = new GenericArray<Gtk.RecentInfo> ();
    foreach (var i in Gtk.RecentManager.get_default ().get_items ()) if (i.has_application ("crimson-folio") && i.is_local () && i.exists ()) r.add (i);
    r.sort ((a, b) => b.get_modified ().compare (a.get_modified ()));
    if (r.length > 12) r.length = 12;
    return r;
}

public void forget () {
    foreach (var i in Gtk.RecentManager.get_default ().get_items ()) if (i.has_application ("crimson-folio"))
        try { Gtk.RecentManager.get_default ().remove_item (i.get_uri ()); } catch (Error e) { }
}

}

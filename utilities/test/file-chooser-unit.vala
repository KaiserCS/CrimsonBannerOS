// SPDX-License-Identifier: GPL-3.0-or-later
// The file chooser's model: a program's question read from the portal's options, its file types, where it starts,
// names that can and can't be saved, and the answer.
using Utility;

private int failed = 0;

private void yes (bool ok, string what) {
    if (ok) return;
    failed++;
    printerr ("FAILED: %s\n", what);
}

private HashTable<string, Variant> options () { return new HashTable<string, Variant> (str_hash, str_equal); }

private Variant v (string text) {
    try { return Variant.parse (null, text); } catch (VariantParseError e) { error ("%s", e.message); }
}

private void questions () {
    var o = options ();
    var r = new ChooserRequest (ChooserMode.OPEN, "", o);
    yes (r.mode == ChooserMode.OPEN && !r.multiple && r.modal && r.title == "Open a file" && r.accept == "_Open" && r.filter == -1 && r.folder == null,
         "an empty question is for one file");
    o["directory"] = true;
    o["multiple"] = true;
    o["modal"] = false;
    o["accept_label"] = "_Use these";
    r = new ChooserRequest (ChooserMode.OPEN, "Where from?", o);
    yes (r.mode == ChooserMode.FOLDER && r.multiple && !r.modal && r.title == "Where from?" && r.accept == "_Use these" && r.folders_only, "several folders");

    o = options ();
    o["multiple"] = "yes";
    o["filters"] = 3;
    o["current_folder"] = "/tmp";
    r = new ChooserRequest (ChooserMode.OPEN, "", o);
    yes (!r.multiple && r.filters.length == 0 && r.folder == null, "options of the wrong type are left out");

    o = options ();
    o["current_name"] = "Letter.odt";
    o["current_folder"] = new Variant.bytestring ("/srv");
    r = new ChooserRequest (ChooserMode.SAVE, "", o);
    yes (r.name == "Letter.odt" && r.folder == "/srv" && r.saving && r.accept == "_Save", "a name and a folder to save in");
    o["current_file"] = new Variant.bytestring ("/home/ana/Notes.txt");
    o["multiple"] = true;
    r = new ChooserRequest (ChooserMode.SAVE, "", o);
    yes (r.name == "Notes.txt" && r.folder == "/home/ana" && !r.multiple, "the file that's being saved again says both");

    o = options ();
    o["files"] = new Variant.array (new VariantType ("ay"), { new Variant.bytestring ("a.txt"), new Variant.bytestring ("b.txt") });
    r = new ChooserRequest (ChooserMode.SAVE_FILES, "", o);
    yes (r.files.length == 2 && r.files[1] == "b.txt" && r.folders_only && r.saving, "several files to save");
}

private void types () {
    var f = new ChooserFilter (v ("('Pictures', [(uint32 0, '*.[pP][nN][gG]'), (1, 'image/jpeg')])"));
    yes (f.allows ("a.png", null) && f.allows ("A.PNG", null) && !f.allows ("a.pngx", null), "GTK's patterns for a suffix");
    yes (f.allows ("photo", "image/jpeg") && !f.allows ("photo", "image/gif") && !f.allows ("photo", null), "a MIME type");
    f = new ChooserFilter (v ("('Any picture', [(uint32 1, 'image/*')])"));
    yes (f.allows ("x", "image/webp") && !f.allows ("x", "text/plain"), "a family of MIME types");
    f = new ChooserFilter (v ("('All', [(uint32 0, '*')])"));
    yes (f.allows (".hidden", null) && f.allows ("no suffix", null), "everything");

    var o = options ();
    o["filters"] = v ("[('A', [(uint32 0, '*.a')]), ('B', [(0, '*.b')])]");
    var r = new ChooserRequest (ChooserMode.OPEN, "", o);
    yes (r.filter == 0, "the first type to start with");
    o["current_filter"] = v ("('B', [(uint32 0, '*.b')])");
    r = new ChooserRequest (ChooserMode.OPEN, "", o);
    yes (r.filters.length == 2 && r.filter == 1, "or the one asked for");
    o.remove ("filters");
    r = new ChooserRequest (ChooserMode.OPEN, "", o);
    yes (r.filters.length == 1 && r.filter == 0, "or that one alone");
}

private void answers () throws Error {
    var o = options ();
    o["choices"] = v ("[('ro', 'Read only', @a(ss) [], ''), ('enc', 'Encoding', [('u', 'UTF-8'), ('l', 'Latin 1')], 'x')]");
    o["filters"] = v ("[('A', [(uint32 0, '*.a')])]");
    var r = new ChooserRequest (ChooserMode.OPEN, "", o);
    yes (r.choices[0].tick && r.choices[0].chosen == "false" && !r.choices[1].tick && r.choices[1].chosen == "u", "choices start with something chosen");
    r.choices[0].chosen = "true";
    var a = r.results ({ "/tmp/50% off é.a" });
    yes (a["uris"].print (false) == "['file:///tmp/50%25%20off%20%C3%A9.a']", "paths go back as addresses");
    yes (a["choices"].equal (v ("[('ro', 'true'), ('enc', 'u')]")), "and the choices");
    yes (a["current_filter"].equal (v ("('A', [(uint32 0, '*.a')])")), "and the type");
    yes (a["writable"].get_boolean (), "a chosen file can be written to");
    a = new ChooserRequest (ChooserMode.SAVE, "", options ()).results ({ "/tmp/a" });
    yes (a.size () == 1, "nothing goes back that wasn't asked");
}

private void places () throws Error {
    var dir = DirUtils.make_tmp ("chooser-XXXXXX");
    var docs = Path.build_filename (dir, "Documents"), other = Path.build_filename (dir, "other");
    DirUtils.create (docs, 0755);
    DirUtils.create (other, 0755);
    var o = options ();
    var open = new ChooserRequest (ChooserMode.OPEN, "", o);
    var save = new ChooserRequest (ChooserMode.SAVE, "", o);
    yes (chooser_start (open, null, dir, docs) == dir && chooser_start (save, null, dir, docs) == docs, "home to open, Documents to save");
    yes (chooser_start (open, other, dir, docs) == other && chooser_start (open, "/not/there", dir, docs) == dir, "where the last one ended, if it's there");
    o["current_folder"] = new Variant.bytestring (docs);
    yes (chooser_start (new ChooserRequest (ChooserMode.OPEN, "", o), other, dir, null) == docs, "what the program asks for goes first");

    yes (typed_path ("~/x", "/srv", "/home/ana") == "/home/ana/x" && typed_path ("../a", "/srv/b", "/h") == "/srv/a" &&
         typed_path ("/etc/", "/srv", "/h") == "/etc" && typed_path ("file:///a%20b", "/srv", "/h") == "/a b", "paths typed by hand");

    yes (save_name_problem ("a.txt") == null && save_name_problem (" ") != null && save_name_problem ("..") != null &&
         save_name_problem ("a/b") != null && save_name_problem (string.nfill (256, 'x')) != null, "names that can be saved");

    FileUtils.set_contents (Path.build_filename (dir, "a.txt"), "");
    var t = save_targets (dir, { "a.txt", "b.txt", "b.txt", "../../etc/passwd", ".." });
    yes (t.length == 5 && t[0] == Path.build_filename (dir, "a 2.txt") && t[1] == Path.build_filename (dir, "b.txt") && t[2] == Path.build_filename (dir, "b 2.txt"),
         "several files, none over another");
    foreach (var p in t) yes (Path.get_dirname (p) == dir, "and all in the folder that was chosen: " + p);

    var file = Path.build_filename (dir, "kept", "file-chooser.ini");
    var m = new ChooserMemory (file);
    yes (m.folder ("org.a") == null && !m.grid && !m.hidden, "nothing remembered at first");
    m.ended_in ("org.a", other);
    m.ended_in ("", docs);
    m.grid = true;
    m = new ChooserMemory (file);
    yes (m.folder ("org.a") == other && m.folder ("") == docs && m.folder ("org.b") == null && m.grid && !m.hidden, "each program's folder is remembered");
    FileUtils.set_contents (file, "not a settings file");
    m = new ChooserMemory (file);
    yes (m.folder ("org.a") == null, "a damaged file is nothing remembered");
    m.ended_in ("org.a", docs);
    yes (new ChooserMemory (file).folder ("org.a") == docs, "and is written again");
    delete_tree.begin (File.new_for_path (dir), null, (obj, res) => { try { delete_tree.end (res); } catch (Error e) { } });
    while (MainContext.default ().iteration (false)) { }
}

int main () {
    Intl.setlocale ();
    questions ();
    types ();
    try { answers (); places (); } catch (Error e) { yes (false, e.message); }
    if (failed == 0) print ("file chooser: all passed\n");
    return failed == 0 ? 0 : 1;
}

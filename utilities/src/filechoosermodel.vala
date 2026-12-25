// SPDX-License-Identifier: GPL-3.0-or-later
// The file chooser's model, without the window: what a program asks for through the desktop portal
// (org.freedesktop.impl.portal.FileChooser), which files its filters let through, where a chooser starts, whether a
// name can be saved, what goes back, and what the chooser remembers (~/.config/redstaros/file-chooser.ini).
namespace Utility {

/// One of the file types a program offers, "(sa(us))" in the portal: a name, and patterns or MIME types.
public class ChooserFilter {
    public string name = "";
    public Variant packed;                 // as it came, to go back the same
    private string[] globs = {};
    private string[] mimes = {};

    public ChooserFilter (Variant v) {
        packed = v;
        name = v.get_child_value (0).get_string ();
        var rules = v.get_child_value (1);
        for (size_t i = 0; i < rules.n_children (); i++) {
            var rule = rules.get_child_value (i);
            var text = rule.get_child_value (1).get_string ();
            switch (rule.get_child_value (0).get_uint32 ()) {
            case 0: globs += text; break;
            case 1: mimes += text; break;
            default: break;
            }
        }
    }

    /// Whether a file is of this type. GTK writes a suffix as "*.[pP][nN][gG]", so patterns are the shell's.
    public bool allows (string filename, string? content_type) {
        foreach (var g in globs) if (Posix.fnmatch (g, filename, 0) == 0) return true;
        foreach (var m in mimes) {
            if (m == "*/*" || m == "application/octet-stream") return true;
            if (content_type == null) continue;
            if (m.has_suffix ("/*") && content_type.has_prefix (m.substring (0, m.length - 1))) return true;
            if (ContentType.is_a (content_type, m)) return true;
        }
        return false;
    }
}

/// Something else a program asks in its chooser: a tick, or one of several.
public class ChooserChoice {
    public string id;
    public string label;
    public string[] ids = {};              // none: a tick, "true" or "false"
    public string[] labels = {};
    public string chosen;

    /// "(ssa(ss)s)"
    public ChooserChoice (Variant v) {
        id = v.get_child_value (0).get_string ();
        label = v.get_child_value (1).get_string ();
        var options = v.get_child_value (2);
        string[] each_id = {}, each_label = {};
        for (size_t i = 0; i < options.n_children (); i++) {
            each_id += options.get_child_value (i).get_child_value (0).get_string ();
            each_label += options.get_child_value (i).get_child_value (1).get_string ();
        }
        ids = each_id;
        labels = each_label;
        chosen = v.get_child_value (3).get_string ();
        if (ids.length == 0) { if (chosen != "true") chosen = "false"; }
        else if (!(chosen in ids)) chosen = ids[0];
    }

    public bool tick { get { return ids.length == 0; } }
}

public enum ChooserMode { OPEN, FOLDER, SAVE, SAVE_FILES }

/// What a program asked for.
public class ChooserRequest {
    public ChooserMode mode;
    public string app = "";                // the program's id, when the portal knows it
    public string parent = "";             // its window, as the portal names it
    public string title;
    public string accept;                  // the main key's words, with a mnemonic
    public bool multiple;
    public bool modal = true;
    public GenericArray<ChooserFilter> filters = new GenericArray<ChooserFilter> ();
    public int filter = -1;
    public GenericArray<ChooserChoice> choices = new GenericArray<ChooserChoice> ();
    public string name = "";               // the name to save as
    public string? folder;                 // where it asked to start
    public string[] files = {};            // the names to save, for several at once

    public ChooserRequest (ChooserMode mode, string title, HashTable<string, Variant> options) {
        this.mode = mode;
        if (mode == ChooserMode.OPEN && flag (options, "directory", false)) this.mode = ChooserMode.FOLDER;
        multiple = (this.mode == ChooserMode.OPEN || this.mode == ChooserMode.FOLDER) && flag (options, "multiple", false);
        modal = flag (options, "modal", true);
        this.title = title.strip () != "" ? title : usual_title ();
        accept = usual_accept ();
        var v = take (options, "accept_label", "s");
        if (v != null && v.get_string () != "") accept = v.get_string ();

        v = take (options, "filters", "a(sa(us))");
        if (v != null) for (size_t i = 0; i < v.n_children (); i++) filters.add (new ChooserFilter (v.get_child_value (i)));
        v = take (options, "current_filter", "(sa(us))");
        if (v != null) {
            for (int i = 0; i < filters.length; i++) if (filters[i].packed.equal (v)) { filter = i; break; }
            // one that isn't in the list stands alone: the portal has it so when a program offers no list
            if (filter < 0 && filters.length == 0) filters.add (new ChooserFilter (v));
        }
        if (filter < 0 && filters.length > 0) filter = 0;
        v = take (options, "choices", "a(ssa(ss)s)");
        if (v != null) for (size_t i = 0; i < v.n_children (); i++) choices.add (new ChooserChoice (v.get_child_value (i)));

        v = take (options, "current_name", "s");
        if (v != null) name = v.get_string ();
        folder = path_in (options, "current_folder");
        if (this.mode == ChooserMode.SAVE) {
            var file = path_in (options, "current_file");
            if (file != null) {
                folder = Path.get_dirname (file);
                name = Filename.display_basename (file);
            }
        }
        v = take (options, "files", "aay");
        if (v != null && this.mode == ChooserMode.SAVE_FILES) {
            string[] names = {};
            for (size_t i = 0; i < v.n_children (); i++) names += v.get_child_value (i).get_bytestring ();
            files = names;
        }
    }

    public bool saving { get { return mode == ChooserMode.SAVE || mode == ChooserMode.SAVE_FILES; } }
    public bool folders_only { get { return mode == ChooserMode.FOLDER || mode == ChooserMode.SAVE_FILES; } }

    private string usual_title () {
        switch (mode) {
        case ChooserMode.FOLDER: return multiple ? "Choose folders" : "Choose a folder";
        case ChooserMode.SAVE: return "Save as";
        case ChooserMode.SAVE_FILES: return "Choose where to save";
        default: return multiple ? "Open files" : "Open a file";
        }
    }

    private string usual_accept () {
        switch (mode) {
        case ChooserMode.FOLDER: return "_Choose";
        case ChooserMode.OPEN: return "_Open";
        default: return "_Save";
        }
    }

    /// An option of the type the portal gives it; anything else is left out.
    private static Variant? take (HashTable<string, Variant> options, string key, string type) {
        var v = options.lookup (key);
        return v != null && v.is_of_type (new VariantType (type)) ? v : null;
    }

    private static bool flag (HashTable<string, Variant> options, string key, bool usual) {
        var v = take (options, key, "b");
        return v != null ? v.get_boolean () : usual;
    }

    private static string? path_in (HashTable<string, Variant> options, string key) {
        var v = take (options, key, "ay");
        if (v == null) return null;
        var p = v.get_bytestring ();
        return Path.is_absolute (p) ? p : null;
    }

    /// What goes back to the program once something is chosen.
    public HashTable<string, Variant> results (string[] paths) throws ConvertError {
        var r = new HashTable<string, Variant> (str_hash, str_equal);
        var uris = new VariantBuilder (new VariantType ("as"));
        foreach (var p in paths) uris.add ("s", Filename.to_uri (p));
        r.insert ("uris", uris.end ());
        if (choices.length > 0) {
            var b = new VariantBuilder (new VariantType ("a(ss)"));
            foreach (var c in choices) b.add ("(ss)", c.id, c.chosen);
            r.insert ("choices", b.end ());
        }
        if (filter >= 0) r.insert ("current_filter", filters[filter].packed);
        // a sandboxed program may write to a file it was given, as with the choosers of other desktops
        if (mode == ChooserMode.OPEN || mode == ChooserMode.FOLDER) r.insert ("writable", new Variant.boolean (true));
        return r;
    }
}

/// Where a chooser starts: where the program asked, else where this program's last one ended, else Documents to save
/// and the home folder to open. Only a folder that's there.
public string chooser_start (ChooserRequest r, string? last, string home, string? documents) {
    foreach (var dir in new string?[] { r.folder, last, r.saving ? documents : null })
        if (dir != null && FileUtils.test (dir, FileTest.IS_DIR)) return dir;
    return home;
}

/// Why nothing can be saved under a name, or null when it can.
public string? save_name_problem (string name) {
    if (name.strip () == "") return "Give it a name.";
    if (name == "." || name == "..") return "“%s” can't be a file's name.".printf (name);
    if (name.contains ("/")) return "A name can't have a “/” in it.";
    if (name.length > 255) return "The name is too long.";
    return null;
}

/// A path typed by hand: "~" is the home folder, a file:// address its path, and anything else starts from `dir`.
public string typed_path (string typed, string dir, string home) {
    var t = typed.strip ();
    if (t.has_prefix ("file://")) { try { return Filename.from_uri (t); } catch (ConvertError e) { } }
    if (t == "~" || t.has_prefix ("~/")) t = home + t.substring (1);
    return File.new_for_path (dir).resolve_relative_path (t).get_path () ?? dir;
}

/// Where each of several files goes in a folder: its own name, or one that nothing there and none before it has.
/// The names come from the program, so only their last part counts.
public string[] save_targets (string dir, string[] names) {
    string[] made = {};
    foreach (var raw in names) {
        var name = Path.get_basename (raw);
        if (name == "." || name == ".." || name == "/" || name == "") name = "File";
        var target = Path.build_filename (dir, free_name (dir, name, false));
        string stem, ext;
        split_name (name, out stem, out ext);
        for (int i = 2; target in made; i++)
            target = Path.build_filename (dir, free_name (dir, "%s %d%s".printf (stem, i, ext), false));
        made += target;
    }
    return made;
}

/// What the chooser remembers: each program's last folder, and how the files are shown.
public class ChooserMemory : Object {
    private KeyFile kept = new KeyFile ();
    private string file;

    public ChooserMemory (string file) {
        this.file = file;
        try { kept.load_from_file (file, KeyFileFlags.NONE); } catch (Error e) { }      // the first time, or not readable
    }

    public bool grid { get { return flag ("Grid"); } set { set_flag ("Grid", value); } }
    public bool hidden { get { return flag ("Hidden"); } set { set_flag ("Hidden", value); } }

    public string? folder (string app) {
        try { return Filename.from_uri (kept.get_string ("Folders", key (app))); } catch (Error e) { return null; }
    }

    public void ended_in (string app, string dir) {
        if (folder (app) == dir) return;
        try { kept.set_string ("Folders", key (app), Filename.to_uri (dir)); } catch (ConvertError e) { return; }
        save ();
    }

    /// A program without an id shares one place with the others that have none.
    private static string key (string app) {
        var k = app.strip ();
        k.canon ("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_", '-');
        return k == "" ? "other" : k;
    }

    private bool flag (string name) { try { return kept.get_boolean ("View", name); } catch (KeyFileError e) { return false; } }

    private void set_flag (string name, bool on) {
        if (flag (name) == on) return;
        kept.set_boolean ("View", name, on);
        save ();
    }

    private void save () {
        DirUtils.create_with_parents (Path.get_dirname (file), 0700);
        try { FileUtils.set_contents (file, kept.to_data ()); }
        catch (Error e) { warning ("file chooser: %s", e.message); }
    }
}

}

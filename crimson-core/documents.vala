// SPDX-License-Identifier: GPL-3.0-or-later
// JSON readers opt into this module. The storage library itself needs only GLib/GIO.
namespace Crimson.Core {

/// Missing markers are allowed only for formats with a known legacy reader.
/// Check the JSON type and full integer before narrowing to the app's version type.
public int document_version (Json.Object record, string key, int supported, int? legacy = null) throws DocumentError {
    int64 version;
    if (record.has_member (key)) {
        var node = record.get_member (key);
        if (node.get_node_type () != Json.NodeType.VALUE || node.get_value_type () != typeof (int64))
            throw new DocumentError.INVALID_VERSION ("The document version must be an integer.");
        version = node.get_int ();
    } else if (legacy != null) {
        version = legacy;
    } else {
        throw new DocumentError.INVALID_VERSION ("The document version is missing.");
    }
    if (version < 1)
        throw new DocumentError.INVALID_VERSION ("The document version must be positive.");
    if (version > supported)
        throw new DocumentError.NEWER_VERSION ("A newer version wrote this file. Update the application to open it.");
    return (int) version;
}

/// Formats opt in only to the older headers their writers actually produced.
public enum LegacyHeader {
    NONE,
    NO_VERSION,
    NO_HEADER
}

public delegate T RecordDecoder<T> (Json.Object record, int version, WorkingFile working) throws Error;

/// A versioned JSON object with a required list of records. Applications own
/// the fields inside each entry, any in-memory migration and all serialization.
public class RecordSchema : Object {
    private string format;
    private int supported;
    private string items;
    private LegacyHeader legacy;
    private string version_key;

    /// version_key is for formats whose writers gave the version another name.
    public RecordSchema (string format, int supported, string items, LegacyHeader legacy = LegacyHeader.NONE,
                         string version_key = "version") {
        this.format = format;
        this.supported = supported;
        this.items = items;
        this.legacy = legacy;
        this.version_key = version_key;
    }

    public Json.Object validate (string text, out int version = null) throws DocumentError {
        var parser = new Json.Parser ();
        try { parser.load_from_data (text); }
        catch (Error e) { throw new DocumentError.INVALID_FORMAT ("Invalid JSON document."); }
        var root = parser.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT)
            throw new DocumentError.INVALID_FORMAT ("Expected a document object.");
        var record = root.get_object ();
        if (legacy == LegacyHeader.NO_HEADER && !record.has_member ("format") && !record.has_member (version_key)) {
            version = 1;
        } else {
            if (!record.has_member ("format") || record.get_member ("format").get_value_type () != typeof (string) ||
                record.get_string_member ("format") != format)
                throw new DocumentError.INVALID_FORMAT ("Unexpected document format.");
            version = document_version (record, version_key, supported, legacy == LegacyHeader.NO_VERSION ? (int?) 1 : null);
        }
        if (!record.has_member (items) || record.get_member (items).get_node_type () != Json.NodeType.ARRAY)
            throw new DocumentError.INVALID_FORMAT ("Missing document list.");
        var entries = record.get_array_member (items);
        for (uint i = 0; i < entries.get_length (); i++)
            if (entries.get_element (i).get_node_type () != Json.NodeType.OBJECT)
                throw new DocumentError.INVALID_FORMAT ("Invalid document list entry.");
        return record;
    }

    public T parse<T> (string text, RecordDecoder<T> decode) throws Error {
        int version;
        var record = validate (text, out version);
        return decode (record, version, new WorkingFile ());
    }

    public T load<T> (string path, RecordDecoder<T> decode) throws Error {
        var text = read_text (path);
        int version;
        var record = validate (text, out version);
        // Use the exact bytes validated above, even for legacy input. Never
        // re-read after decoding, or compare a reformatted copy to the disk.
        return decode (record, version, new WorkingFile.loaded (path, text));
    }
}

/// Compare parsed top-level fields, including nested values, without displaying
/// raw records or treating whitespace and object key order as edits.
public string[] changed_fields (string disk, string local) throws Error {
    var a = new Json.Parser ();
    var b = new Json.Parser ();
    a.load_from_data (disk);
    b.load_from_data (local);
    if (a.get_root () == null || a.get_root ().get_node_type () != Json.NodeType.OBJECT ||
        b.get_root () == null || b.get_root ().get_node_type () != Json.NodeType.OBJECT)
        throw new DocumentError.INVALID_FORMAT ("Expected two document objects.");
    var before = a.get_root ().get_object ();
    var after = b.get_root ().get_object ();
    string[] names = {};
    foreach (var key in before.get_members ()) {
        if (!after.has_member (key) || !before.get_member (key).equal (after.get_member (key)))
            names += key;
    }
    foreach (var key in after.get_members ())
        if (!before.has_member (key)) names += key;
    return names;
}

/// Local history uses Writer's existing JSON array of absolute filenames.
/// A missing drive hides its entries without erasing them on the next open.
public class RecentDocuments : Preferences {
    private int capacity;
    private bool resume;
    public bool enabled { get; set; default = true; }

    public RecentDocuments (string application, int capacity = 8, bool resume = false) {
        base (application);
        this.capacity = int.max (1, capacity);
        this.resume = resume;
    }

    private string[] entries (string? first = null) {
        string[] paths = {};
        if (first != null) paths += first;
        var text = read ("recent.json");
        if (text == null) return paths;
        try {
            var parser = new Json.Parser ();
            parser.load_from_data (text);
            var root = parser.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.ARRAY) return paths;
            foreach (var item in root.get_array ().get_elements ()) {
                if (paths.length >= capacity) break;
                if (item.get_value_type () != typeof (string)) continue;
                var path = item.get_string ();
                if (Path.is_absolute (path) && !(path in paths)) paths += path;
            }
        } catch (Error e) { }
        return paths;
    }

    public string[] available () {
        string[] paths = {};
        if (enabled) foreach (var path in entries ())
            if (FileUtils.test (path, FileTest.IS_REGULAR)) paths += path;
        return paths;
    }

    public override bool remember_document (string path) {
        if (!enabled || path == "" || !path.validate ()) return false;
        var absolute = Path.is_absolute (path) ? path : Path.build_filename (Environment.get_current_dir (), path);
        var lease = begin_update ();
        if (lease == null) return false;
        bool remembered = !resume || base.remember_document (absolute);
        var builder = new Json.Builder ();
        builder.begin_array ();
        foreach (var entry in entries (absolute)) builder.add_string_value (entry);
        builder.end_array ();
        return write ("recent.json", Json.to_string (builder.get_root (), false)) && remembered;
    }

    public bool has_history () {
        return enabled && entries ().length > 0;
    }

    public bool clear_history () {
        if (!enabled) return false;
        var lease = begin_update ();
        if (lease == null) return false;
        if (resume && !write ("last", "")) return false;
        return write ("recent.json", "[]");
    }
}

}

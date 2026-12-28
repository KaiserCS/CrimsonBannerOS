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

}

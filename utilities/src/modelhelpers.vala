// SPDX-License-Identifier: GPL-3.0-or-later
// Number formatting, numeric bounds and JSON access shared by the utility models.
namespace Utility {

/// A number with at most one decimal, written with a point whatever the locale.
public string one_place (double v) {
    var s = "%.1f".printf (Math.round (v * 10) / 10).replace (",", ".");
    return s.has_suffix (".0") ? s.substring (0, s.length - 2) : s;
}

public int clamp_int (int v, int lo, int hi) { return v < lo ? lo : v > hi ? hi : v; }
public int64 clamp_int64 (int64 v, int64 lo, int64 hi) { return v < lo ? lo : v > hi ? hi : v; }

// ── json ──

public Json.Object? json_object (string json) {
    var p = new Json.Parser ();
    try { p.load_from_data (json); } catch (Error e) { return null; }
    var r = p.get_root ();
    return r != null && r.get_node_type () == Json.NodeType.OBJECT ? r.get_object () : null;
}

public string? jtext (Json.Object o, string name) {
    if (!o.has_member (name)) return null;
    var n = o.get_member (name);
    return n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (string) ? n.get_string () : null;
}

public int64 jnum (Json.Object o, string name) {
    if (!o.has_member (name)) return 0;
    var n = o.get_member (name);
    return n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (int64) ? n.get_int () : 0;
}

public string[] jstrings (Json.Object o, string name) {
    string[] list = {};
    if (!o.has_member (name) || o.get_member (name).get_node_type () != Json.NodeType.ARRAY) return list;
    foreach (var n in o.get_array_member (name).get_elements ())
        if (n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (string)) list += n.get_string ();
    return list;
}

public string json_text (Json.Node node, bool pretty = false) {
    var g = new Json.Generator ();
    g.root = node;
    g.pretty = pretty;
    return g.to_data (null);
}

}

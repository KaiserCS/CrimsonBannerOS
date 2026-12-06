// SPDX-License-Identifier: GPL-3.0-or-later
// Native Slides uses the existing PascalCase .rsslides JSON format.
// Retain the original JSON objects so editing does not discard unknown fields.
namespace Utility {
public class SlidesDocument : Object {
    public Json.Object root;
    public Json.Array slides { get { return root.get_array_member ("Slides"); } }
    public Json.Object images { get { return root.get_object_member ("Images"); } }
    public int width { get { return (int) root.get_int_member ("Width"); } }
    public int height { get { return (int) root.get_int_member ("Height"); } }
    public SlidesDocument () {
        root = new Json.Object ();
        root.set_int_member ("Width", 1280);
        root.set_int_member ("Height", 720);
        root.set_string_member ("Theme", "Crimson Banner");
        root.set_array_member ("Slides", new Json.Array ());
        root.set_object_member ("Images", new Json.Object ());
        slides.add_object_element (make_slide ("Title slide"));
    }
    public static SlidesDocument parse (string data) throws Error {
        var parser = new Json.Parser ();
        parser.load_from_data (data);
        var node = parser.get_root ();
        if (node == null || node.get_node_type () != Json.NodeType.OBJECT)
            throw new IOError.INVALID_DATA ("Not a presentation");
        var o = node.get_object ();
        if (!o.has_member ("Slides") || o.get_member ("Slides").get_node_type () != Json.NodeType.ARRAY)
            throw new IOError.INVALID_DATA ("No slides in the presentation");
        var d = new SlidesDocument ();
        d.root = o;
        if (!o.has_member ("Width") || d.width < 100 || d.width > 16384) o.set_int_member ("Width", 1280);
        if (!o.has_member ("Height") || d.height < 100 || d.height > 16384) o.set_int_member ("Height", 720);
        if (!o.has_member ("Theme")) o.set_string_member ("Theme", "Crimson Banner");
        if (!o.has_member ("Images") || o.get_member ("Images").get_node_type () != Json.NodeType.OBJECT)
            o.set_object_member ("Images", new Json.Object ());
        foreach (var n in d.slides.get_elements ()) {
            if (n.get_node_type () != Json.NodeType.OBJECT) throw new IOError.INVALID_DATA ("Invalid slide");
            var s = n.get_object ();
            if (!s.has_member ("Items") || s.get_member ("Items").get_node_type () != Json.NodeType.ARRAY)
                throw new IOError.INVALID_DATA ("Invalid slide objects");
            foreach (var item in s.get_array_member ("Items").get_elements ())
                if (item.get_node_type () != Json.NodeType.OBJECT) throw new IOError.INVALID_DATA ("Invalid slide object");
        }
        if (d.slides.get_length () == 0) d.slides.add_object_element (d.make_slide ("Blank"));
        return d;
    }
    public string serialize () {
        var n = new Json.Node (Json.NodeType.OBJECT);
        n.set_object (root);
        var g = new Json.Generator ();
        g.set_root (n);
        return g.to_data (null);
    }
    public void save (string path) throws Error {
        File.new_for_path (path).replace_contents (serialize ().data, null, false, FileCreateFlags.NONE, null, null);
    }
    public static string word (Json.Object o, string key, string fallback = "") {
        if (!o.has_member (key)) return fallback;
        var n = o.get_member (key);
        return n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (string) ? (n.get_string () ?? fallback) : fallback;
    }
    public static double number (Json.Object o, string key, double fallback = 0) {
        if (!o.has_member (key)) return fallback;
        var n = o.get_member (key);
        if (n.get_node_type () != Json.NodeType.VALUE) return fallback;
        var t = n.get_value_type ();
        return t == typeof (double) || t == typeof (int64) ? n.get_double () : fallback;
    }
    public static bool flag (Json.Object o, string key) {
        if (!o.has_member (key)) return false;
        var n = o.get_member (key);
        return n.get_node_type () == Json.NodeType.VALUE && n.get_value_type () == typeof (bool) && n.get_boolean ();
    }
    public Json.Object item (string kind, double x, double y, double w, double h, string text = "") {
        var o = new Json.Object ();
        o.set_string_member ("Type", kind);
        o.set_double_member ("X", x); o.set_double_member ("Y", y);
        o.set_double_member ("W", w); o.set_double_member ("H", h);
        o.set_string_member ("Text", text);
        o.set_string_member ("Font", "Sans");
        o.set_double_member ("Size", 32);
        o.set_string_member ("Color", "#1A1A1A");
        o.set_string_member ("Align", "left");
        o.set_string_member ("VAlign", "top");
        return o;
    }
    public Json.Object make_slide (string layout) {
        var s = new Json.Object ();
        s.set_string_member ("Background", "#FFFFFF");
        s.set_string_member ("Transition", "None");
        s.set_string_member ("Notes", "");
        var a = new Json.Array ();
        s.set_array_member ("Items", a);
        if (layout != "Blank") {
            var title = item ("text", width * 0.08, height * 0.08, width * 0.84, height * 0.20);
            title.set_string_member ("Placeholder", "Click to add title");
            title.set_double_member ("Size", 56);
            title.set_boolean_member ("Bold", true);
            a.add_object_element (title);
            var text = item ("text", width * 0.08, height * 0.34, width * (layout == "Two content" ? 0.39 : 0.84), height * 0.52);
            text.set_string_member ("Placeholder", layout == "Title slide" ? "Click to add subtitle" : "Click to add text");
            a.add_object_element (text);
            if (layout == "Two content") {
                var right = item ("text", width * 0.53, height * 0.34, width * 0.39, height * 0.52);
                right.set_string_member ("Placeholder", "Click to add text");
                a.add_object_element (right);
            }
        }
        return s;
    }
}
}

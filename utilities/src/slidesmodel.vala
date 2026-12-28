// SPDX-License-Identifier: GPL-3.0-or-later
// Slides' own file is .cbslides: PascalCase JSON, the same inside as the .rsslides files it saved before.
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
        // Missing properties are valid in older decks. Never silently replace
        // stored content that this version cannot interpret.
        foreach (var key in new string[] { "Width", "Height" }) {
            if (!o.has_member (key)) o.set_int_member (key, key == "Width" ? 1280 : 720);
            double size = number (o, key);
            if (!(size >= 100 && size <= 16384 && size == Math.floor (size)))
                throw new IOError.INVALID_DATA ("Unsupported slide %s. The file was left unchanged.", key.down ());
        }
        if (!o.has_member ("Theme")) o.set_string_member ("Theme", "Crimson Banner");
        if (!o.has_member ("Images")) o.set_object_member ("Images", new Json.Object ());
        else if (o.get_member ("Images").get_node_type () != Json.NodeType.OBJECT)
            throw new IOError.INVALID_DATA ("Cannot read the embedded images. The file was left unchanged.");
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
    public static SlidesDocument open (string path) throws Error {
        return parse (Crimson.Core.read_text (path));
    }
    public void save (string path) throws Error {
        Crimson.Core.replace_text (path, serialize ());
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
        o.set_string_member ("Font", "DejaVu Sans");
        o.set_double_member ("Size", 32);
        o.set_string_member ("Color", "#1A1A1A");
        o.set_string_member ("Align", "left");
        o.set_string_member ("VAlign", "top");
        return o;
    }
    // Layout geometry follows the original 1280×720 Avalonia deck, scaled for custom sizes.
    private Json.Object layout_text (double x, double y, double w, double h, double size,
                                    bool bold, string color, string align, string valign, string hint, bool bullets = false) {
        var o = item ("text", x * width / 1280, y * height / 720, w * width / 1280, h * height / 720);
        o.set_double_member ("Size", size * height / 720);
        o.set_boolean_member ("Bold", bold); o.set_boolean_member ("Bullets", bullets);
        o.set_string_member ("Color", color); o.set_string_member ("Align", align);
        o.set_string_member ("VAlign", valign); o.set_string_member ("Placeholder", hint);
        return o;
    }
    private Json.Object layout_bar (double x, double y, double w, double h, string color) {
        var o = item ("shape", x * width / 1280, y * height / 720, w * width / 1280, h * height / 720);
        o.set_string_member ("Shape", "Rectangle"); o.set_string_member ("Fill", color); return o;
    }
    public Json.Object make_slide (string layout) {
        string[] names = {"Crimson Banner", "Dark", "Ocean", "Forest", "Sunset", "Midnight", "Paper"};
        string[] bgs = {"#FFFFFF", "#1E1E1E", "#E8F1FA", "#F2F7F0", "#FFF4E8", "#0B1D3A", "#F7F3EA"};
        string[] inks = {"#1A1A1A", "#F2F2F2", "#0B2545", "#1B3A2A", "#3A1F0B", "#FFFFFF", "#2B2B2B"};
        string[] accents = {"#C8102E", "#4FA3FF", "#1E6FD9", "#2F855A", "#DD6B20", "#FFC90E", "#6B46C1"};
        int t = 0; for (int i = 0; i < names.length; i++) if (names[i] == word (root, "Theme")) t = i;
        var s = new Json.Object ();
        s.set_string_member ("Background", bgs[t]); s.set_string_member ("Transition", "None"); s.set_string_member ("Notes", "");
        var a = new Json.Array (); s.set_array_member ("Items", a);
        switch (layout.down ()) {
        case "title slide":
            a.add_object_element (layout_text (140, 200, 1000, 160, 66, true, inks[t], "center", "bottom", "Click to add title"));
            a.add_object_element (layout_bar (560, 378, 160, 6, accents[t]));
            a.add_object_element (layout_text (240, 400, 800, 100, 30, false, inks[t], "center", "top", "Click to add subtitle"));
            break;
        case "section header":
            a.add_object_element (layout_bar (0, 0, 44, 720, accents[t]));
            a.add_object_element (layout_text (110, 240, 1000, 140, 60, true, inks[t], "left", "bottom", "Section title"));
            a.add_object_element (layout_text (110, 392, 1000, 90, 28, false, inks[t], "left", "top", "Click to add text"));
            break;
        case "title and content":
        case "two content":
            a.add_object_element (layout_text (80, 40, 1120, 110, 46, true, inks[t], "left", "middle", "Click to add title"));
            a.add_object_element (layout_bar (92, 156, 140, 6, accents[t]));
            if (layout.down () == "two content") {
                a.add_object_element (layout_text (80, 190, 540, 480, 26, false, inks[t], "left", "top", "Click to add text", true));
                a.add_object_element (layout_text (660, 190, 540, 480, 26, false, inks[t], "left", "top", "Click to add text", true));
            } else a.add_object_element (layout_text (80, 190, 1120, 480, 30, false, inks[t], "left", "top", "Click to add text", true));
            break;
        }
        return s;
    }
}
}

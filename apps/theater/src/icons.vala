// SPDX-License-Identifier: GPL-3.0-or-later
// Which picture a site gives of itself: the ones its page names for a phone's home screen or a browser's tab. No GTK or
// network here, so the tests can read pages of their own.
namespace Theater {

public class IconLink : Object {
    public string url;
    public int size;
    public IconLink (string url, int size) { this.url = url; this.size = size; }
}

/// A picture's size as a page writes it: "180x180", several of them, or "any" for a drawing.
private int icon_size (string sizes, int otherwise) {
    int most = 0;
    foreach (var s in sizes.down ().split (" ")) most = int.max (most, s == "any" ? 512 : int.parse (s));
    return most > 0 ? most : otherwise;
}

private string? attribute (string tag, string name) {
    try {
        MatchInfo m;
        if (!new Regex ("\\s" + name + "\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s>]+))", RegexCompileFlags.CASELESS).match (tag, 0, out m)) return null;
        for (int i = 1; i <= 3; i++) { var v = m.fetch (i); if (v != null && v != "") return v.replace ("&amp;", "&").strip (); }
    } catch (RegexError e) { }
    return null;
}

/// The address a page means by a link of its own; null unless it's as safe as the page's.
public string? icon_address (string page, string link) {
    try {
        var u = Uri.resolve_relative (page, link, UriFlags.ENCODED);
        return u.has_prefix ("https://") || (u.has_prefix ("http://") && page.has_prefix ("http://")) ? u : null;
    } catch (Error e) { return null; }
}

/// The best first: large enough for a key across the room, but not needlessly larger.
private void best_first (GenericArray<IconLink> icons) {
    icons.sort_with_data ((a, b) => icon_rank (b.size) - icon_rank (a.size));
}
private int icon_rank (int size) { return size >= 144 ? 10000 - size : size; }

/// The pictures a page's HTML names, and where its manifest is.
public GenericArray<IconLink> icons_in_page (string html, string page, out string? manifest) {
    var icons = new GenericArray<IconLink> ();
    manifest = null;
    try {
        MatchInfo m;
        new Regex ("<link\\b(?:[^>\"']|\"[^\"]*\"|'[^']*')*>", RegexCompileFlags.CASELESS).match (html, 0, out m);
        for (; m.matches (); m.next ()) {
            var tag = m.fetch (0);
            var rel = (attribute (tag, "rel") ?? "").down ().split (" ");
            var href = attribute (tag, "href");
            var url = href != null ? icon_address (page, href) : null;
            if (url == null) continue;
            if ("manifest" in rel) { manifest = url; continue; }
            bool phone = "apple-touch-icon" in rel || "apple-touch-icon-precomposed" in rel;
            if (phone || "icon" in rel) icons.add (new IconLink (url, icon_size (attribute (tag, "sizes") ?? "", phone ? 180 : 32)));
        }
    } catch (RegexError e) { }
    best_first (icons);
    return icons;
}

/// The pictures in a web app's manifest.
public GenericArray<IconLink> icons_in_manifest (string json, string address) {
    var icons = new GenericArray<IconLink> ();
    try {
        var p = new Json.Parser ();
        p.load_from_data (json);
        var r = p.get_root ();
        if (r == null || r.get_node_type () != Json.NodeType.OBJECT) return icons;
        var list = r.get_object ().get_member ("icons");
        if (list == null || list.get_node_type () != Json.NodeType.ARRAY) return icons;
        foreach (var n in list.get_array ().get_elements ()) {
            if (n.get_node_type () != Json.NodeType.OBJECT) continue;
            var o = n.get_object ();
            // (a one-colour shape for a status bar isn't a picture of the site)
            if (o.get_string_member_with_default ("purpose", "any") == "monochrome") continue;
            var url = icon_address (address, o.get_string_member_with_default ("src", ""));
            if (url != null) icons.add (new IconLink (url, icon_size (o.get_string_member_with_default ("sizes", ""), 32)));
        }
    } catch (Error e) { }
    best_first (icons);
    return icons;
}

}

// SPDX-License-Identifier: GPL-3.0-or-later
// Writer's revisions by a local model (LOCAL-AI-PLAN.md, "Writer"): reading the draft that came back, working out
// which words it changes, and changing only those, so the rest keeps its formatting. No GTK, so it's tested alone.
// Offsets are byte offsets into UTF-8 text, as everywhere in Writer's model.
namespace Utility {

/// One change: the old text from start to end becomes with.
public class WEdit : Object {
    public int start;
    public int end;
    public string with = "";
}

/// The draft's paragraphs, from the JSON Models' helper asks the model for; null unless there are exactly count of
/// them, all with words in, so a cut-off or malformed draft is never offered.
public string[]? revision_parse (string json, int count) {
    var parser = new Json.Parser ();
    try { parser.load_from_data (json); } catch (Error e) { return null; }
    var root = parser.get_root ();
    if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return null;
    var o = root.get_object ();
    if (!o.has_member ("paragraphs") || o.get_member ("paragraphs").get_node_type () != Json.NodeType.ARRAY) return null;
    var a = o.get_array_member ("paragraphs");
    if (a.get_length () != count) return null;
    string[] list = {};
    for (uint i = 0; i < count; i++) {
        var n = a.get_element (i);
        if (n.get_value_type () != typeof (string)) return null;
        var t = n.get_string ().replace ("\r\n", "\n").strip ();
        if (t == "") return null;
        list += t;
    }
    return list;
}

/// Words, spaces and single signs.
private string[] revision_tokens (string s) {
    string[] list = {};
    int i = 0, from = 0, was = -1;
    unichar c = 0;
    int at = 0;
    while (s.get_next_char (ref i, out c)) {
        int kind = c.isspace () ? 0 : c.isalnum () || c.ismark () || c == '\'' || c == '’' ? 1 : 2;
        if (was >= 0 && (kind != was || kind == 2)) { list += s.substring (from, at - from); from = at; }
        was = kind;
        at = i;
    }
    if (from < s.length) list += s.substring (from);
    return list;
}

/// What turns before into after, in order: whole words, with changes that only a space parts taken as one.
public GenericArray<WEdit> revision_edits (string before, string after) {
    var edits = new GenericArray<WEdit> ();
    if (before == after) return edits;
    var a = revision_tokens (before);
    var b = revision_tokens (after);
    int head = 0;
    while (head < a.length && head < b.length && a[head] == b[head]) head++;
    int ea = a.length, eb = b.length;
    while (ea > head && eb > head && a[ea - 1] == b[eb - 1]) { ea--; eb--; }
    int n = ea - head, m = eb - head;
    // the longest run of tokens both have, from the end back; a very long paragraph changes as one
    bool whole = (int64) (n + 1) * (m + 1) > 8000000;
    int[,] same = new int[whole ? 1 : n + 1, whole ? 1 : m + 1];
    if (!whole)
        for (int i = n - 1; i >= 0; i--) for (int j = m - 1; j >= 0; j--)
            same[i, j] = a[head + i] == b[head + j] ? same[i + 1, j + 1] + 1 : int.max (same[i + 1, j], same[i, j + 1]);
    int pos = 0;
    for (int i = 0; i < head; i++) pos += a[i].length;
    int x = 0, y = 0;
    WEdit? open = null;
    string between = "";      // the space since the open change, in case the next change follows straight on
    while (x < n || y < m) {
        if (x < n && y < m && !whole && a[head + x] == b[head + y]) {
            if (open != null) {
                if (between == "" && a[head + x].strip () == "") between = a[head + x];
                else { open = null; between = ""; }
            }
            pos += a[head + x].length;
            x++;
            y++;
            continue;
        }
        if (open == null) {
            open = new WEdit ();
            open.start = open.end = pos;
            edits.add (open);
        } else if (between != "") {
            open.with += between;
            open.end = pos;
            between = "";
        }
        if (x < n && (whole || y >= m || same[x + 1, y] >= same[x, y + 1])) {
            pos += a[head + x].length;
            open.end = pos;
            x++;
        } else {
            open.with += b[head + y];
            y++;
        }
    }
    return edits;
}

/// Makes the changes to a paragraph's text from offset on. New words take the format of the words they replace.
public void revision_apply (WPara p, int offset, GenericArray<WEdit> edits) {
    for (int i = edits.length - 1; i >= 0; i--) {
        var e = edits[i];
        int s = offset + e.start, len = e.end - e.start;
        var f = (len > 0 ? p.run_at (s) : null) ?? p.format_at (s);
        f = f.copy_with ("");
        p.remove_range (s, len);
        p.insert (s, e.with, f);
    }
}

/// The changes as Pango markup: what goes struck through, what comes underlined, so neither depends on colour.
public string revision_markup (string before, GenericArray<WEdit> edits) {
    var s = new StringBuilder ();
    int at = 0;
    foreach (var e in edits) {
        s.append (Markup.escape_text (before.substring (at, e.start - at)));
        if (e.end > e.start) s.append ("<span strikethrough=\"true\" alpha=\"60%\">" + Markup.escape_text (before.substring (e.start, e.end - e.start)) + "</span>");
        if (e.with != "") s.append ("<span underline=\"single\" weight=\"bold\">" + Markup.escape_text (e.with) + "</span>");
        at = e.end;
    }
    s.append (Markup.escape_text (before.substring (at)));
    return s.str;
}

/// The figures in a text ("£2,140" gives 2,140; "19:00", "4A"'s 4), each as often as it's there.
private GenericArray<string> revision_figures (string text) {
    var list = new GenericArray<string> ();
    try {
        MatchInfo m;
        new Regex ("\\d+(?:[.,:/]\\d+)*").match (text, 0, out m);
        while (m.matches ()) { list.add (m.fetch (0)); m.next (); }
    } catch (RegexError e) { }
    return list;
}

/// A warning when the figures aren't the same in the draft: which are gone and which are new; "" when they are.
public string revision_figures_note (string before, string after) {
    var old = revision_figures (before);
    var now = revision_figures (after);
    for (int i = old.length - 1; i >= 0; i--)
        for (int j = 0; j < now.length; j++)
            if (now[j] == old[i]) { now.remove_index (j); old.remove_index (i); break; }
    string[] parts = {};
    if (old.length > 0) parts += "leaves out %s".printf (string.joinv (", ", old.data));
    if (now.length > 0) parts += "has %s, which your text doesn't".printf (string.joinv (", ", now.data));
    return parts.length == 0 ? "" : "Check the figures: the draft %s.".printf (string.joinv (" and ", parts));
}

}

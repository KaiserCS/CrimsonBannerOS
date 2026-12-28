// SPDX-License-Identifier: GPL-3.0-or-later
// A text in ProleWiki's library, from the page its server sends: what its box says of it (author, year, where the
// text was taken from), and its words as chapters an EPUB can hold. The website around the text, its styles and its
// pictures are left out.
namespace PeoplesArchive {

/// A page that holds one part of a text.
public class WikiPart : Object {
    public string title;
    /// Its address on the wiki, from the root ("/wiki/Library:…").
    public string path;
    public WikiPart (string title, string path) { this.title = title; this.path = path; }
}

public class WikiText : Object {
    /// The page's name, as addresses have it ("Library:Wage_labour_and_capital"); "" when it isn't a wiki's page.
    public string name = "";
    public string title = "";
    public string author = "";
    /// What its box says, in turn: a name, a value ("First published", "1848").
    public string[] facts { get { return facts_; } }
    /// Where the text was taken from, when the box gives an address.
    public string origin = "";
    /// The pages its contents lead to, when the text is spread over several.
    public GenericArray<WikiPart> parts = new GenericArray<WikiPart> ();
    /// The page this one only points to, by its address from the root; "" for most.
    public string redirect = "";
    /// Its chapters: a title and XHTML, in turn, as Samples.write_epub takes them.
    public string[] chapters { get { return chapters_; } }

    private string[] facts_ = {};
    private string[] chapters_ = {};
    private GenericArray<StringBuilder> bodies = new GenericArray<StringBuilder> ();
    private GenericArray<string> titles = new GenericArray<string> ();
    private HashTable<string, int> places = new HashTable<string, int> (str_hash, str_equal);   // an id → its chapter
    private GenericSet<string> headings = new GenericSet<string> (str_hash, str_equal);
    private bool split;
    private int open = 0;               // elements begun and not ended: a chapter can't start inside one

    /// split: a chapter for each main heading. first: how many chapters come before these in the book.
    public WikiText (string html, bool split = true, int first = 0) {
        this.split = split;
        Html.Doc* doc = Html.Doc.read_memory ((char[]) html.data, html.length, "", "utf-8",
            Html.ParserOption.RECOVER | Html.ParserOption.NOERROR | Html.ParserOption.NOWARNING | Html.ParserOption.NONET);
        if (doc == null) return;
        Xml.Node* root = doc->get_root_element ();
        Xml.Node* content = root != null ? find (root, "mw-parser-output") : null;
        if (content != null) {
            name = page_name (html);
            Xml.Node* box = find (content, "infobox");
            if (box != null) read_box (box);
            if (title == "") title = plain_title (name);
            find_parts (content);
            Xml.Node* on = find (content, "redirectText");
            Xml.Node* link = on != null ? X.descendant (on, "a") : null;
            var to = link != null ? X.attr (link, "title") : null;
            if (to != null && to.has_prefix ("Library:")) redirect = "/wiki/" + Uri.escape_string (to.replace (" ", "_"), "/:,()!*@$;~", false);
            begin (title);
            walk (content);
            finish (first);
        }
        delete doc;
    }

    /// Whether the text is on the pages its contents lead to, rather than on this one. Some pages have both: every
    /// part one after another, under its own heading.
    public bool in_parts { get { return parts.length > 0 && !holds (parts); } }

    /// Whether these parts are here already, most of them under headings of their own.
    public bool holds (GenericArray<WikiPart> some) {
        int here = 0;
        for (int i = 0; i < some.length; i++) if (headings.contains (key (some[i].title))) here++;
        return here > 0 && here * 2 >= some.length;
    }

    /// "Library:Karl_Marx/Capital,_vol._I" → "Capital, vol. I".
    public static string plain_title (string name) {
        string n = name;
        if (n.has_prefix ("Library:")) n = n.substring (8);
        return n.substring (n.last_index_of_char ('/') + 1).replace ("_", " ").strip ();
    }

    private static string page_name (string html) {
        MatchInfo m;
        if (!/"wgPageName":("(?:[^"\\]|\\.)*")/.match (html, 0, out m)) return "";
        try {
            var p = new Json.Parser ();
            p.load_from_data ("[" + m.fetch (1) + "]");
            return p.get_root ().get_array ().get_string_element (0);
        } catch (Error e) { return ""; }
    }

    // ───────── what's where ─────────

    internal static bool has_class (Xml.Node* n, string c) {
        var v = X.attr (n, "class");
        return v != null && c in v.split (" ");
    }

    /// The first element of a class under a node.
    internal static Xml.Node* find (Xml.Node* n, string c) {
        for (Xml.Node* k = n->children; k != null; k = k->next) {
            if (k->type != Xml.ElementType.ELEMENT_NODE) continue;
            if (has_class (k, c)) return k;
            Xml.Node* d = find (k, c);
            if (d != null) return d;
        }
        return null;
    }

    private void read_box (Xml.Node* box) {
        foreach (var row in X.collect (box, "tr")) {
            Xml.Node* th = X.child (row, "th");
            Xml.Node* td = X.child (row, "td");
            if (th == null) continue;
            var label = words (th);
            if (td == null) { if (title == "") title = label; continue; }
            var value = words (td);
            if (label == "" || value == "") continue;
            facts_ += label; facts_ += value;
            var l = label.down ();
            if (l == "author" || l == "authors") author = value;
            if (l == "source" && origin == "")
                foreach (var a in X.collect (td, "a")) {
                    var to = X.attr (a, "href") ?? "";
                    if (to.has_prefix ("https://") || to.has_prefix ("http://")) { origin = to; break; }
                }
        }
    }

    /// An element's text, a line break in it as a comma.
    internal static string words (Xml.Node* n) {
        var sb = new StringBuilder ();
        gather (n, sb);
        return Book.clean (sb.str);
    }

    private static void gather (Xml.Node* n, StringBuilder sb) {
        for (Xml.Node* k = n->children; k != null; k = k->next) {
            if (k->type == Xml.ElementType.TEXT_NODE) sb.append (k->content ?? "");
            else if (X.named (k, "br")) { if (Book.clean (sb.str) != "" && k->next != null) sb.append (", "); }
            else if (k->type == Xml.ElementType.ELEMENT_NODE && !X.named (k, "style") && !X.named (k, "script")) gather (k, sb);
        }
    }

    /// The path a link on the wiki leads to, without its fragment; null for anything but a page of the library.
    internal static string? library_path (Xml.Node* a) {
        var to = X.attr (a, "href");
        if (to == null || !to.has_prefix ("/wiki/Library:")) return null;
        return without_fragment (to);
    }

    internal static string without_fragment (string address) {
        int hash = address.index_of_char ('#');
        if (hash < 0) return address;
        return address.substring (0, hash);
    }

    private void find_parts (Xml.Node* content) {
        // contents may name the text without its author's folder ("Library:Capital,_vol._I/…")
        var own = name + "/";
        var brief = "Library:" + name.substring (name.last_index_of_char ('/') + 1) + "/";
        var seen = new GenericSet<string> (str_hash, str_equal);
        foreach (var a in X.collect (content, "a")) {
            var path = library_path (a);
            if (path == null || seen.contains (path)) continue;
            var to = Uri.unescape_string (path.substring (6)) ?? "";
            if (!to.has_prefix (own) && !to.has_prefix (brief)) continue;
            seen.add (path);
            var t = words (a);
            if (t == "") t = plain_title (to);
            parts.add (new WikiPart (t, path));
        }
    }

    /// A title for comparing: its letters and digits, without a number in front ("1 The commodity").
    private static string key (string s) {
        var sb = new StringBuilder ();
        unichar c;
        for (int i = 0; s.get_next_char (ref i, out c);) if (c.isalpha () || c.isdigit () && sb.len > 0) sb.append_unichar (c.tolower ());
        return sb.len > 0 ? sb.str : s;
    }

    // ───────── its words ─────────

    private void begin (string t) {
        titles.add (t);
        bodies.add (new StringBuilder ());
    }

    private StringBuilder now { get { return bodies[bodies.length - 1]; } }

    private static bool left_out (Xml.Node* n) {
        switch (n->name.down ()) {
        case "style": case "script": case "audio": case "video": case "iframe": case "object": case "form": case "input":
        case "button": case "meta": case "link": case "img": case "noscript":
            return true;
        }
        var style = (X.attr (n, "style") ?? "").replace (" ", "");
        if (style.contains ("display:none")) return true;
        foreach (var c in (X.attr (n, "class") ?? "").split (" "))
            switch (c) {
            case "infobox": case "sidebar": case "toc": case "book-toc": case "template-toc": case "navbox": case "metadata": case "ambox":
            case "noprint": case "mw-editsection": case "mw-empty-elt": case "mw-cite-backlink": case "citizen-section-indicator":
                return true;
            }
        return false;
    }

    private void walk (Xml.Node* parent) {
        for (Xml.Node* n = parent->children; n != null; n = n->next) {
            if (n->type == Xml.ElementType.TEXT_NODE || n->type == Xml.ElementType.CDATA_SECTION_NODE) {
                now.append (escaped (n->content ?? ""));
                continue;
            }
            if (n->type != Xml.ElementType.ELEMENT_NODE || left_out (n)) continue;
            var tag = n->name.down ();
            var id = X.attr (n, "id") ?? "";
            switch (tag) {
            case "h1": case "h2":
                var t = words_shown (n);
                if (t == "") break;
                headings.add (key (t));
                if (split && open == 0) { begin (t); note_ids (n); }
                else element (n, "h3", id);
                break;
            case "h3": case "h4": case "h5": case "h6":
                headings.add (key (words_shown (n)));
                element (n, tag, id);
                break;
            case "p":
                if (words_shown (n) != "") element (n, tag, id);
                break;
            case "blockquote": case "ul": case "ol": case "li": case "pre": case "table": case "tr": case "td": case "th":
            case "caption": case "figcaption": case "dl": case "dt": case "dd": case "em": case "i": case "cite": case "strong":
            case "b": case "sup": case "sub": case "small": case "code":
                element (n, tag, id);
                break;
            case "br":
                // not at the start of a paragraph, where it would be an empty line
                if (now.len < 3 || now.str.offset (now.len - 3) != "<p>") now.append ("<br/>");
                break;
            case "hr":
                now.append ("<hr/>");
                break;
            case "a":
                var to = X.attr (n, "href") ?? "";
                bool within = to.has_prefix ("#") && to.length > 1;
                if (!within && !to.has_prefix ("https://") && !to.has_prefix ("http://")) { walk (n); break; }
                // where a note is isn't known until the whole page is read
                now.append (within ? "<a href=\"\x01" + escaped (to.substring (1), true) + "\x02\">" : "<a href=\"" + escaped (to, true) + "\">");
                open++;
                walk (n);
                open--;
                now.append ("</a>");
                break;
            case "div": case "section": case "center": case "article": case "figure":
                // one that holds main headings is only there for the website's layout
                if (X.descendant (n, "h2") != null || X.descendant (n, "h1") != null) walk (n);
                else element (n, "div", id);
                break;
            default:
                if (id != "") places[id] = bodies.length - 1;
                walk (n);
                break;
            }
        }
    }

    private void element (Xml.Node* n, string tag, string id) {
        now.append ("<" + tag);
        if (id != "" && !places.contains (id)) {
            places[id] = bodies.length - 1;
            now.append (" id=\"" + escaped (id, true) + "\"");
        }
        now.append (">");
        open++;
        walk (n);
        open--;
        now.append ("</" + tag + ">");
    }

    /// The ids in a heading that became a chapter's title: they lead to the chapter.
    private void note_ids (Xml.Node* n) {
        var id = X.attr (n, "id");
        if (id != null) places[id] = bodies.length - 1;
        for (Xml.Node* k = n->children; k != null; k = k->next) if (k->type == Xml.ElementType.ELEMENT_NODE) note_ids (k);
    }

    /// An element's text without the parts that are left out.
    private static string words_shown (Xml.Node* n) {
        var sb = new StringBuilder ();
        shown (n, sb);
        return Book.clean (sb.str);
    }

    private static void shown (Xml.Node* n, StringBuilder sb) {
        for (Xml.Node* k = n->children; k != null; k = k->next) {
            if (k->type == Xml.ElementType.TEXT_NODE) sb.append (k->content ?? "");
            else if (k->type == Xml.ElementType.ELEMENT_NODE && !left_out (k)) shown (k, sb);
        }
    }

    /// Text for XML, or an attribute's value, without the characters XML can't hold.
    private static string escaped (string s, bool value = false) {
        var sb = new StringBuilder.sized (s.length + 16);
        unichar c;
        for (int i = 0; s.get_next_char (ref i, out c);) {
            if (c == '&') sb.append ("&amp;");
            else if (c == '<') sb.append ("&lt;");
            else if (c == '>') sb.append ("&gt;");
            else if (c == '"' && value) sb.append ("&quot;");
            else if (c >= 32 && c != 0xFFFE && c != 0xFFFF || c == '\n' || c == '\t') sb.append_unichar (c);
        }
        return sb.str;
    }

    private void finish (int first) {
        // a chapter with nothing in it goes, and those after it move up
        var numbers = new int[bodies.length];
        int kept = 0;
        for (int i = 0; i < bodies.length; i++) {
            numbers[i] = kept;
            if (!blank (bodies[i].str)) kept++;
        }
        for (int i = 0; i < bodies.length; i++) {
            if (blank (bodies[i].str)) continue;
            chapters_ += titles[i];
            chapters_ += linked (bodies[i].str, i, numbers, first);
        }
    }

    // GLib's regular expressions check the whole text again at every match, which takes minutes for a long chapter: these
    // two go through it once

    /// Whether there are no words in it, only elements and space.
    private static bool blank (string body) {
        bool tag = false;
        for (char* p = (char*) body; *p != 0; p++) {
            if (*p == '<') tag = true;
            else if (*p == '>') tag = false;
            else if (!tag && !(*p).isspace ()) return false;
        }
        return true;
    }

    private string linked (string body, int here, int[] numbers, int first) {
        var sb = new StringBuilder.sized (body.length + 64);
        unowned string rest = body;
        int at;
        while ((at = rest.index_of_char ('\x01')) >= 0) {
            int end = rest.index_of_char ('\x02', at);
            var id = rest.substring (at + 1, end - at - 1);
            var raw = Web.decode (id);
            sb.append_len (rest, at);
            if (places.contains (raw) && places[raw] != here) sb.append ("chapter-%d.xhtml".printf (first + numbers[places[raw]] + 1));
            sb.append ("#" + id);
            rest = rest.offset (end + 1);
        }
        sb.append (rest);
        return sb.str;
    }
}

}

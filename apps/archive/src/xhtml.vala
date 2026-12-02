// SPDX-License-Identifier: GPL-3.0-or-later
// An EPUB chapter (XHTML) as blocks: headings, paragraphs, quotes, lists, pictures, with italic, bold and
// monospaced runs. Styling the book itself brings (CSS) is left out: the reading room sets the type.
namespace PeoplesArchive {

namespace Xhtml {

struct Style {
    bool italic;
    bool bold;
    bool mono;
    bool small;
    string? link;
    bool pre;
    int quote;
    int list;
}

public GenericArray<Block> to_blocks (string xhtml, string dir) {
    var w = new Walker (dir);
    try {
        var doc = new XDoc (xhtml);
        Xml.Node* body = doc.first ("body");
        if (body == null) body = doc.root;
        w.walk (body, Style ());
    } catch (Error e) { }
    w.flush ();
    return w.blocks;
}

/// HTML's named characters (&nbsp;, &mdash;…) as numbers, which XML reads without HTML's list.
public string entities (string text) {
    try {
        return /&([A-Za-z][A-Za-z0-9]*);/.replace_eval (text, -1, 0, 0, (m, sb) => {
            var name = m.fetch (1);
            if (name == "amp" || name == "lt" || name == "gt" || name == "quot" || name == "apos") { sb.append (m.fetch (0)); return false; }
            unowned Html.EntityDesc? e = Html.EntityDesc.lookup (name);
            if (e != null) sb.append ("&#%u;".printf (e.value));
            return false;
        });
    } catch (RegexError e) { return text; }
}

class Walker {
    private string dir;
    private Block? cur;
    private string? anchor;
    private int counters[16];
    public GenericArray<Block> blocks = new GenericArray<Block> ();

    public Walker (string dir) { this.dir = dir; }

    public void flush () {
        if (cur == null) return;
        var b = cur; cur = null;
        // no space at the edges of a block
        while (b.runs.length > 0 && b.runs[b.runs.length - 1].text.chomp ().length == 0) b.runs.remove_index (b.runs.length - 1);
        if (b.runs.length > 0 && b.kind != BlockKind.PREFORMATTED) {
            var last = b.runs[b.runs.length - 1];
            last.text = last.text.chomp ();
        }
        if (b.text.strip ().length == 0) return;
        blocks.add (b);
    }

    private void start (BlockKind kind, int level, Style s) {
        flush ();
        if (kind == BlockKind.PARAGRAPH && s.quote > 0) { kind = BlockKind.QUOTE; level = s.quote; }
        cur = new Block (kind, level);
        cur.anchor = anchor;
        anchor = null;
    }

    private static bool html_space (char c) { return c == ' ' || c == '\t' || c == '\r' || c == '\n' || c == '\f'; }

    private void text (string t0, Style s) {
        var t = t0;
        // HTML's own whitespace only: a no-break space (&nbsp;) stays
        if (!s.pre) {
            var sb = new StringBuilder ();
            bool sp = false;
            for (int i = 0; i < t.length; i++) {
                char c = t[i];
                if (html_space (c)) { if (!sp) sb.append_c (' '); sp = true; }
                else { sb.append_c (c); sp = false; }
            }
            t = sb.str;
        }
        if (cur == null) {
            if (t.strip ().length == 0) return;
            start (BlockKind.PARAGRAPH, 0, s);
        }
        if (!s.pre && (cur.runs.length == 0 || cur.runs[cur.runs.length - 1].text.has_suffix (" ") || cur.runs[cur.runs.length - 1].text.has_suffix ("\n"))) {
            int i = 0;
            while (i < t.length && html_space (t[i])) i++;
            t = t.substring (i);
        }
        if (t.length == 0) return;
        var run = new Run (t, s.italic, s.bold, s.mono || s.pre, s.small, s.link);
        if (cur.runs.length > 0 && cur.runs[cur.runs.length - 1].same_style (run))
            cur.runs[cur.runs.length - 1].text += t;
        else cur.runs.add (run);
    }

    public void walk (Xml.Node* node, Style s) {
        for (Xml.Node* n = node->children; n != null; n = n->next) {
            if (n->type == Xml.ElementType.TEXT_NODE || n->type == Xml.ElementType.CDATA_SECTION_NODE) {
                text (n->content ?? "", s);
                continue;
            }
            if (n->type != Xml.ElementType.ELEMENT_NODE) continue;
            var name = n->name.down ();
            var id = X.attr (n, "id");
            if (id != null && id.length > 0 && cur == null) anchor = id;
            Style t = s;
            switch (name) {
            case "head": case "script": case "style": case "title": case "noscript": case "template":
                break;
            case "h1": case "h2": case "h3": case "h4": case "h5": case "h6":
                start (BlockKind.HEADING, name[1] - '0', s);
                t.bold = true;
                walk (n, t);
                flush ();
                break;
            case "p":
                start (BlockKind.PARAGRAPH, 0, s);
                walk (n, s);
                flush ();
                break;
            case "blockquote":
                flush ();
                t.quote = s.quote + 1;
                walk (n, t);
                flush ();
                break;
            case "ul": case "ol":
                flush ();
                if (s.list + 1 < counters.length) counters[s.list + 1] = name == "ol" ? 1 : 0;
                t.list = s.list + 1;
                walk (n, t);
                flush ();
                break;
            case "li":
                start (BlockKind.LIST_ITEM, int.max (1, s.list), s);
                int depth = int.min (int.max (1, s.list), counters.length - 1);
                Style plain = s;
                plain.italic = false; plain.bold = false;
                text (counters[depth] > 0 ? "%d. ".printf (counters[depth]++) : "• ", plain);
                walk (n, s);
                flush ();
                break;
            case "pre":
                start (BlockKind.PREFORMATTED, 0, s);
                t.pre = true; t.mono = true;
                walk (n, t);
                flush ();
                break;
            case "hr":
                flush ();
                blocks.add (new Block (BlockKind.RULE));
                break;
            case "br":
                if (cur != null) cur.runs.add (new Run ("\n", false, false, s.pre));
                break;
            case "img": case "image":
                var src = X.attr (n, "src");
                if (src == null) src = X.attr (n, "href");      // SVG's xlink:href
                if (src != null && src.length > 0 && !src.has_prefix ("data:")) {
                    flush ();
                    var b = new Block (BlockKind.IMAGE);
                    b.image = Book.join_path (dir, src);
                    blocks.add (b);
                } else {
                    var alt = X.attr (n, "alt");
                    if (alt != null && alt.length > 0) text (alt, s);
                }
                break;
            case "figcaption": case "caption":
                start (BlockKind.CAPTION, 0, s);
                t.italic = true;
                walk (n, t);
                flush ();
                break;
            case "table":
                flush ();
                foreach (var row in table_rows (n)) {
                    start (BlockKind.PARAGRAPH, 0, s);
                    bool first = true;
                    for (Xml.Node* cell = row->children; cell != null; cell = cell->next) {
                        if (!X.is (cell, "td") && !X.is (cell, "th")) continue;
                        if (!first) text (" · ", s);
                        first = false;
                        Style c = s;
                        c.bold = s.bold || X.is (cell, "th");
                        walk (cell, c);
                    }
                    flush ();
                }
                break;
            case "div": case "section": case "article": case "header": case "footer": case "main": case "aside":
            case "figure": case "nav": case "address": case "center": case "dl": case "dd": case "dt": case "body": case "svg":
                flush ();
                walk (n, s);
                flush ();
                break;
            case "em": case "i": case "cite": case "dfn": case "var":
                t.italic = !s.italic;
                walk (n, t);
                break;
            case "strong": case "b":
                t.bold = true;
                walk (n, t);
                break;
            case "code": case "tt": case "kbd": case "samp":
                t.mono = true;
                walk (n, t);
                break;
            case "sup": case "sub": case "small":
                t.small = true;
                walk (n, t);
                break;
            case "a":
                var href = X.attr (n, "href");
                if (href != null) t.link = href;
                walk (n, t);
                break;
            default:
                walk (n, s);
                break;
            }
        }
    }

    private static Xml.Node*[] table_rows (Xml.Node* table) {
        Xml.Node*[] rows = {};
        X.collect (table, "tr", ref rows);
        return rows;
    }
}

}
}

// SPDX-License-Identifier: GPL-3.0-or-later
// An article's HTML, as a feed gives it, turned into text to read: headings, paragraphs, quotes, lists and
// preformatted lines, with italic, bold, monospaced and linked runs. The site's styles, scripts, frames and forms are
// left out, and so are its pictures: loading them would tell the site (and whoever it shares them with) who is
// reading, and when. A picture's description stays, as a line of text. The walker follows People's Archive's
// (apps/archive/src/xhtml.vala), which reads books' XHTML; this one reads the looser HTML feeds carry.
namespace News {

public enum BlockKind { PARAGRAPH, HEADING, QUOTE, LIST_ITEM, PREFORMATTED, RULE, PICTURE }

public class Run : Object {
    public string text;
    public bool italic;
    public bool bold;
    public bool mono;
    /// An address on the web (http, https or mailto) when the run is a link.
    public string? link;

    public Run (string text, bool italic = false, bool bold = false, bool mono = false, string? link = null) {
        this.text = text; this.italic = italic; this.bold = bold; this.mono = mono; this.link = link;
    }

    public bool same_style (Run o) { return italic == o.italic && bold == o.bold && mono == o.mono && link == o.link; }
}

public class Block : Object {
    public BlockKind kind;
    /// A heading's level (1–6), or how deep a quote or list item is.
    public int level;
    public GenericArray<Run> runs = new GenericArray<Run> ();

    public Block (BlockKind kind, int level = 0) { this.kind = kind; this.level = level; }

    public string text {
        owned get {
            var b = new StringBuilder ();
            foreach (var r in runs) b.append (r.text);
            return b.str;
        }
    }
}

/// What an article's HTML comes to: its blocks, and how many pictures were left out.
public class Body : Object {
    public GenericArray<Block> blocks = new GenericArray<Block> ();
    public int pictures;

    const int HTML_OPTIONS = Html.ParserOption.RECOVER | Html.ParserOption.NOERROR | Html.ParserOption.NOWARNING | Html.ParserOption.NONET;

    /// An article's HTML (or plain text: paragraphs at blank lines) as blocks; links are made whole from base_url.
    public static Body read (string html, string base_url) {
        var body = new Body ();
        var t = html.strip ();
        if (t.length == 0) return body;
        if (!looks_like_html (t)) {
            foreach (var para in t.replace ("\r", "").split ("\n\n")) {
                var p = Feeds.clean (para);
                if (p.length == 0) continue;
                var b = new Block (BlockKind.PARAGRAPH);
                b.runs.add (new Run (p));
                body.blocks.add (b);
            }
            return body;
        }
        var w = new Walker (body, base_url);
        Html.Doc* doc = Html.Doc.read_doc ("<html><body>" + t + "</body></html>", base_url, "utf-8", HTML_OPTIONS);
        if (doc != null) {
            Xml.Node* root = doc->get_root_element ();
            if (root != null) w.walk (root, RunStyle ());
            delete doc;
        }
        w.flush ();
        return body;
    }

    /// An article's HTML as a line or two of plain text, at most max characters.
    public static string plain (string html, int max = 280) {
        var t = html.strip ();
        if (t.length == 0) return "";
        if (!looks_like_html (t)) return Feeds.trim (Feeds.clean (t), max);
        var b = new StringBuilder ();
        var body = read (t, "about:blank");
        foreach (var block in body.blocks) {
            if (block.kind == BlockKind.PICTURE || block.kind == BlockKind.RULE) continue;
            if (b.len > 0) b.append_c (' ');
            b.append (block.text);
            if (b.len > max * 4) break;
        }
        return Feeds.trim (Feeds.clean (b.str), max);
    }

    /// Tags, or HTML's characters (a feed's plain text is often escaped once more than it needs).
    static bool looks_like_html (string t) {
        if (t.contains ("&") && (t.contains (";"))) return true;
        return /<\/?[a-zA-Z][a-zA-Z0-9]*[\s>\/]/.match (t);
    }
}

struct RunStyle {
    bool italic;
    bool bold;
    bool mono;
    bool pre;
    string? link;
    int quote;
    int list;
}

class Walker {
    private Body body;
    private string base_url;
    private Block? cur;
    private int counters[8];

    public Walker (Body body, string base_url) { this.body = body; this.base_url = base_url; }

    public void flush () {
        if (cur == null) return;
        var b = cur;
        cur = null;
        while (b.runs.length > 0 && b.runs[b.runs.length - 1].text.chomp ().length == 0) b.runs.remove_index (b.runs.length - 1);
        if (b.runs.length > 0 && b.kind != BlockKind.PREFORMATTED) {
            var last = b.runs[b.runs.length - 1];
            last.text = last.text.chomp ();
        }
        if (b.text.strip ().length == 0) return;
        body.blocks.add (b);
    }

    private void start (BlockKind kind, int level, RunStyle s) {
        flush ();
        if (kind == BlockKind.PARAGRAPH && s.quote > 0) { kind = BlockKind.QUOTE; level = s.quote; }
        cur = new Block (kind, level);
    }

    private static bool html_space (char c) { return c == ' ' || c == '\t' || c == '\r' || c == '\n' || c == '\f'; }

    private void text (string t0, RunStyle s) {
        var t = t0;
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
        var run = new Run (t, s.italic, s.bold, s.mono || s.pre, s.link);
        if (cur.runs.length > 0 && cur.runs[cur.runs.length - 1].same_style (run)) cur.runs[cur.runs.length - 1].text += t;
        else cur.runs.add (run);
    }

    /// A link's address, when it's one to follow: on the web, or an email address.
    private string? link_of (string? href) {
        if (href == null || href.strip ().length == 0 || href.strip ().has_prefix ("#")) return null;
        var abs = Feeds.absolute (base_url, href);
        var low = abs.down ();
        return low.has_prefix ("https://") || low.has_prefix ("http://") || low.has_prefix ("mailto:") ? abs : null;
    }

    /// A tracking pixel (a picture one or two points across) isn't a picture.
    private static bool tiny (Xml.Node* n) {
        var w = Feeds.attr (n, "width"), h = Feeds.attr (n, "height");
        return (w != null && int.parse (w) > 0 && int.parse (w) <= 2) || (h != null && int.parse (h) > 0 && int.parse (h) <= 2);
    }

    public void walk (Xml.Node* node, RunStyle s) {
        for (Xml.Node* n = node->children; n != null; n = n->next) {
            if (n->type == Xml.ElementType.TEXT_NODE || n->type == Xml.ElementType.CDATA_SECTION_NODE) {
                text (n->content ?? "", s);
                continue;
            }
            if (n->type != Xml.ElementType.ELEMENT_NODE) continue;
            var name = n->name.down ();
            RunStyle t = s;
            switch (name) {
            case "head": case "script": case "style": case "title": case "noscript": case "template": case "iframe":
            case "object": case "embed": case "form": case "button": case "input": case "select": case "textarea":
            case "svg": case "canvas": case "audio": case "video": case "map": case "nav":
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
                RunStyle plain = s;
                plain.italic = false; plain.bold = false; plain.link = null;
                if (counters[depth] > 0) text ("%d. ".printf (counters[depth]++), plain);
                else text ("• ", plain);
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
                body.blocks.add (new Block (BlockKind.RULE));
                break;
            case "br":
                if (cur != null) cur.runs.add (new Run ("\n", false, false, s.pre));
                break;
            case "img": case "picture":
                if (name == "picture") { walk (n, s); break; }    // its <img> is the picture; <source>s are skipped
                if (tiny (n)) break;
                body.pictures++;
                var alt = Feeds.clean (Feeds.attr (n, "alt") ?? "");
                if (alt.length > 0) {
                    flush ();
                    var b = new Block (BlockKind.PICTURE);
                    b.runs.add (new Run (alt, true));
                    body.blocks.add (b);
                }
                break;
            case "figcaption": case "caption":
                start (BlockKind.PARAGRAPH, 0, s);
                t.italic = true;
                walk (n, t);
                flush ();
                break;
            case "table":
                flush ();
                foreach (var row in rows (n)) {
                    start (BlockKind.PARAGRAPH, 0, s);
                    bool first = true;
                    for (Xml.Node* cell = row->children; cell != null; cell = cell->next) {
                        if (cell->type != Xml.ElementType.ELEMENT_NODE || (cell->name.down () != "td" && cell->name.down () != "th")) continue;
                        if (!first) text (" · ", s);
                        first = false;
                        RunStyle c = s;
                        c.bold = s.bold || cell->name.down () == "th";
                        walk (cell, c);
                    }
                    flush ();
                }
                break;
            case "div": case "section": case "article": case "header": case "footer": case "main": case "aside":
            case "figure": case "address": case "center": case "dl": case "dd": case "dt": case "body": case "html":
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
            case "a":
                var link = link_of (Feeds.attr (n, "href"));
                if (link != null) t.link = link;
                walk (n, t);
                break;
            default:
                walk (n, s);
                break;
            }
        }
    }

    /// A table's rows, inside its head, body and foot or not.
    private static Xml.Node*[] rows (Xml.Node* table) {
        Xml.Node*[] list = {};
        for (Xml.Node* c = table->children; c != null; c = c->next) {
            if (c->type != Xml.ElementType.ELEMENT_NODE) continue;
            var name = c->name.down ();
            if (name == "tr") list += c;
            else if (name == "thead" || name == "tbody" || name == "tfoot")
                for (Xml.Node* r = c->children; r != null; r = r->next)
                    if (r->type == Xml.ElementType.ELEMENT_NODE && r->name.down () == "tr") list += r;
        }
        return list;
    }
}

}

// SPDX-License-Identifier: GPL-3.0-or-later
// A news feed and its articles, read from what a site publishes for reading apps: RSS 2.0, RSS 1.0 (RDF) and Atom,
// with libxml2. Also how a site's page names its feed (<link rel="alternate">), and lists of feeds to move between
// readers (OPML). Nothing here uses the network or GTK, so the tests run anywhere.
namespace News {

public class Article : Object {
    /// The feed's own name for it (RSS guid, Atom id), else its address, else its title.
    public string id = "";
    public string title = "";
    /// The article on its site.
    public string link = "";
    public string author = "";
    /// The HTML the feed gives (the whole article, or a summary), shown as text: no pictures, no styles.
    public string content = "";
    /// A line or two of plain text, for the list.
    public string summary = "";
    /// When it was published, in seconds since 1970 (0: the feed didn't say).
    public int64 published;
    /// When News first saw it.
    public int64 found;
    /// When News last saw it in the feed: articles gone from the feed are let go after a while, unless saved.
    public int64 seen;
    public bool read;
    public bool saved;
    /// The feed it's from (kept by the feed, so not a reference that keeps it).
    public weak Feed? feed;

    /// When it's sorted by: its date, else when News found it.
    public int64 when { get { return published > 0 ? published : found; } }
}

public class Feed : Object {
    /// The feed's address: how News knows it.
    public string url = "";
    public string title = "";
    /// The site the feed belongs to.
    public string site = "";
    public string description = "";
    /// What the server said last time, to ask only for what changed (ETag, Last-Modified).
    public string etag = "";
    public string modified = "";
    /// When it was last checked, and what went wrong then (empty: nothing).
    public int64 checked;
    public string problem = "";
    public GenericArray<Article> articles = new GenericArray<Article> ();

    public string name { owned get { return title.length > 0 ? title : Feeds.host_of (url); } }

    public Article? find (string id) {
        foreach (var a in articles) if (a.id == id) return a;
        return null;
    }

    public int unread () {
        int n = 0;
        foreach (var a in articles) if (!a.read) n++;
        return n;
    }

    public void sort () {
        articles.sort ((a, b) => a.when > b.when ? -1 : a.when < b.when ? 1 : 0);
    }
}

public errordomain FeedError {
    /// It isn't RSS or Atom.
    NOT_A_FEED
}

namespace Feeds {

/// What libxml2 is told for every document: carry on through mistakes, never fetch anything named inside it.
const int XML_OPTIONS = Xml.ParserOption.RECOVER | Xml.ParserOption.NONET | Xml.ParserOption.NOERROR | Xml.ParserOption.NOWARNING;

public string host_of (string url) {
    try {
        var h = Uri.parse (url, UriFlags.NONE).get_host ();
        if (h != null && h.length > 0) return h.has_prefix ("www.") ? h.substring (4) : h;
    } catch (Error e) { }
    return url;
}

/// What a person typed as a web address: "example.org" is https://example.org/, feed:// is https://. Null when it
/// can't be one (another scheme, no host).
public string? address (string typed) {
    var t = typed.strip ();
    if (t.length == 0 || t.contains (" ")) return null;
    if (t.has_prefix ("feed://")) t = "https://" + t.substring (7);
    else if (t.has_prefix ("feed:")) t = t.substring (5);
    if (!t.contains ("://")) {
        // another scheme (mailto:, javascript:) isn't a site; a host's port (localhost:8080) is
        int colon = t.index_of_char (':');
        int slash = t.index_of_char ('/');
        if (colon >= 0 && (slash < 0 || colon < slash)) {
            var port = t.substring (colon + 1, (slash < 0 ? t.length : slash) - colon - 1);
            if (port.length == 0 || !/^[0-9]+$/.match (port)) return null;
        }
        t = "https://" + t;
    }
    try {
        var u = Uri.parse (t, UriFlags.NONE);
        var scheme = u.get_scheme ();
        var host = u.get_host ();
        if ((scheme != "https" && scheme != "http") || host == null || host.length == 0 || !host.contains (".") && host != "localhost") return null;
        if (u.get_path () == "") t = u.to_string () + "/";
        return t;
    } catch (Error e) { return null; }
}

/// An address from a link in a feed or a page.
public string absolute (string base_url, string href) {
    var h = href.strip ();
    if (h.length == 0) return "";
    try { return Uri.resolve_relative (base_url, h, UriFlags.PARSE_RELAXED); }
    catch (Error e) { return h; }
}

/// HTML's named characters (&nbsp;, &mdash;…) as numbers, which XML reads without HTML's list. Feeds often use them.
public string numeric_entities (string text) {
    try {
        return new Regex ("&([A-Za-z][A-Za-z0-9]*);", RegexCompileFlags.RAW).replace_eval (text, text.length, 0, 0, (m, sb) => {
            var name = m.fetch (1);
            if (name == "amp" || name == "lt" || name == "gt" || name == "quot" || name == "apos") { sb.append (m.fetch (0)); return false; }
            Html.EntityDesc* e = Html.EntityDesc.lookup (name);
            if (e != null) sb.append ("&#%u;".printf (e->value));
            return false;
        });
    } catch (RegexError e) { return text; }
}

/// Bytes as a C string, as they came (not checked as UTF-8: an XML document names its own encoding).
public string terminated (uint8[] data) {
    var z = new uint8[data.length + 1];
    Memory.copy (z, data, data.length);
    z[data.length] = 0;
    string t = (string) z;      // a copy, up to the first zero
    return t;
}

/// Bytes as text: UTF-8, with a byte-order mark dropped and anything invalid mended.
public string as_text (uint8[] data) {
    var t = terminated (data);
    if (t.has_prefix ("\xEF\xBB\xBF")) t = t.substring (3);
    return t.validate () ? t : t.make_valid ();
}

// ── reading XML ──

bool named (Xml.Node* n, string name) {
    return n != null && n->type == Xml.ElementType.ELEMENT_NODE && n->name == name;
}

/// The first child element with this local name, whatever its namespace; with ns, only in that namespace.
Xml.Node* child (Xml.Node* parent, string name, string? ns = null) {
    for (Xml.Node* c = parent->children; c != null; c = c->next)
        if (named (c, name) && (ns == null || (c->ns != null && c->ns->href == ns))) return c;
    return null;
}

/// A child with no namespace, or the feed's own (RSS 1.0 and Atom put everything in theirs).
Xml.Node* own (Xml.Node* parent, string name) {
    for (Xml.Node* c = parent->children; c != null; c = c->next) {
        if (!named (c, name)) continue;
        if (c->ns == null || c->ns->href == ATOM || c->ns->href == RSS1 || c->ns->href == RSS09) return c;
    }
    return null;
}

string text_of (Xml.Node* n) {
    if (n == null) return "";
    var s = n->get_content ();
    return s != null ? s.strip () : "";
}

public string? attr (Xml.Node* n, string name) {
    for (Xml.Attr* a = n->properties; a != null; a = a->next)
        if (a->name == name) return a->children != null ? a->children->get_content () : "";
    return null;
}

const string ATOM = "http://www.w3.org/2005/Atom";
const string RSS1 = "http://purl.org/rss/1.0/";
const string RSS09 = "http://my.netscape.com/rdf/simple/0.9/";
const string DC = "http://purl.org/dc/elements/1.1/";
const string CONTENT = "http://purl.org/rss/1.0/modules/content/";

/// A feed from what its address answered (the bytes as they came: the XML says its own encoding). It throws when
/// the text isn't RSS or Atom, such as a web page.
public Feed parse (uint8[] data, string url) throws FeedError {
    var text = numeric_entities (terminated (data));
    Xml.Doc* doc = Xml.Parser.read_memory (text, text.length, url, null, XML_OPTIONS);
    if (doc == null) throw new FeedError.NOT_A_FEED ("It isn't a feed.");
    Xml.Node* root = doc->get_root_element ();
    var feed = new Feed ();
    feed.url = url;
    bool ok = true;
    if (named (root, "rss")) {
        Xml.Node* ch = child (root, "channel");
        if (ch != null) rss (ch, ch, feed); else ok = false;
    } else if (named (root, "RDF")) {
        Xml.Node* ch = own (root, "channel");
        if (ch != null) rss (ch, root, feed); else ok = false;
    } else if (named (root, "feed")) atom (root, feed);
    else ok = false;
    delete doc;
    if (!ok) throw new FeedError.NOT_A_FEED ("It isn't a feed.");
    // an article named twice in one feed is shown once
    var ids = new GenericSet<string> (str_hash, str_equal);
    for (int i = 0; i < feed.articles.length; ) {
        if (ids.contains (feed.articles[i].id)) feed.articles.remove_index (i);
        else { ids.add (feed.articles[i].id); i++; }
    }
    feed.sort ();
    return feed;
}

/// RSS 2.0: the channel holds the items. RSS 1.0: the items sit beside the channel, under the root.
void rss (Xml.Node* ch, Xml.Node* items, Feed feed) {
    feed.title = clean (text_of (own (ch, "title")));
    feed.site = text_of (own (ch, "link"));
    feed.description = Body.plain (text_of (own (ch, "description")), 300);
    for (Xml.Node* it = items->children; it != null; it = it->next) {
        if (!named (it, "item")) continue;
        var a = new Article ();
        a.title = clean (Body.plain (text_of (own (it, "title")), 400));
        var link = text_of (own (it, "link"));
        Xml.Node* guid = own (it, "guid");
        var g = text_of (guid);
        // a guid that's a permalink is the article's address when there's no link
        if (link.length == 0 && g.length > 0 && attr (guid, "isPermaLink") != "false" && (g.has_prefix ("http://") || g.has_prefix ("https://"))) link = g;
        if (link.length == 0) { var about = attr (it, "about"); if (about != null) link = about; }
        a.link = link.length > 0 ? absolute (feed.url, link) : "";
        Xml.Node* full = child (it, "encoded", CONTENT);
        Xml.Node* desc = own (it, "description");
        a.content = text_of (full != null ? full : desc);
        a.summary = Body.plain (text_of (desc != null ? desc : full), 280);
        var author = text_of (child (it, "creator", DC));
        if (author.length == 0) author = rss_author (text_of (own (it, "author")));
        a.author = clean (author);
        var date = text_of (own (it, "pubDate"));
        a.published = date.length > 0 ? rfc822 (date) : 0;
        if (a.published == 0) a.published = iso8601 (text_of (child (it, "date", DC)));
        a.id = g.length > 0 ? g : identity (a);
        if (a.title.length == 0) a.title = untitled (a);
        feed.articles.add (a);
    }
}

void atom (Xml.Node* root, Feed feed) {
    feed.title = clean (Body.plain (atom_text (own (root, "title")), 200));
    feed.site = atom_link (root, feed.url, "alternate") ?? "";
    var sub = own (root, "subtitle");
    feed.description = Body.plain (atom_text (sub), 300);
    string feed_author = atom_author (root);
    for (Xml.Node* e = root->children; e != null; e = e->next) {
        if (!named (e, "entry")) continue;
        var a = new Article ();
        a.title = clean (Body.plain (atom_text (own (e, "title")), 400));
        a.link = atom_link (e, feed.url, "alternate") ?? "";
        Xml.Node* content = own (e, "content");
        Xml.Node* summary = own (e, "summary");
        // content that's somewhere else (src=) isn't text to show
        if (content != null && attr (content, "src") != null) content = null;
        a.content = atom_text (content != null ? content : summary);
        a.summary = Body.plain (atom_text (summary != null ? summary : content), 280);
        var by = atom_author (e);
        a.author = by.length > 0 ? by : feed_author;
        a.published = iso8601 (text_of (own (e, "published")));
        if (a.published == 0) a.published = iso8601 (text_of (own (e, "updated")));
        var id = text_of (own (e, "id"));
        a.id = id.length > 0 ? id : identity (a);
        if (a.title.length == 0) a.title = untitled (a);
        feed.articles.add (a);
    }
}

/// Atom's text: HTML as it is, XHTML's markup as written, plain text escaped so it reads as text.
string atom_text (Xml.Node* n) {
    if (n == null) return "";
    var type = attr (n, "type") ?? "text";
    if (type == "xhtml") {
        var b = new Xml.Buffer ();
        for (Xml.Node* c = n->children; c != null; c = c->next) b.node_dump (n->doc, c, 0, 0);
        return b.content ().strip ();
    }
    var t = text_of (n);
    if (type == "html" || type.contains ("html")) return t;
    return text_as_html (t);
}

/// Plain text as HTML that reads the same: <, > and & escaped, paragraphs at blank lines.
public string text_as_html (string t) {
    return t.replace ("&", "&amp;").replace ("<", "&lt;").replace (">", "&gt;").replace ("\r", "").replace ("\n\n", "<p>");
}

string? atom_link (Xml.Node* parent, string base_url, string want) {
    string? any = null;
    for (Xml.Node* l = parent->children; l != null; l = l->next) {
        if (!named (l, "link")) continue;
        var href = attr (l, "href");
        if (href == null || href.length == 0) continue;
        var rel = attr (l, "rel") ?? "alternate";
        if (rel == want) return absolute (base_url, href);
        if (any == null && rel != "self" && rel != "enclosure" && rel != "replies") any = absolute (base_url, href);
    }
    return want == "alternate" ? any : null;
}

string atom_author (Xml.Node* parent) {
    var names = new GenericArray<string> ();
    for (Xml.Node* a = parent->children; a != null; a = a->next) {
        if (!named (a, "author")) continue;
        var n = clean (text_of (own (a, "name")));
        if (n.length > 0) names.add (n);
    }
    return join (names, ", ");
}

/// RSS's author is an email address, with the name in brackets when there is one: "news@example.org (Ann Writer)".
string rss_author (string s) {
    int open = s.index_of_char ('(');
    int close = s.last_index_of_char (')');
    if (open >= 0 && close > open) return s.substring (open + 1, close - open - 1);
    return s.contains ("@") ? "" : s;
}

string identity (Article a) {
    if (a.link.length > 0) return a.link;
    return Checksum.compute_for_string (ChecksumType.SHA1, a.title + "\n" + a.summary);
}

string untitled (Article a) {
    if (a.summary.length > 0) return trim (a.summary, 90);
    return "Untitled";
}

/// White space tidied: one space between words, none at the ends.
public string clean (string s) {
    var b = new StringBuilder ();
    bool space = false;
    int i = 0;
    unichar c;
    while (s.get_next_char (ref i, out c)) {
        if (c.isspace ()) { space = b.len > 0; continue; }
        if (space) { b.append_c (' '); space = false; }
        b.append_unichar (c);
    }
    return b.str;
}

/// At most n characters, with an ellipsis where it was cut.
public string trim (string s, int n) {
    if (s.char_count () <= n) return s;
    int at = s.index_of_nth_char (n);
    var cut = s.substring (0, at);
    // back to the last whole word, unless the cut falls between words already
    int sp = cut.last_index_of_char (' ');
    if (s[at] != ' ' && sp > n / 2) cut = cut.substring (0, sp);
    return cut.chomp () + "…";
}

public string join (GenericArray<string> parts, string sep) {
    var b = new StringBuilder ();
    foreach (var p in parts) { if (b.len > 0) b.append (sep); b.append (p); }
    return b.str;
}

// ── dates ──

/// An RSS date (RFC 822: "Tue, 15 Dec 2026 14:00:00 +0000", or GMT or a US zone name) in seconds, or 0.
public int64 rfc822 (string text) {
    var t = text.strip ();
    int comma = t.index_of_char (',');
    if (comma >= 0) t = t.substring (comma + 1).strip ();
    string[] parts = {};
    foreach (var x in t.split (" ")) if (x != "") parts += x;
    if (parts.length < 3) return iso8601 (text);
    string[] months = { "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec" };
    int month = 0;
    for (int i = 0; i < 12; i++) if (parts[1].down ().has_prefix (months[i])) month = i + 1;
    int day = int.parse (parts[0]), year = int.parse (parts[2]);
    if (year < 100) year += year < 70 ? 2000 : 1900;
    if (month == 0 || day < 1 || day > 31 || year < 1970) return iso8601 (text);
    string[] hms = parts.length > 3 ? parts[3].split (":") : new string[] { "0" };
    int h = int.parse (hms[0]), mi = hms.length > 1 ? int.parse (hms[1]) : 0, se = hms.length > 2 ? int.parse (hms[2]) : 0;
    string zone = parts.length > 4 ? parts[4].up () : "+0000";
    switch (zone) {
    case "GMT": case "UT": case "UTC": case "Z": zone = "+0000"; break;
    case "EST": zone = "-0500"; break;
    case "EDT": zone = "-0400"; break;
    case "CST": zone = "-0600"; break;
    case "CDT": zone = "-0500"; break;
    case "MST": zone = "-0700"; break;
    case "MDT": zone = "-0600"; break;
    case "PST": zone = "-0800"; break;
    case "PDT": zone = "-0700"; break;
    default: break;
    }
    zone = zone.replace (":", "");
    int offset = 0;
    if ((zone.has_prefix ("+") || zone.has_prefix ("-")) && zone.length >= 5) {
        offset = int.parse (zone.substring (1, 2)) * 3600 + int.parse (zone.substring (3, 2)) * 60;
        if (zone.has_prefix ("-")) offset = -offset;
    }
    if (h < 0 || h > 23 || mi < 0 || mi > 59 || se < 0 || se > 60) return 0;
    var dt = new DateTime.utc (year, month, day, h, mi, int.min (se, 59));
    if (dt == null) return 0;
    return dt.to_unix () - offset;
}

/// An Atom or Dublin Core date (RFC 3339: "2026-12-15T14:00:00Z", "…+01:00", or a day alone) in seconds, or 0.
public int64 iso8601 (string text) {
    var t = text.strip ();
    if (t.length == 0) return 0;
    if (t.length == 10) t += "T00:00:00Z";
    var dt = new DateTime.from_iso8601 (t, new TimeZone.utc ());
    return dt != null ? dt.to_unix () : 0;
}

// ── a site's page, and lists of feeds ──

/// The feeds a web page names for reading apps (<link rel="alternate" type="application/rss+xml" href="…">), in
/// the page's order.
public string[] discover (string html, string base_url) {
    var found = new GenericArray<string> ();
    Html.Doc* doc = Html.Doc.read_doc (html, base_url, "utf-8",
        Html.ParserOption.RECOVER | Html.ParserOption.NOERROR | Html.ParserOption.NOWARNING | Html.ParserOption.NONET);
    if (doc != null) {
        find_links (doc->get_root_element (), base_url, found);
        delete doc;
    }
    string[] list = {};
    foreach (var f in found) list += f;
    return list;
}

void find_links (Xml.Node* n, string base_url, GenericArray<string> found) {
    for (Xml.Node* c = n != null ? n->children : null; c != null; c = c->next) {
        if (c->type != Xml.ElementType.ELEMENT_NODE) continue;
        if (c->name.down () == "link") {
            var rel = (attr (c, "rel") ?? "").down ();
            var type = (attr (c, "type") ?? "").down ();
            var href = attr (c, "href");
            if (href != null && " %s ".printf (rel).contains (" alternate ") && (type.contains ("rss+xml") || type.contains ("atom+xml") || type.contains ("rdf+xml"))) {
                var abs = absolute (base_url, href);
                if (!found.find_with_equal_func (abs, str_equal)) found.add (abs);
            }
        }
        if (c->name.down () == "body") continue;     // feeds are named in the head
        find_links (c, base_url, found);
    }
}

/// A feed in a list: its address and the name the list gives it.
public class Listed : Object {
    public string url;
    public string title;
    public Listed (string url, string title) { this.url = url; this.title = title; }
}

/// The feeds in an OPML list (outlines with an xmlUrl, in folders or not), each once.
public GenericArray<Listed> parse_opml (string xml) {
    var list = new GenericArray<Listed> ();
    var text = numeric_entities (xml);
    Xml.Doc* doc = Xml.Parser.read_memory (text, text.length, null, null, XML_OPTIONS);
    if (doc == null) return list;
    outlines (doc->get_root_element (), list);
    delete doc;
    return list;
}

void outlines (Xml.Node* n, GenericArray<Listed> list) {
    for (Xml.Node* c = n != null ? n->children : null; c != null; c = c->next) {
        if (named (c, "outline")) {
            var u = attr (c, "xmlUrl") ?? attr (c, "xmlurl");
            var a = u != null ? address (u) : null;
            if (a != null) {
                bool have = false;
                foreach (var l in list) if (l.url == a) have = true;
                if (!have) list.add (new Listed (a, clean (attr (c, "title") ?? attr (c, "text") ?? "")));
            }
        }
        outlines (c, list);
    }
}

string xml_attr (string s) {
    return Markup.escape_text (s).replace ("\n", "&#10;");
}

/// An OPML list of these feeds, for another reader.
public string make_opml (GenericArray<Feed> feeds) {
    var b = new StringBuilder ("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<opml version=\"2.0\">\n");
    b.append ("  <head><title>Feeds from News (Crimson Banner OS)</title></head>\n  <body>\n");
    foreach (var f in feeds) {
        b.append ("    <outline type=\"rss\" text=\"%s\" title=\"%s\" xmlUrl=\"%s\"".printf (xml_attr (f.name), xml_attr (f.name), xml_attr (f.url)));
        if (f.site.length > 0) b.append (" htmlUrl=\"%s\"".printf (xml_attr (f.site)));
        b.append ("/>\n");
    }
    b.append ("  </body>\n</opml>\n");
    return b.str;
}

}
}

// SPDX-License-Identifier: GPL-3.0-or-later
// Music's podcasts, as KDE's Kasts keeps them: the podcasts you subscribe to (their RSS feeds, read with libxml2),
// their episodes (new, in progress, heard, downloaded), lists to import and export (OPML), and what a podcast index
// answers a search with (gpodder.net's API by default: community-run, AGPL, a server anyone can run; any server with
// that API can be set in its place). Feeds are asked only when the person checks, or once a day while Music runs.
namespace Utility {

public const int AUTO_KEEP = 3;               // the newest episodes downloaded by themselves, when asked for
public const int EPISODES_SHOWN = 200;        // episodes listed at a time; Show more adds as many again
public const string DEFAULT_INDEX = "https://gpodder.net";

public class Episode : Object {
    public string id = "";                    // the feed's guid, or the file's address
    public string title = "";
    public int64 date;                        // seconds since 1970
    public string url = "";                   // the sound file
    public string type = "";
    public int64 size;
    public int64 length;                      // ms, from the feed or once played
    public string description = "";
    public bool fresh = true;                 // not looked at yet
    public bool heard;                        // played to the end
    public int64 position;                    // ms, where it was left
    public string? file;                      // downloaded to

    public bool in_progress { get { return !heard && position > 0; } }
    public bool downloaded { get { return file != null && FileUtils.test (file, FileTest.IS_REGULAR); } }
}

public class Podcast : Object {
    public string feed = "";
    public string title = "";
    public string author = "";
    public string description = "";
    public string image = "";
    public string link = "";
    public bool auto_download = true;
    public int64 checked;                     // when its feed was last read
    public GenericArray<Episode> episodes = new GenericArray<Episode> ();

    public int fresh_count () { int n = 0; foreach (var e in episodes) if (e.fresh && !e.heard) n++; return n; }

    public Episode? find (string id) { foreach (var e in episodes) if (e.id == id) return e; return null; }
}

// ── reading a feed ──

/// An address on the web (https:// or http://), the only kind a feed's episodes may come from.
public bool web_address (string url) {
    var l = url.strip ().down ();
    return l.has_prefix ("https://") || l.has_prefix ("http://");
}

private bool xml_named (Xml.Node* n, string name) {
    return n != null && n->type == Xml.ElementType.ELEMENT_NODE && n->name == name;
}

private Xml.Node* xml_child (Xml.Node* parent, string name, string? ns = null) {
    for (Xml.Node* c = parent->children; c != null; c = c->next)
        if (xml_named (c, name) && (ns == null || (c->ns != null && c->ns->prefix == ns))) return c;
    return null;
}

private string xml_text (Xml.Node* n) {
    if (n == null) return "";
    var s = n->get_content ();
    return s != null ? s.strip () : "";
}

/// Text from a feed's HTML: tags gone, the common entities read, white space tidied.
public string plain_text (string html) {
    var s = new StringBuilder ();
    bool tag = false;
    for (int i = 0; i < html.length; i++) {
        char c = html[i];
        if (c == '<') { tag = true; if (html.substring (i).down ().has_prefix ("<br") || html.substring (i).down ().has_prefix ("<p")) s.append_c (' '); continue; }
        if (c == '>') { tag = false; continue; }
        if (!tag) s.append_c (c);
    }
    var t = s.str.replace ("&amp;", "&").replace ("&lt;", "<").replace ("&gt;", ">").replace ("&quot;", "\"")
                 .replace ("&#39;", "'").replace ("&apos;", "'").replace ("&nbsp;", " ").replace ("&#8217;", "’").replace ("&#8220;", "“").replace ("&#8221;", "”");
    try { t = new Regex ("\\s+").replace (t, -1, 0, " "); } catch (Error e) { }
    return t.strip ();
}

/// An RSS date (RFC 822: "Tue, 02 Dec 2026 14:00:00 +0000", GMT or a US zone) in seconds, or 0.
public int64 rss_date (string text) {
    var t = text.strip ();
    int comma = t.index_of_char (',');
    if (comma >= 0) t = t.substring (comma + 1).strip ();
    var f = t.split (" ");
    string[] parts = {};
    foreach (var x in f) if (x != "") parts += x;
    if (parts.length < 4) return 0;
    string[] months = { "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec" };
    int month = 0;
    for (int i = 0; i < 12; i++) if (parts[1].down ().has_prefix (months[i])) month = i + 1;
    int day = int.parse (parts[0]), year = int.parse (parts[2]);
    if (year < 100) year += 2000;
    if (month == 0 || day < 1 || year < 1970) return 0;
    var hms = parts[3].split (":");
    int h = hms.length > 0 ? int.parse (hms[0]) : 0, mi = hms.length > 1 ? int.parse (hms[1]) : 0, se = hms.length > 2 ? int.parse (hms[2]) : 0;
    string zone = parts.length > 4 ? parts[4] : "+0000";
    switch (zone.up ()) {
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
    int offset = 0;
    if ((zone.has_prefix ("+") || zone.has_prefix ("-")) && zone.length >= 5) {
        offset = int.parse (zone.substring (1, 2)) * 3600 + int.parse (zone.substring (3, 2)) * 60;
        if (zone.has_prefix ("-")) offset = -offset;
    }
    var dt = new DateTime.utc (year, month, day, h, mi, se);
    if (dt == null) return 0;
    return dt.to_unix () - offset;
}

/// itunes:duration: "1:02:03", "62:03" or "3723", in ms.
public int64 rss_duration (string text) {
    var t = text.strip ();
    if (t == "") return 0;
    int64 s = 0;
    foreach (var p in t.split (":")) s = s * 60 + int64.parse (p);
    return s * 1000;
}

/// A podcast from its feed's text, or null when it isn't one.
public Podcast? parse_feed (string xml, string feed_url) {
    Xml.Doc* doc = Xml.Parser.read_memory (xml, xml.length, feed_url, null,
        Xml.ParserOption.RECOVER | Xml.ParserOption.NONET | Xml.ParserOption.NOERROR | Xml.ParserOption.NOWARNING);
    if (doc == null) return null;
    Xml.Node* root = doc->get_root_element ();
    Xml.Node* ch = root != null ? xml_child (root, "channel") : null;
    if (ch == null) { delete doc; return null; }
    var p = new Podcast ();
    p.feed = feed_url;
    p.title = xml_text (xml_child (ch, "title"));
    p.link = xml_text (xml_child (ch, "link"));
    p.author = xml_text (xml_child (ch, "author", "itunes"));
    var desc = xml_child (ch, "summary", "itunes");
    p.description = plain_text (xml_text (desc != null ? desc : xml_child (ch, "description")));
    for (Xml.Node* c = ch->children; c != null; c = c->next) {
        if (!xml_named (c, "image")) continue;
        var href = c->get_prop ("href");
        if (href != null && href != "") { p.image = href; break; }
        var u = xml_text (xml_child (c, "url"));
        if (u != "" && p.image == "") p.image = u;
    }
    for (Xml.Node* it = ch->children; it != null; it = it->next) {
        if (!xml_named (it, "item")) continue;
        Xml.Node* enc = xml_child (it, "enclosure");
        if (enc == null) continue;
        var e = new Episode ();
        e.url = enc->get_prop ("url") ?? "";
        // a feed is someone else's: its episodes come from the web, never a file or anything else on this computer
        if (!web_address (e.url)) continue;
        e.type = enc->get_prop ("type") ?? "";
        e.size = int64.parse (enc->get_prop ("length") ?? "0");
        e.title = xml_text (xml_child (it, "title"));
        var guid = xml_text (xml_child (it, "guid"));
        e.id = guid != "" ? guid : e.url;
        e.date = rss_date (xml_text (xml_child (it, "pubDate")));
        e.length = rss_duration (xml_text (xml_child (it, "duration", "itunes")));
        var ed = xml_child (it, "summary", "itunes");
        e.description = plain_text (xml_text (ed != null ? ed : xml_child (it, "description")));
        if (e.title == "") e.title = Path.get_basename (e.url);
        p.episodes.add (e);
    }
    delete doc;
    p.episodes.sort ((a, b) => a.date > b.date ? -1 : a.date < b.date ? 1 : 0);
    if (p.title == "") p.title = feed_url;
    return p;
}

/// Takes a fresh read of a feed into what's kept: what was known keeps its state (heard, where it was left, its
/// file); new episodes come in as new. Returns how many are new. A first read marks all but the newest as seen.
public int merge_feed (Podcast kept, Podcast fresh, bool first) {
    kept.title = fresh.title;
    kept.author = fresh.author;
    kept.description = fresh.description;
    if (fresh.image != "") kept.image = fresh.image;
    kept.link = fresh.link;
    int added = 0;
    var list = new GenericArray<Episode> ();
    for (int i = 0; i < fresh.episodes.length; i++) {
        var e = fresh.episodes[i];
        var old = kept.find (e.id);
        if (old != null) {
            e.fresh = old.fresh; e.heard = old.heard; e.position = old.position; e.file = old.file;
            if (e.length <= 0) e.length = old.length;
        } else {
            e.fresh = !first || i == 0;
            if (e.fresh) added++;
        }
        list.add (e);
    }
    // episodes gone from the feed but downloaded stay
    foreach (var old in kept.episodes) {
        bool there = false;
        foreach (var e in list) if (e.id == old.id) { there = true; break; }
        if (!there && old.file != null) list.add (old);
    }
    list.sort ((a, b) => a.date > b.date ? -1 : a.date < b.date ? 1 : 0);
    kept.episodes = list;
    return added;
}

/// The newest episodes to download by themselves: up to AUTO_KEEP of the newest not yet heard, not downloaded.
public GenericArray<Episode> to_download (Podcast p) {
    var list = new GenericArray<Episode> ();
    if (!p.auto_download) return list;
    int seen = 0;
    foreach (var e in p.episodes) {
        if (seen >= AUTO_KEEP) break;
        seen++;
        if (!e.heard && e.file == null) list.add (e);
    }
    return list;
}

/// A file name from anything: the characters a file system takes, and short.
public string episode_file_name (string s, int max = 80) {
    var b = new StringBuilder ();
    int i = 0;
    unichar c;
    while (s.get_next_char (ref i, out c)) {
        if (b.len >= max) break;
        if (c == '/' || c == '\\' || c == ':' || c == '*' || c == '?' || c == '"' || c == '<' || c == '>' || c == '|' || c < 32) b.append_c (' ');
        else b.append_unichar (c);
    }
    var t = b.str.strip ();
    while (t.has_prefix (".")) t = t.substring (1);
    return t == "" ? "untitled" : t;
}

/// Where an episode is downloaded to: Music/Podcasts/<podcast>/<date> <title>.<its kind>.
public string episode_path (Podcast p, Episode e, string root) {
    string ext = ".mp3";
    var u = e.url;
    int q = u.index_of_char ('?');
    if (q >= 0) u = u.substring (0, q);
    var low = u.down ();
    foreach (var x in new string[] { ".mp3", ".m4a", ".ogg", ".opus", ".oga", ".aac", ".flac", ".wav" }) if (low.has_suffix (x)) ext = x;
    if (e.type == "audio/ogg") ext = low.has_suffix (".opus") ? ".opus" : ".ogg";
    if (e.type == "audio/x-m4a" || e.type == "audio/mp4") ext = ".m4a";
    var day = e.date > 0 ? new DateTime.from_unix_utc (e.date).format ("%Y-%m-%d") + " " : "";
    return Path.build_filename (root, "Podcasts", episode_file_name (p.title, 60), episode_file_name (day + e.title, 90) + ext);
}

// ── lists of podcasts (OPML) ──

/// The feeds in an OPML list (outlines with an xmlUrl), each once.
public string[] parse_opml (string xml) {
    string[] feeds = {};
    Xml.Doc* doc = Xml.Parser.read_memory (xml, xml.length, null, null,
        Xml.ParserOption.RECOVER | Xml.ParserOption.NONET | Xml.ParserOption.NOERROR | Xml.ParserOption.NOWARNING);
    if (doc == null) return feeds;
    var found = new GenericArray<string> ();
    collect_outlines (doc->get_root_element (), found);
    delete doc;
    foreach (var f in found) feeds += f;
    return feeds;
}

private void collect_outlines (Xml.Node* n, GenericArray<string> feeds) {
    for (Xml.Node* c = n != null ? n->children : null; c != null; c = c->next) {
        if (xml_named (c, "outline")) {
            var u = c->get_prop ("xmlUrl") ?? c->get_prop ("xmlurl");
            if (u != null && (u.has_prefix ("http://") || u.has_prefix ("https://")) && !feeds.find_with_equal_func (u, str_equal)) feeds.add (u);
        }
        collect_outlines (c, feeds);
    }
}

private string xml_attr (string s) {
    return s.replace ("&", "&amp;").replace ("<", "&lt;").replace (">", "&gt;").replace ("\"", "&quot;");
}

/// An OPML list of these podcasts, for another podcast app.
public string make_opml (GenericArray<Podcast> list) {
    var b = new StringBuilder ("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<opml version=\"2.0\">\n  <head><title>Podcasts from Crimson Banner Music</title></head>\n  <body>\n");
    foreach (var p in list)
        b.append ("    <outline type=\"rss\" text=\"%s\" title=\"%s\" xmlUrl=\"%s\"/>\n".printf (xml_attr (p.title), xml_attr (p.title), xml_attr (p.feed)));
    b.append ("  </body>\n</opml>\n");
    return b.str;
}

// ── the index ──

public class IndexHit : Object {
    public string feed = "";
    public string title = "";
    public string description = "";
    public string logo = "";
    public string website = "";
    public int subscribers;
}

/// The search's address on a gpodder.net-style index.
public string index_search_url (string server, string query) {
    var s = server.strip ();
    while (s.has_suffix ("/")) s = s.substring (0, s.length - 1);
    return "%s/search.json?q=%s&scale_logo=64".printf (s, Uri.escape_string (query.strip (), null, false));
}

/// What the index answered: podcasts with a feed, the most followed first.
public GenericArray<IndexHit> parse_index (string json) {
    var list = new GenericArray<IndexHit> ();
    var p = new Json.Parser ();
    try { p.load_from_data (json); } catch (Error e) { return list; }
    var r = p.get_root ();
    if (r == null || r.get_node_type () != Json.NodeType.ARRAY) return list;
    foreach (var n in r.get_array ().get_elements ()) {
        if (n.get_node_type () != Json.NodeType.OBJECT) continue;
        var o = n.get_object ();
        var h = new IndexHit ();
        h.feed = jtext (o, "url") ?? "";
        if (!(h.feed.has_prefix ("http://") || h.feed.has_prefix ("https://"))) continue;
        h.title = jtext (o, "title") ?? h.feed;
        h.description = plain_text (jtext (o, "description") ?? "");
        h.logo = jtext (o, "scaled_logo_url") ?? jtext (o, "logo_url") ?? "";
        h.website = jtext (o, "website") ?? "";
        h.subscribers = (int) jnum (o, "subscribers");
        list.add (h);
    }
    list.sort ((a, b) => b.subscribers - a.subscribers);
    return list;
}

// ── what's kept ──

/// The podcasts and their episodes, in ~/.local/share/redstaros/music/podcasts.json.
public class PodcastStore : Object {
    public string file;
    public GenericArray<Podcast> podcasts = new GenericArray<Podcast> ();
    public string index = DEFAULT_INDEX;
    public bool index_on = true;
    public int64 checked;

    public PodcastStore (string file) { this.file = file; }

    public static string default_file () {
        return Path.build_filename (Environment.get_user_data_dir (), "redstaros", "music", "podcasts.json");
    }

    public Podcast? find (string feed) { foreach (var p in podcasts) if (p.feed == feed) return p; return null; }

    public void load () {
        string text;
        try { FileUtils.get_contents (file, out text); } catch (Error e) { return; }
        var root = json_object (text);
        if (root == null) return;
        index = jtext (root, "index") ?? DEFAULT_INDEX;
        index_on = !root.has_member ("index_on") || root.get_boolean_member ("index_on");
        checked = jnum (root, "checked");
        podcasts = new GenericArray<Podcast> ();
        if (!root.has_member ("podcasts") || root.get_member ("podcasts").get_node_type () != Json.NodeType.ARRAY) return;
        foreach (var n in root.get_array_member ("podcasts").get_elements ()) {
            if (n.get_node_type () != Json.NodeType.OBJECT) continue;
            var o = n.get_object ();
            var p = new Podcast ();
            p.feed = jtext (o, "feed") ?? "";
            if (p.feed == "") continue;
            p.title = jtext (o, "title") ?? p.feed;
            p.author = jtext (o, "author") ?? "";
            p.description = jtext (o, "description") ?? "";
            p.image = jtext (o, "image") ?? "";
            p.link = jtext (o, "link") ?? "";
            p.auto_download = !o.has_member ("auto_download") || o.get_boolean_member ("auto_download");
            p.checked = jnum (o, "checked");
            if (o.has_member ("episodes") && o.get_member ("episodes").get_node_type () == Json.NodeType.ARRAY) {
                foreach (var en in o.get_array_member ("episodes").get_elements ()) {
                    if (en.get_node_type () != Json.NodeType.OBJECT) continue;
                    var eo = en.get_object ();
                    var e = new Episode ();
                    e.id = jtext (eo, "id") ?? "";
                    e.title = jtext (eo, "title") ?? "";
                    e.date = jnum (eo, "date");
                    e.url = jtext (eo, "url") ?? "";
                    e.type = jtext (eo, "type") ?? "";
                    e.size = jnum (eo, "size");
                    e.length = jnum (eo, "length");
                    e.description = jtext (eo, "description") ?? "";
                    e.fresh = eo.has_member ("fresh") && eo.get_boolean_member ("fresh");
                    e.heard = eo.has_member ("heard") && eo.get_boolean_member ("heard");
                    e.position = jnum (eo, "position");
                    e.file = jtext (eo, "file");
                    if (e.id != "" && e.url != "") p.episodes.add (e);
                }
            }
            podcasts.add (p);
        }
    }

    public void save () {
        var b = new Json.Builder ();
        b.begin_object ();
        b.set_member_name ("index"); b.add_string_value (index);
        b.set_member_name ("index_on"); b.add_boolean_value (index_on);
        b.set_member_name ("checked"); b.add_int_value (checked);
        b.set_member_name ("podcasts");
        b.begin_array ();
        foreach (var p in podcasts) {
            b.begin_object ();
            b.set_member_name ("feed"); b.add_string_value (p.feed);
            b.set_member_name ("title"); b.add_string_value (p.title);
            b.set_member_name ("author"); b.add_string_value (p.author);
            b.set_member_name ("description"); b.add_string_value (p.description);
            b.set_member_name ("image"); b.add_string_value (p.image);
            b.set_member_name ("link"); b.add_string_value (p.link);
            b.set_member_name ("auto_download"); b.add_boolean_value (p.auto_download);
            b.set_member_name ("checked"); b.add_int_value (p.checked);
            b.set_member_name ("episodes");
            b.begin_array ();
            foreach (var e in p.episodes) {
                b.begin_object ();
                b.set_member_name ("id"); b.add_string_value (e.id);
                b.set_member_name ("title"); b.add_string_value (e.title);
                b.set_member_name ("date"); b.add_int_value (e.date);
                b.set_member_name ("url"); b.add_string_value (e.url);
                b.set_member_name ("type"); b.add_string_value (e.type);
                b.set_member_name ("size"); b.add_int_value (e.size);
                b.set_member_name ("length"); b.add_int_value (e.length);
                b.set_member_name ("description"); b.add_string_value (e.description.char_count () > 1200 ? e.description.substring (0, e.description.index_of_nth_char (1200)) + "…" : e.description);
                if (e.fresh) { b.set_member_name ("fresh"); b.add_boolean_value (true); }
                if (e.heard) { b.set_member_name ("heard"); b.add_boolean_value (true); }
                if (e.position > 0) { b.set_member_name ("position"); b.add_int_value (e.position); }
                if (e.file != null) { b.set_member_name ("file"); b.add_string_value (e.file); }
                b.end_object ();
            }
            b.end_array ();
            b.end_object ();
        }
        b.end_array ();
        b.end_object ();
        try {
            DirUtils.create_with_parents (Path.get_dirname (file), 0700);
            FileUtils.set_contents (file + ".tmp", json_text (b.get_root ()));
            FileUtils.rename (file + ".tmp", file);
        } catch (Error e) { }
    }

    /// Every episode of every podcast, newest first, with its podcast.
    public GenericArray<Episode> all_episodes () {
        var list = new GenericArray<Episode> ();
        foreach (var p in podcasts) foreach (var e in p.episodes) list.add (e);
        list.sort ((a, b) => a.date > b.date ? -1 : a.date < b.date ? 1 : 0);
        return list;
    }

    public Podcast? podcast_of (Episode e) {
        foreach (var p in podcasts) foreach (var x in p.episodes) if (x == e) return p;
        return null;
    }

    /// Each episode's podcast, for lists that ask it of many (podcast_of reads every episode each time).
    public HashTable<Episode, Podcast> owners () {
        var t = new HashTable<Episode, Podcast> (direct_hash, direct_equal);
        foreach (var p in podcasts) foreach (var e in p.episodes) t.insert (e, p);
        return t;
    }

    /// One podcast's episodes, or (null) every podcast's, newest first.
    public GenericArray<Episode> episodes_of (Podcast? p) {
        if (p == null) return all_episodes ();
        var list = new GenericArray<Episode> ();
        foreach (var e in p.episodes) list.add (e);
        list.sort ((a, b) => a.date > b.date ? -1 : a.date < b.date ? 1 : 0);
        return list;
    }

    /// Counts for the filter chips: new, in progress, downloaded.
    public int[] counts () {
        int[] c = { 0, 0, 0 };
        foreach (var p in podcasts) foreach (var e in p.episodes) {
            if (e.fresh && !e.heard) c[0]++;
            if (e.in_progress) c[1]++;
            if (e.file != null) c[2]++;
        }
        return c;
    }

    public int fresh_total () { int n = 0; foreach (var p in podcasts) n += p.fresh_count (); return n; }
}

/// "today", "yesterday", "Tuesday", "28 November", "28 November 2024".
public string episode_day (int64 when, int64 now) {
    if (when <= 0) return "";
    var t = new DateTime.from_unix_local (when);
    var n = new DateTime.from_unix_local (now);
    var t0 = new DateTime.local (t.get_year (), t.get_month (), t.get_day_of_month (), 0, 0, 0);
    var n0 = new DateTime.local (n.get_year (), n.get_month (), n.get_day_of_month (), 0, 0, 0);
    int days = (int) (n0.difference (t0) / TimeSpan.DAY);
    if (days == 0) return "today";
    if (days == 1) return "yesterday";
    if (days > 1 && days < 7) return t.format ("%A");
    return t.get_year () == n.get_year () ? t.format ("%-d %B") : t.format ("%-d %B %Y");
}

}

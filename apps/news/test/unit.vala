// SPDX-License-Identifier: GPL-3.0-or-later
// News's model: feeds read in their three formats, dates, articles as text, a site's page naming its feed, lists of
// feeds, what's kept and its file, and the network through a stand-in server on this computer (no test goes online).
using News;

string dir;
const int64 NOW = 1797500000;      // Tuesday, the 15th of December 2026, about 6:13 AM (UTC)

void eq (string? got, string? want, string what) {
    if (got != want) error ("%s: got «%s», expected «%s»", what, got ?? "(null)", want ?? "(null)");
}

void yes (bool ok, string what) {
    if (!ok) error ("%s", what);
}

string titles (GenericArray<Article> list) {
    var b = new StringBuilder ();
    foreach (var a in list) { if (b.len > 0) b.append (" | "); b.append (a.title); }
    return b.str;
}

string kinds (Body body) {
    var b = new StringBuilder ();
    foreach (var block in body.blocks) {
        if (b.len > 0) b.append (" | ");
        b.append ("%s:%s".printf (((EnumClass) typeof (BlockKind).class_ref ()).get_value (block.kind).value_nick, block.text));
    }
    return b.str;
}

Feed sample (string text, string url) {
    try { return Feeds.parse (text.data, url); } catch (Error e) { error ("%s: %s", url, e.message); }
}

/// A server on this computer answering in place of the sites; it notes what was asked, and the headers.
class Stand : Object {
    public delegate void Answer (string url, Soup.ServerMessage msg);
    public Soup.Server server;
    public GenericArray<string> asked = new GenericArray<string> ();
    public string? agent;
    public string? cookie;
    public string? if_none_match;
    private Answer answer;
    public string base_url;

    public Stand (owned Answer answer) {
        this.answer = (owned) answer;
        server = (Soup.Server) Object.new (typeof (Soup.Server));
        server.add_handler (null, (s, msg, path, query) => {
            var u = msg.get_uri ();
            var url = u.get_path () + (u.get_query () != null ? "?" + u.get_query () : "");
            asked.add (url);
            var h = msg.get_request_headers ();
            agent = h.get_one ("User-Agent");
            if (h.get_one ("Cookie") != null) cookie = h.get_one ("Cookie");
            if_none_match = h.get_one ("If-None-Match");
            this.answer (url, msg);
        });
        try { server.listen_local (0, Soup.ServerListenOptions.IPV4_ONLY); }
        catch (Error e) { error ("the stand-in server: %s", e.message); }
        base_url = "http://127.0.0.1:%d".printf (server.get_uris ().data.get_port ());
    }

    public static void reply (Soup.ServerMessage msg, uint code, string type = "text/plain", uint8[]? body = null) {
        msg.set_status (code, null);
        if (body != null) msg.set_response (type, Soup.MemoryUse.COPY, body);
    }
}

async void network_test () throws Error {
    var feed_text = Samples.tenants (NOW);
    var page = """<!DOCTYPE html><html><head><title>Ashford Tenants</title>
<link rel="stylesheet" href="/style.css">
<link rel="alternate" type="application/rss+xml" title="News" href="/feed.xml">
</head><body><p>Welcome</p></body></html>""";
    var big = new uint8[Fetcher.MAX_SIZE + 10];
    var stand = new Stand ((url, msg) => {
        if (url == "/feed.xml") {
            if (msg.get_request_headers ().get_one ("If-None-Match") == "\"v1\"") { Stand.reply (msg, 304); return; }
            msg.get_response_headers ().replace ("ETag", "\"v1\"");
            Stand.reply (msg, 200, "application/rss+xml", feed_text.data);
        } else if (url == "/") {
            msg.get_response_headers ().replace ("Set-Cookie", "tracker=1; Path=/");
            Stand.reply (msg, 200, "text/html", page.data);
        } else if (url == "/busy.xml") Stand.reply (msg, 503);
        else if (url == "/huge.xml") Stand.reply (msg, 200, "application/rss+xml", big);
        else if (url == "/plain") Stand.reply (msg, 200, "text/html", "<html><body>No feeds here</body></html>".data);
        else Stand.reply (msg, 404);
    });
    var net = new Fetcher (stand.base_url);

    // a site's address: its page names the feed
    var found = yield net.find ("tenants.ashford.example.org");
    eq (found.url, "https://tenants.ashford.example.org/feed.xml", "the feed the page names");
    eq (found.title, "Ashford Tenants' Union", "and it's read");
    eq (found.etag, "\"v1\"", "its ETag kept");
    eq ("%s %s".printf (stand.asked[0], stand.asked[1]), "/ /feed.xml", "the page, then its feed");
    yes (stand.agent != null && stand.agent.has_prefix ("CrimsonNews/1.0"), "it says it's News: " + (stand.agent ?? "nothing"));
    yes (stand.agent != null && !stand.agent.contains ("@"), "and nothing about the person");

    // into the store; checked again, the server says nothing changed, and nothing is downloaded
    var store = new Store (null);
    var f = store.add (found, NOW);
    yes (f.unread () == 3, "three new articles");
    var again = yield net.check_feed (f);
    yes (again == null, "not modified");
    eq (stand.if_none_match, "\"v1\"", "the ETag sent back");
    yes (stand.cookie == null, "no cookie sent back: " + (stand.cookie ?? ""));

    // what goes wrong, in plain words
    try { yield net.find ("https://tenants.ashford.example.org/plain"); error ("a page with no feed was taken"); }
    catch (NetError e) { yes (e is NetError.NO_FEED && e.message.contains ("doesn't name a feed"), e.message); }
    try { yield net.find ("ftp://example.org/x"); error ("an FTP address was taken"); }
    catch (NetError e) { yes (e is NetError.BAD_ADDRESS, e.message); }
    var busy = new Feed (); busy.url = "https://tenants.ashford.example.org/busy.xml";
    try { yield net.check_feed (busy); error ("a busy site was taken as an answer"); }
    catch (NetError e) { yes (e.message.has_prefix ("tenants.ashford.example.org is busy") && e.message.contains ("503"), e.message); }
    var huge = new Feed (); huge.url = "https://tenants.ashford.example.org/huge.xml";
    try { yield net.check_feed (huge); error ("an 8 MB feed was taken"); }
    catch (NetError e) { yes (e is NetError.TOO_LARGE, e.message); }

    try { yield new Fetcher ("http://127.0.0.1:1").check_feed (busy); error ("no server was taken as an answer"); }
    catch (NetError e) { yes (e is NetError.FAILED && e.message.has_prefix ("tenants.ashford.example.org couldn't be reached"), e.message); }
    var stopped = new Cancellable ();
    stopped.cancel ();
    try { yield net.check_feed (busy, stopped); error ("cancelled"); }
    catch (IOError e) { yes (e is IOError.CANCELLED, e.message); }

    // checking them all: each feed's trouble is kept on it, and the rest carry on
    var gone = new Feed (); gone.url = "https://tenants.ashford.example.org/gone.xml"; gone.title = "Gone";
    store.feeds.add (gone);
    f.etag = "";
    int steps = 0;
    var added = yield check_all (store, net, null, (done, total, feed) => { steps++; yes (total == 2, "two feeds"); });
    yes (steps == 2, "progress for each feed");
    yes (added == 0, "nothing new: %d".printf (added));
    yes (gone.problem.contains ("404") && gone.checked > 0, "its trouble, in words: " + gone.problem);
    yes (f.problem == "" && store.checked > 0, "the other is fine");
}

int main (string[] args) {
    Test.init (ref args);
    Environment.set_variable ("TZ", "UTC", true);
    try { dir = DirUtils.make_tmp ("news-test-XXXXXX"); } catch (Error e) { error (e.message); }

    Test.add_func ("/rss2", () => {
        var f = sample (Samples.tenants (NOW), "https://tenants.ashford.example.org/feed.xml");
        eq (f.title, "Ashford Tenants' Union", "title");
        eq (f.site, "https://tenants.ashford.example.org/", "site");
        eq (f.description, "News from the tenants of Ashford's estates.", "description");
        eq (titles (f.articles), "Members vote on Millbrook Court repairs plan | Winter heating: what to do when it fails | Advice sessions move to the library on Saturdays", "newest first");
        var a = f.articles[0];
        eq (a.id, "atu-2026-118", "the guid");
        eq (a.link, "https://tenants.ashford.example.org/news/millbrook-vote", "link");
        eq (a.author, "Repairs committee", "dc:creator");
        yes (a.published == NOW - 2 * 3600, "date");
        yes (a.content.has_prefix ("<p>Tenants of Millbrook Court"), "the whole article: " + a.content);
        eq (a.summary, "The meeting on Thursday decides whether to take the 42 open repair requests to the landlord together.", "summary from the description");
        eq (f.articles[2].content, "From January, Saturday advice sessions are held in the Commons Library's meeting room, 10:00 AM to 1:00 PM.", "no content:encoded: the description");
    });

    Test.add_func ("/atom", () => {
        var f = sample (Samples.cooperative (NOW), "https://riverside-bakery.example.org/atom.xml");
        eq (f.title, "Riverside Bakery Cooperative", "title");
        eq (f.site, "https://riverside-bakery.example.org/", "the alternate link, not self");
        eq (f.description, "Bread, and how a cooperative bakes it", "subtitle");
        yes (f.articles.length == 2, "two entries");
        var a = f.articles[0];
        eq (a.id, "urn:uuid:riverside-2026-41", "id");
        eq (a.author, "Members' council", "the entry's author");
        eq (f.articles[1].author, "Riverside Bakery Cooperative", "else the feed's");
        yes (a.content.has_prefix ("<p>The members&rsquo; meeting"), "HTML content, unescaped: " + a.content);
        yes (f.articles[1].published == NOW - 3 * 86400, "updated, when not published");
        eq (f.articles[1].content, "The draft budget is in the shop for members to read before the meeting on the 9th of January.", "text summary");
        // XHTML content keeps its markup; plain text is escaped to read as text
        var x = sample ("""<feed xmlns="http://www.w3.org/2005/Atom"><title type="html">A &lt;b&gt;bold&lt;/b&gt; feed</title>
<entry><id>1</id><title>X</title><content type="xhtml"><div xmlns="http://www.w3.org/1999/xhtml"><p>One <em>two</em></p></div></content></entry>
<entry><id>2</id><title>Use &lt;b&gt; for bold</title><content>a &lt; b</content></entry></feed>""", "https://example.org/x");
        eq (x.title, "A bold feed", "an HTML title as text");
        yes (x.articles[0].content.contains ("<p>One <em>two</em></p>") || x.articles[1].content.contains ("<p>One <em>two</em></p>"), "XHTML kept");
        Article y = x.articles[0].id == "2" ? x.articles[0] : x.articles[1];
        eq (y.content, "a &lt; b", "text escaped");
        eq (y.title, "Use <b> for bold", "a text title stays as written");
    });

    Test.add_func ("/rdf", () => {
        var f = sample (Samples.library (NOW), "https://library.ashford.example.org/notes.rdf");
        eq (f.title, "Commons Library Notes", "title");
        eq (titles (f.articles), "The winter reading circle starts on Tuesday | Opening hours over the holidays", "items beside the channel");
        eq (f.articles[0].link, "https://library.ashford.example.org/notes/reading-circle", "link");
        eq (f.articles[0].id, "https://library.ashford.example.org/notes/reading-circle", "id from the link");
        yes (f.articles[0].published == NOW - 30 * 3600, "dc:date");
        eq (f.articles[0].author, "Commons Library", "dc:creator");
    });

    Test.add_func ("/not-a-feed", () => {
        foreach (var t in new string[] { "<!DOCTYPE html><html><body><p>A page</p></body></html>", "{\"version\": \"json\"}", "", "<rss version=\"2.0\"></rss>" }) {
            try { Feeds.parse (t.data, "https://example.org/"); error ("taken as a feed: %s", t); }
            catch (FeedError e) { }
        }
        // a feed's own oddities: HTML's named characters, a Latin-1 feed, an item twice, an item with no title
        var latin = "<?xml version=\"1.0\" encoding=\"ISO-8859-1\"?><rss version=\"2.0\"><channel><title>Caf\xe9 news&nbsp;&mdash; daily</title>" +
            "<item><title>R\xe9union</title><link>https://example.org/1</link></item>" +
            "<item><title>R\xe9union</title><link>https://example.org/1</link></item>" +
            "<item><description>&lt;p&gt;Just a description, with no title at all&lt;/p&gt;</description></item></channel></rss>";
        uint8[] bytes = new uint8[latin.length];
        Memory.copy (bytes, latin.data, latin.length);
        Feed f;
        try { f = Feeds.parse (bytes, "https://example.org/feed"); } catch (Error e) { error (e.message); }
        eq (f.title, "Café news — daily", "Latin-1 and HTML's characters");
        yes (f.articles.length == 2, "an article named twice is shown once: %d".printf (f.articles.length));
        var untitled = f.articles[0].link == "" ? f.articles[0] : f.articles[1];
        eq (untitled.title, "Just a description, with no title at all", "a title from the description");
        yes (untitled.id.length == 40, "an id from its text");
    });

    Test.add_func ("/dates", () => {
        var want = new DateTime.utc (2026, 12, 15, 14, 0, 0).to_unix ();
        yes (Feeds.rfc822 ("Tue, 15 Dec 2026 14:00:00 +0000") == want, "RFC 822");
        yes (Feeds.rfc822 ("Tue, 15 Dec 2026 14:00:00 GMT") == want, "GMT");
        yes (Feeds.rfc822 ("15 Dec 2026 09:00:00 EST") == want, "EST, no day name");
        yes (Feeds.rfc822 ("Tue, 15 Dec 2026 15:00:00 +01:00") == want, "an offset with a colon");
        yes (Feeds.rfc822 ("Tue, 15 Dec 26 14:00 +0000") == want, "a two-digit year, no seconds");
        yes (Feeds.rfc822 ("2026-12-15T14:00:00Z") == want, "an ISO date where RSS wants RFC 822");
        yes (Feeds.rfc822 ("someday") == 0 && Feeds.rfc822 ("") == 0, "nonsense");
        yes (Feeds.iso8601 ("2026-12-15T14:00:00Z") == want, "RFC 3339");
        yes (Feeds.iso8601 ("2026-12-15T16:00:00+02:00") == want, "an offset");
        yes (Feeds.iso8601 ("2026-12-15") == new DateTime.utc (2026, 12, 15, 0, 0, 0).to_unix (), "a day alone");
        yes (Feeds.iso8601 ("15/12/2026") == 0, "nonsense");
    });

    Test.add_func ("/body", () => {
        var html = """<script>alert(1)</script><style>p{color:red}</style><h2>Plan</h2><p>First <b>bold</b> and <em>soft</em>,
            <a href="/proxy">a link</a> and <a href="javascript:x()">no link</a>.</p>
            <ol><li>One</li><li>Two</li></ol><ul><li>Dot</li></ul><blockquote><p>Quoted</p></blockquote>
            <p><img src="a.jpg" alt="A picture"><img src="p.gif" width="1" height="1"><img src="b.jpg"></p><iframe src="x"></iframe>
            <table><tr><th>Block</th><td>C</td></tr></table><pre>  kept   as is</pre><hr>""";
        var body = Body.read (html, "https://example.org/news/1");
        eq (kinds (body), "heading:Plan | paragraph:First bold and soft, a link and no link. | list-item:1. One | list-item:2. Two | list-item:• Dot | quote:Quoted | picture:A picture | paragraph:Block · C | preformatted:  kept   as is | rule:", "the blocks");
        yes (body.pictures == 2, "two pictures, not the tracking pixel: %d".printf (body.pictures));
        Run? link = null;
        foreach (var r in body.blocks[1].runs) if (r.text == "a link") link = r;
        yes (link != null && link.link == "https://example.org/proxy", "the link made whole");
        foreach (var r in body.blocks[1].runs) if (r.text.contains ("no link")) yes (r.link == null, "javascript: isn't a link");
        foreach (var r in body.blocks[1].runs) if (r.text == "bold") yes (r.bold, "bold");
        // plain text, in paragraphs at blank lines
        eq (kinds (Body.read ("First paragraph\nstill first.\n\nSecond.", "https://example.org/")), "paragraph:First paragraph still first. | paragraph:Second.", "plain text");
        eq (Body.plain ("<p>One&nbsp;two &amp; <b>three</b></p><p>Four</p>"), "One two & three Four", "a summary");
        eq (Body.plain ("A long line of words that goes on and on", 20), "A long line of words…", "cut at a word");
        eq (Body.plain ("Fish &amp; chips"), "Fish & chips", "escaped once more than needed");
    });

    Test.add_func ("/discover", () => {
        var page = """<html><head><link rel="stylesheet" href="s.css"><link rel="alternate" type="application/atom+xml" href="/atom.xml">
<LINK REL="Alternate" TYPE="application/rss+xml" HREF="https://other.example.org/rss"><link rel="alternate" type="application/atom+xml" href="/atom.xml">
<link rel="alternate" hreflang="fr" href="/fr/"></head><body></body></html>""";
        var found = Feeds.discover (page, "https://example.org/news/");
        eq (string.joinv (" ", found), "https://example.org/atom.xml https://other.example.org/rss", "feeds the page names, each once");
        yes (Feeds.discover ("<html><body>nothing</body></html>", "https://example.org/").length == 0, "none");
    });

    Test.add_func ("/address", () => {
        eq (Feeds.address ("example.org"), "https://example.org/", "a bare site");
        eq (Feeds.address ("  https://example.org/feed.xml "), "https://example.org/feed.xml", "a feed");
        eq (Feeds.address ("feed://example.org/rss"), "https://example.org/rss", "feed://");
        eq (Feeds.address ("http://example.org/rss"), "http://example.org/rss", "http stays");
        eq (Feeds.address ("ftp://example.org/x"), null, "another scheme");
        eq (Feeds.address ("not a site"), null, "words");
        eq (Feeds.address ("javascript:alert(1)"), null, "a script");
        eq (Feeds.address ("mailto:news@example.org"), null, "an email address");
        eq (Feeds.address ("localhost:8080/feed"), "https://localhost:8080/feed", "a port");
        eq (Feeds.host_of ("https://www.example.org/feed"), "example.org", "a host for people");
    });

    Test.add_func ("/opml", () => {
        var store = Samples.store (NOW);
        var opml = Feeds.make_opml (store.feeds);
        var back = Feeds.parse_opml (opml);
        yes (back.length == 3, "three feeds back");
        eq (back[0].url, "https://tenants.ashford.example.org/feed.xml", "address");
        eq (back[0].title, "Ashford Tenants' Union", "name");
        var other = Feeds.parse_opml ("""<opml version="1.0"><body><outline text="Folder"><outline text="A &amp; B" xmlUrl="https://a.example.org/rss"/>
<outline text="Again" xmlUrl="https://a.example.org/rss"/><outline text="Mail" xmlUrl="mailto:x@example.org"/></outline>
<outline title="C" xmlurl="https://c.example.org/atom"/></body></opml>""");
        yes (other.length == 2, "in folders, each once, only web addresses: %d".printf (other.length));
        eq (other[0].title, "A & B", "the name");
        eq (other[1].url, "https://c.example.org/atom", "older readers' lower case");
    });

    Test.add_func ("/store", () => {
        var s = new Store (null);
        var f = s.add (sample (Samples.tenants (NOW), "https://tenants.ashford.example.org/feed.xml"), NOW);
        yes (f.unread () == 3 && s.unread () == 3, "a new feed's week of articles comes in unread");
        yes (f.checked == NOW && f.articles[0].found == NOW && f.articles[0].feed == f, "found now, and its feed known");
        var lib = s.add (sample (Samples.library (NOW), "https://library.ashford.example.org/notes.rdf"), NOW);
        yes (lib.unread () == 1 && lib.articles[1].read, "older than a week: read");
        yes (s.add (sample (Samples.library (NOW), "https://library.ashford.example.org/notes.rdf"), NOW) == lib && s.feeds.length == 2, "added twice, kept once");
        s.remove (lib);
        yes (s.feeds.length == 1 && s.find ("https://library.ashford.example.org/notes.rdf") == null, "removed");
    });

    Test.add_func ("/store-merge", () => {
        var s = new Store (null);
        var url = "https://tenants.ashford.example.org/feed.xml";
        // a week and a half later, the feed is read again: what was read stays read, corrections come in
        var f = s.add (sample (Samples.tenants (NOW - 10 * 86400), url), NOW - 10 * 86400);
        f.articles[0].read = true;
        f.articles[1].saved = true;
        var text = Samples.tenants (NOW - 10 * 86400).replace ("Members vote on", "Members voted on")
            .replace ("<guid isPermaLink=\"false\">atu-2026-116</guid>", "<guid isPermaLink=\"false\">atu-2026-119</guid>");
        var added = s.merge (f, sample (text, url), NOW);
        yes (added == 1, "one new article: %d".printf (added));
        var vote = f.find ("atu-2026-118");
        yes (vote.read && vote.title == "Members voted on Millbrook Court repairs plan", "still read, with its correction");
        yes (f.find ("atu-2026-117").saved, "still saved");
        yes (!f.find ("atu-2026-119").read, "the new one unread");
        yes (f.find ("atu-2026-116") != null, "gone from the feed, kept for now");
        // a month on, what the feed stopped listing goes, unless saved
        s.prune (f, NOW + (KEEP_DAYS + 1) * 86400);
        yes (f.find ("atu-2026-116") == null, "let go after a month");
        s.merge (f, sample ("<rss version=\"2.0\"><channel><title>T</title></channel></rss>", url), NOW + 40 * 86400);
        yes (f.articles.length == 1 && f.find ("atu-2026-117") != null, "only the saved one stays: " + titles (f.articles));
        // no more than the most kept, newest first
        var many = new StringBuilder ("<rss version=\"2.0\"><channel><title>Many</title>");
        for (int i = 0; i < MAX_PER_FEED + 20; i++)
            many.append ("<item><guid>%d</guid><title>Item %d</title><pubDate>%s</pubDate></item>".printf (i, i, new DateTime.from_unix_utc (NOW - i * 60).format ("%a, %d %b %Y %H:%M:%S +0000")));
        many.append ("</channel></rss>");
        var big = s.add (sample (many.str, "https://example.org/many"), NOW);
        yes (big.articles.length == MAX_PER_FEED && big.articles[0].title == "Item 0", "the newest %d: %d".printf (MAX_PER_FEED, big.articles.length));
    });

    Test.add_func ("/list", () => {
        var s = Samples.store (NOW);
        yes (s.list (Shown.ALL).length == 7, "all: %d".printf (s.list (Shown.ALL).length));
        eq (titles (s.list (Shown.UNREAD)), "Members vote on Millbrook Court repairs plan | A second oven, and six more members | The winter reading circle starts on Tuesday", "unread, newest first");
        eq (titles (s.list (Shown.SAVED)), "Winter heating: what to do when it fails", "saved");
        yes (s.list (Shown.FEED, s.feeds[1]).length == 2, "one feed");
        eq (titles (s.list (Shown.ALL, null, "BAKERY")), "A second oven, and six more members | Members' meeting: the 2027 budget", "found by the feed's name");
        eq (titles (s.list (Shown.ALL, null, "reunion")), "", "nothing");
        s.feeds[2].articles[0].title = "Réunion du cercle";
        eq (titles (s.list (Shown.ALL, null, "reunion")), "Réunion du cercle", "accents aside");
        s.mark_all_read (Shown.FEED, s.feeds[0]);
        yes (s.feeds[0].unread () == 0 && s.unread () == 2, "a feed marked read: %d left".printf (s.unread ()));
        yes (s.saved () == 1 && s.count () == 7, "counts");
    });

    Test.add_func ("/edition", () => {
        yes (new Store (null).edition ().length == 0, "empty edition");
        var s = Samples.store (NOW);
        var all = s.list (Shown.ALL);
        all[0].read = true;
        var stories = s.edition ();
        yes (stories[0] == s.list (Shown.UNREAD)[0], "unread leads");
        yes (stories[1].feed != stories[0].feed && stories[2].feed != stories[0].feed &&
             stories[1].feed != stories[2].feed, "different sources");
        foreach (var a in all) yes (stories.find (a), "no stories lost");
        s.mark_all_read (Shown.ALL, null);
        yes (s.edition ()[0] == all[0], "latest leads when caught up");
    });

    Test.add_func ("/store-file", () => {
        var file = Path.build_filename (dir, "data", "news.json");
        var s = Samples.store (NOW);
        s.file = file;
        s.check_automatically = false;
        s.text_size = 14; s.paper = "sepia"; s.leading = 65; s.measure = 580;
        s.feeds[0].etag = "\"abc\"";
        s.feeds[1].problem = "riverside-bakery.example.org is busy (503).";
        try { s.save (); } catch (Error e) { error ("saving: %s", e.message); }
        yes ((FileUtils.test (file, FileTest.EXISTS)), "written");
        var back = new Store (file);
        back.load ();
        yes (back.problem == null, "read without trouble");
        yes (back.paper == "sepia" && back.leading == 65 && back.measure == 580, "reading preferences");
        yes (!back.check_automatically && back.text_size == 14 && back.checked == s.checked, "the settings");
        yes (back.feeds.length == 3 && back.count () == 7 && back.unread () == s.unread () && back.saved () == 1, "the feeds and their articles");
        eq (back.feeds[0].etag, "\"abc\"", "the ETag");
        eq (back.feeds[1].problem, "riverside-bakery.example.org is busy (503).", "a feed's trouble");
        var a = back.feeds[0].articles[0];
        var o = s.feeds[0].articles[0];
        yes (a.id == o.id && a.title == o.title && a.content == o.content && a.published == o.published && a.found == o.found && a.feed == back.feeds[0], "an article, whole");

        // a write that fails leaves the last good copy
        string before;
        try { FileUtils.get_contents (file, out before); } catch (Error e) { error (e.message); }
        FileUtils.chmod (Path.get_dirname (file), 0500);
        bool failed = false;
        back.feeds.remove_index (0);
        if (Posix.getuid () != 0) {      // root writes anywhere
            try { back.save (); } catch (Error e) { failed = true; }
            yes (failed, "a write into a folder that can't be written fails");
            string after;
            try { FileUtils.get_contents (file, out after); } catch (Error e) { error (e.message); }
            yes (after == before, "and the file is as it was");
        }
        FileUtils.chmod (Path.get_dirname (file), 0700);
        // (as root too: a folder that's a file can't be written into, and saying so is the window's to do)
        var blocked = new Store (Path.build_filename (file, "news.json"));
        failed = false;
        try { blocked.save (); } catch (Error e) { failed = true; }
        yes (failed, "a write that can't happen is an error, not silence");

        // a damaged file is put aside, not written over
        try { FileUtils.set_contents (file, "{\"version\": 1, \"feeds\": [ {\"url\": "); } catch (Error e) { error (e.message); }
        var damaged = new Store (file);
        damaged.load ();
        yes (damaged.problem != null && damaged.problem.contains ("couldn't be read") && damaged.feeds.length == 0, damaged.problem ?? "no problem said");
        yes (!FileUtils.test (file, FileTest.EXISTS), "moved aside");
        int aside = 0;
        try {
            var d = Dir.open (Path.get_dirname (file));
            string? n;
            while ((n = d.read_name ()) != null) if (n.has_prefix ("news.json.unreadable-")) aside++;
        } catch (Error e) { error (e.message); }
        yes (aside == 1, "kept beside it");
        // a newer News's file too
        try { FileUtils.set_contents (file, "{\"version\": 9, \"feeds\": []}"); } catch (Error e) { error (e.message); }
        var newer = new Store (file);
        newer.load ();
        yes (newer.problem != null && newer.problem.contains ("newer News"), newer.problem ?? "no problem said");
        // and no file at all is no trouble
        var none = new Store (Path.build_filename (dir, "nowhere", "news.json"));
        none.load ();
        yes (none.problem == null && none.feeds.length == 0 && none.check_automatically, "a first start");
    });

    Test.add_func ("/network", () => {
        var loop = new MainLoop ();
        network_test.begin ((o, r) => {
            try { network_test.end (r); } catch (Error e) { error ("%s", e.message); }
            loop.quit ();
        });
        loop.run ();
    });

    var r = Test.run ();
    try { new Subprocess.newv ({ "rm", "-rf", dir }, SubprocessFlags.NONE).wait (); } catch (Error e) { }
    return r;
}

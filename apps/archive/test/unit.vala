// SPDX-License-Identifier: GPL-3.0-or-later
// People's Archive's model: books read from EPUB and text, the sources' feeds and pages read from samples, the
// shelf, and the network through a stand-in server on this computer (no network in tests).
using PeoplesArchive;

string dir;

// a 1×1 PNG
const string PNG = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==";

const string FEED = """<?xml version="1.0" encoding="utf-8"?>
<feed xmlns="http://www.w3.org/2005/Atom" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:opds="http://opds-spec.org/2010/catalog">
  <id>https://www.gutenberg.org/ebooks/search.opds/?query=marx</id>
  <title>Books: marx</title>
  <link rel="search" type="application/opensearchdescription+xml" href="/catalog/osd-books.xml"/>
  <link rel="next" type="application/atom+xml;profile=opds-catalog" href="/ebooks/search.opds/?query=marx&amp;start_index=26"/>
  <entry>
    <title>Sort Alphabetically by Title</title>
    <link type="application/atom+xml;profile=opds-catalog" rel="http://opds-spec.org/sort/new" href="/ebooks/search.opds/?query=marx&amp;sort_order=title"/>
  </entry>
  <entry>
    <title>The Communist Manifesto</title>
    <author><name>Marx, Karl</name></author>
    <author><name>Engels, Friedrich</name></author>
    <link type="application/atom+xml;profile=opds-catalog" rel="subsection" href="/ebooks/61.opds"/>
  </entry>
  <entry>
    <title>Value, Price and Profit</title>
    <author><name>Marx, Karl</name></author>
    <dcterms:language>en</dcterms:language>
    <dcterms:rights>Public domain in the USA.</dcterms:rights>
    <summary>An address of 1865.</summary>
    <link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="/ebooks/4041.epub.noimages"/>
    <link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="/ebooks/4041.epub3.images"/>
    <link rel="http://opds-spec.org/acquisition" type="application/x-mobipocket-ebook" href="/ebooks/4041.kf8.images"/>
    <link rel="alternate" type="text/html" href="/ebooks/4041"/>
  </entry>
</feed>
""";

const string CATALOGUE = "Text#,Type,Issued,Title,Language,Authors,Subjects,LoCC,Bookshelves\n" +
    "61,Text,1993-01-01,The Communist Manifesto,en,\"Marx, Karl, 1818-1883; Engels, Friedrich, 1820-1895\",Communism,HX,Politics\n" +
    "1342,Text,1998-06-01,\"Pride and Prejudice\",en,\"Austen, Jane, 1775-1817\",\"Courtship -- Fiction; England -- Fiction\",PR,Best Books Ever Listings\n" +
    "10001,Sound,2003-11-01,An Audio Book,en,\"Reader, A\",,,\n" +
    "6130,Text,2004-07-01,\"The Iliad\nA new translation, with \"\"notes\"\"\",en,\"Homer, 751? BCE-651? BCE; Butler, Samuel, 1835-1902 [Translator]\",Epic poetry,PA,\n";

void eq (string? got, string? want, string what) {
    if (got != want) error ("%s: got «%s», expected «%s»", what, got ?? "(null)", want ?? "(null)");
}

void yes (bool ok, string what) {
    if (!ok) error ("%s", what);
}

string texts (GenericArray<Block> blocks, int kind = -1) {
    var sb = new StringBuilder ();
    for (int i = 0; i < blocks.length; i++) {
        if (kind >= 0 && (int) blocks[i].kind != kind) continue;
        if (sb.len > 0) sb.append (" | ");
        sb.append (blocks[i].text);
    }
    return sb.str;
}

string titles (GenericArray<Listing> list) {
    var sb = new StringBuilder ();
    for (int i = 0; i < list.length; i++) { if (i > 0) sb.append (" | "); sb.append (list[i].title); }
    return sb.str;
}

string epub3 () {
    var f = Path.build_filename (dir, "book.epub");
    try {
        Samples.write_epub (f, "A Test Book", "Ann Author", {
            "Opening", "<p>It was&nbsp;a  dark\n   night &mdash; <em>very</em> dark.</p><blockquote><p>A quoted line.</p></blockquote><hr/><p><img src=\"../images/cover.png\" alt=\"x\"/></p>",
            "Lists", "<ol><li>First</li><li>Second <strong>strong</strong></li></ol><ul><li>Dot</li></ul><pre>  kept   as is\nline two</pre><table><tr><th>A</th><td>B</td></tr></table>"
        }, "en", new Bytes (Base64.decode (PNG)), "https://example.org/a?b=1&c=2");
    } catch (Error e) { error ("writing the sample: %s", e.message); }
    return f;
}

/// A server on this computer answering in place of the sources; it notes what was asked.
class Stand : Object {
    public delegate void Answer (string url, Soup.ServerMessage msg);
    public Soup.Server server;
    public GenericArray<string> asked = new GenericArray<string> ();
    public string? agent;
    public string? auth;
    private Answer answer;
    public string base_url;

    public Stand (owned Answer answer) {
        this.answer = (owned) answer;
        server = (Soup.Server) Object.new (typeof (Soup.Server));
        server.add_handler (null, (s, msg, path, query) => {
            var u = msg.get_uri ();
            var url = u.get_path () + (u.get_query () != null ? "?" + u.get_query () : "");
            asked.add (url);
            if (asked.length == 1) {
                agent = msg.get_request_headers ().get_one ("User-Agent");
                auth = msg.get_request_headers ().get_one ("Authorization");
            }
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

async void download_test () throws Error {
    var f = epub3 ();
    uint8[] epub;
    FileUtils.get_data (f, out epub);
    var stand = new Stand ((url, msg) => {
        if (url.has_suffix (".epub")) Stand.reply (msg, 200, "application/epub+zip", epub);
        else Stand.reply (msg, 200, "text/html", "<!DOCTYPE html><html>Busy</html>".data);
    });
    var net = new Net (stand.base_url);
    var ok = Path.build_filename (dir, "ok.epub");
    yield net.download ("https://example.org/a.epub", ok, null, null, "reader@example.org");
    yes (Book.is_zip (ok), "the download is the book");
    yes (stand.agent != null && stand.agent.contains ("PeoplesArchive/1.0"), "it says who is asking: " + (stand.agent ?? "nobody"));
    eq (stand.auth, "Basic " + Base64.encode ("reader@example.org:".data), "it signs in");
    try {
        yield net.download ("https://example.org/page", Path.build_filename (dir, "bad"), null, null);
        error ("a web page was taken as a book");
    } catch (NetError e) {
        yes (e.message.contains ("web page"), e.message);
    }
}

async void opds_test () throws Error {
    var stand = new Stand ((url, msg) => {
        string body;
        if (url.contains ("query=marx")) body = FEED;
        else if (url.has_suffix ("/ebooks/61.opds")) body = FEED.replace ("4041", "61");
        else body = "<feed xmlns=\"http://www.w3.org/2005/Atom\"/>";
        Stand.reply (msg, 200, "application/atom+xml", body.data);
    });
    var net = new Net (stand.base_url);
    var pg = new OpdsSource ("A catalogue", "https://www.gutenberg.org/ebooks/search.opds/", "https://www.gutenberg.org/ebooks/search.opds/?query={searchTerms}", "", "", "");
    var r = yield pg.search (net, "marx", null, null);
    eq (stand.asked[0], "/ebooks/search.opds/?query=marx", "the search address");
    yes (r.books.length == 2, "two books: " + titles (r.books));
    yes (r.next != null, "a next page");
    var file = yield pg.download_for (net, r.books[0], null);
    eq (file, "https://www.gutenberg.org/ebooks/61.epub3.images", "the file, through the book's feed");
}

async void gutenberg_test () throws Error {
    var mem = new MemoryOutputStream.resizable ();
    var z = new ConverterOutputStream (mem, new ZlibCompressor (ZlibCompressorFormat.GZIP, -1));
    size_t w;
    z.write_all (CATALOGUE.data, out w);
    z.close ();
    var gz = mem.steal_as_bytes ();
    var stand = new Stand ((url, msg) => {
        if (url.has_suffix ("pg_catalog.csv.gz")) Stand.reply (msg, 200, "application/gzip", gz.get_data ());
        else if (url.has_suffix ("pg61-images-3.epub")) Stand.reply (msg, 404);
        else if (url.has_suffix ("pg61-images.epub")) Stand.reply (msg, 200);
        else Stand.reply (msg, 503);
    });
    var net = new Net (stand.base_url);
    var pg = new GutenbergSource (dir);
    var r = yield pg.search (net, "marx manifesto", null, null);
    eq (titles (r.books), "The Communist Manifesto", "the search");
    yes (stand.asked.length == 1, "the catalogue, fetched once");
    var browse = yield pg.search (net, "", null, null);
    eq (browse.books[0].title, "The Iliad A new translation, with \"notes\"", "the newest first");
    yes (stand.asked.length == 1, "the catalogue, still once");
    var file = yield pg.download_for (net, r.books[0], null);
    eq (file, "https://gutenberg.pglaf.org/cache/epub/61/pg61-images.epub", "the first file the mirror has");
    yes (FileUtils.test (Path.build_filename (dir, "pg_catalog.csv"), FileTest.EXISTS), "the catalogue is kept for a week");
    // a busy source is said so in plain words
    try {
        yield net.text ("https://www.gutenberg.org/ebooks/search.opds/");
        error ("a busy source was taken as an answer");
    } catch (NetError e) {
        yes (e.message.contains ("busy, or turning programs away"), e.message);
        yes (e.message.has_prefix ("www.gutenberg.org"), e.message);
    }
}

// ProleWiki's pages, as its server sends them, cut down
string wiki_page (string name, string body) {
    return "<!DOCTYPE html><html><head><title>x</title><script>RLCONF={\"wgPageName\":\"%s\",\"wgNamespaceNumber\":3000};</script></head><body><div id=\"mw-content-text\"><div class=\"mw-content-ltr mw-parser-output\" lang=\"en\">%s</div></div></body></html>".printf (name, body);
}

const string WIKI_FRONT = """<style>.library-card{width:200px}</style><h2>Selected authors</h2>
<div class="library-card"><a href="/wiki/Category:Library_works_by_Karl_Marx"><img src="x.jpg"></a><a href="/wiki/Category:Library_works_by_Karl_Marx">Karl Marx</a></div>
<a href="/wiki/Category:Library_works_about_China">China</a> <a href="/wiki/Category:Library_works_by_Nobody">Nobody</a>
<a href="/wiki/Category:Interviews">Interviews</a> <a href="/wiki/Juche">Juche</a>""";

const string WIKI_MARX = """<style>.library-cat-table{color:red}</style><table class="wikitable sortable library-cat-table"><tbody>
<tr><th>Title</th><th>Author</th><th>Published</th><th>Type</th><th>Summary</th></tr>
<tr><td><a href="/wiki/Category:Capital_volume_I">Capital volume I</a></td><td></td><td></td><td></td><td></td></tr>
<tr><td><a href="/wiki/Library:Wage_labour_%26_capital">Wage labour &amp; capital</a>
</td><td>Karl Marx</td><td>1849</td><td>Pamphlet</td><td>On wages.</td></tr>
<tr><td><a href="/wiki/Library:Karl_Marx/A_letter">Karl Marx/A letter</a></td><td>Karl Marx</td><td></td><td></td><td></td></tr></tbody></table>
<div id="mw-pages"><a href="/wiki/Library:Hidden">Library:Hidden</a></div>""";

const string WIKI_CAPITAL = """</div><div id="mw-pages"><ul><li><a href="/wiki/Library:Karl_Marx/Capital,_vol._I">Library:Karl Marx/Capital, vol. I</a></li>
<li><a href="/wiki/Library:Karl_Marx/Capital,_vol._I/Money">Library:Karl Marx/Capital, vol. I/Money</a></li>
<li><a href="/wiki/Library:Karl_Marx/Capital,_vol._I/Money/Exchange">Library:Karl Marx/Capital, vol. I/Money/Exchange</a></li></ul>""";

const string WIKI_TEXT = """<table class="infobox vcard"><tbody><tr><th colspan="2">Wage labour &amp; capital</th></tr>
<tr><th>Author</th><td><a href="/wiki/Karl_Marx">Karl Marx</a></td></tr><tr><th>First published</th><td>1849<br>Cologne</td></tr>
<tr><th>Source</th><td><a href="https://www.marxists.org/wages/">Marxists Internet Archive</a></td></tr></tbody></table>
<div class="book-toc"><ol><li><a href="/wiki/Library:Wage_labour_%26_capital/Wages">Wages</a></li></ol></div>
<section><p><br>
</p><p><br>
Before the &lt;first&gt; heading.</p></section>
<h2><span class="citizen-section-indicator"></span><span class="mw-headline" id="Wages">Wages</span><span class="mw-editsection">[edit]</span></h2>
<section><p>What are <a href="/wiki/Wages">wages</a>?<sup id="cite_ref-1"><a href="#cite_note-1">[1]</a></sup> <span style="display: none;">hidden</span><i>So &amp; so</i>.</p>
<h3><span id="Inner">Inner</span></h3><blockquote>Quoted<img src="/p.jpg" alt="p"></blockquote></section>
<h2><span class="mw-headline" id="Empty">Empty</span></h2><section><p><br></p></section>
<h2><span class="mw-headline" id="Notes">Notes</span></h2>
<section><ol><li id="cite_note-1"><span class="mw-cite-backlink"><a href="#cite_ref-1">up</a></span> A note.</li></ol></section><script>evil()</script>""";

async void prolewiki_test () throws Error {
    var stand = new Stand ((url, msg) => {
        string? body = null;
        switch (url) {          // libsoup's server has decoded it: %26 is & by now
        case "/robots.txt": body = "User-agent: *\nDisallow: /w/api.php\nDisallow: /wiki/Library:Secret\nAllow: /\n"; break;
        case "/wiki/ProleWiki:Library": body = wiki_page ("ProleWiki:Library", WIKI_FRONT); break;
        case "/wiki/Category:Library_works_by_Karl_Marx": body = wiki_page ("Category:Library_works_by_Karl_Marx", WIKI_MARX); break;
        case "/wiki/Category:Capital_volume_I": body = wiki_page ("Category:Capital_volume_I", WIKI_CAPITAL); break;
        case "/wiki/Category:Library_works_about_China": body = wiki_page ("x", WIKI_MARX.replace ("Wage_labour_%26_capital", "Red_star").replace ("Wage labour &amp; capital", "Red star over China")); break;
        case "/wiki/Category:Interviews": body = wiki_page ("x", ""); break;
        case "/wiki/Library:Wage_labour_&_capital": body = wiki_page ("Library:Wage_labour_\\u0026_capital", WIKI_TEXT); break;
        case "/wiki/Library:Karl_Marx/Capital,_vol._I": body = wiki_page ("Library:Karl_Marx/Capital,_vol._I",
            "<ul><li><a href=\"/wiki/Library:Capital,_vol._I/Money\">Money</a><ul><li><a href=\"/wiki/Library:Capital,_vol._I/Money/One\">1 One</a></li></ul></li>" +
            "<li><a href=\"/wiki/Library:Capital,_vol._I/Lost\">Lost</a></li><li><a href=\"/wiki/Library:Capital,_vol._I/Moved\">Moved</a></li></ul>"); break;
        case "/wiki/Library:Capital,_vol._I/Moved": body = wiki_page ("Library:Capital,_vol._I/Moved",
            "<div class=\"redirectMsg\"><p>Redirect to:</p><ul class=\"redirectText\"><li><a href=\"/w/index.php?title=x&amp;redirect=no\" title=\"Library:There now\">x</a></li></ul></div>"); break;
        case "/wiki/Library:There_now": body = wiki_page ("Library:There_now", "<p>It moved.</p>"); break;
        case "/wiki/Library:Capital,_vol._I/Money": body = wiki_page ("Library:Karl_Marx/Capital,_vol._I/Money",
            "<table class=\"sidebar\"><tr><td>Beside</td></tr></table><p>Money first.</p><h2 id=\"One\">One</h2><p>Gold<sup><a href=\"#n\">1</a></sup></p><p id=\"n\">Note</p>"); break;
        }
        if (body == null) Stand.reply (msg, 404); else Stand.reply (msg, 200, "text/html", body.data);
    });
    var net = new Net (stand.base_url);
    var folder = Path.build_filename (dir, "prolewiki");
    var src = new ProleWikiSource (folder);
    src.pause = 0;
    int told = 0;
    src.reading.connect ((done, of) => { told++; });

    // what a search names is read, and what's inside it, and nothing else
    var r = yield src.search (net, "karl marx", null, null);
    eq (titles (r.books), "Wage labour & capital | A letter | Capital, vol. I", "Marx's works");
    yes (stand.asked.length == 4, "the rules, the front page and two lists: %d".printf (stand.asked.length));
    yes (told == 2, "it says how far it is");
    eq (r.next, "rest", "there's more to look in");
    eq (r.books[0].author, "Karl Marx", "writer");
    eq (r.books[0].summary, "1849 · Pamphlet · On wages.", "what the list says");
    eq (r.books[0].page, "https://en.prolewiki.org/wiki/Library:Wage_labour_%26_capital", "page");
    eq (r.books[1].author, "Karl Marx", "the writer's folder isn't part of the title");

    // a title nothing read so far has: the others, until it's found
    r = yield src.search (net, "red star", null, null);
    eq (titles (r.books), "Red star over China", "found in another list");
    yes (stand.asked.length == 5, "one more list");
    r = yield src.search (net, "red star", r.next, null);
    yes (r.next == null && r.note == null, "all of them read");
    yes (stand.asked.length == 7, "the last two, one of which isn't there");

    // kept for the next time
    var again = new ProleWikiSource (folder);
    r = yield again.search (net, "labour", null, null);
    eq (titles (r.books), "Wage labour & capital", "from what was kept");
    r = yield again.search (net, "", null, null);
    eq (titles (r.books), "Karl Marx | About China | Capital volume I", "the lists with something in them");
    eq (r.books[0].shelf, "Karl Marx", "a list opens by its name");
    yes (stand.asked.length == 7, "nothing asked again");
    r = yield again.search (net, "https://en.prolewiki.org/wiki/Library:Wage_labour_%26_capital#Wages", null, null);
    eq (r.books[0].page, "https://en.prolewiki.org/wiki/Library:Wage_labour_%26_capital", "a text by its address");

    // a text on one page
    var f = Path.build_filename (dir, "wages.epub");
    yield src.fetch_book (net, r.books[0], f, null, null);
    var b = Book.open (f);
    eq ("%s, %s".printf (b.title, b.author), "Wage labour & capital, Karl Marx", "the book");
    eq (b.source, r.books[0].page, "where it came from");
    yes (b.rights.contains ("no licence"), b.rights);
    string[] ch = {};
    for (int i = 0; i < b.chapters.length; i++) ch += b.chapters[i].title;
    eq (string.joinv ("|", ch), "Wage labour & capital|Wages|Notes|About this text", "a chapter for each heading with words under it");
    eq (texts (b.chapter_blocks (0), BlockKind.PARAGRAPH), "Before the <first> heading.", "before the first heading");
    eq (texts (b.chapter_blocks (1), BlockKind.PARAGRAPH), "What are wages?[1] So & so.", "the words, without what's hidden");
    eq (texts (b.chapter_blocks (1), BlockKind.HEADING), "Wages | Inner", "headings");
    eq (texts (b.chapter_blocks (1), BlockKind.QUOTE), "Quoted", "a quote, without its picture");
    yes (b.read ("OEBPS/text/chapter-2.xhtml").contains ("href=\"chapter-3.xhtml#cite_note-1\""), "a note in another chapter");
    yes (texts (b.chapter_blocks (3), BlockKind.PARAGRAPH).contains ("First published: 1849, Cologne"), "what its box says");
    yes (texts (b.chapter_blocks (3), BlockKind.PARAGRAPH).contains ("https://www.marxists.org/wages/"), "where the text is from");

    // a text on several pages, one of them missing
    var l = new Listing ();
    l.title = "Capital, vol. I"; l.author = "Karl Marx"; l.page = "https://en.prolewiki.org/wiki/Library:Karl_Marx/Capital,_vol._I";
    yield src.fetch_book (net, l, f, null, null);
    b = Book.open (f);
    eq (b.author, "Karl Marx", "the list's writer, when the page has none");
    ch = {};
    for (int i = 0; i < b.chapters.length; i++) ch += b.chapters[i].title;
    eq (string.joinv ("|", ch), "Capital, vol. I|Money|One|Moved|About this text", "a part once, though it has a page of its own too");
    eq (texts (b.chapter_blocks (1), BlockKind.PARAGRAPH), "Money first.", "a part, without the box beside it");
    eq (texts (b.chapter_blocks (3), BlockKind.PARAGRAPH), "It moved.", "a part that moved");
    yes (b.read ("OEBPS/text/chapter-3.xhtml").contains ("href=\"#n\""), "a note in the same chapter");
    eq (texts (b.chapter_blocks (4), BlockKind.LIST_ITEM), "• Lost", "it says what's missing");

    // what its robots.txt closes isn't asked for
    int before = stand.asked.length;
    l.page = "https://en.prolewiki.org/wiki/Library:Secret";
    try {
        yield src.fetch_book (net, l, f, null, null);
        error ("a closed page was read");
    } catch (NetError e) { yes (e is NetError.REFUSED, e.message); }
    yes (stand.asked.length == before, "it wasn't asked for");
}

void wait_prolewiki_test () {
    var loop = new MainLoop ();
    prolewiki_test.begin ((o, r) => {
        try { prolewiki_test.end (r); } catch (Error e) { error ("%s", e.message); }
        loop.quit ();
    });
    loop.run ();
}

void wait_download_test () {
    var loop = new MainLoop ();
    download_test.begin ((o, r) => {
        try { download_test.end (r); } catch (Error e) { error ("%s", e.message); }
        loop.quit ();
    });
    loop.run ();
}

void wait_opds_test () {
    var loop = new MainLoop ();
    opds_test.begin ((o, r) => {
        try { opds_test.end (r); } catch (Error e) { error ("%s", e.message); }
        loop.quit ();
    });
    loop.run ();
}

void wait_gutenberg_test () {
    var loop = new MainLoop ();
    gutenberg_test.begin ((o, r) => {
        try { gutenberg_test.end (r); } catch (Error e) { error ("%s", e.message); }
        loop.quit ();
    });
    loop.run ();
}

int main (string[] args) {
    Test.init (ref args);
    try { dir = DirUtils.make_tmp ("archive-test-XXXXXX"); } catch (Error e) { error (e.message); }

    Test.add_func ("/epub3", () => {
        Book? b = null;
        try { b = Book.open (epub3 ()); } catch (Error e) { error (e.message); }
        eq (b.title, "A Test Book", "title");
        eq (b.author, "Ann Author", "author");
        eq (b.language, "en", "language");
        eq (b.source, "https://example.org/a?b=1&c=2", "where it came from");
        eq (b.cover_path, "OEBPS/images/cover.png", "cover");
        yes (b.read_bytes (b.cover_path) != null, "the cover can be read");
        var ch = new GenericArray<string> (); var co = new GenericArray<string> ();
        for (int i = 0; i < b.chapters.length; i++) ch.add (b.chapters[i].title);
        for (int i = 0; i < b.contents.length; i++) co.add (b.contents[i].title);
        eq (Book.join (ch, "|"), "Opening|Lists", "chapters");
        eq (Book.join (co, "|"), "Opening|Lists", "contents");

        var one = b.chapter_blocks (0);
        yes (one[0].kind == BlockKind.HEADING, "a heading first");
        eq (one[0].text, "Opening", "the heading");
        eq (one[1].text, "It was a dark night — very dark.", "entities, and spaces collapsed");
        bool italic = false;
        for (int i = 0; i < one[1].runs.length; i++) if (one[1].runs[i].italic && one[1].runs[i].text == "very") italic = true;
        yes (italic, "an italic run");
        yes (one[2].kind == BlockKind.QUOTE, "a quote");
        yes (one[3].kind == BlockKind.RULE, "a rule");
        int images = 0; string? img = null;
        for (int i = 0; i < one.length; i++) if (one[i].kind == BlockKind.IMAGE) { images++; img = one[i].image; }
        yes (images == 1, "one picture");
        eq (img, "OEBPS/images/cover.png", "../ resolved from text/");

        var two = b.chapter_blocks (1);
        eq (texts (two, BlockKind.LIST_ITEM), "1. First | 2. Second strong | • Dot", "lists");
        bool bold = false;
        for (int i = 0; i < two.length; i++)
            if (two[i].text.has_prefix ("2."))
                for (int k = 0; k < two[i].runs.length; k++) if (two[i].runs[k].bold && two[i].runs[k].text == "strong") bold = true;
        yes (bold, "a bold run");
        eq (texts (two, BlockKind.PREFORMATTED), "  kept   as is\nline two", "preformatted");
        eq (two[two.length - 1].text, "A · B", "a table row");
    });

    Test.add_func ("/epub2", () => {
        var f = Path.build_filename (dir, "old.epub");
        try {
            FileUtils.remove (f);
            var zip = new Archive.Write ();
            zip.set_format_zip ();
            zip.open_filename (f);
            Samples.put (zip, "mimetype", "application/epub+zip".data);
            Samples.put (zip, "META-INF/container.xml", "<container xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\" version=\"1.0\"><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>".data);
            Samples.put (zip, "OEBPS/content.opf", ("<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"2.0\"><metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:title>Old  Book</dc:title><dc:creator>One</dc:creator><dc:creator>Two</dc:creator><meta name=\"cover\" content=\"img\"/></metadata>" +
                "<manifest><item id=\"ncx\" href=\"toc.ncx\" media-type=\"application/x-dtbncx+xml\"/><item id=\"a\" href=\"Text/a.html\" media-type=\"application/xhtml+xml\"/><item id=\"b\" href=\"Text/b%20two.html\" media-type=\"application/xhtml+xml\"/><item id=\"img\" href=\"Images/c.png\" media-type=\"image/png\"/></manifest>" +
                "<spine toc=\"ncx\"><itemref idref=\"a\"/><itemref idref=\"b\"/></spine></package>").data);
            Samples.put (zip, "OEBPS/toc.ncx", "<ncx xmlns=\"http://www.daisy.org/z3986/2005/ncx/\"><navMap><navPoint><navLabel><text>The A</text></navLabel><content src=\"Text/a.html\"/><navPoint><navLabel><text>Inside A</text></navLabel><content src=\"Text/a.html#deep\"/></navPoint></navPoint><navPoint><navLabel><text>The B</text></navLabel><content src=\"Text/b%20two.html\"/></navPoint></navMap></ncx>".data);
            Samples.put (zip, "OEBPS/Text/a.html", "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><p>One.</p><h3 id=\"deep\">Deep</h3><p>Two&hellip;</p></body></html>".data);
            Samples.put (zip, "OEBPS/Text/b two.html", "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><div>Loose text in a div.<br/>After a break.</div></body></html>".data);
            Samples.put (zip, "OEBPS/Images/c.png", Base64.decode (PNG));
            zip.close ();
        } catch (Error e) { error (e.message); }
        Book? b = null;
        try { b = Book.open (f); } catch (Error e) { error (e.message); }
        eq (b.title, "Old Book", "title");
        eq (b.author, "One, Two", "authors");
        eq (b.cover_path, "OEBPS/Images/c.png", "cover");
        eq ("%s|%s".printf (b.chapters[0].title, b.chapters[1].title), "The A|The B", "chapters");
        yes (b.chapters.length == 2, "two chapters");
        TocEntry? inside = null;
        for (int i = 0; i < b.contents.length; i++) if (b.contents[i].title == "Inside A") inside = b.contents[i];
        yes (inside != null, "Inside A in the contents");
        eq ("%d %s %d".printf (inside.chapter, inside.fragment, inside.depth), "0 deep 1", "Inside A");
        var a = b.chapter_blocks (0);
        eq (texts (a, BlockKind.HEADING), "Deep", "the heading");
        for (int i = 0; i < a.length; i++) if (a[i].kind == BlockKind.HEADING) eq (a[i].anchor, "deep", "its anchor");
        eq (a[a.length - 1].text, "Two…", "an entity");
        var bb = b.chapter_blocks (1);
        yes (bb.length == 1, "one block");
        eq (bb[0].text, "Loose text in a div.\nAfter a break.", "loose text and a break");
    });

    Test.add_func ("/text", () => {
        var f = Path.build_filename (dir, "pg.txt");
        Book? b = null;
        try {
            FileUtils.set_contents (f, "Title: The Text\nAuthor: Some Writer\n\nFirst para\ncontinues here.\n\n\nSecond.\n");
            b = Book.open (f);
        } catch (Error e) { error (e.message); }
        eq (b.title, "The Text", "title");
        eq (b.author, "Some Writer", "author");
        eq (texts (b.chapter_blocks (0)), "Title: The Text Author: Some Writer | First para continues here. | Second.", "paragraphs");
    });

    Test.add_func ("/passage", () => {
        // from line 4: a heading, a blank, a picture on its own, a rule, a paragraph and part of another
        var p = new Passage ("Bourgeois & Proletarians\n\n\xef\xbf\xbc\n⁂\nThe history of all\nFreeman and", 4);
        assert (string.joinv ("|", p.paragraphs) == "Bourgeois & Proletarians|The history of all|Freeman and");
        assert (p.lines.length == 3 && p.lines[0] == 4 && p.lines[1] == 8 && p.lines[2] == 9);
        assert (p.problem () == "");
        int known, unknown;
        assert (p.markup ("Classes <struggle> {S2}. And {S1, S3}{S2}", out known, out unknown)
                == "Classes &lt;struggle&gt; <a href=\"line:8\">¶9</a>. And <a href=\"line:4\">¶5</a> <a href=\"line:9\">¶10</a> <a href=\"line:8\">¶9</a>");
        assert (known == 4 && unknown == 0);
        // a reference to nothing in the passage is taken out, never linked
        assert (p.markup ("So {S7}. Then {S0} {x}", out known, out unknown) == "So. Then {x}");
        assert (known == 0 && unknown == 2);
        assert (p.markup ("Half {S", out known, out unknown) == "Half {S");
        assert (new Passage (" \n\n", 0).problem ().has_prefix ("Select a passage"));
        assert (new Passage (string.nfill (12001, 'x'), 0).problem ().contains ("too much"));
        assert (new Passage (string.nfill (12000, 'x'), 0).problem () == "");
    });

    Test.add_func ("/opds", () => {
        var f = Opds.parse (FEED, "https://www.gutenberg.org/ebooks/search.opds/?query=marx", "PG", "pd");
        eq (f.next, "https://www.gutenberg.org/ebooks/search.opds/?query=marx&start_index=26", "next");
        eq (f.search_description, "https://www.gutenberg.org/catalog/osd-books.xml", "search description");
        yes (f.entries.length == 2, "the sort order isn't a book: " + titles (f.entries));
        var m = f.entries[0];
        eq (m.title, "The Communist Manifesto", "title");
        eq (m.author, "Marx, Karl, Engels, Friedrich", "authors");
        yes (m.download == null, "no download yet");
        eq (m.feed, "https://www.gutenberg.org/ebooks/61.opds", "its feed");
        eq (m.page, "https://www.gutenberg.org/ebooks/61", "its page");
        var v = f.entries[1];
        eq (v.download, "https://www.gutenberg.org/ebooks/4041.epub3.images", "the newest EPUB, with pictures");
        eq (v.page, "https://www.gutenberg.org/ebooks/4041", "page");
        eq (v.language, "en", "language");
        eq (v.licence, "Public domain in the USA.", "rights");
        eq (v.summary, "An address of 1865.", "summary");
        var osd = "<OpenSearchDescription xmlns=\"http://a9.com/-/spec/opensearch/1.1/\"><Url type=\"text/html\" template=\"/x?q={searchTerms}\"/><Url type=\"application/atom+xml\" template=\"/ebooks/search.opds/?query={searchTerms}\"/></OpenSearchDescription>";
        eq (Opds.search_template_from (osd, "https://www.gutenberg.org/catalog/osd-books.xml"), "https://www.gutenberg.org/ebooks/search.opds/?query={searchTerms}", "OpenSearch");
    });

    Test.add_func ("/wikisource", () => {
        var src = new WikisourceSource ("en");
        var json = "{\"continue\":{\"sroffset\":30,\"continue\":\"-||\"},\"query\":{\"search\":[{\"title\":\"The Iron Heel/Chapter 1\",\"snippet\":\"the <span class=\\\"searchmatch\\\">Iron</span> Heel\"},{\"title\":\"The Iron Heel\",\"snippet\":\"A novel &amp; more\"}]}}";
        var r = WikisourceSource.parse (json, src);
        eq (titles (r.books), "The Iron Heel | The Iron Heel/Chapter 1", "whole works first");
        eq (r.books[0].summary, "A novel & more", "summary");
        eq (r.books[0].download, "https://ws-export.wmcloud.org/?format=epub-3&lang=en&page=The_Iron_Heel", "export");
        eq (r.books[1].page, "https://en.wikisource.org/wiki/The_Iron_Heel/Chapter_1", "page");
        eq (r.next, "30", "next");
        yes (src.search_url ("iron heel", 0).contains ("srsearch=iron%20heel"), src.search_url ("iron heel", 0));
    });

    Test.add_func ("/mia", () => {
        var html = """<tr><td><a href="../archive/althusser/index.htm">Louis Althusser</a></td>
<td>For Marx <a href="althusser/For_Marx_-_Louis_Althusser.epub">epub</a> <a href="althusser/For_Marx_-_Louis_Althusser.pdf">pdf</a></td></tr>
<tr><td>Bukharin</td><td>ABC <a href='bukharin/abc-of-communism.epub'>epub</a> <a href="bukharin/abc-of-communism.epub">again</a></td></tr>""";
        var list = MiaSource.parse (html, MiaSource.INDEX_URL, null);
        yes (list.length == 2, "each EPUB once: " + titles (list));
        for (int i = 0; i < list.length; i++) {
            if (list[i].title == "For Marx") {
                eq (list[i].author, "Louis Althusser", "writer from the name");
                eq (list[i].download, "https://www.marxists.org/ebooks/althusser/For_Marx_-_Louis_Althusser.epub", "the file");
            } else {
                eq (list[i].author, "Bukharin", "writer from the folder");
                eq (list[i].title, "abc-of-communism", "title from the name");
            }
        }
    });

    Test.add_func ("/robots", () => {
        var r = new Robots ("User-agent: Other\nDisallow: /\n\nUser-agent: *\n\nDisallow: /*action= # forms\nDisallow: /w/api.php\nDisallow: /*.pdf$\nAllow: /\nAllow: /w/api.php5\n");
        yes (r.allows ("/wiki/Library:A_(b)") && r.allows ("/w/api.php5") && r.allows ("/a.pdf.html"), "allowed");
        yes (!r.allows ("/w/api.php?x") && !r.allows ("/w/index.php?title=A&action=edit") && !r.allows ("/a.pdf"), "not allowed");
        yes (new Robots ("").allows ("/"), "no rules");
    });

    Test.add_func ("/prolewiki", () => { wait_prolewiki_test (); });

    Test.add_func ("/shelf", () => {
        try {
            var lib = new Library (Path.build_filename (dir, "shelf"));
            lib.load ();
            var b = lib.add (epub3 (), "Project Gutenberg", "https://www.gutenberg.org/ebooks/1", "pd");
            eq (b.file, "A Test Book - Ann Author.epub", "a tidy file name");
            yes (FileUtils.test (lib.path_of (b), FileTest.EXISTS), "the file is in the folder");
            yes (lib.from_url ("https://www.gutenberg.org/ebooks/1") == b, "found by its address");
            yes (lib.search ("ann").length == 1, "found by its author");
            yes (lib.search ("nobody").length == 0, "not found");
            // a book put in the folder by hand joins; one whose file went leaves
            File.new_for_path (epub3 ()).copy (File.new_for_path (Path.build_filename (lib.folder, "dropped.epub")), FileCopyFlags.NONE);
            FileUtils.remove (lib.path_of (b));
            var again = new Library (lib.folder);
            again.load ();
            yes (again.books.length == 1, "one book");
            var only = again.books[0];
            eq ("%s %s %d".printf (only.file, only.source, only.chapters), "dropped.epub This computer 2", "the dropped book");
            // and the shelf reads back what it wrote
            only.chapter = 1; only.position = 0.25; only.last_read = new DateTime.now_utc (); only.toggle_bookmark (1);
            again.save ();
            var third = new Library (lib.folder);
            third.load ();
            yes (third.books[0].chapter == 1 && third.books[0].position == 0.25 && third.books[0].last_read != null && third.books[0].has_bookmark (1), "read back");
            third.remove (third.books[0]);
            yes (!FileUtils.test (Path.build_filename (lib.folder, "dropped.epub"), FileTest.EXISTS), "removed");
        } catch (Error e) { error (e.message); }
    });

    Test.add_func ("/download", () => { wait_download_test (); });
    Test.add_func ("/opds-source", () => { wait_opds_test (); });

    Test.add_func ("/gutenberg-catalogue", () => {
        var list = GutenbergSource.parse (CATALOGUE, null);
        eq (titles (list), "The Communist Manifesto | Pride and Prejudice | The Iliad A new translation, with \"notes\"", "texts only");
        eq (list[0].author, "Karl Marx, Friedrich Engels", "authors the right way round");
        eq (list[2].author, "Homer, Samuel Butler", "dates and roles left out");
        eq ("%s %s %s".printf (list[0].download, list[0].page, list[0].language), "61 https://www.gutenberg.org/ebooks/61 en", "the book");
        yes (list[1].summary.contains ("Courtship"), list[1].summary);
        var pg = new GutenbergSource (dir);
        eq (pg.catalogue_url, "https://gutenberg.pglaf.org/cache/epub/feeds/pg_catalog.csv.gz", "the catalogue");
        eq (pg.files_for (1342)[0], "https://gutenberg.pglaf.org/cache/epub/1342/pg1342-images-3.epub", "the best file");
    });

    // the real catalogue is 21 MB: reading one has to take time in step with its size (4 MB took minutes when it didn't)
    Test.add_func ("/gutenberg-large-catalogue", () => {
        var csv = new StringBuilder ("Text#,Type,Issued,Title,Language,Authors,Subjects,LoCC,Bookshelves\n");
        for (int i = 1; i <= 40000; i++)
            csv.append_printf ("%d,Text,2000-01-01,\"Book %d, or \"\"The Large Catalogue\"\"\",en,\"Author, Ann, 1850-1900\",Fiction,PR,\r\n", i, i);
        var timer = new Timer ();
        var list = GutenbergSource.parse (csv.str, null);
        yes (list.length == 40000, "every book");
        eq (list[39999].title, "Book 40000, or \"The Large Catalogue\"", "the last book");
        yes (timer.elapsed () < 30, "read in %.1f s".printf (timer.elapsed ()));
    });

    Test.add_func ("/gutenberg", () => { wait_gutenberg_test (); });

    Test.add_func ("/catalogues", () => {
        var cfg = Path.build_filename (dir, "cfg");
        var list = new GenericArray<SavedCatalogue> ();
        list.add (new SavedCatalogue ("Standard Ebooks", "https://standardebooks.org/feeds/opds", "me@example.org"));
        list.add (new SavedCatalogue ("Broken", "not a url"));
        try { Sources.save_catalogues (list, cfg); } catch (Error e) { error (e.message); }
        var all = Sources.all ("fr", cfg);
        var names = new GenericArray<string> ();
        for (int i = 0; i < all.length; i++) names.add (all[i].name);
        eq (Book.join (names, "|"), "Project Gutenberg|Wikisource|Marxists Internet Archive|ProleWiki|Standard Ebooks", "the sources");
        eq (((WikisourceSource) all[1]).language, "fr", "Wikisource's language");
        var se = (OpdsSource) all[4];
        eq (se.user, "me@example.org", "its user");
        yes (se.custom, "added by a person");
    });

    var r = Test.run ();
    try {
        // tidy up
        var p = new Subprocess.newv ({ "rm", "-rf", dir }, SubprocessFlags.NONE);
        p.wait ();
    } catch (Error e) { }
    return r;
}

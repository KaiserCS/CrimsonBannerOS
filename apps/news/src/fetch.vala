// SPDX-License-Identifier: GPL-3.0-or-later
// The network, through libsoup: each feed asked for at its own address, one at a time, only when a person adds a
// feed or checks, or (if they leave it on) when News opens and every hour while it's open. Every request says it's
// News and nothing about the person: no cookies, no account. A feed that hasn't changed since last time answers
// "not modified" (its ETag and Last-Modified are sent back), so nothing is downloaded again.
namespace News {

public errordomain NetError {
    /// Busy, or turning programs away (503, 429).
    BUSY,
    /// Not there (404, 410).
    NOT_FOUND,
    /// Refused (401, 403).
    REFUSED,
    /// Anything else the site answered.
    FAILED,
    /// Larger than News takes.
    TOO_LARGE,
    /// Not an address News can use.
    BAD_ADDRESS,
    /// A page that names no feed.
    NO_FEED
}

/// What an address answered.
public class Answer : Object {
    public uint8[] data = {};
    /// 304: nothing new since last time.
    public bool unchanged;
    public string etag = "";
    public string modified = "";
    /// The address it came from in the end (after any redirects).
    public string url = "";
}

public class Fetcher : Object {
    public const string AGENT = "CrimsonNews/1.0 (Crimson Banner OS; +https://github.com/KaiserCS/CrimsonBannerOS)";
    /// The most a feed may be (a feed is text; a few hundred kilobytes is usual).
    public const int64 MAX_SIZE = 8 * 1024 * 1024;
    private Soup.Session session;
    /// Tests: every request goes here instead (scheme and host replaced), with no proxy.
    private string? stand_in;

    public Fetcher (string? stand_in = null) {
        this.stand_in = stand_in;
        session = new Soup.Session ();
        session.user_agent = AGENT;
        session.timeout = 30;
        if (stand_in != null) session.proxy_resolver = null;
    }

    private string target (string url) throws Error {
        if (stand_in == null) return url;
        var u = Uri.parse (url, UriFlags.ENCODED);
        var q = u.get_query ();
        return stand_in + u.get_path () + (q != null ? "?" + q : "");
    }

    /// What an address answers; with an ETag or a date from last time, perhaps only that nothing changed.
    public async Answer request (string url, string etag = "", string modified = "", Cancellable? c = null) throws Error {
        var msg = new Soup.Message ("GET", target (url));
        if (msg == null) throw new NetError.BAD_ADDRESS ("%s isn't an address News can use.", url);
        var h = msg.request_headers;
        h.replace ("Accept", "application/rss+xml, application/atom+xml, application/rdf+xml;q=0.9, application/xml;q=0.8, text/xml;q=0.8, text/html;q=0.5, */*;q=0.1");
        if (etag.length > 0) h.replace ("If-None-Match", etag);
        if (modified.length > 0) h.replace ("If-Modified-Since", modified);
        InputStream input;
        try { input = yield session.send_async (msg, Priority.DEFAULT, c); }
        catch (Error e) {
            if (e is IOError.CANCELLED) throw e;
            throw new NetError.FAILED ("%s couldn't be reached. Check that this computer is online, then try again.", Feeds.host_of (url));
        }
        var answer = new Answer ();
        answer.url = stand_in == null ? msg.get_uri ().to_string () : url;
        if (msg.status_code == 304) {
            answer.unchanged = true;
            answer.etag = etag;
            answer.modified = modified;
            try { input.close (); } catch (Error e) { }
            return answer;
        }
        check (msg, url);
        var r = msg.response_headers;
        if (r.get_encoding () == Soup.Encoding.CONTENT_LENGTH && r.get_content_length () > MAX_SIZE) throw too_large (url);
        answer.etag = r.get_one ("ETag") ?? "";
        answer.modified = r.get_one ("Last-Modified") ?? "";
        var got = new ByteArray ();
        var buf = new uint8[65536];
        try {
            while (true) {
                var n = yield input.read_async (buf, Priority.DEFAULT, c);
                if (n <= 0) break;
                got.append (buf[0:(int) n]);
                if (got.len > MAX_SIZE) throw too_large (url);
            }
        } catch (IOError e) {
            if (e is IOError.CANCELLED) throw e;
            throw new NetError.FAILED ("The connection to %s broke off. Try again in a while.", Feeds.host_of (url));
        } finally {
            try { input.close (); } catch (Error e) { }
        }
        answer.data = got.steal ();
        return answer;
    }

    private static Error too_large (string url) {
        return new NetError.TOO_LARGE ("%s sent more than a feed should be (8 MB), so News stopped.", Feeds.host_of (url));
    }

    /// A refusal in plain words, with the site's code.
    private static void check (Soup.Message msg, string url) throws Error {
        uint code = msg.status_code;
        if (code >= 200 && code < 300) return;
        var host = Feeds.host_of (url);
        if (code == 503 || code == 429) throw new NetError.BUSY ("%s is busy, or turning programs away for now (%u). News will try again later.", host, code);
        if (code == 404 || code == 410) throw new NetError.NOT_FOUND ("%s has no feed at this address any more (%u). Look on the site for its feed's new address.", host, code);
        if (code == 401 || code == 403) throw new NetError.REFUSED ("%s refused the request (%u).", host, code);
        if (code >= 500) throw new NetError.FAILED ("%s had a problem (%u). News will try again later.", host, code);
        throw new NetError.FAILED ("%s answered %u.", host, code);
    }

    /// A feed's fresh reading, or null when nothing changed since last time. Its ETag and date are kept on it.
    public async Feed? check_feed (Feed f, Cancellable? c = null) throws Error {
        var a = yield request (f.url, f.etag, f.modified, c);
        if (a.unchanged) return null;
        Feed fresh;
        try { fresh = Feeds.parse (a.data, f.url); }
        catch (FeedError e) { throw new NetError.NO_FEED ("%s sent something that isn't a feed. The site may have moved it: look there for its feed's new address.", Feeds.host_of (f.url)); }
        f.etag = a.etag;
        f.modified = a.modified;
        return fresh;
    }

    /// The feed behind what a person typed: a feed's address, or a site's, whose page names its feed.
    public async Feed find (string typed, Cancellable? c = null) throws Error {
        var url = Feeds.address (typed);
        if (url == null) throw new NetError.BAD_ADDRESS ("“%s” isn't a web address. Give a site's address, such as example.org, or its feed's.", typed.strip ());
        var a = yield request (url, "", "", c);
        try {
            var feed = Feeds.parse (a.data, a.url);
            feed.etag = a.etag;
            feed.modified = a.modified;
            return feed;
        } catch (FeedError e) { }
        var links = Feeds.discover (Feeds.as_text (a.data), a.url);
        if (links.length == 0)
            throw new NetError.NO_FEED ("%s doesn't name a feed on that page. Look on the site for an RSS or Atom link, and give its address.", Feeds.host_of (a.url));
        var b = yield request (links[0], "", "", c);
        try {
            var feed = Feeds.parse (b.data, b.url);
            feed.etag = b.etag;
            feed.modified = b.modified;
            return feed;
        } catch (FeedError e) {
            throw new NetError.NO_FEED ("The feed %s names couldn't be read.", Feeds.host_of (a.url));
        }
    }
}

public delegate void Checking (int done, int total, Feed feed);

/// Checks every feed, one after another, taking in what's new. Each feed's problem is kept on it, in words. Returns
/// how many articles came in unread.
public async int check_all (Store store, Fetcher net, Cancellable? c = null, owned Checking? progress = null) {
    int added = 0;
    var list = new GenericArray<Feed> ();
    foreach (var f in store.feeds) list.add (f);
    for (int i = 0; i < list.length; i++) {
        if (c != null && c.is_cancelled ()) break;
        var f = list[i];
        if (progress != null) progress (i, list.length, f);
        var now = new DateTime.now_utc ().to_unix ();
        try {
            var fresh = yield net.check_feed (f, c);
            if (fresh != null) added += store.merge (f, fresh, now);
            else { f.checked = now; f.problem = ""; store.prune (f, now); }
        } catch (Error e) {
            if (e is IOError.CANCELLED) break;
            f.checked = now;
            f.problem = e.message;
        }
    }
    if (c == null || !c.is_cancelled ()) store.checked = new DateTime.now_utc ().to_unix ();
    return added;
}

}

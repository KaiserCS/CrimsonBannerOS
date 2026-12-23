// SPDX-License-Identifier: GPL-3.0-or-later
// The rest of a download. WebKit can only start one from the beginning, so this asks the site for what's missing (RFC 9110's Range and
// If-Range), with the cookies the browser has for it, and adds it to the part that's kept.
namespace Online {

public class Fetch : Object {
    public signal void moved ();
    public int64 got { get; private set; }
    private Unfinished what;
    private WebKit.NetworkSession? site;        // whose cookies
    private Soup.Session net = new Soup.Session ();
    private Cancellable stop_it = new Cancellable ();
    private unowned App app;

    public Fetch (App app, Unfinished what, WebKit.NetworkSession? site) {
        this.app = app;
        this.what = what;
        this.site = site;
        net.timeout = 60;
        net.user_agent = app.web_settings.user_agent;
        net.remove_feature_by_type (typeof (Soup.ContentDecoder));
    }

    public void stop () { stop_it.cancel (); }

    /// Returns when the whole file is in the part.
    public async void run () throws Error {
        Error? first = null;
        foreach (var url in what.urls) {        // where it led may have been good for a few minutes only, so that comes second
            try { yield take (url); return; }
            catch (Error e) {
                if (!(e is IOError.PERMISSION_DENIED)) throw e;     // the site was fine until the network wasn't
                if (first == null) first = e;
            }
        }
        throw first ?? new IOError.NOT_FOUND ("There's no address to ask.");
    }

    private async void take (string url) throws Error {
        var have = what.can_resume ? what.have : 0;
        for (int tries = 0; tries < 2; tries++) {
            Soup.Message m;
            var body = yield ask (url, have, out m);
            var h = m.response_headers;
            var kind = h.get_content_type (null);
            switch (judge (what, have, m.status_code, h.get_one ("Content-Range"), h.get_one ("ETag"), kind)) {
            case Reply.GOES_ON:
                yield save (body, have);
                return;
            case Reply.HAVE_ALL:
                yield body.close_async (Priority.DEFAULT, null);
                return;
            case Reply.FROM_THE_START:
                what.learn (h.get_encoding () == Soup.Encoding.CONTENT_LENGTH ? h.get_content_length () : 0, kind, h.get_one ("ETag"),
                    h.get_one ("Last-Modified"), h.get_one ("Accept-Ranges"), (h.get_one ("Content-Encoding") ?? "identity") != "identity");
                if ((h.get_one ("Content-Encoding") ?? "identity") != "identity") throw new IOError.PERMISSION_DENIED ("The site sent it in a form that can't be saved from here. Download it from its page again.");
                app.downloads.remember ();
                yield save (body, 0);
                return;
            case Reply.NOT_IT:                  // it has changed there
                yield body.close_async (Priority.DEFAULT, null);
                have = 0;
                break;
            default:
                yield body.close_async (Priority.DEFAULT, null);
                if (m.status_code == 200) throw new IOError.PERMISSION_DENIED ("The site sent a page instead of the file. You may need to sign in there again.");
                throw new IOError.PERMISSION_DENIED ("The site refused (%u %s).".printf (m.status_code, m.reason_phrase ?? ""));
            }
        }
        throw new IOError.PERMISSION_DENIED ("The site sent something else than was asked for.");
    }

    private async InputStream ask (string url, int64 have, out Soup.Message sent) throws Error {
        var at = Uri.parse (url, UriFlags.ENCODED | UriFlags.PARSE_RELAXED);
        for (int hops = 0; hops < 12; hops++) {
            if (site_blocked (app.store.settings ().blocked_sites, at.to_string ())) throw new IOError.PERMISSION_DENIED ("This site is blocked in Settings.");
            var m = new Soup.Message.from_uri ("GET", at);
            m.set_flags (Soup.MessageFlags.NO_REDIRECT);
            m.request_headers.replace ("Accept-Encoding", "identity");
            if (what.referer != "" && hops == 0) m.request_headers.replace ("Referer", what.referer);
            if (have > 0) {
                m.request_headers.replace ("Range", "bytes=%s-".printf (have.to_string ()));
                m.request_headers.replace ("If-Range", what.version ());
            }
            if (site != null) {                 // each site on the way gets its own cookies and nobody else's
                var mine = new SList<Soup.Cookie> ();
                foreach (var c in yield site.get_cookie_manager ().get_cookies (at.to_string (), stop_it)) mine.append (c.copy ());
                if (mine != null) Soup.cookies_to_request (mine, m);
            }
            var body = yield net.send_async (m, Priority.DEFAULT, stop_it);
            var to = m.response_headers.get_one ("Location");
            if (!(m.status_code in new uint[] { 301, 302, 303, 307, 308 }) || to == null) { sent = m; return body; }
            yield body.close_async (Priority.DEFAULT, null);
            var next = Uri.parse_relative (at, to, UriFlags.ENCODED | UriFlags.PARSE_RELAXED);
            if (next.get_scheme () != "https" && !(next.get_scheme () == "http" && at.get_scheme () == "http"))
                throw new IOError.PERMISSION_DENIED ("The site led to an address that isn't safe to follow.");
            at = next;
        }
        throw new IOError.PERMISSION_DENIED ("The site led round in circles.");
    }

    private async void save (InputStream body, int64 from) throws Error {
        // (never through a link somebody put in its place)
        int fd = Posix.open (what.part, Posix.O_WRONLY | Posix.O_CREAT | Posix.O_NOFOLLOW | Posix.O_CLOEXEC | (from > 0 ? 0 : Posix.O_TRUNC), 0600);
        if (fd < 0) throw new IOError.FAILED ("%s", strerror (errno));
        var out = new UnixOutputStream (fd, true);
        if (Posix.lseek (fd, 0, Posix.SEEK_END) != from) throw new IOError.FAILED ("The part that was kept has changed.");
        got = from;
        moved ();
        while (true) {
            var bytes = yield body.read_bytes_async (256 * 1024, Priority.DEFAULT_IDLE, stop_it);
            if (bytes.length == 0) break;
            size_t n;
            yield out.write_all_async (bytes.get_data (), Priority.DEFAULT_IDLE, stop_it, out n);
            got += bytes.length;
            moved ();
        }
        yield out.close_async (Priority.DEFAULT, null);
        yield body.close_async (Priority.DEFAULT, null);
        if (!what.whole ()) throw new IOError.PARTIAL_INPUT ("The connection was cut.");
    }
}

}

// SPDX-License-Identifier: GPL-3.0-or-later
// Requests, for an extension that asked to watch or stop them (webRequest). WebKit lets a request be held only in the
// process that shows the page, so a small part of the browser runs there (request-watch.c) and asks here. This puts the
// question to the extensions that may see that page, and answers for them, by their rules first (ext-turns.vala). The page
// waits meanwhile, so one that's slow is passed over. While no extension watches, or is starting and may be about to, only a
// page in a new tab or process asks, until it has come and is told not to (`tell`).
//
// What comes in is from a page's process, which a site might have broken into. It's checked, and all it can get is an answer:
// whether a request goes ahead, and the headers an extension gives it. Such a process could name another tab's page, though:
// WebKit doesn't tell the browser which process a page is in.
namespace Online.Ext {

/// A few of a page's requests to one place, to look up what it's for. They're kept while the page is open, and only in memory.
public class Asked : Object {
    public const int MOST = 6;
    public GenericArray<string> kinds = new GenericArray<string> ();        // of all of them
    public GenericArray<string> urls = new GenericArray<string> ();
    public GenericArray<string> types = new GenericArray<string> ();        // one for each of urls

    public bool has_kind (string type) { return kinds.find_with_equal_func (type, str_equal); }
    public void add (string url, string type) {
        if (!has_kind (type)) kinds.add (type);
        if (urls.length >= MOST || url.length > 2000 || urls.find_with_equal_func (url, str_equal)) return;
        urls.add (url);
        types.add (type);
    }
}

private class Requests : Object {
    private const string FOLDER = "/usr/lib/crimson-online";
    private const int MOST = 4 << 20;
    private const uint PATIENCE = 5000;     // milliseconds, for all of them together; request-watch.c gives up a little later
    private unowned App app;
    private unowned Runner runner;
    private string password = Uuid.string_random () + Uuid.string_random ();
    private string? address;
    private SocketService? service;
    private bool watching;
    private int64 last = 0;

    public Requests (App app, Runner runner) {
        this.app = app;
        this.runner = runner;
        // REDSTAR_ONLINE_MODULES: where a build that isn't installed has it
        var folder = Environment.get_variable ("REDSTAR_ONLINE_MODULES") ?? FOLDER;
        if (!FileUtils.test (Path.build_filename (folder, "libcrimson-online-requests.so"), FileTest.EXISTS)) return;
        var place = Path.build_filename (Environment.get_user_runtime_dir (), "crimson-online-%d".printf (Posix.getpid ()));
        if (DirUtils.create_with_parents (place, 0700) != 0) return;
        address = Path.build_filename (place, "requests");
        FileUtils.unlink (address);
        try {
            service = new SocketService ();
            SocketAddress? got;
            service.add_address (new UnixSocketAddress (address), SocketType.STREAM, SocketProtocol.DEFAULT, null, out got);
        } catch (Error e) { printerr ("online: extensions can't watch requests: %s\n", e.message); address = null; return; }
        service.incoming.connect ((line) => { serve.begin (line); return true; });
        service.start ();
        unowned var context = WebKit.WebContext.get_default ();
        context.add_path_to_sandbox (place, true);
        if (folder != FOLDER) context.add_path_to_sandbox (folder, true);
        context.initialize_web_process_extensions.connect ((c) => {
            c.set_web_process_extensions_directory (folder);
            c.set_web_process_extensions_initialization_user_data (new Variant ("(ss)", address, password));
        });
        app.shutdown.connect (() => { service.stop (); FileUtils.unlink (address); DirUtils.remove (place); });
    }

    public bool possible { get { return address != null; } }

    /// Whether any extension that's on is watching may have changed.
    public void look () {
        bool any = false;
        for (int i = 0; i < runner.all.length; i++) if (runner.all[i].running && (runner.all[i].watches || runner.all[i].turns.needed || runner.all[i].starting)) any = true;
        if (any == watching) return;
        watching = any;
        app.each_tab ((t) => tell (t));
    }

    /// Also when a tab gets another process.
    public void tell (Tab t) {
        if (address != null) t.view.send_message_to_page.begin (new WebKit.UserMessage ("crimson-watch", new Variant.boolean (watching)), null, (o, r) => {
            try { ((WebKit.WebView) o).send_message_to_page.end (r); } catch (Error e) { }     // its page is on its way out
        });
    }

    private async void serve (SocketConnection line) {
        var size = new uint8[4];
        size_t got;
        try {
            while (true) {
                yield line.input_stream.read_all_async (size, Priority.HIGH, null, out got);
                if (got != 4) break;
                uint32 length = 0;
                Memory.copy (&length, size, 4);
                if (length > MOST) break;
                var bytes = new uint8[length];
                yield line.input_stream.read_all_async (bytes, Priority.HIGH, null, out got);
                if (got != length) break;
                var q = new Variant.from_bytes (new VariantType ("(stssba(ss))"), new Bytes.take ((owned) bytes), false).get_normal_form ();
                if (q.get_child_value (0).get_string () != password) break;
                var a = yield decide (q);
                length = (uint32) a.get_size ();
                Memory.copy (size, &length, 4);
                yield line.output_stream.write_all_async (size, Priority.HIGH, null, out got);
                var back = a.get_data_as_bytes ();
                yield line.output_stream.write_all_async (back.get_data (), Priority.HIGH, null, out got);
            }
            line.close ();
        } catch (Error e) { }           // the page's process went away
    }

    private static Variant answer (bool stop, string to, HashTable<string, string>? set, string[] remove) {
        var headers = new VariantBuilder (new VariantType ("a(ss)"));
        if (set != null) set.foreach ((k, v) => headers.add ("(ss)", k, v));
        return new Variant ("(bs@a(ss)@as)", stop, to, headers.end (), new Variant.strv (remove)).get_normal_form ();
    }

    private async Variant decide (Variant q) {
        Tab? t = null;
        uint64 page = q.get_child_value (1).get_uint64 ();
        app.each_tab ((one) => { if (one.view.get_page_id () == page) t = one; });
        var url = q.get_child_value (3).get_string ();
        string kind = "", takes = "";
        var sent = q.get_child_value (5);
        for (size_t i = 0; i < sent.n_children (); i++)
            if (sent.get_child_value (i).get_child_value (0).get_string ().down () == "sec-fetch-dest") kind = sent.get_child_value (i).get_child_value (1).get_string ();
            else if (sent.get_child_value (i).get_child_value (0).get_string ().down () == "accept") takes = sent.get_child_value (i).get_child_value (1).get_string ();
        // a page of another site is begun in a process of its own, and its tab has it once it has come
        if (t == null) t = opening (page, url, kind, takes);
        if (t == null) return answer (false, "", null, {});
        // WebKit only says what it's for to sites with a secure connection
        var type = kind != "" ? type_of (kind) : guess_type (url, takes, url == t.view.uri || t.seat.coming == page && url == t.seat.coming_to);
        // the page it's for is what the person allowed the extension on: for a page being opened, that page
        if (type == "main_frame" && t.seat.coming == page) t.seat.coming_to = url;
        var at = type == "main_frame" ? url : t.seat.coming == page ? t.seat.coming_to : t.shown_uri;
        var headers = new Json.Array ();
        for (size_t i = 0; i < sent.n_children (); i++) {
            var h = new Json.Object ();
            h.set_string_member ("name", sent.get_child_value (i).get_child_value (0).get_string ());
            h.set_string_member ("value", sent.get_child_value (i).get_child_value (1).get_string ());
            headers.add_object_element (h);
        }
        var o = new Json.Object ();
        var id = (++last).to_string ();
        o.set_string_member ("requestId", id);
        o.set_string_member ("url", url);
        o.set_string_member ("method", q.get_child_value (2).get_string ());
        o.set_string_member ("type", type);
        o.set_int_member ("tabId", t.seat.number);
        o.set_int_member ("frameId", type == "sub_frame" ? t.seat.frame_number (url) : 0);
        o.set_int_member ("parentFrameId", type == "sub_frame" ? 0 : -1);
        o.set_boolean_member ("incognito", t.in_private);
        if (type != "main_frame") {
            foreach (unowned string name in new string[] { "documentUrl", "originUrl" }) o.set_string_member (name, at);
            o.set_string_member ("initiator", origin (at));
            o.set_boolean_member ("thirdParty", !same_site (Choice.site_of (at), Choice.site_of (url)));
        }
        o.set_array_member ("requestHeaders", headers);
        note (t.seat, url, type);
        if (t.seat.requests.length > 2000) t.seat.requests.remove_all ();       // (stopped ones never end)
        t.seat.requests[url] = id + " " + type + " " + q.get_child_value (2).get_string ();

        var patience = new Cancellable ();
        uint late = Timeout.add (PATIENCE, () => { patience.cancel (); return Source.CONTINUE; });
        var to = "";
        string[] gone = {};
        var set = new HashTable<string, string> (str_hash, str_equal);
        bool stop = false;
        for (int i = 0; i < runner.all.length && !stop && !patience.is_cancelled (); i++) {
            var x = runner.all[i];
            // the browser has only just begun: it would miss the first pages
            while (x.starting && !patience.is_cancelled ()) { Timeout.add (20, decide.callback); yield; }
            if (x.turns.needed && runner.shown_in (x, t.in_private) && runner.may_see_at (x, t, at)) {
                var q2 = new Asking (url, at, type, q.get_child_value (2).get_string ());
                q2.tab = t.seat.number;
                q2.reaches = x.manifest.reaches (url);
                var made = x.turns.look (q2, x.base_uri);
                if (made.stop) { stop = true; break; }
                if (to == "") to = made.to;
                made.set.foreach ((k, v) => { set[k] = v; });
                for (int k = 0; k < made.gone.length; k++) gone += made.gone[k];
            }
            if (!x.watches || x.background == null || !runner.shown_in (x, t.in_private) || !may (x, t, at, url)) continue;
            var v = new VariantDict ();
            v.insert ("details", "s", object_text (o));
            try {
                var said = yield x.background.call_async_javascript_function ("return typeof __crimson === 'object' ? __crimson.request(details) : ''", -1, v.end (), null, null, patience);
                if (!said.is_string () || said.to_string () == "") continue;
                var p = new Json.Parser ();
                p.load_from_data (said.to_string ());
                var a = Manifest.as_object (p.get_root ());
                if (a == null || !x.manifest.has ("webRequestBlocking")) continue;
                if (Manifest.flag (a, "cancel")) stop = true;
                var elsewhere = Manifest.member_text (a, "redirectUrl");
                if (elsewhere != null && to == "" && allowed_target (x, elsewhere)) to = elsewhere;
                if (a.has_member ("requestHeaders") && a.get_member ("requestHeaders").get_node_type () == Json.NodeType.ARRAY) {
                    var keep = new HashTable<string, string> (str_hash, str_equal);
                    foreach (var h in Manifest.objects (a, "requestHeaders")) {
                        var name = Manifest.member_text (h, "name"), value = Manifest.member_text (h, "value") ?? "";
                        if (name == null || !Turns.is_header (name) || "\n" in value || "\r" in value) continue;
                        keep[name.down ()] = value;
                        set[name] = value;
                    }
                    for (uint k = 0; k < headers.get_length (); k++) {
                        var name = headers.get_object_element (k).get_string_member ("name");
                        if (!keep.contains (name.down ())) gone += name;
                    }
                }
            } catch (Error e) { }           // slow, closed or faulty: the request goes ahead
        }
        Source.remove (late);
        return answer (stop, to, set, gone);
    }

    /// The tab that's opening `url` in a page it doesn't have yet. From then on it's known by the page's number.
    private Tab? opening (uint64 page, string url, string kind, string takes) {
        Tab? t = null;
        app.each_tab ((one) => { if (one.seat.coming == page) t = one; });
        if (t != null || kind != "document" && (kind != "" || !takes.has_prefix ("text/html"))) return t;
        app.each_tab ((one) => { if (t == null && one.seat.going == url.split ("#")[0]) t = one; });
        if (t != null) { t.seat.going = ""; t.seat.coming = page; t.seat.coming_to = url; }
        return t;
    }

    private static void note (Seat seat, string url, string type) {
        if (type == "main_frame") { seat.asked.remove_all (); return; }
        string host = "";
        try { host = (Uri.parse (url, UriFlags.ENCODED | UriFlags.PARSE_RELAXED).get_host () ?? "").down (); } catch (Error e) { }
        if (host == "") return;
        var a = seat.asked[host];
        if (a == null) {
            if (seat.asked.length >= 500) return;       // (a page can make up as many as it likes)
            seat.asked[host] = a = new Asked ();
        }
        a.add (url, type);
    }

    /// The person let it on the page, and its manifest asks for where the request goes.
    private bool may (Extension x, Tab t, string page, string url) {
        return x.manifest.has ("webRequest") && runner.may_see_at (x, t, page) && x.manifest.reaches (url);
    }

    /// Where an extension may send a request instead: the web, something written out in full, or a file of its own.
    private static bool allowed_target (Extension x, string url) {
        return url.has_prefix ("https://") || url.has_prefix ("http://") || url.has_prefix ("data:") || url.has_prefix (x.base_uri);
    }

    private static string type_of (string kind) {
        string[,] types = { { "document", "main_frame" }, { "iframe", "sub_frame" }, { "frame", "sub_frame" }, { "style", "stylesheet" }, { "script", "script" }, { "worker", "script" },
            { "serviceworker", "script" }, { "sharedworker", "script" }, { "image", "image" }, { "font", "font" }, { "audio", "media" }, { "video", "media" }, { "track", "media" }, { "object", "object" },
            { "embed", "object" }, { "empty", "xmlhttprequest" }, { "report", "csp_report" } };
        for (int i = 0; i < types.length[0]; i++) if (types[i, 0] == kind) return types[i, 1];
        return "other";
    }

    private static string origin (string url) {
        int cut = url.index_of_char ('/', url.index_of ("://") + 3);
        return cut > 0 ? url.substring (0, cut) : url;
    }

    private static bool same_site (string a, string b) {
        try { return a == b || Soup.tld_get_base_domain (a) == Soup.tld_get_base_domain (b); } catch (Error e) { return false; }
    }

    // ── what came of it ──

    /// A tab began loading something: its watchers hear how it ends. They can't change what came back.
    public void follow (Tab t, WebKit.WebResource resource, WebKit.URIRequest request) {
        if (!watching) return;
        var url = request.uri;
        resource.finished.connect ((r) => ended (t, r, url, null));
        resource.failed.connect ((r, e) => ended (t, r, url, e.message));
    }

    private void ended (Tab t, WebKit.WebResource r, string url, string? fault) {
        if (t.gone) return;
        var known = t.seat.requests[url];
        if (known == null) return;
        t.seat.requests.remove (url);
        var part = known.split (" ");
        var o = new Json.Object ();
        o.set_string_member ("requestId", part[0]);
        o.set_string_member ("url", url);
        o.set_string_member ("type", part[1]);
        o.set_string_member ("method", part[2]);
        o.set_int_member ("tabId", t.seat.number);
        o.set_int_member ("frameId", part[1] == "sub_frame" ? 1 : 0);
        o.set_int_member ("parentFrameId", part[1] == "sub_frame" ? 0 : -1);
        if (fault != null) o.set_string_member ("error", fault);
        else if (r.response != null) {
            o.set_int_member ("statusCode", r.response.status_code);
            o.set_string_member ("statusLine", "HTTP/1.1 %u".printf (r.response.status_code));
            var list = new Json.Array ();
            if (r.response.http_headers != null) r.response.http_headers.foreach ((name, value) => {
                var h = new Json.Object ();
                h.set_string_member ("name", name);
                h.set_string_member ("value", value);
                list.add_object_element (h);
            });
            o.set_array_member ("responseHeaders", list);
        }
        var at = part[1] == "main_frame" ? url : t.shown_uri;
        for (int i = 0; i < runner.all.length; i++) {
            var x = runner.all[i];
            if (x.watches && runner.shown_in (x, t.in_private) && may (x, t, at, url)) runner.tell (x, "request.end", "[" + object_text (o) + "]");
        }
    }
}

}

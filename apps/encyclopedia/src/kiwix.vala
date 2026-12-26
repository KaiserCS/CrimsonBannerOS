// SPDX-License-Identifier: GPL-3.0-or-later
// The Kiwix project's library: its list of encyclopedias (an OPDS catalogue) and the files themselves, which its server
// hands on to a mirror near the reader. Asked only when a person opens the list or downloads something. A file counts
// as whole only when it matches the checksum Kiwix's own server gives for it, whichever mirror sent it.
namespace Encyclopedia {

public errordomain NetError { FAILED, NO_ROOM, WRONG }

/// One file in the library: an encyclopedia in one language and one flavour.
public class Edition : Object {
    public string title = "";
    public string summary = "";
    public string language = "";
    public string name = "";
    public string flavour = "";
    public string date = "";
    public string url = "";
    public int64 size;

    public string file_name { owned get { return Path.get_basename (url); } }
}

/// The flavours of one encyclopedia, the smallest first.
public class Offer : Object {
    public GenericArray<Edition> editions = new GenericArray<Edition> ();
    public string title { get { return editions[0].title; } }
    public string summary { get { return editions[0].summary; } }
    public string name { get { return editions[0].name; } }
}

public class Language : Object {
    public string code { get; set; }
    public string name { get; set; }
    public Language (string code, string name) { this.code = code; this.name = name; }
}

public delegate void Progress (int64 got, int64 total, bool checking);

public class Kiwix : Object {
    public const string AGENT = "CrimsonEncyclopedia/1.0 (Crimson Banner OS)";
    public const string LIST = "https://library.kiwix.org/catalog/v2/";
    private const int64 SPARE = 256 * 1024 * 1024;      // left free on the drive

    private Soup.Session session = new Soup.Session ();
    private string list;
    private bool anywhere;          // tests: a stand-in on this computer

    public Kiwix (string? stand_in = null) {
        list = stand_in ?? LIST;
        anywhere = stand_in != null;
        session.user_agent = AGENT;
        session.idle_timeout = 30;
        session.timeout = 60;       // of silence, not of the whole download
        if (anywhere) session.proxy_resolver = null;
    }

    private async string get_text (string url, Cancellable? cancel) throws Error {
        var msg = new Soup.Message ("GET", url);
        if (msg == null) throw new NetError.FAILED ("That address isn't one: %s", url);
        var b = yield session.send_and_read_async (msg, Priority.DEFAULT, cancel);
        check (msg);
        unowned uint8[] d = b.get_data ();
        var s = new StringBuilder.sized (d.length + 1);
        s.append_len ((string) d, d.length);
        return s.str.make_valid ();
    }

    /// What there is of one kind ("wikipedia", "wiktionary"…) in a language.
    public async GenericArray<Offer> offers (string kind, string language, Cancellable? cancel = null) throws Error {
        var url = "%sentries?category=%s&lang=%s&count=500".printf (list, Uri.escape_string (kind), Uri.escape_string (language));
        return arrange (read_list (yield get_text (url, cancel), anywhere));
    }

    public async GenericArray<Language> languages (Cancellable? cancel = null) throws Error {
        return read_languages (yield get_text (list + "languages", cancel));
    }

    // ── reading the lists ──

    private class Reader {
        public delegate void Element (Reader r, string name, string[] keys, string[] values);
        public delegate void Close (Reader r, string name, string text);
        private unowned Element? opened;
        private unowned Close closed;
        private StringBuilder text = new StringBuilder ();
        private Queue<string> inside = new Queue<string> ();
        public uint depth { get { return inside.length; } }
        public string parent { owned get { return inside.length > 1 ? inside.peek_nth (inside.length - 2) : ""; } }
        public Reader (Element? opened, Close closed) { this.opened = opened; this.closed = closed; }
        public void read (string xml) throws MarkupError {
            MarkupParser p = { start, end, words, null, null };
            var c = new MarkupParseContext (p, MarkupParseFlags.TREAT_CDATA_AS_TEXT, this, null);
            c.parse (xml, -1);
            c.end_parse ();
        }
        private void start (MarkupParseContext c, string name, string[] keys, string[] values) throws MarkupError {
            inside.push_tail (name);
            text.truncate ();
            if (opened != null) opened (this, name, keys, values);
        }
        private void end (MarkupParseContext c, string name) throws MarkupError {
            closed (this, name, text.str.strip ());
            inside.pop_tail ();
            text.truncate ();
        }
        private void words (MarkupParseContext c, string s, size_t n) throws MarkupError { text.append_len (s, (ssize_t) n); }
    }

    public static GenericArray<Edition> read_list (string xml, bool anywhere = false) throws Error {
        var result = new GenericArray<Edition> ();
        Edition? now = null;
        var r = new Reader ((r, name, keys, values) => {
            if (name == "entry") now = new Edition ();
            if (name != "link" || now == null) return;
            string rel = "", href = "", length = "";
            for (int i = 0; i < keys.length; i++) {
                if (keys[i] == "rel") rel = values[i];
                else if (keys[i] == "href") href = values[i];
                else if (keys[i] == "length") length = values[i];
            }
            if (rel != "http://opds-spec.org/acquisition/open-access") return;
            now.url = href;
            now.size = int64.parse (length);
        }, (r, name, text) => {
            if (now == null) return;
            if (r.parent == "entry") switch (name) {     // <author> and <publisher> have names of their own
            case "title": now.title = text; break;
            case "summary": now.summary = text; break;
            case "language": now.language = text; break;
            case "name": now.name = text; break;
            case "flavour": now.flavour = text; break;
            case "dc:issued": now.date = text.length >= 10 ? text.substring (0, 10) : ""; break;
            default: break;
            }
            if (name == "entry") {
                if (now.title != "" && now.name != "" && now.size > 0 && (anywhere || safe (now.url))) result.add (now);
                now = null;
            }
        });
        r.read (xml);
        return result;
    }

    /// Files come from Kiwix's own server (and the mirrors it names), over an encrypted connection.
    public static bool safe (string url) {
        try {
            var u = Uri.parse (url, UriFlags.NONE);
            var host = (u.get_host () ?? "").down ();
            return u.get_scheme () == "https" && (host == "kiwix.org" || host.has_suffix (".kiwix.org")) && u.get_path ().has_suffix (".zim")
                && u.get_query () == null;
        } catch (UriError e) { return false; }
    }

    /// Puts the flavours of an encyclopedia together: whole Wikipedias first, then the choices from them by name.
    public static GenericArray<Offer> arrange (GenericArray<Edition> list) {
        var by_name = new HashTable<string, Offer> (str_hash, str_equal);
        var result = new GenericArray<Offer> ();
        for (int i = 0; i < list.length; i++) {
            var o = by_name[list[i].name];
            if (o == null) { o = new Offer (); by_name[list[i].name] = o; result.add (o); }
            // the newest of each flavour
            bool had = false;
            for (int k = 0; k < o.editions.length; k++) if (o.editions[k].flavour == list[i].flavour) {
                had = true;
                if (strcmp (list[i].date, o.editions[k].date) > 0) o.editions[k] = list[i];
            }
            if (!had) o.editions.add (list[i]);
        }
        for (int i = 0; i < result.length; i++) result[i].editions.sort ((a, b) => a.size < b.size ? -1 : a.size > b.size ? 1 : 0);
        result.sort ((a, b) => {
            int ra = rank (a.name), rb = rank (b.name);
            if (ra != rb) return ra - rb;
            int d = a.title.casefold ().collate (b.title.casefold ());
            return d != 0 ? d : strcmp (a.name, b.name);
        });
        return result;
    }

    private static int rank (string name) {
        if (name.has_suffix ("-simple_all") || name.has_suffix ("_simple_all")) return 1;
        if (name.has_suffix ("_all")) return 0;
        if (name.has_suffix ("_top")) return 2;
        if (name.contains ("_top")) return 3;
        return 4;
    }

    public static GenericArray<Language> read_languages (string xml) throws Error {
        var result = new GenericArray<Language> ();
        string title = "", code = "";
        var r = new Reader (null, (r, name, text) => {
            if (name == "title") title = text;
            else if (name == "dc:language") code = text;
            else if (name == "entry" && title != "" && code != "") { result.add (new Language (code, title)); title = code = ""; }
        });
        r.read (xml);
        result.sort ((a, b) => a.name.casefold ().collate (b.name.casefold ()));
        return result;
    }

    // ── downloading ──

    public static string size_text (int64 b) {
        if (b >= 1000000000) return b >= 100000000000 ? "%.0f GB".printf (b / 1e9) : "%.1f GB".printf (b / 1e9);
        if (b >= 1000000) return "%.0f MB".printf (b / 1e6);
        return "%.0f KB".printf (Math.ceil (b / 1e3));
    }

    /// How much of a stopped download is there (0: none).
    public static int64 begun (Edition e, string folder) { return length_of (Path.build_filename (folder, e.file_name + ".part")); }

    private static int64 length_of (string file) {
        try { return File.new_for_path (file).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE).get_size (); }
        catch (Error e) { return 0; }
    }

    /// Downloads into a .part file, carrying on from what's there, checks it and gives it its name.
    public async string download (Edition e, string folder, Progress progress, Cancellable cancel) throws Error {
        if (DirUtils.create_with_parents (folder, 0755) != 0) throw new NetError.FAILED ("%s couldn't be made: %s.", folder, strerror (errno));
        var final = Path.build_filename (folder, e.file_name);
        var part = final + ".part";
        int64 have = length_of (part);
        var info = yield File.new_for_path (folder).query_filesystem_info_async (FileAttribute.FILESYSTEM_FREE, Priority.DEFAULT, cancel);
        int64 free = (int64) info.get_attribute_uint64 (FileAttribute.FILESYSTEM_FREE);
        if (free < e.size - have + SPARE)
            throw new NetError.NO_ROOM ("It takes %s and there's %s free in %s. Choose a smaller one, or another folder.", size_text (e.size - have), size_text (free), folder);
        if (have != e.size) yield fetch (e, part, have, progress, cancel);
        progress (0, e.size, true);
        // from Kiwix's own server, not the mirror's
        var line = (yield get_text (e.url + ".sha256", cancel)).strip ().split (" ")[0].down ();
        if (line.length != 64) throw new NetError.FAILED ("Kiwix's server didn't say how to check the file. Try again later: nothing has to be downloaded again.");
        var sum = yield checksum (part, e.size, progress, cancel);
        if (sum != line) {
            FileUtils.remove (part);
            throw new NetError.WRONG ("What arrived isn't the file Kiwix published, so it was deleted. Download it again.");
        }
        if (FileUtils.rename (part, final) != 0) throw new NetError.FAILED ("%s couldn't be given its name: %s.", part, strerror (errno));
        return final;
    }

    private async void fetch (Edition e, string part, int64 have, Progress progress, Cancellable cancel) throws Error {
        if (have > e.size) { FileUtils.remove (part); have = 0; }
        var msg = new Soup.Message ("GET", e.url);
        if (have > 0) msg.request_headers.replace ("Range", "bytes=%lld-".printf (have));
        var input = yield session.send_async (msg, Priority.DEFAULT, cancel);
        check (msg);
        if (msg.status_code != 206) have = 0;
        var f = File.new_for_path (part);
        FileOutputStream output = have > 0 ? f.append_to (FileCreateFlags.NONE, cancel) : f.replace (null, false, FileCreateFlags.NONE, cancel);
        var buf = new uint8[1 << 17];
        int64 got = have, told = 0;
        try {
            while (true) {
                var n = yield input.read_async (buf, Priority.DEFAULT, cancel);
                if (n <= 0) break;
                size_t written;
                yield output.write_all_async (buf[0 : (int) n], Priority.DEFAULT, cancel, out written);
                got += n;
                if (got > e.size) break;        // more than was announced: the check below refuses it
                var now = get_monotonic_time ();
                if (now - told > 200000) { progress (got, e.size, false); told = now; }
            }
        } finally {
            try { output.close (); } catch (Error x) { }
        }
        if (got < e.size) throw new NetError.FAILED ("The download stopped before the end. Download it again to carry on from there.");
    }

    private async string checksum (string file, int64 size, Progress progress, Cancellable cancel) throws Error {
        var sum = new Checksum (ChecksumType.SHA256);
        var input = yield File.new_for_path (file).read_async (Priority.DEFAULT, cancel);
        var buf = new uint8[1 << 20];
        int64 done = 0, told = 0;
        while (true) {
            var n = yield input.read_async (buf, Priority.LOW, cancel);
            if (n <= 0) break;
            sum.update (buf, (size_t) n);
            done += n;
            var now = get_monotonic_time ();
            if (now - told > 200000) { progress (done, size, true); told = now; }
        }
        return sum.get_string ().dup ();
    }

    /// A server's refusal in plain words.
    private static void check (Soup.Message msg) throws NetError {
        uint code = msg.status_code;
        if (code >= 200 && code < 300) return;
        switch (code) {
        case 404: case 410: throw new NetError.FAILED ("It isn't on Kiwix's server any more. The list may have changed: open it again.");
        case 429: throw new NetError.FAILED ("Kiwix's server asks to wait. Try again in a while.");
        case 500: case 502: case 503: case 504: throw new NetError.FAILED ("Kiwix's server is busy (%u). Try again in a while.", code);
        default: throw new NetError.FAILED ("Kiwix's server answered %u.", code);
        }
    }
}

}

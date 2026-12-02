// SPDX-License-Identifier: GPL-3.0-or-later
// The Mapsforge project's ready-made maps of the world (version 5, made from OpenStreetMap every few weeks), from the
// university mirror it points programs to (Hochschule Esslingen), and its own server when the mirror can't be
// reached. One download at a time, resumed where it stopped. Online only when a person asks; through libsoup.
namespace Atlas {

public errordomain NetError { FAILED, NOT_A_MAP }

/// A country, region or folder of regions on the Mapsforge download server.
public class Region : Object {
    public string name;
    public string path;
    public bool is_folder;
    /// -1: not known.
    public int64 size;
    public string? date;

    public Region (string name, string path, bool is_folder, int64 size = -1, string? date = null) {
        this.name = name; this.path = path; this.is_folder = is_folder; this.size = size; this.date = date;
    }

    public string size_text { owned get { return size >= 0 ? Mirror.size_text (size) : ""; } }

    /// The name the map gets on this computer.
    public string file_name { owned get { return Mirror.pretty (Mirror.stem (Path.get_basename (path))) + ".map"; } }
}

public delegate void DownloadProgress (int64 got, int64 total);

public class Mirror : Object {
    public const string AGENT = "CrimsonAtlas/1.0 (Crimson Banner OS; +https://github.com/KaiserCS/CrimsonBannerOS)";
    public const string[] BASES = {
        "https://ftp-stud.hs-esslingen.de/pub/Mirrors/download.mapsforge.org/maps/v5/",
        "https://download.mapsforge.org/maps/v5/"
    };

    private Soup.Session session;
    /// The servers to ask, in turn (tests: a stand-in on this computer).
    public string[] bases;

    public Mirror (string[]? bases = null) {
        this.bases = bases != null ? bases : BASES;
        session = new Soup.Session ();
        session.user_agent = AGENT;
        if (bases != null) session.proxy_resolver = null;
    }

    /// What's in a folder of the server ("" for the continents, "europe/" for Europe's countries).
    public async GenericArray<Region> list (string folder, Cancellable? cancel = null) throws Error {
        Error? last = null;
        foreach (var b in bases) {
            var c = new Cancellable ();
            ulong link = cancel != null ? cancel.connect (() => c.cancel ()) : 0;
            uint timer = 0;
            timer = Timeout.add_seconds (30, () => { timer = 0; c.cancel (); return GLib.Source.REMOVE; });
            try {
                var msg = new Soup.Message ("GET", b + folder);
                var bytes = yield session.send_and_read_async (msg, Priority.DEFAULT, c);
                check (msg);
                var parsed = parse_listing (text_of (bytes), folder);
                if (parsed.length > 0) return parsed;
            } catch (Error e) {
                if (cancel != null && cancel.is_cancelled ()) throw e;
                last = (e is IOError.CANCELLED) ? new NetError.FAILED ("The Mapsforge server took too long to answer. Try again in a while.") : e;
            } finally {
                if (timer != 0) GLib.Source.remove (timer);
                if (cancel != null) cancel.disconnect (link);
            }
        }
        throw last ?? new NetError.FAILED ("The Mapsforge server couldn't be reached. Check the connection and try again.");
    }

    private static string text_of (Bytes b) {
        unowned uint8[] d = b.get_data ();
        var z = new uint8[d.length + 1];
        Memory.copy (z, d, d.length);
        z[d.length] = 0;
        string t = (string) z;
        return t.validate () ? t : t.make_valid ();
    }

    /// Reads an Apache or nginx folder listing: its .map files and folders, with sizes and dates.
    public static GenericArray<Region> parse_listing (string html, string folder) {
        var list = new GenericArray<Region> ();
        try {
            var row = new Regex ("<a\\s+href=\"(?<href>[^\"?/][^\"]*)\"[^>]*>[^<]*</a>(?<rest>.*?)(?=<a\\s|$)", RegexCompileFlags.CASELESS | RegexCompileFlags.DOTALL);
            var when = new Regex ("(\\d{4}-\\d{2}-\\d{2}|\\d{2}-[A-Za-z]{3}-\\d{4})(?:\\s+\\d{2}:\\d{2}(?::\\d{2})?)?");
            var bytes = new Regex ("(?<![\\w.:-])(\\d+(?:\\.\\d+)?)([KMGT])?(?![\\w.:-])", RegexCompileFlags.CASELESS);
            var tags = new Regex ("<[^>]+>");
            MatchInfo m;
            row.match (html, 0, out m);
            for (; m.matches (); m.next ()) {
                var href = html_decode (m.fetch_named ("href"));
                if (href.down ().has_prefix ("http") || href.has_prefix ("..") || href.contains ("://")) continue;
                href = Uri.unescape_string (href) ?? href;
                bool is_folder = href.has_suffix ("/");
                if (!is_folder && !href.down ().has_suffix (".map")) continue;
                var rest = m.fetch_named ("rest");
                string? date = null;
                MatchInfo dm;
                if (when.match (rest, 0, out dm)) date = dm.fetch (1);
                int64 size = -1;
                if (!is_folder) {
                    var text = when.replace (tags.replace (rest, -1, 0, " "), -1, 0, " ");
                    MatchInfo bm;
                    bytes.match (text, 0, out bm);
                    for (; bm.matches (); bm.next ()) size = parse_size (bm.fetch (1), bm.fetch (2) ?? "");
                }
                var path = folder + href;
                bool dup = false;
                for (int i = 0; i < list.length; i++) if (list[i].path == path) dup = true;
                if (dup) continue;
                list.add (new Region (pretty (stem (href)), path, is_folder, size, date));
            }
        } catch (RegexError e) { }
        list.sort ((a, b) => a.name.casefold ().collate (b.name.casefold ()));
        return list;
    }

    /// "germany.map" or "france/" → "germany", "france".
    public static string stem (string href) {
        var s = href;
        while (s.has_suffix ("/")) s = s.substring (0, s.length - 1);
        if (s.down ().has_suffix (".map")) s = s.substring (0, s.length - 4);
        return s;
    }

    private static string html_decode (string s) {
        return s.replace ("&quot;", "\"").replace ("&#39;", "'").replace ("&lt;", "<").replace ("&gt;", ">").replace ("&amp;", "&");
    }

    public static int64 parse_size (string number, string unit) {
        var n = double.parse (number);
        double k = 1;
        switch (unit.up ()) {
        case "K": k = 1024; break;
        case "M": k = 1024.0 * 1024; break;
        case "G": k = 1024.0 * 1024 * 1024; break;
        case "T": k = 1024.0 * 1024 * 1024 * 1024; break;
        default: break;
        }
        return (int64) (n * k);
    }

    public static string size_text (int64 b) {
        if (b >= 1024L * 1024 * 1024) return "%s GB".printf (one_place (b / (1024.0 * 1024 * 1024)));
        if (b >= 1024 * 1024) return "%.0f MB".printf (b / (1024.0 * 1024));
        if (b >= 1024) return "%.0f KB".printf (b / 1024.0);
        return "%lld bytes".printf (b);
    }

    private static string one_place (double v) {
        var s = "%.1f".printf (v);
        return s;
    }

    /// "north-america" → "North America", "us" → "US", "bosnia-herzegovina" → "Bosnia Herzegovina".
    public static string pretty (string stem) {
        if (stem.length <= 3 && !stem.contains ("-")) return stem.up ();
        var words = new GenericArray<string> ();
        foreach (var w in stem.replace ("_", "-").split ("-")) {
            if (w.length == 0) continue;
            if (w == "and" || w == "of" || w == "the" || w == "de" || w == "del") words.add (w);
            else words.add (w.substring (0, 1).up () + w.substring (1));
        }
        var sb = new StringBuilder ();
        for (int i = 0; i < words.length; i++) { if (i > 0) sb.append_c (' '); sb.append (words[i]); }
        var s = sb.str;
        return s.length > 0 ? s.substring (0, 1).up () + s.substring (1) : stem;
    }

    /// Downloads a map into a folder: into a .part file first, carried on from where it stopped when it's there
    /// already (a Range request), and checked to be a Mapsforge map before it takes its name.
    public async string download (string path, string folder, DownloadProgress? progress = null, Cancellable? cancel = null) throws Error {
        DirUtils.create_with_parents (folder, 0755);
        var final = Path.build_filename (folder, pretty (stem (Path.get_basename (path))) + ".map");
        var part = final + ".part";
        Error? last = null;
        var escaped = new StringBuilder ();
        foreach (var seg in path.split ("/")) {
            if (escaped.len > 0) escaped.append_c ('/');
            escaped.append (Uri.escape_string (seg, null, false));
        }
        foreach (var b in bases) {
            try {
                yield fetch (b + escaped.str, part, progress, cancel);
            } catch (Error e) {
                if (e is IOError.CANCELLED || (cancel != null && cancel.is_cancelled ())) throw e;
                if (e is NetError || e is Soup.SessionError || e is IOError || e is ResolverError || e is TlsError) { last = e; continue; }
                throw e;
            }
            debug ("download: fetched %s", part);
            if (!MapFile.is_map_file (part)) {
                FileUtils.remove (part);
                throw new NetError.NOT_A_MAP ("The server sent something other than a map file. Try again later.");
            }
            FileUtils.rename (part, final);
            return final;
        }
        throw last ?? new NetError.FAILED ("The map couldn't be downloaded.");
    }

    private async void fetch (string url, string part, DownloadProgress? progress, Cancellable? cancel) throws Error {
        int64 have = 0;
        try { have = File.new_for_path (part).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE).get_size (); }
        catch (Error e) { have = 0; }
        var msg = new Soup.Message ("GET", url);
        if (have > 0) msg.request_headers.replace ("Range", "bytes=%lld-".printf (have));
        var input = yield session.send_async (msg, Priority.DEFAULT, cancel);
        debug ("fetch: %s answered %u", url, msg.status_code);
        if (msg.status_code == 416 && have > 0) { yield input.close_async (); return; }   // it was all there
        check (msg);
        bool resumed = msg.status_code == 206;
        if (!resumed) have = 0;
        int64 total = msg.response_headers.get_encoding () == Soup.Encoding.CONTENT_LENGTH ? msg.response_headers.get_content_length () + have : -1;
        var f = File.new_for_path (part);
        FileOutputStream output;
        if (resumed) output = f.append_to (FileCreateFlags.NONE, cancel);
        else output = f.replace (null, false, FileCreateFlags.NONE, cancel);
        debug ("fetch: writing to %s (resumed: %s)", part, resumed.to_string ());
        var buf = new uint8[1 << 16];
        int64 got = have;
        int64 last = 0;
        try {
            while (true) {
                var n = yield input.read_async (buf, Priority.DEFAULT, cancel);
                if (n <= 0) break;
                size_t written;
                yield output.write_all_async (buf[0:(int) n], Priority.DEFAULT, cancel, out written);
                got += n;
                var now = get_monotonic_time ();
                if (progress != null && now - last > 200000) { progress (got, total); last = now; }
            }
        } finally {
            try { output.close (); } catch (Error e) { }
        }
        if (progress != null) progress (got, total);
        if (total > 0 && got < total) throw new NetError.FAILED ("The download stopped before the end. Download it again to carry on.");
    }

    /// A server's refusal in plain words.
    public static void check (Soup.Message msg) throws NetError {
        uint code = msg.status_code;
        if (code >= 200 && code < 300) return;
        switch (code) {
        case 404: case 410: throw new NetError.FAILED ("The map isn't on the server any more (%u). Its list may have changed: refresh it.", code);
        case 429: throw new NetError.FAILED ("The Mapsforge server asks to wait before the next download (429). Try again in a while.");
        case 502: case 503: case 504: throw new NetError.FAILED ("The Mapsforge server is busy (%u). Try again in a while.", code);
        case 403: throw new NetError.FAILED ("The Mapsforge server refused the download (403).");
        default: throw new NetError.FAILED ("The Mapsforge server answered %u (%s).", code, msg.reason_phrase ?? "");
        }
    }
}

/// The maps on this computer: ~/.local/share/crimson-atlas/maps, with the example map.
public class MapStore : Object {
    public string folder { get; private set; }

    public MapStore (string? folder = null) {
        this.folder = folder ?? Path.build_filename (Environment.get_user_data_dir (), "crimson-atlas", "maps");
    }

    /// Every map, the example last; the example is written the first time.
    public GenericArray<string> maps () {
        DirUtils.create_with_parents (folder, 0755);
        var sample = Path.build_filename (folder, SampleMap.FILE_NAME);
        if (!FileUtils.test (sample, FileTest.EXISTS)) { try { SampleMap.write (folder); } catch (Error e) { } }
        var list = new GenericArray<string> ();
        try {
            var d = Dir.open (folder);
            string? n;
            while ((n = d.read_name ()) != null) if (n.has_suffix (".map")) list.add (Path.build_filename (folder, n));
        } catch (Error e) { }
        list.sort ((a, b) => {
            bool sa = Path.get_basename (a) == SampleMap.FILE_NAME, sb = Path.get_basename (b) == SampleMap.FILE_NAME;
            if (sa != sb) return sa ? 1 : -1;
            return Path.get_basename (a).casefold ().collate (Path.get_basename (b).casefold ());
        });
        return list;
    }

    public bool has (Region r) { return FileUtils.test (Path.build_filename (folder, r.file_name), FileTest.EXISTS); }

    /// How much of a stopped download is here (-1: none).
    public int64 partial (Region r) {
        var p = Path.build_filename (folder, r.file_name + ".part");
        try { return File.new_for_path (p).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE).get_size (); }
        catch (Error e) { return -1; }
    }

    public void remove_map (string map) {
        FileUtils.remove (map);
        FileUtils.remove (Places.index_file (map));
    }
}

}

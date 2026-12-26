// SPDX-License-Identifier: GPL-3.0-or-later
// Bookmarks and history from browsers already on this computer, into Crimson Online (the C# shell's
// Services/BrowserImport.cs): Firefox and LibreWolf (places.sqlite, or the bookmark backups) and the Chromium family
// (Bookmarks JSON, History), and the same on a Windows drive that is open. History needs the sqlite3 program; bookmarks work without it. Nothing already in
// Crimson Online is added twice.
namespace Session.BrowserImport {

    public class Source : Object {
        public string name;
        public string kind;           // firefox, chromium
        public string dir;
        public Source (string name, string kind, string dir) { this.name = name; this.kind = kind; this.dir = dir; }
    }

    /// A bookmark or a visited page.
    public class Page : Object {
        public string url;
        public string title;
        public int64 time;
        public int count = 1;
        public Page (string url, string title, int64 time, int count = 1) {
            this.url = url; this.title = title; this.time = time; this.count = count;
        }
    }

    private bool exists (string dir, string name) { return FileUtils.test (Path.build_filename (dir, name), FileTest.EXISTS); }

    private string[] subdirs (string dir) {
        string[] list = {};
        try {
            var d = Dir.open (dir);
            string? n;
            while ((n = d.read_name ()) != null) if (FileUtils.test (Path.build_filename (dir, n), FileTest.IS_DIR)) list += n;
        } catch (Error e) { }
        return list;
    }

    private int64 size_of (string f) {
        Posix.Stat st;
        return Posix.stat (f, out st) == 0 ? (int64) st.st_size : 0;
    }

    // Firefox's profiles in a folder of them, the one with the most history first
    private Source[] firefox_in (string name, string root) {
        Source[] list = {};
        var found = new GenericArray<string> ();
        foreach (var n in subdirs (root)) {
            var d = Path.build_filename (root, n);
            if (exists (d, "places.sqlite") || FileUtils.test (Path.build_filename (d, "bookmarkbackups"), FileTest.IS_DIR)) found.add (d);
        }
        found.sort ((a, b) => {
            var x = size_of (Path.build_filename (a, "places.sqlite")), y = size_of (Path.build_filename (b, "places.sqlite"));
            return x < y ? 1 : x > y ? -1 : 0;
        });
        foreach (var d in found.data) {
            var n = Path.get_basename (d);
            int dot = n.index_of (".");
            var profile = dot >= 0 && dot < n.length - 1 ? n.substring (dot + 1) : n;
            list += new Source (found.length > 1 ? "%s — %s".printf (name, profile) : name, "firefox", d);
        }
        return list;
    }

    private Source[] chromium_in (string name, string root) {
        Source[] list = {};
        if (!FileUtils.test (root, FileTest.IS_DIR)) return list;
        string[] profiles = {};
        if (exists (root, "Bookmarks") || exists (root, "History")) profiles += root;      // Opera keeps it at the top
        var names = subdirs (root);
        qsort_names (ref names);
        foreach (var n in names) {
            var d = Path.build_filename (root, n);
            if ((n == "Default" || n.has_prefix ("Profile ")) && (exists (d, "Bookmarks") || exists (d, "History"))) profiles += d;
        }
        foreach (var p in profiles)
            list += new Source (profiles.length > 1 ? "%s — %s".printf (name, Path.get_basename (p)) : name, "chromium", p);
        return list;
    }

    /// The browser profiles found under a home folder; with none given, the person's own and those on a Windows
    /// drive that is open.
    public Source[] detect (string? home = null) {
        var h = home ?? Environment.get_home_dir ();
        Source[] list = {};
        string[] firefox = { "Firefox", ".mozilla/firefox", "Firefox (Snap)", "snap/firefox/common/.mozilla/firefox",
                             "Firefox (Flatpak)", ".var/app/org.mozilla.firefox/.mozilla/firefox", "LibreWolf", ".librewolf" };
        for (int i = 0; i < firefox.length; i += 2) foreach (var s in firefox_in (firefox[i], Path.build_filename (h, firefox[i + 1]))) list += s;
        string[] chromium = { "Google Chrome", ".config/google-chrome", "Chromium", ".config/chromium",
                              "Chromium (Snap)", "snap/chromium/common/chromium", "Brave", ".config/BraveSoftware/Brave-Browser",
                              "Microsoft Edge", ".config/microsoft-edge", "Vivaldi", ".config/vivaldi", "Opera", ".config/opera",
                              "Google Chrome (Flatpak)", ".var/app/com.google.Chrome/config/google-chrome",
                              "Chromium (Flatpak)", ".var/app/org.chromium.Chromium/config/chromium",
                              "Brave (Flatpak)", ".var/app/com.brave.Browser/config/BraveSoftware/Brave-Browser" };
        for (int i = 0; i < chromium.length; i += 2) foreach (var s in chromium_in (chromium[i], Path.build_filename (h, chromium[i + 1]))) list += s;
        if (home == null) foreach (var root in WindowsDrive.roots ()) foreach (var s in detect_windows (root)) list += s;
        return list;
    }

    /// The browser profiles of the people on a Windows drive.
    public Source[] detect_windows (string root) {
        Source[] list = {};
        string[] firefox = { "Firefox", "Mozilla/Firefox/Profiles", "LibreWolf", "librewolf/Profiles" };
        string[] chromium = { "Google Chrome", "Google/Chrome", "Microsoft Edge", "Microsoft/Edge", "Brave", "BraveSoftware/Brave-Browser",
                              "Vivaldi", "Vivaldi", "Chromium", "Chromium" };
        foreach (var who in WindowsDrive.people (root)) {
            var data = Path.build_filename (who.home, "AppData");
            var whose = ", %s on Windows".printf (who.name);
            for (int i = 0; i < firefox.length; i += 2) foreach (var s in firefox_in (firefox[i] + whose, Path.build_filename (data, "Roaming", firefox[i + 1]))) list += s;
            for (int i = 0; i < chromium.length; i += 2)
                foreach (var s in chromium_in (chromium[i] + whose, Path.build_filename (data, "Local", chromium[i + 1], "User Data"))) list += s;
            foreach (var s in chromium_in ("Opera" + whose, Path.build_filename (data, "Roaming", "Opera Software", "Opera Stable"))) list += s;
        }
        return list;
    }

    private void qsort_names (ref string[] names) {
        var a = new GenericArray<string> ();
        foreach (var n in names) a.add (n);
        a.sort (strcmp);
        names = a.data;
    }

    // ── Chromium's Bookmarks ──

    private void chrome_walk (Json.Object node, GenericArray<Page> into) {
        if (node.get_string_member_with_default ("type", "") == "url") {
            var url = node.get_string_member_with_default ("url", "");
            if (url.has_prefix ("http")) {
                int64 added = 0;
                var micros = node.get_string_member_with_default ("date_added", "");
                int64 m;
                if (int64.try_parse (micros, out m)) added = m / 1000000 - 11644473600;     // since 1601
                into.add (new Page (url, node.get_string_member_with_default ("name", ""), added));
            }
        }
        if (node.has_member ("children") && node.get_member ("children").get_node_type () == Json.NodeType.ARRAY)
            foreach (var k in node.get_array_member ("children").get_elements ())
                if (k.get_node_type () == Json.NodeType.OBJECT) chrome_walk (k.get_object (), into);
    }

    public Page[] chrome_bookmarks (string file) {
        var found = new GenericArray<Page> ();
        try {
            var p = new Json.Parser ();
            p.load_from_file (file);
            var root = p.get_root ();
            if (root != null && root.get_node_type () == Json.NodeType.OBJECT && root.get_object ().has_member ("roots")) {
                var roots = root.get_object ().get_member ("roots");
                if (roots.get_node_type () == Json.NodeType.OBJECT)
                    foreach (var n in roots.get_object ().get_values ())
                        if (n.get_node_type () == Json.NodeType.OBJECT) chrome_walk (n.get_object (), found);
            }
        } catch (Error e) { }
        return found.data;
    }

    // ── Firefox's bookmark backups: "mozLz40\0", a little-endian size, an LZ4 block ──

    private Error broken () { return new IOError.INVALID_DATA ("a broken LZ4 block"); }

    public uint8[] moz_lz4 (uint8[] src) throws Error {
        if (src.length < 12 || Memory.cmp (src, "mozLz40\0".data, 8) != 0) throw new IOError.INVALID_DATA ("not a mozLz4 file");
        int size = (int) ((uint32) src[8] | ((uint32) src[9] << 8) | ((uint32) src[10] << 16) | ((uint32) src[11] << 24));
        if (size < 0 || size > 256 * 1024 * 1024) throw new IOError.INVALID_DATA ("too big");
        var dst = new uint8[size];
        int ip = 12, op = 0;
        while (ip < src.length) {
            int token = src[ip++];
            int lit = token >> 4;
            if (lit == 15) { int b = 0; do { if (ip >= src.length) throw broken (); b = src[ip++]; lit += b; } while (b == 255); }
            if (lit > src.length - ip || lit > size - op) throw broken ();
            Memory.copy (&dst[op], &src[ip], lit);
            ip += lit;
            op += lit;
            if (ip >= src.length || op >= size) break;           // the last sequence has only literals
            if (ip + 1 >= src.length) throw broken ();
            int offset = src[ip] | (src[ip + 1] << 8);
            ip += 2;
            int match = token & 15;
            if (match == 15) { int b = 0; do { if (ip >= src.length) throw broken (); b = src[ip++]; match += b; } while (b == 255); }
            match += 4;
            int from = op - offset;
            if (offset == 0 || from < 0 || match > size - op) throw broken ();
            for (int i = 0; i < match; i++) dst[op++] = dst[from + i];    // may overlap, so byte by byte
        }
        return dst;
    }

    private void firefox_walk (Json.Object node, GenericArray<Page> into) {
        var url = node.get_string_member_with_default ("uri", "");
        if (url.has_prefix ("http"))
            into.add (new Page (url, node.get_string_member_with_default ("title", ""), node.get_int_member_with_default ("dateAdded", 0) / 1000000));
        if (node.has_member ("children") && node.get_member ("children").get_node_type () == Json.NodeType.ARRAY)
            foreach (var k in node.get_array_member ("children").get_elements ())
                if (k.get_node_type () == Json.NodeType.OBJECT) firefox_walk (k.get_object (), into);
    }

    /// The newest bookmark backup's bookmarks.
    public Page[] firefox_backup_bookmarks (string profile) {
        var found = new GenericArray<Page> ();
        var dir = Path.build_filename (profile, "bookmarkbackups");
        string? latest = null;
        int64 newest = -1;
        try {
            var d = Dir.open (dir);
            string? n;
            while ((n = d.read_name ()) != null) {
                if (!n.has_suffix (".jsonlz4") && !n.has_suffix (".json")) continue;
                var f = Path.build_filename (dir, n);
                Posix.Stat st;
                if (Posix.stat (f, out st) == 0 && (int64) st.st_mtime > newest) { newest = (int64) st.st_mtime; latest = f; }
            }
        } catch (Error e) { return found.data; }
        if (latest == null) return found.data;
        try {
            uint8[] bytes;
            FileUtils.get_data (latest, out bytes);
            if (latest.has_suffix (".jsonlz4")) bytes = moz_lz4 (bytes);
            var p = new Json.Parser ();
            p.load_from_data ((string) bytes, bytes.length);
            var root = p.get_root ();
            if (root != null && root.get_node_type () == Json.NodeType.OBJECT) firefox_walk (root.get_object (), found);
        } catch (Error e) { }
        return found.data;
    }

    // ── sqlite3, on a copy (the browser may have the database locked) ──

    /// The rows of a query, each a list of cells.
    public async string[] sql_lines (string db, string query) {
        string[] none = {};
        if (Environment.find_program_in_path ("sqlite3") == null || !FileUtils.test (db, FileTest.EXISTS)) return none;
        string tmp;
        try { tmp = DirUtils.make_tmp ("redstar-import-XXXXXX"); } catch (Error e) { return none; }
        var copy = Path.build_filename (tmp, "db.sqlite");
        string? output = null;
        try {
            File.new_for_path (db).copy (File.new_for_path (copy), FileCopyFlags.NONE);
            foreach (var side in new string[] { "-wal", "-shm" })
                if (FileUtils.test (db + side, FileTest.EXISTS)) File.new_for_path (db + side).copy (File.new_for_path (copy + side), FileCopyFlags.NONE);
            var p = new Subprocess.newv ({ "sqlite3", "-readonly", "-separator", "\x1f", "-newline", "\x1e", copy, query },
                                         SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
            yield p.communicate_utf8_async (null, null, out output, null);
            if (!p.get_successful ()) output = null;
        } catch (Error e) { output = null; }
        foreach (var f in new string[] { copy, copy + "-wal", copy + "-shm" }) FileUtils.unlink (f);
        DirUtils.remove (tmp);
        if (output == null) return none;
        string[] rows = {};
        foreach (var l in output.split ("\x1e")) {
            var t = l.replace ("\n", "").replace ("\r", "");
            if (t != "") rows += t;
        }
        return rows;
    }

    private string[] cells (string row) { return row.split ("\x1f"); }

    private int64 number (string s) { int64 v; return int64.try_parse (s.strip (), out v) ? v : 0; }

    /// Adds what isn't there yet to browser-data.json: the bookmarks, then the history (newest first, 5,000 at most).
    public void merge (Page[] marks, Page[] visits, out int added_marks, out int added_visits, string? path = null) throws Error {
        added_marks = added_visits = 0;
        var file = path ?? BrowserData.file ();
        Json.Object o = new Json.Object ();
        try {
            var p = new Json.Parser ();
            p.load_from_file (file);
            if (p.get_root () != null && p.get_root ().get_node_type () == Json.NodeType.OBJECT) o = p.get_root ().get_object ();
        } catch (Error e) { }
        var bookmarks = o.has_member ("Bookmarks") && o.get_member ("Bookmarks").get_node_type () == Json.NodeType.ARRAY
                        ? o.get_array_member ("Bookmarks") : new Json.Array ();
        var history = o.has_member ("History") && o.get_member ("History").get_node_type () == Json.NodeType.ARRAY
                      ? o.get_array_member ("History") : new Json.Array ();
        var have = new GenericSet<string> (str_hash, str_equal);
        foreach (var n in bookmarks.get_elements ())
            if (n.get_node_type () == Json.NodeType.OBJECT) have.add (n.get_object ().get_string_member_with_default ("Url", ""));
        var now = new DateTime.now_utc ().to_unix ();
        foreach (var m in marks) {
            if (have.contains (m.url)) continue;
            have.add (m.url);
            var b = new Json.Object ();
            b.set_string_member ("Title", m.title.strip () == "" ? m.url : m.title);
            b.set_string_member ("Url", m.url);
            b.set_int_member ("Added", m.time > 0 ? m.time : now);
            bookmarks.add_object_element (b);
            added_marks++;
        }
        var seen = new GenericSet<string> (str_hash, str_equal);
        var all = new GenericArray<Json.Node> ();
        foreach (var n in history.get_elements ()) {
            if (n.get_node_type () != Json.NodeType.OBJECT) continue;
            seen.add (n.get_object ().get_string_member_with_default ("Url", ""));
            all.add (n.copy ());
        }
        foreach (var v in visits) {
            if (seen.contains (v.url)) continue;
            seen.add (v.url);
            var h = new Json.Object ();
            h.set_string_member ("Url", v.url);
            h.set_string_member ("Title", v.title);
            h.set_int_member ("Time", v.time);
            h.set_int_member ("Visits", v.count);
            var node = new Json.Node (Json.NodeType.OBJECT);
            node.set_object (h);
            all.add (node);
            added_visits++;
        }
        if (added_marks + added_visits == 0) return;
        if (added_visits > 0) {
            all.sort ((a, b) => {
                var x = a.get_object ().get_int_member_with_default ("Time", 0), y = b.get_object ().get_int_member_with_default ("Time", 0);
                return x < y ? 1 : x > y ? -1 : 0;
            });
            var kept = new Json.Array ();
            for (int i = 0; i < all.length && i < 5000; i++) kept.add_element (all[i]);
            o.set_array_member ("History", kept);
        }
        o.set_array_member ("Bookmarks", bookmarks);
        var root = new Json.Node (Json.NodeType.OBJECT);
        root.set_object (o);
        var g = new Json.Generator ();
        g.set_root (root);
        g.pretty = true;
        FileUtils.set_contents (file, g.to_data (null));
    }

    /// Imports one profile. note: what didn't come over, or "".
    public async void import (Source src, bool bookmarks, bool history, out int added_marks, out int added_visits, out string note) throws Error {
        var marks = new GenericArray<Page> ();
        var visits = new GenericArray<Page> ();
        note = "";
        bool have_sqlite = Environment.find_program_in_path ("sqlite3") != null;
        const string NO_SQLITE = "History needs the “sqlite3” program, which isn't installed — only bookmarks were imported.";
        if (src.kind == "firefox") {
            var places = Path.build_filename (src.dir, "places.sqlite");
            if (bookmarks) {
                var rows = yield sql_lines (places, "SELECT p.url, COALESCE(b.title,p.title,''), b.dateAdded/1000000 FROM moz_bookmarks b JOIN moz_places p ON p.id=b.fk WHERE b.type=1 AND p.url LIKE 'http%' ORDER BY b.dateAdded");
                foreach (var row in rows) { var c = cells (row); if (c.length >= 3) marks.add (new Page (c[0], c[1], number (c[2]))); }
                if (marks.length == 0) foreach (var m in firefox_backup_bookmarks (src.dir)) marks.add (m);
            }
            if (history) {
                if (!have_sqlite) note = NO_SQLITE;
                else {
                    var rows = yield sql_lines (places, "SELECT url, COALESCE(title,''), last_visit_date/1000000, visit_count FROM moz_places WHERE hidden=0 AND visit_count>0 AND url LIKE 'http%' ORDER BY last_visit_date DESC LIMIT 3000");
                    foreach (var row in rows) {
                        var c = cells (row);
                        if (c.length >= 4) visits.add (new Page (c[0], c[1], number (c[2]), (int) int64.max (1, number (c[3]))));
                    }
                }
            }
        } else {
            if (bookmarks) foreach (var m in chrome_bookmarks (Path.build_filename (src.dir, "Bookmarks"))) marks.add (m);
            if (history) {
                if (!have_sqlite) note = NO_SQLITE;
                else {
                    // Chromium's time: microseconds since 1601
                    var rows = yield sql_lines (Path.build_filename (src.dir, "History"), "SELECT url, COALESCE(title,''), last_visit_time/1000000-11644473600, visit_count FROM urls WHERE hidden=0 AND url LIKE 'http%' ORDER BY last_visit_time DESC LIMIT 3000");
                    foreach (var row in rows) {
                        var c = cells (row);
                        if (c.length >= 4) visits.add (new Page (c[0], c[1], number (c[2]), (int) int64.max (1, number (c[3]))));
                    }
                }
            }
        }
        merge (marks.data, visits.data, out added_marks, out added_visits);
    }
}

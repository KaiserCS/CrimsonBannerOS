// SPDX-License-Identifier: GPL-3.0-or-later
// The videos of a page kept in the Library (library.vala): each is fetched once the page is on its shelf, and put beside it. One that's a
// plain file comes from its site as any download does (resume.vala). One that only the site's player can put together is left to yt-dlp,
// a program of its own that comes with the browser's package. Nothing here gets round a lock: a video sold or lent under one isn't kept.
namespace Online {

/// One on its way, as a row among the downloads.
public class FilmRow : Gtk.Box, OnItsWay {
    public Going going { get; set; default = Going.OVER; }
    public double part { get; set; default = -1; }
    public signal void unwanted ();
    public signal void again ();
    public Kept page { get; construct; }
    /// Its place on the page, and its file, "" when only the player knows it.
    public int place;
    public string address;
    public WeakRef session;
    public string referer;
    /// "going", "stopped" or "done"
    public string now { get; private set; default = "going"; }
    public Cancellable stop_it = new Cancellable ();
    private Gtk.ProgressBar bar = new Gtk.ProgressBar ();
    private Gtk.Label state = new Gtk.Label (null);
    private Gtk.Button key = new Gtk.Button ();
    private Gtk.Button drop = new Gtk.Button.with_label ("Remove");

    public FilmRow (Kept page, int place, string address) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 4, accessible_role: Gtk.AccessibleRole.LIST_ITEM, page: page);
        this.place = place;
        this.address = address;
        margin_top = 6; margin_bottom = 6; margin_start = 12; margin_end = 12;
        var name = new Gtk.Label ((place > 0 ? "Video %d: ".printf (place + 1) : "Video: ") + page.title);
        name.ellipsize = Pango.EllipsizeMode.MIDDLE;
        name.xalign = 0;
        name.hexpand = true;
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        top.append (name);
        foreach (var b in new Gtk.Button[] { key, drop }) {
            b.add_css_class ("small-key");
            b.valign = Gtk.Align.CENTER;
            b.update_property (Gtk.AccessibleProperty.DESCRIPTION, name.label, -1);
            top.append (b);
        }
        bar.update_property (Gtk.AccessibleProperty.LABEL, name.label, -1);
        key.clicked.connect (() => { if (now == "going") stop_it.cancel (); else again (); });
        drop.clicked.connect (() => unwanted ());
        state.xalign = 0;
        state.wrap = true;
        state.add_css_class ("muted");
        append (top);
        append (bar);
        append (state);
        show_as ("going", "Starting…");
    }

    public void show_as (string now, string words) {
        this.now = now;
        going = now == "going" ? Going.UNDER_WAY : now == "stopped" && !stop_it.is_cancelled () ? Going.FAILED : Going.OVER;
        if (now == "going") part = -1;
        state.label = words;
        var root = get_root () as Gtk.Window;
        bool here = root != null && root.focus_widget != null && root.focus_widget.is_ancestor (this);
        key.label = now == "going" ? "Cancel" : "Try Again";
        key.visible = now != "done";
        drop.visible = now != "going";
        bar.visible = now == "going";
        moved ();
        if (here) (key.visible ? key : drop).grab_focus ();
    }

    /// `part` is of 1, or below 0 when nobody knows.
    public void show_progress (double part, string words) {
        if (part >= 0) bar.fraction = part.clamp (0, 1); else bar.pulse ();
        this.part = part >= 0 ? part.clamp (0, 1) : -1;
        state.label = words;
        moved ();
    }
}

public class Films : Object {
    private unowned App app;
    private GenericArray<FilmRow> rows = new GenericArray<FilmRow> ();
    /// The most one video may take.
    private const int64 MOST = (int64) 4 * 1024 * 1024 * 1024;
    private const string TOOL = "yt-dlp";
    /// Up to 1080 lines, and formats that are free and that every browser plays, when the site has them.
    private const string[] CHOICE = { "--ignore-config", "--no-playlist", "--no-warnings", "--no-cache-dir", "-f", "bv*+ba/b", "-S", "res:1080,proto,vcodec:vp9,acodec:opus",
        "--merge-output-format", "webm/mp4/mkv" };

    public Films (App app) { this.app = app; tidy (); }

    /// `films` is what keep.js found: for each its file's address, or "".
    public void begin (Kept page, string[] films, WebKit.NetworkSession session) {
        for (int i = 0; i < films.length; i++) {
            var row = new FilmRow (page, i, films[i]);
            row.session = WeakRef (session);
            row.referer = referer (page.url, films[i]);
            row.again.connect ((r) => fetch.begin (r));
            row.unwanted.connect ((r) => { rows.remove (r); app.downloads.take_out (r); });
            rows.add (row);
            app.downloads.put_in (row);
            fetch.begin (row);
        }
    }

    /// Another site is told which site asked, not which page.
    private static string referer (string page, string film) {
        try {
            var a = Uri.parse (page, UriFlags.ENCODED | UriFlags.PARSE_RELAXED);
            var from = Uri.join (UriFlags.ENCODED, a.get_scheme (), null, a.get_host (), a.get_port (), "/", null, null);
            // (not as one "a ? b : c": Vala frees the piece of the split first)
            if (film.has_prefix (from)) { var whole = page.split ("#"); return whole[0]; }
            if (film.has_prefix ("http:") && page.has_prefix ("https:")) return "";
            return from;
        } catch (Error e) { return ""; }
    }

    /// The page was taken out of the Library: what's still coming for it isn't wanted.
    public void forget (string id) { foreach (var r in rows) if (r.page.id == id) r.stop_it.cancel (); }

    public void leave () {
        foreach (var r in rows) r.stop_it.cancel ();
        tidy ();
    }

    /// What was cut short when the browser closed.
    private void tidy () {
        try {
            var d = Dir.open (app.library.shelf.dir);
            unowned string? n;
            while ((n = d.read_name ()) != null) if (n.has_prefix (".film-")) empty (Path.build_filename (app.library.shelf.dir, n));
        } catch (Error e) { }
    }
    private static void empty (string dir) {
        try {
            var d = Dir.open (dir);
            unowned string? n;
            while ((n = d.read_name ()) != null) FileUtils.unlink (Path.build_filename (dir, n));
        } catch (Error e) { }
        DirUtils.remove (dir);
    }

    private async void fetch (FilmRow row) {
        row.stop_it = new Cancellable ();
        row.show_as ("going", "Starting…");
        string? dir = null;
        string? why = null;
        try {
            dir = DirUtils.mkdtemp (Path.build_filename (app.library.shelf.dir, ".film-XXXXXX"));
            if (dir == null) throw new IOError.FAILED ("%s", strerror (errno));
            string file;
            if (row.address != "") file = yield plain (row, dir); else file = yield from_player (row, dir);
            row.stop_it.set_error_if_cancelled ();
            var kind = kind_of (file);
            if (kind == "") throw new IOError.INVALID_DATA ("What the site sent isn't a video.");
            app.library.shelf.film (row.page, row.place, file, kind);
        } catch (Error e) { why = (e is IOError.CANCELLED) ? "Cancelled" : e.message; }
        if (dir != null) empty (dir);
        if (why == null) row.show_as ("done", "Kept with its page, " + format_size (row.page.size) + " in all");
        else row.show_as ("stopped", why);
        if (why == null) foreach (var w in app.browsers) w.say ("The video is kept too");
        app.kept_changed ();
        app.happened (why == null ? "film" : "no film");
    }

    private async string plain (FilmRow row, string dir) throws Error {
        var what = new Unfinished ();
        what.urls = { row.address };
        what.referer = row.referer;
        what.part = Path.build_filename (dir, "film");
        var net = new Fetch (app, what, row.session.get () as WebKit.NetworkSession);
        bool large = false;
        net.moved.connect (() => {
            if (net.got > MOST || what.total > MOST) { large = true; net.stop (); }
            row.show_progress (what.total > 0 ? (double) net.got / what.total : -1, format_size (net.got) + (what.total > 0 ? " of " + format_size (what.total) : ""));
        });
        ulong on = row.stop_it.connect (() => net.stop ());
        try { yield net.run (); }
        catch (Error e) { if (large) throw new IOError.NO_SPACE (too_large ()); throw e; }
        finally { Idle.add (() => { row.stop_it.disconnect (on); return Source.REMOVE; }); }
        return what.part;
    }

    private static string too_large () { return "It's larger than %s, so it isn't kept.".printf (format_size (MOST)); }

    private async string from_player (FilmRow row, string dir) throws Error {
        var tool = Environment.find_program_in_path (TOOL);
        if (tool == null) throw new IOError.NOT_FOUND ("Videos from this site's player need %s, which isn't installed. The page is kept without the video.", TOOL);
        if (!row.page.url.has_prefix ("http")) throw new IOError.INVALID_ARGUMENT ("This page's address can't be asked.");
        row.show_progress (-1, "Asking for the video…");
        // first what it is: a list of videos, or one that's still being filmed, has no end
        string[] ask = { tool };
        foreach (unowned string c in CHOICE) ask += c;
        foreach (unowned string c in new string[] { "--flat-playlist", "--dump-single-json", "--", row.page.url }) ask += c;
        var p = new Subprocess.newv (ask, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
        string? said, wrong;
        try { yield p.communicate_utf8_async (null, row.stop_it, out said, out wrong); }
        catch (Error e) { p.send_signal (Posix.Signal.INT); throw e; }
        if (!p.get_successful ()) throw new IOError.FAILED ("%s", trouble (wrong ?? ""));
        var parser = new Json.Parser ();
        parser.load_from_data (said ?? "");
        var root = parser.get_root ();
        var o = root != null && root.get_node_type () == Json.NodeType.OBJECT ? root.get_object () : new Json.Object ();
        if (o.get_string_member_with_default ("_type", "video") != "video") throw new IOError.NOT_SUPPORTED ("This page has a list of videos. Keep the page of one to keep it.");
        if (flag (o, "is_live")) throw new IOError.NOT_SUPPORTED ("It's live, so it isn't kept.");
        if (size (o) > MOST) throw new IOError.NO_SPACE (too_large ());

        string[] get = { tool };
        foreach (unowned string c in CHOICE) get += c;
        foreach (unowned string c in new string[] { "--quiet", "--progress", "--newline", "--progress-template", "download:crimson %(progress._percent_str)s",
            "--no-mtime", "-o", Path.build_filename (dir, "film.%(ext)s").replace ("%(ext)s", "\x01").replace ("%", "%%").replace ("\x01", "%(ext)s"), "--", row.page.url }) get += c;
        p = new Subprocess.newv (get, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_MERGE);
        var lines = new DataInputStream (p.get_stdout_pipe ());
        var last = new StringBuilder ();
        try {
            string? line;
            while ((line = yield lines.read_line_async (Priority.DEFAULT, row.stop_it)) != null) {
                line = line.make_valid ();
                if (line.has_prefix ("crimson ")) {
                    var words = line.substring (8).strip ();
                    row.show_progress (double.parse (words) / 100, words + " downloaded");
                } else if (last.len < 4000) last.append (line + "\n");
            }
            yield p.wait_async (row.stop_it);
        } catch (Error e) { p.send_signal (Posix.Signal.INT); try { yield p.wait_async (null); } catch (Error e2) { } throw e; }
        if (!p.get_successful ()) throw new IOError.FAILED ("%s", trouble (last.str));
        var d = Dir.open (dir);
        unowned string? n;
        while ((n = d.read_name ()) != null) if (n.has_prefix ("film.") && kind_of (Path.build_filename (dir, n)) != "") return yield whole (row, Path.build_filename (dir, n));
        throw new IOError.NOT_FOUND ("No video came.");
    }

    /// An .mp4 that came in pieces is still in pieces, and players then take the first for all of it. FFmpeg, which yt-dlp uses too, makes
    /// it one without touching what's in it.
    private async string whole (FilmRow row, string file) throws Error {
        var tool = Environment.find_program_in_path ("ffmpeg");
        if (tool == null || !in_pieces (file)) return file;
        row.show_progress (1, "Putting it together…");
        var p = new Subprocess (SubprocessFlags.STDOUT_SILENCE | SubprocessFlags.STDERR_SILENCE, tool, "-nostdin", "-v", "error", "-i", "file:" + file, "-map", "0", "-c", "copy", "-movflags", "+faststart", "-f", "mp4", "file:" + file + ".whole");
        try { yield p.wait_async (row.stop_it); } catch (Error e) { p.force_exit (); throw e; }
        if (p.get_successful () && kind_of (file + ".whole") != "") return file + ".whole";
        return file;
    }

    /// Whether one of the outermost boxes of an .mp4 is a "moof".
    public static bool in_pieces (string file) {
        var f = FileStream.open (file, "rb");
        if (f == null || kind_of (file) != "mp4") return false;
        uint8 b[16] = {};
        for (int i = 0; i < 64 && f.read (b[0:8]) == 8; i++) {
            if (b[4] == 'm' && b[5] == 'o' && b[6] == 'o' && b[7] == 'f') return true;
            uint64 size = (uint64) b[0] << 24 | (uint64) b[1] << 16 | (uint64) b[2] << 8 | b[3];
            int read = 8;
            if (size == 1) {
                if (f.read (b[8:16]) != 8) return false;
                size = 0;
                for (int k = 8; k < 16; k++) size = size << 8 | b[k];
                read = 16;
            }
            if (size < read || size > int64.MAX || f.seek ((long) (size - read), FileSeek.CUR) != 0) return false;
        }
        return false;
    }

    private static bool flag (Json.Object o, string name) {
        var n = o.get_member (name);
        return n != null && n.get_value_type () == typeof (bool) && n.get_boolean ();
    }
    private static int64 size (Json.Object o) {
        foreach (unowned string k in new string[] { "filesize", "filesize_approx" }) {
            var n = o.get_member (k);
            if (n != null && n.get_node_type () == Json.NodeType.VALUE) return (int64) n.get_double ();
        }
        return 0;
    }

    /// "ERROR: [site] id: What went wrong; please report…" without what's only for its makers.
    private static string trouble (string text) {
        string found = "";
        foreach (var l in text.split ("\n")) if (l.has_prefix ("ERROR:")) found = l.substring (6).strip ();
        try { found = new Regex ("^\\[[^\\]]*\\] (?:[^\\s:]+: )?|[;.] (?:please report|Use --|See  ?http).*$", RegexCompileFlags.CASELESS).replace (found, -1, 0, ""); } catch (RegexError e) { }
        if (found == "") return "The video couldn't be fetched.";
        return "The video couldn't be fetched: " + (found.char_count () > 200 ? found.substring (0, found.index_of_nth_char (200)) + "…" : found);
    }

    /// What a video's file is by how it begins, as the end of its name; "" for anything else.
    public static string kind_of (string file) {
        uint8 b[12] = {};
        var f = FileStream.open (file, "rb");
        if (f == null || f.read (b) < 12) return "";
        if (b[0] == 0x1a && b[1] == 0x45 && b[2] == 0xdf && b[3] == 0xa3) return "webm";     // (and .mkv, which is the same outside)
        if (b[4] == 'f' && b[5] == 't' && b[6] == 'y' && b[7] == 'p') return "mp4";
        if (b[0] == 'O' && b[1] == 'g' && b[2] == 'g' && b[3] == 'S') return "ogv";
        return "";
    }

    /// For the self-test: how the newest is, and what it says.
    public string newest { owned get { return rows.length > 0 ? rows[rows.length - 1].now : ""; } }
}

}

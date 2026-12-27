// SPDX-License-Identifier: GPL-3.0-or-later
// Downloads: one list for every window, shown in whichever window's popover is open. WebKit fetches them. One that stops goes on from
// where it was with resume.vala, today or after a restart (download-model.vala).
namespace Online {

/// A row of the list that the browser's button on the taskbar counts.
public interface OnItsWay : Gtk.Widget {
    public abstract Going going { get; set; }
    /// How much has come, of 1, or below 0 when nobody knows.
    public abstract double part { get; set; }
    public signal void moved ();
}

private class DownloadRow : Gtk.Box, OnItsWay {
    public Going going { get; set; default = Going.OVER; }
    public double part { get; set; default = -1; }
    public signal void completed (string file);
    public signal void stopped ();
    public signal void unwanted ();
    public Unfinished what { get; private set; }
    /// "going", "stopped" or "done"
    public string now { get; private set; default = "going"; }
    private Gtk.Label file_name = new Gtk.Label (null);
    private Gtk.ProgressBar bar = new Gtk.ProgressBar ();
    private Gtk.Label state = new Gtk.Label ("Starting…");
    private Gtk.Button open = Crimson.word_key ("Open");
    private Gtk.Button hold = Crimson.word_key ("Pause");
    private Gtk.Button go = Crimson.word_key ("Resume");
    private Gtk.Button drop = Crimson.word_key ("Remove");
    private unowned Downloads desk;
    private WeakRef session;
    private WebKit.Download? dl;
    private Fetch? fetch;
    private bool held;                  // the person stopped it
    private string by = "";             // the extension that asked for it
    /// It stopped by itself.
    public bool failed { get { return going == Going.FAILED; } }
    /// How much has come.
    public int64 come { get; private set; }

    public DownloadRow (Downloads desk, Unfinished what, WebKit.NetworkSession? session) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 4, accessible_role: Gtk.AccessibleRole.LIST_ITEM);
        this.desk = desk;
        this.what = what;
        this.session = WeakRef (session);
        margin_top = 6; margin_bottom = 6; margin_start = 12; margin_end = 12;
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        file_name.ellipsize = Pango.EllipsizeMode.MIDDLE;
        file_name.xalign = 0;
        file_name.hexpand = true;
        open.clicked.connect (() => Downloads.launch (this.what.path, this));
        hold.clicked.connect (pause);
        go.clicked.connect (carry_on);
        drop.clicked.connect (() => { stop (); unwanted (); });
        top.append (file_name);
        foreach (var b in new Gtk.Button[] { open, hold, go, drop }) {
            b.add_css_class ("mini");
            top.append (b);
        }
        state.xalign = 0;
        state.wrap = true;
        state.add_css_class ("muted");
        append (top);
        append (bar);
        append (state);
        name_it (what.path != "" ? Path.get_basename (what.path) : what.urls.length > 0 ? what.urls[0] : "A file");
    }

    private void name_it (string name) {
        file_name.label = name;
        bar.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        foreach (var b in new Gtk.Button[] { open, hold, go, drop }) b.update_property (Gtk.AccessibleProperty.DESCRIPTION, name, -1);
    }

    private void show_as (string now, string words) {
        this.now = now;
        going = now == "going" ? Going.UNDER_WAY : Going.OVER;      // (halt says why it stopped)
        state.label = words;
        // the keyboard stays in the row when the key it was on goes
        var root = get_root () as Gtk.Window;
        var on = root != null ? root.focus_widget : null;
        bool here = on != null && on.is_ancestor (this);
        open.visible = now == "done";
        hold.visible = now == "going";
        Crimson.reword_key (hold, what.can_restart ? "Pause" : "Cancel");
        go.visible = now == "stopped" && what.can_restart;
        Crimson.reword_key (go, what.can_resume ? "Resume" : "Start Again");
        drop.visible = now == "stopped";
        bar.visible = now != "stopped" || what.can_resume;
        name_it (file_name.label);
        if (now == "done") part = 1;
        moved ();
        if (here) (now == "done" ? open : now == "going" ? hold : go.visible ? go : drop).grab_focus ();
    }

    private string so_far (int64 have) {
        var part = format_size (have);
        if (what.total > 0) return part + " of " + format_size (what.total);
        return part;
    }
    private void show_progress (int64 have) {
        come = have;
        bar.fraction = what.total > 0 ? ((double) have / what.total).clamp (0, 1) : 0;
        state.label = so_far (have);
        part = what.total > 0 ? bar.fraction : -1;
        moved ();
    }

    // ── from WebKit, at first ──

    public void follow (WebKit.Download dl) {
        this.dl = dl;
        show_as ("going", "Starting…");
        var wish = dl.get_data<Wish> ("wish");
        if (wish != null) { by = wish.by; wish.row_made (this); }
        dl.decide_destination.connect ((suggested) => {
            learn (this.dl);
            put_where_wanted.begin (wish, suggested);
            return true;
        });
        dl.created_destination.connect (() => { hold_on_to_it (); });
        dl.received_data.connect (() => {
            if (this.dl == null || now != "going") return;
            if (what.part == "") hold_on_to_it ();
            show_progress ((int64) this.dl.get_received_data_length ());
        });
        dl.failed.connect ((err) => {
            if (this.dl == null) return;
            this.dl = null;
            Error e = err;
            halt (e.matches (WebKit.DownloadError.quark (), WebKit.DownloadError.CANCELLED_BY_USER) ? "" : e.message);
        });
        dl.finished.connect (() => {        // (comes after "failed" too)
            if (this.dl == null) return;
            this.dl = null;
            if (what.part != "" && !what.whole ()) {        // cut off, and WebKit took it for the end
                FileUtils.unlink (what.path);
                halt ("The connection was cut.");
                return;
            }
            if (what.part != "") FileUtils.unlink (what.part);
            finish ();
        });
    }

    private async void put_where_wanted (Wish? wish, string suggested) {
        bool over;
        var to = yield desk.place (wish, suggested, out over);
        if (dl == null) return;                     // stopped meanwhile
        if (to == null) { held = true; dl.cancel (); return; }
        what.path = to;
        name_it (Path.get_basename (to));
        show_as ("going", "Starting…");
        dl.set_allow_overwrite (over);
        dl.set_destination (to);
    }

    /// An extension made it itself: it's all here.
    public void whole_from (Wish wish, string path, int64 size) {
        by = wish.by;
        what.path = path;
        come = size;
        name_it (Path.get_basename (path));
        finish ();
    }

    private void learn (WebKit.Download dl) {
        var r = dl.get_response ();
        var q = dl.get_request ();
        string[] urls = {};
        if (q.get_http_method () in new string[] { "GET", null } && q.uri.has_prefix ("http")) {
            urls += q.uri;
            if (r != null && r.uri != q.uri && r.uri.has_prefix ("http")) urls += r.uri;
        }
        what.urls = urls;
        var asked = q.get_http_headers ();
        if (asked != null) what.referer = asked.get_one ("Referer") ?? "";
        if (r == null) return;
        var h = r.get_http_headers ();
        if (h == null) { what.learn (0, r.mime_type, null, null, null, false); return; }
        what.learn ((int64) r.content_length, r.mime_type, h.get_one ("ETag"), h.get_one ("Last-Modified"), h.get_one ("Accept-Ranges"),
            (h.get_one ("Content-Encoding") ?? "identity") != "identity");
    }

    /// WebKit deletes what it has when a download fails. A second name for the same file, in the same folder, keeps it.
    private void hold_on_to_it () {
        if (what.part != "" || !what.can_restart) return;
        var part = Downloads.new_part (what.path);
        if (Posix.link (what.path + ".wkdownload", part) != 0) return;      // not yet there, or a drive that can't
        what.part = part;
        desk.remember (what);
    }

    // ── from where it stopped (resume.vala) ──

    public void carry_on () {
        if (now == "going" || !what.can_restart) return;
        if (what.part == "") what.part = Downloads.new_part (what.path);
        held = false;
        desk.remember (what);
        fetch = new Fetch (desk.app, what, session.get () as WebKit.NetworkSession);
        var mine = fetch;
        mine.moved.connect (() => { if (fetch == mine) show_progress (mine.got); });
        show_as ("going", "Asking for the rest…");
        mine.run.begin ((o, r) => {
            string? why = null;
            try { mine.run.end (r); } catch (Error e) { why = e.message; }
            if (fetch != mine) return;
            fetch = null;
            if (why != null) { halt (held ? "" : why); return; }
            Posix.Stat s;
            if (Posix.lstat (what.path, out s) == 0) what.path = unique_path (Path.get_dirname (what.path), Path.get_basename (what.path));
            if (FileUtils.rename (what.part, what.path) != 0) { halt (strerror (errno)); return; }
            Posix.chmod (what.path, 0644 & ~mask ());
            name_it (Path.get_basename (what.path));
            finish ();
        });
    }

    private static Posix.mode_t mask () { var m = Posix.umask (0); Posix.umask (m); return m; }

    // ── its ends ──

    public void pause () { held = true; stop (); }

    private void stop () {
        if (dl != null) dl.cancel ();
        if (fetch != null) fetch.stop ();
    }

    /// `why` is "" when the person stopped it.
    public void halt (string why) {
        if (what.can_resume) bar.fraction = ((double) what.have / what.total).clamp (0, 1);
        var words = why != "" ? why : what.can_resume ? "Paused" : "Cancelled";
        if (what.can_resume) words += (words.has_suffix (".") ? " " : ". ") + so_far (what.have) + " downloaded.";
        show_as ("stopped", words);
        part = what.can_resume ? bar.fraction : -1;
        going = why != "" ? Going.FAILED : what.can_resume ? Going.PAUSED : Going.OVER;
        moved ();
        stopped ();
    }

    private void finish () {
        bar.fraction = 1;
        show_as ("done", by != "" ? "Saved by " + by : "Done");
        desk.forget (what);
        completed (Path.get_basename (what.path));
    }
}

public class Downloads : Object {
    public signal void added ();
    public signal void completed (string file);
    public signal void stopped ();
    public int count { get; private set; }
    public unowned App app { get; private set; }
    private UnfinishedList unfinished;
    private GenericArray<DownloadRow> rows = new GenericArray<DownloadRow> ();
    // (not a ListBox: that gives the keyboard to its rows before the buttons in them)
    private Gtk.Box list = (Gtk.Box) Object.new (typeof (Gtk.Box), "orientation", Gtk.Orientation.VERTICAL, "accessible-role", Gtk.AccessibleRole.LIST);
    private GenericArray<OnItsWay> counted = new GenericArray<OnItsWay> ();
    private Crimson.TaskProgress button = new Crimson.TaskProgress ("org.redstaros.Online");
    private bool bringing_back;
    private Gtk.Label empty = Crimson.muted ("No downloads yet");

    public Downloads (App app, string data) {
        this.app = app;
        unfinished = new UnfinishedList (Path.build_filename (data, "redstaros", "online-downloads.json"));
        list.update_property (Gtk.AccessibleProperty.LABEL, "Downloads", -1);
        list.append (empty);
    }

    /// Those that were cut short last time, ready to go on.
    public void bring_back () {
        unfinished.load ();
        bringing_back = true;
        foreach (var u in unfinished.all) {
            var row = put (u, u.room == "" ? app.session : app.rooms.by_id (u.room));
            row.halt ("Stopped when the browser closed.");
            row.going = Going.OVER;         // (from last time: not news for the taskbar)
        }
        bringing_back = false;
    }

    public void follow (WebKit.NetworkSession session) { session.download_started.connect (start); }

    private void start (WebKit.NetworkSession session, WebKit.Download dl) {
        var what = new Unfinished ();
        what.secret = session.is_ephemeral;
        what.room = app.rooms.whose (session);
        put (what, session).follow (dl);
        added ();
    }

    /// Where a file goes. An extension may have a wish; without one, or for others, it's what the site calls it. Null when the person
    /// was asked and thought better of it. `over`: they chose a file that's there.
    internal async string? place (Wish? wish, string suggested, out bool over) {
        over = false;
        if (wish == null) return unique_path (folder (), suggested);
        var name = wish.name != "" ? wish.name : suggested;
        var dir = folder ();
        if (wish.name != "" && !wish.ask) dir = Path.build_filename (dir, Path.get_dirname (name));
        if (!wish.ask) {
            DirUtils.create_with_parents (dir, 0755);
            return unique_path (dir, Path.get_basename (name));
        }
        var d = new Gtk.FileDialog ();
        d.title = "Save for " + wish.by;
        d.initial_name = Path.get_basename (name);
        d.initial_folder = File.new_for_path (dir);
        try {
            var f = yield d.save (app.active_window, null);
            over = true;
            return f != null ? f.get_path () : null;
        } catch (Error e) { return null; }          // cancelled
    }

    /// What an extension made itself, as a file.
    internal async DownloadRow save_bytes (Wish wish, owned uint8[] bytes) throws Error {
        bool over;
        int64 size = bytes.length;
        var path = yield place (wish, "download", out over);
        if (path == null) throw new IOError.CANCELLED ("Download canceled by the user");
        var hold = new Bytes.take ((owned) bytes);
        var file = File.new_for_path (path);
        var flags = FileCreateFlags.NONE;
        var into = over ? yield file.replace_async (null, false, flags) : yield file.create_async (flags);
        size_t written;
        yield into.write_all_async (hold.get_data (), Priority.DEFAULT, null, out written);
        yield into.close_async ();
        var row = put (new Unfinished (), null);
        row.whole_from (wish, path, size);
        added ();
        return row;
    }

    private DownloadRow put (Unfinished what, WebKit.NetworkSession? session) {
        var row = new DownloadRow (this, what, session);
        row.completed.connect ((file) => completed (file));
        row.stopped.connect (() => stopped ());
        row.unwanted.connect ((r) => remove (r));
        list.prepend (row);
        empty.visible = false;
        rows.add (row);
        count_in (row);
        count++;
        return row;
    }

    private void count_in (OnItsWay row) {
        counted.add (row);
        row.moved.connect (tell);
        tell ();
    }
    private void count_out (OnItsWay row) {
        row.moved.disconnect (tell);
        counted.remove (row);
        tell ();
    }

    /// The browser's button on the taskbar. It never says a file's name.
    private void tell () {
        if (bringing_back) return;
        Going[] states = {};
        double[] parts = {};
        foreach (var r in counted) { states += r.going; parts += r.part; }
        var all = add_up (states, parts);
        switch (all.state) {
        case Going.UNDER_WAY: button.under_way (all.part, all.words); break;
        case Going.PAUSED: button.paused (all.part, all.words); break;
        case Going.FAILED: button.failed (all.part, all.words); break;
        default: button.clear (); break;
        }
    }

    /// A row of another's (films.vala).
    public void put_in (OnItsWay row) {
        list.prepend (row);
        count_in (row);
        empty.visible = false;
        count++;
        added ();
    }
    public void take_out (OnItsWay row) {
        count_out (row);
        list.remove (row);
        count--;
        empty.visible = count == 0;
    }

    private void remove (DownloadRow row) {
        forget (row.what);
        if (row.what.part != "") FileUtils.unlink (row.what.part);
        rows.remove (row);
        count_out (row);
        list.remove (row);
        count--;
        empty.visible = count == 0;
    }

    public void remember (Unfinished? u = null) { if (u != null) unfinished.add (u); else unfinished.save (); }
    public void forget (Unfinished u) { unfinished.remove (u); }

    /// The browser is closing: nothing of a private window's stays.
    public void leave () {
        foreach (var r in rows) {
            if (!r.what.secret || r.now == "done") continue;
            r.pause ();
            if (r.what.part != "") FileUtils.unlink (r.what.part);
            unfinished.remove (r.what);
        }
    }

    /// Beside the file it will be, so that it's on the same drive.
    public static string new_part (string path) {
        return Path.build_filename (Path.get_dirname (path), ".crimson-%08x%08x.part".printf (Random.next_int (), Random.next_int ()));
    }

    /// For the self-test: the newest one.
    public Unfinished? newest { get { return rows.length > 0 ? rows[rows.length - 1].what : null; } }
    public string newest_state { get { return rows.length > 0 ? rows[rows.length - 1].now : ""; } }
    public void press (string key) {
        if (rows.length == 0) return;
        var r = rows[rows.length - 1];
        if (key == "pause") r.pause (); else if (key == "remove") remove (r); else r.carry_on ();
    }

    public static string folder () {
        var dir = Environment.get_user_special_dir (UserDirectory.DOWNLOAD) ?? Path.build_filename (Environment.get_home_dir (), "Downloads");
        DirUtils.create_with_parents (dir, 0700);
        return dir;
    }

    public static void launch (string? path, Gtk.Widget from) {
        if (path == null) return;
        new Gtk.FileLauncher (File.new_for_path (path)).launch.begin (from.get_root () as Gtk.Window, null);
    }

    public Gtk.Popover popover () {
        var pop = new Gtk.Popover ();
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.propagate_natural_height = true;
        scroll.max_content_height = 360;
        scroll.width_request = 340;
        scroll.focusable = false;
        box.append (scroll);
        var open = Crimson.word_key ("Open Downloads folder");
        open.add_css_class ("quiet");
        open.halign = Gtk.Align.CENTER;
        open.clicked.connect ((b) => launch (folder (), b));
        box.append (open);
        pop.child = box;
        pop.set_data<unowned Gtk.ScrolledWindow> ("scroll", scroll);
        pop.show.connect (take_list);
        pop.map.connect (() => { Idle.add (() => { if (box.get_focus_child () == null) box.child_focus (Gtk.DirectionType.TAB_FORWARD); return Source.REMOVE; }); });
        return pop;
    }

    /// The one list moves to the popover that opens.
    private void take_list (Gtk.Widget pop) {
        unowned Gtk.ScrolledWindow here = pop.get_data<unowned Gtk.ScrolledWindow> ("scroll");
        var there = list.get_ancestor (typeof (Gtk.ScrolledWindow)) as Gtk.ScrolledWindow;
        if (there == here) return;
        if (there != null) there.child = null;
        here.child = list;
    }
}

}

// SPDX-License-Identifier: GPL-3.0-or-later
// Voice Memos: record from the microphone into ~/Music/Voice Memos (Ogg Opus), play memos back, rename them and move
// them to the Trash. Recording and playing go through GStreamer's gst-launch-1.0, the media stack Crimson Online uses.
using Utility;

int main (string[] args) {
    return Utility.run ("org.redstaros.VoiceMemos", args, (app, sample) => new MemosWindow (app, sample));
}

/// A recording or playing program, run until it's stopped: SIGINT first, so a recording's file is finished
/// properly, and a kill if it's still there a few seconds later. Its messages go to ~/.config/redstaros/voice-memos.log.
class Run : Object {
    public Subprocess? proc;
    public int64 started;
    public signal void ended (int code);

    public bool start (string[] argv) {
        try {
            var l = new SubprocessLauncher (SubprocessFlags.STDIN_PIPE);
            var log = Path.build_filename (config_dir (), "voice-memos.log");
            l.set_stdout_file_path (log);
            l.set_stderr_file_path (log);
            var p = l.spawnv (argv);
            proc = p;
            started = get_monotonic_time ();
            p.wait_async.begin (null, (o, r) => {
                try { p.wait_async.end (r); } catch (Error e) { }
                int code = p.get_if_exited () ? p.get_exit_status () : -1;
                if (proc == p) proc = null;
                ended (code);
            });
            return true;
        } catch (Error e) { warning ("%s", e.message); return false; }
    }

    public bool running { get { return proc != null; } }

    public void stop (uint grace_ms = 4000) {
        var p = proc;
        if (p == null) return;
        p.send_signal (2);                              // SIGINT: gst-launch's -e sends end-of-stream and finishes
        Timeout.add (grace_ms, () => { if (proc == p) p.force_exit (); return GLib.Source.REMOVE; });
    }
}

class MemosWindow : Gtk.ApplicationWindow {
    private const string MISSING = "Voice Memos needs GStreamer. Install gstreamer, gst-plugins-base and gst-plugins-good from Software (or with pacman), then open Voice Memos again.";
    private string folder;
    private string? gst = Environment.find_program_in_path ("gst-launch-1.0");
    private Run? rec;
    private Run? player;
    private Gtk.Button record;
    private Gtk.Button play;
    private Gtk.Label time = new Gtk.Label ("0:00");
    private Gtk.Label status = new Gtk.Label ("");
    private Gtk.ListBox list = new Gtk.ListBox ();
    private Gtk.Stack list_stack = new Gtk.Stack ();
    private GenericArray<string> files = new GenericArray<string> ();
    private uint tick;
    private bool sample;

    public MemosWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Voice Memos");
        set_default_size (520, 580);
        this.sample = sample;
        folder = memos_folder ();
        if (sample) {
            try {
                folder = DirUtils.make_tmp ("memos-sample-XXXXXX");
                foreach (var n in new string[] { "Memo 2026-12-01 09-14-02.ogg", "Interview with the co-op.ogg", "Song idea.ogg" })
                    FileUtils.set_contents (Path.build_filename (folder, n), string.nfill (2048 * (n.length % 7 + 3), 'x'));
            } catch (Error e) { }
        }

        var b = body ();
        Gtk.Box actions;
        b.append (header ("voicememos", "Voice Memos", out actions));
        var show = Crimson.pill ("Show in Files");
        show.clicked.connect (() => {
            DirUtils.create_with_parents (folder, 0755);
            new Gtk.FileLauncher (File.new_for_path (folder)).launch.begin (this, null);
        });
        actions.append (show);

        // the recorder: the big key and the time on the deck's display
        var deck = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        record = Crimson.pill ("Record", true);
        record.add_css_class ("large");
        record.width_request = 130;
        record.valign = Gtk.Align.CENTER;
        record.clicked.connect (() => { if (rec != null && rec.running) stop_recording (); else start_recording (); });
        deck.append (record);
        var lcd = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        lcd.add_css_class ("lcd");
        lcd.hexpand = true;
        time.add_css_class ("lcd-digits");
        time.xalign = 1;
        lcd.append (time);
        deck.append (lcd);
        b.append (deck);
        status.add_css_class ("caption");
        status.add_css_class ("muted");
        status.xalign = 0;
        status.wrap = true;
        status.margin_top = 10;
        b.append (status);

        list.selection_mode = Gtk.SelectionMode.SINGLE;
        list.add_css_class ("navigation-sidebar");
        list.row_activated.connect (() => start_playing ());
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.child = list;
        list_stack.add_named (scroll, "list");
        list_stack.add_named (Crimson.empty_state ("audio-input-microphone-symbolic", "No memos yet",
            "Press Record and speak; press Stop when you're done. Each memo is saved here."), "empty");
        var panel = Crimson.panel ();
        panel.margin_top = 12;
        panel.vexpand = true;
        list_stack.vexpand = true;
        panel.append (list_stack);
        b.append (panel);

        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        row.margin_top = 10;
        play = Crimson.pill ("Play");
        play.clicked.connect (() => { if (player != null && player.running) player.stop (500); else start_playing (); });
        var rename = Crimson.pill ("Rename…");
        rename.clicked.connect (() => rename_memo (rename));
        var del = Crimson.pill ("Delete");
        del.clicked.connect (delete_memo);
        row.append (play); row.append (rename); row.append (del);
        b.append (row);
        child = b;
        close_request.connect (() => {
            if (rec != null) rec.stop ();
            if (player != null) player.stop (300);
            if (tick != 0) { GLib.Source.remove (tick); tick = 0; }
            return false;
        });

        fill ();
        if (gst == null && !sample) { status.label = MISSING; record.sensitive = false; play.sensitive = false; }
        else status.label = "Memos are kept in Music/Voice Memos.";
    }

    private static int64 mtime (string f) {
        try { return File.new_for_path (f).query_info (FileAttribute.TIME_MODIFIED, FileQueryInfoFlags.NONE).get_modification_date_time ().to_unix (); }
        catch (Error e) { return 0; }
    }

    private void fill (string? select = null) {
        files = new GenericArray<string> ();
        try {
            var d = Dir.open (folder);
            string? n;
            while ((n = d.read_name ()) != null)
                if (n.has_suffix (".ogg") || n.has_suffix (".opus") || n.has_suffix (".oga")) files.add (Path.build_filename (folder, n));
        } catch (Error e) { }
        files.sort ((a, b) => (int) (mtime (b) - mtime (a)).clamp (-1, 1));
        Gtk.Widget? c;
        while ((c = list.get_first_child ()) != null) list.remove (c);
        Gtk.ListBoxRow? chosen = null;
        for (int i = 0; i < files.length; i++) {
            var f = files[i];
            var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            r.margin_top = 6; r.margin_bottom = 6; r.margin_start = 6; r.margin_end = 6;
            var name = Path.get_basename (f);
            var dot = name.last_index_of (".");
            var t = new Gtk.Label (dot > 0 ? name.substring (0, dot) : name);
            t.add_css_class ("heading");
            t.xalign = 0;
            t.hexpand = true;
            t.ellipsize = Pango.EllipsizeMode.END;
            int64 size = 0;
            DateTime? when = null;
            try {
                var info = File.new_for_path (f).query_info ("standard::size,time::modified", FileQueryInfoFlags.NONE);
                size = info.get_size ();
                when = info.get_modification_date_time ();
            } catch (Error e) { }
            var meta = Crimson.muted ("%s, %lld KB".printf (when != null ? when.to_local ().format ("%-d %b, %H:%M") : "", int64.max (1, size / 1024)));
            meta.add_css_class ("caption");
            meta.wrap = false;
            r.append (t); r.append (meta);
            list.append (r);
            if (f == select || (select == null && i == 0)) chosen = list.get_row_at_index (i);
        }
        if (chosen != null) list.select_row (chosen);
        list_stack.visible_child_name = files.length == 0 ? "empty" : "list";
    }

    private string? selected () {
        var r = list.get_selected_row ();
        return r != null && r.get_index () < files.length ? files[r.get_index ()] : null;
    }

    private void start_recording () {
        if (gst == null) { status.label = MISSING; return; }
        if (player != null) player.stop (300);
        DirUtils.create_with_parents (folder, 0755);
        var file = Path.build_filename (folder, memo_name (new DateTime.now_local ()));
        var r = new Run ();
        string[] argv = { gst };
        foreach (var a in record_args (file)) argv += a;
        r.ended.connect ((code) => {
            if (tick != 0) { GLib.Source.remove (tick); tick = 0; }
            record.label = "RECORD";
            time.label = "0:00";
            int64 size = 0;
            try { size = File.new_for_path (file).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE).get_size (); } catch (Error e) { }
            if (size <= 200) {
                FileUtils.remove (file);
                status.label = "Nothing was recorded (exit code %d). Is a microphone connected? Details in ~/.config/redstaros/voice-memos.log.".printf (code);
            } else status.label = "Saved %s.".printf (Path.get_basename (file));
            fill (file);
        });
        if (!r.start (argv)) { status.label = "Couldn't start GStreamer."; return; }
        rec = r;
        record.label = "STOP";
        status.label = "Recording…";
        tick = Timeout.add (250, () => { if (rec != null && rec.running) time.label = duration_text (get_monotonic_time () - rec.started); return GLib.Source.CONTINUE; });
    }

    private void stop_recording () { status.label = "Finishing…"; if (rec != null) rec.stop (); }

    private void start_playing () {
        var f = selected ();
        if (f == null || gst == null || (rec != null && rec.running)) return;
        if (player != null) player.stop (300);
        var p = new Run ();
        p.ended.connect ((code) => { if (player == p) play.label = "PLAY"; });
        string uri;
        try { uri = Filename.to_uri (f); } catch (Error e) { return; }
        if (!p.start ({ gst, "-q", "playbin", "uri=" + uri })) return;
        player = p;
        play.label = "STOP";
    }

    private void rename_memo (Gtk.Widget near) {
        var f = selected ();
        if (f == null) return;
        var base_name = Path.get_basename (f);
        var dot = base_name.last_index_of (".");
        var ext = dot > 0 ? base_name.substring (dot) : "";
        var pop = new Gtk.Popover ();
        var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        box.margin_start = 6; box.margin_end = 6; box.margin_top = 6; box.margin_bottom = 6;
        var entry = new Gtk.Entry ();
        entry.text = dot > 0 ? base_name.substring (0, dot) : base_name;
        entry.width_chars = 28;
        var ok = Crimson.pill ("Rename", true);
        box.append (entry); box.append (ok);
        pop.child = box;
        pop.set_parent (near);
        pop.closed.connect (() => Idle.add (() => { pop.unparent (); return GLib.Source.REMOVE; }));
        ok.clicked.connect (() => {
            var name = safe_name (entry.text);
            pop.popdown ();
            if (name.length == 0) return;
            var to = Path.build_filename (folder, name + ext);
            if (to == f) return;
            if (FileUtils.test (to, FileTest.EXISTS)) { status.label = "There's already a memo called %s.".printf (name); return; }
            if (FileUtils.rename (f, to) != 0) status.label = "Couldn't rename it.";
            else fill (to);
        });
        entry.activate.connect (() => ok.clicked ());
        pop.popup ();
        entry.grab_focus ();
    }

    private void delete_memo () {
        var f = selected ();
        if (f == null) return;
        if (player != null) player.stop (200);
        try {
            File.new_for_path (f).trash ();
            status.label = "Moved to the Trash.";
            fill ();
        } catch (Error e) { status.label = "Couldn't delete: " + e.message; }
    }
}

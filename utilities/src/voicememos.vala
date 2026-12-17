// SPDX-License-Identifier: GPL-3.0-or-later
// Voice Memos: record from the microphone into ~/Music/Voice Memos (Ogg Opus), play memos back, rename them and move
// them to the Trash. Recording and playing go through GStreamer's gst-launch-1.0, the media stack Crimson Online uses.
using Utility;

int main (string[] args) {
    return Utility.run ("org.redstaros.VoiceMemos", args, (app, sample) => new MemosWindow (app, sample));
}

class MemosWindow : Gtk.ApplicationWindow {
    private const string MISSING = "Voice Memos needs GStreamer. Install gstreamer, gst-plugins-base and gst-plugins-good from Software (or with pacman), then open Voice Memos again.";
    private string folder;
    private string? gst = Environment.find_program_in_path ("gst-launch-1.0");
    private Run? rec;
    private Run? player;
    private Gtk.Button record;
    private Gtk.Button play;
    private CaptureDeck deck;
    private Cassette tape = new Cassette ();
    private Gtk.Label time;
    private Gtk.Label status;
    private Gtk.ListBox list = new Gtk.ListBox ();
    private Gtk.Stack list_stack = new Gtk.Stack ();
    private GenericArray<string> files = new GenericArray<string> ();
    private uint tick;
    private bool sample;

    public MemosWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Voice Memos");
        set_default_size (780, 540);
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
        var show = CaptureDeck.deck_button ("Show in Files");
        show.clicked.connect (() => {
            DirUtils.create_with_parents (folder, 0755);
            new Gtk.FileLauncher (File.new_for_path (folder)).launch.begin (this, null);
        });
        actions.append (show);

        deck = new CaptureDeck ("Time", "0:00", "Record");
        record = deck.go;
        time = deck.readout;
        status = deck.status;
        record.clicked.connect (() => { if (rec != null && rec.running) stop_recording (); else start_recording (); });
        // a tape recorder (DESIGN.md, "Deck keys"): the time under glass, raised keys that stay down while they
        // run, and the memos as cassette labels
        deck.add_css_class ("memos-deck");
        time.get_parent ().add_css_class ("lcd-glass");
        to_key (record);
        // the tape in the deck under the Record key: the chosen memo, or the one being recorded
        deck.add_option (null, tape);
        deck.add_hint ("Memos are kept in Music/Voice Memos.");
        deck.add_hint ("Double-click a memo to play it.");

        list.selection_mode = Gtk.SelectionMode.SINGLE;
        list.add_css_class ("cassette-labels");
        list.row_activated.connect (() => start_playing ());
        list.row_selected.connect (() => { if (rec == null || !rec.running) label_tape (); });
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.child = list;
        list_stack.add_named (scroll, "list");
        list_stack.add_named (Crimson.empty_state ("audio-input-microphone-symbolic", "No memos yet",
            "Press Record and speak; press Stop when you're done. Each memo is saved here."), "empty");
        deck.set_stage (list_stack);
        play = deck.add_take_action ("Play", () => { if (player != null && player.running) player.stop (500); else start_playing (); });
        Gtk.Button? rename = null;
        rename = deck.add_take_action ("Rename…", () => rename_memo ((Gtk.Widget) rename));
        var del = deck.add_take_action ("Delete", delete_memo);
        foreach (var k in new Gtk.Button[] { play, rename, del }) to_key (k);
        b.append (deck);
        child = b;
        close_request.connect (() => {
            if (rec != null) rec.stop ();
            if (player != null) player.stop (300);
            if (tick != 0) { GLib.Source.remove (tick); tick = 0; }
            return false;
        });

        fill ();
        if (gst == null && !sample) { status.label = MISSING; record.sensitive = false; play.sensitive = false; }
    }

    private static void to_key (Gtk.Button b) {
        b.remove_css_class ("pill");
        b.add_css_class ("raised-key");
    }

    private static string memo_title (string file) {
        var name = Path.get_basename (file);
        var dot = name.last_index_of (".");
        return dot > 0 ? name.substring (0, dot) : name;
    }

    // the tape's label: the chosen memo's name and when it was made; a blank tape when there's none
    private void label_tape () {
        var f = selected ();
        if (f == null) { tape.title = "Blank tape"; tape.subtitle = ""; return; }
        tape.title = memo_title (f);
        try {
            var when = File.new_for_path (f).query_info ("time::modified", FileQueryInfoFlags.NONE).get_modification_date_time ();
            tape.subtitle = when != null ? when.to_local ().format ("%-d %b, %H:%M") : "";
        } catch (Error e) { tape.subtitle = ""; }
    }

    private void fill (string? select = null) {
        files = new GenericArray<string> ();
        foreach (var f in newest_files (folder, (n) => n.has_suffix (".ogg") || n.has_suffix (".opus") || n.has_suffix (".oga"))) files.add (f);
        Gtk.Widget? c;
        while ((c = list.get_first_child ()) != null) list.remove (c);
        Gtk.ListBoxRow? chosen = null;
        for (int i = 0; i < files.length; i++) {
            list.append (take_list_row (files[i]));
            if (files[i] == select || (select == null && i == 0)) chosen = list.get_row_at_index (i);
        }
        if (chosen != null) list.select_row (chosen);
        list_stack.visible_child_name = files.length == 0 ? "empty" : "list";
        deck.take_actions_shown = files.length > 0;
        label_tape ();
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
            deck.set_go_label ("Record");
            record.remove_css_class ("latched");
            tape.live = false;
            tape.turning = false;
            tape.run = 0;
            time.label = "0:00";
            int64 size = 0;
            try { size = File.new_for_path (file).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE).get_size (); } catch (Error e) { }
            if (size <= 200) {
                FileUtils.remove (file);
                status.label = "Nothing was recorded (exit code %d). Is a microphone connected? Details in ~/.config/redstaros/voice-memos.log.".printf (code);
            } else status.label = "Saved %s.".printf (Path.get_basename (file));
            fill (file);
        });
        if (!r.start (argv, "voice-memos.log")) { status.label = "Couldn't start GStreamer."; return; }
        rec = r;
        deck.set_go_label ("Stop");
        record.add_css_class ("latched");
        tape.title = memo_title (file);
        tape.subtitle = "recording";
        tape.run = 0;
        tape.live = true;
        tape.turning = true;
        status.label = "Recording…";
        tick = Timeout.add (250, () => {
            if (rec != null && rec.running) {
                var ran = get_monotonic_time () - rec.started;
                time.label = duration_text (ran);
                tape.run = ran / (30.0 * 60 * 1000000);   // a side of a C-60 is half an hour
            }
            return GLib.Source.CONTINUE;
        });
    }

    private void stop_recording () { status.label = "Finishing…"; if (rec != null) rec.stop (); }

    private void start_playing () {
        var f = selected ();
        if (f == null || gst == null || (rec != null && rec.running)) return;
        if (player != null) player.stop (300);
        var p = new Run ();
        p.ended.connect ((code) => { if (player == p) { play.label = "Play"; play.remove_css_class ("latched"); tape.turning = false; } });
        string uri;
        try { uri = Filename.to_uri (f); } catch (Error e) { return; }
        string[] play_argv = { gst, "-q", "playbin", "uri=" + uri };
        if (!p.start (play_argv, "voice-memos.log")) return;
        player = p;
        play.label = "Stop";
        play.add_css_class ("latched");
        tape.turning = true;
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
        var ok = CaptureDeck.deck_button ("Rename", true);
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

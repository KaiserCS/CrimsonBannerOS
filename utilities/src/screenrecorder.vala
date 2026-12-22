// SPDX-License-Identifier: GPL-3.0-or-later
// Screen Recorder: the whole screen or an area, with or without the microphone, to an MP4 in Videos/Recordings.
// It uses wf-recorder (Wayland screencopy), a separate program that sends nothing anywhere. Their messages go to ~/.config/redstaros/recorder.log.
using Utility;

int main (string[] args) {
    return Utility.run ("org.redstaros.ScreenRecorder", args, (app, sample) => new RecorderWindow (app, sample));
}

class RecorderWindow : Gtk.ApplicationWindow {
    private int mode = 0;                       // 0 the whole screen, 1 an area I select
    private Gtk.ToggleButton[] modes;
    private Gtk.CheckButton mic = new Gtk.CheckButton.with_label ("Record the microphone too");
    private CaptureDeck deck;
    private Gtk.Button go;
    private Gtk.Label time;
    private Gtk.Label status;
    private Gtk.ListBox list = new Gtk.ListBox ();
    private Gtk.Stack list_stack = new Gtk.Stack ();
    private string[] files = {};
    private Run? rec;
    private uint tick;
    private string folder = recordings_folder ();

    private static string? tool () { return on_path ("wf-recorder"); }

    private static string missing () {
        return "Recording needs wf-recorder. Install it from Software (or with 'sudo pacman -S wf-recorder'), then open Screen Recorder again.";
    }

    public RecorderWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Screen Recorder");
        set_default_size (820, 540);
        if (sample) {
            try {
                folder = DirUtils.make_tmp ("recordings-sample-XXXXXX");
                foreach (var n in new string[] { "Recording 2026-12-02 19-04-05.mp4", "Committee walkthrough.mp4", "Installer on the old laptop.mp4" })
                    FileUtils.set_contents (Path.build_filename (folder, n), string.nfill (4096 * (n.length % 9 + 4), 'x'));
            } catch (Error e) { }
        }
        var b = body ();
        Gtk.Box actions;
        b.append (header ("recorder", "Screen Recorder", out actions));
        var show = CaptureDeck.deck_button ("Show in Files");
        show.clicked.connect (() => show_folder (this, folder));
        actions.append (show);

        deck = new CaptureDeck ("Time", "0:00", "Start recording");
        go = deck.go;
        time = deck.readout;
        status = deck.status;
        go.clicked.connect (() => { if (rec != null && rec.running) stop (); else start.begin (); });
        modes = deck.add_modes ("Record", { "Whole screen", "An area" }, 0, (i) => mode = i);
        deck.add_option ("Sound", mic);
        deck.add_hint ("Saved in Videos/Recordings. While it records you can minimise this window; open it again from the taskbar to stop.");

        list.selection_mode = Gtk.SelectionMode.SINGLE;
        // the recordings as tape labels, as Voice Memos' memos are
        list.add_css_class ("cassette-labels");
        list.row_activated.connect (() => play_selected ());
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.child = list;
        list_stack.add_named (scroll, "list");
        list_stack.add_named (Crimson.empty_state ("media-record-symbolic", "No recordings yet",
            "Choose what to record, then press Start recording. Each recording is listed here."), "empty");
        deck.set_stage (list_stack);
        deck.add_take_action ("Play", play_selected);
        b.append (deck);
        child = glass_page (this, b);
        close_request.connect (() => { if (rec != null) rec.stop (); return false; });

        fill ();
        if (!sample && tool () == null) { status.label = missing (); go.sensitive = false; }
    }

    private void fill (string? select = null) {
        files = newest_files (folder, (n) => n.has_suffix (".mp4") || n.has_suffix (".mkv") || n.has_suffix (".webm"));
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
    }

    private void play_selected () {
        var r = list.get_selected_row ();
        if (r != null && r.get_index () < files.length) open_file (this, files[r.get_index ()]);
    }

    private async void start () {
        var exe = tool ();
        if (exe == null) { status.label = missing (); return; }
        var screen = screen_area ();
        Area? area = null;
        if (mode == 1) {
            var app = application;
            app.hold ();
            visible = false;
            yield pause (400);
            var temp = Path.build_filename (Environment.get_tmp_dir (), "crimson-rec-%s.png".printf (Uuid.string_random ()));
            var error = yield capture_screen (temp);
            Gdk.Pixbuf? shot = null;
            if (error == null) {
                try { shot = new Gdk.Pixbuf.from_file (temp); } catch (Error e) { error = e.message; }
            }
            FileUtils.remove (temp);
            if (shot != null) {
                var px = yield pick_area (shot);
                if (px != null) {
                    // the picture's pixels in screen coordinates (Wayland's are logical: the picture is at the output's scale)
                    double s = shot.width / (double) int.max (1, screen.x + screen.width);
                    Area a = { (int) (px.x / s), (int) (px.y / s), int.max (2, (int) (px.width / s)), int.max (2, (int) (px.height / s)) };
                    area = a;
                }
            }
            visible = true;
            present ();
            app.release ();
            if (error != null) { status.label = error; return; }
            if (area == null) { status.label = "Cancelled."; return; }
        }
        var file = Path.build_filename (folder, recording_name (new DateTime.now_local ()));
        DirUtils.create_with_parents (folder, 0755);
        string[] argv = { exe };
        foreach (var a in recorder_args (file, area, mic.active)) argv += a;
        var r = new Run ();
        r.ended.connect ((code) => finished (r, file, code));
        if (!r.start (argv, "recorder.log")) { status.label = "Couldn't start " + Path.get_basename (exe) + "."; return; }
        rec = r;
        deck.set_go_label ("Stop recording");
        deck.running = true;
        status.label = "Recording…";
        foreach (var m in modes) m.sensitive = false;
        mic.sensitive = false;
        tick = Timeout.add (250, () => {
            if (rec != null && rec.running) time.label = duration_text (get_monotonic_time () - rec.started);
            return GLib.Source.CONTINUE;
        });
    }

    private void stop () {
        status.label = "Finishing the file…";
        if (rec != null) rec.stop ();
    }

    private void finished (Run r, string file, int code) {
        if (tick != 0) { GLib.Source.remove (tick); tick = 0; }
        deck.set_go_label ("Start recording");
        deck.running = false;
        foreach (var m in modes) m.sensitive = true;
        mic.sensitive = true;
        time.label = "0:00";
        int64 size = 0;
        try { size = File.new_for_path (file).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE).get_size (); }
        catch (Error e) { }
        if (size > 0) {
            status.label = "Saved %s (%s).".printf (Path.get_basename (file), duration_text (get_monotonic_time () - r.started));
            fill (file);
            tell (application, "Recording saved", Path.get_basename (file));
        } else status.label = "The recording didn't work (exit code %d); details in ~/.config/redstaros/recorder.log.".printf (code);
    }
}

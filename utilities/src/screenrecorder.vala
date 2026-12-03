// SPDX-License-Identifier: GPL-3.0-or-later
// Screen Recorder: the whole screen or an area, with or without the microphone, to an MP4 in Videos/Recordings.
// Inside redstar-comp it uses wf-recorder (Wayland screencopy); on X11, FFmpeg's x11grab. Both are separate programs;
// neither sends anything anywhere. Their messages go to ~/.config/redstaros/recorder.log.
using Utility;

int main (string[] args) {
    return Utility.run ("org.redstaros.ScreenRecorder", args, (app, sample) => new RecorderWindow (app, sample));
}

class RecorderWindow : Gtk.ApplicationWindow {
    private Gtk.DropDown mode = choice ({ "The whole screen", "An area I select" });
    private Gtk.CheckButton mic = new Gtk.CheckButton.with_label ("Record the microphone too");
    private Gtk.Button go;
    private Gtk.Label time = new Gtk.Label ("0:00");
    private Gtk.Label status = status_line ();
    private Gtk.Box after = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    private Run? rec;
    private string? last;
    private uint tick;

    private static string? tool () { return on_path (in_redstar_comp () ? "wf-recorder" : "ffmpeg"); }

    private static string missing () {
        return in_redstar_comp ()
            ? "Recording needs wf-recorder. Install it from Software (or with 'sudo pacman -S wf-recorder'), then open Screen Recorder again."
            : "Recording needs ffmpeg. Install it from Software (or with 'sudo pacman -S ffmpeg'), then open Screen Recorder again.";
    }

    public RecorderWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Screen Recorder");
        set_default_size (500, 420);
        var b = body ();
        b.spacing = 12;
        Gtk.Box actions;
        b.append (header ("recorder", "Screen Recorder", out actions));
        var show = Crimson.pill ("Show in Files");
        show.clicked.connect (() => show_folder (this, recordings_folder ()));
        actions.append (show);
        b.append (form_row ("Record", mode));
        b.append (mic);

        // the big key and the running time on the deck's display, as in Voice Memos
        var deck = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        go = Crimson.pill ("Start recording", true);
        go.add_css_class ("large");
        go.valign = Gtk.Align.CENTER;
        go.clicked.connect (() => { if (rec != null && rec.running) stop (); else start.begin (); });
        deck.append (go);
        var lcd = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        lcd.add_css_class ("lcd");
        lcd.hexpand = true;
        time.add_css_class ("lcd-digits");
        time.xalign = 1;
        lcd.append (time);
        deck.append (lcd);
        b.append (deck);
        b.append (status);
        var play = Crimson.pill ("Play");
        play.clicked.connect (() => { if (last != null) open_file (this, last); });
        after.append (play);
        after.visible = false;
        b.append (after);
        child = b;
        close_request.connect (() => { if (rec != null) rec.stop (); return false; });

        var exe = tool ();
        if (sample) status.label = "Saved in Videos/Recordings with wf-recorder.";
        else if (exe == null) { status.label = missing (); go.sensitive = false; }
        else status.label = "Saved in Videos/Recordings with %s.".printf (Path.get_basename (exe));
    }

    private async void start () {
        var exe = tool ();
        if (exe == null) { status.label = missing (); return; }
        bool wayland = in_redstar_comp ();
        var screen = screen_area ();
        Area? area = null;
        if (mode.selected == 1) {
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
                    double s = wayland ? shot.width / (double) int.max (1, screen.x + screen.width) : 1;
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
        var file = Path.build_filename (recordings_folder (), recording_name (new DateTime.now_local ()));
        DirUtils.create_with_parents (recordings_folder (), 0755);
        string[] argv = { exe };
        foreach (var a in recorder_args (wayland, file, area, screen, mic.active, Environment.get_variable ("DISPLAY") ?? ":0")) argv += a;
        var r = new Run ();
        r.ended.connect ((code) => finished (r, file, code));
        if (!r.start (argv, "recorder.log")) { status.label = "Couldn't start " + Path.get_basename (exe) + "."; return; }
        rec = r;
        go.label = "STOP RECORDING";
        status.label = "Recording… this window can be minimised; open it again from the taskbar to stop.";
        after.visible = false;
        mode.sensitive = false;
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
        go.label = "START RECORDING";
        mode.sensitive = true;
        mic.sensitive = true;
        time.label = "0:00";
        int64 size = 0;
        try { size = File.new_for_path (file).query_info (FileAttribute.STANDARD_SIZE, FileQueryInfoFlags.NONE).get_size (); }
        catch (Error e) { }
        if (size > 0) {
            last = file;
            status.label = "Saved %s (%s).".printf (Path.get_basename (file), duration_text (get_monotonic_time () - r.started));
            after.visible = true;
            tell (application, "Recording saved", Path.get_basename (file));
        } else status.label = "The recording didn't work (exit code %d); details in ~/.config/redstaros/recorder.log.".printf (code);
    }
}

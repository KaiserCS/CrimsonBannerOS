// SPDX-License-Identifier: GPL-3.0-or-later
// Camera: pictures and videos from a webcam (Video4Linux, /dev/video*) through FFmpeg, a picture of what it sees
// about once a second, a timer for pictures, and the latest photos. Photos go to Pictures, videos to Videos.
using Utility;

int main (string[] args) {
    return Utility.run ("org.redstaros.Camera", args, (app, sample) => new CameraWindow (app, sample));
}

class CameraWindow : Gtk.ApplicationWindow {
    private string? ffmpeg = on_path ("ffmpeg");
    private string[] devices = {};
    private Gtk.DropDown device;
    private Gtk.DropDown timer = choice ({ "Off", "3 s", "10 s" }, 90);
    private Gtk.Picture view = new Gtk.Picture ();
    private Gtk.Box unavailable = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    private Gtk.Label countdown = new Gtk.Label ("");
    private Gtk.Box badge = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    private Gtk.Label rec_time = new Gtk.Label ("00:00");
    private Gtk.Button shoot;
    private Gtk.ToggleButton live = new Gtk.ToggleButton.with_label ("Live preview");
    private Gtk.ToggleButton record = new Gtk.ToggleButton.with_label ("Record video");
    private Gtk.Label status = status_line ();
    private Gtk.Box strip = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    private Gtk.Label strip_empty;
    private string frame = Path.build_filename (Environment.get_tmp_dir (), "crimson-camera-%s.jpg".printf (Uuid.string_random ()));
    private uint preview_timer;
    private bool busy;
    private Subprocess? recorder;
    private int64 rec_start;
    private uint rec_timer;
    private string pictures = user_folder (UserDirectory.PICTURES, "Pictures");
    private bool sample;

    public CameraWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Camera");
        set_default_size (720, 720);
        this.sample = sample;
        if (sample) devices = new string[] { "/dev/video0" };
        else devices = camera_devices ();
        string[] names = devices;
        if (names.length == 0) names = new string[] { "No camera" };
        device = choice (names, 170);
        device.tooltip_text = "Camera";

        var b = body ();
        Gtk.Box actions;
        b.append (header ("camera", "Camera", out actions));
        actions.append (device);
        var tl = Crimson.muted ("Timer");
        tl.add_css_class ("caption");
        tl.margin_start = 6;
        actions.append (tl);
        actions.append (timer);

        // the picture, and over it: what's wrong, the countdown, the recording badge
        var frame_box = new Gtk.Overlay ();
        frame_box.add_css_class ("camera-frame");
        frame_box.overflow = Gtk.Overflow.HIDDEN;
        frame_box.vexpand = true;
        frame_box.margin_top = 10;
        frame_box.margin_bottom = 10;
        view.content_fit = Gtk.ContentFit.CONTAIN;
        frame_box.child = view;
        unavailable.halign = Gtk.Align.CENTER;
        unavailable.valign = Gtk.Align.CENTER;
        unavailable.visible = false;
        frame_box.add_overlay (unavailable);
        countdown.add_css_class ("countdown");
        countdown.visible = false;
        frame_box.add_overlay (countdown);
        badge.add_css_class ("rec-badge");
        badge.halign = Gtk.Align.START;
        badge.valign = Gtk.Align.START;
        badge.margin_start = 12; badge.margin_top = 12;
        var dot = new Gtk.Label ("●");
        dot.add_css_class ("rec-dot");
        badge.append (dot);
        badge.append (rec_time);
        badge.visible = false;
        frame_box.add_overlay (badge);
        b.append (frame_box);

        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        shoot = Crimson.pill ("Take a picture", true);
        shoot.add_css_class ("large");
        shoot.clicked.connect (() => take.begin ());
        live.toggled.connect (on_live);
        record.toggled.connect (() => { if (record.active) start_recording (); else stop_recording (); });
        row.append (shoot); row.append (live); row.append (record);
        b.append (row);
        status.margin_top = 8;
        b.append (status);

        var k = Crimson.kicker ("Recent photos");
        k.margin_top = 14;
        k.margin_bottom = 6;
        b.append (k);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.height_request = 96;
        var holder = new Gtk.Overlay ();
        holder.child = strip;
        strip_empty = Crimson.muted ("Pictures you take are saved in Pictures and shown here.");
        strip_empty.add_css_class ("caption");
        strip_empty.valign = Gtk.Align.CENTER;
        holder.add_overlay (strip_empty);
        scroll.child = holder;
        b.append (scroll);
        child = b;
        close_request.connect (() => { cleanup (); return false; });

        if (sample) {
            view.paintable = Gdk.Texture.for_pixbuf (sample_picture (1280, 720, 0.55));
            status.label = "Camera ready.";
            fill_strip_sample ();
            return;
        }
        if (ffmpeg == null)
            set_unavailable ("The camera needs FFmpeg", "Install the ffmpeg package from Software (or run 'sudo pacman -S ffmpeg'), then open Camera again.");
        else if (devices.length == 0)
            set_unavailable ("No camera found", "Plug in a webcam, or check that the built-in one is switched on, then open Camera again.");
        else status.label = "Camera ready.";
        fill_strip ();
    }

    private void set_unavailable (string title, string text) {
        var img = new Gtk.Image.from_icon_name ("camera-web-symbolic");
        img.pixel_size = 40;
        unavailable.append (img);
        var t = new Gtk.Label (title);
        t.add_css_class ("title");
        unavailable.append (t);
        var c = new Gtk.Label (text);
        c.add_css_class ("caption");
        c.wrap = true;
        c.justify = Gtk.Justification.CENTER;
        c.max_width_chars = 46;
        unavailable.append (c);
        unavailable.visible = true;
        status.label = "";
        shoot.sensitive = false;
        live.sensitive = false;
        record.sensitive = false;
        device.sensitive = false;
    }

    private string? current_device () {
        return device.selected < devices.length ? devices[device.selected] : null;
    }

    // ── recent photos ──

    private void fill_strip () {
        Gtk.Widget? c;
        while ((c = strip.get_first_child ()) != null) strip.remove (c);
        var found = new GenericArray<string> ();
        try {
            var d = Dir.open (pictures);
            string? n;
            while ((n = d.read_name ()) != null) if (is_camera_photo (n)) found.add (Path.build_filename (pictures, n));
        } catch (Error e) { }
        found.sort ((a, b) => (int) (mtime (b) - mtime (a)).clamp (-1, 1));
        int shown = 0;
        for (int i = 0; i < found.length && shown < 12; i++) {
            Gdk.Pixbuf? pb = null;
            try { pb = new Gdk.Pixbuf.from_file_at_scale (found[i], 240, 168, true); } catch (Error e) { continue; }
            add_thumb (pb, found[i]);
            shown++;
        }
        strip_empty.visible = shown == 0;
    }

    private void fill_strip_sample () {
        double[] hues = { 0.55, 0.08, 0.32 };
        foreach (var h in hues) add_thumb (sample_picture (240, 168, h), null);
        strip_empty.visible = false;
    }

    private void add_thumb (Gdk.Pixbuf pb, string? file) {
        var pic = new Gtk.Picture.for_paintable (Gdk.Texture.for_pixbuf (pb));
        pic.content_fit = Gtk.ContentFit.COVER;
        pic.width_request = 120;
        pic.height_request = 84;
        var btn = new Gtk.Button ();
        btn.add_css_class ("thumb");
        btn.overflow = Gtk.Overflow.HIDDEN;
        btn.child = pic;
        if (file != null) {
            btn.tooltip_text = Path.get_basename (file);
            btn.clicked.connect (() => open_file (this, file));
        }
        strip.append (btn);
    }

    private static int64 mtime (string f) {
        try { return File.new_for_path (f).query_info (FileAttribute.TIME_MODIFIED, FileQueryInfoFlags.NONE).get_modification_date_time ().to_unix (); }
        catch (Error e) { return 0; }
    }

    // ── pictures ──

    private async bool capture (string file) {
        var dev = current_device ();
        if (ffmpeg == null || dev == null) return false;
        string[] argv = { ffmpeg };
        foreach (var a in photo_args (dev, file)) argv += a;
        string said;
        int code = yield run_to_end (argv, 8, out said);
        if (code != 0) {
            status.label = "The camera didn't take the picture: " + (said.length > 0 ? said : "FFmpeg stopped without saying why.");
            return false;
        }
        return FileUtils.test (file, FileTest.EXISTS);
    }

    private void show_file (string file) {
        try { view.paintable = Gdk.Texture.from_filename (file); } catch (Error e) { }    // half-written: keep the last
    }

    private async void grab_preview () {
        if (busy || recorder != null) return;
        busy = true;
        if (yield capture (frame)) show_file (frame);
        else live.active = false;
        busy = false;
    }

    private void on_live () {
        if (live.active) {
            grab_preview.begin ();
            preview_timer = Timeout.add (900, () => { grab_preview.begin (); return GLib.Source.CONTINUE; });
        } else if (preview_timer != 0) { GLib.Source.remove (preview_timer); preview_timer = 0; }
    }

    private async void take () {
        if (busy || recorder != null || sample) return;
        busy = true;
        shoot.sensitive = false;
        uint[] waits = { 0, 3, 10 };
        for (uint i = waits[timer.selected]; i > 0; i--) {
            countdown.label = i.to_string ();
            countdown.visible = true;
            yield pause (1000);
        }
        countdown.visible = false;
        DirUtils.create_with_parents (pictures, 0755);
        var file = Path.build_filename (pictures, photo_name (new DateTime.now_local ()));
        if (yield capture (file)) {
            show_file (file);
            status.label = "Saved " + file;
            tell (application, "Camera", "Picture saved: " + Path.get_basename (file));
            fill_strip ();
        }
        busy = false;
        shoot.sensitive = true;
    }

    // ── videos ──

    private void start_recording () {
        var dev = current_device ();
        if (ffmpeg == null || dev == null) { record.active = false; return; }
        live.active = false;
        var videos = user_folder (UserDirectory.VIDEOS, "Videos");
        DirUtils.create_with_parents (videos, 0755);
        var file = Path.build_filename (videos, video_name (new DateTime.now_local ()));
        string[] argv = { ffmpeg };
        foreach (var a in video_args (dev, file)) argv += a;
        try {
            recorder = new Subprocess.newv (argv, SubprocessFlags.STDIN_PIPE | SubprocessFlags.STDOUT_SILENCE | SubprocessFlags.STDERR_SILENCE);
        } catch (Error e) {
            status.label = "Recording didn't start: " + e.message;
            record.active = false;
            return;
        }
        status.label = "Recording to " + file;
        rec_start = get_monotonic_time ();
        rec_time.label = "00:00";
        badge.visible = true;
        rec_timer = Timeout.add_seconds (1, () => {
            int64 s = (get_monotonic_time () - rec_start) / 1000000;
            rec_time.label = "%02lld:%02lld".printf (s / 60, s % 60);
            return GLib.Source.CONTINUE;
        });
    }

    private void stop_recording () {
        var p = recorder;
        recorder = null;
        if (rec_timer != 0) { GLib.Source.remove (rec_timer); rec_timer = 0; }
        badge.visible = false;
        if (p == null) return;
        try {
            // FFmpeg finishes the file properly on 'q'
            p.get_stdin_pipe ().write ("q".data);
            p.get_stdin_pipe ().close ();
        } catch (Error e) { p.force_exit (); }
        bool done = false;
        p.wait_async.begin (null, (o, r) => { try { p.wait_async.end (r); } catch (Error e) { } done = true; });
        Timeout.add_seconds (4, () => { if (!done) p.force_exit (); return GLib.Source.REMOVE; });
        status.label = "Recording saved in Videos.";
        tell (application, "Camera", "Video saved in Videos");
    }

    private void cleanup () {
        if (preview_timer != 0) { GLib.Source.remove (preview_timer); preview_timer = 0; }
        stop_recording ();
        FileUtils.remove (frame);
    }
}

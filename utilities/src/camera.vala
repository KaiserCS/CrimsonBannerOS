// SPDX-License-Identifier: GPL-3.0-or-later
// Camera: pictures and videos from a webcam (Video4Linux, /dev/video*) through FFmpeg, a picture of what it sees
// about once a second, a timer for pictures, and the latest photos. Photos go to Pictures, videos to Videos.
using Utility;

int main (string[] args) {
    return Utility.run ("org.redstaros.Camera", args, (app, sample) => new CameraWindow (app, sample));
}

class CameraWindow : Gtk.ApplicationWindow {
    private string? ffmpeg = on_path ("ffmpeg");
    private string? facetime_setup = on_path ("crimson-facetime-camera");
    private string[] devices = {};
    private Gtk.DropDown device;
    private Gtk.DropDown timer = choice ({ "Off", "3 s", "10 s" }, 90);
    private Gtk.Picture view = new Gtk.Picture ();
    private Gtk.Box unavailable = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    private Gtk.DrawingArea marks;
    private Gtk.Label countdown = new Gtk.Label ("");
    private Gtk.Box badge = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    private Gtk.Label rec_time = new Gtk.Label ("0:00");
    private CaptureDeck deck;
    private Gtk.Button shoot;
    private Gtk.ToggleButton[] modes;
    private bool video_mode;
    private Gtk.CheckButton live = new Gtk.CheckButton.with_label ("Live preview");
    private Gtk.Box timer_option;
    private Gtk.Label status;
    private RecentStrip strip;
    private string frame = Path.build_filename (Environment.get_tmp_dir (), "crimson-camera-%s.jpg".printf (Uuid.string_random ()));
    private uint preview_timer;
    private bool busy;
    private Subprocess? recorder;
    private int64 rec_start;
    private uint rec_timer;
    private string pictures = user_folder (UserDirectory.PICTURES, "Pictures");
    private bool sample;
    private bool setting_up;

    public CameraWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Camera");
        set_default_size (880, 640);
        this.sample = sample;
        if (sample) devices = new string[] { "/dev/video0" };
        else devices = camera_devices ();
        string[] names = {};
        foreach (var d in devices) names += camera_name (d);
        if (sample) names = new string[] { "Integrated Camera" };
        if (names.length == 0) names = new string[] { "No camera" };
        device = choice (names, 170);

        var b = body ();
        Gtk.Box actions;
        b.append (header ("camera", "Camera", out actions));
        var show = CaptureDeck.deck_button ("Show in Files");
        show.clicked.connect (() => show_folder (this, video_mode ? user_folder (UserDirectory.VIDEOS, "Videos") : pictures));
        actions.append (show);

        deck = new CaptureDeck ("Time", "0:00", "Take picture");
        shoot = deck.go;
        status = deck.status;
        shoot.clicked.connect (() => {
            if (!video_mode) take.begin ();
            else if (recorder != null) stop_recording ();
            else start_recording ();
        });
        modes = deck.add_modes ("Capture", { "Photo", "Video" }, 0, (i) => {
            video_mode = i == 1;
            deck.set_go_label (video_mode ? "Start recording" : "Take picture");
            if (timer_option != null) timer_option.visible = !video_mode;
        });
        // a camera body (DESIGN.md, "Deck keys"): the deck's keys and glass, and the viewfinder in a metal bezel
        deck.add_option ("Camera", device);
        timer_option = deck.add_option ("Timer", timer);
        live.toggled.connect (on_live);
        deck.add_option (null, live);
        deck.add_hint ("Photos are saved in Pictures, videos in Videos.");

        // the picture, and over it: what's wrong, the countdown, the recording badge
        var frame_box = new Gtk.Overlay ();
        frame_box.add_css_class ("camera-frame");
        frame_box.overflow = Gtk.Overflow.HIDDEN;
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
        // the viewfinder's marks over the picture: corner brackets and the focus circle
        marks = new Gtk.DrawingArea ();
        marks.can_target = false;
        marks.set_draw_func (draw_marks);
        frame_box.add_overlay (marks);
        var bezel = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        bezel.add_css_class ("camera-bezel");
        frame_box.vexpand = true;
        bezel.append (frame_box);
        deck.set_stage (bezel, false);
        strip = deck.add_recent ("Recent photos", "Pictures you take are saved in Pictures and shown here.");
        strip.picked.connect ((f) => open_file (this, f));
        b.append (deck);
        child = glass_page (this, b);
        close_request.connect (() => {
            // closing would cut pacman off in the middle of an installation
            if (setting_up) { status.label = "The camera is still being set up. Camera can be closed when it's done."; return true; }
            cleanup ();
            return false;
        });

        if (sample) {
            view.paintable = Gdk.Texture.for_pixbuf (sample_picture (1280, 720, 0.55));
            status.label = "Camera ready.";
            foreach (var h in new double[] { 0.55, 0.08, 0.32 }) strip.add (sample_picture (240, 160, h), null);
            return;
        }
        if (ffmpeg == null)
            set_unavailable ("The camera needs FFmpeg", "Install the ffmpeg package from Software (or run 'sudo pacman -S ffmpeg'), then open Camera again.");
        else if (devices.length == 0 && facetime_setup != null && has_facetime_camera ())
            offer_facetime ();
        else if (devices.length == 0)
            set_unavailable ("No camera found", "Plug in a webcam, or check that the built-in one is switched on, then open Camera again.");
        else status.label = "Camera ready.";
        fill_strip ();
    }

    // corner brackets a twelfth of the way in and a small circle at the centre, in white over the picture
    private static void draw_marks (Gtk.DrawingArea area, Cairo.Context cr, int w, int h) {
        if (w < 80 || h < 60) return;
        double inset = double.min (w, h) / 12.0, arm = double.min (w, h) / 14.0;
        cr.set_line_width (2);
        cr.set_line_cap (Cairo.LineCap.ROUND);
        cr.set_source_rgba (1, 1, 1, 0.7);
        double[] xs = { inset, w - inset }, ys = { inset, h - inset };
        foreach (var x in xs) foreach (var y in ys) {
            double dx = x < w / 2 ? arm : -arm, dy = y < h / 2 ? arm : -arm;
            cr.move_to (x, y + dy); cr.line_to (x, y); cr.line_to (x + dx, y);
        }
        cr.stroke ();
        cr.set_line_width (1.5);
        cr.arc (w / 2.0, h / 2.0, arm * 0.6, 0, 2 * Math.PI);
        cr.stroke ();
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
        marks.visible = false;    // its circle would cross the words
        status.label = "";
        shoot.sensitive = false;
        live.sensitive = false;
        foreach (var m in modes) m.sensitive = false;
        device.sensitive = false;
    }

    /// A Mac whose camera needs the driver that isn't part of Linux: what setting it up does, and a button for it.
    private void offer_facetime () {
        set_unavailable ("This Mac's camera needs a driver",
            "Setting it up installs the system's updates and a driver made by volunteers, then downloads the camera's firmware (18 MB) from Apple. The firmware isn't free software. The driver is experimental: save your work first.");
        var set_up = Crimson.pill ("Set up camera");
        set_up.add_css_class ("accent");
        set_up.halign = Gtk.Align.CENTER;
        set_up.margin_top = 6;
        set_up.clicked.connect (() => set_up_facetime.begin (set_up));
        unavailable.append (set_up);
    }

    private async void set_up_facetime (Gtk.Button button) {
        button.sensitive = false;
        setting_up = true;
        status.label = "Setting up the camera… you'll be asked for the administrator password. This can take a while.";
        string said;
        int code = yield run_to_end ({ "pkexec", facetime_setup, "enable" }, 3 * 3600, out said);
        setting_up = false;
        if (code == 0) status.label = "The camera is ready. Close Camera and open it again.";
        else if (code == 3) status.label = "The camera is set up. Restart the computer to use it.";
        else {
            var lines = said.split ("\n");
            status.label = "The camera wasn't set up: " + (said.length > 0 ? lines[lines.length - 1] : "it stopped without saying why.");
            button.sensitive = true;
        }
    }

    private string? current_device () {
        return device.selected < devices.length ? devices[device.selected] : null;
    }

    // ── recent photos ──

    private void fill_strip () {
        strip.fill (pictures, (n) => is_camera_photo (n));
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
            deck.readout.label = "0:%02u".printf (i);
            countdown.visible = true;
            yield pause (1000);
        }
        countdown.visible = false;
        deck.readout.label = "0:00";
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
        if (ffmpeg == null || dev == null) return;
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
            return;
        }
        status.label = "Recording to " + file;
        rec_start = get_monotonic_time ();
        rec_time.label = deck.readout.label = "0:00";
        badge.visible = true;
        deck.set_go_label ("Stop recording");
        deck.running = true;
        foreach (var m in modes) m.sensitive = false;
        rec_timer = Timeout.add (250, () => {
            rec_time.label = deck.readout.label = duration_text (get_monotonic_time () - rec_start);
            return GLib.Source.CONTINUE;
        });
    }

    private void stop_recording () {
        var p = recorder;
        recorder = null;
        if (rec_timer != 0) { GLib.Source.remove (rec_timer); rec_timer = 0; }
        badge.visible = false;
        if (p == null) return;
        deck.set_go_label ("Start recording");
        deck.running = false;
        deck.readout.label = "0:00";
        foreach (var m in modes) m.sensitive = true;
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

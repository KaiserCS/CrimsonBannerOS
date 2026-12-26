// SPDX-License-Identifier: GPL-3.0-or-later
// Screenshot: the whole screen or an area, now or after a few seconds; saved in Pictures/Screenshots, then copied,
// saved elsewhere or opened. (Print and Shift+Print, the shell's shortcuts, take one straight away.)
//   crimson-screenshot --area    no window: an area to drag over, saved and copied (Super+Shift+S)
using Utility;

int main (string[] args) {
    if ("--area" in args) return area_only ();
    return Utility.run ("org.redstaros.Screenshot", args, (app, sample) => new ShotWindow (app, sample));
}

/// Super+Shift+S. One at a time: asked again while an area is being chosen, it changes nothing.
int area_only () {
    var app = new Gtk.Application ("org.redstaros.Screenshot.Area", ApplicationFlags.DEFAULT_FLAGS);
    bool started = false;
    int status = 0;
    app.activate.connect (() => {
        if (started) return;
        started = true;
        app.hold ();
        take_area.begin ((o, r) => {
            string? target;
            var error = take_area.end (r, out target);
            if (error == null) {
                play_shutter ();
                if (!copy_file (target)) warning ("wl-copy isn't installed: the picture is only saved");
            } else if (error != CANCELLED) {
                status = 1;
                // Screenshot's window says what's missing, or lets them try again
                warning ("%s", error);
                try { new Subprocess.newv ({ "crimson-screenshot" }, SubprocessFlags.NONE); } catch (Error e) { }
            }
            app.release ();
        });
    });
    app.run (null);
    return status;
}

const string CANCELLED = "Cancelled.";

/// The screen, an area of it chosen, saved in Pictures/Screenshots: null, or what went wrong.
async string? take_area (out string target) {
    target = Path.build_filename (screenshots_folder (), screenshot_name (new DateTime.now_local ()));
    var temp = Path.build_filename (Environment.get_tmp_dir (), "crimson-shot-%s.png".printf (Uuid.string_random ()));
    var error = yield capture_screen (temp);
    if (error == null) {
        Gdk.Pixbuf? whole = null;
        try { whole = new Gdk.Pixbuf.from_file (temp); } catch (Error e) { error = "Couldn't read the picture: " + e.message; }
        if (whole != null) {
            var r = yield pick_area (whole);
            if (r == null) error = CANCELLED;
            else {
                try {
                    DirUtils.create_with_parents (screenshots_folder (), 0755);
                    new Gdk.Pixbuf.subpixbuf ((Gdk.Pixbuf) whole, r.x, r.y, r.width, r.height).savev (target, "png", null, null);
                } catch (Error e) { error = "Couldn't cut out the area: " + e.message; }
            }
        }
    }
    FileUtils.remove (temp);
    return error;
}

/// The camera sound: the shell's, in its sound theme; else freedesktop's "screen-capture" through canberra-gtk-play.
void play_shutter () {
    if (shell_call ("PlaySound", new Variant ("(s)", "camera"))) return;
    var play = on_path ("canberra-gtk-play");
    if (play == null) return;
    try { new Subprocess.newv ({ play, "-i", "screen-capture" }, SubprocessFlags.STDOUT_SILENCE | SubprocessFlags.STDERR_SILENCE); }
    catch (Error e) { }
}

/// A picture on the clipboard with wl-copy, which stays to serve it after we close; false without it.
bool copy_file (string file) {
    var wl = on_path ("wl-copy");
    if (wl == null) return false;
    try {
        new Subprocess.newv ({ "/bin/sh", "-c", "exec \"$0\" -t image/png < \"$1\" >/dev/null 2>&1", wl, file },
                             SubprocessFlags.STDOUT_SILENCE | SubprocessFlags.STDERR_SILENCE);
        return true;
    } catch (Error e) { return false; }
}

class ShotWindow : Gtk.ApplicationWindow {
    private int mode = 0;                       // 0 the whole screen, 1 an area I select
    private Gtk.DropDown delay = choice ({ "Now", "In 3 seconds", "In 5 seconds", "In 10 seconds" });
    private CaptureDeck deck;
    private Gtk.Label status;
    private Gtk.Picture preview = new Gtk.Picture ();
    private Gtk.Stack shown = new Gtk.Stack ();
    private RecentStrip recent;
    private Gtk.Button take;
    private string? file;

    public ShotWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Screenshot");
        set_default_size (820, 580);
        var b = body ();
        Gtk.Box actions;
        b.append (header ("screenshot", "Screenshot", out actions));
        var show = CaptureDeck.deck_button ("Show in Files");
        show.clicked.connect (() => show_folder (this, screenshots_folder ()));
        actions.append (show);

        deck = new CaptureDeck ("Size", "--", "Take screenshot");
        status = deck.status;
        take = deck.go;
        take.clicked.connect (() => shoot.begin ());
        deck.add_modes ("Take", { "Whole screen", "An area" }, 0, (i) => mode = i);
        deck.add_option ("When", delay);
        deck.add_hint ("Saved in Pictures/Screenshots.");
        deck.add_hint ("Print takes the whole screen at once, Shift+Print the active window, Super+Shift+S an area.");

        preview.content_fit = Gtk.ContentFit.CONTAIN;
        preview.margin_start = 12; preview.margin_end = 12; preview.margin_top = 12; preview.margin_bottom = 12;
        shown.add_named (Crimson.empty_state ("camera-photo-symbolic", "No screenshot yet",
            "Choose what to take and when, then press Take screenshot."), "empty");
        shown.add_named (preview, "picture");
        deck.set_stage (shown);
        deck.add_take_action ("Copy", copy_picture);
        deck.add_take_action ("Save as…", save_as);
        deck.add_take_action ("Open", () => { if (file != null) open_file (this, file); });
        recent = deck.add_recent ("Recent", "Screenshots you take are shown here.");
        recent.picked.connect ((f) => show_take (f, false));
        b.append (deck);
        child = glass_page (this, b);

        if (sample) {
            var pb = sample_picture (1280, 800, 0.6);
            preview.paintable = Gdk.Texture.for_pixbuf (pb);
            shown.visible_child_name = "picture";
            deck.readout.label = "1280×800";
            status.label = "Saved as Screenshot 2026-12-02 19-30-12.png.";
            deck.take_actions_shown = true;
            foreach (var h in new double[] { 0.6, 0.08, 0.32, 0.75 }) recent.add (sample_picture (240, 150, h), null);
        } else {
            shown.visible_child_name = "empty";
            if (screenshot_command ("x.png", null, on_path) == null) status.label = screenshot_missing ();
            fill_recent ();
        }
    }

    private void fill_recent () {
        recent.fill (screenshots_folder (), (n) => n.has_suffix (".png"));
    }

    /// Puts a screenshot on the stage, and makes it the one Copy, Save as and Open act on.
    private void show_take (string f, bool fresh) {
        Gdk.Texture? t = null;
        try { t = Gdk.Texture.from_filename (f); } catch (Error e) { status.label = "Couldn't open %s.".printf (Path.get_basename (f)); return; }
        file = f;
        preview.paintable = t;
        shown.visible_child_name = "picture";
        deck.readout.label = "%d×%d".printf (t.width, t.height);
        deck.take_actions_shown = true;
        var name = Path.get_basename (f);
        status.label = fresh ? "Saved as %s.".printf (name) : name;
    }

    private async void shoot () {
        uint[] waits = { 0, 3, 5, 10 };
        uint wait = waits[delay.selected];
        bool area = mode == 1;
        var target = Path.build_filename (screenshots_folder (), screenshot_name (new DateTime.now_local ()));
        var app = application;
        app.hold ();
        take.sensitive = false;
        visible = false;
        yield pause (450 + wait * 1000);                 // this window out of the picture by then
        var error = area ? yield take_area (out target) : yield capture_screen (target);
        visible = true;
        present ();
        take.sensitive = true;
        app.release ();
        if (error != null) { status.label = error; return; }
        play_shutter ();
        show_take (target, true);
        fill_recent ();
    }

    /// The picture on the clipboard: wl-copy, which stays to serve it after we close.
    private void copy_picture () {
        if (file == null) return;
        if (copy_file (file)) { status.label = "Copied to the clipboard."; return; }
        // without it: GTK's own clipboard, which lasts while Screenshot is open
        try {
            get_clipboard ().set_texture (Gdk.Texture.from_filename (file));
            status.label = "Copied to the clipboard (while Screenshot stays open; wl-clipboard keeps it after).";
        } catch (Error e) { status.label = "Couldn't copy it: " + e.message; }
    }

    private void save_as () {
        if (file == null) return;
        var from = file;
        var d = new Gtk.FileDialog ();
        d.title = "Save the screenshot";
        d.initial_name = Path.get_basename (from);
        d.save.begin (this, null, (o, r) => {
            try {
                var to = d.save.end (r);
                if (to == null) return;
                File.new_for_path (from).copy (to, FileCopyFlags.OVERWRITE);
                status.label = "Saved as " + (to.get_path () ?? to.get_uri ());
            } catch (Error e) {
                if (!(e is Gtk.DialogError)) status.label = "Couldn't save: " + e.message;
            }
        });
    }
}

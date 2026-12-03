// SPDX-License-Identifier: GPL-3.0-or-later
// Screenshot: the whole screen or an area, now or after a few seconds; saved in Pictures/Screenshots, then copied,
// saved elsewhere or opened. (Print and Shift+Print, the shell's shortcuts, take one straight away.)
using Utility;

int main (string[] args) {
    return Utility.run ("org.redstaros.Screenshot", args, (app, sample) => new ShotWindow (app, sample));
}

class ShotWindow : Gtk.ApplicationWindow {
    private Gtk.DropDown mode = choice ({ "The whole screen", "An area I select" });
    private Gtk.DropDown delay = choice ({ "Now", "In 3 seconds", "In 5 seconds", "In 10 seconds" });
    private Gtk.Label status = status_line ();
    private Gtk.Box after = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    private Gtk.Picture preview = new Gtk.Picture ();
    private Gtk.Stack shown = new Gtk.Stack ();
    private Gtk.Button take;
    private string? file;

    public ShotWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Screenshot");
        set_default_size (720, 560);
        var b = body ();
        Gtk.Box actions;
        b.append (header ("screenshot", "Screenshot", out actions));
        var show = Crimson.pill ("Show in Files");
        show.clicked.connect (() => show_folder (this, screenshots_folder ()));
        actions.append (show);

        var top = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        top.append (form_row ("Take", mode));
        top.append (form_row ("When", delay));
        take = Crimson.pill ("Take screenshot", true);
        take.halign = Gtk.Align.START;
        take.clicked.connect (() => shoot.begin ());
        top.append (take);
        top.append (status);
        var copy = Crimson.pill ("Copy");
        copy.clicked.connect (copy_picture);
        var save = Crimson.pill ("Save as…");
        save.clicked.connect (save_as);
        var open = Crimson.pill ("Open");
        open.clicked.connect (() => { if (file != null) open_file (this, file); });
        after.append (copy); after.append (save); after.append (open);
        after.visible = false;
        top.append (after);
        b.append (top);

        var panel = Crimson.panel ();
        panel.margin_top = 14;
        panel.vexpand = true;
        panel.overflow = Gtk.Overflow.HIDDEN;
        preview.content_fit = Gtk.ContentFit.CONTAIN;
        preview.vexpand = true;
        shown.add_named (Crimson.empty_state ("camera-photo-symbolic", "No screenshot yet",
            "Choose what to take and when, then press Take screenshot. It's saved in Pictures/Screenshots."), "empty");
        shown.add_named (preview, "picture");
        shown.vexpand = true;
        panel.append (shown);
        b.append (panel);
        var hint = Crimson.muted ("Print takes the whole screen at once, Shift+Print the active window.");
        hint.add_css_class ("caption");
        hint.margin_top = 10;
        b.append (hint);
        child = b;

        if (sample) {
            preview.paintable = Gdk.Texture.for_pixbuf (sample_picture (1280, 800, 0.6));
            shown.visible_child_name = "picture";
            status.label = "Saved as Screenshot 2026-12-02 19-30-12.png in Pictures/Screenshots.";
            after.visible = true;
        } else {
            shown.visible_child_name = "empty";
            if (screenshot_command ("x.png", null, in_redstar_comp (), on_path) == null) status.label = screenshot_missing (in_redstar_comp ());
        }
    }

    private async void shoot () {
        uint[] waits = { 0, 3, 5, 10 };
        uint wait = waits[delay.selected];
        bool area = mode.selected == 1;
        var target = Path.build_filename (screenshots_folder (), screenshot_name (new DateTime.now_local ()));
        var temp = Path.build_filename (Environment.get_tmp_dir (), "crimson-shot-%s.png".printf (Uuid.string_random ()));
        var app = application;
        app.hold ();
        take.sensitive = false;
        visible = false;
        yield pause (450 + wait * 1000);                 // this window out of the picture by then
        var error = yield capture_screen (area ? temp : target);
        if (error == null && area) {
            Gdk.Pixbuf? whole = null;
            try { whole = new Gdk.Pixbuf.from_file (temp); } catch (Error e) { error = "Couldn't read the picture: " + e.message; }
            if (whole != null) {
                var r = yield pick_area (whole);
                if (r == null) error = "Cancelled.";
                else {
                    try {
                        DirUtils.create_with_parents (screenshots_folder (), 0755);
                        new Gdk.Pixbuf.subpixbuf ((Gdk.Pixbuf) whole, r.x, r.y, r.width, r.height).savev (target, "png", null, null);
                    } catch (Error e) { error = "Couldn't cut out the area: " + e.message; }
                }
            }
            FileUtils.remove (temp);
        }
        visible = true;
        present ();
        take.sensitive = true;
        app.release ();
        if (error != null) { status.label = error; return; }
        file = target;
        play_shutter ();
        preview.paintable = null;
        try { preview.paintable = Gdk.Texture.from_filename (target); } catch (Error e) { }
        shown.visible_child_name = "picture";
        status.label = "Saved as %s in Pictures/Screenshots.".printf (Path.get_basename (target));
        after.visible = true;
    }

    /// The camera sound: the shell's, in its sound theme; else freedesktop's "screen-capture" through canberra-gtk-play.
    private void play_shutter () {
        if (shell_call ("PlaySound", new Variant ("(s)", "camera"))) return;
        var play = on_path ("canberra-gtk-play");
        if (play == null) return;
        try { new Subprocess.newv ({ play, "-i", "screen-capture" }, SubprocessFlags.STDOUT_SILENCE | SubprocessFlags.STDERR_SILENCE); }
        catch (Error e) { }
    }

    /// The picture on the clipboard: wl-copy inside redstar-comp, else xclip; both stay to serve it after we close.
    private void copy_picture () {
        if (file == null) return;
        string[]? argv = null;
        var wl = on_path ("wl-copy");
        var xclip = on_path ("xclip");
        if (in_redstar_comp () && wl != null) argv = new string[] { "/bin/sh", "-c", "exec \"$0\" -t image/png < \"$1\" >/dev/null 2>&1", wl, file };
        else if (xclip != null) argv = new string[] { xclip, "-selection", "clipboard", "-t", "image/png", "-i", file };
        if (argv != null) {
            try {
                new Subprocess.newv (argv, SubprocessFlags.STDOUT_SILENCE | SubprocessFlags.STDERR_SILENCE);
                status.label = "Copied to the clipboard.";
                return;
            } catch (Error e) { }
        }
        // neither: GTK's own clipboard, which lasts while Screenshot is open
        try {
            get_clipboard ().set_texture (Gdk.Texture.from_filename (file));
            status.label = "Copied to the clipboard (while Screenshot stays open; wl-clipboard or xclip keeps it after).";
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

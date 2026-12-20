// SPDX-License-Identifier: GPL-3.0-or-later

private class AccountOverview : Gtk.Box {
    private Gtk.Image photo = new Gtk.Image ();
    private Gtk.Label state = Utility.status_line ();
    private Gtk.Button choose = new Gtk.Button.with_label ("Browse photos…");
    private Gtk.FlowBox gallery = new Gtk.FlowBox ();
    private DBusConnection? bus;
    private string fallback;

    /// choices: the folder of pictures to choose from (Paths.avatars_dir in the desktop); the default picture,
    /// a new account's, is beside it as avatar.png (assets/ in the source, /usr/share/crimson-banner installed).
    public AccountOverview (DBusConnection? bus, bool sample, string login, string host, string kind, string filename, string choices) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 10);
        this.bus = bus;
        fallback = choices != "" ? Path.build_filename (Path.get_dirname (choices), "avatar.png") : "";
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 16);
        var frame = round_frame (photo, 72);
        frame.valign = Gtk.Align.START;
        frame.tooltip_text = "Profile picture";
        frame.update_property (Gtk.AccessibleProperty.LABEL, "Profile picture", -1);
        row.append (frame);
        var detail = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        var name = new Gtk.Label (login);
        name.add_css_class ("h2");
        name.xalign = 0;
        detail.append (name);
        if (host != "") device_note (detail, host);
        if (kind != "") device_note (detail, kind == "Admin" ? "Administrator" : "%s account".printf (kind));
        choose.halign = Gtk.Align.START;
        choose.sensitive = bus != null && !sample;
        choose.tooltip_text = "Use a photo from this computer";
        choose.clicked.connect (choose_photo);
        detail.append (choose);
        row.append (detail);
        append (row);

        // the pictures to choose from: the default first, then the folder's, in a row that wraps in a small window
        var heading = new Gtk.Label ("Choose a picture");
        heading.xalign = 0;
        heading.add_css_class ("dim-label");
        append (heading);
        gallery.selection_mode = Gtk.SelectionMode.NONE;
        gallery.homogeneous = true;
        gallery.halign = Gtk.Align.START;
        gallery.min_children_per_line = 4;
        gallery.max_children_per_line = 12;
        gallery.column_spacing = 6;
        gallery.row_spacing = 6;
        gallery.update_property (Gtk.AccessibleProperty.LABEL, "Pictures to choose from", -1);
        if (fallback != "" && FileUtils.test (fallback, FileTest.IS_REGULAR)) add_choice (fallback, "Default", "", sample);
        foreach (var file in pictures_in (choices)) {
            var title = file.substring (0, file.length - 4).replace ("-", " ");
            title = title.get_char (0).toupper ().to_string () + title.substring (title.index_of_nth_char (1));
            add_choice (Path.build_filename (choices, file), title, Path.build_filename (choices, file), sample);
        }
        heading.visible = gallery.get_first_child () != null;
        append (gallery);
        append (state);
        show_photo (filename);
    }

    /// The folder's PNGs by name.
    private static string[] pictures_in (string dir) {
        var names = new GenericArray<string> ();
        if (dir == "") return {};
        try {
            var d = Dir.open (dir);
            string? n;
            while ((n = d.read_name ()) != null) if (n.has_suffix (".png") && !n.has_prefix (".")) names.add (n);
        } catch (FileError e) { }
        names.sort (strcmp);
        return names.data;
    }

    /// A square picture (the desktop keeps them square) in a round frame of a size.
    private static Gtk.Widget round_frame (Gtk.Image picture, int size) {
        picture.pixel_size = size;
        var frame = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        frame.add_css_class ("settings-avatar");
        frame.overflow = Gtk.Overflow.HIDDEN;
        frame.halign = frame.valign = Gtk.Align.CENTER;
        frame.append (picture);
        return frame;
    }

    /// A picture to choose: what it shows, its name (for the tooltip and screen readers) and what the desktop is
    /// asked to use ("" for the default).
    private void add_choice (string shown, string title, string use, bool sample) {
        var picture = new Gtk.Image ();
        try { picture.paintable = Gdk.Texture.from_filename (shown); } catch (Error e) { return; }
        var key = new Gtk.Button ();
        key.add_css_class ("settings-swatch");
        key.child = round_frame (picture, 44);
        key.tooltip_text = title;
        key.update_property (Gtk.AccessibleProperty.LABEL, title + " picture", -1);
        key.sensitive = bus != null && !sample;
        key.clicked.connect (() => change_photo.begin (use));
        gallery.insert (key, -1);
    }

    private void show_photo (string filename) {
        var file = filename != "" && FileUtils.test (filename, FileTest.IS_REGULAR) ? filename : fallback;
        try { photo.paintable = file != "" ? Gdk.Texture.from_filename (file) : null; }
        catch (Error error) { photo.paintable = null; }
    }

    private void choose_photo () {
        var chooser = new Gtk.FileDialog ();
        chooser.title = "Choose a profile photo";
        var images = new Gtk.FileFilter ();
        images.name = "Images";
        images.add_pixbuf_formats ();
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (images);
        chooser.filters = filters;
        chooser.open.begin (get_root () as Gtk.Window, null, (obj, result) => {
            try {
                var path = chooser.open.end (result).get_path ();
                if (path != null) change_photo.begin (path);
                else state.label = "Choose a photo on this computer.";
            } catch (Error error) {
                if (!(error is Gtk.DialogError.DISMISSED || error is Gtk.DialogError.CANCELLED))
                    state.label = "Could not open that photo.";
            }
        });
    }

    /// path: a photo or one of the pictures, "" for the default.
    private async void change_photo (string path) {
        choose.sensitive = gallery.sensitive = false;
        try {
            var reply = yield bus.call ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell", "SetProfilePhoto",
                new Variant ("(s)", path), new VariantType ("(s)"), DBusCallFlags.NO_AUTO_START, 15000);
            show_photo (reply.get_child_value (0).get_string ());
            state.label = "Profile picture changed.";
        } catch (Error error) { state.label = "Could not save this picture. Try a different image."; }
        choose.sensitive = gallery.sensitive = true;
    }
}

private class ReleaseCheck : Gtk.Box {
    private Gtk.Button check = new Gtk.Button.with_label ("Check for a new release");
    private Gtk.Label status = Utility.status_line ();
    private DBusConnection? bus;

    public ReleaseCheck (DBusConnection? bus) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 8);
        this.bus = bus;
        check.halign = Gtk.Align.START;
        check.sensitive = bus != null;
        check.clicked.connect (() => check_release.begin ());
        append (check);
        append (status);
    }

    private async void check_release () {
        check.sensitive = false;
        status.label = "Checking for a new release…";
        try {
            var reply = yield bus.call ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell", "CheckShellUpdate",
                null, new VariantType ("(s)"), DBusCallFlags.NO_AUTO_START, 30000);
            status.label = reply.get_child_value (0).get_string ();
        } catch (Error error) {
            DBusError.strip_remote_error (error);
            status.label = "Could not check for updates. " + error.message;
        }
        check.sensitive = true;
    }
}

// SPDX-License-Identifier: GPL-3.0-or-later

private class UsersOverview : Gtk.Box {
    public UsersOverview (DBusConnection? bus, bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 10);
        if (sample) {
            device_note (this, "Casey (you)  ·  Administrator");
            device_note (this, "Robin  ·  Standard user");
        } else if (bus != null) load.begin (bus);
    }

    private async void load (DBusConnection bus) {
        var state = Utility.status_line ();
        state.label = "Reading user accounts…";
        append (state);
        try {
            var result = yield bus.call ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell", "UserAccounts",
                null, new VariantType ("(a(ssbb))"), DBusCallFlags.NO_AUTO_START, 12000);
            var rows = result.get_child_value (0).iterator ();
            string login, name;
            bool admin, me;
            state.label = rows.n_children () == 0 ? "No user accounts were returned." : "";
            while (rows.next ("(ssbb)", out login, out name, out admin, out me))
                device_note (this, "%s%s  ·  %s\n%s".printf (name == "" ? login : name, me ? " (you)" : "",
                    admin ? "Administrator" : "Standard user", login));
        } catch (Error error) {
            state.label = "Could not list users. Check that AccountsService is running.";
        }
    }
}

private class AccountOverview : Gtk.Box {
    private Gtk.Stack avatar = new Gtk.Stack ();
    private Gtk.Picture photo = new Gtk.Picture ();
    private Gtk.Label state = Utility.status_line ();
    private Gtk.Button choose = new Gtk.Button.with_label ("Change photo…");
    private DBusConnection? bus;

    public AccountOverview (DBusConnection? bus, bool sample, string login, string host, string kind, string filename) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 10);
        this.bus = bus;
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 16);
        var placeholder = new Gtk.Image.from_icon_name ("avatar-default-symbolic");
        placeholder.pixel_size = 56;
        photo.content_fit = Gtk.ContentFit.COVER;
        photo.can_shrink = true;
        avatar.set_size_request (72, 72);
        avatar.valign = Gtk.Align.START;
        avatar.tooltip_text = "Profile photo";
        avatar.add_named (placeholder, "placeholder");
        avatar.add_named (photo, "photo");
        row.append (avatar);
        var detail = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        var name = new Gtk.Label (login);
        name.add_css_class ("h2");
        name.xalign = 0;
        detail.append (name);
        if (host != "") device_note (detail, host);
        if (kind != "") device_note (detail, kind == "Admin" ? "Administrator" : "%s account".printf (kind));
        choose.halign = Gtk.Align.START;
        choose.sensitive = bus != null && !sample;
        choose.clicked.connect (choose_photo);
        detail.append (choose);
        row.append (detail);
        append (row);
        append (state);
        show_photo (filename);
    }

    private void show_photo (string filename) {
        if (filename == "") return;
        try {
            photo.paintable = Gdk.Texture.from_filename (filename);
            avatar.visible_child_name = "photo";
        } catch (Error error) { avatar.visible_child_name = "placeholder"; }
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

    private async void change_photo (string path) {
        choose.sensitive = false;
        try {
            var reply = yield bus.call ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell", "SetProfilePhoto",
                new Variant ("(s)", path), new VariantType ("(s)"), DBusCallFlags.NO_AUTO_START, 15000);
            show_photo (reply.get_child_value (0).get_string ());
            state.label = "Profile photo changed.";
        } catch (Error error) { state.label = "Could not save this photo. Try a different image."; }
        choose.sensitive = true;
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

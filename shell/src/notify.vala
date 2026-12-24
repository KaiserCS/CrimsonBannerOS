// SPDX-License-Identifier: GPL-3.0-or-later
// Notifications in the new desktop: org.freedesktop.Notifications on the session bus (what notify-send, browsers,
// mail and chat programs use), as the C# shell's NotificationServer served it. What arrives is kept
// (Session.Notes: the sidebar lists it, the clock shows a dot) and pops up in the bottom right corner for a few
// seconds, unless Do not disturb is on. Its buttons are the program's own; clicking it opens it.
namespace Shell {

[DBus (name = "org.freedesktop.Notifications")]
public class NotifyServer : Object {
    public const uint EXPIRED = 1;
    public const uint DISMISSED = 2;
    public const uint CLOSED_BY_CALL = 3;
    private unowned Desk desk;

    public signal void notification_closed (uint id, uint reason);
    public signal void action_invoked (uint id, string action_key);

    /// The shell's own notifications' buttons (a drive's Open): what each does.
    public delegate void Act ();
    private class Reply { public Act act; public Reply (owned Act a) { act = (owned) a; } }
    private HashTable<uint, Reply> replies = new HashTable<uint, Reply> (direct_hash, direct_equal);

    /// One of the shell's own notifications, with a button that does something here.
    [DBus (visible = false)]
    public void say (string app, string title, string body, string? button = null, owned Act? act = null) {
        string[] actions = {};
        // clicking it (the toast, or its row in the sidebar) does what its button does
        if (button != null && act != null) { actions = { "default", "", "act", button }; }
        try {
            var id = notify (app, 0, "", title, body, actions, new HashTable<string, Variant> (str_hash, str_equal), -1);
            if (button != null && act != null) replies.insert (id, new Reply ((owned) act));
        } catch (Error e) { }
    }

    public NotifyServer (Desk desk) {
        this.desk = desk;
        Bus.own_name (BusType.SESSION, "org.freedesktop.Notifications", BusNameOwnerFlags.NONE, (c) => {
            try { c.register_object ("/org/freedesktop/Notifications", this); }
            catch (IOError e) { warning ("org.freedesktop.Notifications: %s", e.message); }
        }, () => message ("notifications: showing other programs' notifications"),
           () => message ("notifications: another desktop shows other programs' notifications"));
    }

    public uint notify (string app_name, uint replaces_id, string app_icon, string summary, string body,
                        string[] actions, HashTable<string, Variant> hints, int expire_timeout) throws DBusError, IOError {
        var n = new Session.Note ();
        n.id = desk.notes.take_id (replaces_id);
        n.when = new DateTime.now_local ().to_unix ();
        n.app = app_name;
        n.title = summary;
        n.text = Session.Notes.plain (body);
        n.actions = actions;
        var u = hints.lookup ("urgency");
        if (u != null && u.is_of_type (VariantType.BYTE)) n.urgency = u.get_byte ();
        var t = hints.lookup ("transient");
        if (t != null && t.is_of_type (VariantType.BOOLEAN)) n.transient = t.get_boolean ();
        var e = hints.lookup ("desktop-entry");
        if (e != null && e.is_of_type (VariantType.STRING)) n.entry = e.get_string ();
        desk.notes.add (n);
        desk.toast (n);
        var quiet = hints.lookup ("suppress-sound");
        if (quiet == null || !quiet.is_of_type (VariantType.BOOLEAN) || !quiet.get_boolean ()) desk.note_sound ();
        return n.id;
    }

    public void close_notification (uint id) throws DBusError, IOError {
        desk.notes.remove (id);
        desk.toast_gone (id);
        notification_closed (id, CLOSED_BY_CALL);
    }

    // no "body-markup": programs then send plain text, which is what is shown
    public string[] get_capabilities () throws DBusError, IOError { return { "actions", "body", "persistence" }; }

    public void get_server_information (out string name, out string vendor, out string version, out string spec_version)
        throws DBusError, IOError {
        name = "Crimson Banner";
        vendor = "Crimson Banner OS";
        version = Shell.VERSION;
        spec_version = "1.2";
    }

    /// The person chose one of its buttons, or ("default") the notification itself: the program hears it, and it goes.
    [DBus (visible = false)]
    public void invoke (Session.Note n, string key) {
        action_invoked (n.id, key);
        var r = replies.lookup (n.id);
        if (r != null) r.act ();
        gone (n, DISMISSED);
    }

    [DBus (visible = false)]
    public void gone (Session.Note n, uint reason) {
        replies.remove (n.id);
        desk.notes.remove (n.id);
        desk.toast_gone (n.id);
        notification_closed (n.id, reason);
    }
}

/// The pop-up: the newest notification, for six seconds (an urgent one stays until it's dealt with).
public class Toast : Gtk.Window {
    private const string TITLE = "Crimson Banner notification";
    private const int WIDTH = 360;
    private unowned Desk desk;
    private uint timer = 0;
    public uint showing { get; private set; }

    public Toast (Desk desk) {
        Object (application: desk, title: TITLE);
        this.desk = desk;
        decorated = false;
        resizable = false;
        add_css_class ("crimson-toast");
        set_default_size (WIDTH, -1);
    }

    public void show_note (Session.Note n) {
        showing = n.id;
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        box.add_css_class ("toast");
        // the program's picture and name, as the sidebar heads its notifications
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var sender = n.app != "" ? n.app : n.entry != "" ? n.entry : "Notification";
        var icon = Icons.app (desk.app_of_note (n), 18, n.entry != "" ? n.entry : null, sender);
        icon.valign = Gtk.Align.CENTER;
        top.append (icon);
        var app = new Gtk.Label (sender);
        app.add_css_class ("toast-app");
        app.xalign = 0;
        app.hexpand = true;
        app.ellipsize = Pango.EllipsizeMode.END;
        top.append (app);
        var close_button = new Gtk.Button.from_icon_name ("window-close-symbolic");
        close_button.add_css_class ("toast-close");
        close_button.valign = Gtk.Align.CENTER;
        close_button.tooltip_text = "Dismiss";
        close_button.update_property (Gtk.AccessibleProperty.LABEL, "Dismiss " + Session.Notes.row_title_of (n), -1);
        close_button.clicked.connect (() => { var x = desk.notes.find (showing); if (x != null) desk.notifier.gone (x, NotifyServer.DISMISSED); else hide_toast (); });
        top.append (close_button);
        box.append (top);
        if (n.title != "") {
            var t = new Gtk.Label (n.title);
            t.add_css_class ("toast-title");
            t.xalign = 0;
            t.wrap = true;
            t.max_width_chars = 40;
            box.append (t);
        }
        if (n.text != "") {
            var m = new Gtk.Label (Session.Notes.brief (n.text));
            m.xalign = 0;
            m.wrap = true;
            m.wrap_mode = Pango.WrapMode.WORD_CHAR;
            m.lines = 4;
            m.ellipsize = Pango.EllipsizeMode.END;
            m.max_width_chars = 40;
            box.append (m);
        }
        var b = n.buttons ();
        if (b.length > 0) {
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            row.homogeneous = true;
            row.margin_top = 4;
            for (int i = 0; i + 1 < b.length; i += 2) {
                var key = b[i + 1];
                var button = new Gtk.Button.with_label (b[i]);
                button.clicked.connect (() => desk.notifier.invoke (n, key));
                row.append (button);
            }
            box.append (row);
        }
        // clicking it opens what it's about
        var click = new Gtk.GestureClick ();
        click.released.connect ((p, x, y) => {
            var picked = box.pick (x, y, Gtk.PickFlags.DEFAULT);
            for (var w = picked; w != null && w != box; w = w.get_parent ()) if (w is Gtk.Button) return;
            desk.open_note (n);
        });
        box.add_controller (click);
        child = box;
        if (!visible) {
            // GTK opens a hidden window again at its last height: this one's own, or its last lines are cut off
            set_default_size (WIDTH, -1);
            // its role before it appears: redstar-comp then puts it in the corner and leaves the keyboard alone
            if (desk.comp.connected) desk.comp.role ("notification", TITLE);
            present ();
        }
        // Announce the sender, leaving message contents for the sidebar.
        announce ("New notification from " + app.label, Gtk.AccessibleAnnouncementPriority.MEDIUM);
        if (timer != 0) Source.remove (timer);
        timer = 0;
        if (n.urgency < 2) timer = Timeout.add_seconds (6, () => { timer = 0; hide_toast (); return Source.REMOVE; });
    }

    public void hide_toast () {
        if (timer != 0) { Source.remove (timer); timer = 0; }
        showing = 0;
        set_visible (false);
    }
}

}

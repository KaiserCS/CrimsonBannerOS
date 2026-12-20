// SPDX-License-Identifier: GPL-3.0-or-later
// The lock screen: the wallpaper, darkened, with the time and the date, the person's picture and name, and their
// password. redstar-comp does the locking (see "lock" in redstar-comp.c): it covers every screen and gives input only
// to this window (role "lock"), and only unlocks when this window says the password was right. So if the desktop
// crashes while locked, the session stays locked. The password is the Linux one, checked through PAM (pam.c), unless
// Settings → Account says to use Crimson Banner's own lock password (lockpassword.vala).
namespace Shell {

[CCode (cname = "crimson_pam_check")]
extern int pam_check (string service, string user, string password);

public class LockScreen : Gtk.ApplicationWindow {
    public const string TOKEN = "lock";
    private unowned Desk desk;
    private Gtk.Label clock = new Gtk.Label ("");
    // AM or PM beside the time, smaller; the two are centred together, so "5:22 PM" sits as squarely as "11:00 PM"
    private Gtk.Label ampm = new Gtk.Label ("");
    private Gtk.Label date = new Gtk.Label ("");
    private Gtk.PasswordEntry entry = new Gtk.PasswordEntry ();
    private Gtk.Label error = new Gtk.Label ("");
    private Gtk.Label caps = new Gtk.Label ("Caps Lock is on");
    private Gtk.Spinner spinner = new Gtk.Spinner ();
    private Gtk.Button go = new Gtk.Button.from_icon_name ("go-next-symbolic");
    private uint ticking = 0;
    private bool checking = false;
    private bool system_password;
    private bool unavailable;

    /// The password was right: the desktop unlocks.
    public signal void unlocked ();

    public LockScreen (Desk desk) {
        Object (application: desk, title: Session.Comp.TOKEN_MARK + TOKEN, decorated: false);
        this.desk = desk;
        system_password = Session.LockPassword.use_system (desk.settings);
        add_css_class ("lock-screen");
        desk.comp.role ("lock", title);
        fullscreen ();

        var stage = new Gtk.Overlay ();
        // the desktop's own colours underneath, for when there is no wallpaper picture
        stage.add_css_class ("crimson-desktop");
        if (desk.desktop == null || desk.desktop.picture == null) stage.add_css_class ("plain");
        var picture = new Gtk.Picture ();
        picture.content_fit = Gtk.ContentFit.COVER;
        picture.can_shrink = true;
        if (desk.desktop != null) picture.paintable = desk.desktop.picture;
        stage.child = picture;
        var scrim = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        scrim.add_css_class ("lock-scrim");
        stage.add_overlay (scrim);

        var column = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        column.halign = Gtk.Align.CENTER;
        column.valign = Gtk.Align.CENTER;
        clock.add_css_class ("lock-clock");
        date.add_css_class ("lock-date");
        column.append (clock_row (clock, ampm, "lock-ampm"));
        column.append (date);

        var face = new Cover (96, 96, 48);
        var path = desk.settings.avatar_path;
        if (path != null && FileUtils.test (path, FileTest.EXISTS)) face.set_file (path);
        else face.set_resource ("/org/redstaros/shell/avatar.png");
        // under a glossy dome's highlight, as the deck's avatars are (look.vala, .avatar-gloss)
        var domed = new Gtk.Overlay ();
        domed.child = face;
        var gloss = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        gloss.add_css_class ("avatar-gloss");
        gloss.add_css_class ("lock-face");
        gloss.can_target = false;
        domed.add_overlay (gloss);
        domed.halign = Gtk.Align.CENTER;
        domed.margin_top = 56;
        column.append (domed);
        var name = new Gtk.Label (person ());
        name.add_css_class ("lock-name");
        column.append (name);

        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        row.halign = Gtk.Align.CENTER;
        row.margin_top = 16;
        entry.show_peek_icon = true;
        entry.placeholder_text = "Password";
        entry.add_css_class ("lock-entry");
        entry.set_size_request (280, -1);
        entry.update_property (Gtk.AccessibleProperty.LABEL, "Password for " + person (), -1);
        entry.activate.connect (() => try_unlock.begin ());
        row.append (entry);
        go.add_css_class ("lock-go");
        go.tooltip_text = "Unlock";
        go.update_property (Gtk.AccessibleProperty.LABEL, "Unlock", -1);
        go.clicked.connect (() => try_unlock.begin ());
        // the spinner shows in the button while the password is checked, so nothing beside the button takes room
        // and the password and the button stay centred under the picture
        row.append (go);
        column.append (row);
        error.add_css_class ("lock-error");
        error.visible = false;
        error.margin_top = 10;
        column.append (error);
        caps.add_css_class ("lock-caps");
        caps.visible = false;
        caps.margin_top = 6;
        column.append (caps);
        stage.add_overlay (column);

        // Restart and Shut down, as on Windows' lock screen
        var power = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        power.halign = Gtk.Align.END;
        power.valign = Gtk.Align.END;
        power.margin_end = 24;
        power.margin_bottom = 24;
        power.append (power_button ("system-reboot-symbolic", "Restart", "restart"));
        power.append (power_button ("system-shutdown-symbolic", "Shut down", "shutdown"));
        stage.add_overlay (power);

        // Switch user, bottom left, as on Windows' lock screen: someone else signs in while this stays locked
        if (Desk.can_switch_user ()) {
            var other = new Gtk.Button.with_label ("Switch user");
            other.add_css_class ("lock-power");
            other.add_css_class ("lock-switch");
            other.halign = Gtk.Align.START;
            other.valign = Gtk.Align.END;
            other.margin_start = 24;
            other.margin_bottom = 24;
            other.update_property (Gtk.AccessibleProperty.DESCRIPTION, "Shows the login screen. This desktop stays locked.", -1);
            other.clicked.connect (() => start_switch ());
            stage.add_overlay (other);
        }
        child = stage;

        var keyboard = get_display ().get_default_seat ()?.get_keyboard ();
        if (keyboard != null) {
            caps.visible = keyboard.caps_lock_state;
            keyboard.notify["caps-lock-state"].connect (() => caps.visible = keyboard.caps_lock_state);
        }
        tick ();
        ticking = Timeout.add_seconds (1, () => { tick (); return Source.CONTINUE; });
        close_request.connect (() => true);              // only the right password closes it
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((key, code, mods) => {
            if (key != Gdk.Key.Escape || checking) return false;
            entry.text = "";
            error.visible = false;
            entry.grab_focus ();
            return true;
        });
        ((Gtk.Widget) this).add_controller (keys);
        map.connect (() => entry.grab_focus ());
    }

    private static string person () {
        var name = Environment.get_real_name ();
        return name != null && name != "" && name != "Unknown" ? name : Environment.get_user_name ();
    }

    /// Already locked: only the login screen needs bringing up.
    private void start_switch () {
        if (!desk.start_program ({ "crimson-switch-user" })) {
            error.label = "The login screen couldn't be started.";
            error.visible = true;
        }
    }

    private Gtk.Button power_button (string icon, string label, string action) {
        var b = new Gtk.Button.from_icon_name (icon);
        b.add_css_class ("lock-power");
        b.tooltip_text = label;
        b.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
        b.clicked.connect (() => desk.session_action (action));
        return b;
    }

    /// The time with AM or PM after it on its baseline, the two centred together as one line of text, whatever the
    /// time's width (the login screen does the same).
    public static Gtk.Widget clock_row (Gtk.Label digits, Gtk.Label ampm, string ampm_class) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        row.halign = Gtk.Align.CENTER;
        foreach (var l in new Gtk.Label[] { digits, ampm }) {
            l.valign = Gtk.Align.BASELINE_FILL;
            row.append (l);
        }
        ampm.add_css_class (ampm_class);
        return row;
    }

    private void tick () {
        var now = new DateTime.now_local ();
        bool h24 = desk.settings.clock_24h;
        clock.label = now.format (h24 ? "%H:%M" : "%-l:%M");          // "-": no figure space before 1–9
        ampm.label = h24 ? "" : now.format ("%p");
        ampm.visible = !h24;
        date.label = Session.Live.long_date (now);
    }

    private async void try_unlock () {
        if (checking) return;
        checking = true;
        entry.sensitive = false;
        go.child = spinner;
        spinner.start ();
        error.visible = false;
        var password = entry.text;
        bool ok = yield check (password);
        spinner.stop ();
        go.icon_name = "go-next-symbolic";
        checking = false;
        entry.sensitive = true;
        if (ok) {
            if (ticking != 0) { Source.remove (ticking); ticking = 0; }
            unlocked ();
            return;
        }
        entry.text = "";
        error.label = unavailable ? "System sign-in unavailable. Try again later." : "That password isn't right. Try again.";
        error.visible = true;
        entry.grab_focus ();
        error.announce (error.label, Gtk.AccessibleAnnouncementPriority.HIGH);
    }

    /// The Linux password through PAM (in a thread: a wrong one takes PAM a couple of seconds), else the lock
    /// password.
    private async bool check (string password) {
        unavailable = false;
        if (system_password) {
            var service = FileUtils.test ("/etc/pam.d/crimson-banner", FileTest.EXISTS) ? "crimson-banner" : "login";
            var user = Environment.get_user_name ();
            int answer = 2;
            SourceFunc back = check.callback;
            new Thread<void> ("pam", () => {
                answer = pam_check (service, user, password);
                Idle.add ((owned) back);
            });
            yield;
            unavailable = answer == 2;
            return answer == 0;
        }
        return Session.LockPassword.verify (desk.settings, password);
    }

    public void finish () {
        if (ticking != 0) { Source.remove (ticking); ticking = 0; }
        destroy ();
    }
}

/// logind's side of locking: `loginctl lock-session` (and other programs asking it) locks; before the computer
/// sleeps, it locks; the session's LockedHint tells logind (and what asks it) whether it's locked.
public class LockWatch : Object {
    private DBusConnection? bus = null;
    private string? session = null;

    public signal void lock_asked ();

    public async void start () {
        try {
            bus = yield Bus.get (BusType.SYSTEM);
            var r = yield bus.call ("org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager",
                                    "GetSessionByPID", new Variant ("(u)", (uint32) Posix.getpid ()),
                                    new VariantType ("(o)"), DBusCallFlags.NONE, 5000);
            session = r.get_child_value (0).get_string ();
        } catch (Error e) {
            message ("lock screen: logind isn't there (%s): Super+L and Start still lock", e.message);
            return;
        }
        bus.signal_subscribe ("org.freedesktop.login1", "org.freedesktop.login1.Session", null, session, null,
                              DBusSignalFlags.NONE, (c, sender, path, iface, name, args) => {
            if (name == "Lock") lock_asked ();
        });
        bus.signal_subscribe ("org.freedesktop.login1", "org.freedesktop.login1.Manager", "PrepareForSleep",
                              "/org/freedesktop/login1", null, DBusSignalFlags.NONE, (c, sender, path, iface, name, args) => {
            if (args.is_of_type (new VariantType ("(b)")) && args.get_child_value (0).get_boolean ()) lock_asked ();
        });
    }

    public void hint (bool locked) {
        if (bus == null || session == null) return;
        bus.call.begin ("org.freedesktop.login1", session, "org.freedesktop.login1.Session", "SetLockedHint",
                        new Variant ("(b)", locked), null, DBusCallFlags.NONE, 5000, null, (o, r) => {
            try { bus.call.end (r); } catch (Error e) { }
        });
    }
}

}

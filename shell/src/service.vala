// SPDX-License-Identifier: GPL-3.0-or-later
// org.redstaros.Shell, as far as the new desktop has come (DESKTOP-PLAN.md, step 5 does the rest): what the sidebar
// and the other panels ask (PanelState, PanelAction; no notifications or clipboard history yet), and what the apps
// ask most (open an app or a file, set the wallpaper, read the programs again). Each method has the name and the
// types of the description both shells share (data/org.redstaros.Shell.xml, checked by the tests); one this desktop
// doesn't have yet is answered as unknown by D-Bus itself.
namespace Shell {

public class Service : Object {
    private unowned Desk desk;
    private Api api;

    public Service (Desk desk) {
        this.desk = desk;
        api = new Api (desk);
        Bus.own_name (BusType.SESSION, "org.redstaros.Shell", BusNameOwnerFlags.NONE, (c) => {
            try { c.register_object ("/org/redstaros/Shell", api); }
            catch (IOError e) { warning ("org.redstaros.Shell: %s", e.message); }
        }, null, () => message ("org.redstaros.Shell is someone else's (the C# shell?): the panels ask it"));
    }

    /// Tells the panels a list changed ("notifications", "clipboard").
    public void panels_changed (string what) { api.panels_changed (what); }

    /// What a panel's button or Start's Power asks for ("lock", "logoff", "theme", …).
    public void action (string what) { api.action (what); }
}

[DBus (name = "org.redstaros.Shell")]
public class Api : Object {
    private unowned Desk desk;
    private bool dnd = false;

    public Api (Desk desk) { this.desk = desk; }

    public signal void panels_changed (string what);

    public HashTable<string, string> panel_state () throws DBusError, IOError {
        var t = new HashTable<string, string> (str_hash, str_equal);
        var v = state ();
        var it = v.iterator ();
        string k, val;
        while (it.next ("{ss}", out k, out val)) t.insert (k, val);
        return t;
    }

    public void panel_action (string what) throws DBusError, IOError { action (what); }

    public void notifications ([DBus (signature = "a(xsss)")] out Variant list) throws DBusError, IOError {
        list = new Variant.array (new VariantType ("(xsss)"), {});
    }

    public void clipboard_items (out bool paused, [DBus (signature = "a(sb)")] out Variant items) throws DBusError, IOError {
        paused = false;
        items = new Variant.array (new VariantType ("(sb)"), {});
    }

    public void clipboard_action (string op, string arg) throws DBusError, IOError { }

    public void open_app (string id, string[] files) throws DBusError, IOError { desk.open_app (id, files); }

    public void open_file (string path) throws DBusError, IOError { desk.open_path (path); }

    public void set_wallpaper (string path) throws DBusError, IOError {
        desk.settings.set_string ("WallpaperPath", path);
        try { desk.settings.save (); } catch (Error e) { warning ("settings: %s", e.message); }
        if (desk.desktop != null) desk.desktop.settings_changed ();
    }

    public void reload_apps () throws DBusError, IOError { desk.apps.reload (); desk.apps.all (); }

    public void lock_screen () throws DBusError, IOError { desk.start_program ({ "loginctl", "lock-session" }); }

    public void show_task_view () throws DBusError, IOError { desk.toggle_task_view (); }

    public string[] recent_documents () throws DBusError, IOError { return {}; }

    public void add_recent_document (string path) throws DBusError, IOError { }

    /// What Settings changes that the desktop reads itself (the file); the rest waits for step 5.
    public void set_setting (string key, string value) throws DBusError, IOError {
        desk.settings.set_string (key, value);
        try { desk.settings.save (); } catch (Error e) { warning ("settings: %s", e.message); }
    }

    private Variant state () {
        var b = new VariantBuilder (new VariantType ("a{ss}"));
        var kind = Session.Status.network_kind ();
        bool charging;
        int battery = Session.Status.battery (out charging);
        b.add ("{ss}", "user", Environment.get_user_name ());
        b.add ("{ss}", "host", Environment.get_host_name ());
        b.add ("{ss}", "avatar", "");
        b.add ("{ss}", "dark", desk.settings.theme != "Light" ? "true" : "false");
        b.add ("{ss}", "dnd", dnd ? "true" : "false");
        b.add ("{ss}", "nightlight", "false");
        b.add ("{ss}", "nightlight-status", "");
        b.add ("{ss}", "desktops", desk.comp.desktops.count.to_string ());
        b.add ("{ss}", "network-kind", kind);
        b.add ("{ss}", "network", kind == "offline" ? "Not connected" : kind == "wifi" ? "Wi-Fi" : "Wired");
        b.add ("{ss}", "battery", battery >= 0 ? battery.to_string () : "");
        b.add ("{ss}", "charging", charging ? "true" : "false");
        b.add ("{ss}", "session", "true");
        b.add ("{ss}", "clock24h", desk.settings.clock_24h ? "true" : "false");
        b.add ("{ss}", "accent", desk.settings.accent);
        b.add ("{ss}", "unread", "0");
        return b.end ();
    }

    [DBus (visible = false)]
    public void action (string what) {
        switch (what) {
            case "theme":
                desk.settings.set_string ("Theme", desk.settings.theme == "Light" ? "Dark" : "Light");
                try { desk.settings.save (); } catch (Error e) { warning ("settings: %s", e.message); }
                break;
            case "dnd": dnd = !dnd; break;
            case "settings": desk.open_app ("settings"); break;
            case "network-settings": desk.start_program ({ "crimson-settings", "crimson-settings:Network" }); break;
            case "clipboard": desk.panel ("clipboard"); break;
            case "taskmgr": desk.open_app ("taskmgr"); break;
            case "calendar": desk.open_app ("calendar"); break;
            case "screenshot": desk.open_app ("screenshot"); break;
            case "wallpaper-next": desk.start_program ({ "crimson-wallpaper" }); break;
            case "lock": desk.start_program ({ "loginctl", "lock-session" }); break;
            // the session is redstar-comp running this desktop: when the desktop ends, so does the session
            case "logoff": desk.quit (); break;
            case "restart": desk.start_program ({ "systemctl", "reboot" }); break;
            case "shutdown": desk.start_program ({ "systemctl", "poweroff" }); break;
        }
    }
}

}

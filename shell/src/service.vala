// SPDX-License-Identifier: GPL-3.0-or-later
// org.redstaros.Shell, as far as the new desktop has come (DESKTOP-PLAN.md, step 5 does the rest): what the sidebar
// and the other panels ask (PanelState, PanelAction; no notifications or clipboard history yet), Settings's own settings
// (GetSettings, SetSetting and the rest of Session.ShellSettings), and what the apps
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

    /// Do not disturb: notifications wait in the sidebar without popping up.
    public bool quiet () { return api.quiet (); }

    /// What a panel's button or Start's Power asks for ("lock", "logoff", "theme", …).
    public void action (string what) { api.action (what); }
}

[DBus (name = "org.redstaros.Shell")]
public class Api : Object {
    private unowned Desk desk;
    private Session.ShellSettings shared;
    private bool dnd {
        get { return shared.do_not_disturb; }
        set { shared.do_not_disturb = value; }
    }

    public Api (Desk desk) {
        this.desk = desk;
        shared = new Session.ShellSettings (desk.settings, desk.apps);
        shared.find_themes ();
        string[] fonts = {};
        Pango.FontFamily[] families;
        new Gtk.Label ("").get_pango_context ().list_families (out families);
        foreach (var f in families) fonts += f.get_name ();
        qsort_strings (ref fonts);
        shared.fonts = fonts;
    }

    private static void qsort_strings (ref string[] list) {
        var a = new GenericArray<string> ();
        foreach (var s in list) a.add (s);
        a.sort ((x, y) => x.collate (y));
        list = a.data;
    }

    // ── Settings (crimson-settings), Welcome and Wallpapers: the desktop's settings (Session.ShellSettings) ──

    public HashTable<string, string> get_settings () throws DBusError, IOError {
        return shared.all (desk.comp.connected);
    }

    public HashTable<string, string> settings_overview () throws DBusError, IOError {
        shared.night_light_supported = desk.night.supported;
        return shared.overview (Shell.VERSION);
    }

    public string[] accents () throws DBusError, IOError { return Session.ShellSettings.ACCENTS; }

    public string[] settings_pages () throws DBusError, IOError { return Session.ShellSettings.PAGES; }

    public string[] appearance_options () throws DBusError, IOError { return shared.appearance (true); }

    public string[] appearance_choices () throws DBusError, IOError { return shared.appearance (false); }

    public void set_night_light_hours (string from, string to) throws DBusError, IOError {
        bool ok;
        try { ok = shared.set_night_hours (from, to); }
        catch (Error e) { throw new DBusError.FAILED ("couldn't save the settings: %s", e.message); }
        if (!ok) throw new DBusError.INVALID_ARGS ("night light's hours are HH:MM");
        desk.night.evaluate ();
    }

    public signal void panels_changed (string what);

    // ── Settings → Apps: installed programs, default apps, the programs that start at sign-in ──

    public void installed_apps ([DBus (signature = "a(ss)")] out Variant list) throws DBusError, IOError {
        var b = new VariantBuilder (new VariantType ("a(ss)"));
        foreach (var a in linux_apps ()) b.add ("(ss)", a.path, a.name);
        list = b.end ();
    }

    // the programs Settings may choose from: those with a .desktop file
    private Session.App[] linux_apps () {
        Session.App[] list = {};
        foreach (var a in desk.apps.all ()) if (a.path.has_suffix (".desktop")) list += a;
        return list;
    }

    public void default_app_kinds ([DBus (signature = "a(ssss)")] out Variant list) throws DBusError, IOError {
        var b = new VariantBuilder (new VariantType ("a(ssss)"));
        var k = Session.DefaultApps.KINDS;
        for (int i = 0; i < k.length[0]; i++) b.add ("(ssss)", k[i, 0], k[i, 1], k[i, 2], desk.defaults.choice (k[i, 0]));
        list = b.end ();
    }

    public void set_default_app (string kind, string choice, bool other_programs) throws DBusError, IOError {
        if (Session.DefaultApps.index_of (kind) < 0) throw new DBusError.INVALID_ARGS ("No such file type");
        bool installed = choice == "redstar" || choice == "system";
        foreach (var a in linux_apps ()) if (a.path == choice) installed = true;
        if (!installed) throw new DBusError.INVALID_ARGS ("The selected program is no longer installed");
        try { desk.defaults.choose (kind, choice, other_programs); }
        catch (Error e) { throw new DBusError.FAILED ("couldn't save the choice: %s", e.message); }
    }

    public void startup_entries ([DBus (signature = "a(sssbbb)")] out Variant list) throws DBusError, IOError {
        var b = new VariantBuilder (new VariantType ("a(sssbbb)"));
        var here = Session.Autostart.desktops ();
        foreach (var e in desk.autostart.all ())
            b.add ("(sssbbb)", e.file_name, e.name, e.comment == "" ? e.exec : e.comment + "\n" + e.exec,
                   !e.hidden, e.hidden || e.runs_here (here), e.user_file && !e.has_system_file);
        list = b.end ();
    }

    public void set_startup_entry (string operation, string id) throws DBusError, IOError {
        try {
            if (operation == "add") {
                foreach (var a in linux_apps ()) if (a.path == id) { desk.autostart.add (a.path); return; }
                throw new DBusError.INVALID_ARGS ("The selected program is no longer installed");
            }
            Session.StartupEntry? entry = null;
            foreach (var e in desk.autostart.all ()) if (e.file_name == id) entry = e;
            if (entry == null) throw new DBusError.INVALID_ARGS ("No such startup entry");
            switch (operation) {
                case "remove":
                    if (!entry.user_file || entry.has_system_file) throw new DBusError.INVALID_ARGS ("This startup entry belongs to the system");
                    desk.autostart.remove (entry);
                    break;
                case "enable":
                case "disable":
                    if (!entry.hidden && !entry.runs_here (Session.Autostart.desktops ()))
                        throw new DBusError.INVALID_ARGS ("This program starts only on other desktops");
                    desk.autostart.set_enabled (entry, operation == "enable");
                    break;
                default: throw new DBusError.INVALID_ARGS ("expected add, remove, enable or disable");
            }
        } catch (DBusError e) { throw e; }
        catch (Error e) { throw new DBusError.FAILED ("%s", e.message); }
    }

    // ── Settings → Displays: through redstar-comp ──

    public async string[] display_outputs () throws DBusError, IOError {
        if (!desk.comp.connected) throw new DBusError.FAILED ("Screens are set through redstar-comp only in its session.");
        var lines = yield desk.comp.outputs ();
        if (lines == null) throw new DBusError.FAILED ("redstar-comp didn't answer.");
        return lines;
    }

    public async string set_display_output (string name, bool on, int width, int height, int refresh_mhz, int x, int y,
                                            double scale, int transform) throws DBusError, IOError {
        if (name == "" || width <= 0 || height <= 0 || scale < 0.5 || scale > 4 || transform < 0 || transform > 7)
            throw new DBusError.INVALID_ARGS ("expected a screen's name, on, size, refresh, place, scale and rotation");
        return yield desk.comp.set_output (name, on, width, height, refresh_mhz, x, y, scale, transform);
    }

    public void save_display_outputs () throws DBusError, IOError { desk.comp.save_outputs (); }

    public HashTable<string, string> panel_state () throws DBusError, IOError {
        var t = new HashTable<string, string> (str_hash, str_equal);
        var v = state ();
        var it = v.iterator ();
        string k, val;
        while (it.next ("{ss}", out k, out val)) t.insert (k, val);
        return t;
    }

    public void panel_action (string what) throws DBusError, IOError { action (what); }

    [DBus (visible = false)]
    public bool quiet () { return dnd; }

    /// The sidebar's list, newest first: (when, "Program · Summary", text, program); asking for it marks them read.
    public void notifications ([DBus (signature = "a(xsss)")] out Variant list) throws DBusError, IOError {
        var b = new VariantBuilder (new VariantType ("a(xsss)"));
        foreach (var n in desk.notes.all ())
            b.add ("(xsss)", n.when, Session.Notes.row_title_of (n), n.text, n.entry != "" ? n.entry : n.app.down ());
        list = b.end ();
        if (desk.notes.unread > 0) {
            desk.notes.mark_read ();
            foreach (var t in desk.taskbars ()) t.refresh_status ();
        }
    }

    public void clipboard_items (out bool paused, [DBus (signature = "a(sb)")] out Variant items) throws DBusError, IOError {
        paused = desk.clips.paused;
        Variant[] rows = {};
        foreach (var t in desk.clips.rows ()) rows += new Variant ("(sb)", t, desk.clips.is_pinned (t));
        items = new Variant.array (new VariantType ("(sb)"), rows);
    }

    public void clipboard_action (string op, string arg) throws DBusError, IOError { desk.clips.act (op, arg); }

    public void open_app (string id, string[] files) throws DBusError, IOError { desk.open_app (id, files); }

    public void open_file (string path) throws DBusError, IOError { desk.open_path (path); }

    public void set_wallpaper (string path) throws DBusError, IOError {
        desk.settings.set_string ("WallpaperPath", path);
        try { desk.settings.save (); } catch (Error e) { warning ("settings: %s", e.message); }
        if (desk.desktop != null) desk.desktop.settings_changed ();
    }

    public void reload_apps () throws DBusError, IOError { desk.apps.reload (); desk.apps.all (); }

    public void lock_screen () throws DBusError, IOError { desk.lock_now (); }

    /// One of the system's sounds (start-up, sign-in, notify, error, camera), when sounds are on.
    public void play_sound (string name) throws DBusError, IOError { Session.Sounds.play (desk.settings, name); }

    /// Settings → Sound plays one in the chosen theme, on or off.
    public void preview_sound (string name) throws DBusError, IOError {
        var file = Session.Sounds.file_for (name, Session.Sounds.theme (desk.settings));
        if (file == null || !Session.Sounds.play_file (file)) throw new DBusError.FAILED ("No sound or player is available");
    }

    public void show_task_view () throws DBusError, IOError { desk.toggle_task_view (); }

    public string[] recent_documents () throws DBusError, IOError { return {}; }

    public void add_recent_document (string path) throws DBusError, IOError { }

    /// A change from Settings: only the keys Session.ShellSettings lists, each value checked, stored with its type.
    public void set_setting (string key, string value) throws DBusError, IOError {
        var why = shared.check (key, value);
        if (why != null) throw new DBusError.INVALID_ARGS ("%s: %s", key, why);
        try { shared.set (key, value); }
        catch (Error e) { throw new DBusError.FAILED ("couldn't save the settings: %s", e.message); }
        if (key == "DoNotDisturb") panels_changed ("state");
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
        bool night = desk.settings.get_bool ("NightLight", false);
        b.add ("{ss}", "nightlight", night ? "true" : "false");
        b.add ("{ss}", "nightlight-status", desk.night.status (new DateTime.now_local (), desk.settings.clock_24h));
        b.add ("{ss}", "desktops", desk.comp.desktops.count.to_string ());
        b.add ("{ss}", "network-kind", kind);
        b.add ("{ss}", "network", kind == "offline" ? "Not connected" : kind == "wifi" ? "Wi-Fi" : "Wired");
        b.add ("{ss}", "battery", battery >= 0 ? battery.to_string () : "");
        b.add ("{ss}", "charging", charging ? "true" : "false");
        b.add ("{ss}", "session", "true");
        b.add ("{ss}", "clock24h", desk.settings.clock_24h ? "true" : "false");
        b.add ("{ss}", "accent", desk.settings.accent);
        b.add ("{ss}", "unread", desk.notes.unread.to_string ());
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
            case "nightlight":
                desk.settings.set_bool ("NightLight", !desk.settings.get_bool ("NightLight", false));
                try { desk.settings.save (); } catch (Error e) { warning ("settings: %s", e.message); }
                desk.night.evaluate ();
                panels_changed ("state");
                break;
            case "task-view": desk.toggle_task_view (); break;
            case "clear-notifications":
                foreach (var n in desk.notes.all ()) if (desk.notifier != null) desk.notifier.gone (n, NotifyServer.DISMISSED);
                desk.notes.clear ();
                break;
            default:
                // "notification-open\t<when>\t<title>", "notification-dismiss\t…": one of the sidebar's rows
                var f = what.split ("\t");
                if (f.length == 3 && (f[0] == "notification-open" || f[0] == "notification-dismiss")) {
                    var n = desk.notes.find_shown (int64.parse (f[1]), f[2]);
                    if (n == null || desk.notifier == null) break;
                    if (f[0] == "notification-open") desk.open_note (n);
                    else desk.notifier.gone (n, NotifyServer.DISMISSED);
                }
                break;
            case "settings": desk.open_app ("settings"); break;
            case "network-settings": desk.start_program ({ "crimson-settings", "crimson-settings:Network" }); break;
            case "clipboard": desk.panel ("clipboard"); break;
            case "taskmgr": desk.open_app ("taskmgr"); break;
            case "calendar": desk.open_app ("calendar"); break;
            case "screenshot": desk.open_app ("screenshot"); break;
            case "wallpaper-next": desk.start_program ({ "crimson-wallpaper" }); break;
            case "lock": desk.lock_now (); break;
            // the session is redstar-comp running this desktop: when the desktop ends, so does the session
            case "logoff": desk.quit (); break;
            case "restart": desk.start_program ({ "systemctl", "reboot" }); break;
            case "shutdown": desk.start_program ({ "systemctl", "poweroff" }); break;
        }
    }
}

}

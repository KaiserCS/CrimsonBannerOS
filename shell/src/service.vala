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

[CCode (cname = "crimson_pam_available")]
extern bool pam_available ();

[DBus (name = "org.redstaros.Shell")]
public class Api : Object {
    private unowned Desk desk;
    private Session.ShellSettings shared;
    private bool dnd {
        get { return desk.settings.get_bool ("DoNotDisturb"); }
        set {
            desk.settings.set_bool ("DoNotDisturb", value);
            try { desk.settings.save (); } catch (Error e) { warning ("settings: %s", e.message); }
        }
    }

    public Api (Desk desk) {
        this.desk = desk;
        shared = new Session.ShellSettings (desk.settings, desk.apps);
        shared.tablet = desk.tablet;
        shared.system_auth_available = pam_available ();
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

    public string[] settings_pages () throws DBusError, IOError { return Crimson.SettingsIndex.PAGES; }

    public string[] appearance_options () throws DBusError, IOError {
        shared.find_themes ();
        return shared.appearance (true);
    }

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

    /// Types emoji picked in the emoji panel into the window that has the keyboard once the panel closes. Emoji only:
    /// any program can call this, and none may type words or press keys in another's window.
    public void type_emoji (string text) throws DBusError, IOError {
        if (!Session.only_emoji (text)) throw new IOError.INVALID_ARGUMENT ("Only emoji can be typed");
        desk.comp.type_text (text);
    }

    public void open_app (string id, string[] files) throws DBusError, IOError { desk.open_app (id, files); }

    public void open_file (string path) throws DBusError, IOError { desk.open_path (path); }

    public void open_uri (string uri) throws DBusError, IOError { desk.open_uri (uri); }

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

    public string[] recent_documents () throws DBusError, IOError { return Session.RecentDocs.list (desk.settings, 40); }

    public void add_recent_document (string path) throws DBusError, IOError {
        if (!Path.is_absolute (path)) throw new DBusError.INVALID_ARGS ("paths must be absolute");
        Session.RecentDocs.add (desk.settings, path);
        save ();
    }

    public void clear_recent_documents () throws DBusError, IOError {
        Session.RecentDocs.clear (desk.settings);
        save ();
    }

    private void save () throws DBusError {
        try { desk.settings.save (); }
        catch (Error e) { throw new DBusError.FAILED ("couldn't save the settings: %s", e.message); }
    }

    // ── what else Settings asks (the C# shell's ShellService) ──

    /// Region → Keyboard: what XKB offers ((code, name, ((variant, name)…))…) and the chosen ones.
    public void keyboard_layouts ([DBus (signature = "a(ssa(ss))")] out Variant layouts, out string[] chosen) throws DBusError, IOError {
        var rows = new VariantBuilder (new VariantType ("a(ssa(ss))"));
        foreach (var l in Session.Keyboard.layouts ()) {
            var vs = new VariantBuilder (new VariantType ("a(ss)"));
            for (int i = 0; i < l.variants.length; i++) vs.add ("(ss)", l.variants[i], l.variant_names[i]);
            rows.add ("(ss@a(ss))", l.code, l.name, vs.end ());
        }
        layouts = rows.end ();
        chosen = desk.settings.get_strv ("KeyboardLayouts");
    }

    public void set_keyboard_layouts (string[] values) throws DBusError, IOError {
        try { Session.Keyboard.set_layouts (desk.settings, values, Session.Keyboard.layouts ()); }
        catch (Error e) { throw new DBusError.INVALID_ARGS (e.message); }
        save ();      // the settings watch gives redstar-comp the new keymap
    }

    /// The sign-in screen's keyboard (localectl, which asks for an administrator's password through polkit).
    public async void set_login_keyboard () throws DBusError, IOError {
        string l, v, o;
        Session.Keyboard.xkb (desk.settings, out l, out v, out o);
        if (l == "") throw new DBusError.FAILED ("Add a layout first.");
        string? err = yield run_tool ({ "localectl", "set-x11-keymap", l, "", v, o });
        if (err != null) throw new DBusError.FAILED (err);
    }

    /// Runs a program and waits; null when it worked, else what it said.
    /// Turns the computer off or restarts it through systemd-logind (no password for the person at the computer),
    /// and says so when it refuses.
    private async void power (string action) {
        var verb = action == "shutdown" ? "poweroff" : "reboot";
        var tool = Environment.find_program_in_path ("systemctl") != null ? "systemctl" : "loginctl";
        var why = yield run_tool ({ tool, verb });
        if (why != null) desk.say ("Settings", action == "shutdown" ? "Shut down" : "Restart", "The computer refused: " + why);
    }

    private async string? run_tool (string[] argv) {
        if (Environment.find_program_in_path (argv[0]) == null) return argv[0] + " isn't installed.";
        try {
            var p = new Subprocess.newv (argv, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_MERGE);
            string? output;
            yield p.communicate_utf8_async (null, null, out output, null);
            if (p.get_successful ()) return null;
            var said = (output ?? "").strip ();
            return said != "" ? said : argv[0] + " failed.";
        } catch (Error e) { return e.message; }
    }

    public void show_on_screen_keyboard () throws DBusError, IOError {
        if (!Background.keyboard_installed () || desk.background == null)
            throw new DBusError.NOT_SUPPORTED ("the on-screen keyboard is unavailable");
        desk.background.toggle_keyboard.begin ();
    }

    /// Network: each interface (name, kind, IPv4, hardware address, up).
    public void network_interfaces ([DBus (signature = "a(ssssb)")] out Variant list) throws DBusError, IOError {
        var b = new VariantBuilder (new VariantType ("a(ssssb)"));
        foreach (var i in Session.Net.interfaces ()) b.add ("(ssssb)", i.name, i.kind, i.ipv4, i.mac, i.up);
        list = b.end ();
    }

    /// The computer's people (AccountsService): name, full name, administrator, this one.
    public async void user_accounts ([DBus (signature = "a(ssbb)")] out Variant list) throws DBusError, IOError {
        const string NAME = "org.freedesktop.Accounts";
        var b = new VariantBuilder (new VariantType ("a(ssbb)"));
        var me = Environment.get_user_name ();
        try {
            var bus = yield Bus.get (BusType.SYSTEM);
            var r = yield bus.call (NAME, "/org/freedesktop/Accounts", NAME, "ListCachedUsers", null, new VariantType ("(ao)"),
                                    DBusCallFlags.NONE, 5000);
            string[] paths = {};
            foreach (var v in r.get_child_value (0)) paths += v.get_string ();
            try {
                var mine = yield bus.call (NAME, "/org/freedesktop/Accounts", NAME, "FindUserByName", new Variant ("(s)", me),
                                           new VariantType ("(o)"), DBusCallFlags.NONE, 5000);
                var path = mine.get_child_value (0).get_string ();
                if (!(path in paths)) paths += path;
            } catch (Error e) { }
            var rows = new GenericArray<Variant> ();
            foreach (var path in paths) {
                try {
                    var all = yield bus.call (NAME, path, "org.freedesktop.DBus.Properties", "GetAll", new Variant ("(s)", "org.freedesktop.Accounts.User"),
                                              new VariantType ("(a{sv})"), DBusCallFlags.NONE, 5000);
                    var props = new VariantDict (all.get_child_value (0));
                    bool system; int type; string user = "", real = "";
                    if (props.lookup ("SystemAccount", "b", out system) && system) continue;
                    props.lookup ("UserName", "s", out user);
                    props.lookup ("RealName", "s", out real);
                    bool admin = props.lookup ("AccountType", "i", out type) && type == 1;
                    rows.add (new Variant ("(ssbb)", user ?? "", real ?? "", admin, user == me));
                } catch (Error e) { }
            }
            // this one first, then by name
            rows.sort ((x, y) => {
                bool xm = x.get_child_value (3).get_boolean (), ym = y.get_child_value (3).get_boolean ();
                if (xm != ym) return xm ? -1 : 1;
                return strcmp (x.get_child_value (0).get_string (), y.get_child_value (0).get_string ());
            });
            foreach (var row in rows.data) b.add_value (row);
        } catch (Error e) { throw new DBusError.FAILED ("AccountsService is unavailable."); }
        list = b.end ();
    }

    /// Account → the picture: a photo or one of the pictures to choose from (Paths.avatars_dir), 256 pixels wide, in
    /// the settings folder as avatar.png; "" goes back to the default. Start and the lock screen take it from there;
    /// AccountsService gets a copy for the login screen, which can't read this folder (greeter/src/data.vala).
    public async string set_profile_photo (string path) throws DBusError, IOError {
        var target = Session.Paths.config_file ("avatar.png");
        if (path == "") {
            FileUtils.unlink (target);
            desk.settings.set_string ("AvatarPath", null);
            save ();
            yield share_profile_photo ("");
            return "";
        }
        if (!Path.is_absolute (path) || !FileUtils.test (path, FileTest.IS_REGULAR)) throw new DBusError.INVALID_ARGS ("expected a local profile photo");
        var temp = target + ".tmp";
        try {
            DirUtils.create_with_parents (Session.Paths.config_dir (), 0700);
            // square, from the middle, so a round frame shows a face rather than a squashed one
            var photo = new Gdk.Pixbuf.from_file (path);
            photo = photo.apply_embedded_orientation ();
            int side = int.min (photo.width, photo.height);
            var square = new Gdk.Pixbuf.subpixbuf (photo, (photo.width - side) / 2, (photo.height - side) / 2, side, side);
            square.scale_simple (256, 256, Gdk.InterpType.HYPER).save (temp, "png");
            FileUtils.rename (temp, target);
        } catch (Error e) {
            FileUtils.unlink (temp);
            throw new DBusError.FAILED ("couldn't read the photo: %s", e.message);
        }
        desk.settings.set_string ("AvatarPath", target);
        save ();
        yield share_profile_photo (target);
        return target;
    }

    /// The login screen's copy (AccountsService's SetIconFile, allowed for the person at the computer): best effort,
    /// as without AccountsService the login screen shows their initial instead.
    private async void share_profile_photo (string file) {
        const string NAME = "org.freedesktop.Accounts";
        try {
            var bus = yield Bus.get (BusType.SYSTEM);
            var found = yield bus.call (NAME, "/org/freedesktop/Accounts", NAME, "FindUserByName",
                                        new Variant ("(s)", Environment.get_user_name ()), new VariantType ("(o)"), DBusCallFlags.NONE, 5000);
            yield bus.call (NAME, found.get_child_value (0).get_string (), "org.freedesktop.Accounts.User", "SetIconFile", new Variant ("(s)", file),
                            null, DBusCallFlags.NONE, 10000);
        } catch (Error e) {
            warning ("the login screen keeps its old picture: %s", e.message);
        }
    }

    public string set_lock_password (string current, string password) throws DBusError, IOError {
        if (desk.screen_locked) throw new DBusError.ACCESS_DENIED ("Unlock before changing the lock password.");
        if (Session.LockPassword.is_set (desk.settings) && !Session.LockPassword.verify (desk.settings, current)) throw new DBusError.ACCESS_DENIED ("The current lock password isn't right.");
        try { Session.LockPassword.set_password (desk.settings, password); }
        catch (Error e) { throw new DBusError.FAILED (e.message); }
        save ();
        return Session.LockPassword.is_set (desk.settings) ? "Lock password changed."
                                                          : "Lock password removed: use your Linux password to unlock.";
    }

    /// This desktop comes with the system's packages, which update it (Settings → Updates).
    public string check_shell_update () throws DBusError, IOError {
        throw new DBusError.FAILED ("Crimson Banner OS updates with the system packages.");
    }

    public void open_settings_utility (string id) throws DBusError, IOError {
        switch (id) {
            case "welcome": case "wallpaper": desk.start_program ({ "crimson-" + id }); break;
            case "shortcuts": desk.start_program ({ "crimson-welcome", "--shortcuts" }); break;
            case "task-view": desk.toggle_task_view (); break;
            case "keyboard": show_on_screen_keyboard (); break;
            default: throw new DBusError.INVALID_ARGS ("unknown settings utility");
        }
    }

    public void show_welcome () throws DBusError, IOError { desk.start_program ({ "crimson-welcome" }); }

    public void suspend () throws DBusError, IOError { desk.suspend (); }

    // ── Diagnostics ──

    /// The system's facts, and the last lines of the error log and Crimson Online's log.
    public void diagnostics_data (out string facts, out string errors, out string browser) throws DBusError, IOError {
        facts = Session.Diagnostics.facts (Shell.VERSION, desk.comp.connected);
        errors = Session.Diagnostics.tail (Session.Paths.config_file ("crash.log"), 60).strip ();
        browser = Session.Diagnostics.tail (Session.Paths.config_file ("browser.log"), 60).strip ();
    }

    /// A zip of the facts and the logs in a folder; its path.
    public string export_diagnostics (string folder) throws DBusError, IOError {
        if (!Path.is_absolute (folder) || !FileUtils.test (folder, FileTest.IS_DIR)) throw new DBusError.INVALID_ARGS ("expected an existing folder");
        try { return Session.Diagnostics.export (folder, Session.Diagnostics.facts (Shell.VERSION, desk.comp.connected)); }
        catch (Error e) { throw new DBusError.FAILED (e.message); }
    }

    public void clear_diagnostic_logs () throws DBusError, IOError { Session.Diagnostics.clear_logs (); }

    public void open_logs_folder () throws DBusError, IOError { desk.open_path (Session.Paths.config_dir ()); }

    // ── Crimson Online's data ──

    public string[] browser_site_data () throws DBusError, IOError { return Session.BrowserData.site_data (); }

    public void forget_browser_site (string kind, string site) throws DBusError, IOError {
        if ((kind != "permission" && kind != "zoom") || site == "") throw new DBusError.INVALID_ARGS ("expected permission or zoom, and a site");
        try { Session.BrowserData.forget (kind, site); } catch (Error e) { throw new DBusError.FAILED (e.message); }
    }

    /// Clears history (0 the last hour, 1 a day, 2 a week, 3 all time), cookies, the cache, sites' settings; says what.
    public string clear_browser_data (string[] kinds, int range) throws DBusError, IOError {
        foreach (var k in kinds) if (k != "history" && k != "cookies" && k != "cache" && k != "sites")
            throw new DBusError.INVALID_ARGS ("expected what to clear and a time range 0–3");
        if (range < 0 || range > 3) throw new DBusError.INVALID_ARGS ("expected what to clear and a time range 0–3");
        string[] done;
        try { done = Session.BrowserData.clear (kinds, range, new DateTime.now_utc ().to_unix ()); }
        catch (Error e) { throw new DBusError.FAILED (e.message); }
        string[] data = {};
        foreach (var k in kinds) if (k == "cookies" || k == "cache") data += k;
        if (data.length > 0) {
            bool ran = Environment.find_program_in_path ("redstar-online") != null
                       && desk.start_program ({ "redstar-online", "--clear-data=" + string.joinv (",", data) });
            if (ran) foreach (var k in data) done += k == "cookies" ? "cookies and site data" : "the cache";
            else done += "(cookies and the cache need Crimson Online installed)";
        }
        return done.length > 0 ? "Cleared " + string.joinv (", ", done) + "." : "Nothing was cleared.";
    }

    /// The other browsers' profiles here: "name\tkind\tfolder".
    public string[] browser_sources () throws DBusError, IOError {
        string[] list = {};
        foreach (var src in Session.BrowserImport.detect ()) list += "%s\t%s\t%s".printf (src.name, src.kind, src.dir);
        return list;
    }

    /// Bookmarks and history from one of them: how many of each came, and a note.
    public async void import_browser (string dir, bool bookmarks, bool history, out int marks, out int visits, out string note)
            throws DBusError, IOError {
        Session.BrowserImport.Source? src = null;
        foreach (var s in Session.BrowserImport.detect ()) if (s.dir == dir) src = s;
        if (src == null) throw new DBusError.INVALID_ARGS ("no such browser profile");
        try { yield Session.BrowserImport.import (src, bookmarks, history, out marks, out visits, out note); }
        catch (Error e) { throw new DBusError.FAILED (e.message); }
    }

    /// A change from Settings: only the keys Session.ShellSettings lists, each value checked, stored with its type.
    public void set_setting (string key, string value) throws DBusError, IOError {
        var why = shared.check (key, value);
        if (why != null) throw new DBusError.INVALID_ARGS ("%s: %s", key, why);
        // leaving a child's account needs an administrator: SetAccountType asks for one
        if (key == "AccountType" && desk.settings.account_type == "Child" && value != "Child")
            throw new DBusError.ACCESS_DENIED ("An administrator has to change a child's account.");
        try { shared.set (key, value); }
        catch (Error e) { throw new DBusError.FAILED ("couldn't save the settings: %s", e.message); }
        if (key == "DoNotDisturb") panels_changed ("state");
        // Settings → Accessibility's switch: Orca starts or stops with it
        if (key == "ScreenReaderOn" && desk.background != null) {
            if (value == "true") desk.background.start_reader ();
            else desk.background.stop_reader.begin ();
        }
        // at once, rather than when the settings watcher comes to it
        if (key == "OnScreenKeyboardAuto" || key.has_prefix ("Tablet")) desk.tablet.evaluate ();
        if (key == "VoiceWakeWord") desk.wake.refresh ();
    }

    /// Settings → Account: an administrator's account or a child's. A child's account goes back only with an
    /// administrator's password, which polkit asks for (data/org.redstaros.shell.policy).
    public async void set_account_type (string kind) throws DBusError, IOError {
        var why = shared.check ("AccountType", kind);
        if (why != null) throw new DBusError.INVALID_ARGS ("AccountType: %s", why);
        if (desk.settings.account_type == "Child" && kind != "Child") {
            bool allowed = false;
            try {
                var bus = yield Bus.get (BusType.SYSTEM);
                var subject = new VariantDict ();
                subject.insert_value ("name", new Variant.string (bus.unique_name));
                var details = new VariantBuilder (new VariantType ("a{ss}"));
                var reply = yield bus.call ("org.freedesktop.PolicyKit1", "/org/freedesktop/PolicyKit1/Authority",
                    "org.freedesktop.PolicyKit1.Authority", "CheckAuthorization",
                    new Variant ("((s@a{sv})s@a{ss}us)", "system-bus-name", subject.end (), "org.redstaros.shell.account-type",
                                 details.end (), 1, ""),                       // 1: ask the person
                    new VariantType ("((bba{ss}))"), DBusCallFlags.NONE, 120000);
                allowed = reply.get_child_value (0).get_child_value (0).get_boolean ();
            } catch (Error e) {
                warning ("account type: %s", e.message);
                throw new DBusError.ACCESS_DENIED ("An administrator's password couldn't be checked here.");
            }
            if (!allowed) throw new DBusError.ACCESS_DENIED ("It needs an administrator's password.");
        }
        try { shared.set ("AccountType", kind); }
        catch (Error e) { throw new DBusError.FAILED ("couldn't save the settings: %s", e.message); }
    }

    private Variant state () {
        var b = new VariantBuilder (new VariantType ("a{ss}"));
        var kind = Session.Status.network_kind ();
        bool charging;
        int battery = Session.Status.battery (out charging);
        b.add ("{ss}", "user", Environment.get_user_name ());
        b.add ("{ss}", "host", Environment.get_host_name ());
        b.add ("{ss}", "avatar", desk.settings.avatar_path ?? "");
        b.add ("{ss}", "dark", desk.settings.theme != "Light" ? "true" : "false");
        b.add ("{ss}", "dnd", dnd ? "true" : "false");
        bool night = desk.settings.get_bool ("NightLight", false);
        b.add ("{ss}", "nightlight", night ? "true" : "false");
        b.add ("{ss}", "nightlight-status", desk.night.status (new DateTime.now_local (), desk.settings.clock_24h));
        b.add ("{ss}", "tablet", desk.tablet.on ? "true" : "false");
        // offered where there's something to touch (and wherever it's on, to turn it off)
        b.add ("{ss}", "tablet-offered", desk.tablet.touchscreen || desk.tablet.reports || desk.tablet.on ? "true" : "false");
        b.add ("{ss}", "desktops", desk.comp.desktops.count.to_string ());
        b.add ("{ss}", "network-kind", kind);
        b.add ("{ss}", "network", kind == "offline" ? "Not connected" : kind == "wifi" ? "Wi-Fi" : "Wired");
        b.add ("{ss}", "vpn", string.joinv (", ", desk.vpns.names));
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
            case "tablet":
                if (!desk.tablet.toggle ()) break;
                try { desk.settings.save (); } catch (Error e) { warning ("settings: %s", e.message); }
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
            case "network-settings": desk.open_settings ("Wi-Fi & Network"); break;
            case "clipboard": desk.panel ("clipboard"); break;
            case "taskmgr": desk.open_app ("taskmgr"); break;
            case "calendar": desk.open_app ("calendar"); break;
            case "screenshot": desk.open_app ("screenshot"); break;
            case "wallpaper-next": desk.start_program ({ "crimson-wallpaper" }); break;
            case "lock": desk.lock_now (); break;
            case "switchuser": if (Desk.can_switch_user ()) desk.switch_user (); break;
            // as the login session (redstar-comp running this desktop, which ends with it): the session and the
            // computer; on another desktop (nested), only Crimson Banner, as the C# shell's ShellActions
            case "logoff": if (Session.ShellSettings.is_session ()) desk.quit (); else desk.lock_now (); break;
            case "restart": if (Session.ShellSettings.is_session ()) power.begin ("restart"); else desk.relaunch (); break;
            case "shutdown": if (Session.ShellSettings.is_session ()) power.begin ("shutdown"); else desk.quit (); break;
        }
    }
}

}

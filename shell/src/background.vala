// SPDX-License-Identifier: GPL-3.0-or-later
// What the C# shell's desktop started in the background, now in the new desktop: the portal's set-up (screenshots
// and screen sharing for other apps), the screen reader (Orca) if it was on at sign-out and Super+Alt+S, the system's
// updates once a day (pacman's checkupdates on Arch, else PackageKit), Welcome on the first start, and the on-screen
// keyboard (Squeekboard).
namespace Shell {

public class Background : Object {
    private unowned Desk desk;

    public Background (Desk desk) { this.desk = desk; }

    /// Inside redstar-comp, once the desktop is up.
    public void start (bool session) {
        if (session) portal ();
        if (desk.settings.get_bool ("ScreenReaderOn", false)) start_reader ();
        keyboard_follow ();
        if (session && desk.settings.get_bool ("AutoUpdateCheck", true))
            Timeout.add_seconds (180, () => { check_updates.begin (); return Source.REMOVE; });
        if (!desk.settings.get_bool ("WelcomeDone", false))
            Timeout.add (1200, () => { desk.start_program ({ "crimson-welcome" }); return Source.REMOVE; });
    }

    // ── the portal ──

    private void portal () {
        // the session's D-Bus and systemd services (the portal among them) start with this display's variables
        string[] vars = { "WAYLAND_DISPLAY", "DISPLAY", "XDG_CURRENT_DESKTOP", "XDG_SESSION_TYPE" };
        // kded6 often starts on the session bus rather than as a child of the app.
        if (Environment.get_variable ("XDG_CONFIG_DIRS") != null) vars += "XDG_CONFIG_DIRS";
        run.begin (Environment.find_program_in_path ("dbus-update-activation-environment") != null
                   ? concat ({ "dbus-update-activation-environment", "--systemd" }, vars)
                   : concat ({ "systemctl", "--user", "import-environment" }, vars), (o, r) => {
            run.end (r);
            run.begin ({ "systemctl", "--user", "try-restart", "xdg-desktop-portal.service", "xdg-desktop-portal-wlr.service" });
        });
    }

    private static string[] concat (string[] a, string[] b) {
        string[] r = a;
        foreach (var x in b) r += x;
        return r;
    }

    /// Runs a program and gives its exit code (-1 when it isn't there).
    private async int run (string[] argv) {
        string output;
        return yield run_out (argv, out output);
    }

    /// The same, with what it printed.
    private async int run_out (string[] argv, out string output) {
        output = "";
        if (Environment.find_program_in_path (argv[0]) == null) return -1;
        try {
            var p = new Subprocess.newv (argv, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_MERGE);
            string? said;
            yield p.communicate_utf8_async (null, null, out said, null);
            output = said ?? "";
            return p.get_if_exited () ? p.get_exit_status () : -1;
        } catch (Error e) { output = e.message; return -1; }
    }

    // ── the screen reader: Orca (the GNOME project's, GPL), through AT-SPI ──

    public void start_reader () {
        if (Environment.find_program_in_path ("orca") == null) {
            desk.say ("Settings", "Screen reader",
                      "Install Orca to have the screen read aloud (Arch/CachyOS: pacman -S orca · Debian/Ubuntu: apt install orca).");
            return;
        }
        desk.start_program ({ "orca", "--replace" });
    }

    public async void stop_reader () {
        yield run ({ "orca", "--quit" });
        if ((yield run ({ "pgrep", "-x", "orca" })) == 0) yield run ({ "pkill", "-x", "orca" });
    }

    /// Super+Alt+S (and Settings → Accessibility's switch, through set_setting).
    public async void toggle_reader () {
        bool on = (yield run ({ "pgrep", "-x", "orca" })) != 0;
        desk.settings.set_bool ("ScreenReaderOn", on);
        try { desk.settings.save (); } catch (Error e) { warning ("settings: %s", e.message); }
        if (on) { start_reader (); Session.Sounds.play (desk.settings, "notify"); }
        else yield stop_reader ();
    }

    // ── the on-screen keyboard: Squeekboard (GPL-3.0-or-later), which redstar-comp places along the screen's foot
    // (layer-shell) and which types through it into the chosen text box (input-method v2, text-input v3) ──

    private const string OSK = "sm.puri.OSK0";

    public static bool keyboard_installed () { return Environment.find_program_in_path ("squeekboard") != null; }

    private bool keyboard_said = false;

    /// It's started once and stays: it shows and hides itself, as asked or when a text box is chosen.
    private async DBusConnection? keyboard_bus () {
        if (!keyboard_installed ()) {
            if (!keyboard_said)
                desk.say ("Settings", "On-screen keyboard",
                          "Install Squeekboard for an on-screen keyboard (Arch/CachyOS: pacman -S squeekboard · Debian/Ubuntu: apt install squeekboard).");
            keyboard_said = true;
            return null;
        }
        try {
            var bus = yield Bus.get (BusType.SESSION);
            if (yield has_owner (bus)) return bus;
            keyboard_start ();
            // it takes its name once it's connected to the screen: a few seconds at most
            for (int i = 0; i < 50; i++) {
                var wait = new TimeoutSource (100);
                wait.set_callback (keyboard_bus.callback);
                wait.attach (MainContext.get_thread_default ());
                yield;
                if (yield has_owner (bus)) return bus;
            }
            message ("on-screen keyboard: squeekboard didn't start");
        } catch (Error e) { message ("on-screen keyboard: %s", e.message); }
        return null;
    }

    private string? keyboard_look = null;        // the look it was started in; null: we haven't started it
    private uint keyboard_later = 0;
    private bool keyboard_restarting = false;

    private string keyboard_theme_dir () { return Path.build_filename (Environment.get_user_runtime_dir (), "crimson-keyboard"); }

    /// Its GTK theme now: light or dark, the accent, and a pane of the person's glass as solid as an app's window (DESIGN.md).
    private string keyboard_theme () {
        Crimson.Mode mode;
        string accent;
        int r, g, b, opacity;
        Crimson.Theme.from_settings (out mode, out accent);
        Crimson.Theme.glass_from_settings (out r, out g, out b, out opacity);
        return Session.LookAndFeel.keyboard_theme (mode == Crimson.Mode.DARK || desk.settings.high_contrast, accent,
                                                   Crimson.window_glass_colour (r, g, b, opacity));
    }

    private string keyboard_look_now () {
        var command = Session.LookAndFeel.keyboard_command (desk.settings, keyboard_theme_dir ());
        return string.joinv (" ", command) + (command.length > 1 ? "\n" + keyboard_theme () : "");
    }

    private void keyboard_start () {
        keyboard_look = keyboard_look_now ();
        var command = Session.LookAndFeel.keyboard_command (desk.settings, keyboard_theme_dir ());
        if (command.length > 1) try {
            DirUtils.create_with_parents (keyboard_theme_dir (), 0700);
            FileUtils.set_contents (Path.build_filename (keyboard_theme_dir (), "gtk.css"), keyboard_theme ());
        } catch (Error e) {
            message ("on-screen keyboard: %s", e.message);
            command = { "squeekboard" };                    // in its own look
        }
        desk.start_program (command);
    }

    /// Light or dark, the accent, the glass or high contrast may have changed. Squeekboard reads its look only as it
    /// starts, so it's started again once the settings have been still for a moment: a slider sends many.
    public void keyboard_restyle () {
        if (keyboard_look == null || keyboard_restarting) return;       // (keyboard_restart looks again at its end)
        if (keyboard_later != 0) Source.remove (keyboard_later);
        keyboard_later = 0;
        if (keyboard_look_now () == keyboard_look) return;
        keyboard_later = Timeout.add (700, () => { keyboard_later = 0; keyboard_restart.begin (); return Source.REMOVE; });
    }

    private async void keyboard_restart () {
        keyboard_restarting = true;
        try {
            var bus = yield Bus.get (BusType.SESSION);
            if (yield has_owner (bus)) {
                bool visible = yield keyboard_visible (bus);
                var r = yield bus.call ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "GetConnectionUnixProcessID",
                                        new Variant ("(s)", OSK), new VariantType ("(u)"), DBusCallFlags.NONE, 1000, null);
                Posix.kill ((Posix.pid_t) r.get_child_value (0).get_uint32 (), Posix.Signal.TERM);
                for (int i = 0; i < 20 && (yield has_owner (bus)); i++) {
                    Timeout.add (100, keyboard_restart.callback);
                    yield;
                }
                bus = yield keyboard_bus ();
                if (bus != null && visible) yield show_keyboard (bus, true);
            } else keyboard_look = null;                    // it isn't running: the next start has the new look
        } catch (Error e) { message ("on-screen keyboard: %s", e.message); }
        keyboard_restarting = false;
        keyboard_restyle ();
    }

    private async bool keyboard_visible (DBusConnection bus) throws Error {
        var r = yield bus.call (OSK, "/sm/puri/OSK0", "org.freedesktop.DBus.Properties", "Get",
                                new Variant ("(ss)", OSK, "Visible"), new VariantType ("(v)"), DBusCallFlags.NONE, 1000, null);
        return r.get_child_value (0).get_variant ().get_boolean ();
    }

    private async void show_keyboard (DBusConnection bus, bool show) throws Error {
        yield bus.call (OSK, "/sm/puri/OSK0", OSK, "SetVisible", new Variant ("(b)", show), null, DBusCallFlags.NONE, 1000, null);
    }

    private async bool has_owner (DBusConnection bus) throws Error {
        var r = yield bus.call ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameHasOwner",
                                new Variant ("(s)", OSK), new VariantType ("(b)"), DBusCallFlags.NONE, 1000, null);
        return r.get_child_value (0).get_boolean ();
    }

    /// Settings → Accessibility's "Show the on-screen keyboard", the taskbar's and Super+Ctrl+O: shown, or hidden.
    public async void toggle_keyboard () {
        var bus = yield keyboard_bus ();
        if (bus == null) return;
        try {
            yield show_keyboard (bus, !(yield keyboard_visible (bus)));
        } catch (Error e) { message ("on-screen keyboard: %s", e.message); }
    }

    private bool keyboard_comes = false;

    /// Whether it comes by itself has changed (Settings → Accessibility, or tablet mode).
    public void keyboard_follow () {
        bool want = desk.tablet.keyboard;
        if (want == keyboard_comes) return;
        keyboard_comes = want;
        // tablet mode asks for it on every computer: without Squeekboard only its key on the taskbar says so
        if (want && !keyboard_installed () && !desk.settings.get_bool ("OnScreenKeyboardAuto", false)) return;
        keyboard_auto (want);
    }

    /// Settings → Accessibility's "Show the on-screen keyboard when I choose a text box": Squeekboard reads it from
    /// GNOME's accessibility setting, which is set to match.
    public void keyboard_auto (bool on) {
        var source = SettingsSchemaSource.get_default ();
        var schema = source != null ? source.lookup ("org.gnome.desktop.a11y.applications", true) : null;
        if (schema != null && schema.has_key ("screen-keyboard-enabled"))
            new GLib.Settings.full (schema, null, null).set_boolean ("screen-keyboard-enabled", on);
        else message ("on-screen keyboard: GNOME's accessibility settings aren't installed, so it shows only when asked");
        if (on) keyboard_bus.begin ();
    }

    // ── the system's updates ──

    /// Once a day in a Crimson Banner session: looks for system updates and says so when there are some.
    private async void check_updates () {
        if (!Session.Updates.due (desk.settings.get_optional ("LastSystemUpdateCheck"), new DateTime.now_local ())) return;
        Session.PackageUpdate[] list;
        try { list = yield find_updates (); }
        catch (Error e) { message ("updates: %s", e.message); return; }
        desk.settings.set_string ("LastSystemUpdateCheck", Session.Updates.stamp (new DateTime.now_local ()));
        try { desk.settings.save (); } catch (Error e) { warning ("settings: %s", e.message); }
        if (list.length == 0) return;
        desk.say ("Settings", "System updates", Session.Updates.ready_text (list), "Open Updates", () => open_updates ());
    }

    /// Software's Updates page on Arch (pacman), else Settings → Software Updates (PackageKit).
    private void open_updates () {
        if (Session.Updates.use_pacman ()) desk.start_program ({ "crimson-software", "--updates" });
        else desk.start_program ({ "crimson-settings", "crimson-settings:Software Updates" });
    }

    private async Session.PackageUpdate[] find_updates () throws Error {
        if (Session.Updates.use_pacman ()) {
            string output;
            if (Environment.find_program_in_path ("checkupdates") != null) {
                // fresh lists in a copy of pacman's database: no root, and the system's own lists aren't touched
                int code = yield run_out ({ "checkupdates" }, out output);
                if (code == 2) return {};                                 // nothing to update
                if (code != 0) throw new IOError.FAILED ("checkupdates didn't work (exit %d)", code);
                return Session.Updates.parse_check_updates (output);
            }
            // without pacman-contrib: what the last sync knew
            int c = yield run_out ({ "pacman", "-Qu" }, out output);
            if (c != 0 && c != 1) throw new IOError.FAILED ("pacman -Qu didn't work");
            return Session.Updates.parse_check_updates (output);
        }
        var bus = yield Bus.get (BusType.SYSTEM);
        if (!(yield packagekit_there (bus))) return {};
        var refreshed = yield transaction (bus, "RefreshCache", new Variant ("(b)", false));
        if (refreshed.error != null) throw new IOError.FAILED ("couldn't refresh the package lists: %s", refreshed.error);
        var got = yield transaction (bus, "GetUpdates", new Variant ("(t)", Session.Updates.FILTER_NONE));
        if (got.error != null) throw new IOError.FAILED (got.error);
        // one of each, security first, then by name
        var seen = new GenericSet<string> (str_hash, str_equal);
        var list = new GenericArray<Session.PackageUpdate> ();
        foreach (var u in got.packages) if (!seen.contains (u.id)) { seen.add (u.id); list.add (u); }
        list.sort ((a, b) => a.security != b.security ? (a.security ? -1 : 1) : strcmp (a.name, b.name));
        return list.data;
    }

    /// PackageKit starts on demand through D-Bus activation.
    private async bool packagekit_there (DBusConnection bus) {
        try {
            var r = yield bus.call ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "ListActivatableNames",
                                    null, new VariantType ("(as)"), DBusCallFlags.NONE, 5000);
            foreach (var n in r.get_child_value (0).get_strv ()) if (n == Session.Updates.NAME) return true;
            var o = yield bus.call ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameHasOwner",
                                    new Variant ("(s)", Session.Updates.NAME), new VariantType ("(b)"), DBusCallFlags.NONE, 5000);
            return o.get_child_value (0).get_boolean ();
        } catch (Error e) { return false; }
    }

    private class Outcome { public Session.PackageUpdate[] packages = {}; public string? error = null; }

    /// One PackageKit transaction: runs a method on it and collects its signals until it finishes.
    private async Outcome transaction (DBusConnection bus, string method, Variant args) {
        var o = new Outcome ();
        string tx;
        try {
            var r = yield bus.call (Session.Updates.NAME, Session.Updates.ROOT, "org.freedesktop.PackageKit", "CreateTransaction",
                                    null, new VariantType ("(o)"), DBusCallFlags.NONE, 30000);
            r.get ("(o)", out tx);
        } catch (Error e) { o.error = e.message; return o; }
        bool finished = false;
        SourceFunc resume = transaction.callback;
        var packages = new GenericArray<Session.PackageUpdate> ();
        var sub = bus.signal_subscribe (Session.Updates.NAME, Session.Updates.TRANSACTION, null, tx, null, DBusSignalFlags.NONE,
            (c, sender, path, iface, name, p) => {
                if (name == "Package" && p.n_children () >= 3)
                    packages.add (Session.Updates.from_packagekit (p.get_child_value (0).get_uint32 (),
                        p.get_child_value (1).get_string (), p.get_child_value (2).get_string ()));
                else if (name == "ErrorCode" && p.n_children () >= 2) o.error = p.get_child_value (1).get_string ();
                else if (name == "Finished" && !finished) {
                    var exit = p.n_children () > 0 ? p.get_child_value (0).get_uint32 () : 0;
                    if (exit != Session.Updates.EXIT_SUCCESS && o.error == null) o.error = exit == 3 ? "cancelled" : "it didn't finish";
                    finished = true;
                    Idle.add ((owned) resume);
                }
            });
        // two hours at most, as the C# shell waited
        uint limit = 0;
        limit = Timeout.add_seconds (7200, () => {
            limit = 0;
            if (!finished) { finished = true; o.error = "it took too long"; Idle.add ((owned) resume); }
            return Source.REMOVE;
        });
        try {
            yield bus.call (Session.Updates.NAME, tx, Session.Updates.TRANSACTION, "SetHints",
                            new Variant ("(^as)", new string[] { "interactive=true", "background=false",
                                                                   "locale=" + (Environment.get_variable ("LANG") ?? "C") }),
                            null, DBusCallFlags.NONE, 30000);
            yield bus.call (Session.Updates.NAME, tx, Session.Updates.TRANSACTION, method, args, null,
                            DBusCallFlags.ALLOW_INTERACTIVE_AUTHORIZATION, 600000);
            if (!finished) yield;
        } catch (Error e) {
            if (!finished) { finished = true; o.error = e.message; }
        }
        if (!finished) finished = true;
        if (limit != 0) Source.remove (limit);
        bus.signal_unsubscribe (sub);
        o.packages = packages.data;
        return o;
    }
}

}

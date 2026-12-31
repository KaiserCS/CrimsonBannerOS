// SPDX-License-Identifier: GPL-3.0-or-later
// crimson-shell: the Crimson Banner desktop in GTK 4, the session at the login screen ("Crimson Banner OS",
// packaging/redstaros-session): it runs inside redstar-comp, which reports the windows and the virtual
// desktops and places the desktop's own windows by their roles. The wallpaper and the icons (desktop.vala), the
// taskbar (taskbar.vala) with Start (start.vala), the global shortcuts (below), and the part of org.redstaros.Shell
// the panels ask for (service.vala). The services are the session library's (session/), shared with the tests.
//
//   crimson-shell                     the desktop: inside redstar-comp; started on another desktop, it starts
//                                     redstar-comp as a window there (nested) with itself inside
//   crimson-shell --session           the login screen's entry: the session's settings, then redstar-comp
//   crimson-shell --windows           on another desktop, its windows as ordinary ones (for development)
//   crimson-shell --screenshot FILE   draws the taskbar and Start into FILE and quits (CI's picture)
namespace Shell {

public class Desk : Gtk.Application {
    public Session.Settings settings { get; private set; }
    public Session.Comp comp { get; private set; }
    public Session.Apps apps { get; private set; }
    public Session.FileIndex files { get; private set; }
    public Session.DefaultApps defaults { get; private set; }
    public Session.Autostart autostart { get; private set; }
    public Session.NightLight night { get; private set; }
    public Session.Vpns vpns { get; private set; default = new Session.Vpns (); }
    public Session.TaskWork work { get; private set; default = new Session.TaskWork (); }
    public Session.SoundVolume volume { get; private set; default = new Session.SoundVolume (); }
    public Session.IdleTimer idle { get; private set; }
    public Session.Notes notes { get; private set; }
    public Session.ClipHistory clips { get; private set; default = new Session.ClipHistory (); }
    public NotifyServer? notifier;
    /// The assistant's wake word, heard from the desktop (wake.vala).
    public WakeWord wake { get; private set; }
    private Toast? toast_window;
    public Desktop? desktop;
    /// The first screen's taskbar (with the tray); the other screens' are in more_taskbars.
    public Taskbar? taskbar;
    /// Tablet mode (session/tablet.vala), and how deep the taskbar is: deeper in it.
    public Session.TabletMode tablet;
    public int bar_depth { get { return tablet.on ? Taskbar.TABLET_HEIGHT : Taskbar.HEIGHT; } }
    private Taskbar[] more_taskbars = {};
    /// the other screens' desktops (the first's wallpaper, no icons)
    private Desktop[] more_desktops = {};
    private Service? service;
    /// drives plugged in, and what else runs in the background (background.vala)
    private Drives? drives;
    public Background? background;
    private string? screenshot = null;
    private FileMonitor? settings_monitor;
    private uint settings_later = 0;
    // what was last given to redstar-comp and other programs (look.vala's apply_look)
    private string mouse_sig = "";
    private string touchpad_sig = "";
    private string pointer_sig = "";
    private string keymap_sig = "";
    private string look_sig = "";
    private string sound_sig = "";
    private int64 last_note_sound = 0;

    public Desk (string? screenshot) {
        Object (application_id: "org.redstaros.CrimsonShell",
                flags: screenshot != null ? ApplicationFlags.NON_UNIQUE : ApplicationFlags.DEFAULT_FLAGS);
        this.screenshot = screenshot;
    }

    protected override void startup () {
        base.startup ();
        settings = new Session.Settings ();
        comp = new Session.Comp (settings);
        apps = new Session.Apps ();
        files = new Session.FileIndex ();
        defaults = new Session.DefaultApps ();
        autostart = new Session.Autostart ();
        night = new Session.NightLight (settings);
        tablet = new Session.TabletMode (settings);
        idle = new Session.IdleTimer (settings);
        notes = new Session.Notes ();
        wake = new WakeWord (this);
        wake.changed.connect (() => { foreach (var t in taskbars ()) t.show_wake (); });
        wake.heard.connect ((session, command) => {
            if (taskbar != null) taskbar.answer_wake (session, command);
            else { session.cancel (); wake.in_turn (false); }
        });
        // the desktop has its own larger sizes for tablet mode (taskbar.vala, start.vala)
        Crimson.Theme.own_touch_sizes = true;
        Crimson.Theme.apply ();
        use_icon_theme ();
        IconTiles.reload ();
        Look.add ();
        Look.taskbar_glass (settings.get_int ("TaskbarOpacity", 60), settings.get_optional ("TaskbarTint") ?? "", settings.accent);
        shutdown.connect (() => {
            wake.stop ();
            foreach (var t in taskbars ()) t.close_voice ();
            if (screenshot == null) leave_tablet ();
        });
        hold ();
    }

    protected override void activate () {
        if (taskbar != null) { taskbar.present (); return; }
        bool inside = screenshot == null && comp.start ();
        if (screenshot == null && !inside)
            message ("not inside redstar-comp ($REDSTAR_COMP_SOCKET): the desktop's windows are ordinary windows");
        if (screenshot == null) desktop = new Desktop (this);
        taskbar = new Taskbar (this, screenshot != null);
        if (inside) {
            comp.take_shortcuts (true);
            comp.accent (settings.accent);
            send_chrome ();
            comp.key.connect (on_key);
            comp.lost.connect (() => { message ("redstar-comp went away"); quit (); });
            comp.tablet_hardware.connect ((touch, reports, folded) => tablet.hardware (touch, reports, folded));
            comp.locked.connect ((on) => { if (on) show_lock (); else hide_lock (); });
            comp.snapped.connect (offer_snap);
            lock_watch.lock_asked.connect (lock_now);
            lock_watch.start.begin ();
            comp.copied.connect ((text) => clips.copied (text));
            clips.put_back.connect ((text) => comp.set_clipboard (text));
            comp.clip_watch (true);
            start_night_light ();
            apply_look (true);
            comp.desktops.switched.connect ((d) => {
                if (task_view != null) return;          // Task View shows it already
                if (desk_sign == null) desk_sign = new DesktopSign (this);
                desk_sign.show_for (d);
            });
            if (Session.ShellSettings.is_session ()) {
                Session.Sounds.play_when_ready.begin (settings, "startup");
                idle.send.connect ((l) => comp.send (l));
                idle.lock_screen.connect (() => session_action ("lock"));
                idle.suspend.connect (() => suspend ());
                comp.idle.connect ((on) => idle.changed (on));
                if (get_dbus_connection () != null) idle.serve_players (get_dbus_connection ());
                idle.apply ();
            }
        }
        if (desktop != null) desktop.show_desktop ();
        taskbar.show_taskbar ();
        if (inside) {
            sync_taskbars ();
            Gdk.Display.get_default ().get_monitors ().items_changed.connect (() => sync_taskbars ());
        }
        if (screenshot != null) {
            Timeout.add (2000, () => { taskbar.save_screenshot (screenshot); quit (); return Source.REMOVE; });
            return;
        }
        service = new Service (this);
        notifier = new NotifyServer (this);
        // Calendar's reminders (the notifications have somewhere to go now)
        if (inside) {
            Timeout.add_seconds (30, () => { remind (); return Source.CONTINUE; });
            remind ();
        }
        clips.changed.connect (() => service.panels_changed ("clipboard"));
        notes.changed.connect (() => {
            service.panels_changed ("notifications");
            foreach (var t in taskbars ()) t.refresh_status ();
        });
        vpns.changed.connect (() => {
            service.panels_changed ("state");
            foreach (var t in taskbars ()) t.refresh_status ();
        });
        if (inside) vpns.watch.begin ();
        work.changed.connect (() => { foreach (var t in taskbars ()) t.show_work (); });
        work.watch.begin ();
        volume.changed.connect (() => { foreach (var t in taskbars ()) t.refresh_status (); });
        volume.watch ();
        keyboard_light.changed.connect ((percent) => {
            if (level_sign == null) level_sign = new LevelSign (this);
            level_sign.show_keyboard_light (percent);
        });
        watch_settings ();
        wake.start ();
        files.warm ();
        start_helpers ();
        // branded programs' icons on the icon theme's key, once the desktop has settled (src/icontiles.vala)
        if (inside) { icon_tiles = new IconTiles (this); icon_tiles.soon (20); }
        if (inside && Environment.get_variable ("REDSTAR_NESTED") == "1")
            say ("Crimson Banner OS", "Crimson Banner OS is in a window",
                 "Its keys and shortcuts reach it while it's in front. Shut down from Start to return to your desktop.");
        if (inside) {
            background = new Background (this);
            background.start (Session.ShellSettings.is_session ());
        }
        tablet.changed.connect (apply_tablet);
        apply_tablet ();
        if (inside) {
            drives = new Drives (this);
            drives.start.begin ();
        }
    }

    // ── tablet mode ──

    /// Tablet mode went on or off, or does something else now: redstar-comp, the programs' controls, the taskbar, the
    /// icons beside it and the on-screen keyboard follow.
    private void apply_tablet () {
        comp.send (tablet.comp_line ());
        Crimson.Theme.set_touch_sizes (tablet.large_controls);
        if (background != null) background.keyboard_follow ();
        foreach (var t in taskbars ()) t.settings_changed ();
        if (desktop != null) desktop.settings_changed ();
        if (service != null) service.panels_changed ("state");
    }

    /// The desktop ends: nothing of tablet mode stays behind for another one.
    private void leave_tablet () {
        Crimson.Theme.set_touch_sizes (false);
        if (background != null && tablet.keyboard && !settings.get_bool ("OnScreenKeyboardAuto", false)) background.keyboard_auto (false);
    }

    /// The glass to redstar-comp: how soft what's behind it is (GlassBlur), and the title bars' material. Glass chrome takes the taskbar's glass tint (TaskbarTint) and opacity
    /// (TaskbarOpacity). High contrast keeps them solid metal, as it keeps the taskbar solid.
    private void send_chrome () {
        comp.blur (settings.get_int ("GlassBlur", 50).clamp (0, 100));
        comp.chrome (settings.get_string ("WindowChrome", "metal") == "glass" && !settings.get_bool ("HighContrast"),
                     Crimson.Theme.taskbar_tint_hex (settings.get_optional ("TaskbarTint") ?? "", settings.accent),
                     settings.get_int ("TaskbarOpacity", 60).clamp (Session.ShellSettings.TASKBAR_OPACITY_MIN, 100));
    }

    /// Settings changed in the file (by Settings, the panels, or another desktop): read again, a moment later.
    private void watch_settings () {
        try {
            settings_monitor = File.new_for_path (settings.path).get_parent ().monitor_directory (FileMonitorFlags.NONE);
            settings_monitor.changed.connect ((f, other, ev) => {
                if (f.get_basename () != "settings.json" && f.get_basename () != "sounds-on") return;
                if (settings_later != 0) Source.remove (settings_later);
                settings_later = Timeout.add (300, () => {
                    settings_later = 0;
                    settings.reload ();
                    Crimson.Theme.apply ();
                    use_icon_theme ();
                    comp.accent (settings.accent);
                    send_chrome ();
                    defaults.load ();
                    if (comp.connected) night.evaluate ();
                    tablet.evaluate ();
                    if (comp.connected) apply_look (false);
                    if (comp.connected && Session.ShellSettings.is_session ()) idle.apply ();
                    if (desktop != null) desktop.settings_changed ();
                    Look.taskbar_glass (settings.get_int ("TaskbarOpacity", 60), settings.get_optional ("TaskbarTint") ?? "", settings.accent);
                    foreach (var t in taskbars ()) t.settings_changed ();
                    wake.refresh ();
                    return Source.REMOVE;
                });
            });
        } catch (Error e) { warning ("settings: %s", e.message); }
    }

    /// The desktop's own folders and files from the icon theme in use, from the first sign-in and when other programs
    /// are left as they are (GTK would only read it from what apply_other_programs wrote for them last time).
    private void use_icon_theme () {
        var icons = Session.LookAndFeel.icon_theme (settings);
        var gtk = Gtk.Settings.get_default ();
        var system = Session.IconTiles.system_dir ();
        if (icons == Session.LookAndFeel.OUR_THEME && system != null) Session.IconTiles.refresh_index (Session.IconTiles.user_dir (), system);
        // Even if the inherited value matches now, give the shell its own
        // explicit setting so a later desktop service cannot replace it.
        if (icons != null && gtk != null) gtk.gtk_icon_theme_name = icons;
    }

    /// The pointer and the keyboard to redstar-comp, the look and the sounds to other programs, and the environment
    /// of what starts from now on: at first all, then what changed (the C# shell's LookAndFeel, SystemSounds and
    /// RegionSettings, applied as Settings set them).
    private void apply_look (bool first) {
        Crimson.Mode mode;
        string accent;
        Crimson.Theme.from_settings (out mode, out accent);
        bool dark = mode == Crimson.Mode.DARK;
        comp.theme (dark);    // the title bars redstar-comp draws (it ignores a theme it already has)
        var mouse = Session.LookAndFeel.mouse_line (settings);
        if (first || mouse != mouse_sig) comp.send (mouse);
        mouse_sig = mouse;
        var touchpad = Session.LookAndFeel.touchpad_line (settings);
        if (first || touchpad != touchpad_sig) comp.send (touchpad);
        touchpad_sig = touchpad;
        var pointer = Session.LookAndFeel.cursor_line (settings);
        var keymap = Session.Keyboard.comp_line (settings) ?? "";
        var look = string.joinv ("\n", Session.LookAndFeel.gtk_keys (settings, dark, settings.get_optional ("GtkTheme"),
                                                                     settings.get_optional ("IconTheme")))
                   + accent + settings.get_string ("QtStyle", "gtk") + (Session.LookAndFeel.styles_other_programs (settings) ? "1" : "0");
        bool sounds_on = Session.Sounds.enabled ();
        var sound = Session.Sounds.theme (settings) + (sounds_on ? "1" : "0");
        if (!first) {
            // at sign-in redstar-comp started with them (crimson-shell --session)
            if (pointer != pointer_sig) comp.send (pointer);
            if (keymap != keymap_sig && keymap != "") comp.send (keymap);
            if (sounds_on && !sound_sig.has_suffix ("1")) Session.Sounds.play (settings, "notify");
        }
        Session.LookAndFeel.apply_environment (settings);
        if (first || look != look_sig) Session.LookAndFeel.apply_other_programs (settings, dark, accent);
        if (!first && background != null) background.keyboard_restyle ();
        // Crimson Banner chosen as the icon theme again: its tiles brought up to date
        if (!first && look != look_sig && icon_tiles != null) icon_tiles.soon (2);
        if (first || sound != sound_sig) Session.Sounds.apply_to_other_programs (settings);
        pointer_sig = pointer;
        keymap_sig = keymap;
        look_sig = look;
        sound_sig = sound;
    }

    /// A notification's sound: not with Do not disturb, nor more than one in two seconds.
    public void note_sound () {
        if (service != null && service.quiet ()) return;
        var now = get_monotonic_time ();
        if (now - last_note_sound < 2 * TimeSpan.SECOND) return;
        last_note_sound = now;
        Session.Sounds.play (settings, "notify");
    }

    /// What the C# shell started beside itself: the password prompt for administrators, and, when this desktop is the
    /// session, the programs that start at sign-in (Settings → Apps → Startup; XDG autostart).
    private void start_helpers () {
        start_program ({ "crimson-polkit-agent" });
        if (!Session.ShellSettings.is_session () || !settings.get_bool ("RunAutostart", true)) return;
        var run = autostart.to_run ();
        foreach (var e in run.data) {
            var app = new Session.App (e.name, e.exec, e.path);
            app.terminal = e.terminal;
            if (!Session.Apps.launch (app)) warning ("autostart: could not start %s", e.file_name);
        }
    }

    /// Night light: the tint sent to redstar-comp, and the schedule looked at every 30 seconds.
    private void start_night_light () {
        night.send.connect ((r, g, b) => {
            comp.night_light.begin (r, g, b, (o, res) => {
                int ok, failed;
                if (comp.night_light.end (res, out ok, out failed)) night.report (ok, failed);
            });
        });
        night.changed.connect (() => { if (service != null) service.panels_changed ("state"); });
        night.evaluate ();
        // redstar-comp keeps the tint until told otherwise: from neutral, the first answer says whether screens take it
        if (night.applied == Session.NightLight.NEUTRAL) night.show (Session.NightLight.NEUTRAL, true);
        Timeout.add_seconds (30, () => { night.evaluate (); return Source.CONTINUE; });
    }

    // ── doing things ──

    /// Starts a program (argv), detached; false when it couldn't.
    public bool start_program (string[] argv) {
        try {
            Process.spawn_async (Environment.get_home_dir (), argv, null, SpawnFlags.SEARCH_PATH, null, null);
            return true;
        } catch (SpawnError e) {
            warning ("could not start %s: %s", argv[0], e.message);
            return false;
        }
    }

    /// Opens an app by its pin ("files", "rs:files", "linux:…"), with files for it to open.
    public bool open_app (string id, string[] files = {}) {
        var app = apps.find (id);
        if (app != null) return Session.Apps.launch (app, files);
        warning ("no program for %s", id);
        return false;
    }

    /// Opens a file or a folder in what it's for (a folder in Files, a program's .desktop file runs it).
    public void open_path (string path) {
        if (path.has_suffix (".desktop")) {
            var app = Session.Apps.parse (path);
            if (app != null) { Session.Apps.launch (app); return; }
        }
        if (FileUtils.test (path, FileTest.IS_DIR)) { if (!open_app ("files", { path })) start_program ({ "xdg-open", path }); return; }
        // Settings → Apps → Default apps: ours, the program chosen, or the system's choice
        var kind = Session.DefaultApps.kind_for (path);
        if (kind != null) {
            var choice = defaults.choice (kind);
            if (choice == "redstar") {
                var ours = Session.DefaultApps.KINDS[Session.DefaultApps.index_of (kind), 3];
                if (apps.find (ours) != null && open_app (ours, { path })) return;
            } else if (choice.has_suffix (".desktop")) {
                var app = Session.Apps.parse (choice);
                if (app != null && Session.Apps.launch (app, { path })) return;
            }
        }
        if (Session.WindowsProgram.matches (path)) {
            if (!Session.WindowsProgram.open (apps, path)) explain_windows_program.begin (path);
            return;
        }
        try { AppInfo.launch_default_for_uri (File.new_for_path (path).get_uri (), null); }
        catch (Error e) { start_program ({ "xdg-open", path }); }
    }

    /// Nothing here opens Windows programs: why, and what to do instead. Bottles is only suggested, never installed
    /// without a person asking for it in Software.
    private async void explain_windows_program (string path) {
        var what = Session.WindowsProgram.is_installer (path) ? "installer" : "program";
        var answer = yield Crimson.ask (null, "“%s” is a Windows %s".printf (Path.get_basename (path), what),
            "It wasn't made for this system. Software may have the same program for Crimson Banner OS, or a free one that does " +
            "the same job.\n\nBottles is a free program that runs many Windows programs, though not all of them. Once it's " +
            "installed, open this file again.",
            { "Cancel", "Open Software", "Find Bottles" });
        if (answer == 1) start_program ({ "crimson-software" });
        else if (answer == 2) start_program ({ "crimson-software", "--search", "Bottles" });
    }

    /// Opens a link: a web page in the browser chosen in Settings → Apps → Default apps (Crimson Online unless
    /// another was chosen), a file: link as its file, anything else (mailto:, …) in the desktop's default program.
    public void open_uri (string uri) {
        var scheme = (Uri.peek_scheme (uri) ?? "").down ();
        if (scheme == "file") { var path = File.new_for_uri (uri).get_path (); if (path != null) { open_path (path); return; } }
        if (scheme == "http" || scheme == "https") {
            var choice = defaults.choice ("web");
            if (choice == "redstar") {
                var ours = Session.DefaultApps.KINDS[Session.DefaultApps.index_of ("web"), 3];
                if (apps.find (ours) != null && open_app (ours, { uri })) return;
            } else if (choice.has_suffix (".desktop")) {
                var app = Session.Apps.parse (choice);
                if (app != null && Session.Apps.launch (app, { uri })) return;
            }
        }
        try { AppInfo.launch_default_for_uri (uri, null); }
        catch (Error e) { if (!start_program ({ "xdg-open", uri })) warning ("couldn't open %s: %s", uri, e.message); }
    }

    // ── notifications (notify.vala) ──

    /// Pops a new one up, unless Do not disturb is on (it waits in the sidebar).
    public void toast (Session.Note n) {
        if (screen_locked || (service != null && service.quiet ())) return;
        if (toast_window == null) toast_window = new Toast (this);
        toast_window.show_note (n);
    }

    /// It went (opened, dismissed, closed by its program): the pop-up goes if it's the one shown.
    public void toast_gone (uint id) {
        if (toast_window != null && toast_window.showing == id) toast_window.hide_toast ();
    }

    /// Clicking a notification: the program's own "default" action, or else the program; then it goes.
    public void open_note (Session.Note n) {
        if (notifier == null) return;
        if (n.has_default ()) { notifier.invoke (n, "default"); return; }
        var app = app_of_note (n);
        if (app != null) Session.Apps.launch (app);
        notifier.gone (n, NotifyServer.DISMISSED);
    }

    /// The program a notification came from: by its desktop-entry hint, else by the name it gave.
    public Session.App? app_of_note (Session.Note n) {
        if (n.entry != "") {
            var app = apps.find ("app:" + n.entry);
            if (app != null) return app;
        }
        if (n.app != "") foreach (var a in apps.all ()) if (a.name.down () == n.app.down ()) return a;
        return null;
    }

    /// Settings at a page (Start's search, the account in Start's foot).
    /// A page, or a setting on one ("Mouse/Pointer speed").
    public void open_settings (string page) {
        if (page == "Wallpapers" && start_program ({ "crimson-wallpaper" })) return;
        if (!start_program ({ "crimson-settings", "crimson-settings:" + Uri.escape_string (page, null, true) })) open_app ("settings");
    }

    // ── the lock screen (lock.vala) ──

    private LockScreen? lock_screen = null;
    public bool screen_locked { get { return lock_screen != null; } }
    private LockWatch lock_watch = new LockWatch ();

    /// Locks the session: redstar-comp covers the screens at once, then says "locked", and the lock screen shows.
    /// Outside redstar-comp nothing could keep other windows off a lock screen, so logind is asked instead.
    /// Sleep: the lock screen first (when Settings says so), drawn before the screen goes.
    /// Switch user is offered only as the login session with Crimson Banner's login screen installed
    /// (crimson-switch-user, packaging/greeter): in a window on another desktop there's no one else to switch to.
    public static bool can_switch_user () {
        return Session.ShellSettings.is_session () && Environment.find_program_in_path ("crimson-switch-user") != null;
    }

    /// Switch user: locked first, always, so whoever comes back finds this desktop as it was and only its own
    /// password opens it; then crimson-switch-user brings up the login screen on another console.
    public void switch_user () {
        session_action ("lock");
        Timeout.add (400, () => { start_program ({ "crimson-switch-user" }); return Source.REMOVE; });
    }

    /// What Start's Power and Start's menu (Super+X) offer: a name, then what power_act takes, and so on.
    /// Sleep as on Windows, only as the session: in a window on another desktop the computer isn't ours to stop.
    public string[] power_acts () {
        string[] acts = { "Lock", "lock" };
        // Switch user with Crimson Banner's login screen, to let someone else sign in while this stays signed in
        if (can_switch_user ()) { acts += "Switch user"; acts += "switchuser"; }
        acts += "Log off"; acts += "logoff";
        if (Session.ShellSettings.is_session ()) { acts += "Sleep"; acts += "sleep"; }
        foreach (var a in new string[] { "Restart", "restart", "Shut down", "shutdown" }) acts += a;
        return acts;
    }

    public void power_act (string what) {
        if (what == "sleep") suspend ();
        else if (what == "switchuser") switch_user ();
        else session_action (what);
    }

    public void suspend () {
        bool lock_first = settings.get_bool ("LockOnScreenOff", true);
        if (lock_first) session_action ("lock");
        Timeout.add (lock_first ? 600 : 0, () => {
            if (!start_program ({ "systemctl", "suspend" })) start_program ({ "loginctl", "suspend" });
            return Source.REMOVE;
        });
    }

    public void lock_now () {
        foreach (var t in taskbars ()) t.close_voice ();
        if (comp.connected) comp.lock ();
        else start_program ({ "loginctl", "lock-session" });
    }

    private void show_lock () {
        if (lock_screen != null) return;
        foreach (var t in taskbars ()) t.close_voice ();
        if (task_view != null) task_view.finish ();
        end_switcher (false);
        if (toast_window != null) toast_window.hide_toast ();
        lock_screen = new LockScreen (this);
        wake.refresh ();
        lock_screen.unlocked.connect (() => comp.unlock ());
        lock_screen.present ();
        lock_watch.hint (true);
    }

    private void hide_lock () {
        if (lock_screen == null) return;
        lock_screen.finish ();
        lock_screen = null;
        wake.refresh ();
        lock_watch.hint (false);
    }

    /// Lock, log off, restart, shut down (Start's Power), and the panels' other buttons (service.vala).
    public void session_action (string what) {
        if (service != null) service.action (what);
        else if (what == "lock") lock_now ();
        else if (what == "logoff") quit ();
        else if (what == "switchuser" && can_switch_user ()) switch_user ();
    }

    private void save_settings () {
        try { settings.save (); } catch (Error e) { warning ("settings: %s", e.message); }
    }

    /// The taskbar's pins hold app ids ("files", "linux:<.desktop file>").
    public bool is_taskbar_pinned (string id) { return id in settings.pinned_apps; }

    public void toggle_taskbar_pin (string id) {
        string[] pins = {};
        bool was = false;
        foreach (var p in settings.pinned_apps) { if (p == id) was = true; else pins += p; }
        if (!was) pins += id;
        settings.set_strv ("PinnedApps", pins);
        save_settings ();
        foreach (var t in taskbars ()) t.rebuild ();
    }

    /// A pinned button dragged (or moved from its menu) to be the to-th pinned button.
    public void move_taskbar_pin (string id, int to) {
        settings.set_strv ("PinnedApps", Session.Tasks.move_pin (settings.pinned_apps, apps, id, to));
        save_settings ();
        foreach (var t in taskbars ()) t.rebuild ();
    }

    /// Start's tiles (and StartPins beside them, for the C# shell) hold Start's keys (Session.Apps.start_key).
    public Session.Tiles start_tiles () {
        return Session.Tiles.load (settings.get_strv ("StartTiles"), settings.has ("StartPins") ? settings.start_pins : null);
    }

    public void save_tiles (Session.Tiles tiles) {
        tiles.tidy ();
        settings.set_strv ("StartTiles", tiles.to_lines ());
        settings.set_strv ("StartPins", tiles.keys ());
        save_settings ();
    }

    public bool is_start_pinned (string key) { return start_tiles ().has (key); }

    public void toggle_start_pin (string key) {
        var tiles = start_tiles ();
        if (!tiles.unpin (key)) tiles.pin (key);
        save_tiles (tiles);
    }

    public void note_recent (string key) {
        settings.set_strv ("RecentApps", Session.Apps.push_front (settings.recent_apps, key, 8));
        save_settings ();
    }

    /// One of the panels (crimson-panels): its right edge by the screen's right, above the taskbar (the one it was
    /// opened from, else the one on the active window's screen). quick: the sidebar with the keyboard on Quick Settings.
    public void panel (string name, Taskbar? from = null, bool quick = false) {
        int anchor, height;
        (from ?? here ()).panel_place (out anchor, out height);
        // the sidebar lists what the pop-up shows: it goes
        if (name == "sidebar" && toast_window != null) toast_window.hide_toast ();
        if (name == "sidebar") {
            string[] argv = { "crimson-panels", name, "--at", anchor.to_string (), "--height", height.to_string () };
            if (quick) argv += "--quick";
            start_program (argv);
        }
        else if (name == "power") start_program ({ "crimson-panels", name, "--at", "0" });
        else start_program ({ "crimson-panels", name, "--at", anchor.to_string () });
    }

    /// Volume up (positive), down, or 0 to mute or unmute; then a sign shows the new level.
    public void step_volume (int delta) {
        step_volume_async.begin (delta);
    }

    private async void step_volume_async (int delta) {
        string[] argv = delta == 0 ? new string[] { "pactl", "set-sink-mute", "@DEFAULT_SINK@", "toggle" }
            : new string[] { "pactl", "set-sink-volume", "@DEFAULT_SINK@", "%s%d%%".printf (delta > 0 ? "+" : "-", delta.abs ()) };
        try {
            var p = new Subprocess.newv (argv, SubprocessFlags.STDOUT_SILENCE | SubprocessFlags.STDERR_SILENCE);
            yield p.wait_async ();
        } catch (Error e) { warning ("could not start pactl: %s", e.message); }
        yield volume.read ();
        if (volume.level < 0) return;
        if (level_sign == null) level_sign = new LevelSign (this);
        level_sign.show_volume (volume.level, volume.muted);
    }

    /// Every window on this desktop minimised, or (again) back.
    private uint64[] hidden_by_show_desktop = {};
    /// Whether Show desktop has the windows hidden (the taskbar's menu then offers them back).
    public bool desktop_shown { get { return hidden_by_show_desktop.length > 0; } }

    /// A switch of the desktop's own (the taskbar's menu): saved, and the settings watcher applies it.
    public void set_shell_setting (string key, string value) {
        if (value == "true" || value == "false") settings.set_bool (key, value == "true");
        else settings.set_string (key, value);
        try { settings.save (); } catch (Error e) { warning ("settings: %s", e.message); }
        foreach (var t in taskbars ()) t.settings_changed ();
        wake.refresh ();
    }
    public void show_desktop_toggle () {
        if (hidden_by_show_desktop.length > 0) {
            foreach (var id in hidden_by_show_desktop) comp.activate (id);
            hidden_by_show_desktop = {};
            return;
        }
        minimise_all ();
    }

    /// Super+M: every window on this desktop minimised, and Show desktop then brings them all back.
    private void minimise_all () {
        uint64[] hid = {};
        foreach (var w in comp.windows.by_use ())
            if (!w.minimized && comp.desktops.on_current (w.id)) { comp.snap (w.id, "minimize"); hid += w.id; }
        // the one used last comes back last, on top
        uint64[] back = {};
        foreach (var id in hidden_by_show_desktop) if (!(id in hid)) back += id;
        for (int i = hid.length - 1; i >= 0; i--) back += hid[i];
        hidden_by_show_desktop = back;
    }

    /// Print (the whole screen) and Shift+Print (the active window, by the frame redstar-comp gave: "x,y wxh"):
    /// a picture in Pictures/Screenshots, with grim (Wayland's screen copy, which sees X11 windows too).
    private void screenshot_now (string? geometry) {
        var pictures = Environment.get_user_special_dir (UserDirectory.PICTURES) ?? Path.build_filename (Environment.get_home_dir (), "Pictures");
        var dir = Path.build_filename (pictures, "Screenshots");
        DirUtils.create_with_parents (dir, 0755);
        var file = Path.build_filename (dir, new DateTime.now_local ().format ("Screenshot %Y-%m-%d %H-%M-%S.png"));
        string[] argv = { "grim" };
        if (geometry != null) { argv += "-g"; argv += geometry; }
        argv += file;
        // Keep grim a direct child so redstar-comp can verify the requesting session.
        try {
            var shot = new Subprocess.newv (argv, SubprocessFlags.NONE);
            shot.wait_async.begin (null, (o, r) => {
                try { shot.wait_async.end (r); } catch (Error e) { warning ("%s", e.message); }
            });
        } catch (Error e) { start_program ({ "crimson-screenshot" }); }
    }

    // ── the global shortcuts (redstar-comp's "key" lines; the names are Services/X11Desktop.cs's) ──


    private void on_key (string name, string detail) {
        var active = comp.windows.active;
        switch (name) {
            case "start": case "search": here ().toggle_start (); break;
            case "focus-tray": if (taskbar != null) taskbar.focus_bar (true); break;
            case "focus-taskbar": here ().focus_bar (); break;
            case "sidebar": panel ("sidebar"); break;
            case "quick-settings": panel ("sidebar", null, true); break;
            case "quick-menu": here ().toggle_quick_menu (); break;
            case "settings": open_app ("settings"); break;
            case "displays": open_settings ("Displays"); break;
            case "task-manager": open_app ("taskmgr"); break;
            case "clipboard": panel ("clipboard"); break;
            case "emoji": panel ("emoji"); break;
            case "power-menu": panel ("power"); break;
            case "desktop": show_desktop_toggle (); break;
            case "minimize-all": minimise_all (); break;
            case "files": open_app ("files"); break;
            case "terminal": open_app ("terminal"); break;
            case "screenshot": screenshot_now (null); break;
            case "screenshot-area": start_program ({ "crimson-screenshot", "--area" }); break;
            case "screenshot-window": screenshot_now (detail != "" ? detail : null); break;
            case "volume-up": step_volume (5); break;
            case "volume-down": step_volume (-5); break;
            case "volume-mute": step_volume (0); break;
            case "keyboard-light-up": keyboard_light.step (1); break;
            case "keyboard-light-down": keyboard_light.step (-1); break;
            case "snap-left": if (active != 0) comp.snap (active, "left"); break;
            case "snap-right": if (active != 0) comp.snap (active, "right"); break;
            case "maximize": if (active != 0) comp.snap (active, "maximize"); break;
            case "minimize": if (active != 0) comp.snap (active, "minimize"); break;
            case "desktop-next": comp.desktops.next (); break;
            case "desktop-prev": comp.desktops.previous (); break;
            case "desktop-new": var d = comp.desktops.add (); if (d >= 0) comp.desktops.switch_to (d); break;
            case "desktop-close": comp.desktops.close (comp.desktops.current); break;
            case "desktop-move-next": case "desktop-move-prev":
                int to = comp.desktops.current + (name == "desktop-move-next" ? 1 : -1);
                if (active != 0 && to >= 0 && to < comp.desktops.count) { comp.desktops.move (active, to); comp.desktops.switch_to (to); comp.activate (active); }
                break;
            // Alt+Tab: the switcher (switcher.vala); redstar-comp sends every key while it's open
            case "switcher-open": case "switcher-open-prev": open_switcher (name == "switcher-open-prev"); break;
            case "switcher-next": if (switcher != null) switcher.move (1); break;
            case "switcher-prev": if (switcher != null) switcher.move (-1); break;
            case "switcher-commit": end_switcher (true); break;
            case "switcher-cancel": end_switcher (false); break;
            case "task-view": toggle_task_view (); break;
            case "lock": lock_now (); break;
            case "screen-reader": if (background != null) background.toggle_reader.begin (); break;
            case "keyboard": if (background != null) background.toggle_keyboard.begin (); break;
            case "super-down": case "super-up": here ().super_held (name == "super-down"); break;
            default:
                // a finger swept in from an edge of the screen: what that edge is for (Settings → Tablet mode)
                if (name.has_prefix ("edge-")) {
                    var act = tablet.action_for (name.substring (5));
                    // Start fills the screen: it makes way for what's asked for next (the keyboard types into it)
                    if (act != "start" && act != "keyboard" && act != "none") foreach (var t in taskbars ()) t.close_start ();
                    on_key (act, "");
                    break;
                }
                if (name.has_prefix ("taskbar-")) here ().press_number (int.parse (name.substring (8)));
                break;
        }
    }

    // ── a taskbar on each screen ──

    /// Every screen's taskbar, the first screen's first.
    public Taskbar[] taskbars () {
        Taskbar[] all = {};
        if (taskbar != null) all += taskbar;
        foreach (var t in more_taskbars) all += t;
        return all;
    }

    /// The screens with a taskbar.
    public string[] taskbar_screens () {
        string[] list = {};
        foreach (var t in taskbars ()) if (t.screen != "") list += t.screen;
        return list;
    }

    /// Restart, on another desktop: this desktop starts again (a moment after this one has gone, on the same desktop).
    public void relaunch () {
        var me = Environment.find_program_in_path ("crimson-shell") ?? "crimson-shell";
        string[] env = Environ.get ();
        var host_display = Environment.get_variable ("REDSTAR_HOST_DISPLAY");
        var host_wayland = Environment.get_variable ("REDSTAR_HOST_WAYLAND_DISPLAY");
        if (Environment.get_variable ("REDSTAR_NESTED") == "1") {
            // back on the other desktop: its display, not redstar-comp's
            foreach (var name in new string[] { "REDSTAR_COMP_SOCKET", "REDSTAR_COMPOSITOR_RUNNING", "REDSTAR_NESTED", "REDSTAR_NESTED_MODE",
                                                "DISPLAY", "WAYLAND_DISPLAY" })
                env = Environ.unset_variable (env, name);
            if (host_display != null && host_display != "") env = Environ.set_variable (env, "DISPLAY", host_display);
            if (host_wayland != null && host_wayland != "") env = Environ.set_variable (env, "WAYLAND_DISPLAY", host_wayland);
        }
        try {
            Process.spawn_async (Environment.get_home_dir (), { "sh", "-c", "sleep 1; exec \"$0\"", me }, env, SpawnFlags.SEARCH_PATH, null, null);
        } catch (SpawnError e) { warning ("restart: %s", e.message); return; }
        quit ();
    }

    /// One of the shell's own notifications (when it shows them), else the log.
    public void say (string app, string title, string body, string? button = null, owned NotifyServer.Act? act = null) {
        if (notifier != null) notifier.say (app, title, body, button, (owned) act);
        else message ("%s: %s", title, body);
    }

    /// The taskbar on the active window's screen (Super opens its Start), else the first.
    public Taskbar here () {
        var w = comp.windows.get_by_id (comp.windows.active);
        if (w != null && w.screen != "") foreach (var t in more_taskbars) if (t.screen == w.screen) return t;
        return taskbar;
    }

    /// One taskbar on each screen: the first stays (it moves if its screen went), the others come and go with theirs.
    private void sync_taskbars () {
        string[] screens = {};
        var monitors = Gdk.Display.get_default ().get_monitors ();
        for (uint i = 0; i < monitors.get_n_items (); i++) {
            var m = (Gdk.Monitor) monitors.get_item (i);
            var c = m.connector;
            if (c != null && c != "" && !(c in screens)) screens += c;
        }
        if (screens.length == 0 || taskbar == null) return;
        taskbar.move_to (screens[0]);
        var others = screens[1:screens.length];
        sync_desktops (screens[0], others);
        Taskbar[] keep = {};
        foreach (var t in more_taskbars) {
            if (t.screen in others) keep += t;
            else t.destroy ();
        }
        foreach (var c in others) {
            bool has = false;
            foreach (var t in keep) if (t.screen == c) has = true;
            if (has) continue;
            var bar = new Taskbar (this, false, c, false);
            bar.show_taskbar ();
            keep += bar;
        }
        more_taskbars = keep;
        // which windows each shows depends on which screens have one
        foreach (var t in taskbars ()) t.rebuild ();
    }

    /// The wallpaper on every screen: the first desktop follows the first screen, the others mirror it.
    private void sync_desktops (string first, string[] others) {
        if (desktop == null) return;
        desktop.move_to (first);
        Desktop[] keep = {};
        foreach (var d in more_desktops) {
            if (d.screen in others) keep += d;
            else d.destroy ();
        }
        foreach (var c in others) {
            bool has = false;
            foreach (var d in keep) if (d.screen == c) has = true;
            if (has) continue;
            var d = new Desktop (this, desktop, c);
            d.show_desktop ();
            keep += d;
        }
        more_desktops = keep;
    }

    // ── Snap Assist ──

    private SnapAssist? snap_assist = null;

    /// A window was dropped at a side or a corner: the others for the half left over.
    private void offer_snap (uint64 id, string zone) {
        if (snap_assist != null) { snap_assist.finish (); snap_assist = null; }
        var fill = Session.Switching.snap_remaining (zone);
        if (fill == null || !settings.get_bool ("SnapAssist", true)) return;
        // after the rest of what redstar-comp said with it (the window's screen, if it moved to another)
        Idle.add (() => {
            var offers = Session.Switching.snap_offers (comp.windows, comp.desktops, id);
            var w = comp.windows.get_by_id (id);
            Gdk.Rectangle g = Gdk.Rectangle ();
            if (offers.length == 0 || !screen_area (w != null ? w.screen : "", out g)) return Source.REMOVE;
            var assist = new SnapAssist (this, offers, fill);
            assist.ended.connect ((a) => { if (snap_assist == a) snap_assist = null; });
            snap_assist = assist;
            assist.open (fill == "left" ? g.x + g.width / 4 : g.x + g.width * 3 / 4);
            return Source.REMOVE;
        });
    }

    /// A click on the desktop or a taskbar: Snap Assist goes.
    public void decline_snap () {
        if (snap_assist != null) snap_assist.finish ();
    }

    /// A screen's place in the layout, by its connector (else the first screen's).
    private bool screen_area (string connector, out Gdk.Rectangle area) {
        area = Gdk.Rectangle ();
        var monitors = Gdk.Display.get_default ().get_monitors ();
        Gdk.Monitor? found = null;
        for (uint i = 0; i < monitors.get_n_items () && found == null; i++) {
            var m = (Gdk.Monitor) monitors.get_item (i);
            if (m.connector == connector) found = m;
        }
        if (found == null && monitors.get_n_items () > 0) found = (Gdk.Monitor) monitors.get_item (0);
        if (found == null) return false;
        area = found.geometry;
        return true;
    }

    private Switcher? switcher = null;
    private TaskView? task_view = null;
    private DesktopSign? desk_sign = null;
    private LevelSign? level_sign = null;
    private Session.KeyboardLight keyboard_light = new Session.KeyboardLight ();
    private IconTiles? icon_tiles = null;

    /// Calendar's reminders: an event with a time, when it comes (within ten minutes), once.
    private void remind () {
        if (notifier == null) return;           // not taken until they can be told
        foreach (var text in Session.Live.take_due (Session.Paths.config_file ("events.json"), new DateTime.now_local (), settings.clock_24h)) {
            say ("Calendar", "Reminder", text);
        }
    }

    private void open_switcher (bool backwards) {
        end_switcher (false);
        var list = Session.Switching.alt_tab (comp.windows, comp.desktops, settings.get_bool ("AltTabAllDesktops"));
        if (list.length == 0) { comp.switcher_end (); return; }
        if (task_view != null) task_view.finish ();
        bool all = settings.get_bool ("AltTabAllDesktops");
        switcher = new Switcher (this, list, Session.Switching.start (list.length, backwards),
                                 settings.get_string ("AltTabStyle", "standard"), all);
        switcher.picked.connect ((w) => { comp.switcher_end (); end_switcher (true); });
        switcher.open ();
    }

    /// Alt let go (or a tile clicked): to the window chosen; Esc: nowhere.
    private void end_switcher (bool go) {
        if (switcher == null) return;
        var w = go ? switcher.chosen () : null;
        switcher.finish ();
        switcher = null;
        if (w != null) comp.activate (w.id);
    }

    /// Super+Tab, the taskbar's button and ShowTaskView: opens Task View, or closes it when it's open.
    public void toggle_task_view () {
        if (task_view != null) { task_view.finish (); return; }
        task_view = new TaskView (this);
        task_view.closed.connect (() => task_view = null);
        task_view.open ();
    }

    /// A window's icon: its program's (found by its app id or class), else its initial.
    public Gtk.Image window_icon (Session.Win w, int size) {
        var app = apps.for_window (w.app_id);
        return Icons.app (app, size, w.app_id, w.title != "" ? w.title : w.app_id);
    }
}

}

/// `crimson-shell --session` (the login screen's entry): the settings that must be there before redstar-comp starts,
/// then redstar-comp with this desktop inside it. Nested (on another desktop): the same in a window there, as the
/// C# shell's InputIsolation did, without being the session (no autostart, no idle sleep, Shut down closes it).
int start_session (string self, bool nested = false) {
    var settings = new Session.Settings ();
    var env = Session.SessionEnv.build (settings);
    if (nested) Session.SessionEnv.nest (env, Environment.get_variable ("DISPLAY"), Environment.get_variable ("WAYLAND_DISPLAY"));
    Session.SessionEnv.apply (env);
    var me = self.contains ("/") ? self : (Environment.find_program_in_path (self) ?? self);
    string[] argv = { "redstar-comp", "--", me, null };
    Posix.execvp ("redstar-comp", argv);
    printerr ("crimson-shell: could not start redstar-comp: %s\n", Posix.strerror (Posix.errno));
    return 1;
}

int main (string[] args) {
    string? shot = null;
    bool windows = false;
    string[] pass = { args[0] };
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--screenshot" && i + 1 < args.length) shot = args[++i];
        else if (args[i] == "--version") { print ("crimson-shell %s\n", Shell.VERSION); return 0; }
        else if (args[i] == "--session") return start_session (args[0]);
        else if (args[i] == "--windows") windows = true;
        else pass += args[i];
    }
    // started on another desktop: inside redstar-comp, in a window there
    if (shot == null && !windows && Session.SessionEnv.should_nest ()) return start_session (args[0], true);
    Environment.set_variable ("XDG_CURRENT_DESKTOP", Environment.get_variable ("XDG_CURRENT_DESKTOP") ?? "RedStar", false);
    // Keep the temporary defaults alive until the shell leaves the session.
    Session.LookAndFeel.KdeDefaults? kde = null;
    if (shot == null && !windows && Environment.get_variable ("REDSTAR_COMP_SOCKET") != null &&
        Session.ShellSettings.is_session () && Environment.find_program_in_path ("kded6") != null &&
        Session.LookAndFeel.styles_other_programs (new Session.Settings ())) {
        try {
            kde = new Session.LookAndFeel.KdeDefaults (Environment.get_user_runtime_dir (), Environment.get_variable ("XDG_CONFIG_DIRS"));
            Environment.set_variable ("XDG_CONFIG_DIRS", kde.search_path, true);
        } catch (FileError e) { warning ("KDE session defaults: %s", e.message); }
    }
    // GTK can activate the portal for desktop settings as soon as it opens the display.
    if (shot == null && !windows && Environment.get_variable ("REDSTAR_COMP_SOCKET") != null)
        Session.Portal.write_configs (Environment.get_user_config_dir ());
    return new Shell.Desk (shot).run (pass);
}

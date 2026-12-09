// SPDX-License-Identifier: GPL-3.0-or-later
// The shell's panels, in GTK: Quick Settings, the notification centre, the clock's calendar, the clipboard history
// and Ctrl+Alt+Delete's menu. The shell starts this program with the panel and where it goes:
//   crimson-panels quick|notifications|calendar|clipboard|power [--at X] [--sample] [--light] [--screenshot FILE]
//   --at X   the x of the panel's right edge, at the taskbar (0, or none: centred on the screen)
// One program answers them all, and stays a few minutes after the last panel closes, so the next opens at once.
// Asking for the panel that's open closes it, as a second click on its taskbar button does. A panel closes when
// something else is clicked, and with Escape.
// What a panel shows, and what its buttons do, are the shell's (org.redstaros.Shell: PanelState, Notifications,
// ClipboardItems, PanelAction, ClipboardAction; it says PanelsChanged when a list changes). Where it goes is
// redstar-comp's (a "panel" role, sent here) or redstar-wm's (the _REDSTAR_PANEL property).
using Utility;

int main (string[] args) {
    bool alone = false;
    foreach (var a in args) if (a == "--sample" || a == "--screenshot") alone = true;
    return new PanelsApp (alone).run (args);
}

class PanelsApp : Gtk.Application {
    private PanelWindow? open_panel;
    private string last_closed = "";
    private int64 closed_at;
    private bool looked;

    public PanelsApp (bool alone) {
        Object (application_id: "org.redstaros.Panels",
                flags: alone ? ApplicationFlags.HANDLES_COMMAND_LINE | ApplicationFlags.NON_UNIQUE : ApplicationFlags.HANDLES_COMMAND_LINE);
        inactivity_timeout = 300000;      // five minutes after the last panel: the next one opens at once
    }

    public override int command_line (ApplicationCommandLine cl) {
        var argv = cl.get_arguments ();
        string panel = "quick";
        int at = 0;
        bool sample = false, light = false;
        string? shot = null;
        for (int i = 1; i < argv.length; i++) {
            if (argv[i] == "--at" && i + 1 < argv.length) at = int.parse (argv[++i]);
            else if (argv[i] == "--sample") sample = true;
            else if (argv[i] == "--light") light = true;
            else if (argv[i] == "--screenshot" && i + 1 < argv.length) shot = argv[++i];
            else if (!argv[i].has_prefix ("--")) panel = argv[i];
        }
        if (!Panels.known (panel)) {
            cl.printerr ("crimson-panels: no panel called %s (%s)\n", panel, string.joinv (", ", Panels.NAMES));
            return 2;
        }
        if (!looked || sample) { prepare_look (light); looked = true; }
        else Crimson.Theme.apply ();         // the person may have changed it since the last panel
        open (panel, at, sample, shot);
        return 0;
    }

    private void open (string panel, int at, bool sample, string? shot) {
        if (open_panel != null) {
            bool same = open_panel.panel == panel;
            open_panel.close ();
            if (same) return;                // its button again: closed
        } else if (panel == last_closed && get_monotonic_time () - closed_at < 400000) {
            return;   // the click on its button took the focus, which closed it: that click meant "close"
        }
        var w = new PanelWindow (this, panel, at, sample);
        open_panel = w;
        w.close_request.connect (() => {
            if (open_panel == w) { open_panel = null; last_closed = panel; closed_at = get_monotonic_time (); }
            return false;
        });
        w.present ();
        if (shot != null) Timeout.add (1500, () => { Crimson.save_screenshot (w, shot); quit (); return Source.REMOVE; });
    }
}

// ── the shell, over the session bus ──

async Variant? shell_ask (string method, Variant? args = null) {
    try {
        var bus = yield Bus.get (BusType.SESSION);
        return yield bus.call ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell", method, args,
                               null, DBusCallFlags.NO_AUTO_START, 3000, null);
    } catch (Error e) {
        warning ("%s: %s", method, e.message);
        return null;
    }
}

HashTable<string, string> state_of (Variant? v) {
    var t = new HashTable<string, string> (str_hash, str_equal);
    if (v == null) return t;
    var it = v.get_child_value (0).iterator ();
    string key, value;
    while (it.next ("{ss}", out key, out value)) t[key] = value;
    return t;
}

string get_or (HashTable<string, string> t, string key, string fallback = "") {
    var v = t[key];
    return v ?? fallback;
}

/// The state a sample panel shows (CI's pictures).
HashTable<string, string> sample_state () {
    var t = new HashTable<string, string> (str_hash, str_equal);
    t["user"] = "comrade"; t["host"] = "crimson-desk"; t["avatar"] = "";
    t["dark"] = "true"; t["dnd"] = "false"; t["nightlight"] = "true"; t["nightlight-status"] = "On until 07:00";
    t["desktops"] = "2"; t["network-kind"] = "wifi"; t["network"] = "192.168.1.24";
    t["battery"] = "76"; t["charging"] = "true"; t["session"] = "true"; t["clock24h"] = "true";
    return t;
}

// ── the window every panel is ──

delegate void Press ();

class PanelWindow : Gtk.ApplicationWindow {
    public string panel;
    private int at;
    private bool sample;
    private bool was_active;
    private uint changed_id;
    private DBusConnection? bus;
    private Gtk.Box content = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
    private HashTable<string, string> state = new HashTable<string, string> (str_hash, str_equal);
    private uint ticking;

    public PanelWindow (Gtk.Application app, string panel, int at, bool sample) {
        Object (application: app, title: Panels.title_of (panel));
        this.panel = panel;
        this.at = at;
        this.sample = sample;
        decorated = false;
        resizable = false;
        add_css_class ("crimson-panel");
        add_panel_css ();
        content.margin_start = content.margin_end = 16;
        content.margin_top = content.margin_bottom = 16;
        content.width_request = panel == "power" ? 300 : panel == "calendar" ? 340 : panel == "quick" ? 352 : 372;
        child = content;

        // Escape closes it, and so does a click anywhere else (the focus leaving it)
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((val, code, mods) => {
            if (val == Gdk.Key.Escape) { close (); return true; }
            return false;
        });
        ((Gtk.Widget) this).add_controller (keys);
        notify["is-active"].connect (() => {
            if (is_active) was_active = true;
            else if (was_active && !sample) close ();
        });
        ((Gtk.Widget) this).destroy.connect (() => {
            if (ticking != 0) Source.remove (ticking);
            if (bus != null && changed_id != 0) bus.signal_unsubscribe (changed_id);
        });

        // where it goes
        place ();
        if (sample) { state = sample_state (); build (); }
        else load.begin ();
    }

    /// redstar-comp (Wayland): a role, by this process and the panel's title; redstar-wm (X11): a property.
    private void place () {
        var display = Gdk.Display.get_default ();
        if (display != null && display.get_type ().name () == "GdkWaylandDisplay") {
            var path = Environment.get_variable ("REDSTAR_COMP_SOCKET");
            if (path == null || path == "") return;
            try {
                var conn = new SocketClient ().connect (new UnixSocketAddress (path));
                var line = "role\tpanel\t%d\t%s\t%d\t0\t0\t0\n".printf ((int) Posix.getpid (), title, at);
                size_t written;
                conn.output_stream.write_all (line.data, out written);
                conn.close ();
            } catch (Error e) { warning ("redstar-comp: %s", e.message); }
            return;
        }
        ((Gtk.Widget) this).realize.connect (() => {
            var surface = get_surface () as Gdk.X11.Surface;
            if (surface == null) return;
            surface.set_utf8_property ("_REDSTAR_PANEL", at.to_string ());
            surface.set_skip_taskbar_hint (true);
            surface.set_skip_pager_hint (true);
        });
    }

    private async void load () {
        state = state_of (yield shell_ask ("PanelState"));
        build ();
        if (panel == "notifications" || panel == "clipboard") {
            try {
                bus = yield Bus.get (BusType.SESSION);
                changed_id = bus.signal_subscribe (null, "org.redstaros.Shell", "PanelsChanged", "/org/redstaros/Shell", null,
                    DBusSignalFlags.NONE, (c, sender, path, iface, name, args) => {
                        string what;
                        args.get ("(s)", out what);
                        if (what == panel) build ();
                    });
            } catch (Error e) { }
        }
    }

    private void act (string action, bool then_close = true) {
        if (!sample) shell_ask.begin ("PanelAction", new Variant ("(s)", action));
        if (then_close) close ();
    }

    private void clear () {
        Gtk.Widget? c;
        while ((c = content.get_first_child ()) != null) content.remove (c);
    }

    private void build () {
        clear ();
        switch (panel) {
        case "quick": quick (); break;
        case "notifications": notifications.begin (); break;
        case "calendar": calendar (); break;
        case "clipboard": clipboard.begin (); break;
        default: power (); break;
        }
    }

    // ── Quick Settings ──

    private Gtk.Button tile (string icon, string title, string sub, bool on, owned Press press) {
        var b = new Gtk.Button ();
        b.add_css_class ("tile");
        if (on) b.add_css_class ("on");
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        var img = new Gtk.Image.from_icon_name (icon);
        img.pixel_size = 18;
        img.halign = Gtk.Align.START;
        box.append (img);
        var t = new Gtk.Label (title);
        t.add_css_class ("tile-title");
        t.xalign = 0;
        box.append (t);
        var s = new Gtk.Label (sub);
        s.add_css_class ("caption");
        s.xalign = 0;
        s.ellipsize = Pango.EllipsizeMode.END;
        box.append (s);
        b.child = box;
        b.hexpand = true;
        b.clicked.connect (() => press ());
        return b;
    }

    private void quick () {
        // who, and Settings
        var who = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var face = new Gtk.Image ();
        face.pixel_size = 38;
        face.add_css_class ("avatar");
        var avatar = get_or (state, "avatar");
        if (avatar != "" && FileUtils.test (avatar, FileTest.EXISTS)) face.set_from_file (avatar);
        else face.icon_name = "avatar-default-symbolic";
        who.append (face);
        var names = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        names.valign = Gtk.Align.CENTER;
        names.hexpand = true;
        var user = new Gtk.Label (get_or (state, "user", Environment.get_user_name ()));
        user.add_css_class ("tile-title");
        user.xalign = 0;
        names.append (user);
        var host = new Gtk.Label (get_or (state, "host", Environment.get_host_name ()));
        host.add_css_class ("caption");
        host.xalign = 0;
        names.append (host);
        who.append (names);
        var settings = new Gtk.Button.from_icon_name ("emblem-system-symbolic");
        settings.add_css_class ("flat");
        settings.tooltip_text = "Settings";
        settings.valign = Gtk.Align.CENTER;
        settings.clicked.connect (() => act ("settings"));
        who.append (settings);
        content.append (who);

        // the tiles
        var grid = new Gtk.Grid ();
        grid.column_spacing = 8;
        grid.row_spacing = 8;
        grid.column_homogeneous = true;
        string kind = get_or (state, "network-kind", "offline");
        bool dark = get_or (state, "dark") == "true", dnd = get_or (state, "dnd") == "true", night = get_or (state, "nightlight") == "true";
        int desks = int.parse (get_or (state, "desktops", "1"));
        grid.attach (tile (kind == "wifi" ? "network-wireless-symbolic" : kind == "wired" ? "network-wired-symbolic" : "network-offline-symbolic",
                           kind == "wifi" ? "Wi-Fi" : kind == "wired" ? "Wired" : "Offline", get_or (state, "network", "Not connected"),
                           kind != "offline", () => act ("network-settings")), 0, 0);
        grid.attach (tile ("weather-clear-night-symbolic", "Dark mode", Panels.on_off (dark), dark, () => toggle ("theme")), 1, 0);
        grid.attach (tile ("notifications-disabled-symbolic", "Do not disturb", Panels.on_off (dnd), dnd, () => toggle ("dnd")), 0, 1);
        grid.attach (tile ("image-x-generic-symbolic", "Wallpaper", "Next picture", false, () => act ("wallpaper-next", false)), 1, 1);
        grid.attach (tile ("night-light-symbolic", "Night light", get_or (state, "nightlight-status", Panels.on_off (night)), night,
                           () => toggle ("nightlight")), 0, 2);
        grid.attach (tile ("view-grid-symbolic", "Task View", desks == 1 ? "1 desktop" : "%d desktops".printf (desks), false,
                           () => act ("task-view")), 1, 2);
        grid.attach (tile ("edit-paste-symbolic", "Clipboard", "History (Super+V)", false, () => act ("clipboard")), 0, 3);
        grid.attach (tile ("camera-photo-symbolic", "Screenshot", "Print", false, () => act ("screenshot")), 1, 3);
        content.append (grid);

        // the volume
        var vol = Crimson.panel (Gtk.Orientation.HORIZONTAL, 6);
        var mute = new Gtk.Button.from_icon_name ("audio-volume-high-symbolic");
        mute.add_css_class ("flat");
        mute.tooltip_text = "Mute or unmute";
        var scale = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0, 100, 1);
        scale.hexpand = true;
        scale.draw_value = false;
        var level = new Gtk.Label ("--");
        level.width_chars = 4;
        level.xalign = 1;
        vol.append (mute);
        vol.append (scale);
        vol.append (level);
        content.append (vol);
        volume_controls.begin (mute, scale, level);

        // the battery
        var battery = get_or (state, "battery");
        if (battery != "") {
            var row = Crimson.panel (Gtk.Orientation.HORIZONTAL, 8);
            bool charging = get_or (state, "charging") == "true";
            var img = new Gtk.Image.from_icon_name (charging ? "battery-good-charging-symbolic" : "battery-good-symbolic");
            row.append (img);
            row.append (new Gtk.Label (battery + "%" + (charging ? "  ·  Charging" : "")));
            content.append (row);
        }

        content.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        var session = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        session.homogeneous = true;
        foreach (var pair in new string[] { "Log off\tlogoff", "Restart\trestart", "Shut down\tshutdown" }) {
            var parts = pair.split ("\t");
            var b = new Gtk.Button.with_label (parts[0]);
            b.add_css_class ("flat");
            string action = parts[1];
            b.clicked.connect (() => act (action));
            session.append (b);
        }
        content.append (session);
    }

    /// A tile that turns something on or off: the shell does it, and the panel shows what it is now.
    private void toggle (string action) {
        if (sample) return;
        shell_ask.begin ("PanelAction", new Variant ("(s)", action), (o, r) => {
            shell_ask.end (r);
            shell_ask.begin ("PanelState", null, (o2, r2) => {
                state = state_of (shell_ask.end (r2));
                if (action == "theme") {
                    // the panel in the new light at once (the shell's settings file may not be written yet)
                    Crimson.Theme.apply_mode (get_or (state, "dark") == "true" ? Crimson.Mode.DARK : Crimson.Mode.LIGHT,
                                              get_or (state, "accent", Crimson.Theme.DEFAULT_ACCENT));
                }
                build ();
            });
        });
    }

    private async void volume_controls (Gtk.Button mute, Gtk.Scale scale, Gtk.Label level) {
        int volume = 65;
        bool muted = false;
        if (!sample) {
            string? out_text = yield run_for_text ({ "pactl", "get-sink-volume", "@DEFAULT_SINK@" });
            volume = out_text != null ? Panels.volume_of (out_text) : -1;
            out_text = yield run_for_text ({ "pactl", "get-sink-mute", "@DEFAULT_SINK@" });
            muted = out_text != null && Panels.muted_of (out_text);
            if (volume < 0) {
                scale.sensitive = mute.sensitive = false;
                level.label = "n/a";
                scale.tooltip_text = "The volume needs pactl (PipeWire's or PulseAudio's)";
                return;
            }
        }
        scale.set_value (volume.clamp (0, 100));
        level.label = "%d%%".printf (volume.clamp (0, 100));
        mute.icon_name = muted ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic";
        uint pending = 0;
        scale.value_changed.connect (() => {
            int v = (int) scale.get_value ();
            level.label = "%d%%".printf (v);
            if (sample) return;
            if (pending != 0) Source.remove (pending);
            pending = Timeout.add (200, () => {          // 200 ms after the last movement
                pending = 0;
                run_for_text.begin ({ "pactl", "set-sink-volume", "@DEFAULT_SINK@", "%d%%".printf (v) });
                return Source.REMOVE;
            });
        });
        mute.clicked.connect (() => {
            muted = !muted;
            mute.icon_name = muted ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic";
            if (!sample) run_for_text.begin ({ "pactl", "set-sink-mute", "@DEFAULT_SINK@", muted ? "1" : "0" });
        });
    }

    // ── the notification centre ──

    private async void notifications () {
        bool dnd = get_or (state, "dnd") == "true";
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        var title = new Gtk.Label ("Notifications");
        title.add_css_class ("h2");
        title.xalign = 0;
        title.hexpand = true;
        head.append (title);
        var dnd_button = new Gtk.Button ();
        dnd_button.add_css_class ("flat");
        var dnd_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        dnd_box.append (new Gtk.Image.from_icon_name (dnd ? "notifications-disabled-symbolic" : "preferences-system-notifications-symbolic"));
        dnd_box.append (new Gtk.Label (dnd ? "Do not disturb" : "Alerts on"));
        dnd_button.child = dnd_box;
        dnd_button.tooltip_text = "Do not disturb";
        dnd_button.clicked.connect (() => toggle ("dnd"));
        head.append (dnd_button);
        var clear_all = new Gtk.Button.with_label ("Clear all");
        clear_all.add_css_class ("flat");
        clear_all.clicked.connect (() => act ("clear-notifications", false));
        head.append (clear_all);
        content.append (head);
        if (dnd) {
            var note = Crimson.muted ("Do not disturb is on: new notifications are kept here without pop-ups.");
            note.add_css_class ("caption");
            content.append (note);
        }

        // (when, title, text, app)
        int64[] whens = {};
        string[] titles = {}, texts = {}, apps = {};
        if (sample) {
            var at_sample = new DateTime.now_local ();
            whens = { at_sample.add_minutes (-4).to_unix (), at_sample.add_minutes (-38).to_unix (), at_sample.add_days (-1).to_unix () };
            titles = { "Messenger · Comrade Ana", "Software Updates", "Calendar · Committee meeting" };
            texts = { "The minutes are ready: shall I read them out on Thursday?", "12 updates are ready to install.", "Starts at 09:30 in the hall." };
            apps = { "messenger", "software", "calendar" };
        } else {
            var v = yield shell_ask ("Notifications");
            if (v != null) {
                var it = v.get_child_value (0).iterator ();
                int64 when;
                string t, m, a;
                while (it.next ("(xsss)", out when, out t, out m, out a)) { whens += when; titles += t; texts += m; apps += a; }
            }
        }
        if (whens.length == 0) {
            var empty = Crimson.empty_state ("preferences-system-notifications-symbolic", "You're all caught up",
                                             "Notifications from your programs are kept here.");
            empty.margin_top = empty.margin_bottom = 30;
            content.append (empty);
            return;
        }
        var list = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        var now = new DateTime.now_local ();
        bool clock24 = get_or (state, "clock24h", "true") == "true";
        for (int i = 0; i < whens.length; i++) {
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            var pic = apps[i] != "" ? Utility.picture (apps[i]) : null;
            var icon = pic != null ? new Gtk.Image.from_paintable (pic) : new Gtk.Image.from_icon_name ("preferences-system-notifications-symbolic");
            icon.pixel_size = 32;
            icon.valign = Gtk.Align.START;
            row.append (icon);
            var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            words.hexpand = true;
            var t = new Gtk.Label (titles[i]);
            t.add_css_class ("tile-title");
            t.xalign = 0;
            t.ellipsize = Pango.EllipsizeMode.END;
            words.append (t);
            var m = new Gtk.Label (texts[i]);
            m.xalign = 0;
            m.wrap = true;
            m.lines = 3;
            m.ellipsize = Pango.EllipsizeMode.END;
            m.max_width_chars = 36;
            words.append (m);
            row.append (words);
            var w = new Gtk.Label (Panels.when (whens[i], now, clock24));
            w.add_css_class ("caption");
            w.valign = Gtk.Align.START;
            row.append (w);
            list.append (row);
        }
        content.append (scrolled (list, 440));
    }

    private Gtk.ScrolledWindow scrolled (Gtk.Widget inside, int most) {
        var s = new Gtk.ScrolledWindow ();
        s.hscrollbar_policy = Gtk.PolicyType.NEVER;
        s.propagate_natural_height = true;
        s.max_content_height = most;
        s.child = inside;
        return s;
    }

    // ── the clock's calendar ──

    private DateTime? month = null;
    private DateTime chosen = new DateTime.now_local ();
    private Gtk.Label hm;
    private Gtk.Label sec;
    private Gtk.Label date_line;
    private Gtk.Box month_box;
    private Gtk.Box agenda;
    private EventStore? events;

    private void calendar () {
        var now = new DateTime.now_local ();
        if (month == null) { month = new DateTime.local (now.get_year (), now.get_month (), 1, 12, 0, 0); chosen = now; }
        if (events == null) {
            if (sample) {
                string dir = Environment.get_tmp_dir ();
                try { dir = DirUtils.make_tmp ("panels-sample-XXXXXX"); } catch (Error e) { }
                events = new EventStore (Path.build_filename (dir, "events.json"));
                events.add (date_key (now), "09:30", "Committee meeting");
                events.add (date_key (now), "", "Pay the co-op's rent");
                events.add (date_key (now.add_days (3)), "18:00", "Choir rehearsal");
            } else events = new EventStore ();
        }

        var time = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        hm = new Gtk.Label ("");
        hm.add_css_class ("panel-time");
        sec = new Gtk.Label ("");
        sec.add_css_class ("panel-seconds");
        sec.valign = Gtk.Align.END;
        time.append (hm);
        time.append (sec);
        content.append (time);
        date_line = new Gtk.Label ("");
        date_line.add_css_class ("caption");
        date_line.xalign = 0;
        content.append (date_line);
        tick ();
        if (ticking == 0) ticking = Timeout.add_seconds (1, () => { tick (); return Source.CONTINUE; });

        month_box = Crimson.panel (Gtk.Orientation.VERTICAL, 6);
        var wheel = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.VERTICAL | Gtk.EventControllerScrollFlags.DISCRETE);
        wheel.scroll.connect ((dx, dy) => {
            if (dy != 0) show_month (month.add_months (dy > 0 ? 1 : -1));
            return true;
        });
        month_box.add_controller (wheel);
        content.append (month_box);
        agenda = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        content.append (agenda);

        content.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        var open = new Gtk.Button ();
        open.add_css_class ("flat");
        var open_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        open_box.append (new Gtk.Image.from_icon_name ("x-office-calendar-symbolic"));
        open_box.append (new Gtk.Label ("Open Calendar"));
        open.child = open_box;
        open.clicked.connect (() => act ("calendar"));
        content.append (open);
        show_month ((!) month);
    }

    private void tick () {
        var now = new DateTime.now_local ();
        bool clock24 = get_or (state, "clock24h", "true") == "true";
        hm.label = now.format (clock24 ? "%H:%M" : "%l:%M").strip ();
        sec.label = now.format (":%S") + (clock24 ? "" : " " + now.format ("%p"));
        date_line.label = now.format ("%A %e %B %Y").replace ("  ", " ");
    }

    private void show_month (DateTime m) {
        month = new DateTime.local (m.get_year (), m.get_month (), 1, 12, 0, 0);
        Gtk.Widget? c;
        while ((c = month_box.get_first_child ()) != null) month_box.remove (c);
        var today = new DateTime.now_local ();

        var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
        var name = new Gtk.Label (null);
        name.use_markup = true;
        name.label = "<b>%s</b>  <span alpha=\"60%%\">%d</span>".printf (Markup.escape_text (month.format ("%B")), month.get_year ());
        name.xalign = 0;
        name.hexpand = true;
        bar.append (name);
        bool this_month = month.get_year () == today.get_year () && month.get_month () == today.get_month ();
        if (!this_month || !Panels.same_day (chosen, today)) {
            var back = new Gtk.Button.with_label ("Today");
            back.add_css_class ("flat");
            back.clicked.connect (() => { chosen = new DateTime.now_local (); show_month (chosen); });
            bar.append (back);
        }
        var prev = new Gtk.Button.from_icon_name ("go-previous-symbolic");
        prev.add_css_class ("flat");
        prev.tooltip_text = "Previous month";
        prev.clicked.connect (() => show_month (month.add_months (-1)));
        bar.append (prev);
        var next = new Gtk.Button.from_icon_name ("go-next-symbolic");
        next.add_css_class ("flat");
        next.tooltip_text = "Next month";
        next.clicked.connect (() => show_month (month.add_months (1)));
        bar.append (next);
        month_box.append (bar);

        var grid = new Gtk.Grid ();
        grid.column_homogeneous = true;
        grid.row_spacing = 2;
        int first = Panels.first_weekday (Panels.time_locale ());
        var days = Panels.page_days (month.get_year (), month.get_month (), first);
        for (int i = 0; i < 7; i++) {
            // the weekday's short name (two letters), from a day that is one
            string day_name = days[i].format ("%a");
            var l = new Gtk.Label (day_name.char_count () > 2 ? day_name.substring (0, day_name.index_of_nth_char (2)) : day_name);
            l.add_css_class ("caption");
            grid.attach (l, i, 0);
        }
        var marked = new GenericSet<string> (str_hash, str_equal);
        foreach (var e in events.all) marked.add (e.date);
        for (int i = 0; i < days.length; i++) {
            var d = days[i];
            var b = new Gtk.Button ();
            b.add_css_class ("day");
            bool in_month = d.get_month () == month.get_month ();
            if (!in_month) b.add_css_class ("other");
            if (Panels.same_day (d, today)) b.add_css_class ("today");
            else if (Panels.same_day (d, chosen)) b.add_css_class ("chosen");
            var cell = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            cell.append (new Gtk.Label (d.get_day_of_month ().to_string ()));
            var dot = new Gtk.Label ("•");
            dot.add_css_class ("dot");
            dot.opacity = marked.contains (date_key (d)) ? 1 : 0;
            cell.append (dot);
            b.child = cell;
            b.tooltip_text = d.format ("%A %e %B").replace ("  ", " ");
            b.halign = Gtk.Align.CENTER;
            b.clicked.connect (() => { chosen = d; show_month (in_month ? (!) month : d); });
            grid.attach (b, i % 7, 1 + i / 7);
        }
        month_box.append (grid);
        show_agenda ();
    }

    private void show_agenda () {
        Gtk.Widget? c;
        while ((c = agenda.get_first_child ()) != null) agenda.remove (c);
        var today = new DateTime.now_local ();
        var heading = new Gtk.Label (Panels.same_day (chosen, today) ? "Today"
            : Panels.same_day (chosen, today.add_days (1)) ? "Tomorrow" : chosen.format ("%A %e %B").replace ("  ", " "));
        heading.add_css_class ("tile-title");
        heading.xalign = 0;
        agenda.append (heading);
        var on = events.on (date_key (chosen));
        if (on.length == 0) {
            var none = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            var nothing = new Gtk.Label ("Nothing planned.");
            nothing.add_css_class ("caption");
            none.append (nothing);
            var add = new Gtk.Button.with_label ("Add an event");
            add.add_css_class ("flat");
            add.add_css_class ("link-button");
            add.clicked.connect (() => act ("calendar"));
            none.append (add);
            agenda.append (none);
            return;
        }
        foreach (var e in on) {
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            var mark = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            mark.add_css_class ("event-mark");
            row.append (mark);
            var when = new Gtk.Label (e.time.length > 0 ? e.time : "All day");
            when.add_css_class ("caption");
            when.width_chars = 7;
            when.xalign = 0;
            row.append (when);
            var what = new Gtk.Label (e.title);
            what.xalign = 0;
            what.ellipsize = Pango.EllipsizeMode.END;
            what.hexpand = true;
            row.append (what);
            row.tooltip_text = e.text ();
            agenda.append (row);
        }
    }

    // ── the clipboard history ──

    private async void clipboard () {
        bool paused = false;
        string[] texts = {};
        bool[] pins = {};
        if (sample) {
            texts = { "https://crimsonbanner.example/minutes/2026-12", "Meeting moved to Thursday, 18:00 in the hall.", "crimson-banner-shell" };
            pins = { true, false, false };
        } else {
            var v = yield shell_ask ("ClipboardItems");
            if (v != null) {
                paused = v.get_child_value (0).get_boolean ();
                var it = v.get_child_value (1).iterator ();
                string t;
                bool p;
                while (it.next ("(sb)", out t, out p)) { texts += t; pins += p; }
            }
        }
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        head.append (new Gtk.Image.from_icon_name ("edit-paste-symbolic"));
        var title = new Gtk.Label ("Clipboard");
        title.add_css_class ("h2");
        title.xalign = 0;
        title.hexpand = true;
        head.append (title);
        var pause = new Gtk.CheckButton.with_label ("Pause");
        pause.active = paused;
        pause.toggled.connect (() => clip (pause.active ? "pause" : "resume", ""));
        head.append (pause);
        var clear_button = new Gtk.Button.with_label ("Clear");
        clear_button.add_css_class ("flat");
        clear_button.tooltip_text = "Clear all but the pinned";
        clear_button.clicked.connect (() => clip ("clear", ""));
        head.append (clear_button);
        content.append (head);

        if (texts.length == 0) {
            var nothing = new Gtk.Label ("Nothing copied yet.");
            nothing.add_css_class ("caption");
            nothing.margin_top = nothing.margin_bottom = 20;
            content.append (nothing);
        } else {
            var list = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
            for (int i = 0; i < texts.length; i++) {
                string text = texts[i];
                bool pinned = pins[i];
                var card = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
                card.add_css_class ("clip");
                var use = new Gtk.Button ();
                use.add_css_class ("flat");
                use.hexpand = true;
                use.tooltip_text = "Copy again";
                var words = new Gtk.Label (Panels.preview (text));
                words.xalign = 0;
                words.wrap = true;
                words.lines = 3;
                words.ellipsize = Pango.EllipsizeMode.END;
                words.max_width_chars = 34;
                use.child = words;
                use.clicked.connect (() => { clip ("use", text); close (); });
                card.append (use);
                var pin = new Gtk.Button.from_icon_name (pinned ? "starred-symbolic" : "non-starred-symbolic");
                pin.add_css_class ("flat");
                pin.valign = Gtk.Align.CENTER;
                pin.tooltip_text = pinned ? "Unpin" : "Pin (kept when clearing)";
                pin.clicked.connect (() => clip ("pin", text));
                card.append (pin);
                var del = new Gtk.Button.from_icon_name ("window-close-symbolic");
                del.add_css_class ("flat");
                del.valign = Gtk.Align.CENTER;
                del.tooltip_text = "Remove";
                del.clicked.connect (() => clip ("remove", text));
                card.append (del);
                list.append (card);
            }
            content.append (scrolled (list, 420));
        }
        var foot = new Gtk.Label ("Kept in memory only. Super+V opens this list.");
        foot.add_css_class ("caption");
        foot.xalign = 0;
        content.append (foot);
    }

    private void clip (string op, string text) {
        if (sample) return;
        shell_ask.begin ("ClipboardAction", new Variant ("(ss)", op, text));
    }

    // ── Ctrl+Alt+Delete ──

    private void power () {
        var question = new Gtk.Label ("What would you like to do?");
        question.add_css_class ("h2");
        question.xalign = 0;
        content.append (question);
        bool session = get_or (state, "session", "true") == "true";
        var labels = Panels.power_labels (session);
        Gtk.Button? first = null;
        for (int i = 0; i < labels.length; i++) {
            var b = new Gtk.Button.with_label (labels[i]);
            string action = Panels.POWER_ACTIONS[i];
            b.clicked.connect (() => act (action));
            content.append (b);
            if (first == null) first = b;
        }
        var cancel = new Gtk.Button.with_label ("Cancel");
        cancel.margin_top = 8;
        cancel.clicked.connect (() => close ());
        content.append (cancel);
        if (first != null) first.grab_focus ();
    }
}

/// Runs a short program and gives what it printed (null when it couldn't run or failed).
async string? run_for_text (string[] argv) {
    try {
        var p = new Subprocess.newv (argv, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
        string? outs, errs;
        yield p.communicate_utf8_async (null, null, out outs, out errs);
        return p.get_successful () ? outs : null;
    } catch (Error e) {
        return null;
    }
}

bool panel_css_added;

void add_panel_css () {
    if (panel_css_added) return;
    panel_css_added = true;
    var css = new Gtk.CssProvider ();
    css.load_from_string ("""
        window.crimson-panel { background-color: @menu; border: 1px solid @border; border-radius: 14px; }
        window.crimson-panel .tile { padding: 10px 12px; border-radius: 12px; background-color: @panel; border: 1px solid @panel_border; }
        window.crimson-panel .tile:hover { background-color: @hover; }
        window.crimson-panel .tile.on { background-color: @accent; border-color: @accent; color: #FFFFFF; }
        window.crimson-panel .tile.on .caption { color: rgba(255, 255, 255, 0.8); }
        window.crimson-panel .tile-title { font-weight: 600; }
        window.crimson-panel .avatar { border-radius: 999px; }
        window.crimson-panel .panel-time { font-size: 40px; font-weight: 300; font-feature-settings: "tnum"; }
        window.crimson-panel .panel-seconds { font-size: 20px; font-weight: 300; opacity: 0.45; margin: 0 0 6px 4px; font-feature-settings: "tnum"; }
        window.crimson-panel button.day { min-width: 34px; min-height: 34px; padding: 0; border-radius: 999px;
                                          background-color: transparent; border: 1.5px solid transparent; }
        window.crimson-panel button.day:hover { background-color: @hover; }
        window.crimson-panel button.day.other { opacity: 0.35; }
        window.crimson-panel button.day.today { background-color: @accent; color: #FFFFFF; font-weight: bold; }
        window.crimson-panel button.day.chosen { border-color: @accent; }
        window.crimson-panel button.day .dot { font-size: 8px; margin-top: -4px; color: @accent; }
        window.crimson-panel button.day.today .dot { color: #FFFFFF; }
        window.crimson-panel .event-mark { min-width: 3px; border-radius: 2px; background-color: @accent; }
        window.crimson-panel .clip { border-radius: 8px; background-color: alpha(@fg, 0.06); }
        window.crimson-panel .link-button { color: @accent_text; padding: 0 4px; }
    """);
    Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 2);
}

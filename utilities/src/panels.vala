// SPDX-License-Identifier: GPL-3.0-or-later
// The shell's panels, in GTK: the sidebar (Quick Settings, the clock's calendar, what's playing and the
// notifications, in one), the clipboard history, the emoji (Super+., emojipanel.vala) and Ctrl+Alt+Delete's menu. The shell starts this program with the
// panel and where it goes:
//   crimson-panels sidebar|clipboard|emoji|power [--at X] [--height H] [--sample] [--light] [--outputs] [--screenshot FILE]
//   --at X       the x of the panel's right edge, at the taskbar (0, or none: centred on the screen)
//   --height H   how tall it is (the sidebar: the screen above the taskbar); it scrolls inside
//   --quick      the sidebar with the keyboard on Quick Settings (Super+A)
//   --outputs    the sidebar with its list of sound outputs open (for the sample's picture)
// The panels are the taskbar's glass (its tint and opacity, TaskbarTint and TaskbarOpacity), with white text in the
// light theme as in the dark, as the taskbar has; high contrast keeps them solid.
// The old names "quick", "calendar" and "notifications" open the sidebar.
// One program answers them all, and stays a few minutes after the last panel closes, so the next opens at once.
// Asking for the panel that's open closes it, as a second click on its taskbar button does. A panel closes when
// something else is clicked, and with Escape.
// What a panel shows, and what its buttons do, are the shell's (org.redstaros.Shell: PanelState, Notifications,
// ClipboardItems, PanelAction, ClipboardAction; it says PanelsChanged when a list changes). Where it goes is
// redstar-comp's (a "panel" role, sent here).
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
        string panel = "sidebar";
        int at = 0, height = 0;
        bool sample = false, light = false, outputs = false, quick = false;
        string? shot = null;
        for (int i = 1; i < argv.length; i++) {
            if (argv[i] == "--at" && i + 1 < argv.length) at = int.parse (argv[++i]);
            else if (argv[i] == "--height" && i + 1 < argv.length) height = int.parse (argv[++i]);
            else if (argv[i] == "--sample") sample = true;
            else if (argv[i] == "--light") light = true;
            else if (argv[i] == "--outputs") outputs = true;
            else if (argv[i] == "--quick") quick = true;
            else if (argv[i] == "--screenshot" && i + 1 < argv.length) shot = argv[++i];
            else if (!argv[i].has_prefix ("--")) panel = argv[i];
        }
        panel = Panels.canonical (panel);
        if (!Panels.known (panel)) {
            cl.printerr ("crimson-panels: no panel called %s (%s)\n", panel, string.joinv (", ", Panels.NAMES));
            return 2;
        }
        if (!looked || sample) { prepare_look (light); looked = true; }
        else Crimson.Theme.apply ();         // the person may have changed it since the last panel
        panel_glass (sample);
        open (panel, at, height, sample, shot, outputs, quick);
        return 0;
    }

    private void open (string panel, int at, int height, bool sample, string? shot, bool outputs, bool quick) {
        if (open_panel != null) {
            bool same = open_panel.panel == panel;
            open_panel.close ();
            if (same) return;                // its button again: closed
        } else if (panel == last_closed && get_monotonic_time () - closed_at < 400000) {
            return;   // the click on its button took the focus, which closed it: that click meant "close"
        }
        var w = new PanelWindow (this, panel, at, height, sample, outputs, quick);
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
    t["tablet"] = "false"; t["tablet-offered"] = "true";
    t["desktops"] = "2"; t["network-kind"] = "wifi"; t["network"] = "192.168.1.24"; t["vpn"] = "Committee VPN";
    t["battery"] = "76"; t["charging"] = "true"; t["session"] = "true"; t["clock24h"] = "false";
    return t;
}

// ── the window every panel is ──

delegate void Press ();

class PanelWindow : Gtk.ApplicationWindow {
    public string panel;
    private int at;
    private int height;
    private bool sample;
    private bool was_active;
    private Gtk.Widget? quick;
    private Gtk.Widget? quiet_switch;
    private bool focus_notes;
    private bool quick_first;         // opened for Quick Settings: the keyboard starts there, not in the notifications
    private uint note_request;
    private uint changed_id;
    private DBusConnection? bus;
    private Gtk.Box content = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
    private HashTable<string, string> state = new HashTable<string, string> (str_hash, str_equal);
    private uint ticking;
    private bool outputs_open;        // the list of sound outputs, kept open as the sidebar is rebuilt

    public PanelWindow (Gtk.Application app, string panel, int at, int height, bool sample, bool outputs = false, bool quick_first = false) {
        Object (application: app, title: Panels.title_of (panel));
        this.panel = panel;
        this.at = at;
        this.height = height;
        this.sample = sample;
        outputs_open = outputs;
        this.quick_first = quick_first;
        decorated = false;
        resizable = false;
        add_css_class ("crimson-panel");
        if (glass_on) add_css_class ("glass");
        add_panel_css ();
        content.margin_start = content.margin_end = 16;
        content.margin_top = content.margin_bottom = 16;
        content.width_request = panel == "power" ? 300 : panel == "sidebar" ? 360 : 372;
        if (height > 0) {
            // a set height (the sidebar, top to taskbar): what doesn't fit scrolls
            var scroller = new Gtk.ScrolledWindow ();
            scroller.hscrollbar_policy = Gtk.PolicyType.NEVER;
            scroller.propagate_natural_height = true;
            scroller.max_content_height = height;
            scroller.child = content;
            child = scroller;
        } else child = content;

        // Escape closes it, and so does a click anywhere else (the focus leaving it)
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((val, code, mods) => {
            if (val == Gdk.Key.F6 && panel == "sidebar" && quick != null) {
                var current = get_focus ();
                set_focus_visible (true);
                focus_notes = false;
                if (current != null && current.is_ancestor (notes_box)) quick.grab_focus ();
                else if (quiet_switch != null) quiet_switch.grab_focus ();
                else focus_notes = true;
                return true;
            }
            if (val == Gdk.Key.Escape) { close (); return true; }
            return false;
        });
        ((Gtk.Widget) this).add_controller (keys);
        // Closing with Escape also drops activation. Do not close a second
        // time while GTK is removing this window from the application.
        close_request.connect (() => { was_active = false; return false; });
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

    /// redstar-comp places it: a role, by this process and the panel's title.
    private void place () {
        var path = Environment.get_variable ("REDSTAR_COMP_SOCKET");
        if (path == null || path == "") return;
        try {
            var conn = new SocketClient ().connect (new UnixSocketAddress (path));
            var line = "role\tpanel\t%d\t%s\t%d\t0\t0\t0\n".printf ((int) Posix.getpid (), title, at);
            size_t written;
            conn.output_stream.write_all (line.data, out written);
            conn.close ();
        } catch (Error e) { warning ("redstar-comp: %s", e.message); }
    }

    private async void load () {
        state = state_of (yield shell_ask ("PanelState"));
        build ();
        if (panel == "sidebar" || panel == "clipboard") {
            try {
                bus = yield Bus.get (BusType.SESSION);
                changed_id = bus.signal_subscribe (null, "org.redstaros.Shell", "PanelsChanged", "/org/redstaros/Shell", null,
                    DBusSignalFlags.NONE, (c, sender, path, iface, name, args) => {
                        string what;
                        args.get ("(s)", out what);
                        if (what == panel) build ();
                        else if (what == "notifications" && panel == "sidebar") show_notifications.begin ();
                        else if (what == "state" && panel == "sidebar") follow_state.begin ();
                    });
            } catch (Error e) { }
        }
    }

    /// Folded or unfolded, tablet mode turned on in Settings, or a VPN connected or dropped, while the sidebar is open.
    private async void follow_state () {
        var now = state_of (yield shell_ask ("PanelState"));
        if (get_or (now, "tablet") == get_or (state, "tablet")
            && get_or (now, "tablet-offered") == get_or (state, "tablet-offered")
            && get_or (now, "vpn") == get_or (state, "vpn")) return;
        state = now;
        build ();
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
        var current = get_focus ();
        string? keep = current != null ? current.get_data<string> ("control") : null;
        focus_notes = quick == null || (current != null && notes_box != null && current.is_ancestor (notes_box));
        quiet_switch = null;
        if (get_or (state, "tablet") == "true") add_css_class ("tablet");
        else remove_css_class ("tablet");
        clear ();
        switch (panel) {
        case "sidebar":
            sidebar ();
            if (keep != null) restore_control (content, keep);
            else if (quick_first && quick != null) { focus_notes = false; set_focus_visible (true); quick.grab_focus (); }
            quick_first = false;
            break;
        case "clipboard": clipboard.begin (); break;
        case "emoji": emoji (); break;
        default: power (); break;
        }
    }

    // Controls are rebuilt after the shell confirms a change. Keep focus
    // on the same control, even if the user moved while waiting for D-Bus.
    private bool restore_control (Gtk.Widget parent, string key) {
        for (var w = parent.get_first_child (); w != null; w = w.get_next_sibling ()) {
            if (w.get_data<string> ("control") == key) return w.grab_focus ();
            if (restore_control (w, key)) return true;
        }
        return false;
    }

    // ── the sidebar's switches, the volume and its foot ──

    /// A switch as a small pill, its icon and its name: on, it has the accent's outline and tint. The accent's full
    /// fill is kept for what needs the person (today, the unread count). opens: it opens something (a chevron).
    private Gtk.Button pill (string icon, string name, string about, bool on, bool opens, owned Press press) {
        var b = new Gtk.Button ();
        b.add_css_class ("pill");
        if (on) b.add_css_class ("on");
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        row.halign = Gtk.Align.CENTER;
        row.append (new Gtk.Image.from_icon_name (icon));
        var l = new Gtk.Label (name);
        l.ellipsize = Pango.EllipsizeMode.END;
        row.append (l);
        if (opens) {
            var more = new Gtk.Image.from_icon_name ("go-next-symbolic");
            more.add_css_class ("chevron");
            row.append (more);
        }
        b.child = row;
        b.hexpand = true;
        b.tooltip_text = about;
        b.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        b.update_property (Gtk.AccessibleProperty.DESCRIPTION, about, -1);
        b.set_data<string> ("control", name);
        if (!opens) b.update_state (Gtk.AccessibleState.PRESSED,
                                    on ? Gtk.AccessibleTristate.TRUE : Gtk.AccessibleTristate.FALSE, -1);
        b.clicked.connect (() => press ());
        return b;
    }

    /// The volume on a line of its own, with where sound plays under it (the outputs, opened by the chevron at its end),
    /// and the switches: dark mode, night light, the network (its settings).
    private void controls () {
        var vol = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        vol.add_css_class ("volume");
        vol_mute = new Gtk.Button.from_icon_name ("audio-volume-high-symbolic");
        vol_mute.add_css_class ("flat");
        vol_mute.tooltip_text = "Mute or unmute";
        vol_mute.update_property (Gtk.AccessibleProperty.LABEL, "Mute", -1);
        vol_mute.set_data<string> ("control", "mute");
        vol_scale = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0, 100, 1);
        vol_scale.set_data<string> ("control", "volume");
        vol_scale.hexpand = true;
        vol_scale.draw_value = false;
        vol_scale.update_property (Gtk.AccessibleProperty.LABEL, "Volume", -1);
        vol_level = new Gtk.Label ("--");
        vol_level.width_chars = 4;
        vol_level.xalign = 1;
        vol_level.add_css_class ("caption");
        var where = new Gtk.ToggleButton ();
        where.add_css_class ("flat");
        where.add_css_class ("outputs-toggle");
        where.icon_name = outputs_open ? "go-up-symbolic" : "go-down-symbolic";
        where.active = outputs_open;
        where.tooltip_text = "Choose where sound plays";
        where.update_property (Gtk.AccessibleProperty.LABEL, "Sound output", -1);
        where.update_state (Gtk.AccessibleState.EXPANDED, outputs_open, -1);
        where.set_data<string> ("control", "outputs");
        vol.append (vol_mute);
        vol.append (vol_scale);
        vol.append (vol_level);
        vol.append (where);
        content.append (vol);
        volume_controls ();

        outputs_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        outputs_box.add_css_class ("outputs");
        var reveal = new Gtk.Revealer ();
        reveal.transition_type = Gtk.RevealerTransitionType.SLIDE_DOWN;
        reveal.child = outputs_box;
        reveal.reveal_child = outputs_open;
        content.append (reveal);
        where.toggled.connect (() => {
            outputs_open = where.active;
            where.icon_name = outputs_open ? "go-up-symbolic" : "go-down-symbolic";
            where.update_state (Gtk.AccessibleState.EXPANDED, outputs_open, -1);
            reveal.reveal_child = outputs_open;
            if (outputs_open) show_outputs.begin ();
        });
        if (outputs_open) show_outputs.begin ();

        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        row.homogeneous = true;
        bool dark = get_or (state, "dark") == "true", night = get_or (state, "nightlight") == "true";
        row.append (pill ("weather-clear-night-symbolic", "Dark mode", dark ? "Dark mode is on" : "Dark mode is off", dark, false,
                          () => toggle ("theme")));
        row.append (pill ("night-light-symbolic", "Night light", "Night light: " + get_or (state, "nightlight-status", Panels.on_off (night)),
                          night, false, () => toggle ("nightlight")));
        quick = row.get_first_child ();
        // a computer to be touched has a fourth: two rows of two, so their names still fit
        if (get_or (state, "tablet-offered") == "true") {
            bool tablet = get_or (state, "tablet") == "true";
            content.append (row);
            row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            row.homogeneous = true;
            row.append (pill ("tablet-symbolic", "Tablet mode", tablet ? "Tablet mode is on" : "Tablet mode is off", tablet, false,
                              () => toggle ("tablet")));
        }
        string kind = get_or (state, "network-kind", "offline");
        string vpn = get_or (state, "vpn");
        row.append (pill (vpn != "" ? "network-vpn-symbolic" : kind == "wifi" ? "network-wireless-symbolic" : kind == "wired" ? "network-wired-symbolic" : "network-offline-symbolic",
                          kind == "wifi" ? "Wi-Fi" : kind == "wired" ? "Wired" : "Offline",
                          get_or (state, "network", "Not connected") + (vpn != "" ? ", with the VPN " + vpn : "") + ": open the network settings", false, true,
                          () => act ("network-settings")));
        content.append (row);
    }

    /// Who is signed in (with the battery), Settings, and the power button, which shows Lock, Log off, Restart and
    /// Shut down under it (Start has them too: here they're one click further, not always in the way).
    private void footer () {
        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var face = new Gtk.Image ();
        face.pixel_size = 28;
        face.add_css_class ("avatar");
        var avatar = get_or (state, "avatar");
        if (avatar != "" && FileUtils.test (avatar, FileTest.EXISTS)) face.set_from_file (avatar);
        else face.icon_name = "avatar-default-symbolic";
        foot.append (face);
        var names = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        names.valign = Gtk.Align.CENTER;
        names.hexpand = true;
        var user = new Gtk.Label (get_or (state, "user", Environment.get_user_name ()));
        user.add_css_class ("tile-title");
        user.xalign = 0;
        user.ellipsize = Pango.EllipsizeMode.END;
        names.append (user);
        string about = get_or (state, "host", Environment.get_host_name ());
        var battery = get_or (state, "battery");
        if (battery != "") about += ", battery " + battery + "%" + (get_or (state, "charging") == "true" ? ", charging" : "");
        var host = new Gtk.Label (about);
        host.add_css_class ("caption");
        host.xalign = 0;
        host.ellipsize = Pango.EllipsizeMode.END;
        names.append (host);
        foot.append (names);
        var settings = new Gtk.Button.from_icon_name ("emblem-system-symbolic");
        settings.add_css_class ("flat");
        settings.tooltip_text = "Settings";
        settings.update_property (Gtk.AccessibleProperty.LABEL, "Settings", -1);
        settings.valign = Gtk.Align.CENTER;
        settings.clicked.connect (() => act ("settings"));
        foot.append (settings);
        var power = new Gtk.ToggleButton ();
        power.update_property (Gtk.AccessibleProperty.LABEL, "Power and session", -1);
        power.icon_name = "system-shutdown-symbolic";
        power.add_css_class ("flat");
        power.tooltip_text = "Lock, log off, restart or shut down";
        power.valign = Gtk.Align.CENTER;
        foot.append (power);
        content.append (foot);

        var session = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        session.homogeneous = true;
        foreach (var item in new string[] { "Lock\tlock\tsystem-lock-screen-symbolic", "Log off\tlogoff\tsystem-log-out-symbolic",
                                            "Restart\trestart\tsystem-reboot-symbolic", "Shut down\tshutdown\tsystem-shutdown-symbolic" }) {
            var parts = item.split ("\t");
            var b = new Gtk.Button ();
            b.add_css_class ("flat");
            b.add_css_class ("session");
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            box.append (new Gtk.Image.from_icon_name (parts[2]));
            var l = new Gtk.Label (parts[0]);
            l.add_css_class ("caption");
            box.append (l);
            b.child = box;
            string action = parts[1];
            b.clicked.connect (() => act (action));
            session.append (b);
        }
        var reveal = new Gtk.Revealer ();
        reveal.transition_type = Gtk.RevealerTransitionType.SLIDE_DOWN;
        reveal.child = session;
        power.toggled.connect (() => reveal.reveal_child = power.active);
        content.append (reveal);
    }

    /// A tile that turns something on or off: the shell does it, and the panel shows what it is now.
    private void toggle (string action) {
        if (sample) return;
        shell_ask.begin ("PanelAction", new Variant ("(s)", action), (o, r) => {
            shell_ask.end (r);
            shell_ask.begin ("PanelState", null, (o2, r2) => {
                state = state_of (shell_ask.end (r2));
                if (action == "dnd") { show_notifications.begin (); return; }
                if (action == "theme" && !glass_on) {
                    // the panel in the new light at once (the shell's settings file may not be written yet); on glass
                    // it stays as it is, white on the tinted glass, as the taskbar does
                    Crimson.Theme.apply_mode (get_or (state, "dark") == "true" ? Crimson.Mode.DARK : Crimson.Mode.LIGHT,
                                              get_or (state, "accent", Crimson.Theme.DEFAULT_ACCENT));
                }
                build ();
            });
        });
    }

    // ── the volume and where sound plays ──

    private Gtk.Button vol_mute;
    private Gtk.Scale vol_scale;
    private Gtk.Label vol_level;
    private Crimson.Core.Sound sound = new Crimson.Core.Sound ();
    private bool vol_muted;
    private bool vol_reading;         // the slider set from the sound server, not moved by the person
    private Gtk.Box outputs_box;
    private uint outputs_request;

    /// The volume's slider and mute, for the default output: read now, and again after switching outputs.
    private void volume_controls () {
        uint pending = 0;
        vol_scale.value_changed.connect (() => {
            int v = (int) vol_scale.get_value ();
            vol_level.label = "%d%%".printf (v);
            if (sample || vol_reading) return;
            if (pending != 0) Source.remove (pending);
            pending = Timeout.add (200, () => {          // 200 ms after the last movement
                pending = 0;
                send_volume.begin (v);
                return Source.REMOVE;
            });
        });
        vol_scale.destroy.connect (() => { if (pending != 0) Source.remove (pending); });
        vol_mute.clicked.connect (() => {
            vol_muted = !vol_muted;
            show_muted ();
            if (!sample) send_muted.begin (vol_muted);
        });
        read_volume.begin ();
    }

    // one that didn't work: the slider and the button go back to what the system has
    private async void send_volume (int percent) {
        try { yield sound.set_level (percent); } catch (Error e) { yield read_volume (); }
    }

    private async void send_muted (bool muted) {
        try { yield sound.set_muted (muted); } catch (Error e) { yield read_volume (); }
    }

    private async void read_volume () {
        int volume = 65;
        bool muted = false;
        if (!sample) {
            try {
                var now = yield sound.level ();
                volume = now.percent;
                muted = now.muted;
            } catch (Error e) { volume = -1; }
        }
        if (vol_scale.get_root () == null) return;          // the sidebar was rebuilt meanwhile
        bool can = volume >= 0;
        vol_scale.sensitive = vol_mute.sensitive = can;
        if (!can) {
            vol_level.label = "n/a";
            vol_scale.tooltip_text = sound.available ? "The sound server isn't answering" : "The volume needs pactl (PipeWire's or PulseAudio's)";
            return;
        }
        vol_scale.tooltip_text = null;
        vol_reading = true;
        vol_scale.set_value (volume.clamp (0, 100));
        vol_reading = false;
        vol_level.label = "%d%%".printf (volume.clamp (0, 100));
        vol_muted = muted;
        show_muted ();
    }

    private void show_muted () {
        vol_mute.icon_name = vol_muted ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic";
        vol_mute.update_state (Gtk.AccessibleState.PRESSED, vol_muted ? Gtk.AccessibleTristate.TRUE : Gtk.AccessibleTristate.FALSE, -1);
    }

    /// A sample's outputs: a laptop's speakers and headphone socket (two ports of one sink), a screen over HDMI and
    /// Bluetooth headphones.
    private const string SAMPLE_SINKS = """[
        {"name": "alsa_output.pci-0000_00_1f.3.analog-stereo", "description": "Built-in Audio Analog Stereo",
         "active_port": "analog-output-speaker", "properties": {"device.form_factor": "internal", "device.bus": "pci"},
         "ports": [{"name": "analog-output-speaker", "description": "Speakers", "type": "Speaker", "availability": "availability unknown"},
                   {"name": "analog-output-headphones", "description": "Headphones", "type": "Headphones", "availability": "available"}]},
        {"name": "alsa_output.pci-0000_01_00.1.hdmi-stereo", "description": "Desk monitor (HDMI)",
         "active_port": "hdmi-output-0", "properties": {"device.bus": "pci"},
         "ports": [{"name": "hdmi-output-0", "description": "HDMI / DisplayPort", "type": "HDMI", "availability": "available"}]},
        {"name": "bluez_output.00_1B_66_A1_B2_C3.1", "description": "Comrade's headphones",
         "properties": {"device.form_factor": "headphone", "device.bus": "bluetooth"}, "ports": []}
    ]""";

    /// Where sound can play, one row each, the one it plays through now chosen: choosing another switches to it (its
    /// port, then the default output), and the volume then follows it.
    private async void show_outputs (string? failed = null) {
        uint request = ++outputs_request;
        string current = "alsa_output.pci-0000_00_1f.3.analog-stereo", none_there = "No sound outputs are available.";
        Panels.Output[] outputs = {};
        try {
            outputs = Panels.outputs_of (sample ? Crimson.Core.SoundDevice.parse (SAMPLE_SINKS, Crimson.Core.SoundKind.OUTPUT)
                : yield sound.devices (Crimson.Core.SoundKind.OUTPUT, null, out current), current);
        } catch (Crimson.Core.SoundError.UNAVAILABLE e) { none_there = "Choosing an output needs pactl (PipeWire's or PulseAudio's)."; }
        catch (Error e) { none_there = "The sound server isn't answering."; }
        if (request != outputs_request || outputs_box.get_root () == null) return;
        empty_box (outputs_box);
        var heading = new Gtk.Label ("Sound output");
        heading.add_css_class ("caption");
        heading.xalign = 0;
        outputs_box.append (heading);
        if (outputs.length == 0) {
            var none = new Gtk.Label (none_there);
            none.add_css_class ("caption");
            none.xalign = 0;
            none.wrap = true;
            outputs_box.append (none);
            return;
        }
        Gtk.CheckButton? group = null;
        foreach (var o in outputs) {
            var b = new Gtk.CheckButton ();
            b.add_css_class ("output");
            if (group != null) b.group = group; else group = b;
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            var icon = new Gtk.Image.from_icon_name (o.icon);
            icon.valign = Gtk.Align.CENTER;
            row.append (icon);
            var names = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            names.valign = Gtk.Align.CENTER;
            names.hexpand = true;
            var name = new Gtk.Label (o.label);
            name.xalign = 0;
            name.ellipsize = Pango.EllipsizeMode.END;
            name.max_width_chars = 1;
            name.hexpand = true;
            names.append (name);
            if (o.detail != "") {
                var detail = new Gtk.Label (o.detail);
                detail.add_css_class ("caption");
                detail.xalign = 0;
                detail.ellipsize = Pango.EllipsizeMode.END;
                detail.max_width_chars = 1;
                names.append (detail);
            }
            row.append (names);
            b.child = row;
            b.active = o.current;
            b.tooltip_text = o.detail != "" ? "%s (%s)".printf (o.label, o.detail) : o.label;
            b.update_property (Gtk.AccessibleProperty.LABEL, b.tooltip_text, -1);
            b.set_data<string> ("control", "output:" + o.sink + "\t" + o.port);
            var chosen = o;
            b.toggled.connect (() => { if (b.active && !chosen.current) switch_output.begin (chosen); });
            outputs_box.append (b);
        }
        if (failed != null) {
            var note = new Gtk.Label ("Couldn’t switch to %s.".printf (failed));
            note.add_css_class ("caption");
            note.add_css_class ("warning");
            note.xalign = 0;
            note.wrap = true;
            outputs_box.append (note);
        }
    }

    private async void switch_output (Panels.Output o) {
        if (sample) {
            // the sample has no sound server: it shows the choice and nothing more
            return;
        }
        bool ok = true;
        try { yield sound.choose (Crimson.Core.SoundKind.OUTPUT, o.sink, o.port); } catch (Error e) { ok = false; }
        yield show_outputs (ok ? null : o.label);
        if (vol_scale.get_root () != null) yield read_volume ();
    }

    // ── the sidebar: the clock, the month and the day's events, what's playing, and the notifications ──

    private DateTime? month = null;
    private DateTime chosen = new DateTime.now_local ();
    private Gtk.Label date_line;
    private Gtk.Label next_line;
    private Gtk.Box month_box;
    private Gtk.Box agenda;
    private Gtk.Box player_box;
    private Gtk.Box notes_box;
    private EventStore? events;
    private GenericSet<string> opened_groups = new GenericSet<string> (str_hash, str_equal);
    private bool month_open;          // the whole month, or (the default) the chosen day's week

    /// The sidebar's one remembered choice, in ~/.config/redstaros/panels.ini: the month open or only the week.
    private static string choices_file () {
        return Path.build_filename (Environment.get_user_config_dir (), "redstaros", "panels.ini");
    }

    private static bool remembered_month_open () {
        var k = new KeyFile ();
        try { k.load_from_file (choices_file (), KeyFileFlags.NONE); return k.get_boolean ("sidebar", "month"); }
        catch (Error e) { return false; }
    }

    private void remember_month_open () {
        if (sample) return;
        var k = new KeyFile ();
        try { k.load_from_file (choices_file (), KeyFileFlags.KEEP_COMMENTS); } catch (Error e) { }
        k.set_boolean ("sidebar", "month", month_open);
        try {
            DirUtils.create_with_parents (Path.get_dirname (choices_file ()), 0700);
            k.save_to_file (choices_file ());
        } catch (Error e) { warning ("panels.ini: %s", e.message); }
    }

    private void sidebar () {
        var now = new DateTime.now_local ();
        if (month == null) {
            month = new DateTime.local (now.get_year (), now.get_month (), 1, 12, 0, 0);
            chosen = now;
            month_open = !sample && remembered_month_open ();
        }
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

        // the date and what's next (the taskbar's clock, just clicked, already says the time)
        date_line = new Gtk.Label ("");
        date_line.add_css_class ("panel-date");
        date_line.xalign = 0;
        content.append (date_line);
        var next = new Gtk.Button ();
        next.add_css_class ("flat");
        next.add_css_class ("next");
        next_line = new Gtk.Label ("");
        next_line.xalign = 0;
        next_line.ellipsize = Pango.EllipsizeMode.END;
        next_line.max_width_chars = 1;
        next_line.hexpand = true;
        next.child = next_line;
        next.tooltip_text = "Open Calendar";
        next.clicked.connect (() => act ("calendar"));
        content.append (next);
        tick ();
        if (ticking == 0) ticking = Timeout.add_seconds (30, () => { tick (); return Source.CONTINUE; });

        // what needs the person: the notifications
        content.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        notes_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        content.append (notes_box);
        show_notifications.begin ();

        // the week (or the month) and the chosen day's events
        content.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        month_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        var wheel = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.VERTICAL | Gtk.EventControllerScrollFlags.DISCRETE);
        wheel.scroll.connect ((dx, dy) => {
            if (dy != 0) step (dy > 0 ? 1 : -1);
            return true;
        });
        month_box.add_controller (wheel);
        content.append (month_box);
        agenda = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        content.append (agenda);
        show_month ((!) month);

        // what's playing (only while something does), the volume and the switches
        content.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        player_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        player_box.visible = false;
        content.append (player_box);
        show_player.begin ();
        controls ();

        content.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        footer ();
    }

    private void tick () {
        var now = new DateTime.now_local ();
        date_line.label = Panels.long_date (now);
        next_line.label = next_event (now);
    }

    /// The next thing planned in the coming week: "Next: Committee meeting at 09:30", "Today: Pay the rent" (all
    /// day), "Tomorrow: Choir rehearsal at 18:00", "Monday: …".
    private string next_event (DateTime now) {
        bool clock24 = get_or (state, "clock24h", "false") == "true";
        var at_now = now.format ("%H:%M");
        for (int d = 0; d < 7; d++) {
            var day = now.add_days (d);
            foreach (var e in events.on (date_key (day))) {
                if (d == 0 && e.time != "" && e.time < at_now) continue;
                string at = e.time == "" ? "" : " at " + (clock24 ? e.time : twelve_hour (e.time));
                // set apart: in one expression with the constants, the name of the day is freed before it's used
                string day_name = day.format ("%A");
                if (d == 0) day_name = e.time == "" ? "Today" : "Next";
                else if (d == 1) day_name = "Tomorrow";
                return "%s: %s%s".printf (day_name, e.title, at);
            }
        }
        return "Nothing planned this week";
    }

    private static string twelve_hour (string hhmm) {
        int h = int.parse (hhmm[0:2]), m = int.parse (hhmm[3:5]);
        return "%d:%02d %s".printf (h % 12 == 0 ? 12 : h % 12, m, h < 12 ? "AM" : "PM");
    }

    private static void empty_box (Gtk.Box box) {
        Gtk.Widget? c;
        while ((c = box.get_first_child ()) != null) box.remove (c);
    }

    /// A month on (or back) with the month open; a week with only the week shown.
    private void step (int by) {
        if (month_open) { show_month (month.add_months (by)); return; }
        chosen = chosen.add_days (7 * by);
        show_month (chosen);
    }

    private void show_month (DateTime m) {
        month = new DateTime.local (m.get_year (), m.get_month (), 1, 12, 0, 0);
        empty_box (month_box);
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
        prev.tooltip_text = month_open ? "Previous month" : "Previous week";
        prev.clicked.connect (() => step (-1));
        bar.append (prev);
        var next = new Gtk.Button.from_icon_name ("go-next-symbolic");
        next.add_css_class ("flat");
        next.tooltip_text = month_open ? "Next month" : "Next week";
        next.clicked.connect (() => step (1));
        bar.append (next);
        var fold = new Gtk.Button.from_icon_name (month_open ? "pan-up-symbolic" : "pan-down-symbolic");
        fold.add_css_class ("flat");
        fold.tooltip_text = month_open ? "Show only the week" : "Show the whole month";
        fold.clicked.connect (() => {
            month_open = !month_open;
            remember_month_open ();
            show_month (chosen);
        });
        bar.append (fold);
        month_box.append (bar);

        var grid = new Gtk.Grid ();
        grid.column_homogeneous = true;
        grid.row_spacing = 2;
        int first = Panels.first_weekday (Panels.time_locale ());
        var days = month_open ? Panels.page_days (month.get_year (), month.get_month (), first)
                              : Panels.week_days (chosen, first);
        for (int i = 0; i < 7; i++) {
            // the weekday's short name (two letters), from a day that is one
            string day_name = days[i].format ("%a");
            var l = new Gtk.Label (day_name.char_count () > 2 ? day_name.substring (0, day_name.index_of_nth_char (2)) : day_name);
            l.add_css_class ("caption");
            grid.attach (l, i, 0);
        }
        for (int i = 0; i < days.length; i++) {
            var d = days[i];
            var b = new Gtk.Button ();
            b.add_css_class ("day");
            bool in_month = !month_open || d.get_month () == month.get_month ();
            if (!in_month) b.add_css_class ("other");
            if (Panels.same_day (d, today)) b.add_css_class ("today");
            else if (Panels.same_day (d, chosen)) b.add_css_class ("chosen");
            var cell = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            var num = new Gtk.Label (d.get_day_of_month ().to_string ());
            num.add_css_class ("num");
            num.halign = Gtk.Align.CENTER;
            cell.append (num);
            var dot = new Gtk.Label ("•");
            dot.add_css_class ("dot");
            dot.opacity = events.busy (date_key (d)) ? 1 : 0;
            cell.append (dot);
            b.child = cell;
            b.tooltip_text = Panels.long_date (d);
            b.halign = Gtk.Align.CENTER;
            b.clicked.connect (() => { chosen = d; show_month (month_open && in_month ? (!) month : d); });
            grid.attach (b, i % 7, 1 + i / 7);
        }
        month_box.append (grid);
        show_agenda ();
    }

    private void show_agenda () {
        empty_box (agenda);
        var today = new DateTime.now_local ();
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        string day;
        if (Panels.same_day (chosen, today)) day = "Today";
        else if (Panels.same_day (chosen, today.add_days (1))) day = "Tomorrow";
        else day = Panels.long_date (chosen);
        var heading = new Gtk.Label (day);
        heading.add_css_class ("tile-title");
        heading.xalign = 0;
        heading.hexpand = true;
        head.append (heading);
        var open = new Gtk.Button.with_label ("Open Calendar");
        open.add_css_class ("flat");
        open.add_css_class ("link-button");
        open.clicked.connect (() => act ("calendar"));
        head.append (open);
        agenda.append (head);
        var on = events.on (date_key (chosen));
        if (on.length == 0) {
            var nothing = new Gtk.Label ("Nothing planned.");
            nothing.add_css_class ("caption");
            nothing.xalign = 0;
            agenda.append (nothing);
        }
        agenda_add_field ();
        if (on.length == 0) return;
        foreach (var e in on) {
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            var mark = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            mark.add_css_class ("event-mark");
            row.append (mark);
            var when = new Gtk.Label (e.time.length > 0 ? e.time : e.holiday ? "Holiday" : "All day");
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
            agenda.insert_child_after (row, agenda.get_last_child ().get_prev_sibling ());
        }
    }

    /// "Add an event": a time first if it has one ("18:00 Choir rehearsal"), saved in the calendar's own file.
    private void agenda_add_field () {
        var add = new Gtk.Entry ();
        add.add_css_class ("add-event");
        add.placeholder_text = "Add an event, like 18:00 Choir rehearsal";
        add.update_property (Gtk.AccessibleProperty.LABEL, "Add an event to " + Panels.long_date (chosen), -1);
        add.primary_icon_name = "list-add-symbolic";
        add.width_chars = 1;              // as wide as the sidebar, not as its hint
        add.activate.connect (() => {
            var text = add.text.strip ();
            if (text == "") return;
            string time = "", title = text;
            int space = text.index_of (" ");
            if (space > 0) {
                var t = parse_time (text[0:space]);
                if (t != null && t != "") { time = t; title = text.substring (space + 1).strip (); }
            }
            if (title == "") return;
            events.add (date_key (chosen), time, title);
            show_month (month_open ? (!) month : chosen);
            tick ();
        });
        agenda.append (add);
    }

    // what's playing: any program that speaks MPRIS (Music, Video, Crimson Online's pages, other players)
    private string player_name = "";

    private async void show_player () {
        string title = "", artist = "", who = "", status = "", art = "";
        if (sample) {
            who = "Music"; title = "The Internationale"; artist = "Choir of the Workers' Hall"; status = "Playing";
        } else {
            DBusConnection bus;
            try { bus = yield Bus.get (BusType.SESSION); } catch (Error e) { return; }
            string[] names = {};
            try {
                var listed = yield bus.call ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "ListNames",
                                             null, new VariantType ("(as)"), DBusCallFlags.NONE, 2000, null);
                names = listed.get_child_value (0).get_strv ();
            } catch (Error e) { return; }
            string found = "";
            foreach (var n in names) {
                if (!n.has_prefix ("org.mpris.MediaPlayer2.")) continue;
                try {
                    var all = yield bus.call (n, "/org/mpris/MediaPlayer2", "org.freedesktop.DBus.Properties", "GetAll",
                                              new Variant ("(s)", "org.mpris.MediaPlayer2.Player"), new VariantType ("(a{sv})"),
                                              DBusCallFlags.NONE, 1000, null);
                    var props = all.get_child_value (0);
                    var st = props.lookup_value ("PlaybackStatus", VariantType.STRING);
                    string s = st != null ? st.get_string () : "Stopped";
                    if (found != "" && (status == "Playing" || s == "Stopped")) continue;   // the one playing wins
                    var md = props.lookup_value ("Metadata", new VariantType ("a{sv}"));
                    string t = "", a = "", u = "";
                    if (md != null) {
                        var tv = md.lookup_value ("xesam:title", VariantType.STRING);
                        if (tv != null) t = tv.get_string ();
                        var av = md.lookup_value ("xesam:artist", VariantType.STRING_ARRAY);
                        if (av != null) a = string.joinv (", ", av.get_strv ());
                        var uv = md.lookup_value ("mpris:artUrl", VariantType.STRING);
                        if (uv != null) u = uv.get_string ();
                    }
                    if (t == "") continue;
                    found = n; status = s; title = t; artist = a; art = u;
                } catch (Error e) { }
            }
            if (found == "") { player_name = ""; player_box.visible = false; return; }
            player_name = found;
            who = found.substring ("org.mpris.MediaPlayer2.".length);
            try {
                var id = yield bus.call (found, "/org/mpris/MediaPlayer2", "org.freedesktop.DBus.Properties", "Get",
                                         new Variant ("(ss)", "org.mpris.MediaPlayer2", "Identity"), new VariantType ("(v)"),
                                         DBusCallFlags.NONE, 1000, null);
                var v = id.get_child_value (0).get_variant ();
                if (v.is_of_type (VariantType.STRING)) who = v.get_string ();
            } catch (Error e) { }
        }

        empty_box (player_box);
        var card = Crimson.panel (Gtk.Orientation.HORIZONTAL, 10);
        Gtk.Widget cover;
        if (art.has_prefix ("file://")) {
            var pic = new Gtk.Picture.for_filename (art.substring ("file://".length));
            pic.content_fit = Gtk.ContentFit.COVER;
            // laid over a square of its own: a Gtk.Picture asks for its file's size, and a video's wide still took
            // the title's room
            var square = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            square.set_size_request (44, 44);
            var framed = new Gtk.Overlay ();
            framed.child = square;
            framed.add_overlay (pic);
            framed.overflow = Gtk.Overflow.HIDDEN;
            framed.add_css_class ("cover");
            cover = framed;
        } else {
            var icon = new Gtk.Image.from_icon_name ("audio-x-generic-symbolic");
            icon.pixel_size = 22;
            icon.set_size_request (44, 44);
            icon.add_css_class ("cover");
            cover = icon;
        }
        cover.valign = Gtk.Align.CENTER;
        card.append (cover);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        words.hexpand = true;
        words.valign = Gtk.Align.CENTER;
        var t = new Gtk.Label (title);
        t.add_css_class ("tile-title");
        t.xalign = 0;
        t.ellipsize = Pango.EllipsizeMode.END;
        t.max_width_chars = 1;
        t.hexpand = true;
        t.wrap = true;                      // a video's title is often long: two lines, and all of it on hover
        t.wrap_mode = Pango.WrapMode.WORD_CHAR;
        t.lines = 2;
        t.tooltip_text = title;
        words.append (t);
        var by = new Gtk.Label (artist != "" ? artist + " · " + who : who);
        by.add_css_class ("caption");
        by.xalign = 0;
        by.ellipsize = Pango.EllipsizeMode.END;
        by.max_width_chars = 1;
        words.append (by);
        card.append (words);
        var prev = new Gtk.Button.from_icon_name ("media-skip-backward-symbolic");
        prev.tooltip_text = "Previous";
        prev.clicked.connect (() => player_call ("Previous"));
        var play = new Gtk.Button.from_icon_name (status == "Playing" ? "media-playback-pause-symbolic" : "media-playback-start-symbolic");
        play.tooltip_text = status == "Playing" ? "Pause" : "Play";
        play.clicked.connect (() => player_call ("PlayPause"));
        var next = new Gtk.Button.from_icon_name ("media-skip-forward-symbolic");
        next.tooltip_text = "Next";
        next.clicked.connect (() => player_call ("Next"));
        foreach (var b in new Gtk.Button[] { prev, play, next }) {
            b.add_css_class ("media");
            b.valign = Gtk.Align.CENTER;
            card.append (b);
        }
        player_box.append (card);
        player_box.visible = true;
    }

    private void player_call (string method) {
        if (sample || player_name == "") return;
        string to = player_name;
        Bus.get.begin (BusType.SESSION, null, (o, r) => {
            try {
                var bus = Bus.get.end (r);
                bus.call.begin (to, "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2.Player", method, null, null,
                                DBusCallFlags.NONE, 2000, null, (o2, r2) => {
                    try { bus.call.end (r2); } catch (Error e) { }
                    Timeout.add (300, () => { show_player.begin (); return Source.REMOVE; });
                });
            } catch (Error e) { }
        });
    }

    // the notifications, grouped by the program that sent them, the newest group first
    private async void show_notifications () {
        uint request = ++note_request;
        // (when, title, text, app)
        int64[] whens = {};
        string[] titles = {}, texts = {}, apps = {};
        if (sample) {
            var at_sample = new DateTime.now_local ();
            whens = { at_sample.add_minutes (-4).to_unix (), at_sample.add_minutes (-38).to_unix (),
                      at_sample.add_minutes (-52).to_unix (), at_sample.add_days (-1).to_unix () };
            titles = { "Messenger · Comrade Ana", "Software Updates", "Messenger · Comrade Ben", "Calendar · Committee meeting" };
            texts = { "The minutes are ready: shall I read them out on Thursday?", "12 updates are ready to install.",
                      "I'll bring the leaflets.", "Starts at 09:30 in the hall." };
            apps = { "messenger", "software", "messenger", "calendar" };
        } else {
            var v = yield shell_ask ("Notifications");
            if (v != null) {
                var it = v.get_child_value (0).iterator ();
                int64 when;
                string t, m, a;
                while (it.next ("(xsss)", out when, out t, out m, out a)) { whens += when; titles += t; texts += m; apps += a; }
            }
        }
        if (request != note_request) return;
        var current = get_focus ();
        bool in_notes = current != null && current.is_ancestor (notes_box);
        string? keep = in_notes ? current.get_data<string> ("control") : null;
        bool refocus = in_notes || (focus_notes && (current == null || current is Gtk.ScrolledWindow));
        focus_notes = false;
        empty_box (notes_box);
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        var heading = new Gtk.Label ("Notifications");
        heading.add_css_class ("tile-title");
        heading.xalign = 0;
        heading.hexpand = true;
        head.append (heading);
        // Do not disturb beside what it quiets
        bool dnd = get_or (state, "dnd") == "true";
        var dnd_label = new Gtk.Label ("Do not disturb");
        dnd_label.add_css_class ("caption");
        head.append (dnd_label);
        var dnd_switch = new Gtk.Switch ();
        dnd_switch.active = dnd;
        dnd_switch.valign = Gtk.Align.CENTER;
        dnd_switch.tooltip_text = "New notifications wait here without popping up";
        dnd_switch.update_property (Gtk.AccessibleProperty.LABEL, "Do not disturb", -1);
        dnd_switch.notify["active"].connect (() => { if (dnd_switch.active != dnd) toggle ("dnd"); });
        quiet_switch = dnd_switch;
        head.append (dnd_switch);
        notes_box.append (head);
        if (dnd) {
            var quiet = new Gtk.Label ("New notifications wait here without popping up.");
            quiet.add_css_class ("caption");
            quiet.xalign = 0;
            quiet.wrap = true;
            notes_box.append (quiet);
        }
        if (whens.length == 0) {
            // one line, not a picture: the sidebar stays short when there's nothing to do
            var empty = new Gtk.Label ("You're all caught up.");
            empty.add_css_class ("caption");
            empty.xalign = 0;
            notes_box.append (empty);
            if (refocus) dnd_switch.grab_focus ();
            return;
        }

        var list = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        var now = new DateTime.now_local ();
        bool clock24 = get_or (state, "clock24h", "false") == "true";
        foreach (var key in Panels.group_order (apps, titles)) {
            int[] mine = {};
            for (int i = 0; i < whens.length; i++) if (Panels.group_key (apps[i], titles[i]) == key) mine += i;
            var card = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
            var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            var pic = apps[mine[0]] != "" ? Utility.picture (apps[mine[0]]) : null;
            var icon = pic != null ? new Gtk.Image.from_paintable (pic) : new Gtk.Image.from_icon_name ("preferences-system-notifications-symbolic");
            icon.pixel_size = 18;
            top.append (icon);
            var app_name = new Gtk.Label (Panels.app_of (titles[mine[0]]));
            app_name.add_css_class ("caption");
            app_name.xalign = 0;
            app_name.hexpand = true;
            app_name.ellipsize = Pango.EllipsizeMode.END;
            top.append (app_name);
            if (mine.length > 1) {
                var count = new Gtk.Label (mine.length.to_string ());
                count.add_css_class ("count");
                top.append (count);
            }
            card.append (top);
            bool all = opened_groups.contains (key);
            int shown = all ? mine.length : int.min (mine.length, 2);
            for (int j = 0; j < shown; j++) {
                int i = mine[j];
                var row = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
                var line = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
                // "Messenger · Comrade Ana": the subject over the text; "Software Updates": only the text (the
                // program's name is already the group's)
                var subject = Panels.subject_of (titles[i]);
                bool own_line = subject != "" || texts[i] == "";
                var t = new Gtk.Label (own_line ? (subject != "" ? subject : titles[i]) : texts[i]);
                t.xalign = 0;
                t.hexpand = true;
                t.valign = Gtk.Align.BASELINE_FILL;        // the smaller time on the same line as its first line
                if (own_line) {
                    t.add_css_class ("tile-title");
                    t.ellipsize = Pango.EllipsizeMode.END;
                    t.max_width_chars = 1;
                } else {
                    t.wrap = true;
                    t.wrap_mode = Pango.WrapMode.WORD_CHAR;
                    t.lines = 3;
                    t.ellipsize = Pango.EllipsizeMode.END;
                    t.max_width_chars = 28;
                }
                line.append (t);
                var w = new Gtk.Label (Panels.when (whens[i], now, clock24));
                w.add_css_class ("caption");
                w.valign = Gtk.Align.BASELINE_FILL;
                line.append (w);
                row.append (line);
                if (own_line && texts[i] != "") {
                    var m = new Gtk.Label (texts[i]);
                    m.xalign = 0;
                    m.wrap = true;
                    m.wrap_mode = Pango.WrapMode.WORD_CHAR;
                    m.lines = 3;
                    m.ellipsize = Pango.EllipsizeMode.END;
                    m.max_width_chars = 28;
                    row.append (m);
                }
                string row_key = "%s\t%s".printf (whens[i].to_string (), titles[i]);
                var open = new Gtk.Button ();
                open.add_css_class ("flat");
                open.add_css_class ("note");
                open.child = row;
                open.set_data<string> ("control", "open:" + row_key);
                open.update_property (Gtk.AccessibleProperty.LABEL, titles[i], -1);
                open.update_property (Gtk.AccessibleProperty.DESCRIPTION, texts[i], -1);
                open.hexpand = true;
                open.clicked.connect (() => act ("notification-open\t" + row_key));
                var gone = new Gtk.Button.from_icon_name ("window-close-symbolic");
                gone.add_css_class ("flat");
                gone.add_css_class ("dismiss");
                gone.valign = Gtk.Align.START;
                gone.tooltip_text = "Dismiss";
                gone.set_data<string> ("control", "dismiss:" + row_key);
                gone.update_property (Gtk.AccessibleProperty.LABEL, "Dismiss " + titles[i], -1);
                gone.clicked.connect (() => {
                    if (!sample) shell_ask.begin ("PanelAction", new Variant ("(s)", "notification-dismiss\t" + row_key));
                });
                var with_x = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
                with_x.append (open);
                with_x.append (gone);
                card.append (with_x);
            }
            if (mine.length > shown) {
                var more = new Gtk.Button.with_label (mine.length - shown == 1 ? "1 more" : "%d more".printf (mine.length - shown));
                more.add_css_class ("flat");
                more.add_css_class ("link-button");
                more.halign = Gtk.Align.START;
                more.clicked.connect (() => { opened_groups.add (key); show_notifications.begin (); });
                card.append (more);
            }
            list.append (card);
        }
        // the whole sidebar scrolls when the shell gives it a height (and a sample is drawn whole)
        if (height > 0 || sample) notes_box.append (list);
        else notes_box.append (scrolled (list, 360));
        var clear_all = new Gtk.Button.with_label ("Clear all");
        clear_all.add_css_class ("flat");
        clear_all.add_css_class ("link-button");
        clear_all.halign = Gtk.Align.END;
        clear_all.clicked.connect (() => act ("clear-notifications", false));
        notes_box.append (clear_all);
        if (refocus && (keep == null || !restore_control (notes_box, keep))) dnd_switch.grab_focus ();
    }

    private Gtk.ScrolledWindow scrolled (Gtk.Widget inside, int most) {
        var s = new Gtk.ScrolledWindow ();
        s.hscrollbar_policy = Gtk.PolicyType.NEVER;
        s.propagate_natural_height = true;
        s.max_content_height = most;
        s.child = inside;
        return s;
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

    // ── the emoji ──

    private void emoji () {
        var pane = new EmojiPanel (this, sample);
        pane.picked.connect ((text) => { type_emoji.begin (text); close (); });
        content.append (pane);
        pane.grab_focus ();
    }

    /// Typed into the window that was in use, by redstar-comp once this one has gone. When the shell can't, they're
    /// left on the clipboard.
    private async void type_emoji (string text) {
        if (sample) return;
        var clipboard = get_clipboard ();
        var typed = yield shell_ask ("TypeEmoji", new Variant ("(s)", text));
        if (typed == null) clipboard.set_text (text);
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

/// Whether the panels are glass now: always, but under high contrast.
bool glass_on;
Gtk.CssProvider? glass_css;

/// The taskbar's glass for the panels (DESIGN.md, the colour table's "Start, sidebar and notification pop-up"): its tint (TaskbarTint, deepened as the taskbar's is) at
/// Panels.glass_alpha of its opacity (TaskbarOpacity), lit from above with long reflections leaning across it, as the
/// glass title bars are. The text on it is white whichever theme is on, as the taskbar's labels are, so the panels take
/// the dark theme's colours; high contrast keeps the theme's solid panel. A sample uses the smoked glass at 60%.
void panel_glass (bool sample) {
    glass_on = sample || !Crimson.Theme.high_contrast_from_settings ();
    int r, g, b, opacity;
    if (sample) {
        Crimson.Theme.taskbar_tint ("", Crimson.Theme.DEFAULT_ACCENT, out r, out g, out b);
        opacity = 60;
    } else Crimson.Theme.glass_from_settings (out r, out g, out b, out opacity);
    if (glass_on) {
        Crimson.Mode mode;
        string accent;
        Crimson.Theme.from_settings (out mode, out accent);
        Crimson.Theme.apply_mode (Crimson.Mode.DARK, accent);
    }
    int alpha = Panels.glass_alpha (opacity);
    // written out by hand: printf's %f would follow the locale and give "0,80"
    var a = alpha >= 100 ? "1" : "0.%02d".printf (alpha);
    var css = "window.crimson-panel.glass { background-color: rgba(%d, %d, %d, %s); }".printf (r, g, b, a);
    var display = Gdk.Display.get_default ();
    if (display == null) return;
    if (glass_css == null) {
        glass_css = new Gtk.CssProvider ();
        Gtk.StyleContext.add_provider_for_display (display, glass_css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 3);
    }
    glass_css.load_from_string (css);
}

void add_panel_css () {
    if (panel_css_added) return;
    panel_css_added = true;
    var css = new Gtk.CssProvider ();
    css.load_from_string ("""
        window.crimson-panel { background-color: @menu; background-image: none; border: 1px solid @border; border-radius: 14px; }
        /* on the deck (DESIGN.md, "Deck keys"): each tile a raised panel, the toggles and pills raised keys that stay
           pressed in with an accent edge while on, today a glossy dome, the count a glossy badge, the cover in a sunk
           well and the player's keys round raised keys */
        window.crimson-panel .tile { padding: 10px 12px; border-radius: 14px; border: none;
                background-color: mix(@backdrop_top, @fg, 0.035);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.07), rgba(255, 255, 255, 0.0) 40%, rgba(0, 0, 0, 0.05));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.12), 0 0 0 1px rgba(0, 0, 0, 0.35), 0 2px 3px rgba(0, 0, 0, 0.25); }
        window.crimson-panel .panel-date { font-size: 20px; font-weight: 600; }
        window.crimson-panel button.next { padding: 2px 0; margin-top: -6px; min-height: 0; background: none; box-shadow: none;
                                           color: alpha(@fg, 0.7); }
        window.crimson-panel button.next:hover { color: @fg; }
        window.crimson-panel button:focus-visible, window.crimson-panel switch:focus-visible,
        window.crimson-panel scale:focus-visible { outline: 2px solid currentColor; outline-offset: -2px; }
        window.crimson-panel button.pill { padding: 6px 10px; min-height: 0; border-radius: 999px; font-size: 12px; border: none;
                background-color: mix(@backdrop_top, @fg, 0.04);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.16), rgba(255, 255, 255, 0.03) 55%, rgba(0, 0, 0, 0.10));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), 0 0 0 1px rgba(0, 0, 0, 0.38), 0 2px rgba(0, 0, 0, 0.32), 0 3px 6px rgba(0, 0, 0, 0.22); }
        window.crimson-panel button.pill:hover { background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.22), rgba(255, 255, 255, 0.07) 55%, rgba(0, 0, 0, 0.06)); }
        window.crimson-panel button.pill:active { background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.14), rgba(0, 0, 0, 0.04));
                box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.40), 0 0 0 1px rgba(0, 0, 0, 0.38); }
        window.crimson-panel button.pill.on { background-color: mix(@backdrop_top, @fg, 0.04); background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.18), rgba(0, 0, 0, 0.05));
                box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.40), inset 0 0 0 1px alpha(@accent, 0.70), 0 0 8px alpha(@accent, 0.30); }
        window.crimson-panel button.pill.on image { color: @accent_text; }
        window.crimson-panel.tablet button.pill { min-height: 32px; font-size: 13px; }
        window.crimson-panel button.pill .chevron { -gtk-icon-size: 12px; opacity: 0.6; }
        /* a notification's row: its text in line with the program's picture above it, the highlight out in the margin;
           its cross under the count (4 px of its 24 out in the margin the same way) and level with the row's first line */
        window.crimson-panel button.note { padding: 4px 6px; margin-left: -6px; border-radius: 8px; background: none; border: none;
                                           box-shadow: none; min-height: 0; font-weight: normal; }
        window.crimson-panel button.note:hover { background-color: @hover; }
        window.crimson-panel button.dismiss { min-width: 24px; min-height: 24px; padding: 0; margin: 2px -4px 0 0; border: none;
                                              opacity: 0.55; }
        window.crimson-panel button.dismiss:hover { opacity: 1; }
        window.crimson-panel button.session { padding: 6px 0; }
        window.crimson-panel .tile-title { font-weight: 600; }
        window.crimson-panel .avatar { border-radius: 999px; }
        window.crimson-panel button.day { min-width: 34px; min-height: 0; padding: 2px 0 0 0; border-radius: 8px;
                                          background-color: transparent; border: none; box-shadow: none; }
        window.crimson-panel button.day .num { min-width: 26px; min-height: 26px; border-radius: 999px; }
        window.crimson-panel button.day:hover .num { background-color: @hover; }
        window.crimson-panel button.day.other { opacity: 0.35; }
        window.crimson-panel button.day.today .num { background-color: @accent; color: #FFFFFF; font-weight: bold; text-shadow: 0 -1px rgba(0, 0, 0, 0.35);
                background-image: radial-gradient(ellipse at 50% 18%, rgba(255, 255, 255, 0.55), rgba(255, 255, 255, 0.0) 55%), linear-gradient(to bottom, rgba(255, 255, 255, 0.0) 50%, rgba(0, 0, 0, 0.25));
                box-shadow: inset 0 -1px 2px rgba(0, 0, 0, 0.35), 0 0 0 1px rgba(0, 0, 0, 0.35), 0 2px 3px rgba(0, 0, 0, 0.35); }
        window.crimson-panel button.day.chosen .num { box-shadow: inset 0 0 0 1.5px @accent; }
        window.crimson-panel button.day .dot { font-size: 8px; margin-top: -2px; color: @accent; }
        window.crimson-panel .event-mark { min-width: 3px; border-radius: 2px; background-color: @accent; }
        window.crimson-panel .clip { border-radius: 8px; background-color: alpha(@fg, 0.06); }
        /* the emoji: a tray of them, the chosen one on a lighter key, the group shown lit in the accent as a pill that is on */
        window.crimson-panel .emoji-groups button { min-width: 0; min-height: 32px; padding: 0; border-radius: 8px; border: none; }
        window.crimson-panel .emoji-groups button:checked { background-color: alpha(@accent, 0.30); background-image: none;
                box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.35), inset 0 0 0 1px alpha(@accent, 0.85); }
        window.crimson-panel gridview { background: none; }
        window.crimson-panel gridview > child { padding: 4px 0; border-radius: 8px; background: none; outline-offset: -2px; }
        window.crimson-panel gridview > child label.emoji { font-size: 24px; }
        window.crimson-panel gridview > child:selected { background-color: alpha(@fg, 0.16); box-shadow: inset 0 1px rgba(255, 255, 255, 0.18); }
        window.crimson-panel gridview > child:focus-visible { outline: 2px solid currentColor; }
        window.crimson-panel.glass label.emoji { text-shadow: none; }
        window.crimson-panel .emoji-foot { min-height: 40px; }
        window.crimson-panel .emoji-foot label.emoji { font-size: 28px; }
        window.crimson-panel .emoji-foot label.waiting { font-size: 20px; text-shadow: none; }
        window.crimson-panel button.tone { min-width: 24px; min-height: 24px; padding: 0; border-radius: 999px; background: none; border: none; box-shadow: none; }
        window.crimson-panel button.tone > box { min-width: 14px; min-height: 14px; border-radius: 999px;
                background-image: radial-gradient(ellipse at 50% 18%, rgba(255, 255, 255, 0.45), rgba(255, 255, 255, 0.0) 60%);
                box-shadow: 0 0 0 1px rgba(0, 0, 0, 0.45), 0 1px 2px rgba(0, 0, 0, 0.35); }
        window.crimson-panel button.tone:hover { background-color: @hover; }
        window.crimson-panel button.tone:checked { box-shadow: inset 0 0 0 2px @fg; }
        window.crimson-panel .tone-0 { background-color: #F0BC4A; }
        window.crimson-panel .tone-1 { background-color: #F5CDB0; }
        window.crimson-panel .tone-2 { background-color: #E3B48A; }
        window.crimson-panel .tone-3 { background-color: #BC8558; }
        window.crimson-panel .tone-4 { background-color: #8E5836; }
        window.crimson-panel .tone-5 { background-color: #573628; }
        window.high-contrast.crimson-panel .emoji-groups button:checked, window.high-contrast.crimson-panel gridview > child:selected {
                background: none; box-shadow: none; outline: 2px solid #FFD700; outline-offset: -2px; }
        window.crimson-panel .link-button { color: @accent_text; padding: 0 4px; }
        window.crimson-panel .count { font-size: 11px; font-weight: 600; padding: 0 7px; border-radius: 999px;
                                      background-color: @accent; color: #FFFFFF;
                background-image: radial-gradient(ellipse at 50% 18%, rgba(255, 255, 255, 0.55), rgba(255, 255, 255, 0.0) 55%), linear-gradient(to bottom, rgba(255, 255, 255, 0.0) 50%, rgba(0, 0, 0, 0.25));
                box-shadow: inset 0 -1px 2px rgba(0, 0, 0, 0.35), 0 0 0 1px rgba(0, 0, 0, 0.35), 0 2px 3px rgba(0, 0, 0, 0.35); }
        window.crimson-panel .cover { border-radius: 8px;
                background-color: alpha(@fg, 0.035);
                box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.30), inset 0 0 0 1px rgba(0, 0, 0, 0.22), 0 1px alpha(@fg, 0.07); }
        window.crimson-panel button.media { min-width: 28px; min-height: 28px; padding: 4px; border-radius: 999px; border: none;
                background-color: mix(@backdrop_top, @fg, 0.04);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.16), rgba(255, 255, 255, 0.03) 55%, rgba(0, 0, 0, 0.10));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.20), 0 0 0 1px rgba(0, 0, 0, 0.38), 0 2px rgba(0, 0, 0, 0.32), 0 3px 6px rgba(0, 0, 0, 0.22); }
        window.crimson-panel button.media:hover { background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.22), rgba(255, 255, 255, 0.07) 55%, rgba(0, 0, 0, 0.06)); }
        window.crimson-panel button.media:active { background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.14), rgba(0, 0, 0, 0.04));
                box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.40), 0 0 0 1px rgba(0, 0, 0, 0.38); }
        window.crimson-panel entry { border: none;
                background-color: alpha(@fg, 0.035);
                box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.30), inset 0 0 0 1px rgba(0, 0, 0, 0.22), 0 1px alpha(@fg, 0.07); }
        /* the list of sound outputs under the volume: a row each, the one playing chosen */
        window.crimson-panel .outputs { margin: -4px 0 2px 0; }
        window.crimson-panel .outputs > label.caption { margin: 0 0 2px 4px; }
        window.crimson-panel checkbutton.output { padding: 6px 8px; border-radius: 8px; }
        window.crimson-panel checkbutton.output:hover { background-color: @hover; }
        window.crimson-panel checkbutton.output:checked { background-color: alpha(@accent, 0.16); box-shadow: inset 0 0 0 1px alpha(@accent, 0.55); }
        window.crimson-panel checkbutton.output > box { margin-left: 4px; }
        window.crimson-panel .warning { color: @warning; }
        window.crimson-panel button.outputs-toggle { min-width: 28px; min-height: 28px; padding: 0; border-radius: 999px; }

        /* Glass (panel_glass): the taskbar's tinted glass, its colour and opacity set there. Lit from above, with long
           soft reflections leaning across it as on the glass title bars, a lit line inside the dark edge, and what sits on
           it made of the same glass: the cards a lighter pane, the keys raised glass, the wells and fields sunk into it. */
        window.crimson-panel.glass { border: 1px solid rgba(0, 0, 0, 0.62);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.13), rgba(255, 255, 255, 0.03) 64px, rgba(255, 255, 255, 0.0) 180px),
                    linear-gradient(148deg, rgba(255, 255, 255, 0.0) 8%, rgba(255, 255, 255, 0.03) 14%, rgba(255, 255, 255, 0.0) 20%,
                        rgba(255, 255, 255, 0.0) 58%, rgba(255, 255, 255, 0.025) 64%, rgba(255, 255, 255, 0.0) 70%),
                    linear-gradient(rgba(255, 255, 255, 0.05), rgba(255, 255, 255, 0.05));
                box-shadow: inset 0 0 0 1px rgba(255, 255, 255, 0.16), inset 0 1px rgba(255, 255, 255, 0.30); }
        window.crimson-panel.glass label { text-shadow: 0 1px 2px rgba(0, 0, 0, 0.55); }
        window.crimson-panel.glass label.caption, window.crimson-panel.glass .caption label { color: rgba(255, 255, 255, 0.74); }
        window.crimson-panel.glass separator { min-height: 1px; background-color: rgba(0, 0, 0, 0.40); box-shadow: 0 1px rgba(255, 255, 255, 0.10); }
        window.crimson-panel.glass .panel, window.crimson-panel.glass .tile { border: none;
                background-color: rgba(255, 255, 255, 0.07);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.08), rgba(255, 255, 255, 0.0) 45%);
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.18), inset 0 0 0 1px rgba(255, 255, 255, 0.05), 0 0 0 1px rgba(0, 0, 0, 0.38), 0 2px 4px rgba(0, 0, 0, 0.22); }
        window.crimson-panel.glass button.pill, window.crimson-panel.glass button.media { background-color: rgba(255, 255, 255, 0.10);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.20), rgba(255, 255, 255, 0.04) 50%, rgba(0, 0, 0, 0.0) 51%, rgba(0, 0, 0, 0.10));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.30), inset 0 0 0 1px rgba(255, 255, 255, 0.06), 0 0 0 1px rgba(0, 0, 0, 0.50), 0 2px 3px rgba(0, 0, 0, 0.30); }
        window.crimson-panel.glass button.pill:hover, window.crimson-panel.glass button.media:hover { background-color: rgba(255, 255, 255, 0.16); }
        window.crimson-panel.glass button.pill:active, window.crimson-panel.glass button.media:active { background-color: rgba(0, 0, 0, 0.22);
                background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.25), rgba(255, 255, 255, 0.04));
                box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.50), 0 0 0 1px rgba(0, 0, 0, 0.50), 0 1px rgba(255, 255, 255, 0.10); }
        window.crimson-panel.glass button.pill.on { background-color: alpha(@accent, 0.30);
                background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.22), rgba(255, 255, 255, 0.05));
                box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.45), inset 0 0 0 1px alpha(@accent, 0.85), 0 0 0 1px rgba(0, 0, 0, 0.50), 0 0 10px alpha(@accent, 0.45); }
        window.crimson-panel.glass button.pill.on, window.crimson-panel.glass button.pill.on image { color: #FFFFFF; }
        window.crimson-panel.glass .cover, window.crimson-panel.glass entry { background-color: rgba(0, 0, 0, 0.28);
                box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.45), inset 0 0 0 1px rgba(0, 0, 0, 0.35), 0 1px rgba(255, 255, 255, 0.10); }
        window.crimson-panel.glass .outputs { margin: 0 0 2px 0; padding: 4px; border-radius: 10px; background-color: rgba(0, 0, 0, 0.22);
                box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.40), inset 0 0 0 1px rgba(0, 0, 0, 0.30), 0 1px rgba(255, 255, 255, 0.10); }
        window.crimson-panel.glass .outputs > label.caption { margin: 2px 0 2px 6px; }
        window.crimson-panel.glass checkbutton.output:hover { background-color: rgba(255, 255, 255, 0.08); }
        window.crimson-panel.glass checkbutton.output:checked { background-color: alpha(@accent, 0.26);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.10), rgba(255, 255, 255, 0.0));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.16), inset 0 0 0 1px alpha(@accent, 0.75), 0 0 8px alpha(@accent, 0.30); }
        window.crimson-panel.glass button.note:hover, window.crimson-panel.glass button.day:hover .num { background-color: rgba(255, 255, 255, 0.10); }
        window.crimson-panel.glass .link-button { color: #FFFFFF; text-decoration: underline; }
        window.crimson-panel.glass scrollbar { background: none; }
        window.high-contrast.crimson-panel .outputs { border: 1px solid white; }
        window.high-contrast.crimson-panel checkbutton.output:checked { background: none; box-shadow: none; border: 2px solid #FFD700; }
        window.high-contrast.crimson-panel .tile, window.high-contrast.crimson-panel button.pill, window.high-contrast.crimson-panel button.media,
        window.high-contrast.crimson-panel .cover, window.high-contrast.crimson-panel entry { background-image: none; box-shadow: none; border: 1px solid white; }
        window.high-contrast.crimson-panel button.pill.on { border: 2px solid #FFD700; }
        window.high-contrast.crimson-panel button.day.today .num, window.high-contrast.crimson-panel .count { background-image: none; box-shadow: none; }
    """);
    Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 2);
}

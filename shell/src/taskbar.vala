// SPDX-License-Identifier: GPL-3.0-or-later
// The taskbar: Start, the pinned and running programs (session/tasks.vala), and one button for the network, the
// volume, the battery and the clock that opens the sidebar (crimson-panels). redstar-comp gives it the "dock" role:
// along the bottom of the screen, keeping its height free of windows.
namespace Shell {

public class Taskbar : Gtk.ApplicationWindow {
    public const int HEIGHT = 48;
    public const string TITLE = "Crimson Banner taskbar";
    private const string TOKEN = "crimson-taskbar";
    private const int GAP = 8;

    private unowned Desk desk;
    private bool sample;
    private Gtk.Box tasks = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
    private Gtk.MenuButton start_button = new Gtk.MenuButton ();
    private StartMenu start;
    private Gtk.Popover start_popover = new Gtk.Popover ();
    private Gtk.Button status = new Gtk.Button ();
    private Gtk.Image net_icon = new Gtk.Image ();
    private Gtk.Image volume_icon = new Gtk.Image ();
    private Gtk.Image battery_icon = new Gtk.Image ();
    private Gtk.Label battery_text = new Gtk.Label ("");
    private Gtk.Label time = new Gtk.Label ("");
    private Gtk.Label date = new Gtk.Label ("");
    private Session.TaskItem[] items = {};
    private string status_tip = "";
    private string clock_tip = "";
    private uint64 was_active = 0;
    private int64 active_changed = 0;
    private uint rebuild_later = 0;

    public Taskbar (Desk desk, bool sample) {
        Object (application: desk, title: sample ? TITLE : Session.Comp.TOKEN_MARK + TOKEN, decorated: false);
        this.desk = desk;
        this.sample = sample;
        add_css_class ("crimson-taskbar");

        var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        bar.add_css_class ("taskbar");
        bar.height_request = HEIGHT;

        // Start: the banner
        start_button.add_css_class ("start");
        start_button.child = banner ();
        start_button.tooltip_text = "Start";
        start_button.direction = Gtk.ArrowType.UP;
        start = new StartMenu (desk, () => start_popover.popdown ());
        start_popover.child = start;
        start_popover.has_arrow = false;
        start_popover.add_css_class ("start-menu");
        start_popover.halign = Gtk.Align.START;
        start_popover.show.connect (() => start.opened ());
        start_button.popover = start_popover;
        bar.append (start_button);

        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.EXTERNAL;
        scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.hexpand = true;
        scroll.child = tasks;
        tasks.valign = Gtk.Align.CENTER;
        tasks.margin_start = 6;
        bar.append (scroll);

        // the network, volume and battery and the clock: one button, opening the sidebar
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        row.append (net_icon);
        row.append (volume_icon);
        var bat = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 3);
        bat.append (battery_icon);
        bat.append (battery_text);
        battery_text.add_css_class ("small");
        row.append (bat);
        var clock = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        clock.valign = Gtk.Align.CENTER;
        time.xalign = 1;
        time.add_css_class ("time");
        date.xalign = 1;
        date.add_css_class ("date");
        clock.append (time);
        clock.append (date);
        clock.margin_start = 4;
        row.append (clock);
        status.child = row;
        status.add_css_class ("status");
        status.clicked.connect (() => desk.panel ("sidebar"));
        var scrollwheel = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.VERTICAL);
        scrollwheel.scroll.connect ((dx, dy) => { if (dy != 0) desk.step_volume (dy < 0 ? 5 : -5); return true; });
        status.add_controller (scrollwheel);
        bar.append (status);

        // Show desktop: a sliver at the right end
        var show = new Gtk.Button ();
        show.add_css_class ("show-desktop");
        show.tooltip_text = "Show desktop";
        show.clicked.connect (() => desk.show_desktop_toggle ());
        bar.append (show);

        if (sample) {
            // CI's picture: a screen's worth, with Start open above the bar
            set_default_size (1280, 720);
            var stage = new Gtk.Overlay ();
            var backdrop = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            backdrop.add_css_class ("crimson-desktop");
            backdrop.add_css_class ("plain");
            backdrop.vexpand = true;
            var column = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            column.append (backdrop);
            column.append (bar);
            stage.child = column;
            var inline_start = new StartMenu (desk, () => {});
            inline_start.add_css_class ("start-menu-inline");
            inline_start.halign = Gtk.Align.START;
            inline_start.valign = Gtk.Align.END;
            inline_start.margin_start = GAP;
            inline_start.margin_bottom = HEIGHT + GAP;
            stage.add_overlay (inline_start);
            child = stage;
            sample_windows ();
        } else {
            set_default_size (1280, HEIGHT);
            child = bar;
        }

        desk.comp.windows.changed.connect (() => {
            var a = desk.comp.windows.active;
            if (a != was_active) {
                // a click on the taskbar takes the keyboard (the active window becomes none): remember which it was
                if (a == 0) active_changed = get_monotonic_time ();
                was_active = a == 0 ? was_active : a;
                if (a != 0) active_changed = 0;
            }
            rebuild_soon ();
        });
        desk.comp.desktops.changed.connect (rebuild_soon);
        desk.apps.changed.connect (rebuild_soon);
        desk.comp.token.connect ((name, id) => { if (name == TOKEN) title = TITLE; });

        Timeout.add_seconds (1, () => { tick (); return Source.CONTINUE; });
        Timeout.add_seconds (8, () => { refresh_status (); return Source.CONTINUE; });
    }

    /// Placed by redstar-comp (the role), then shown. Its title names it to redstar-comp first (a token), so the
    /// desktop can give it the keyboard (Start from the Super key); the real title follows, which the role matches.
    public void show_taskbar () {
        if (desk.comp.connected) desk.comp.role ("dock", TITLE, 0, 0, 0, HEIGHT);
        else if (!sample) title = TITLE;
        rebuild ();
        tick ();
        refresh_status ();
        present ();
        // should the token not come back (an older redstar-comp), the real title anyway
        Timeout.add (2000, () => { if (title != TITLE) title = TITLE; return Source.REMOVE; });
    }

    private Gtk.Widget banner () {
        var d = new Gtk.DrawingArea ();
        d.set_content_width (22);
        d.set_content_height (22);
        d.set_draw_func ((area, cr, w, h) => {
            // a banner on its rod: the rod across the top, the cloth hanging with a swallowtail
            Gdk.RGBA red = Gdk.RGBA ();
            red.parse (desk.settings.accent);
            cr.set_source_rgba (0.85, 0.85, 0.85, 1);
            cr.rectangle (2, 2, w - 4, 2.2);
            cr.fill ();
            cr.set_source_rgba (red.red, red.green, red.blue, 1);
            cr.move_to (5, 5);
            cr.line_to (w - 5, 5);
            cr.line_to (w - 5, h - 2);
            cr.line_to (w / 2.0, h - 7);
            cr.line_to (5, h - 2);
            cr.close_path ();
            cr.fill ();
        });
        return d;
    }

    // ── Start ──

    public void toggle_start () {
        if (start_popover.visible) { start_popover.popdown (); return; }
        // the keyboard to the taskbar, so Start's search takes the typing
        var id = desk.comp.id_of_token (TOKEN);
        if (id != 0) desk.comp.activate (id);
        start_button.popup ();
    }

    // ── the buttons ──

    private void rebuild_soon () {
        if (rebuild_later != 0) return;
        rebuild_later = Idle.add (() => { rebuild_later = 0; rebuild (); return Source.REMOVE; });
    }

    public void rebuild () {
        items = Session.Tasks.build (desk.settings.pinned_apps, desk.comp.windows.all (), desk.apps, desk.comp.desktops);
        Gtk.Widget? c;
        while ((c = tasks.get_first_child ()) != null) tasks.remove (c);
        foreach (var t in items) tasks.append (button_for (t));
    }

    private Gtk.Widget button_for (Session.TaskItem t) {
        var b = new Gtk.Button ();
        b.add_css_class ("task");
        var stack = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        var icon = Icons.image (t.app != null ? t.app.icon : null, 24, t.windows.length > 0 ? t.windows[0].app_id : null);
        stack.append (icon);
        var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        bar.add_css_class ("runbar");
        bar.halign = Gtk.Align.CENTER;
        stack.append (bar);
        b.child = stack;
        bool active = false;
        foreach (var w in t.windows) if (w.id == desk.comp.windows.active) active = true;
        if (t.running) b.add_css_class ("running");
        if (active) b.add_css_class ("active");
        if (t.windows.length > 1) b.add_css_class ("many");
        b.tooltip_text = t.windows.length == 1 && t.windows[0].title != "" && t.app != null
            ? "%s\n%s".printf (t.app.name, t.windows[0].title) : t.name;
        b.update_property (Gtk.AccessibleProperty.LABEL, t.name + (t.running ? (t.windows.length > 1 ? ", %d windows".printf (t.windows.length) : ", open") : ""), -1);
        b.clicked.connect (() => press (t, b));

        var other = new Gtk.GestureClick ();
        other.button = 0;
        other.pressed.connect ((n, x, y) => {
            var btn = other.get_current_button ();
            if (btn == Gdk.BUTTON_SECONDARY) { other.set_state (Gtk.EventSequenceState.CLAIMED); task_menu (t, b); }
            else if (btn == Gdk.BUTTON_MIDDLE) { other.set_state (Gtk.EventSequenceState.CLAIMED); launch (t); }
        });
        b.add_controller (other);
        return b;
    }

    /// The active window, counting the one that was active a moment ago (the click on the taskbar took the keyboard).
    private uint64 active_now () {
        var a = desk.comp.windows.active;
        if (a != 0) return a;
        return active_changed != 0 && get_monotonic_time () - active_changed < 800000 ? was_active : 0;
    }

    private void press (Session.TaskItem t, Gtk.Widget b) {
        switch (Session.Tasks.click_action (t, active_now ())) {
            case "launch": launch (t); break;
            case "minimize": desk.comp.snap (t.windows[0].id, "minimize"); break;
            case "activate": desk.comp.activate (t.windows[0].id); break;
            default: choose (t, b); break;
        }
    }

    private void launch (Session.TaskItem t) {
        if (t.app != null) Session.Apps.launch (t.app);
    }

    /// Super+1…9: the n-th button.
    public void press_number (int n) {
        if (n >= 1 && n <= items.length) {
            var b = tasks.get_first_child ();
            for (int i = 1; i < n && b != null; i++) b = b.get_next_sibling ();
            if (b != null) press (items[n - 1], b);
        }
    }

    private Gtk.Popover popover_at (Gtk.Widget b) {
        var pop = new Gtk.Popover ();
        pop.has_arrow = false;
        pop.add_css_class ("menu");
        pop.set_parent (b);
        pop.position = Gtk.PositionType.TOP;
        pop.closed.connect (() => Idle.add (() => { pop.unparent (); return Source.REMOVE; }));
        return pop;
    }

    private Gtk.Button menu_item (Gtk.Box box, Gtk.Popover pop, string text, string? icon, owned Desktop.Callback act) {
        var b = new Gtk.Button ();
        b.add_css_class ("flat");
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        if (icon != null) row.append (new Gtk.Image.from_icon_name (icon));
        var l = new Gtk.Label (text);
        l.xalign = 0;
        l.ellipsize = Pango.EllipsizeMode.END;
        l.max_width_chars = 40;
        row.append (l);
        b.child = row;
        b.clicked.connect (() => { pop.popdown (); act (); });
        box.append (b);
        return b;
    }

    /// Several windows: which one.
    private void choose (Session.TaskItem t, Gtk.Widget b) {
        var pop = popover_at (b);
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        foreach (var w in t.windows) {
            var id = w.id;
            menu_item (box, pop, w.title != "" ? w.title : t.name, w.minimized ? "window-minimize-symbolic" : null, () => desk.comp.activate (id));
        }
        pop.child = box;
        pop.popup ();
    }

    /// The right button: open another, pin or unpin, close.
    private void task_menu (Session.TaskItem t, Gtk.Widget b) {
        var pop = popover_at (b);
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        var head = new Gtk.Label (t.name);
        head.add_css_class ("heading");
        head.xalign = 0;
        head.margin_start = head.margin_end = 10;
        head.margin_top = head.margin_bottom = 6;
        box.append (head);
        if (t.app != null) {
            menu_item (box, pop, t.running ? "Open another window" : "Open", "list-add-symbolic", () => launch (t));
            var id = t.app.id;
            bool pinned = id in desk.settings.pinned_apps;
            menu_item (box, pop, pinned ? "Unpin from taskbar" : "Pin to taskbar", pinned ? "view-pin-symbolic" : "view-pin-symbolic", () => toggle_pin (id));
        }
        if (t.windows.length > 0) {
            var ws = t.windows;
            menu_item (box, pop, t.windows.length > 1 ? "Close all windows" : "Close window", "window-close-symbolic", () => {
                foreach (var w in ws) desk.comp.close_window (w.id);
            });
        }
        pop.child = box;
        pop.popup ();
    }

    private void toggle_pin (string id) {
        string[] pins = {};
        bool was = false;
        foreach (var p in desk.settings.pinned_apps) { if (p == id) was = true; else pins += p; }
        if (!was) pins += id;
        desk.settings.set_strv ("PinnedApps", pins);
        try { desk.settings.save (); } catch (Error e) { warning ("settings: %s", e.message); }
        rebuild ();
    }

    // ── the status and the clock ──

    private void tick () {
        var now = new DateTime.now_local ();
        var t = now.format (desk.settings.clock_24h ? "%H:%M" : "%l:%M %p").strip ();
        if (time.label != t) {
            time.label = t;
            date.label = now.format ("%a %e %b").replace ("  ", " ");
            clock_tip = now.format ("%A, %e %B %Y").replace ("  ", " ");
            tip ();
        }
    }

    private void tip () { status.tooltip_text = status_tip == "" ? clock_tip : clock_tip + "\n\n" + status_tip; }

    public void refresh_status () {
        var kind = Session.Status.network_kind ();
        net_icon.icon_name = kind == "wifi" ? "network-wireless-symbolic" : kind == "wired" ? "network-wired-symbolic" : "network-offline-symbolic";
        bool charging;
        int battery = Session.Status.battery (out charging);
        battery_icon.visible = battery_text.visible = battery >= 0;
        if (battery >= 0) {
            battery_icon.icon_name = Session.Status.battery_icon (battery, charging);
            battery_text.label = "%d%%".printf (battery);
        }
        string[] parts = { kind == "offline" ? "Not connected" : kind == "wifi" ? "Wi-Fi" : "Wired" };
        if (battery >= 0) parts += "Battery: %d%%%s".printf (battery, charging ? " (charging)" : "");
        read_volume.begin ((o, r) => {
            int vol; bool muted;
            read_volume.end (r, out vol, out muted);
            volume_icon.visible = vol >= 0;
            if (vol >= 0) {
                volume_icon.icon_name = Session.Status.volume_icon (vol, muted);
                parts += muted ? "Volume: muted" : "Volume: %d%%".printf (vol);
            }
            status_tip = string.joinv ("\n", parts);
            tip ();
        });
    }

    private async void read_volume (out int volume, out bool muted) {
        volume = -1;
        muted = false;
        if (sample) { volume = 50; return; }
        try {
            string text;
            var p = new Subprocess.newv ({ "pactl", "get-sink-volume", "@DEFAULT_SINK@" }, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
            yield p.communicate_utf8_async (null, null, out text, null);
            volume = Session.Status.parse_volume (text ?? "");
            p = new Subprocess.newv ({ "pactl", "get-sink-mute", "@DEFAULT_SINK@" }, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
            yield p.communicate_utf8_async (null, null, out text, null);
            muted = Session.Status.parse_mute (text ?? "");
        } catch (Error e) { volume = -1; }
    }

    /// Where a panel goes (crimson-panels --at, --height): its right edge GAP in from the screen's right, and the
    /// height from the gap under the screen's top to the gap over the taskbar, in the compositor's (logical) units.
    public void panel_place (out int anchor, out int height) {
        anchor = 0;
        height = 0;
        var surface = get_surface ();
        var display = get_display ();
        Gdk.Monitor? m = surface != null ? display.get_monitor_at_surface (surface) : null;
        if (m == null) {
            var list = display.get_monitors ();
            if (list.get_n_items () > 0) m = (Gdk.Monitor) list.get_item (0);
        }
        if (m == null) return;
        var g = m.geometry;
        anchor = g.x + g.width - GAP;
        height = g.height - HEIGHT - 2 * GAP;
    }

    // ── CI's picture ──

    private void sample_windows () {
        desk.comp.handle ("window\t4294967297\t-\t100\torg.redstaros.Files\tDocuments — Files");
        desk.comp.handle ("window\t4294967298\t-\t101\torg.inkscape.Inkscape\tPoster.svg — Inkscape");
        desk.comp.handle ("window\t4294967299\t-\t102\torg.inkscape.Inkscape\tLeaflet.svg — Inkscape");
        desk.comp.handle ("active\t4294967298");
    }

    public void save_screenshot (string file) {
        Crimson.save_screenshot (this, file);
    }
}

}

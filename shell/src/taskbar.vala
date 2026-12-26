// SPDX-License-Identifier: GPL-3.0-or-later
// The taskbar: Start, the pinned and running programs (session/tasks.vala; the pins can be dragged into another
// order, taskrow.vala), and one button for the network, the volume, the battery and the clock that opens the sidebar
// (crimson-panels). redstar-comp gives it the "dock" role: along one edge of the screen (TaskbarPosition: the bottom,
// the top, the left or the right), keeping its depth free of windows. Down the side of the screen it is a column of the
// same buttons, Start at the top and the clock at the foot; Start, menus, previews and tooltips open away from the
// edge it is on. Each screen has its own (Desk.sync_taskbars): the first has the tray, and each shows the windows on
// its own screen (TaskbarAllScreens: every window).
namespace Shell {

public class Taskbar : Gtk.ApplicationWindow {
    /// How far Start's banner rises above a taskbar at the foot, over the windows' edge, as the mockup's does (the
    /// window is this much taller than the space redstar-comp keeps for it; its input region leaves the strip to them)
    public const int OVERHANG = 3;
    public const int HEIGHT = 48;            // the skeuomorphic mockup's taskbar (slimmer than the C# shell's 56); a column's width
    /// In tablet mode: room for a finger on every button.
    public const int TABLET_HEIGHT = 64;
    public const string TITLE = "Crimson Banner taskbar";
    private const string TOKEN = "crimson-taskbar";
    private const int GAP = 8;

    private unowned Desk desk;
    private bool sample;
    /// The screen it's on (a Gdk.Monitor's connector, redstar-comp's output name; "" for wherever it is).
    public string screen { get; private set; }
    /// The first screen's: it has the tray, and takes windows on screens without a taskbar.
    public bool first { get; construct; }
    private string token;
    private string bar_title;
    /// The screen's edge it runs along (applied by place_on_edge, from TaskbarPosition).
    private Session.TaskbarEdge edge = Session.TaskbarEdge.BOTTOM;
    /// How deep it is now: HEIGHT, or TABLET_HEIGHT.
    private int depth = HEIGHT;
    private Gtk.Box bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
    // the bar under a clear strip as tall as the banner's overhang (none on the other edges, or without redstar-comp)
    private Gtk.Box frame = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Box strip = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private int lift = 0;
    private Gtk.Box start_holder = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();
    private Gtk.Box status_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.Box clock = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private TaskRow tasks;               // the program buttons; the pinned ones can be dragged into another order
    /// Super held a moment: the first nine buttons show the number that opens them (Super+1…9), as in the C# shell
    private Gtk.Label[] badges = {};
    private bool numbers_on = false;
    private uint numbers_after = 0;
    private Gtk.MenuButton start_button = new Gtk.MenuButton ();
    private StartMenu start;
    private Banner banner;
    private Gtk.Popover start_popover = new Gtk.Popover ();
    private Gtk.Button status = new Gtk.Button ();
    private Gtk.Image net_icon = new Gtk.Image ();
    private Gtk.Image vpn_icon = new Gtk.Image.from_icon_name ("network-vpn-symbolic");
    private Gtk.Image volume_icon = new Gtk.Image ();
    private Gtk.Image battery_icon = new Gtk.Image ();
    private Gtk.Label battery_text = new Gtk.Label ("");
    private Gtk.Box bat = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 3);
    private Gtk.Label time = new Gtk.Label ("");
    private Gtk.Box unread_dot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.Label date = new Gtk.Label ("");
    private Session.TaskItem[] items = {};
    private TaskFace[] faces = {};
    private Gtk.Label? preview_words = null;
    private Gtk.Button view_button = new Gtk.Button ();
    private Gtk.Button voice_button = new Gtk.Button ();
    /// Tablet mode's: the on-screen keyboard, shown or hidden.
    private Gtk.Button keyboard_button = new Gtk.Button ();
    private Gtk.Popover? voice_popup;
    private VoicePanel? voice_panel;
    private uint peek_later = 0;
    // taskbar previews (the C# shell's TaskPreview): the popover, the button it's for, its timers
    private Gtk.Popover? preview = null;
    private Gtk.Widget? preview_for = null;
    private string preview_key = "";
    private uint preview_show = 0;
    private uint preview_hide = 0;
    private string status_tip = "";
    private string clock_tip = "";
    private TrayIcons? tray;
    private uint64 was_active = 0;
    private int64 active_changed = 0;
    private uint rebuild_later = 0;

    private static string token_for (string screen, bool first) { return first ? TOKEN : TOKEN + "-" + screen; }

    public Taskbar (Desk desk, bool sample, string screen = "", bool first = true) {
        Object (application: desk, title: sample ? TITLE : Session.Comp.TOKEN_MARK + token_for (screen, first),
                decorated: false, first: first);
        this.desk = desk;
        this.sample = sample;
        this.screen = screen;
        token = token_for (screen, first);
        bar_title = first ? TITLE : TITLE + " (" + screen + ")";
        add_css_class ("crimson-taskbar");

        bar.add_css_class ("taskbar");

        // Start: the banner
        start_button.add_css_class ("start");
        banner = new Banner (desk.settings);
        start_button.child = banner;
        start_button.valign = Gtk.Align.FILL;
        var hover = new Gtk.EventControllerMotion ();
        hover.enter.connect (() => banner.hovered = true);
        hover.leave.connect (() => banner.hovered = false);
        start_button.add_controller (hover);
        start_button.update_property (Gtk.AccessibleProperty.LABEL, "Start", -1);
        set_tip (start_button, "Start");
        start = new StartMenu (desk, () => start_popover.popdown ());
        // Start sits at the far end of a holder from the edge it is resized by (its foot when its top is dragged);
        // the holder is stretched to its largest while that edge is dragged, so the popup surface keeps still under
        // the pointer and only the panel drawn in it changes (place_on_edge aligns it)
        start.add_css_class ("start-panel");
        start_holder.append (start);
        start_popover.child = start_holder;
        start_popover.has_arrow = false;
        start_popover.add_css_class ("start-menu");
        start_popover.add_css_class ("own-glass");
        start_popover.show.connect (() => { fit_start (); start.opened (); banner.open = true; });
        start_popover.closed.connect (() => banner.open = false);
        start_button.popover = start_popover;
        if (!sample) {
            // the right button on Start, or a finger held on it: its menu, as Super+X
            var other = new Gtk.GestureClick ();
            other.button = Gdk.BUTTON_SECONDARY;
            other.propagation_phase = Gtk.PropagationPhase.CAPTURE;
            other.pressed.connect ((n, x, y) => { other.set_state (Gtk.EventSequenceState.CLAIMED); quick_menu (); });
            start_button.add_controller (other);
            on_hold (start_button, (x, y) => quick_menu ());
        }
        bar.append (start_button);

        // Task View: the open windows and the virtual desktops (Super+Tab); a 40 px square
        // beside Start with the glyph at 20 px in its middle
        var view = view_button;
        view.visible = desk.settings.get_bool ("TaskViewButton", true);
        style_tool (view, "Task View", "Task View (Super+Tab)", "task-view");
        view.clicked.connect (() => desk.toggle_task_view ());
        bar.append (view);

        style_tool (voice_button, "Voice Assistant", "Voice Assistant · Click to start listening", "microphone");
        show_wake ();
        voice_button.clicked.connect (() => open_voice ());
        var voice_keys = new Gtk.EventControllerKey ();
        voice_keys.key_pressed.connect ((key, code, mods) => {
            if (menu_up != null || !StartMenu.menu_key (key, mods)) return false;
            bar_menu (voice_button, voice_button.get_width () / 2, voice_button.get_height () / 2);
            return true;
        });
        voice_button.add_controller (voice_keys);
        bar.append (voice_button);
        unmap.connect (close_voice);

        tasks = new TaskRow (desk.settings);
        // a pin dropped in another place: saved, and every taskbar shows the new order
        tasks.moved.connect ((from, to) => { if (from < items.length) desk.move_taskbar_pin (items[from].key, to); });
        tasks.released.connect (() => {
            if (rebuild_waiting && menu_up == null) { rebuild_waiting = false; rebuild_soon (); }
        });
        scroll.child = tasks;
        bar.append (scroll);

        // other programs' icons (Discord, Steam…), left of the status
        if (!sample && first) { tray = new TrayIcons (); bar.append (tray); }

        style_tool (keyboard_button, "On-screen keyboard", "On-screen keyboard (Super+Ctrl+O)", "keyboard");
        keyboard_button.clicked.connect (() => { if (desk.background != null) desk.background.toggle_keyboard.begin (); });
        bar.append (keyboard_button);

        // the network, volume and battery and the clock: one button, opening the sidebar
        // the gaps are each widget's start margin, not the box's spacing: an empty battery box (no battery) kept a
        // gap of its own
        // across: the icons, then the clock; in a column the network and volume side by side, the battery under
        // them and the clock at the foot (the spacing is place_on_edge's)
        var row = status_row;
        var glyphs = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        glyphs.halign = Gtk.Align.CENTER;
        glyphs.append (net_icon);
        vpn_icon.visible = false;
        glyphs.append (vpn_icon);
        glyphs.append (volume_icon);
        row.append (glyphs);
        bat.visible = false;
        bat.halign = Gtk.Align.CENTER;
        bat.append (battery_icon);
        bat.append (battery_text);
        battery_text.add_css_class ("small");
        row.append (bat);
        clock.valign = Gtk.Align.CENTER;
        time.add_css_class ("time");
        date.add_css_class ("date");
        clock.append (time);
        clock.append (date);
        row.append (clock);
        // the unread dot: notifications came since the sidebar was last opened (7 px, the accent, by the clock's
        // top right); the clock doesn't move when it comes
        unread_dot.add_css_class ("unread-dot");
        unread_dot.halign = Gtk.Align.END;
        unread_dot.valign = Gtk.Align.START;
        unread_dot.margin_top = 7;
        unread_dot.margin_end = 3;
        unread_dot.opacity = 0;
        unread_dot.can_target = false;
        var holder = new Gtk.Overlay ();
        holder.child = row;
        holder.add_overlay (unread_dot);
        status.update_property (Gtk.AccessibleProperty.LABEL, "Quick Settings and notifications", -1);
        status.child = holder;
        // not "status": that's crimson-gtk's status well, whose bold, spaced capitals the clock would inherit
        status.add_css_class ("status-area");
        status.valign = Gtk.Align.CENTER;
        status.clicked.connect (() => desk.panel ("sidebar", this));
        var scrollwheel = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.VERTICAL);
        scrollwheel.scroll.connect ((dx, dy) => { if (dy != 0) desk.step_volume (dy < 0 ? 5 : -5); return true; });
        status.add_controller (scrollwheel);
        bar.append (status);

        // Show desktop: a sliver at the right end
        var show = new Gtk.Button ();
        show.add_css_class ("show-desktop");
        show.update_property (Gtk.AccessibleProperty.LABEL, "Show desktop", -1);
        set_tip (show, "Show desktop");
        show.clicked.connect (() => { stop_peek (); desk.show_desktop_toggle (); });
        // resting on it for half a second: every window nearly see-through, to peek at the desktop (PeekDesktop)
        var resting = new Gtk.EventControllerMotion ();
        resting.enter.connect (() => {
            stop_peek ();
            if (!desk.settings.get_bool ("PeekDesktop", true) || !desk.comp.connected) return;
            peek_later = Timeout.add (500, () => { peek_later = 0; desk.comp.peek (true); peeking = true; return Source.REMOVE; });
        });
        resting.leave.connect (() => stop_peek ());
        show.add_controller (resting);
        bar.append (show);
        var navigation = new Gtk.EventControllerKey ();
        navigation.key_pressed.connect ((key, code, mods) => {
            if (key == Gdk.Key.Escape && tasks.cancel ()) return true;      // a pin being dragged goes back
            if (start_popover.visible || menu_up != null) return false;
            if (key == Gdk.Key.Escape && was_active != 0) {
                desk.comp.activate (was_active);
                return true;
            }
            return false;
        });
        bar.add_controller (navigation);

        // the right button on the taskbar itself (not on a button that has a menu of its own): the taskbar's menu
        if (!sample) {
            var right = new Gtk.GestureClick ();
            right.button = Gdk.BUTTON_SECONDARY;
            right.pressed.connect ((n, x, y) => { right.set_state (Gtk.EventSequenceState.CLAIMED); bar_menu (bar, x, y); });
            bar.add_controller (right);
            on_hold (bar, (x, y) => bar_menu (bar, x, y));
        }

        if (sample) {
            // CI's picture: a screen's worth, with Start open above the bar
            set_default_size (1280, 720);
            place_on_edge ();
            var stage = new Gtk.Overlay ();
            var backdrop = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            backdrop.add_css_class ("crimson-desktop");
            backdrop.add_css_class ("plain");
            backdrop.vexpand = backdrop.hexpand = true;
            // the bar on its edge of the screen, Start open beside it
            bool v = edge.vertical ();
            var screen_box = new Gtk.Box (v ? Gtk.Orientation.HORIZONTAL : Gtk.Orientation.VERTICAL, 0);
            bool bar_first = edge == Session.TaskbarEdge.TOP || edge == Session.TaskbarEdge.LEFT;
            if (bar_first) screen_box.append (bar);
            screen_box.append (backdrop);
            if (!bar_first) screen_box.append (bar);
            stage.child = screen_box;
            var inline_start = new StartMenu (desk, () => {});
            inline_start.add_css_class ("start-menu-inline");
            inline_start.halign = edge == Session.TaskbarEdge.RIGHT ? Gtk.Align.END : Gtk.Align.START;
            inline_start.valign = edge == Session.TaskbarEdge.BOTTOM ? Gtk.Align.END : Gtk.Align.START;
            inline_start.margin_start = GAP + (edge == Session.TaskbarEdge.LEFT ? depth : 0);
            inline_start.margin_end = GAP + (edge == Session.TaskbarEdge.RIGHT ? depth : 0);
            inline_start.margin_top = GAP + (edge == Session.TaskbarEdge.TOP ? depth : 0);
            inline_start.margin_bottom = GAP + (edge == Session.TaskbarEdge.BOTTOM ? depth + banner.lift : 0);
            inline_start.fit (1280 - 2 * GAP - (v ? depth : 0), 600);
            inline_start.opened ();
            banner.open = true;
            stage.add_overlay (inline_start);
            child = stage;
            sample_windows ();
        } else {
            frame.append (strip);
            frame.append (bar);
            place_on_edge ();
            child = frame;
        }

        desk.comp.windows.changed.connect (() => {
            var a = desk.comp.windows.active;
            // The popup itself can take GTK focus. Only another client taking
            // the compositor's focus should interrupt a turn.
            if (a != 0) close_voice ();
            if (a != was_active) {
                // a click on the taskbar takes the keyboard (the active window becomes none): remember which it was
                if (a == 0) active_changed = get_monotonic_time ();
                was_active = a == 0 ? was_active : a;
                if (a != 0) active_changed = 0;
            }
            rebuild_soon ();
        });
        desk.comp.desktops.changed.connect (rebuild_soon);
        // a click on the taskbar declines Snap Assist, as one on a window does
        var decline = new Gtk.GestureClick ();
        decline.button = 0;
        decline.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        decline.pressed.connect (() => desk.decline_snap ());
        ((Gtk.Widget) this).add_controller (decline);
        var finger = new Gtk.EventControllerLegacy ();
        finger.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        finger.event.connect ((e) => {
            var kind = e.get_event_type ();
            if (kind == Gdk.EventType.TOUCH_BEGIN) touched = true;
            else if (kind == Gdk.EventType.TOUCH_END || kind == Gdk.EventType.TOUCH_CANCEL) {
                touched = false;
                if (rebuild_waiting && menu_up == null) { rebuild_waiting = false; rebuild_soon (); }
            }
            return false;
        });
        ((Gtk.Widget) this).add_controller (finger);
        desk.apps.changed.connect (rebuild_soon);
        desk.comp.token.connect ((name, id) => { if (name == token) title = bar_title; });

        Timeout.add_seconds (1, () => { tick (); return Source.CONTINUE; });
        Timeout.add_seconds (8, () => { refresh_status (); return Source.CONTINUE; });
    }

    private void style_tool (Gtk.Button view, string name, string tip, string picture) {
        view.add_css_class ("task-view");
        set_tip (view, tip);
        view.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        view.valign = Gtk.Align.CENTER;
        view.halign = Gtk.Align.CENTER;
        var glyph = new Gtk.DrawingArea ();
        glyph.halign = Gtk.Align.CENTER;
        glyph.valign = Gtk.Align.CENTER;
        glyph.set_draw_func ((a, cr, w, h) => {
            var fg = a.get_color ();
            cr.scale (w / 24.0, h / 24.0);
            cr.set_source_rgba (fg.red, fg.green, fg.blue, fg.alpha);
            cr.set_line_width (1.8);
            cr.set_line_join (Cairo.LineJoin.ROUND);
            cr.set_line_cap (Cairo.LineCap.ROUND);
            if (picture == "keyboard") {
                // three rows of keys in a frame, the last one the space bar
                Icons.rounded (cr, 2, 5, 20, 14, 2.5);
                cr.stroke ();
                for (int row = 0; row < 2; row++)
                    for (int k = 0; k < 4; k++) {
                        cr.move_to (6 + k * 4, 9 + row * 3);
                        cr.rel_line_to (0.01, 0);
                    }
                cr.move_to (8.5, 15.5);
                cr.line_to (15.5, 15.5);
                cr.stroke ();
                return;
            }
            if (picture == "microphone") {
                Icons.rounded (cr, 8, 2, 8, 13, 4);
                cr.stroke ();
                cr.move_to (5, 10);
                cr.arc_negative (12, 11, 7, Math.PI, 0);
                cr.line_to (19, 10);
                cr.move_to (12, 18); cr.line_to (12, 22);
                cr.move_to (8, 22); cr.line_to (16, 22);
                cr.stroke ();
                return;
            }
            // two windows, one behind the other (the C# shell's "task-view" line icon, drawn on 24 and scaled)
            Icons.rounded (cr, 3, 8, 14, 13, 2);
            cr.stroke ();
            cr.move_to (7.5, 4);
            cr.line_to (19, 4);
            cr.arc (19, 6, 2, -Math.PI / 2, 0);
            cr.line_to (21, 16.5);
            cr.stroke ();
        });
        // on a plate as big as the apps' 26 px icons beside it (look.vala, .tv-plate)
        var plate = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        plate.add_css_class ("tv-plate");
        plate.halign = plate.valign = Gtk.Align.CENTER;
        plate.append (glyph);
        view.child = plate;
        size_tool (view, false);
    }

    /// A tool's button as large as the programs' beside it, its glyph's plate as large as their icons.
    private void size_tool (Gtk.Button view, bool large) {
        view.set_size_request (large ? 54 : 40, large ? 54 : 40);
        var glyph = (Gtk.DrawingArea) view.child.get_first_child ();
        glyph.set_content_width (large ? 28 : 20);
        glyph.set_content_height (large ? 28 : 20);
    }

    public void close_voice () {
        if (voice_popup != null) voice_popup.popdown ();
    }

    /// The button is lit for as long as the microphone listens for the wake word, and then it can't be hidden.
    public void show_wake () {
        bool on = !sample && desk.wake.listening;
        voice_button.visible = on || desk.settings.get_bool ("VoiceAssistantButton", true);
        if (on) voice_button.add_css_class ("listening"); else voice_button.remove_css_class ("listening");
        set_tip (voice_button, on ? "Voice Assistant · Microphone on, listening for “%s”".printf (Models.Speech.wake_word ())
                                  : "Voice Assistant · Click to start listening");
    }

    /// The wake word was heard: the panel answers, in the pop-up already open or in a new one.
    public void answer_wake (Models.Speech session, string command) {
        if (voice_popup == null) open_voice (false);
        if (voice_panel != null && voice_popup.get_mapped ()) { voice_panel.hear.begin (session, command); return; }
        session.cancel ();
        desk.wake.in_turn (false);
    }

    private void open_voice (bool listen = true) {
        if (desk.screen_locked || sample) return;
        if (voice_popup != null) { close_voice (); return; }
        foreach (var taskbar in desk.taskbars ()) taskbar.close_voice ();
        var pop = popover_at (voice_button);
        voice_popup = pop;
        pop.remove_css_class ("menu");
        pop.add_css_class ("start-menu");
        pop.add_css_class ("own-glass");
        if (edge.vertical ()) pop.valign = Gtk.Align.START;
        else pop.halign = Gtk.Align.START;
        clear_of_bar (pop, voice_button);
        var panel = new VoicePanel ();
        voice_panel = panel;
        panel.in_turn.connect ((on) => desk.wake.in_turn (on));
        if (desk.settings.get_bool ("VoiceWakeWord", false) && WakeWord.can_listen ())
            panel.again = "Say “%s” or press Talk to ask another question.".printf (Models.Speech.wake_word ());
        pop.child = panel;
        panel.dismiss.connect (pop.popdown);
        pop.closed.connect (() => {
            panel.cancel ();
            voice_button.remove_css_class ("active");
            voice_popup = null;
            voice_panel = null;
        });
        voice_button.add_css_class ("active");
        pop.popup ();
        if (listen && pop.get_mapped ()) panel.listen ();
    }

    /// Placed by redstar-comp (the role), then shown. Its title names it to redstar-comp first (a token), so the
    /// desktop can give it the keyboard (Start from the Super key); the real title follows, which the role matches.
    public void show_taskbar () {
        if (desk.comp.connected) send_role ();
        else if (!sample) title = bar_title;
        rebuild ();
        tick ();
        refresh_status ();
        present ();
        // should the token not come back (an older redstar-comp), the real title anyway
        Timeout.add (2000, () => { if (title != bar_title) title = bar_title; return Source.REMOVE; });
    }

    /// The first taskbar's screen went: it moves to the one that's first now.
    public void move_to (string screen) {
        if (this.screen == screen) return;
        this.screen = screen;
        if (desk.comp.connected) send_role ();
        rebuild ();
    }

    // the strip above the bar where Start's banner hangs takes no clicks: they go to the windows under it
    public override void size_allocate (int width, int height, int baseline) {
        base.size_allocate (width, height, baseline);
        var surface = get_surface ();
        if (surface == null || sample) return;
        int top = lift > 0 && height > lift ? lift : 0;
        surface.set_input_region (new Cairo.Region.rectangle ({ 0, top, width, height - top }));
    }

        /// The dock role: the room it keeps on its edge of its screen (redstar-comp puts it there).
    private void send_role () {
        int l, r, t, b;
        edge.struts (depth, out l, out r, out t, out b);
        desk.comp.role ("dock", bar_title, l, r, t, b, screen, lift);
    }

    // ── which edge of the screen ──

    /// Where its popups open: away from the screen's edge, into the screen.
    private Gtk.PositionType away () {
        switch (edge) {
            case Session.TaskbarEdge.TOP: return Gtk.PositionType.BOTTOM;
            case Session.TaskbarEdge.LEFT: return Gtk.PositionType.RIGHT;
            case Session.TaskbarEdge.RIGHT: return Gtk.PositionType.LEFT;
            default: return Gtk.PositionType.TOP;
        }
    }

    /// Lays the bar out for its edge (TaskbarPosition): a row along the top or bottom, a column down a side. Called
    /// when it's made and when the setting changes; redstar-comp is then told the room it keeps.
    private bool place_on_edge () {
        var now = desk.settings.taskbar_edge;
        bool changed = now != edge || depth != desk.bar_depth || bar.get_first_child () == null || !bar.has_css_class ("edge-" + now.to_name ());
        edge = now;
        depth = desk.bar_depth;
        bool large = depth == TABLET_HEIGHT;
        if (large) bar.add_css_class ("tablet"); else bar.remove_css_class ("tablet");
        banner.depth = depth;
        keyboard_button.visible = large;
        foreach (var tool in new Gtk.Button[] { view_button, voice_button, keyboard_button }) size_tool (tool, large);
        bool v = edge.vertical ();
        foreach (var name in Session.TASKBAR_EDGES) bar.remove_css_class ("edge-" + name);
        bar.add_css_class ("edge-" + edge.to_name ());
        if (v) bar.add_css_class ("vertical"); else bar.remove_css_class ("vertical");
        bar.orientation = v ? Gtk.Orientation.VERTICAL : Gtk.Orientation.HORIZONTAL;
        bar.width_request = v ? depth : -1;
        bar.height_request = v ? -1 : depth;
        // Start's banner hangs above a taskbar at the foot; the window reaches that far up only under redstar-comp,
        // which keeps the strip out of the space it reserves (the CI picture draws it over its own desktop)
        bool hangs = edge == Session.TaskbarEdge.BOTTOM;
        banner.lift = hangs ? OVERHANG : 0;
        lift = hangs && !sample && desk.comp.connected ? OVERHANG : 0;
        strip.height_request = lift;
        strip.visible = lift > 0;
        // only before it's shown: GTK 4 resizes a shown window to its default size whenever that is set, which left
        // the bar 1280 px wide on a wider screen after any settings change; once shown, redstar-comp sizes it (without
        // it, the window is resized when the edge changes)
        if (!sample && (!get_mapped () || (changed && !desk.comp.connected))) set_default_size (v ? depth : 1280, v ? 720 : depth + lift);

        // Start: opens away from the edge, GAP clear of the taskbar, lined up with the bar's start
        switch (edge) {
            case Session.TaskbarEdge.TOP: start_button.direction = Gtk.ArrowType.DOWN; start_popover.set_offset (0, GAP); break;
            case Session.TaskbarEdge.LEFT: start_button.direction = Gtk.ArrowType.RIGHT; start_popover.set_offset (GAP, GAP); break;
            case Session.TaskbarEdge.RIGHT: start_button.direction = Gtk.ArrowType.LEFT; start_popover.set_offset (-GAP, GAP); break;
            default: start_button.direction = Gtk.ArrowType.UP; start_popover.set_offset (0, -GAP - banner.lift); break;
        }
        start_popover.halign = Gtk.Align.START;
        start_popover.valign = Gtk.Align.START;
        start.edge = edge;
        start.valign = edge.start_grows_up () ? Gtk.Align.END : Gtk.Align.START;
        start.vexpand = edge.start_grows_up ();
        start.halign = edge.start_grows_left () ? Gtk.Align.END : Gtk.Align.START;
        start.hexpand = edge.start_grows_left ();

        scroll.hscrollbar_policy = v ? Gtk.PolicyType.NEVER : Gtk.PolicyType.EXTERNAL;
        scroll.vscrollbar_policy = v ? Gtk.PolicyType.EXTERNAL : Gtk.PolicyType.NEVER;
        scroll.hexpand = !v;
        scroll.vexpand = v;
        tasks.vertical = v;
        tasks.valign = v ? Gtk.Align.START : Gtk.Align.CENTER;
        tasks.halign = v ? Gtk.Align.FILL : Gtk.Align.START;
        tasks.margin_start = v ? 0 : 6;
        tasks.margin_top = v ? 6 : 0;
        if (tray != null) {
            tray.orientation = v ? Gtk.Orientation.VERTICAL : Gtk.Orientation.HORIZONTAL;
            tray.valign = v ? Gtk.Align.END : Gtk.Align.CENTER;
            tray.halign = Gtk.Align.CENTER;
            tray.menu_side = away ();
        }

        // the status button: a row of icons and the clock, or in a column a short stack of them
        status_row.orientation = v ? Gtk.Orientation.VERTICAL : Gtk.Orientation.HORIZONTAL;
        status_row.spacing = v ? 4 : 0;
        // the button's padding is the row's margins (12 each side across, so the icons and the clock sit evenly in
        // its highlight): the unread dot is laid over the end one, where it takes no room from the clock
        status_row.margin_start = status_row.margin_end = v ? 4 : 12;
        status_row.margin_top = status_row.margin_bottom = v ? 8 : 0;
        volume_icon.margin_start = v ? 8 : 10;
        bat.margin_start = v ? 0 : 10;
        battery_text.visible = !v;                 // the tooltip still has the percentage
        clock.margin_start = v ? 0 : 10;
        clock.margin_top = v ? 2 : 0;
        time.xalign = date.xalign = v ? 0.5f : 1;
        status.valign = v ? Gtk.Align.END : Gtk.Align.CENTER;
        if (changed) { last_time = ""; tick (); }
        return changed;
    }

    // ── Start ──

    private bool peeking = false;

    private void stop_peek () {
        if (peek_later != 0) { Source.remove (peek_later); peek_later = 0; }
        if (peeking) { desk.comp.peek (false); peeking = false; }
    }

    /// Settings changed: the pins, and the banner or the badge.
    public void settings_changed () {
        // moved to another edge: laid out again, and redstar-comp moves it there and fits the windows around it
        if (place_on_edge ()) {
            if (start_popover.visible) start_popover.popdown ();
            if (menu_up != null) menu_up.popdown ();
            close_preview ();
            tip_hide ();
            if (desk.comp.connected) send_role ();
        }
        view_button.visible = desk.settings.get_bool ("TaskViewButton", true);
        show_wake ();
        if (!voice_button.visible) close_voice ();
        rebuild ();
        set_tip (start_button, "Start");
        banner.queue_draw ();
    }

    /// Start at most 750 × 600, smaller on a small screen (the gaps and the taskbar left clear).
    private void fit_start () {
        int anchor, height;
        panel_place (out anchor, out height);
        var surface = get_surface ();
        var display = get_display ();
        Gdk.Monitor? m = surface != null ? display.get_monitor_at_surface (surface) : null;
        int width = m != null ? m.geometry.width - 2 * GAP - (edge.vertical () ? depth : 0) : 750;
        start.fit (width, height > 0 ? height : 600);
    }

    public void focus_bar (bool system_tray = false) {
        if (start_popover.visible) start_popover.popdown ();
        if (menu_up != null) menu_up.popdown ();
        var id = desk.comp.id_of_token (token);
        if (id != 0) desk.comp.activate (id);
        set_focus_visible (true);
        if (system_tray) {
            if (tray == null || !tray.child_focus (Gtk.DirectionType.TAB_FORWARD)) status.grab_focus ();
        } else start_button.grab_focus ();
    }

    public void close_start () { if (start_popover.visible) start_popover.popdown (); }

    public void toggle_start () {
        if (start_popover.visible) { start_popover.popdown (); return; }
        // one of the taskbar's menus is up: once it has gone, or Start would go with it
        if (menu_up != null) {
            menu_up.popdown ();
            Idle.add (() => { if (!start_popover.visible) toggle_start (); return Source.REMOVE; });
            return;
        }
        // the keyboard to the taskbar, so Start's search takes the typing
        var id = desk.comp.id_of_token (token);
        if (id != 0) desk.comp.activate (id);
        start_button.popup ();
    }

    /// Super+X: Start's menu, or closed when it's up.
    public void toggle_quick_menu () {
        if (quick_up) { menu_up.popdown (); return; }
        close_start ();
        if (menu_up != null) {
            menu_up.popdown ();
            Idle.add (() => { if (menu_up == null) toggle_quick_menu (); return Source.REMOVE; });
            return;
        }
        // the keyboard to the taskbar, so the arrows go through the menu
        var id = desk.comp.id_of_token (token);
        if (id != 0) desk.comp.activate (id);
        set_focus_visible (true);
        quick_menu ();
    }

    /// Start's menu, as Windows' Quick Link menu: the system's own tools, and the ways to stop.
    private bool quick_up = false;
    private void quick_menu () {
        close_start ();
        var pop = popover_at (start_button);
        quick_up = true;
        pop.closed.connect (() => { quick_up = false; });
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        var top = menu_item (box, pop, "System Settings", "emblem-system-symbolic", () => desk.open_app ("settings"));
        menu_item (box, pop, "Task Manager", null, () => desk.open_app ("taskmgr"), task_manager_icon ());
        menu_item (box, pop, "Disks", "drive-harddisk-symbolic", () => desk.open_app ("disks"));
        menu_item (box, pop, "Terminal", "utilities-terminal-symbolic", () => desk.open_app ("terminal"));
        rule (box);
        var acts = desk.power_acts ();
        for (int i = 0; i < acts.length; i += 2) {
            var what = acts[i + 1];
            menu_item (box, pop, acts[i], null, () => desk.power_act (what));
        }
        // Up and Down go through the menu and round it, not on to the taskbar's buttons
        var arrows = new Gtk.EventControllerKey ();
        arrows.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        arrows.key_pressed.connect ((key, code, mods) => {
            bool down = key == Gdk.Key.Down || key == Gdk.Key.KP_Down;
            if (!down && key != Gdk.Key.Up && key != Gdk.Key.KP_Up) return false;
            var next = box.get_focus_child ();
            do {
                if (next != null) next = down ? next.get_next_sibling () : next.get_prev_sibling ();
                if (next == null) next = down ? box.get_first_child () : box.get_last_child ();
            } while (!(next is Gtk.Button));
            set_focus_visible (true);
            next.grab_focus ();
            return true;
        });
        box.add_controller (arrows);
        pop.child = box;
        pop.popup ();
        top.grab_focus ();
    }

    private static GLib.Icon task_manager_icon () {
        return new ThemedIcon.from_names ({ "utilities-system-monitor-symbolic", "org.gnome.SystemMonitor-symbolic",
                                            "system-run-symbolic", "computer-symbolic" });
    }

    // ── the buttons ──

    private void rebuild_soon () {
        if (rebuild_later != 0) return;
        rebuild_later = Idle.add (() => { rebuild_later = 0; rebuild (); return Source.REMOVE; });
    }

    public void rebuild () {
        if (menu_up != null || tasks.busy || touched) { rebuild_waiting = true; return; }
        var windows = sample ? desk.comp.windows.all ()
            : Session.Tasks.on_screen (desk.comp.windows.all (), screen, first, desk.taskbar_screens (), desk.settings.taskbar_all_screens);
        // the desktop in use's windows (Settings → Taskbar can list every desktop's)
        var desktops = desk.settings.get_bool ("TaskbarAllDesktops", false) ? null : desk.comp.desktops;
        items = Session.Tasks.build (desk.settings.pinned_apps, windows, desk.apps, desktops);
        // a preview up stays up, on the new button for the same program
        var showing = preview != null && preview.visible ? preview_key : "";
        close_preview ();
        var focused = tasks.get_focus_child ();
        string? keep = focused != null ? focused.get_data<string> ("task-key") : null;
        tasks.clear ();
        badges = {};
        faces = {};
        int pins = 0;
        foreach (var t in items) {
            if (t.pinned) pins++;
            var b = button_for (t);
            tasks.append (b);
            b.set_data<string> ("task-key", t.key);
            if (keep != null && keep == t.key) b.grab_focus ();
            if (showing != "" && t.key == showing && t.running) Idle.add (() => { open_preview (t, b); return Source.REMOVE; });
        }
        tasks.pinned = pins;
        show_work ();
    }

    /// Programs' long work, on their buttons: how far it has got, and in words.
    public void show_work () {
        // a failure is seen once the person looks at the program
        foreach (var f in faces)
            foreach (var w in f.item.windows) if (f.item.app != null && w.id == desk.comp.windows.active) desk.work.looked_at (f.item.app.file_id);
        foreach (var f in faces) {
            var work = f.item.app != null ? desk.work.of (f.item.app.file_id, get_monotonic_time ()) : null;
            f.light.show_work (work);
            f.sign.show_work (work);
            var words = work != null ? work.words : "";
            if (work != null && work.state != Session.WorkState.UNKNOWN) f.button.add_css_class ("working"); else f.button.remove_css_class ("working");
            if (f.item.running && previews_on ()) f.button.update_property (Gtk.AccessibleProperty.DESCRIPTION, words, -1);
            else {
                var tip = f.tip;
                if (words != "") tip += "\n" + words;
                set_tip (f.button, tip);
            }
            if (preview != null && preview_key == f.item.key && preview_words != null) {
                preview_words.label = words;
                preview_words.visible = words != "";
            }
        }
    }

    /// A pin moved from its menu: it slides to its new place, as a dragged one settles there.
    private void move_pin (string key, int to) {
        tasks.remember (key);
        desk.move_taskbar_pin (key, to);
    }

    // ── previews: rest the pointer on a running program's button and its windows appear above it ──

    private bool previews_on () { return desk.settings.get_bool ("TaskbarPreviews", true) && !sample; }

    private void attach_preview (Session.TaskItem t, Gtk.Widget b) {
        var motion = new Gtk.EventControllerMotion ();
        motion.enter.connect (() => {
            cancel_preview_hide ();
            if (!previews_on () || !t.running) return;
            if (preview != null && preview.visible) { if (preview_for != b) open_preview (t, b); return; }   // move at once
            if (preview_show != 0) Source.remove (preview_show);
            preview_show = Timeout.add (450, () => { preview_show = 0; open_preview (t, b); return Source.REMOVE; });
        });
        motion.leave.connect (() => {
            if (preview_show != 0) { Source.remove (preview_show); preview_show = 0; }
            if (preview != null && preview.visible) hide_preview_soon ();
        });
        b.add_controller (motion);
        var press = new Gtk.GestureClick ();
        press.button = 0;
        press.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        press.pressed.connect (() => {
            if (preview_show != 0) { Source.remove (preview_show); preview_show = 0; }
            close_preview ();
        });
        b.add_controller (press);
    }

    private void cancel_preview_hide () {
        if (preview_hide != 0) { Source.remove (preview_hide); preview_hide = 0; }
    }

    private void hide_preview_soon () {
        cancel_preview_hide ();
        preview_hide = Timeout.add (280, () => { preview_hide = 0; close_preview (); return Source.REMOVE; });
    }

    private void close_preview () {
        cancel_preview_hide ();
        if (preview != null) {
            preview.popdown ();
            preview.unparent ();
            preview = null;
        }
        preview_for = null;
        preview_key = "";
        preview_words = null;
    }

    private void open_preview (Session.TaskItem t, Gtk.Widget b) {
        if (menu_up != null || tasks.busy) return;   // not over a menu, nor while a pin is dragged
        close_preview ();
        if (!b.get_mapped () || t.windows.length == 0) return;
        tip_hide ();
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        foreach (var w in t.windows) row.append (preview_card (t, w));
        var pop = new Gtk.Popover ();
        pop.has_arrow = false;
        pop.autohide = false;
        pop.can_focus = false;
        pop.add_css_class ("task-preview");
        pop.add_css_class ("own-glass");
        pop.position = away ();
        var words = new Gtk.Label ("");
        words.add_css_class ("preview-work");
        words.visible = false;
        words.wrap = true;
        words.max_width_chars = 30;
        var body = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        body.append (row);
        body.append (words);
        pop.child = body;
        preview_words = words;
        var keep = new Gtk.EventControllerMotion ();
        keep.enter.connect (() => cancel_preview_hide ());
        keep.leave.connect (() => hide_preview_soon ());
        body.add_controller (keep);
        pop.set_parent (b);
        clear_of_bar (pop, b);
        preview = pop;
        preview_for = b;
        preview_key = t.key;
        show_work ();
        pop.popup ();
    }

    /// One window: its icon, title and a close button above a picture of it (WindowPicture: its program's icon until
    /// redstar-comp's picture comes). The close button lies over the card, beside it rather than inside it, as
    /// WindowCard's does: a GTK button takes presses in the capture phase, so a button within it never had the click.
    private Gtk.Widget preview_card (Session.TaskItem t, Session.Win w) {
        var id = w.id;
        var name = w.title != "" ? w.title : t.name;
        var card = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        head.append (Icons.app (t.app, 16, w.app_id, t.name));
        var title = new Gtk.Label (name);
        title.xalign = 0;
        title.hexpand = true;
        title.ellipsize = Pango.EllipsizeMode.END;
        title.max_width_chars = 22;
        title.width_chars = 22;
        title.add_css_class ("preview-title");
        head.append (title);
        var room = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);   // where the close button stands
        room.set_size_request (28, 28);
        head.append (room);
        card.append (head);
        card.append (new WindowPicture (desk, w, 220, 132, Icons.app (t.app, 56, w.app_id, t.name), 500));
        var body = new Gtk.Button ();
        body.add_css_class ("preview-card");
        if (w.id == desk.comp.windows.active) body.add_css_class ("active");
        body.child = card;
        body.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        body.clicked.connect (() => { close_preview (); desk.comp.activate (id); });
        var close = new Gtk.Button.from_icon_name ("window-close-symbolic");
        close.add_css_class ("cardclose");
        close.tooltip_text = "Close window";
        close.update_property (Gtk.AccessibleProperty.LABEL, "Close " + name, -1);
        close.clicked.connect (() => { close_preview (); desk.comp.close_window (id); });
        close.halign = Gtk.Align.END;
        close.valign = Gtk.Align.START;
        close.margin_top = 8;     // over the room: .preview-card's padding (look.vala)
        close.margin_end = 10;
        var over = new Gtk.Overlay ();
        over.child = body;
        over.add_overlay (close);
        return over;
    }

    private Gtk.Widget button_for (Session.TaskItem t) {
        // 40 px high, the 26 px icon in its middle (54 and 34 in tablet mode)
        var b = new Gtk.Button ();
        b.add_css_class ("task");
        b.valign = b.halign = Gtk.Align.CENTER;
        var stack = new Gtk.Overlay ();
        var icon = Icons.app (t.app, depth == TABLET_HEIGHT ? 34 : 26, t.windows.length > 0 ? t.windows[0].app_id : null, t.name);
        // behind it the light under the pointer and how far the program's work has got; on its corner the sign of work that stopped
        var face = new TaskFace ();
        face.item = t;
        face.button = b;
        face.light = new TaskLight (b, icon, "%s %s %s".printf (t.key, t.app != null ? t.app.icon ?? "" : "", Crimson.Theme.accent));
        face.sign = new TaskSign ();
        var signed = new Gtk.Overlay ();
        signed.child = icon;
        signed.add_overlay (face.sign);
        signed.halign = signed.valign = Gtk.Align.CENTER;
        stack.child = face.light;
        stack.add_overlay (signed);
        stack.set_measure_overlay (signed, true);
        if (badges.length < 9) {
            var badge = new Gtk.Label ((badges.length + 1).to_string ());
            badge.add_css_class ("task-number");
            badge.halign = Gtk.Align.CENTER;
            badge.valign = Gtk.Align.END;
            badge.can_target = false;
            badge.visible = numbers_on;
            stack.add_overlay (badge);
            var all = badges;
            all += badge;
            badges = all;
        }
        b.child = stack;
        bool active = false;
        foreach (var w in t.windows) if (w.id == desk.comp.windows.active) active = true;
        if (t.running) b.add_css_class ("running");
        if (active) b.add_css_class ("active");
        if (t.windows.length > 1) b.add_css_class ("many");
        // a running program's button shows its preview instead of a tooltip
        // (if and else, not nested ?: — Vala can free the printf's string before set_tip copies it)
        string tip_text = t.name;
        if (t.running && previews_on ()) tip_text = "";
        else if (t.windows.length == 1 && t.windows[0].title != "" && t.app != null)
            tip_text = "%s\n%s".printf (t.app.name, t.windows[0].title);
        set_tip (b, tip_text);
        face.tip = tip_text;
        var known = faces;
        known += face;
        faces = known;
        attach_preview (t, b);
        string spoken = t.name;
        if (t.running && t.windows.length > 1) spoken += ", %d windows".printf (t.windows.length);
        else if (t.running) spoken += ", open";
        b.update_property (Gtk.AccessibleProperty.LABEL, spoken, -1);
        b.clicked.connect (() => press (t, b));
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((key, code, mods) => {
            if (menu_up != null || !StartMenu.menu_key (key, mods)) return false;
            task_menu (t, b);
            return true;
        });
        b.add_controller (keys);

        var other = new Gtk.GestureClick ();
        other.button = 0;
        other.pressed.connect ((n, x, y) => {
            var btn = other.get_current_button ();
            if (btn == Gdk.BUTTON_SECONDARY) { other.set_state (Gtk.EventSequenceState.CLAIMED); task_menu (t, b); }
            else if (btn == Gdk.BUTTON_MIDDLE) { other.set_state (Gtk.EventSequenceState.CLAIMED); launch (t); }
        });
        b.add_controller (other);
        on_hold (b, () => task_menu (t, b));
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
    /// Super went down (the numbers after 600 ms) or up (they go).
    public void super_held (bool down) {
        if (numbers_after != 0) { Source.remove (numbers_after); numbers_after = 0; }
        if (down) {
            numbers_after = Timeout.add (600, () => { numbers_after = 0; show_numbers (true); return Source.REMOVE; });
            return;
        }
        show_numbers (false);
    }

    private void show_numbers (bool on) {
        numbers_on = on;
        foreach (var l in badges) l.visible = on;
    }

    public void press_number (int n) {
        super_held (false);
        if (n >= 1 && n <= items.length) {
            var b = tasks.get_first_child ();
            for (int i = 1; i < n && b != null; i++) b = b.get_next_sibling ();
            if (b != null) press (items[n - 1], b);
        }
    }

    // A menu up holds the buttons as they are: a rebuild (the click that opened it made the taskbar the active
    // window, which changes the list) would take its button, and the menu with it, away as it opened.
    private Gtk.Popover? menu_up = null;
    private bool rebuild_waiting = false;
    private bool touched = false;                // a finger is on the taskbar: its button waits with it, for a held one's menu

    private Gtk.Popover popover_at (Gtk.Widget b) {
        tip_hide ();
        cancel_preview_hide ();
        close_preview ();
        var pop = new Gtk.Popover ();
        menu_up = pop;
        // A closure held by the popup must not keep the popup (and a
        // potentially private transcript) alive after it has been dismissed.
        unowned Gtk.Popover target = pop;
        pop.closed.connect (() => menu_closed (target));
        pop.has_arrow = false;
        pop.add_css_class ("menu");
        pop.set_parent (b);
        pop.position = away ();
        return pop;
    }

    private void menu_closed (Gtk.Popover pop) {
        if (menu_up == pop) {
            menu_up = null;
            if (rebuild_waiting) { rebuild_waiting = false; rebuild_soon (); }
        }
        Idle.add (() => { pop.unparent (); return Source.REMOVE; });
    }

    private Gtk.Button menu_item (Gtk.Box box, Gtk.Popover pop, string text, string? icon, owned Desktop.Callback act,
                                  GLib.Icon? gicon = null) {
        var b = new Gtk.Button ();
        b.add_css_class ("flat");
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        if (gicon != null) row.append (new Gtk.Image.from_gicon (gicon));
        else if (icon != null) row.append (new Gtk.Image.from_icon_name (icon));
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

    private static void rule (Gtk.Box box) {
        var sep = new Gtk.Separator (Gtk.Orientation.HORIZONTAL);
        sep.margin_top = sep.margin_bottom = 4;
        box.append (sep);
    }

    private static void subhead (Gtk.Box box, string text) {
        var l = new Gtk.Label (text);
        l.add_css_class ("dim-label");
        l.add_css_class ("small");
        l.xalign = 0;
        l.margin_start = l.margin_end = 10;
        l.margin_top = 4;
        l.margin_bottom = 2;
        box.append (l);
    }

    /// The program's recent files (its jump list): from GTK's recently-used list, read as the menu opens.
    private static string[] jump_list (Session.App app) {
        Session.RecentUse[] uses = {};
        foreach (var info in Gtk.RecentManager.get_default ().get_items ()) {
            var uri = info.get_uri ();
            if (!uri.has_prefix ("file://")) continue;
            string path;
            try { path = Filename.from_uri (uri); } catch (Error e) { continue; }
            var when = info.get_modified ();
            var visited = info.get_visited ();
            if (visited != null && (when == null || visited.compare (when) > 0)) when = visited;
            uses += new Session.RecentUse (path, info.get_mime_type () ?? "", when != null ? when.to_unix () : 0,
                                           info.get_applications ());
        }
        return Session.JumpList.recent (uses, app.name, app.exec, app.file_id, app.mime_types);
    }

    /// The right button, as Windows' and the C# shell's: the program's recent files; for one window, restore or
    /// minimise it, snap it, fill the screen, move it to another desktop; open another; pin or unpin; close.
    private void task_menu (Session.TaskItem t, Gtk.Widget b) {
        if (tasks.busy) return;                    // not while a pin is dragged
        var pop = popover_at (b);
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        var head = new Gtk.Label (t.name);
        head.add_css_class ("heading");
        head.xalign = 0;
        head.margin_start = head.margin_end = 10;
        head.margin_top = head.margin_bottom = 6;
        box.append (head);
        var app = t.app;
        if (app != null) {
            var recent = jump_list (app);
            if (recent.length > 0) {
                subhead (box, "Recent");
                foreach (var path in recent) {
                    var file = path;
                    // the kind's icon, as Start's Recent (its theme's fallbacks included); a folder's for a folder
                    GLib.Icon gicon;
                    if (FileUtils.test (path, FileTest.IS_DIR)) gicon = new ThemedIcon ("folder");
                    else {
                        bool uncertain;
                        gicon = ContentType.get_icon (ContentType.guess (path, null, out uncertain));
                    }
                    var item = menu_item (box, pop, Path.get_basename (path), null,
                                          () => Session.Apps.launch (app, { file }), gicon);
                    item.tooltip_text = path;
                }
                rule (box);
            }
        }
        if (t.windows.length == 1) {
            var w = t.windows[0];
            var id = w.id;
            if (w.minimized || w.maximized)
                menu_item (box, pop, "Restore", "window-restore-symbolic", () => {
                    if (w.minimized) desk.comp.activate (id); else desk.comp.snap (id, "restore");
                });
            if (!w.minimized) menu_item (box, pop, "Minimise", "window-minimize-symbolic", () => desk.comp.snap (id, "minimize"));
            menu_item (box, pop, "Snap left", "go-previous-symbolic", () => { desk.comp.activate (id); desk.comp.snap (id, "left"); });
            menu_item (box, pop, "Snap right", "go-next-symbolic", () => { desk.comp.activate (id); desk.comp.snap (id, "right"); });
            if (!w.maximized)
                menu_item (box, pop, "Fill the screen", "window-maximize-symbolic", () => { desk.comp.activate (id); desk.comp.snap (id, "maximize"); });
            // the other desktops, as Task View's menu
            var ds = desk.comp.desktops;
            int on = ds.desk_of (id);
            if (ds.count > 1 || ds.count < Session.Desktops.MAX) rule (box);
            for (int i = 0; i < ds.count; i++) {
                if (i == on) continue;
                int d = i;
                menu_item (box, pop, "Move to %s".printf (ds.name (d)), null, () => ds.move (id, d));
            }
            if (ds.count < Session.Desktops.MAX)
                menu_item (box, pop, "Move to a new desktop", "list-add-symbolic", () => { int d = ds.add (); if (d >= 0) ds.move (id, d); });
            rule (box);
        }
        if (app != null) {
            menu_item (box, pop, t.running ? "Open another window" : "Open", "list-add-symbolic", () => launch (t));
            var id = app.id;
            bool pinned = desk.is_taskbar_pinned (id);
            menu_item (box, pop, pinned ? "Unpin from taskbar" : "Pin to taskbar", "view-pin-symbolic", () => desk.toggle_taskbar_pin (id));
            // the keyboard's way to do what dragging a pin does (left and right as on the screen)
            int at = -1;
            for (int i = 0; i < tasks.pinned && i < items.length; i++) if (items[i] == t) at = i;
            if (edge.vertical ()) {
                // in a column: up and down it
                if (at > 0)
                    menu_item (box, pop, "Move pin up", "pan-up-symbolic", () => move_pin (id, at - 1));
                if (at >= 0 && at + 1 < tasks.pinned)
                    menu_item (box, pop, "Move pin down", "pan-down-symbolic", () => move_pin (id, at + 1));
            } else {
                bool rtl = tasks.get_direction () == Gtk.TextDirection.RTL;
                int left = rtl ? at + 1 : at - 1, right = rtl ? at - 1 : at + 1;
                // (chevrons, not Snap's arrows; GTK mirrors them right to left, so they're chosen by what they show)
                if (at >= 0 && left >= 0 && left < tasks.pinned)
                    menu_item (box, pop, "Move pin left", rtl ? "pan-end-symbolic" : "pan-start-symbolic", () => move_pin (id, left));
                if (at >= 0 && right >= 0 && right < tasks.pinned)
                    menu_item (box, pop, "Move pin right", rtl ? "pan-start-symbolic" : "pan-end-symbolic", () => move_pin (id, right));
            }
        }
        if (t.windows.length > 0) {
            rule (box);
            var ws = t.windows;
            if (ws.length == 1)
                menu_item (box, pop, "Close window", "window-close-symbolic", () => desk.comp.close_window (ws[0].id));
            else
                menu_item (box, pop, "Close all %d windows".printf (ws.length), "window-close-symbolic", () => {
                    foreach (var w in ws) desk.comp.close_window (w.id);
                });
        }
        pop.child = box;
        pop.popup ();
    }

    /// The taskbar's own menu (the right button on its empty part), as Windows' and the C# shell's: Task Manager,
    /// Show desktop (or the windows again), and the taskbar's settings.
    private void bar_menu (Gtk.Widget at, double x, double y) {
        var pop = popover_at (at);
        // from the pointer, at the bar's edge facing the screen
        switch (edge) {
            case Session.TaskbarEdge.TOP: pop.set_pointing_to ({ (int) x, at.get_height () - 1, 1, 1 }); break;
            case Session.TaskbarEdge.LEFT: pop.set_pointing_to ({ at.get_width () - 1, (int) y, 1, 1 }); break;
            case Session.TaskbarEdge.RIGHT: pop.set_pointing_to ({ 0, (int) y, 1, 1 }); break;
            default: pop.set_pointing_to ({ (int) x, 0, 1, 1 }); break;
        }
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        menu_item (box, pop, "Task Manager", null, () => desk.open_app ("taskmgr"), task_manager_icon ());
        rule (box);
        menu_item (box, pop, desk.desktop_shown ? "Show open windows" : "Show desktop", "user-desktop-symbolic",
                   () => desk.show_desktop_toggle ());
        if (desk.settings.get_bool ("TaskViewButton", true))
            menu_item (box, pop, "Hide the Task View button", "view-grid-symbolic", () => desk.set_shell_setting ("TaskViewButton", "false"));
        else
            menu_item (box, pop, "Show the Task View button", "view-grid-symbolic", () => desk.set_shell_setting ("TaskViewButton", "true"));
        bool voice = desk.settings.get_bool ("VoiceAssistantButton", true);
        menu_item (box, pop, voice ? "Hide the Voice Assistant button" : "Show the Voice Assistant button",
                   "audio-input-microphone-symbolic", () => desk.set_shell_setting ("VoiceAssistantButton", voice ? "false" : "true"));
        bool waking = desk.settings.get_bool ("VoiceWakeWord", false);
        if (waking || WakeWord.can_listen ())
            menu_item (box, pop, waking ? "Stop listening for the wake word" : "Listen for “%s”".printf (Models.Speech.wake_word ()),
                       "audio-input-microphone-symbolic", () => desk.set_shell_setting ("VoiceWakeWord", waking ? "false" : "true"));
        rule (box);
        menu_item (box, pop, "Taskbar settings", "emblem-system-symbolic", () => desk.open_settings ("Taskbar"));
        pop.child = box;
        pop.popup ();
    }

    // ── the status and the clock ──

    private string last_time = "";

    private void tick () {
        var now = new DateTime.now_local ();
        // "-": no padding (GLib pads a single-digit hour and day with a figure space, which strip () leaves); in a
        // column, 48 px wide, without AM/PM or the weekday (the tooltip has the whole date)
        bool v = edge.vertical ();
        var t = now.format (desk.settings.clock_24h ? "%H:%M" : v ? "%-l:%M" : "%-l:%M %p");
        if (last_time != t) {
            last_time = t;
            time.label = t;
            date.label = now.format (v ? "%-e %b" : "%a %-e %b");
            clock_tip = Session.Live.long_date (now, true);
            tip ();
        }
    }

    private void tip () {
        string text = status_tip == "" ? clock_tip : clock_tip + "\n\n" + status_tip;
        int unread = desk.notes.unread;
        if (unread > 0) text += unread == 1 ? "\n1 new notification" : "\n%d new notifications".printf (unread);
        set_tip (status, text);
    }

    // ── tooltips: GAP clear of the taskbar, as the C# shell placed them (GTK's own would cover the button) ──

    private Gtk.Popover? tip_pop = null;
    private Gtk.Label tip_label = new Gtk.Label ("");
    private unowned Gtk.Widget? tip_owner = null;
    private uint tip_timer = 0;

    /// Gives a taskbar widget its tooltip (shown half a second after the pointer comes, gone when it leaves or clicks).
    public void set_tip (Gtk.Widget w, string text) {
        bool first = w.get_data<string> ("crimson-tip") == null;
        w.set_data<string> ("crimson-tip", text);
        w.update_property (Gtk.AccessibleProperty.DESCRIPTION, text, -1);
        if (tip_owner == w && tip_pop != null && tip_pop.visible) tip_label.label = text;
        if (!first) return;
        var motion = new Gtk.EventControllerMotion ();
        motion.enter.connect (() => {
            tip_hide ();
            tip_timer = Timeout.add (500, () => { tip_timer = 0; tip_show (w); return Source.REMOVE; });
        });
        motion.leave.connect (tip_hide);
        w.add_controller (motion);
        var click = new Gtk.GestureClick ();
        click.button = 0;
        click.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        click.pressed.connect (() => tip_hide ());
        w.add_controller (click);
        w.unrealize.connect (() => { if (tip_owner == w) tip_hide (); });
    }

    private void tip_show (Gtk.Widget w) {
        var text = w.get_data<string> ("crimson-tip");
        if (text == null || text == "" || !w.get_mapped () || menu_up != null || tasks.busy) return;
        if (tip_pop == null) {
            tip_pop = new Gtk.Popover ();
            tip_pop.has_arrow = false;
            tip_pop.autohide = false;
            tip_pop.can_focus = false;
            tip_pop.can_target = false;
            tip_pop.add_css_class ("taskbar-tip");
            tip_pop.add_css_class ("own-glass");
            tip_label.xalign = 0;
            tip_label.max_width_chars = 60;
            tip_label.wrap = true;
            tip_pop.child = tip_label;
        }
        tip_label.label = text;
        if (tip_pop.get_parent () != w) {
            if (tip_pop.get_parent () != null) tip_pop.unparent ();
            tip_pop.set_parent (w);
        }
        tip_pop.position = away ();
        clear_of_bar (tip_pop, w);
        tip_owner = w;
        tip_pop.popup ();
    }

    /// A popover on one of the bar's widgets, opening away from the screen's edge: GAP clear of the taskbar's far
    /// side, however deep in the taskbar the widget sits (GTK's own would cover the button, or touch the bar).
    private void clear_of_bar (Gtk.Popover pop, Gtk.Widget w) {
        Graphene.Rect r;
        if (!w.compute_bounds (this, out r)) r = Graphene.Rect ().init (0, 0, 0, 0);
        int x = (int) r.origin.x, y = (int) r.origin.y;
        int right = get_width () - (int) (r.origin.x + r.size.width), below = get_height () - (int) (r.origin.y + r.size.height);
        switch (edge) {
            case Session.TaskbarEdge.TOP: pop.set_offset (0, GAP + int.max (0, below)); break;
            case Session.TaskbarEdge.LEFT: pop.set_offset (GAP + int.max (0, right), 0); break;
            case Session.TaskbarEdge.RIGHT: pop.set_offset (-(GAP + x), 0); break;
            default: pop.set_offset (0, -(GAP + y)); break;
        }
    }

    private void tip_hide () {
        if (tip_timer != 0) { Source.remove (tip_timer); tip_timer = 0; }
        if (tip_pop != null && tip_pop.visible) tip_pop.popdown ();
        tip_owner = null;
    }

    public void refresh_status () {
        int unread = desk.notes.unread;
        unread_dot.opacity = unread > 0 ? 1 : 0;
        tip ();
        var kind = Session.Status.network_kind ();
        net_icon.icon_name = kind == "wifi" ? "network-wireless-symbolic" : kind == "wired" ? "network-wired-symbolic" : "network-offline-symbolic";
        bool charging;
        int battery = Session.Status.battery (out charging);
        bat.visible = battery >= 0;
        if (battery >= 0) {
            battery_icon.icon_name = Session.Status.battery_icon (battery, charging);
            battery_text.label = "%d%%".printf (battery);
        }
        string[] parts = { kind == "offline" ? "Not connected" : kind == "wifi" ? "Wi-Fi" : "Wired" };
        vpn_icon.visible = desk.vpns.names.length > 0;
        if (vpn_icon.visible) parts += "VPN: " + string.joinv (", ", desk.vpns.names);
        if (battery >= 0) parts += "Battery: %d%%%s".printf (battery, charging ? " (charging)" : "");
        int vol = sample ? 50 : desk.volume.level;
        bool muted = !sample && desk.volume.muted;
        volume_icon.visible = vol >= 0;
        if (vol >= 0) {
            volume_icon.icon_name = Session.Status.volume_icon (vol, muted);
            parts += muted ? "Volume: muted" : "Volume: %d%%".printf (vol);
        }
        status_tip = string.joinv ("\n", parts);
        tip ();
    }

    /// Where a panel goes (crimson-panels --at, --height): its right edge GAP in from the screen's right (or by a
    /// taskbar at a side), and the height from the gap under the screen's top to the gap over the taskbar, in the
    /// compositor's (logical) units.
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
        // beside a taskbar at the right, GAP clear of it; beside one at the left, by its clock (the right edge
        // just past the taskbar, which redstar-comp turns into the panel's left edge GAP clear of it); across the top
        // or bottom, a band less tall
        if (edge == Session.TaskbarEdge.LEFT) anchor = g.x + depth + GAP + 1;
        else anchor = g.x + g.width - GAP - (edge == Session.TaskbarEdge.RIGHT ? depth : 0);
        height = g.height - 2 * GAP - (edge.vertical () ? 0 : depth);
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

/// Start as the banner: the desktop's banner, small, a white star on crimson cloth with a gold stitch inside its edge;
/// on a taskbar at the foot it rises Taskbar.OVERHANG above the bar's edge with no rod, on the other edges it hangs
/// from a short rod along the bar's edge. Pointed at it hangs a little lower and lighter, open lower and lighter still, eased over
/// 150 ms (at once with Reduce motion). Settings → Taskbar can make it the round badge instead.
public class Banner : Gtk.DrawingArea {
    private unowned Session.Settings settings;
    private double hang = 1.0;          // the cloth's length: 1 at rest, 1.08 pointed at, 1.21 open
    private double shine = 0.0;
    private double from_hang = 1.0;
    private double from_shine = 0.0;
    private int64 started = 0;
    private uint ticking = 0;
    private bool _hovered = false;
    private bool _open = false;

    public bool hovered { get { return _hovered; } set { _hovered = value; ease (); } }
    public bool open { get { return _open; } set { _open = value; ease (); } }
    /// How far above the taskbar it hangs (Taskbar.OVERHANG at the foot): it's drawn past its own top by that much,
    /// and a little larger, so the cloth still reaches as far down the bar.
    public int lift {
        get { return _lift; }
        set { _lift = value; size (); }
    }
    private int _lift = 0;
    /// How deep the taskbar is: the whole banner grows with it.
    public int depth {
        get { return _depth; }
        set { _depth = value; size (); }
    }
    private int _depth = Taskbar.HEIGHT;

    private void size () {
        set_content_width (44 * _depth / Taskbar.HEIGHT + _lift);
        set_content_height (_depth);
        queue_draw ();
    }

    public Banner (Session.Settings settings) {
        this.settings = settings;
        size ();
        valign = Gtk.Align.FILL;
    }

    // drawn here rather than with a draw func, whose picture is clipped to the widget: the banner reaches above it
    public override void snapshot (Gtk.Snapshot snap) {
        int w = get_width (), h = get_height ();
        if (w <= 0 || h <= 0) return;
        int up = settings.start_banner ? _lift : 0;
        var cr = snap.append_cairo (Graphene.Rect ().init (0, -up, w, h + up));
        draw (cr, w, h);
    }

    private void target (out double h, out double s) {
        h = _open ? 1.21 : _hovered ? 1.08 : 1.0;
        s = _open ? 0.14 : _hovered ? 0.08 : 0.0;
    }

    private void ease () {
        double h, s;
        target (out h, out s);
        if (settings.reduce_motion || get_frame_clock () == null) {
            hang = h;
            shine = s;
            queue_draw ();
            return;
        }
        from_hang = hang;
        from_shine = shine;
        started = 0;
        if (ticking != 0) return;
        ticking = add_tick_callback ((w, clock) => {
            var now = clock.get_frame_time ();
            if (started == 0) started = now;
            double t = double.min (1, (now - started) / 150000.0);
            double e = 1 - Math.pow (1 - t, 3);          // cubic ease-out
            double th, ts;
            target (out th, out ts);
            hang = from_hang + (th - from_hang) * e;
            shine = from_shine + (ts - from_shine) * e;
            queue_draw ();
            if (t >= 1) { ticking = 0; return Source.REMOVE; }
            return Source.CONTINUE;
        });
    }

    private void draw (Cairo.Context cr, int w, int h) {
        if (!settings.start_banner) { badge (cr, w, h); return; }
        // drawn in the C# shell's units: the cloth (38 px, 46 open) fits the 48 px taskbar; lifted above it, the cloth
        // starts that far up and the whole banner is scaled so its foot still comes as far down the bar
        double x0 = 0, k = (_depth + _lift) / 48.0;
        cr.translate (w / 2.0, -_lift);
        cr.scale (k, k);
        cr.translate (-22, 0);

        // the rod along the taskbar's top edge, lighter while Start is open, the accent with the keyboard on it; a
        // banner rising above the taskbar has none but the accent one, for the keyboard, its cloth from the top
        bool focus = has_visible_focus ();
        if (_lift == 0 || focus) {
            if (focus) {
                var a = Gdk.RGBA ();
                a.parse (settings.accent);
                cr.set_source_rgba (a.red, a.green, a.blue, 1);
            } else if (_open) cr.set_source_rgb (0x6E / 255.0, 0x6E / 255.0, 0x78 / 255.0);
            else cr.set_source_rgb (0x55 / 255.0, 0x55 / 255.0, 0x5E / 255.0);
            Icons.rounded (cr, x0 + 4, 0, 36, 3, 1.5);
            cr.fill ();
        }

        // the cloth, a swallowtail at the foot (only its length eases): sewn crimson with a gold stitch inside its
        // edge and a white star, casting a soft shadow on the taskbar, as in the skeuomorphic mockup
        cr.save ();
        cr.translate (x0 + 9, _lift > 0 ? 0 : 2);
        cr.scale (1, hang);
        for (int i = 3; i >= 1; i--) {
            cr.save ();
            cr.translate (0, i * 0.8);
            cloth (cr);
            cr.set_source_rgba (0, 0, 0, 0.16);
            cr.fill ();
            cr.restore ();
        }
        cloth (cr);
        var g = new Cairo.Pattern.linear (0, 0, 26, 0);
        g.add_color_stop_rgb (0, 0x8A / 255.0, 0x0A / 255.0, 0x1E / 255.0);
        g.add_color_stop_rgb (0.40, 0xD8 / 255.0, 0x14 / 255.0, 0x2F / 255.0);
        g.add_color_stop_rgb (0.70, 0xB3 / 255.0, 0x0E / 255.0, 0x26 / 255.0);
        g.add_color_stop_rgb (1, 0x7A / 255.0, 0x07 / 255.0, 0x18 / 255.0);
        cr.set_source (g);
        cr.fill_preserve ();
        // a fold of light down the cloth, and the shade under the rod
        var fold = new Cairo.Pattern.linear (0, 0, 0, 38);
        fold.add_color_stop_rgba (0, 0, 0, 0, 0.35);
        fold.add_color_stop_rgba (0.12, 0, 0, 0, 0.0);
        fold.add_color_stop_rgba (1, 0, 0, 0, 0.10);
        cr.set_source (fold);
        cr.fill_preserve ();
        if (shine > 0.001) { cr.set_source_rgba (1, 1, 1, shine); cr.fill_preserve (); }
        cr.new_path ();
        // the stitch, 3 points in from the edge
        cr.move_to (3, 3);
        cr.line_to (23, 3);
        cr.line_to (23, 33.2);
        cr.line_to (13, 27.6);
        cr.line_to (3, 33.2);
        cr.close_path ();
        cr.restore ();
        cr.save ();
        cr.set_source_rgba (1, 220 / 255.0, 160 / 255.0, 0.55);
        cr.set_line_width (1);
        double[] dash = { 2.0, 2.0 };
        cr.set_dash (dash, 0);
        cr.stroke ();
        cr.restore ();

        // the star rides down with the cloth (it isn't stretched with it): white, over a faint dark edge
        double sy = 9.5 + (hang - 1) * 15.24;
        cr.set_source_rgba (0x5A / 255.0, 0, 0x10 / 255.0, 0.6);
        Icons.star (cr, x0 + 14.5, sy + 1, 15);
        cr.fill ();
        cr.set_source_rgb (1, 1, 1);
        Icons.star (cr, x0 + 14.5, sy, 15);
        cr.fill ();
    }

    private static void cloth (Cairo.Context cr) {
        cr.move_to (0, 0);
        cr.line_to (26, 0);
        cr.line_to (26, 38);
        cr.line_to (13, 31);
        cr.line_to (0, 38);
        cr.close_path ();
    }

    /// The round badge: a white star on a crimson disc.
    private void badge (Cairo.Context cr, int w, int h) {
        double size = 28.0 * _depth / Taskbar.HEIGHT, x = (w - size) / 2.0, y = (h - size) / 2.0, k = size / 24.0;
        var g = new Cairo.Pattern.linear (0, y, 0, y + size);
        g.add_color_stop_rgb (0, 0xE8 / 255.0, 0x34 / 255.0, 0x4B / 255.0);
        g.add_color_stop_rgb (1, 0xA0 / 255.0, 0x0B / 255.0, 0x1F / 255.0);
        cr.arc (x + 12 * k, y + 12 * k, 11 * k, 0, 2 * Math.PI);
        cr.set_source (g);
        cr.fill ();
        cr.arc (x + 12 * k, y + 12 * k, 10.4 * k, 0, 2 * Math.PI);
        cr.set_source_rgba (1, 1, 1, 0x47 / 255.0);
        cr.set_line_width (0.8 * k);
        cr.stroke ();
        if (shine > 0.001) {
            cr.arc (x + 12 * k, y + 12 * k, 11 * k, 0, 2 * Math.PI);
            cr.set_source_rgba (1, 1, 1, shine);
            cr.fill ();
        }
        cr.set_source_rgb (1, 1, 1);
        Icons.star (cr, x + 3.72 * k, y + 3.78 * k, 16.56 * k);
        cr.fill ();
    }
}

}

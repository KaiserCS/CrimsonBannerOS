// SPDX-License-Identifier: GPL-3.0-or-later
// Settings → Tablet mode: when it's on, what a finger swept in from each edge of the screen opens, and what else
// changes. The desktop decides and does it (shell/session/tablet.vala); this page asks, and shows how things are now.
namespace Utility {

/// A tablet drawn as the deck's own: a raised graphite body round a dark glass screen with the desktop on it. Each edge
/// of its screen has a lamp, lit where a finger swept in from there does something, and a menu that says what. Point
/// at one, or go to it with the keyboard, and what it opens slides in from that edge.
private class TabletPicture : Gtk.Box {
    private const string[] EDGES = { "Left", "Top", "Right", "Bottom" };
    private const string[] ACTIONS = { "none", "start", "task-view", "sidebar", "desktop", "keyboard" };
    private const string[] NAMES = { "Nothing", "Start", "Task View", "Quick Settings", "Show desktop", "Keyboard" };
    private const int WIDTH = 428;
    private const int HEIGHT = 268;

    /// The edges, in the order the actions are given in.
    public static string[] edges () { return EDGES; }

    /// An edge ("Left"…) is to do something else.
    public signal void chosen (string edge, string action);

    private string[] doing = { "none", "none", "none", "none" };
    private Gtk.DrawingArea picture = new Gtk.DrawingArea ();
    private string taskbar_edge;
    private Gdk.RGBA tint;
    private Gdk.RGBA accent;
    private bool high_contrast;
    private int showing = -1;            // the edge whose action is sliding in, or out again
    private bool open = false;
    private double shown = 0;
    private int64 last = 0;
    private uint ticking = 0;

    public TabletPicture (string[] actions, string taskbar_edge, Gdk.RGBA tint, Gdk.RGBA accent, bool high_contrast) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
        this.taskbar_edge = taskbar_edge;
        this.tint = tint;
        this.accent = accent;
        this.high_contrast = high_contrast;
        halign = Gtk.Align.CENTER;
        add_css_class ("tablet-body");
        var screen = new Gtk.Overlay ();
        screen.add_css_class ("tablet-screen");
        screen.overflow = Gtk.Overflow.HIDDEN;
        picture.set_content_width (WIDTH);
        picture.set_content_height (HEIGHT);
        picture.set_draw_func (draw);
        screen.child = picture;
        for (int i = 0; i < EDGES.length; i++) {
            if (actions[i] in ACTIONS) doing[i] = actions[i];
            screen.add_overlay (menu_for (i));
        }
        append (screen);
    }

    private Gtk.Widget menu_for (int i) {
        var menu = Utility.choice (NAMES, 136);
        for (int a = 0; a < ACTIONS.length; a++) if (ACTIONS[a] == doing[i]) menu.selected = a;
        menu.halign = i == 0 ? Gtk.Align.START : i == 2 ? Gtk.Align.END : Gtk.Align.CENTER;
        menu.valign = i == 1 ? Gtk.Align.START : i == 3 ? Gtk.Align.END : Gtk.Align.CENTER;
        // clear of the lamp, and of the taskbar where it runs along that edge
        menu.margin_start = menu.margin_end = menu.margin_top = menu.margin_bottom = 18;
        int bar = taskbar_edge == "left" ? 0 : taskbar_edge == "top" ? 1 : taskbar_edge == "right" ? 2 : 3;
        if (bar == i) {
            if (i == 0) menu.margin_start = 32; else if (i == 1) menu.margin_top = 32;
            else if (i == 2) menu.margin_end = 32; else menu.margin_bottom = 32;
        }
        menu.update_property (Gtk.AccessibleProperty.LABEL, "%s edge".printf (EDGES[i]), -1);
        menu.notify["selected"].connect (() => {
            if (menu.selected >= ACTIONS.length || ACTIONS[menu.selected] == doing[i]) return;
            doing[i] = ACTIONS[menu.selected];
            picture.queue_draw ();
            chosen (EDGES[i], doing[i]);
        });
        var pointer = new Gtk.EventControllerMotion ();
        pointer.enter.connect (() => slide (i, true));
        pointer.leave.connect (() => { if (!menu.has_visible_focus ()) slide (i, false); });
        menu.add_controller (pointer);
        var focus = new Gtk.EventControllerFocus ();
        focus.enter.connect (() => slide (i, true));
        focus.leave.connect (() => slide (i, false));
        menu.add_controller (focus);
        return menu;
    }

    /// What edge i opens slides in over 160 ms, or out; at once with Reduce motion.
    private void slide (int i, bool into) {
        if (!into && i != showing) return;
        if (into && i != showing) { showing = i; shown = 0; }
        open = into;
        if (!Gtk.Settings.get_default ().gtk_enable_animations || !get_mapped ()) {
            shown = open ? 1 : 0;
            picture.queue_draw ();
            return;
        }
        last = 0;
        if (ticking != 0) return;
        ticking = picture.add_tick_callback ((w, clock) => {
            var now = clock.get_frame_time ();
            double step = last == 0 ? 0 : (now - last) / 160000.0;
            last = now;
            shown = (shown + (open ? step : -step)).clamp (0, 1);
            picture.queue_draw ();
            if (shown == (open ? 1.0 : 0.0)) { ticking = 0; return Source.REMOVE; }
            return Source.CONTINUE;
        });
    }

    private void draw (Gtk.DrawingArea area, Cairo.Context cr, int w, int h) {
        cr.save ();
        cr.scale (2.2, 2.2);
        SettingsWindow.draw_taskbar_on (cr, (int) (w / 2.2 + 0.5), (int) (h / 2.2 + 0.5), taskbar_edge, tint);
        cr.restore ();
        if (showing >= 0 && shown > 0) {
            cr.save ();
            draw_action (cr, w, h, showing, doing[showing], 1 - Math.pow (1 - shown, 3));
            cr.restore ();
        }
        for (int i = 0; i < 4; i++) draw_lamp (cr, w, h, i, doing[i] != "none", i == showing && open);
    }

    /// An edge's lamp: a bar along it, lit in the accent, brighter while the edge is pointed at; unlit, only its glass.
    private void draw_lamp (Cairo.Context cr, int w, int h, int i, bool lit, bool pointed) {
        bool side = i == 0 || i == 2;
        double length = 84, thick = 6, inset = 4;
        double x = i == 0 ? inset : i == 2 ? w - inset - thick : (w - length) / 2;
        double y = i == 1 ? inset : i == 3 ? h - inset - thick : (h - length) / 2;
        double lw = side ? thick : length, lh = side ? length : thick;
        if (high_contrast) {
            cr.set_source_rgb (0, 0, 0);
            pill (cr, x - 1, y - 1, lw + 2, lh + 2);
            cr.fill ();
            if (lit) cr.set_source_rgb (1, 0xD7 / 255.0, 0); else cr.set_source_rgb (1, 1, 1);
            pill (cr, x, y, lw, lh);
            if (lit) cr.fill (); else { cr.set_line_width (1); cr.stroke (); }
            return;
        }
        // the slot it sits in, dark, so an accent the wallpaper's own colour still shows
        cr.set_source_rgba (0.04, 0.04, 0.05, lit ? 0.80 : 0.62);
        pill (cr, x - 2.5, y - 2.5, lw + 5, lh + 5);
        cr.fill ();
        if (lit) {
            for (int g = 5; g >= 1; g--) {       // the light it throws on the glass round it
                cr.set_source_rgba (accent.red, accent.green, accent.blue, pointed ? 0.24 : 0.12);
                pill (cr, x - g * 1.7, y - g * 1.7, lw + g * 3.4, lh + g * 3.4);
                cr.fill ();
            }
            cr.set_source_rgb (accent.red, accent.green, accent.blue);
        } else cr.set_source_rgb (0.17, 0.17, 0.20);
        pill (cr, x, y, lw, lh);
        cr.fill_preserve ();
        // brightest along its middle, as a lit tube is; unlit, only a shine on top
        var core = new Cairo.Pattern.linear (x, y, side ? x + lw : x, side ? y : y + lh);
        core.add_color_stop_rgba (0, 1, 1, 1, lit ? 0.25 : 0.20);
        core.add_color_stop_rgba (0.45, 1, 1, 1, lit ? 0.85 : 0.0);
        core.add_color_stop_rgba (1, 1, 1, 1, lit ? 0.10 : 0.0);
        cr.set_source (core);
        cr.fill ();
    }

    private static void pill (Cairo.Context cr, double x, double y, double w, double h) { box (cr, x, y, w, h, double.min (w, h) / 2); }

    private static void box (Cairo.Context cr, double x, double y, double w, double h, double r) {
        cr.new_sub_path ();
        cr.arc (x + w - r, y + r, r, -Math.PI / 2, 0);
        cr.arc (x + w - r, y + h - r, r, 0, Math.PI / 2);
        cr.arc (x + r, y + h - r, r, Math.PI / 2, Math.PI);
        cr.arc (x + r, y + r, r, Math.PI, 3 * Math.PI / 2);
        cr.close_path ();
    }

    /// A pane of the desktop's glass (black with a white edge in high contrast).
    private void pane (Cairo.Context cr, double x, double y, double w, double h, double r) {
        box (cr, x, y, w, h, r);
        if (high_contrast) cr.set_source_rgb (0, 0, 0);
        else cr.set_source_rgba (tint.red, tint.green, tint.blue, 0.86);
        cr.fill_preserve ();
        cr.set_source_rgba (1, 1, 1, high_contrast ? 1.0 : 0.26);
        cr.set_line_width (1);
        cr.stroke ();
    }

    private static void block (Cairo.Context cr, double x, double y, double w, double h, double r, double white) {
        box (cr, x, y, w, h, r);
        cr.set_source_rgba (1, 1, 1, white);
        cr.fill ();
    }

    /// What an edge opens, `t` of the way in from it, in the shapes of the real thing.
    private void draw_action (Cairo.Context cr, int w, int h, int edge, string action, double t) {
        if (action == "none") return;
        double away = 1 - t;
        double dx = edge == 0 ? -away * w : edge == 2 ? away * w : 0, dy = edge == 1 ? -away * h : edge == 3 ? away * h : 0;
        // the taskbar stays where it is, over what slides in
        double left = taskbar_edge == "left" ? 20 : 0, right = w - (taskbar_edge == "right" ? 20 : 0);
        double top = taskbar_edge == "top" ? 20 : 0, foot = h - (taskbar_edge == "bottom" ? 20 : 0);
        cr.rectangle (left, top, right - left, foot - top);
        cr.clip ();
        double cw = right - left, ch = foot - top;
        switch (action) {
        case "start":
            cr.translate (dx, dy);
            pane (cr, left + 5, top + 5, cw - 10, ch - 10, 8);
            block (cr, left + 18, top + 16, cw - 36, 14, 7, 0.14);
            for (int row = 0; row < 5; row++)
                for (int col = 0; col < 9; col++) {
                    double x = left + 18 + col * (cw - 36 + 6) / 9, y = top + 40 + row * (ch - 56 + 6) / 5;
                    block (cr, x, y, (cw - 36 + 6) / 9 - 6, (ch - 56 + 6) / 5 - 6, 4, (row * 5 + col * 3) % 4 == 0 ? 0.34 : 0.17);
                }
            break;
        case "task-view":
            cr.set_source_rgba (0, 0, 0, 0.55 * t);
            cr.paint ();
            cr.translate (dx, dy);
            for (int i = 0; i < 6; i++) {
                double x = left + 24 + (i % 3) * (cw - 34) / 3, y = top + 26 + (i / 3) * (ch - 36) / 2;
                double bw = (cw - 34) / 3 - 14, bh = (ch - 36) / 2 - 16;
                pane (cr, x, y, bw, bh, 4);
                block (cr, x + 5, y + 4, bw * 0.4, 4, 2, 0.5);
                block (cr, x + 3, y + 12, bw - 6, bh - 15, 2, 0.16);
            }
            break;
        case "sidebar":
            // it opens on the right whichever edge calls it
            cr.translate (away * 150, 0);
            pane (cr, right - 145, top + 5, 140, ch - 10, 8);
            block (cr, right - 133, top + 18, 116, 5, 2.5, 0.40);
            for (int i = 0; i < 4; i++) block (cr, right - 133 + (i % 2) * 60, top + 32 + (i / 2) * 20, 56, 15, 7.5, i == 0 ? 0.42 : 0.17);
            for (int i = 0; i < 3; i++) block (cr, right - 133, top + 82 + i * 38, 116, 32, 5, 0.14);
            break;
        case "desktop":
            // a window goes down out of the way
            cr.translate (0, t * h);
            pane (cr, left + 40, top + 24, cw - 80, ch - 48, 6);
            block (cr, left + 44, top + 40, cw - 88, ch - 68, 3, 0.16);
            break;
        case "keyboard":
            double kh = 104;
            cr.translate (0, away * kh);
            pane (cr, left, foot - kh, cw, kh, 0);
            for (int row = 0; row < 4; row++) {
                int keys = row == 0 ? 10 : row == 1 ? 9 : row == 2 ? 7 : 3;
                double key = (cw - 30) / 10, y = foot - kh + 8 + row * 23;
                if (row == 3) {
                    block (cr, left + 15, y, key * 1.8, 19, 4, 0.18);
                    block (cr, left + 15 + key * 2, y, key * 6 - 4, 19, 4, 0.30);
                    block (cr, left + 15 + key * 8, y, key * 2 - 4, 19, 4, 0.18);
                    break;
                }
                for (int k = 0; k < keys; k++)
                    block (cr, left + (cw - keys * key) / 2 + k * key + 2, y, key - 4, 19, 4, 0.30);
            }
            break;
        }
    }
}

internal partial class SettingsWindow {
    private Gtk.Label? tablet_now = null;
    private uint tablet_watch = 0;

    private bool yes (string key) { return values.lookup (key) == "true"; }

    private void tablet_page () {
        section ("When it's on");
        string[] modes = { "off", "auto", "on" }, names = { "Off", "Automatic", "On" };
        var tray = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        tray.add_css_class ("deck-seg");
        tray.homogeneous = true;
        Gtk.ToggleButton? first = null;
        for (int i = 0; i < modes.length; i++) {
            string mode = modes[i];
            var key = new Gtk.ToggleButton.with_label (names[i]);
            if (first == null) first = key;
            else key.set_group (first);
            key.active = values.lookup ("TabletMode") == mode;
            key.toggled.connect (() => { if (key.active && values.lookup ("TabletMode") != mode) tablet_change.begin (mode); });
            tray.append (key);
        }
        tray.update_property (Gtk.AccessibleProperty.LABEL, "Tablet mode", -1);
        group.append (tray);
        tablet_now = new Gtk.Label (tablet_words ());
        tablet_now.xalign = 0;
        tablet_now.wrap = true;
        tablet_now.accessible_role = Gtk.AccessibleRole.STATUS;
        group.append (tablet_now);
        tablet_follow ();

        section ("Swipe in from an edge");
        group.append (Crimson.muted ("Swipe a finger from the edge of the screen towards the middle. Choose what each edge opens."));
        string[] doing = {};
        foreach (var edge in TabletPicture.edges ()) doing += values.lookup ("TabletEdge" + edge) ?? "none";
        var accent = Gdk.RGBA ();
        accent.parse (values.lookup ("Accent") ?? Crimson.Theme.DEFAULT_ACCENT);
        var tablet = new TabletPicture (doing, values.lookup ("TaskbarPosition") ?? "bottom", tint_shown (values.lookup ("TaskbarTint") ?? ""),
                                        accent, yes ("HighContrast"));
        tablet.chosen.connect ((edge, action) => change.begin ("TabletEdge" + edge, action));
        group.append (tablet);

        section ("What changes");
        add_toggle ("TabletFill", "Open windows filling the screen");
        add_toggle ("TabletControls", "Make buttons and lists larger in apps");
        if ((values.lookup ("KeyboardUnavailable") ?? "") == "")
            add_toggle ("TabletKeyboard", "Show the on-screen keyboard when I choose a text box");
        else group.append (Crimson.muted (values.lookup ("KeyboardUnavailable")));
        group.append (Crimson.muted ("The taskbar and title bars grow too, and Start fills the screen. Hold a finger on something to open its menu."));
    }

    /// Whether it's on now, and why: what the switch above can't say by itself.
    private string tablet_words () {
        bool on = yes ("TabletActive"), folded = yes ("TabletFolded");
        string words;
        switch (values.lookup ("TabletMode")) {
        case "on": words = "On until you turn it off."; break;
        case "off": words = "Off, even when the keyboard is folded away."; break;
        default:
            if (on) words = folded ? "On now, because the keyboard is folded away."
                                   : "On now, from Quick Settings, until you fold or unfold the computer.";
            else if (folded) words = "Off now, from Quick Settings, until you unfold the computer.";
            else if (yes ("TabletReports")) words = "Off now. It turns on when you fold the keyboard back or take it off.";
            else words = "Off now. It turns on when the computer says its keyboard is folded back or taken off. "
                         + "If nothing happens when you fold yours, choose On.";
            break;
        }
        return yes ("TabletTouchscreen") ? words : words + " No touchscreen is connected.";
    }

    private async void tablet_change (string mode) {
        yield change ("TabletMode", mode);
        yield tablet_read ();
    }

    /// Asks the desktop how it is now, and says so.
    private async void tablet_read () {
        if (sample) values.insert ("TabletActive", values.lookup ("TabletMode") == "on" ? "true" : "false");
        else try {
            var overview = yield request ("SettingsOverview", null, "(a{ss})");
            var iter = overview.get_child_value (0).iterator ();
            string key, value;
            while (iter.next ("{ss}", out key, out value)) if (key.has_prefix ("Tablet")) values.insert (key, value);
        } catch (Error e) { return; }        // the page as it was: the next refresh says what's wrong
        built_from = fingerprint ();
        if (selected == "Tablet mode" && tablet_now != null) tablet_now.label = tablet_words ();
    }

    /// Folded, unfolded or turned on in Quick Settings while the page is open: it follows.
    private void tablet_follow () {
        if (sample || bus == null || tablet_watch != 0) return;
        tablet_watch = bus.signal_subscribe (null, "org.redstaros.Shell", "PanelsChanged", "/org/redstaros/Shell", null,
                                             DBusSignalFlags.NONE, (c, sender, path, iface, name, args) => {
            if (selected == "Tablet mode" && args.get_child_value (0).get_string () == "state") tablet_read.begin ();
        });
    }
}

}

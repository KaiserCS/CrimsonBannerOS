// SPDX-License-Identifier: GPL-3.0-or-later
// Displays: each screen's resolution, scale, rotation and place, and whether it's on. In the Wayland session the
// compositor (redstar-comp) sets them, through the desktop; in an X11 session, xrandr does. A change that isn't kept
// within 15 seconds is undone, so a screen that goes black comes back by itself.

private class ScreenInfo : Object {
    public string name = "";
    public string description = "";
    public bool on;
    public bool primary;
    public bool nested;
    public int width;
    public int height;
    public int mhz;
    public double scale = 1;
    public int x;
    public int y;
    public int transform;                 // 0 normal, 1 = 90°, 2 = 180°, 3 = 270°
    public string[] modes = {};           // "WxH@mHz" (redstar-comp) or "WxH" (xrandr)
    public string preferred = "";

    public int logical_width () {
        int w = transform % 2 == 1 ? height : width;
        return (int) Math.round (w / double.max (0.5, scale));
    }

    public int logical_height () {
        int h = transform % 2 == 1 ? width : height;
        return (int) Math.round (h / double.max (0.5, scale));
    }

    public string mode () { return mhz > 0 ? "%dx%d@%d".printf (width, height, mhz) : "%dx%d".printf (width, height); }
}

private class DisplayControls : Gtk.Box {
    private const string[] ROTATIONS = { "Normal", "90°", "180°", "270°" };
    private const string[] XRANDR_ROTATIONS = { "normal", "left", "inverted", "right" };
    private const double[] SCALES = { 1, 1.25, 1.5, 1.75, 2, 2.5, 3 };
    private const string[] PLACES = { "right", "left", "above", "below", "mirror" };
    private Gtk.Box screens = new Gtk.Box (Gtk.Orientation.VERTICAL, 16);
    private Gtk.Label status = Utility.status_line ();
    private DBusConnection? bus;
    private bool sample;
    private bool comp;
    private string? xrandr;

    public DisplayControls (DBusConnection? bus, bool sample, bool comp) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.bus = bus;
        this.sample = sample;
        this.comp = comp;
        xrandr = Environment.find_program_in_path ("xrandr");
        append (screens);
        append (status);
        load.begin ();
    }

    private async void load (string message = "") {
        Gtk.Widget? child;
        while ((child = screens.get_first_child ()) != null) screens.remove (child);
        ScreenInfo[] found = {};
        try {
            if (sample) found = sample_screens ();
            else if (comp) found = yield comp_screens ();
            else if (xrandr != null && Environment.get_variable ("DISPLAY") != null
                     && Environment.get_variable ("XDG_SESSION_TYPE") != "wayland") found = yield xrandr_screens ();
            else {
                status.label = "This session's screens are set by the desktop it runs in: use its display settings.";
                return;
            }
        } catch (Error error) {
            DBusError.strip_remote_error (error);
            status.label = "Couldn’t read the screens: " + error.message;
            return;
        }
        if (found.length == 0) { status.label = "No screens were found."; return; }
        if (found[0].nested) {
            status.label = "Crimson Banner OS is running in a window on another desktop, so that desktop decides the size. "
                           + "Use its display settings, or choose the Wayland session at the login screen.";
            return;
        }
        ScreenInfo main = found[0];
        foreach (var s in found) if (comp ? (s.on && s.x == 0 && s.y == 0) : s.primary) { main = s; break; }
        foreach (var s in found) {
            if (screens.get_first_child () != null) screens.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            screens.append (screen_card (s, main, found.length > 1));
        }
        status.label = message;
    }

    private static ScreenInfo[] sample_screens () {
        var laptop = new ScreenInfo ();
        laptop.name = "eDP-1"; laptop.description = "Built-in screen"; laptop.on = true; laptop.primary = true;
        laptop.width = 2880; laptop.height = 1800; laptop.mhz = 60000; laptop.scale = 2;
        laptop.modes = { "2880x1800@60000", "1920x1200@60000", "1440x900@60000" }; laptop.preferred = "2880x1800@60000";
        var desk = new ScreenInfo ();
        desk.name = "HDMI-A-1"; desk.description = "Dell U2419H"; desk.on = true;
        desk.width = 1920; desk.height = 1080; desk.mhz = 60000; desk.x = 1440;
        desk.modes = { "1920x1080@60000", "1920x1080@50000", "1280x720@60000" }; desk.preferred = "1920x1080@60000";
        return new ScreenInfo[] { laptop, desk };
    }

    // "output\tname\tdescription\ton\tWxH@mHz\tscale\tx\ty\ttransform\tnested\tmodes (WxH@mHz[*],…)"
    private async ScreenInfo[] comp_screens () throws Error {
        if (bus == null) throw new IOError.NOT_CONNECTED ("the desktop isn't running");
        var reply = yield bus.call ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell", "DisplayOutputs",
                                    null, new VariantType ("(as)"), DBusCallFlags.NO_AUTO_START, 8000);
        ScreenInfo[] found = {};
        foreach (var line in reply.get_child_value (0).dup_strv ()) {
            var f = line.split ("\t");
            if (f.length < 11 || f[0] != "output") continue;
            var s = new ScreenInfo ();
            s.name = f[1];
            s.description = f[2].strip ();
            s.on = f[3] == "1";
            int w, h, mhz;
            parse_mode (f[4], out w, out h, out mhz);
            s.width = w;
            s.height = h;
            s.mhz = mhz;
            s.scale = double.parse (f[5]);
            if (s.scale <= 0) s.scale = 1;
            s.x = int.parse (f[6]);
            s.y = int.parse (f[7]);
            s.transform = int.parse (f[8]) % 4;
            s.nested = f[9] == "1";
            foreach (var m in f[10].split (",")) {
                if (m == "") continue;
                string bare = m.has_suffix ("*") ? m.substring (0, m.length - 1) : m;
                if (m.has_suffix ("*") && s.preferred == "") s.preferred = bare;
                s.modes += bare;
            }
            if (s.modes.length == 0) s.modes = { s.mode () };
            found += s;
        }
        return found;
    }

    private static void parse_mode (string text, out int w, out int h, out int mhz) {
        w = 0; h = 0; mhz = 0;
        var at = text.split ("@", 2);
        var size = at[0].split ("x", 2);
        if (size.length == 2) { w = int.parse (size[0]); h = int.parse (size[1]); }
        if (at.length == 2) mhz = int.parse (at[1]);
    }

    private async ScreenInfo[] xrandr_screens () throws Error {
        var text = yield settings_command ({ xrandr, "--query" });
        ScreenInfo[] found = {};
        ScreenInfo? current = null;
        var head = new Regex ("^(\\S+) (connected|disconnected)( primary)?( (\\d+)x(\\d+)\\+(-?\\d+)\\+(-?\\d+))?( (left|right|inverted))?");
        var mode = new Regex ("^\\s+(\\d+x\\d+)\\S*\\s+(.*)$");
        foreach (var line in text.split ("\n")) {
            MatchInfo m;
            if (head.match (line, 0, out m)) {
                current = null;
                if (m.fetch (2) != "connected") continue;
                var s = new ScreenInfo ();
                s.name = m.fetch (1);
                s.primary = m.fetch (3) != null && m.fetch (3) != "";
                string? w = m.fetch (5);
                s.on = w != null && w != "";
                if (s.on) {
                    s.width = int.parse (w); s.height = int.parse (m.fetch (6));
                    s.x = int.parse (m.fetch (7)); s.y = int.parse (m.fetch (8));
                }
                string? turn = m.fetch (10);
                s.transform = turn == "left" ? 1 : turn == "inverted" ? 2 : turn == "right" ? 3 : 0;
                found += s;
                current = s;
            } else if (current != null && mode.match (line, 0, out m)) {
                string size = m.fetch (1);
                if (!(size in current.modes)) current.modes += size;
                if (m.fetch (2).contains ("+") && current.preferred == "") current.preferred = size;
            }
        }
        foreach (var s in found) if (s.modes.length == 0 && s.on) s.modes = { s.mode () };
        return found;
    }

    private static string mode_label (string m, string preferred) {
        int w, h, mhz;
        parse_mode (m, out w, out h, out mhz);
        string text = "%d × %d".printf (w, h);
        if (mhz > 0) text += " @ %s Hz".printf (("%.2f".printf (mhz / 1000.0)).replace (".00", ""));
        if (m == preferred) text += " (recommended)";
        return text;
    }

    private Gtk.Widget screen_card (ScreenInfo screen, ScreenInfo main, bool several) {
        var card = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        var title = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        title.append (new Gtk.Image.from_icon_name ("video-display-symbolic"));
        var name = new Gtk.Label ((screen.description != "" ? screen.description + " · " : "") + screen.name
                                  + (screen == main && several ? " (main)" : ""));
        name.add_css_class ("heading");
        name.xalign = 0;
        name.hexpand = true;
        name.ellipsize = Pango.EllipsizeMode.END;
        title.append (name);
        var on = new Gtk.Switch ();
        on.active = screen.on;
        on.valign = Gtk.Align.CENTER;
        on.tooltip_text = "On";
        on.update_property (Gtk.AccessibleProperty.LABEL, "%s on".printf (screen.name), -1);
        on.sensitive = several;
        title.append (on);
        card.append (title);

        string[] labels = {};
        uint current = 0;
        string now = screen.on ? screen.mode () : screen.preferred;
        for (int i = 0; i < screen.modes.length; i++) {
            labels += mode_label (screen.modes[i], screen.preferred);
            if (screen.modes[i] == now) current = i;
        }
        var resolution = new Gtk.DropDown.from_strings (labels);
        resolution.selected = current;
        card.append (settings_labelled_row ("Resolution", resolution));

        Gtk.DropDown? scale = null;
        if (comp) {
            string[] scales = {};
            uint chosen = 0;
            for (int i = 0; i < SCALES.length; i++) {
                scales += "%d%%".printf ((int) (SCALES[i] * 100));
                if (Math.fabs (SCALES[i] - screen.scale) < 0.01) chosen = i;
            }
            scale = new Gtk.DropDown.from_strings (scales);
            scale.selected = chosen;
            card.append (settings_labelled_row ("Scale", scale, "Makes everything bigger on this screen"));
        }
        var rotation = new Gtk.DropDown.from_strings (ROTATIONS);
        rotation.selected = screen.transform;
        card.append (settings_labelled_row ("Rotation", rotation));

        Gtk.DropDown? place = null;
        if (screen != main) {
            string[] places = { "Right of " + main.name, "Left of " + main.name, "Above " + main.name, "Below " + main.name };
            if (!comp) places += "The same as " + main.name + " (mirrored)";
            place = new Gtk.DropDown.from_strings (places);
            int mw = main.logical_width (), mh = main.logical_height ();
            place.selected = screen.x >= main.x + mw ? 0 : screen.x + screen.logical_width () <= main.x ? 1
                           : screen.y + screen.logical_height () <= main.y ? 2 : screen.y >= main.y + mh ? 3 : 0;
            card.append (settings_labelled_row ("Position", place));
        }
        Gtk.Switch? primary = null;
        if (!comp && several) {
            primary = new Gtk.Switch ();
            primary.active = screen.primary;
            card.append (device_switch ("Main screen (the taskbar's)", primary));
        }
        var apply = new Gtk.Button.with_label ("Apply");
        apply.add_css_class ("suggested-action");
        apply.halign = Gtk.Align.END;
        apply.clicked.connect (() => {
            int pick = (int) resolution.selected;
            if (pick < 0 || pick >= screen.modes.length) pick = 0;
            string mode = screen.modes.length > 0 ? screen.modes[pick] : screen.mode ();
            int turn = (int) rotation.selected;
            double sc = scale != null ? SCALES[scale.selected] : 1;
            string where = place != null ? PLACES[place.selected] : "";
            apply_screen.begin (screen, main, on.active, mode, sc, turn, where, primary != null && primary.active);
        });
        card.append (apply);
        return card;
    }

    private async void apply_screen (ScreenInfo screen, ScreenInfo main, bool on, string mode, double sc, int turn, string where,
                                     bool primary) {
        if (sample) { status.label = "Example screens: nothing changes."; return; }
        sensitive = false;
        string? why = null;
        try {
            if (comp) why = yield apply_comp (screen, main, on, mode, sc, turn, where);
            else why = yield apply_xrandr (screen, main, on, mode, turn, where, primary);
        } catch (Error error) {
            DBusError.strip_remote_error (error);
            why = error.message;
        }
        if (why != null) {
            sensitive = true;
            yield load ("The screen didn’t take that setting: " + why);
            return;
        }
        bool kept = yield ask_to_keep ();
        string message = kept ? "Kept." : "Went back to how it was.";
        try {
            if (comp) {
                if (kept) yield shell ("SaveDisplayOutputs", null, "()");
                else yield shell ("SetDisplayOutput", new Variant ("(sbiiiiidi)", screen.name, screen.on, screen.width, screen.height,
                                                                   screen.mhz, screen.x, screen.y, screen.scale, screen.transform), "(s)");
            } else if (!kept) yield settings_command (xrandr_args (screen, null, screen.on, screen.mode (), screen.transform, "", screen.primary));
        } catch (Error error) {
            DBusError.strip_remote_error (error);
            message = "Couldn’t go back to the old setting: " + error.message;
        }
        sensitive = true;
        yield load (message);
    }

    private async Variant shell (string method, Variant? args, string reply) throws Error {
        return yield bus.call ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell", method, args,
                               new VariantType (reply), DBusCallFlags.NO_AUTO_START, 10000);
    }

    private async string? apply_comp (ScreenInfo screen, ScreenInfo main, bool on, string mode, double sc, int turn, string where)
        throws Error {
        int w, h, mhz;
        parse_mode (mode, out w, out h, out mhz);
        int x = screen.x, y = screen.y;
        if (screen != main && where != "") {
            int lw = (int) Math.round ((turn % 2 == 1 ? h : w) / sc), lh = (int) Math.round ((turn % 2 == 1 ? w : h) / sc);
            int mw = main.logical_width (), mh = main.logical_height ();
            switch (where) {
            case "left": x = main.x - lw; y = main.y; break;
            case "above": x = main.x; y = main.y - lh; break;
            case "below": x = main.x; y = main.y + mh; break;
            default: x = main.x + mw; y = main.y; break;
            }
        }
        var reply = yield shell ("SetDisplayOutput", new Variant ("(sbiiiiidi)", screen.name, on, w, h, mhz, x, y, sc, turn), "(s)");
        string why = reply.get_child_value (0).get_string ();
        return why == "" ? null : why;
    }

    private string[] xrandr_args (ScreenInfo screen, ScreenInfo? main, bool on, string mode, int turn, string where, bool primary) {
        string[] args = { xrandr, "--output", screen.name };
        if (!on) { args += "--off"; return args; }
        args += "--mode"; args += mode;
        args += "--rotate"; args += XRANDR_ROTATIONS[turn.clamp (0, 3)];
        if (primary) args += "--primary";
        if (main != null && where != "") {
            args += where == "left" ? "--left-of" : where == "above" ? "--above" : where == "below" ? "--below"
                  : where == "mirror" ? "--same-as" : "--right-of";
            args += main.name;
        }
        return args;
    }

    private async string? apply_xrandr (ScreenInfo screen, ScreenInfo main, bool on, string mode, int turn, string where, bool primary)
        throws Error {
        yield settings_command (xrandr_args (screen, screen != main ? main : null, on, mode, turn, where, primary));
        return null;
    }

    // "Keep these display settings?": without an answer in 15 seconds, they're undone.
    private async bool ask_to_keep () {
        var dialog = new Gtk.Window ();
        dialog.title = "Keep these display settings?";
        dialog.modal = true;
        dialog.resizable = false;
        dialog.transient_for = get_root () as Gtk.Window;
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        box.margin_start = 24;
        box.margin_end = 24;
        box.margin_top = 20;
        box.margin_bottom = 20;
        var heading = new Gtk.Label ("Keep these display settings?");
        heading.add_css_class ("heading");
        heading.xalign = 0;
        box.append (heading);
        int left = 15;
        var count = Crimson.muted ("Going back in 15 seconds…");
        count.xalign = 0;
        box.append (count);
        var buttons = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        buttons.halign = Gtk.Align.END;
        var revert = new Gtk.Button.with_label ("Go back");
        var keep = new Gtk.Button.with_label ("Keep");
        keep.add_css_class ("suggested-action");
        buttons.append (revert);
        buttons.append (keep);
        box.append (buttons);
        dialog.child = box;
        bool kept = false;
        bool finished = false;
        uint timer = 0;
        SourceFunc resume = ask_to_keep.callback;
        dialog.close_request.connect (() => {
            if (!finished) {
                finished = true;
                if (timer != 0) { Source.remove (timer); timer = 0; }
                Idle.add (() => { resume (); return Source.REMOVE; });
            }
            return false;
        });
        keep.clicked.connect (() => { kept = true; dialog.close (); });
        revert.clicked.connect (() => dialog.close ());
        timer = Timeout.add_seconds (1, () => {
            left--;
            count.label = "Going back in %d second%s…".printf (left, left == 1 ? "" : "s");
            if (left > 0) return Source.CONTINUE;
            timer = 0;
            dialog.close ();
            return Source.REMOVE;
        });
        dialog.present ();
        keep.grab_focus ();
        yield;
        return kept;
    }
}

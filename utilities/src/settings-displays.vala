// SPDX-License-Identifier: GPL-3.0-or-later
// Displays: each screen's resolution, scale, rotation and place, and whether it's on. The compositor
// (redstar-comp) sets them, through the desktop. A change that isn't kept
// within 15 seconds is undone, so a screen that goes black comes back by itself.

private delegate void SettingsRedraw ();

private class DisplayControls : Gtk.Box {
    private const string[] ROTATIONS = { "Normal", "90°", "180°", "270°" };
    private const double[] SCALES = { 1, 1.25, 1.5, 1.75, 2, 2.5, 3 };
    private const string[] PLACES = { "right", "left", "above", "below", "mirror" };
    private Gtk.Box screens = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
    private Gtk.Box card = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private ScreensPicture picture;
    private Gtk.DropDown? place = null;
    private string chosen = "";
    private Gtk.Label status = Utility.status_line ();
    private DBusConnection? bus;
    private bool sample;
    private bool comp;

    public DisplayControls (DBusConnection? bus, bool sample, bool comp) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        this.bus = bus;
        this.sample = sample;
        this.comp = comp;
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
                           + "Use its display settings, or sign in to Crimson Banner OS at the login screen.";
            return;
        }
        ScreenInfo main = found[0];
        foreach (var s in found) if (comp ? (s.on && s.x == 0 && s.y == 0) : s.primary) { main = s; break; }
        show_screens (found, main);
        status.label = message;
    }

    // The screens as they stand, a key for each when there's more than one, and what the chosen one is set to.
    // (Every list of screens here is owned: valac lends a plain array parameter, and a closure would keep it after it's freed.)
    private void show_screens (owned ScreenInfo[] all, ScreenInfo main) {
        bool there = false;
        foreach (var s in all) if (s.name == chosen) there = true;
        if (!there) chosen = main.name;
        picture = new ScreensPicture ();
        picture.screens = all;
        picture.main_screen = main;
        picture.chosen = chosen;
        picture.update_property (Gtk.AccessibleProperty.LABEL, "The screens as they stand beside each other", -1);
        screens.append (picture);
        Gtk.Box? tray = null;
        string[] ids = {}, names = {};
        foreach (var s in all) {
            ids += s.name;
            names += s.description != "" ? s.description : s.name;
        }
        if (all.length > 1) {
            screens.append (Crimson.muted ("Drag a screen to the side of the main one it stands on, or choose it here and set its position."));
            tray = settings_tray ("Screen to change", names, ids, chosen, (id) => {
                if (id == chosen) return;
                chosen = picture.chosen = id;
                show_card (all, main);
            });
            screens.append (tray);
        }
        card = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        screens.append (card);
        show_card (all, main);
        picture.picked.connect ((name) => {
            int i = 0;
            for (var key = tray != null ? tray.get_first_child () : null; key != null; key = key.get_next_sibling ())
                if (ids[i++] == name) ((Gtk.ToggleButton) key).active = true;
        });
        picture.put.connect ((name, side) => {
            if (name != chosen || place == null) return;
            for (int i = 0; i < PLACES.length; i++) if (PLACES[i] == side) place.selected = i;
        });
    }

    private void show_card (ScreenInfo[] all, ScreenInfo main) {
        clear_rows (card);
        foreach (var s in all) if (s.name == chosen) card.append (screen_card (s, main, all));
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
            string[] modes = {};
            foreach (var m in f[10].split (",")) {
                if (m == "") continue;
                string bare = m.has_suffix ("*") ? m.substring (0, m.length - 1) : m;
                if (m.has_suffix ("*") && s.preferred == "") s.preferred = bare;
                modes += bare;
            }
            s.modes = modes.length > 0 ? modes : new string[] { s.mode () };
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

    private static string mode_label (string m, string preferred) {
        int w, h, mhz;
        parse_mode (m, out w, out h, out mhz);
        string text = "%d × %d".printf (w, h);
        if (mhz > 0) text += " @ %s Hz".printf (("%.2f".printf (mhz / 1000.0)).replace (".00", ""));
        if (m == preferred) text += " (recommended)";
        return text;
    }

    private Gtk.Widget screen_card (ScreenInfo screen, ScreenInfo main, owned ScreenInfo[] all) {
        bool several = all.length > 1;
        var card = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        string name = screen.description != "" ? screen.description : screen.name;
        var on = new Gtk.Switch ();
        on.active = screen.on;
        on.update_property (Gtk.AccessibleProperty.LABEL, "%s on".printf (name), -1);
        if (several) card.append (settings_labelled_row ("Use this screen", on, screen == main ? "The main screen, connected to " + screen.name + "." : "Connected to " + screen.name + "."));

        string[] labels = {};
        uint current = 0;
        string now = screen.on ? screen.mode () : screen.preferred;
        string[] modes = {};
        foreach (var m in screen.modes) modes += m;
        if (now != "" && !(now in modes)) modes += now;      // one set by hand: shown, and kept by Apply
        for (int i = 0; i < modes.length; i++) {
            labels += mode_label (modes[i], screen.preferred);
            if (modes[i] == now) current = i;
        }
        var resolution = new Gtk.DropDown.from_strings (labels);
        resolution.selected = current;
        card.append (settings_labelled_row ("Resolution", resolution));

        Gtk.DropDown? scale = null;
        if (comp) {
            string[] scales = {};
            uint chosen = SCALES.length;
            for (int i = 0; i < SCALES.length; i++) {
                scales += "%d%%".printf ((int) (SCALES[i] * 100));
                if (Math.fabs (SCALES[i] - screen.scale) < 0.01) chosen = i;
            }
            if (chosen == SCALES.length) scales += "%d%%".printf ((int) Math.round (screen.scale * 100));
            scale = new Gtk.DropDown.from_strings (scales);
            scale.selected = chosen;
            card.append (settings_labelled_row ("Scale", scale, "Makes everything on this screen bigger."));
        }
        var rotation = Utility.choice (ROTATIONS, -1);
        rotation.selected = screen.transform;
        card.append (settings_labelled_row ("Rotation", rotation));

        place = null;
        if (screen != main) {
            string beside = main.description != "" ? main.description : main.name;
            string[] places = { "Right of " + beside, "Left of " + beside, "Above " + beside, "Below " + beside };
            if (!comp) places += "The same as " + beside + " (mirrored)";
            place = new Gtk.DropDown.from_strings (places);
            string stands = DisplayArrange.side (screen, main);
            for (int i = 0; i < PLACES.length; i++) if (PLACES[i] == stands) place.selected = i;
            card.append (settings_labelled_row ("Position", place));
        }
        Gtk.Switch? primary = null;
        if (!comp && several) {
            primary = new Gtk.Switch ();
            primary.active = screen.primary;
            card.append (device_switch ("Main screen (the taskbar's)", primary));
        }
        var apply = Crimson.pill ("Apply");
        apply.add_css_class ("accent");
        apply.halign = Gtk.Align.END;
        // what the controls above come to, for the picture and for Apply
        var side = place;
        ScreenInfo[] planned = {};
        SettingsRedraw replan = () => {
            int pick = (int) resolution.selected;
            if (pick < 0 || pick >= modes.length) pick = 0;
            int w, h, mhz;
            parse_mode (modes.length > 0 ? modes[pick] : screen.mode (), out w, out h, out mhz);
            var next = screen.placed ();
            next.on = on.active;
            next.width = w;
            next.height = h;
            next.mhz = mhz;
            next.transform = (int) rotation.selected;
            if (scale != null && scale.selected < SCALES.length) next.scale = SCALES[scale.selected];
            planned = DisplayArrange.plan (all, screen, main, next, side != null ? PLACES[side.selected] : "");
            apply.sensitive = planned.length > 1 || !next.same_as (screen);
            ScreenInfo[] shown = {};
            foreach (var s in all) {
                var now_at = s;
                foreach (var p in planned) if (p.name == s.name) now_at = p;
                now_at.description = s.description;
                shown += now_at;
            }
            picture.screens = shown;
            foreach (var s in shown) if (s.name == main.name) picture.main_screen = s;
            picture.queue_draw ();
        };
        foreach (var drop in new Gtk.DropDown?[] { resolution, scale, rotation, side })
            if (drop != null) drop.notify["selected"].connect (() => replan ());
        on.notify["active"].connect (() => replan ());
        replan ();
        apply.clicked.connect (() => apply_screen.begin (all, planned));
        card.append (apply);
        return card;
    }

    private async void apply_screen (owned ScreenInfo[] all, owned ScreenInfo[] changes) {
        if (sample) { status.label = "Example screens: nothing changes."; return; }
        sensitive = false;
        string? why = null;
        int done = 0;
        foreach (var change in changes) {
            why = yield set_output (change);
            if (why != null) break;
            done++;
        }
        if (why != null) {
            yield put_back (all, changes[0:done]);
            sensitive = true;
            yield load ("The screen didn’t take that setting: " + why);
            return;
        }
        bool kept = yield ask_to_keep ();
        string message = kept ? "Kept." : "Went back to how it was.";
        if (kept) {
            try { yield shell ("SaveDisplayOutputs", null, "()"); }
            catch (Error error) {
                DBusError.strip_remote_error (error);
                message = "Couldn’t keep the setting for the next sign-in: " + error.message;
            }
        } else {
            string? back = yield put_back (all, changes);
            if (back != null) message = "Couldn’t go back to the old setting: " + back;
        }
        sensitive = true;
        yield load (message);
    }

    private async Variant shell (string method, Variant? args, string reply) throws Error {
        return yield bus.call ("org.redstaros.Shell", "/org/redstaros/Shell", "org.redstaros.Shell", method, args,
                               new VariantType (reply), DBusCallFlags.NO_AUTO_START, 10000);
    }

    /// Sets one screen; why it couldn't, or null.
    private async string? set_output (ScreenInfo s) {
        try {
            var reply = yield shell ("SetDisplayOutput", new Variant ("(sbiiiiidi)", s.name, s.on, s.width, s.height, s.mhz, s.x, s.y,
                                                                      s.scale, s.transform), "(s)");
            string why = reply.get_child_value (0).get_string ();
            return why == "" ? null : why;
        } catch (Error error) {
            DBusError.strip_remote_error (error);
            return error.message;
        }
    }

    /// The screens that were changed, as they were; why one couldn't be, or null.
    private async string? put_back (ScreenInfo[] all, ScreenInfo[] changes) {
        string? why = null;
        foreach (var change in changes)
            foreach (var old in all) if (old.name == change.name) why = (yield set_output (old)) ?? why;
        return why;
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
        var revert = Crimson.pill ("Go back");
        var keep = Crimson.pill ("Keep", true);
        buttons.append (revert);
        buttons.append (keep);
        box.append (buttons);
        dialog.child = Crimson.glass_page (dialog, box, null, buttons);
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

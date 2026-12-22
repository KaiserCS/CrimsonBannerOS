// SPDX-License-Identifier: GPL-3.0-or-later
// Clock: a stopwatch with laps, and a countdown timer that sends a notification when it ends.
using Utility;

int main (string[] args) {
    return Utility.run ("org.redstaros.Clock", args, (app, sample) => new ClockWindow (app, sample));
}

class ClockWindow : Gtk.ApplicationWindow {
    // the stopwatch: time run before the last start, and when it started (0: stopped)
    private int64 sw_before;
    private int64 sw_since;
    private int64 last_lap;
    private int laps_count;
    private Gtk.Label sw_label = new Gtk.Label ("00:00.00");
    private Gtk.Button sw_start;
    private Gtk.ListBox laps = new Gtk.ListBox ();
    private Gtk.Stack laps_stack = new Gtk.Stack ();

    // the timer: when it ends while running; what's left while paused
    private int64 timer_end;
    private int64 timer_left;
    private bool timer_running;
    private bool timer_paused;
    private Gtk.Label timer_label = new Gtk.Label ("05:00");
    private Gtk.Button timer_start;
    private Gtk.SpinButton minutes = new Gtk.SpinButton.with_range (0, 999, 1);
    private Gtk.SpinButton seconds = new Gtk.SpinButton.with_range (0, 59, 1);
    private Gtk.Box inputs = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    private uint tick;

    public ClockWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Clock");
        set_default_size (440, 520);
        var b = body ();
        Gtk.Box actions;
        b.append (header ("clock", "Clock", out actions));
        var stack = new Gtk.Stack ();
        stack.vexpand = true;
        var switcher = new Gtk.StackSwitcher ();
        switcher.stack = stack;
        switcher.halign = Gtk.Align.CENTER;
        switcher.add_css_class ("deck-tabs");
        switcher.margin_bottom = 18;
        b.append (switcher);
        b.append (stack);
        stack.add_titled (stopwatch_page (), "stopwatch", "Stopwatch");
        stack.add_titled (timer_page (), "timer", "Timer");
        child = glass_page (this, b);

        tick = Timeout.add (50, () => { update (); return GLib.Source.CONTINUE; });
        close_request.connect (() => { if (tick != 0) { GLib.Source.remove (tick); tick = 0; } return false; });

        if (sample) {
            add_lap (62400000);
            add_lap (125100000);
            sw_before = 187250000;                          // 3:07.25, paused
            sw_start.label = "Resume";
            update ();
        }
    }

    private int64 elapsed () { return sw_before + (sw_since != 0 ? get_monotonic_time () - sw_since : 0); }

    // the deck's raised keys (DESIGN.md, "Deck keys"), in sentence case
    private Gtk.Button key (string text, bool main) {
        var k = new Gtk.Button.with_label (text);
        k.add_css_class ("raised-key");
        k.add_css_class ("clock-key");
        if (main) k.add_css_class ("accent");
        k.width_request = 110;
        return k;
    }

    // a time on the LCD under glass, with its name in the display's small capitals
    private Gtk.Widget readout (string name, Gtk.Label time) {
        var lcd = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        lcd.add_css_class ("lcd");
        lcd.add_css_class ("lcd-glass");
        lcd.add_css_class ("clock-lcd");
        var n = new Gtk.Label (name.up ());
        n.add_css_class ("lcd-label");
        n.xalign = 0;
        time.add_css_class ("lcd-digits");
        time.add_css_class ("huge");
        time.xalign = 0.5f;
        lcd.append (n);
        lcd.append (time);
        return lcd;
    }

    private Gtk.Widget stopwatch_page () {
        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 16);
        page.append (readout ("Stopwatch", sw_label));
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        row.halign = Gtk.Align.CENTER;
        sw_start = key ("Start", true);
        sw_start.clicked.connect (() => {
            if (sw_since != 0) { sw_before = elapsed (); sw_since = 0; sw_start.label = "Resume"; }
            else { sw_since = get_monotonic_time (); sw_start.label = "Pause"; }
        });
        var lap = key ("Lap", false);
        lap.clicked.connect (() => { if (sw_since != 0) add_lap (elapsed ()); });
        var reset = key ("Reset", false);
        reset.clicked.connect (() => {
            sw_before = 0; sw_since = 0; last_lap = 0; laps_count = 0;
            sw_start.label = "Start";
            Gtk.Widget? c;
            while ((c = laps.get_first_child ()) != null) laps.remove (c);
            laps_stack.visible_child_name = "empty";
            update ();
        });
        row.append (sw_start); row.append (lap); row.append (reset);
        page.append (row);
        var k = Crimson.kicker ("Laps");
        k.margin_top = 6;
        page.append (k);
        laps.selection_mode = Gtk.SelectionMode.NONE;
        // the laps print on a till roll, newest at the top
        laps.add_css_class ("till-roll");
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.child = laps;
        laps_stack.add_named (Crimson.empty_state ("alarm-symbolic", "No laps yet", "Press Lap while the stopwatch runs to mark a split."), "empty");
        laps_stack.add_named (scroll, "laps");
        laps_stack.vexpand = true;
        page.append (laps_stack);
        return page;
    }

    private void add_lap (int64 now) {
        laps_count++;
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        row.margin_top = 6; row.margin_bottom = 6; row.margin_start = 8; row.margin_end = 8;
        var n = new Gtk.Label ("Lap %d".printf (laps_count));
        n.add_css_class ("heading");
        n.xalign = 0;
        n.hexpand = true;
        var split = new Gtk.Label (stopwatch_text (now - last_lap));
        split.add_css_class ("numeric");
        var total = Crimson.muted ("total " + stopwatch_text (now));
        total.add_css_class ("numeric");
        total.add_css_class ("caption");
        row.append (n); row.append (split); row.append (total);
        laps.prepend (row);
        last_lap = now;
        laps_stack.visible_child_name = "laps";
    }

    private int64 chosen () { return ((int64) minutes.value * 60 + (int64) seconds.value) * 1000000; }

    private Gtk.Widget timer_page () {
        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 16);
        page.halign = Gtk.Align.CENTER;
        page.append (readout ("Timer", timer_label));
        minutes.value = 5;
        inputs.halign = Gtk.Align.CENTER;
        inputs.append (minutes);
        var ml = Crimson.muted ("min"); ml.valign = Gtk.Align.CENTER;
        inputs.append (ml);
        inputs.append (seconds);
        var sl = Crimson.muted ("sec"); sl.valign = Gtk.Align.CENTER;
        inputs.append (sl);
        minutes.value_changed.connect (() => { if (!timer_running && !timer_paused) update (); });
        seconds.value_changed.connect (() => { if (!timer_running && !timer_paused) update (); });
        page.append (inputs);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        row.halign = Gtk.Align.CENTER;
        timer_start = key ("Start", true);
        timer_start.clicked.connect (() => {
            if (timer_running) {                          // pause
                timer_left = timer_end - get_monotonic_time ();
                timer_running = false; timer_paused = true;
                timer_start.label = "Resume";
                return;
            }
            var left = timer_paused && timer_left > 0 ? timer_left : chosen ();
            if (left <= 0) return;
            timer_end = get_monotonic_time () + left;
            timer_running = true; timer_paused = false;
            timer_start.label = "Pause";
            inputs.sensitive = false;
        });
        var reset = key ("Reset", false);
        reset.clicked.connect (() => {
            timer_running = false; timer_paused = false; timer_left = 0;
            timer_start.label = "Start";
            inputs.sensitive = true;
            update ();
        });
        row.append (timer_start); row.append (reset);
        page.append (row);
        var note = Crimson.muted ("A notification appears when the timer ends. You can minimise this window, but keep it open.");
        note.justify = Gtk.Justification.CENTER;
        note.xalign = 0.5f;
        note.max_width_chars = 44;
        page.append (note);
        return page;
    }

    private void update () {
        sw_label.label = stopwatch_text (elapsed ());
        if (timer_running) {
            var left = timer_end - get_monotonic_time ();
            if (left <= 0) {
                timer_running = false;
                timer_start.label = "Start";
                inputs.sensitive = true;
                timer_label.label = "00:00";
                tell (application, "Timer", "Time is up!");
            } else timer_label.label = timer_text (left);
        } else if (timer_paused) timer_label.label = timer_text (timer_left);
        else timer_label.label = timer_text (chosen ());
    }
}

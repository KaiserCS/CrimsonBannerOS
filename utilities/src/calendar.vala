// SPDX-License-Identifier: GPL-3.0-or-later
// Calendar: a month, the chosen day's events, and adding and deleting them. The events are the shell's
// (~/.config/redstaros/events.json): its calendar flyout shows the next one, and it reminds you when one starts.
// Holidays (holidays.vala) are shown with them unless turned off; they are never saved or reminded of.
using Utility;

int main (string[] args) {
    return Utility.run ("org.redstaros.Calendar", args, (app, sample) => new CalendarWindow (app, sample));
}

class CalendarWindow : Gtk.ApplicationWindow {
    private EventStore store;
    private Gtk.Calendar month = new Gtk.Calendar ();
    private Gtk.Label date_label = new Gtk.Label ("");
    // the tear-off page of a desk block calendar: the month on a band, the day's number, the weekday
    private Gtk.Label page_month = new Gtk.Label ("");
    private Gtk.Label page_day = new Gtk.Label ("");
    private Gtk.Label page_weekday = new Gtk.Label ("");
    private Gtk.ListBox list = new Gtk.ListBox ();
    private Gtk.Stack list_stack = new Gtk.Stack ();
    private Gtk.Entry title_entry = new Gtk.Entry ();
    private Gtk.Entry time_entry = new Gtk.Entry ();
    private Gtk.Button delete_button;
    private Gtk.Label status = status_line ();
    private CalEvent[] shown = {};
    private FileMonitor? monitor;

    public CalendarWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Calendar");
        set_default_size (860, 500);
        if (sample) {
            string dir = Environment.get_tmp_dir ();
            try { dir = DirUtils.make_tmp ("calendar-sample-XXXXXX"); } catch (Error e) { }
            store = new EventStore (Path.build_filename (dir, "events.json"));
            var today = date_key (new DateTime.now_local ());
            store.add (today, "09:30", "Committee meeting");
            store.add (today, "", "Pay the co-op's rent");
            store.add (today, "14:00", "Library: return the atlas");
            store.add (date_key (new DateTime.now_local ().add_days (3)), "18:00", "Choir rehearsal");
        } else store = new EventStore ();

        var b = body ();
        Gtk.Box actions;
        b.append (header ("calendar", "Calendar", out actions));
        var today = new Gtk.Button.with_label ("Today");
        today.add_css_class ("raised-key");
        today.add_css_class ("cal-key");
        today.tooltip_text = "Go to today";
        today.clicked.connect (() => { month.select_day (new DateTime.now_local ()); });
        actions.append (today);
        var holidays = new Gtk.CheckButton.with_label ("Holidays");
        holidays.tooltip_text = "Show the U.S. federal holidays and workers' days";
        holidays.active = store.holidays;
        holidays.toggled.connect (() => { store.set_holidays (holidays.active); refresh (); });
        actions.prepend (holidays);

        var cols = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 18);
        cols.vexpand = true;
        // a desk calendar (DESIGN.md, "Deck keys"): the month on a paper pad under a ringed binding
        var left = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        left.add_css_class ("desk-calendar");
        left.valign = Gtk.Align.START;
        var binding = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        binding.add_css_class ("desk-calendar-binding");
        left.append (binding);
        left.append (month);
        cols.append (left);

        var right = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        right.hexpand = true;
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 16);
        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        page.add_css_class ("day-page");
        page.overflow = Gtk.Overflow.HIDDEN;
        page.valign = Gtk.Align.START;
        page_month.add_css_class ("day-page-month");
        page_day.add_css_class ("day-page-number");
        page_weekday.add_css_class ("day-page-weekday");
        page.append (page_month); page.append (page_day); page.append (page_weekday);
        top.append (page);
        date_label.add_css_class ("h1");
        date_label.xalign = 0;
        date_label.wrap = true;
        date_label.hexpand = true;
        date_label.valign = Gtk.Align.CENTER;
        top.append (date_label);
        right.append (top);
        list.selection_mode = Gtk.SelectionMode.SINGLE;
        // the day's events on a ruled agenda page, under a red margin
        list.add_css_class ("agenda-page");
        list.vexpand = true;
        list.row_selected.connect ((r) => {
            delete_button.sensitive = r != null && r.get_index () < shown.length && !shown[r.get_index ()].holiday;
        });
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.child = list;
        list_stack.add_named (scroll, "list");
        list_stack.add_named (Crimson.empty_state ("x-office-calendar-symbolic", "Nothing on this day",
            "Type a title below, with a time if it has one, and press Add."), "empty");
        list_stack.vexpand = true;
        var paper = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        paper.add_css_class ("agenda-paper");
        paper.vexpand = true;
        paper.overflow = Gtk.Overflow.HIDDEN;
        paper.append (list_stack);
        right.append (paper);

        var add_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        title_entry.placeholder_text = "New event";
        title_entry.hexpand = true;
        title_entry.activate.connect (add);
        time_entry.placeholder_text = "14:30";
        time_entry.tooltip_text = "Time (optional), as hours:minutes";
        time_entry.width_chars = 6;
        time_entry.activate.connect (add);
        var add_button = new Gtk.Button.with_label ("Add");
        add_button.add_css_class ("raised-key");
        add_button.add_css_class ("accent");
        add_button.add_css_class ("cal-key");
        add_button.clicked.connect (add);
        add_row.append (title_entry); add_row.append (time_entry); add_row.append (add_button);
        right.append (add_row);

        var bottom = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        status.add_css_class ("danger-text");
        status.hexpand = true;
        bottom.append (status);
        delete_button = new Gtk.Button ();
        var del_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        del_row.append (new Gtk.Image.from_icon_name ("user-trash-symbolic"));
        del_row.append (new Gtk.Label ("Delete event"));
        delete_button.child = del_row;
        delete_button.add_css_class ("flat");
        delete_button.sensitive = false;
        delete_button.clicked.connect (remove_selected);
        bottom.append (delete_button);
        right.append (bottom);
        cols.append (right);
        b.append (cols);
        child = glass_page (this, b);

        month.day_selected.connect (refresh);
        month.next_month.connect (mark);
        month.prev_month.connect (mark);
        month.next_year.connect (mark);
        month.prev_year.connect (mark);
        // the shell changes the file too (reminders shown); and another Calendar might
        try {
            monitor = File.new_for_path (store.file).monitor_file (FileMonitorFlags.NONE);
            monitor.changed.connect ((f, o, e) => { if (e == FileMonitorEvent.CHANGES_DONE_HINT || e == FileMonitorEvent.CREATED) { store.load (); refresh (); } });
        } catch (Error e) { }
        refresh ();
    }

    private DateTime selected () { return month.get_date (); }

    private void mark () {
        month.clear_marks ();
        var d = selected ();
        foreach (var day in store.busy_days (d.get_year (), d.get_month ())) month.mark_day ((uint) day);
    }

    private void refresh () {
        var d = selected ();
        date_label.label = Panels.long_date (d, true);
        page_month.label = d.format ("%B").up ();
        page_day.label = d.get_day_of_month ().to_string ();
        page_weekday.label = d.format ("%A");
        shown = store.on (date_key (d));
        Gtk.Widget? c;
        while ((c = list.get_first_child ()) != null) list.remove (c);
        foreach (var e in shown) {
            var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
            r.margin_start = 8; r.margin_end = 8;
            r.valign = Gtk.Align.CENTER;
            var t = new Gtk.Label (e.time.length > 0 ? e.time : e.holiday ? "Holiday" : "All day");
            t.add_css_class (e.time.length > 0 ? "heading" : "caption");
            t.width_request = 52;
            t.xalign = 0;
            var n = new Gtk.Label (e.title);
            n.xalign = 0;
            n.hexpand = true;
            n.ellipsize = Pango.EllipsizeMode.END;
            r.append (t); r.append (n);
            list.append (r);
        }
        list_stack.visible_child_name = shown.length == 0 ? "empty" : "list";
        delete_button.sensitive = false;
        mark ();
    }

    private void add () {
        var name = title_entry.text.strip ();
        if (name.length == 0) { status.label = "Enter a title."; return; }
        var time = parse_time (time_entry.text);
        if (time == null) { status.label = "The time should look like 14:30."; return; }
        store.add (date_key (selected ()), time, name);
        title_entry.text = "";
        time_entry.text = "";
        status.label = "";
        refresh ();
        title_entry.grab_focus ();
    }

    private void remove_selected () {
        var r = list.get_selected_row ();
        if (r == null || r.get_index () >= shown.length) return;
        store.remove (shown[r.get_index ()].id);
        refresh ();
    }
}

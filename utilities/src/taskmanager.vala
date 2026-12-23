// SPDX-License-Identifier: GPL-3.0-or-later
// Task Manager: the running programs with their processor, memory and graphics memory use, refreshed every two
// seconds; the processor, the memory, the graphics card's memory where its driver tells it, and how long the computer
// has been on; ending a program (asked first; the desktop's own programs can't be ended here); and, on a page of its
// own, what the computer is made of (specificationspage.vala).
using Utility;

int main (string[] args) {
    return Utility.run ("org.redstaros.TaskManager", args, (app, sample) => new TaskWindow (app, sample));
}

class TaskWindow : Gtk.ApplicationWindow, LocationOpener {
    private Gtk.Stack stack = new Gtk.Stack ();
    private Gtk.Label cpu_label = new Gtk.Label ("--");
    private Gtk.Label mem_label = new Gtk.Label ("--");
    private Gtk.Label up_label = new Gtk.Label ("--");
    private Gtk.Label vram_label = new Gtk.Label ("--");
    // an instrument panel (DESIGN.md, "Deck keys"): dials for the processor and both kinds of memory, each with its figure
    // under glass, and how long the computer has been on as a readout
    private Gauge cpu_gauge = new Gauge ("CPU");
    private Gauge mem_gauge = new Gauge ("MEMORY");
    private Gauge vram_gauge = new Gauge ("VRAM");
    private bool has_vram;
    private Gtk.SearchEntry filter = new Gtk.SearchEntry ();
    private Gtk.DropDown sort = choice ({ "Memory", "CPU", "Name" }, 130);
    private Gtk.ListBox list = new Gtk.ListBox ();
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();
    private Gtk.Button end;
    private Gtk.Label status = status_line ();
    private GenericArray<Proc> shown = new GenericArray<Proc> ();
    private HashTable<int, uint64?> before = new HashTable<int, uint64?> (direct_hash, direct_equal);
    private uint64 cpu_busy;
    private uint64 cpu_total;
    private int selected_pid = -1;
    private bool sample;
    private uint timer;

    public TaskWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Task Manager");
        set_default_size (680, 720);
        this.sample = sample;
        int64 used, whole;
        has_vram = sample || read_vram (out used, out whole);
        // a fourth dial, a fourth column and one more way to sort, only with a card that says what it holds
        if (has_vram) {
            set_default_size (900, 720);
            ((Gtk.StringList) sort.model).append ("VRAM");
        }
        var b = body ();
        Gtk.Box actions;
        b.append (header ("taskmgr", "Task Manager", out actions));
        var switcher = new Gtk.StackSwitcher ();
        switcher.stack = stack;
        switcher.halign = Gtk.Align.CENTER;
        switcher.add_css_class ("deck-tabs");
        switcher.margin_bottom = 14;
        b.append (switcher);
        stack.vexpand = true;
        stack.add_titled (programs_page (), "programs", "Programs");
        stack.add_titled (new SpecificationsPage (sample), "specifications", "Specifications");
        b.append (stack);
        child = glass_page (this, b);
        focus_widget = filter;                             // type to find a program, as it opens

        refresh ();
        timer = Timeout.add_seconds (2, () => { refresh (); return GLib.Source.CONTINUE; });
        close_request.connect (() => { if (timer != 0) { GLib.Source.remove (timer); timer = 0; } return false; });
    }

    /// "crimson-task-manager:specifications" opens at that page.
    public void open_location (File location) {
        if (location.get_uri ().down ().has_suffix (":specifications")) stack.visible_child_name = "specifications";
    }

    private Gtk.Box programs_page () {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);

        var cards = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        cards.homogeneous = true;
        cards.append (card ("Processor", cpu_label, cpu_gauge));
        cards.append (card ("Memory", mem_label, mem_gauge));
        if (has_vram) cards.append (card ("Graphics memory", vram_label, vram_gauge));
        cards.append (card ("On for", up_label, null));
        b.append (cards);

        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        row.margin_top = 12; row.margin_bottom = 8;
        filter.placeholder_text = "Filter programs";
        filter.hexpand = true;
        filter.search_changed.connect (fill);
        sort.tooltip_text = "Sort by";
        sort.notify["selected"].connect (fill);
        end = new Gtk.Button.with_label ("End task");
        end.add_css_class ("raised-key");
        end.add_css_class ("accent");
        end.add_css_class ("tm-key");
        end.sensitive = false;
        end.clicked.connect (end_selected);
        row.append (filter); row.append (sort); row.append (end);
        b.append (row);

        list.selection_mode = Gtk.SelectionMode.SINGLE;
        // the programs print on a till roll
        list.add_css_class ("till-roll");
        list.row_selected.connect ((r) => {
            selected_pid = r != null && r.get_index () < shown.length ? shown[r.get_index ()].pid : -1;
            end.sensitive = r != null;
        });
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.child = list;
        scroll.vexpand = true;
        var panel = Crimson.panel (Gtk.Orientation.VERTICAL, 4);
        panel.vexpand = true;
        panel.margin_top = 4;
        // the columns' names, lined up with the rows below (a row's own padding on either side)
        var heads = row_widget ("Name", "PID", "CPU", "Memory", "VRAM", true);
        heads.margin_start = 14; heads.margin_end = 15;
        panel.append (heads);
        panel.append (scroll);
        b.append (panel);
        status.margin_top = 8;
        b.append (status);
        return b;
    }

    private Gtk.Box card (string title, Gtk.Label value, Gauge? gauge) {
        var c = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        c.add_css_class ("instrument");
        c.append (Crimson.kicker (title));
        var lcd = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        lcd.add_css_class ("lcd");
        lcd.add_css_class ("lcd-glass");
        lcd.add_css_class ("instrument-lcd");
        value.add_css_class ("lcd-digits");
        value.xalign = 1;
        value.ellipsize = Pango.EllipsizeMode.END;         // in a narrow window what is used stays
        lcd.append (value);
        if (gauge != null) {
            c.append (gauge);
            c.append (lcd);
        } else {
            // no dial for time: the readout stands in the middle of the space a dial and its figure take
            var middle = new Gtk.CenterBox ();
            middle.orientation = Gtk.Orientation.VERTICAL;
            middle.height_request = 120 + 8 + 34;
            middle.center_widget = lcd;
            c.append (middle);
        }
        return c;
    }

    private Gtk.Box row_widget (string name, string pid, string cpu, string mem, string vram, bool heading = false) {
        var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        var n = new Gtk.Label (name);
        n.xalign = 0;
        n.hexpand = true;
        n.ellipsize = Pango.EllipsizeMode.END;
        r.append (n);
        string[] texts = { pid, cpu, mem, vram };
        int[] widths = { 70, 76, 100, 100 };
        for (int i = 0; i < (has_vram ? 4 : 3); i++) {
            var l = new Gtk.Label (texts[i]);
            l.xalign = 1;
            l.width_request = widths[i];
            if (i == 0 && !heading) l.add_css_class ("muted");
            l.add_css_class ("numeric");
            r.append (l);
        }
        if (heading) { r.add_css_class ("caption"); r.margin_top = 2; }
        else { r.margin_top = 3; r.margin_bottom = 3; }
        return r;
    }

    // ── reading ──

    private GenericArray<Proc> all = new GenericArray<Proc> ();

    private void refresh () {
        if (sample) { fill_sample (); return; }
        // the processor as a whole: its busy share since the last look
        uint64 busy = 0, total = 0;
        try {
            string stat;
            FileUtils.get_contents ("/proc/stat", out stat);
            parse_cpu_line (stat.split ("\n")[0], out busy, out total);
        } catch (Error e) { }
        uint64 d_total = total > cpu_total ? total - cpu_total : 0;
        if (cpu_total > 0 && d_total > 0) {
            double share = (double) (busy - cpu_busy) / d_total;
            cpu_label.label = "%d %%".printf ((int) Math.round (100.0 * share));
            cpu_gauge.fraction = share;
        }
        all = read_processes ();
        var seen = new HashTable<int, uint64?> (direct_hash, direct_equal);
        foreach (var p in all) {
            uint64? was = before.lookup (p.pid);
            if (was != null && cpu_total > 0 && d_total > 0) {
                uint64 old = (uint64) was;
                if (p.ticks >= old) p.cpu = 100.0 * (p.ticks - old) / d_total;
            }
            seen.insert (p.pid, p.ticks);
            if (has_vram) p.vram = process_vram (p.pid);
        }
        before = seen;
        cpu_busy = busy;
        cpu_total = total;
        try {
            string mem, up;
            FileUtils.get_contents ("/proc/meminfo", out mem);
            int64 used, whole;
            if (parse_meminfo (mem, out used, out whole)) {
                mem_label.label = memory_text (used, whole);
                mem_gauge.fraction = whole > 0 ? (double) used / whole : 0;
            }
            if (has_vram && read_vram (out used, out whole)) {
                vram_label.label = memory_text (used, whole);
                vram_gauge.fraction = (double) used / whole;
            }
            FileUtils.get_contents ("/proc/uptime", out up);
            up_label.label = uptime_text (double.parse (up.split (" ")[0]));
        } catch (Error e) { }
        fill ();
    }

    private void fill_sample () {
        cpu_label.label = "12 %";
        cpu_gauge.fraction = 0.12;
        mem_label.label = "5.8 / 15.5 GB";
        mem_gauge.fraction = 5.8 / 15.5;
        vram_label.label = "6.7 / 8 GB";
        vram_gauge.fraction = 6.7 / 8.0;
        up_label.label = "3h 41m";
        all = new GenericArray<Proc> ();
        string[] names = { "crimson-online", "crimson-shell", "redstar-comp", "crimson-atlas", "Xwayland", "pipewire", "crimson-notes", "wireplumber", "systemd", "dbus-broker" };
        int64[] mb = { 812, 640, 188, 156, 92, 31, 48, 22, 18, 6 };
        double[] cpu = { 6.4, 2.1, 1.8, 0.9, 0.4, 0.3, 0.1, 0.1, 0, 0 };
        int64[] vram = { 214, 96, 310, 41, 12, 0, 0, 0, 0, 0 };
        for (int i = 0; i < names.length; i++) {
            var p = new Proc ();
            p.pid = 1000 + i * 137; p.name = names[i]; p.bytes = mb[i] << 20; p.vram = vram[i] << 20; p.cpu = cpu[i];
            all.add (p);
        }
        fill ();
    }

    private void fill () {
        var q = filter.text.strip ().casefold ();
        shown = new GenericArray<Proc> ();
        foreach (var p in all) if (q.length == 0 || p.name.casefold ().contains (q)) shown.add (p);
        switch (sort.selected) {
        case 1: shown.sort ((a, b) => a.cpu < b.cpu ? 1 : a.cpu > b.cpu ? -1 : a.pid - b.pid); break;
        case 3: shown.sort ((a, b) => a.vram < b.vram ? 1 : a.vram > b.vram ? -1 : a.pid - b.pid); break;
        case 2: shown.sort ((a, b) => { int c = a.name.casefold ().collate (b.name.casefold ()); return c != 0 ? c : a.pid - b.pid; }); break;
        default: shown.sort ((a, b) => a.bytes < b.bytes ? 1 : a.bytes > b.bytes ? -1 : a.pid - b.pid); break;
        }
        // the list again, where it was scrolled to, with the same program chosen
        double at = scroll.vadjustment.value;
        int keep = selected_pid;
        Gtk.Widget? c;
        while ((c = list.get_first_child ()) != null) list.remove (c);
        Gtk.ListBoxRow? chosen = null;
        for (int i = 0; i < shown.length; i++) {
            var p = shown[i];
            list.append (row_widget (p.name, p.pid.to_string (), percent (p.cpu), process_memory (p.bytes), process_memory (p.vram)));
            if (p.pid == keep) chosen = list.get_row_at_index (i);
        }
        if (chosen != null) list.select_row (chosen);
        else { selected_pid = -1; end.sensitive = false; }
        Idle.add (() => { scroll.vadjustment.value = at; return GLib.Source.REMOVE; });
    }

    // ── ending a program ──

    private void end_selected () {
        Proc? p = null;
        foreach (var x in shown) if (x.pid == selected_pid) p = x;
        if (p == null) return;
        if (is_desktop (p.name) || p.pid == (int) Posix.getpid ()) {
            status.label = "%s is part of the Crimson Banner desktop. To close it, sign out or shut down.".printf (p.name);
            return;
        }
        var pid = p.pid;
        var name = p.name;
        Crimson.ask.begin (this, "End “%s” (PID %d)?".printf (name, pid), "Anything not saved in it will be lost.", { "Cancel", "End task" }, 0, 1, true, (o, r) => {
            if (Crimson.ask.end (r) != 1) return;
            if (Posix.kill (pid, 15) != 0) {                   // SIGTERM: asked to end
                status.label = "Couldn't end %s: %s".printf (name, GLib.strerror (GLib.errno));
                return;
            }
            status.label = "Ended %s.".printf (name);
            // asked to end; if it hasn't after three seconds, it's stopped
            Timeout.add_seconds (3, () => {
                if (FileUtils.test ("/proc/%d".printf (pid), FileTest.EXISTS)) Posix.kill (pid, 9);           // SIGKILL
                refresh ();
                return GLib.Source.REMOVE;
            });
            refresh ();
        });
    }
}

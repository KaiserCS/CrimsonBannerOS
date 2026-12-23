// SPDX-License-Identifier: GPL-3.0-or-later
// Task Manager's Specifications page: a panel for each part of the computer with its picture, and a key that copies it all as text.
namespace Utility {

internal class SpecificationsPage : Gtk.Box {
    private Gtk.Box sections = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.Label status = status_line ();
    private GenericArray<Spec> all = new GenericArray<Spec> ();
    private bool sample;

    public SpecificationsPage (bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 8);
        this.sample = sample;
        // room for the panels' edges and shadows, which scrolling would cut off
        sections.margin_top = 2; sections.margin_bottom = 4; sections.margin_start = 2; sections.margin_end = 2;
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.child = sections;
        append (scroll);
        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var note = Crimson.muted ("Serial numbers and network addresses are left out.");
        note.xalign = 0;
        note.hexpand = true;
        note.wrap = true;
        foot.append (note);
        var copy = raised_key ("Copy all", true);
        copy.valign = Gtk.Align.CENTER;
        copy.clicked.connect (() => {
            get_clipboard ().set_text (specifications_text (all));
            status.label = "Specifications copied.";
        });
        foot.append (copy);
        append (foot);
        append (status);
        // read when it's looked at: a drive or a screen may have come or gone since
        map.connect (() => {
            fill ();
            // coming here puts the keyboard on the first value, and GTK selects its words; keep the place, not the marking
            Idle.add (() => {
                var on = get_root () != null ? get_root ().get_focus () as Gtk.Label : null;
                if (on != null && on.is_ancestor (sections)) on.select_region (0, 0);
                return GLib.Source.REMOVE;
            });
        });
    }

    private void fill () {
        status.label = "";
        all = sample ? sample_specifications () : read_specifications ();
        if (!sample) add_screens ();
        Gtk.Widget? old;
        while ((old = sections.get_first_child ()) != null) sections.remove (old);
        string section = "";
        Gtk.Grid? grid = null;
        int row = 0;
        foreach (var s in all) {
            if (s.section != section) {
                section = s.section;
                var panel = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
                grid = new Gtk.Grid ();
                grid.column_spacing = 18;
                grid.row_spacing = 6;
                var facts = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
                facts.hexpand = true;
                facts.append (Crimson.kicker (section));
                facts.append (grid);
                // a grid, since a box across would make the panel as tall as its values wrapped to a letter a line
                var across = new Gtk.Grid ();
                across.column_spacing = 18;
                across.attach (facts, 0, 0);
                // Storage has Disks' picture, and the rest their own. The words beside it say what it is
                var part = new Gtk.Image.from_paintable (picture (section == "Storage" ? "disks" : "parts/" + section.down ()));
                part.pixel_size = 64;
                part.valign = Gtk.Align.CENTER;
                part.accessible_role = Gtk.AccessibleRole.PRESENTATION;
                across.attach (part, 1, 0);
                panel.append (across);
                sections.append (panel);
                row = 0;
            }
            var name = Crimson.muted (s.name);
            name.xalign = 0;
            name.yalign = 0;
            name.width_request = 110;
            var value = new Gtk.Label (s.value);
            value.xalign = 0;
            value.hexpand = true;
            value.wrap = true;
            value.wrap_mode = Pango.WrapMode.WORD_CHAR;
            value.selectable = true;
            value.update_relation (Gtk.AccessibleRelation.LABELLED_BY, name, null, -1);
            grid.attach (name, 0, row);
            grid.attach (value, 1, row);
            row++;
        }
    }

    // the screens, after the graphics cards that drive them
    private void add_screens () {
        int at = 0;
        for (int i = 0; i < all.length; i++) if (all[i].section != "Storage" && all[i].section != "System") at = i + 1;
        var monitors = get_display ().get_monitors ();
        for (uint i = 0; i < monitors.get_n_items (); i++) {
            var m = (Gdk.Monitor) monitors.get_item (i);
            var name = "%s %s".printf (m.manufacturer ?? "", m.model ?? "").strip ();
            var size = "%d × %d".printf ((int) Math.round (m.geometry.width * m.scale), (int) Math.round (m.geometry.height * m.scale));
            if (m.refresh_rate > 0) size += " at %d Hz".printf ((int) Math.round (m.refresh_rate / 1000.0));
            all.insert (at++, new Spec ("Graphics", i == 0 ? "Screen" : "Screen %u".printf (i + 1), name != "" ? name + " · " + size : size));
        }
    }

    private GenericArray<Spec> sample_specifications () {
        string[,] rows = {
            { "Computer", "Motherboard", "Example Boards B650 Workshop" }, { "Computer", "Firmware", "2.10 (03/14/2026)" },
            { "Processor", "Model", "AMD Ryzen 5 7600 6-Core Processor" }, { "Processor", "Cores", "6 cores, 12 threads" }, { "Processor", "Top speed", "5.2 GHz" },
            { "Memory", "Usable", "15.5 GB" }, { "Memory", "Swap", "8 GB" },
            { "Graphics", "Card", "AMD Radeon RX 7600 · 8 GB · amdgpu driver" }, { "Graphics", "Screen", "2560 × 1440 at 144 Hz" },
            { "Storage", "Drive", "Example NVMe 1TB · 1 TB · NVMe solid-state" }, { "Storage", "Drive 2", "Example HDD · 4 TB · hard disk" },
            { "System", "Version", "Crimson Banner OS" }, { "System", "Kernel", "Linux 6.18.2-arch1-1" } };
        var list = new GenericArray<Spec> ();
        for (int i = 0; i < rows.length[0]; i++) list.add (new Spec (rows[i, 0], rows[i, 1], rows[i, 2]));
        return list;
    }
}
}

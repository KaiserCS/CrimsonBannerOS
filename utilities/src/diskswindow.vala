// SPDX-License-Identifier: GPL-3.0-or-later
// Disks: the computer's drives and their partitions, as a bar in proportion; opening and closing a partition,
// formatting a partition or a whole drive, and ejecting (disks.vala, through UDisks2). The drives the computer runs
// from can't be formatted from here. The list follows drives being plugged in and out.
using Utility;

int main (string[] args) {
    return Utility.run ("org.redstaros.Disks", args, (app, sample) => new DisksWindow (app, sample));
}

class DisksWindow : Gtk.ApplicationWindow {
    private const string[] PART_COLOURS = { "#C8102E", "#2B6CB0", "#2F855A", "#D69E2E", "#6B46C1", "#2C7A7B" };
    private GenericArray<Disk> disks = new GenericArray<Disk> ();
    private Gtk.ListBox drives = new Gtk.ListBox ();
    private Gtk.Box detail = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
    private Gtk.Label status = status_line ();
    private DiskPart? part;
    private string? chosen_path;
    private bool sample;
    private bool busy;
    private uint reload_soon;
    private uint subscription;
    private DBusConnection? system_bus;

    public DisksWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Disks");
        set_default_size (900, 600);
        this.sample = sample;
        var b = body ();
        Gtk.Box actions;
        b.append (header ("disks", "Disks", out actions));
        var refresh = key ("Refresh");
        refresh.tooltip_text = "Look for drives again";
        refresh.clicked.connect (() => reload.begin ());
        actions.append (refresh);

        var cols = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 18);
        cols.vexpand = true;
        var left = Crimson.panel ();
        left.width_request = 270;
        drives.add_css_class ("navigation-sidebar");
        drives.selection_mode = Gtk.SelectionMode.SINGLE;
        drives.row_selected.connect ((r) => {
            if (r == null || r.get_index () >= disks.length) return;
            var d = disks[r.get_index ()];
            if (d.path != chosen_path) part = null;
            chosen_path = d.path;
            show_disk ();
        });
        var ls = new Gtk.ScrolledWindow ();
        ls.hscrollbar_policy = Gtk.PolicyType.NEVER;
        ls.vexpand = true;
        ls.child = drives;
        left.append (ls);
        cols.append (left);
        var rs = new Gtk.ScrolledWindow ();
        rs.hscrollbar_policy = Gtk.PolicyType.NEVER;
        rs.hexpand = true;
        rs.child = detail;
        cols.append (rs);
        b.append (cols);
        child = glass_page (this, b);

        detail.append (Crimson.empty_state ("drive-harddisk-symbolic", "Looking for drives…", "Drives and USB sticks are listed on the left as soon as they're found."));
        if (sample) { fill_sample (); return; }
        watch ();
        reload.begin ();
        close_request.connect (() => {
            if (system_bus != null && subscription != 0) system_bus.signal_unsubscribe (subscription);
            if (reload_soon != 0) GLib.Source.remove (reload_soon);
            return false;
        });
    }

    /// Anything UDisks2 says (a drive plugged in, a partition opened elsewhere): the list again, once things settle.
    private void watch () {
        Bus.get.begin (BusType.SYSTEM, null, (o, r) => {
            try {
                system_bus = Bus.get.end (r);
                subscription = system_bus.signal_subscribe (UDISKS, null, null, null, null, DBusSignalFlags.NONE, (c, sender, obj, ifn, sig, args) => {
                    if (reload_soon != 0) GLib.Source.remove (reload_soon);
                    reload_soon = Timeout.add (600, () => { reload_soon = 0; if (!busy) reload.begin (); return GLib.Source.REMOVE; });
                });
            } catch (Error e) { }
        });
    }

    private async void reload () {
        try { disks = yield list_disks (); }
        catch (Error e) {
            disks = new GenericArray<Disk> ();
            fill_list ();
            clear_detail ();
            detail.append (Crimson.empty_state ("drive-harddisk-symbolic", "Disks can't see the drives",
                "Disks needs udisks2. Install it from Software (or with 'sudo pacman -S udisks2'), then press Refresh. (%s)".printf (e.message)));
            return;
        }
        fill_list ();
    }

    private void fill_list () {
        Gtk.Widget? c;
        while ((c = drives.get_first_child ()) != null) drives.remove (c);
        Gtk.ListBoxRow? select = null;
        for (int i = 0; i < disks.length; i++) {
            var d = disks[i];
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            row.margin_top = 6; row.margin_bottom = 6; row.margin_start = 4; row.margin_end = 4;
            var icon = new Gtk.Image.from_icon_name (d.removable ? "drive-removable-media-symbolic" : "drive-harddisk-symbolic");
            icon.pixel_size = 22;
            row.append (icon);
            var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
            var n = new Gtk.Label (d.name);
            n.add_css_class ("heading");
            n.xalign = 0;
            n.ellipsize = Pango.EllipsizeMode.END;
            words.append (n);
            var s = new Gtk.Label ("%s, %s".printf (drive_size (d.size), d.device));
            s.add_css_class ("caption");
            s.xalign = 0;
            words.append (s);
            row.append (words);
            drives.append (row);
            if (d.path == chosen_path || (select == null && i == 0)) select = drives.get_row_at_index (i);
        }
        if (select != null) { drives.select_row (select); show_disk (); }
        else {
            clear_detail ();
            detail.append (Crimson.empty_state ("drive-removable-media-symbolic", "No drives found",
                "Plug in a USB stick or a disk; it appears here by itself. Press Refresh if it doesn't."));
        }
    }

    private void clear_detail () {
        Gtk.Widget? c;
        while ((c = detail.get_first_child ()) != null) detail.remove (c);
    }

    private Disk? selected_disk () {
        foreach (var d in disks) if (d.path == chosen_path) return d;
        return null;
    }

    // ── the drive ──

    private void show_disk () {
        clear_detail ();
        var d = selected_disk ();
        if (d == null) return;
        // the drive's name and details, and its size on a readout under glass (DESIGN.md, "Deck keys")
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        words.hexpand = true;
        words.valign = Gtk.Align.CENTER;
        var title = new Gtk.Label (d.name);
        title.add_css_class ("h1");
        title.xalign = 0;
        title.wrap = true;
        words.append (title);
        var info = Crimson.muted ("%s · %s".printf (drive_size (d.size), d.device) + (d.removable ? " · removable" : "")
                                  + (d.in_use_by_system ? " · the computer runs from this drive" : ""));
        info.add_css_class ("caption");
        info.xalign = 0;
        info.wrap = true;
        words.append (info);
        head.append (words);
        head.append (readout ("Size", drive_size (d.size)));
        detail.append (head);
        if (part == null && d.parts.length > 0) part = d.parts[0];
        if (part != null) {
            bool still = false;
            foreach (var p in d.parts) if (p.block == part.block) { part = p; still = true; }
            if (!still) part = d.parts.length > 0 ? d.parts[0] : null;
        }
        // the partitions' bar, sunk into the window like a keypad's tray
        var tray = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        tray.add_css_class ("key-tray");
        tray.append (bar (d));
        detail.append (tray);

        if (part != null) {
            var sel = part;
            var t = new Gtk.Label (sel.label.length > 0 ? sel.label : "Partition %d".printf (sel.number));
            t.add_css_class ("h2");
            t.xalign = 0;
            t.margin_top = 6;
            detail.append (t);
            string space = "";
            double full = -1;
            uint64 free_bytes = 0;
            if (sel.mount_point != null) {
                try {
                    var fi = File.new_for_path (sel.mount_point).query_filesystem_info ("filesystem::free,filesystem::size");
                    free_bytes = fi.get_attribute_uint64 ("filesystem::free");
                    var whole = fi.get_attribute_uint64 ("filesystem::size");
                    space = " · %s free of %s".printf (drive_size (free_bytes), drive_size (whole));
                    if (whole > 0) full = 1.0 - (double) free_bytes / whole;
                } catch (Error e) { }
            }
            string where = "";
            if (sel.swap) where = " · swap";
            else if (sel.mount_point != null) where = " · open at " + sel.mount_point + space;
            else if (sel.has_filesystem) where = " · not open";
            var pi = Crimson.muted ("%s · %s · %s".printf (sel.device, sel.fs_type.length > 0 ? sel.fs_type : "no filesystem", drive_size (sel.size)) + where);
            pi.add_css_class ("caption");
            detail.append (pi);
            // an open partition: how full it is on a dial, with what's free under glass
            if (full >= 0) {
                var meter = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);
                meter.add_css_class ("instrument");
                var dial = new Gauge ("FULL", 96);
                dial.fraction = full;
                dial.warn_from = 0.9;
                meter.append (dial);
                var free_lcd = readout ("Free", drive_size (free_bytes));
                free_lcd.valign = Gtk.Align.CENTER;
                meter.append (free_lcd);
                detail.append (meter);
            }
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            if (sel.has_filesystem && sel.mount_point == null)
                row.append (act ("Open", true, () => open_part.begin (sel)));
            if (sel.mount_point != null) {
                row.append (act ("Show in Files", true, () => show_folder (this, sel.mount_point)));
                row.append (act ("Unmount", !sel.in_use_by_system, () => unmount_part.begin (sel)));
            }
            row.append (act ("Format partition…", !sel.in_use_by_system && !(d.in_use_by_system && !d.removable), () => ask_format (d, sel)));
            detail.append (row);
        }

        var k = Crimson.kicker ("Drive");
        k.margin_top = 8;
        detail.append (k);
        var drive_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        drive_row.append (act ("Format the whole drive…", !d.in_use_by_system, () => ask_format (d, null)));
        if (d.removable) drive_row.append (act ("Eject", true, () => eject_disk.begin (d)));
        detail.append (drive_row);
        detail.append (status);
    }

    private delegate void Act ();

    // the deck's raised keys, in sentence case
    private static Gtk.Button key (string text) {
        var b = new Gtk.Button.with_label (text);
        b.add_css_class ("raised-key");
        b.add_css_class ("disks-key");
        return b;
    }

    // a figure under glass with its name in the display's small capitals
    private static Gtk.Box readout (string name, string value) {
        var lcd = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        lcd.add_css_class ("lcd");
        lcd.add_css_class ("lcd-glass");
        lcd.add_css_class ("disks-lcd");
        lcd.valign = Gtk.Align.START;
        var n = new Gtk.Label (name.up ());
        n.add_css_class ("lcd-label");
        n.xalign = 1;
        var v = new Gtk.Label (value);
        v.add_css_class ("lcd-digits");
        v.xalign = 1;
        lcd.append (n);
        lcd.append (v);
        return lcd;
    }

    private Gtk.Widget act (string text, bool enabled, owned Act what) {
        var b = key (text);
        b.sensitive = enabled && !busy;
        b.halign = Gtk.Align.START;
        b.clicked.connect (() => what ());
        return b;
    }

    /// The partitions as a bar in proportion; a click chooses one.
    private Gtk.Widget bar (Disk d) {
        var area = new Gtk.DrawingArea ();
        area.height_request = 58;
        area.hexpand = true;
        double[] starts = {}, widths = {};
        area.set_draw_func ((a, cr, w, h) => {
            starts = new double[0];
            widths = new double[0];
            double total = double.max (1, d.size);
            double used = 0;
            foreach (var p in d.parts) used += p.size;
            bool gap = total > used + total / 50;
            // each at least a sliver, so a small partition can still be clicked
            double sum = 0;
            foreach (var p in d.parts) sum += double.max (0.04, p.size / total);
            if (gap) sum += (total - used) / total;
            double x = 0;
            for (int i = 0; i < d.parts.length; i++) {
                var p = d.parts[i];
                double pw = double.max (0.04, p.size / total) / sum * w;
                starts += x; widths += pw;
                round_rect (cr, x + 1, 1, pw - 2, h - 2, 5);
                var c = Gdk.RGBA ();
                c.parse (PART_COLOURS[i % PART_COLOURS.length]);
                cr.set_source_rgb (c.red, c.green, c.blue);
                cr.fill ();
                if (part != null && p.block == part.block) {
                    cr.set_source_rgb (1, 1, 1);
                    cr.set_line_width (3);
                    round_rect (cr, x + 2.5, 2.5, pw - 5, h - 5, 4);
                    cr.stroke ();
                }
                words (a, cr, p.title () + "\n" + drive_size (p.size), x + 8, 6, pw - 14, true);
                x += pw;
            }
            if (gap) {
                double gw = w - x;
                var fg = a.get_color ();
                cr.set_source_rgba (0.5, 0.5, 0.5, 0.16);
                round_rect (cr, x + 1, 1, gw - 2, h - 2, 5);
                cr.fill ();
                cr.set_source_rgba (fg.red, fg.green, fg.blue, 1);
                words (a, cr, "Free\n" + drive_size (d.size - (uint64) used), x + 8, 6, gw - 14, false);
            }
        });
        var click = new Gtk.GestureClick ();
        click.pressed.connect ((n, px, py) => {
            for (int i = 0; i < starts.length && i < d.parts.length; i++)
                if (px >= starts[i] && px < starts[i] + widths[i]) { part = d.parts[i]; show_disk (); return; }
        });
        area.add_controller (click);
        area.cursor = new Gdk.Cursor.from_name ("pointer", null);
        return area;
    }

    private static void round_rect (Cairo.Context cr, double x, double y, double w, double h, double r) {
        if (w <= 0 || h <= 0) return;
        r = double.min (r, double.min (w, h) / 2);
        cr.new_sub_path ();
        cr.arc (x + w - r, y + r, r, -Math.PI / 2, 0);
        cr.arc (x + w - r, y + h - r, r, 0, Math.PI / 2);
        cr.arc (x + r, y + h - r, r, Math.PI / 2, Math.PI);
        cr.arc (x + r, y + r, r, Math.PI, 3 * Math.PI / 2);
        cr.close_path ();
    }

    private static void words (Gtk.Widget w, Cairo.Context cr, string text, double x, double y, double width, bool white) {
        if (width < 12) return;
        var layout = w.create_pango_layout (text);
        var font = new Pango.FontDescription ();
        font.set_absolute_size (12 * Pango.SCALE);
        layout.set_font_description (font);
        layout.set_width ((int) (width * Pango.SCALE));
        layout.set_ellipsize (Pango.EllipsizeMode.END);
        if (white) cr.set_source_rgb (1, 1, 1);
        cr.move_to (x, y);
        Pango.cairo_show_layout (cr, layout);
    }

    // ── doing things ──

    private void working (string text) {
        busy = true;
        status.label = text;
    }

    private void done (string text) {
        busy = false;
        reload.begin ((o, r) => { reload.end (r); status.label = text; });
    }

    private async void open_part (DiskPart p) {
        working ("Opening…");
        try {
            var at = yield mount (p);
            done ("Open at " + at);
            show_folder (this, at);
        } catch (Error e) { done ("Couldn't open it: " + e.message); }
    }

    private async void unmount_part (DiskPart p) {
        working ("Closing…");
        try { yield unmount (p); done ("Unmounted."); }
        catch (Error e) { done ("Couldn't unmount it: " + e.message); }
    }

    private async void eject_disk (Disk d) {
        working ("Ejecting…");
        try { yield eject (d); done ("It can be unplugged now."); }
        catch (Error e) { done ("Couldn't eject it: " + e.message); }
    }

    /// Asks for a filesystem and a name, warns, and formats a partition (or, part null, the whole drive).
    private void ask_format (Disk d, DiskPart? p) {
        var dlg = new Gtk.Window ();
        dlg.title = "Format";
        dlg.modal = true;
        dlg.transient_for = this;
        dlg.resizable = false;
        dlg.default_width = 480;
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        box.margin_start = 20; box.margin_end = 20; box.margin_top = 20; box.margin_bottom = 20;
        var t = new Gtk.Label (p == null ? "Format the whole drive" : "Format partition");
        t.add_css_class ("h2");
        t.xalign = 0;
        box.append (t);
        var what = p == null ? "everything on %s (%s)".printf (d.name, drive_size (d.size))
                             : "everything on %s".printf (p.label.length > 0 ? p.label : p.device);
        var warn = new Gtk.Label ("This erases %s. It can't be undone.".printf (what));
        warn.add_css_class ("danger-text");
        warn.wrap = true;
        warn.xalign = 0;
        box.append (warn);
        string[] labels = {};
        for (int i = 0; i < FORMAT_TYPES.length; i++)
            labels += FORMAT_LABELS[i] + (on_path (FORMAT_TOOLS[i]) == null ? "  (needs %s)".printf (FORMAT_TOOLS[i]) : "");
        var type = new Gtk.DropDown.from_strings (labels);
        type.selected = d.removable ? 0 : 2;
        box.append (type);
        var name = new Gtk.Entry ();
        name.placeholder_text = "Name (optional)";
        name.text = p != null ? p.label : "";
        name.max_length = label_limit (FORMAT_TYPES[type.selected]);
        type.notify["selected"].connect (() => { name.max_length = label_limit (FORMAT_TYPES[type.selected]); });
        box.append (name);
        var buttons = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        buttons.halign = Gtk.Align.END;
        buttons.margin_top = 6;
        var cancel = Crimson.pill ("Cancel");
        cancel.clicked.connect (() => dlg.close ());
        var go = new Gtk.Button.with_label ("Erase and format");
        go.add_css_class ("pill");
        go.add_css_class ("danger");
        go.clicked.connect (() => {
            var fs = FORMAT_TYPES[type.selected];
            var label = name.text.strip ();
            dlg.close ();
            run_format.begin (d, p, fs, label);
        });
        buttons.append (cancel); buttons.append (go);
        box.append (buttons);
        dlg.child = Crimson.glass_page (dlg, box, null, buttons);
        dlg.present ();
        cancel.grab_focus ();
    }

    private async void run_format (Disk d, DiskPart? p, string fs, string label) {
        working ("Formatting… this can take a while, and you may be asked for the administrator password.");
        try {
            if (p == null) yield format_disk (d, fs, label); else yield format_part (d, p, fs, label);
            done ("Formatted.");
        } catch (Error e) { done ("Couldn't format it: " + e.message); }
    }

    // ── the sample: a laptop's own drive and a USB stick ──

    private void fill_sample () {
        var ssd = new Disk ();
        ssd.path = "/drives/ssd"; ssd.name = "Samsung SSD 980"; ssd.size = 500107862016; ssd.device = "/dev/nvme0n1";
        string[] labels = { "", "", "Home" };
        string[] types = { "vfat", "ext4", "ext4" };
        string?[] mounts = { "/boot", "/", "/home" };
        uint64[] sizes = { 1073741824, 107374182400, 391659937792 };
        uint64 off = 1048576;
        for (int i = 0; i < 3; i++) {
            var p = new DiskPart ();
            p.block = "/b/%d".printf (i); p.device = "/dev/nvme0n1p%d".printf (i + 1); p.number = i + 1; p.offset = off;
            p.size = sizes[i]; p.fs_type = types[i]; p.label = labels[i]; p.mount_point = mounts[i]; p.has_filesystem = true;
            off += sizes[i];
            ssd.parts.add (p);
        }
        var usb = new Disk ();
        usb.path = "/drives/usb"; usb.name = "SanDisk Ultra"; usb.size = 32015679488; usb.device = "/dev/sda"; usb.removable = true;
        var stick = new DiskPart ();
        stick.block = "/b/usb"; stick.device = "/dev/sda1"; stick.number = 1; stick.offset = 1048576; stick.size = 24000000000;
        stick.fs_type = "exfat"; stick.label = "PAMPHLETS"; stick.has_filesystem = true;
        usb.parts.add (stick);
        disks = new GenericArray<Disk> ();
        disks.add (ssd);
        disks.add (usb);
        chosen_path = usb.path;
        fill_list ();
    }
}

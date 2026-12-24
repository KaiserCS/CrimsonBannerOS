// SPDX-License-Identifier: GPL-3.0-or-later
// The Review page: the disk as it will be, each choice with a way back to it, and what is lost.
namespace Installer {

public class ReviewPage : Gtk.Box {
    private DiskBar bar;
    private Gtk.Label[] values = {};
    private Gtk.Label warning;

    /// A Change button was pressed: go back to that page.
    public signal void change (string page);

    public ReviewPage () {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
        var p = Parts.page ();
        p.append (Parts.heading ("Ready to install", "Check these first. Installing takes about ten minutes."));
        p.append (Parts.warning (out warning));
        var disk = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        disk.add_css_class ("panel");
        disk.add_css_class ("before-after");
        bar = new DiskBar ("After installing");
        disk.append (bar);
        p.append (disk);

        string[,] rows = {
            { "Disk", "disk" }, { "File system", "disk" }, { "Encryption", "disk" }, { "Account", "account" }, { "Region", "region" }
        };
        var list = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        list.add_css_class ("panel");
        list.add_css_class ("review");
        for (int i = 0; i < rows.length[0]; i++) {
            var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 16);
            r.add_css_class ("review-row");
            var k = Parts.text (rows[i, 0], "review-key");
            k.width_request = 100;
            var v = Parts.text ("", "review-value", 44);
            v.hexpand = true;
            var button = new Gtk.Button.with_label ("Change");
            button.add_css_class ("link-like");
            button.valign = Gtk.Align.CENTER;
            var to = rows[i, 1];
            button.update_property (Gtk.AccessibleProperty.LABEL, "Change " + rows[i, 0].down (), -1);
            button.clicked.connect (() => change (to));
            r.append (k);
            r.append (v);
            r.append (button);
            list.append (r);
            values += v;
        }
        p.append (list);
        append (Parts.scrolled (p));
        get_first_child ().vexpand = true;
    }

    public void fill (Plan plan, Disk d, GenericArray<Piece> after, string manual, string locale, string zone, uint64 memory) {
        bar.show_pieces (after);
        bool whole = plan.layout == "erase";
        values[0].label = plan.disk_label + (whole ? ", erased and used whole" : plan.layout == "free" ? ", in its largest free space"
                                                                                                   : ", in the partitions you chose");
        var fs = plan.fs == FileSystem.BTRFS ? "Btrfs, with a snapshot before each update" : plan.fs.label ();
        uint64 swap = Layout.swap_bytes (plan.swap, d.size, memory);
        if (whole) fs += swap == 0 ? ", no swap" : ", %s swap %s".printf (Disk.human_size (swap), plan.swap == "file" || plan.encrypt ? "file" : "partition");
        else fs += plan.swap == "none" ? ", no swap" : plan.swap == "auto" ? ", a swap file if there's 32 GiB or more" : ", a swap file";
        values[1].label = fs;
        values[2].label = plan.encrypt ? "On, except the boot files" : "Off";
        values[3].label = "%s (%s), on %s%s".printf (plan.full_name.strip (), plan.user, plan.hostname, plan.autologin ? ", signed in when it starts" : "");
        values[4].label = "%s time, %s keyboard, %s".printf (zone, plan.keyboard_label, locale);
        if (whole)
            warning.label = "Everything on %s will be erased, and can't be got back. Copy anything you want to keep first.".printf (d.title ());
        else
            warning.label = "Back up your files before installing." + (plan.layout == "free"
                ? "\nA new system partition is made in the free space.\n" + d.esp[0].label + " → /boot/efi (keep files and add boot loader)"
                : manual + plan.mount_review);
    }
}

}

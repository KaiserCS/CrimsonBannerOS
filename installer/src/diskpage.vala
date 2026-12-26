// SPDX-License-Identifier: GPL-3.0-or-later
// The Disk page: which drive, how the system goes on it, the disk as it is now and as it will be, and what few people
// change (encryption, the file system, swap). It writes the choices into the Plan and touches nothing.
namespace Installer {

delegate string? RoleProblem (out string role, out string mode);
delegate void RoleRefresh ();

public class DiskPage : Gtk.Box {
    const uint64 ROOM = Disks.MIN_SIZE;
    private Plan plan;
    private bool uefi;
    private uint64 memory;
    private GenericArray<Disk> disks;
    private int at = -1;                          // the chosen drive, -1 for none
    private Gtk.ToggleButton[] cards = {};
    private Gtk.CheckButton erase_choice;
    private Gtk.CheckButton beside_choice;
    private Gtk.CheckButton manual_choice;
    private Gtk.CheckButton advanced_choice;
    private Gtk.Label erase_text;
    private Gtk.Label beside_text;
    private Gtk.Label manual_text;
    private Gtk.Widget keeping;                   // how to keep Windows, when it's on the chosen drive
    private Gtk.Widget editor;
    private Gtk.Grid part_table;
    private string[] roles = {};   // per chosen_disk ().parts: "", "/boot/efi", "/", "/home", "/srv", "/data" or "/mnt/name"
    private string[] modes = {};   // and for a data mount: "keep", "ext4", "btrfs" or "xfs"
    private Gtk.Box picture;
    private DiskBar now_bar;
    private DiskBar after_bar;
    private Gtk.CheckButton encrypt_check;
    private Gtk.Widget keys;
    private Gtk.PasswordEntry key_entry;
    private Gtk.PasswordEntry key_again;
    private Gtk.Expander options;
    private Gtk.ToggleButton[] fs_buttons = {};
    private Gtk.Label fs_note;
    private Gtk.DropDown swap_drop;
    private Gtk.Label swap_note;
    private bool ready_built = false;

    /// Whether the plan can go on from here, and what the foot says about it.
    public bool ready { get; private set; }
    public string foot { get; private set; default = ""; }
    public bool advanced { get { return advanced_choice.active; } }
    /// What the manual layout does to each partition, for Review.
    public string manual_review = "";
    public Gtk.Window? last_dialog;               // the Change dialog last opened, for the samples' pictures

    public signal void changed ();

    public DiskPage (Plan plan, GenericArray<Disk> disks, bool uefi, uint64 memory) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
        this.plan = plan;
        this.disks = disks;
        this.uefi = uefi;
        this.memory = memory;
        var p = Parts.page ();
        p.append (Parts.heading ("Where should it go?"));
        p.append (drives ());
        p.append (ways ());
        keeping = keep_windows ();
        p.append (keeping);

        editor = partitions ();
        p.append (editor);

        picture = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        picture.add_css_class ("panel");
        picture.add_css_class ("before-after");
        now_bar = new DiskBar ("Now");
        after_bar = new DiskBar ("After installing");
        picture.append (now_bar);
        picture.append (after_bar);
        p.append (picture);
        p.append (encryption ());
        p.append (file_system ());
        append (Parts.scrolled (p));
        get_first_child ().vexpand = true;

        ready_built = true;
        for (int i = 0; i < disks.length && at < 0; i++) if (Disks.problem (disks[i]) == null) choose (i);
        if (at < 0) on_disk ();
    }

    // ── which drive ──

    private Gtk.Widget drives () {
        var g = new Gtk.Grid ();
        g.add_css_class ("drives");
        g.column_spacing = g.row_spacing = 12;
        g.column_homogeneous = true;
        g.update_property (Gtk.AccessibleProperty.LABEL, "Drives", -1);
        int across = disks.length < 3 ? 2 : 3;
        for (int i = 0; i < disks.length; i++) {
            var d = disks[i];
            var problem = Disks.problem (d);
            var card = new Gtk.ToggleButton ();
            card.add_css_class ("drive");
            card.hexpand = true;
            if (i > 0) card.group = cards[0];
            card.sensitive = problem == null;
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            row.append (new DrivePicture (d.transport));
            var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
            words.valign = Gtk.Align.CENTER;
            string[] lines = { d.title (), "%s, %s".printf (Disk.human_size (d.size), d.name), d.live ? "This installer" : problem ?? d.holds_short () };
            string[] looks = { "choice-title", "choice-text", "note" };
            for (int n = 0; n < lines.length; n++) {
                var l = Parts.text (lines[n], looks[n], 16);
                l.wrap = false;
                l.ellipsize = Pango.EllipsizeMode.END;      // the tooltip has all of it
                l.hexpand = true;
                words.append (l);
            }
            row.append (words);
            card.child = row;
            card.tooltip_text = problem ?? d.holds_text ();
            card.update_property (Gtk.AccessibleProperty.LABEL, "%s. %s".printf (d.label (), problem ?? d.holds_text ()), -1);
            int number = i;
            card.toggled.connect (() => { if (card.active) { at = number; on_disk (); } });
            g.attach (card, i % across, i / across);
            cards += card;
        }
        if (disks.length == 0) g.attach (Parts.text ("No drives found. Connect one, then start the installer again.", "lead"), 0, 0);
        else if (disks.length == 1) g.attach (new Gtk.Box (Gtk.Orientation.VERTICAL, 0), 1, 0);
        return g;
    }

    private void choose (int i) { cards[i].active = true; }

    public Disk? chosen_disk () { return at >= 0 && at < disks.length ? disks[at] : null; }

    /// Chooses the drive at a path; false when it isn't here or can't be used.
    public bool pick_disk (string path) {
        for (int i = 0; i < disks.length; i++)
            if (disks[i].path == path && Disks.problem (disks[i]) == null) { choose (i); return at == i; }
        return false;
    }

    // ── how it goes on ──

    private Gtk.Widget ways () {
        var g = new Gtk.Grid ();
        g.add_css_class ("ways");
        g.column_spacing = g.row_spacing = 10;
        g.column_homogeneous = true;
        Gtk.Label t;
        erase_choice = Parts.choice ("Erase the disk", "", null, out t, out erase_text);
        beside_choice = Parts.choice ("Install alongside", "", erase_choice, out t, out beside_text);
        manual_choice = Parts.choice ("Choose partitions", "", erase_choice, out t, out manual_text);
        advanced_choice = Parts.choice ("Advanced partitioning", "Create or resize them in Calamares.", erase_choice, out t, out t);
        erase_choice.active = true;
        Gtk.CheckButton[] all = { erase_choice, beside_choice, manual_choice, advanced_choice };
        for (int i = 0; i < all.length; i++) {
            all[i].hexpand = true;
            all[i].toggled.connect (() => update ());
            g.attach (all[i], i % 2, i / 2);
        }
        return g;
    }

    private bool none_chosen () {
        return !erase_choice.active && !beside_choice.active && !manual_choice.active && !advanced;
    }

    // ── keeping Windows ──

    private Gtk.Widget keep_windows () {
        var b = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        b.add_css_class ("editor");
        var words = Parts.text ("Windows is on this disk. To keep it, make room in Windows first.", "note");
        words.hexpand = true;
        b.append (words);
        var how = new Gtk.Button.with_label ("How to keep Windows");
        how.add_css_class ("link-like");
        how.clicked.connect (() => explain_keeping ());
        b.append (how);
        return b;
    }

    /// What to do in Windows before coming back here (INSTALLATION.md, "Keep Windows", has it in full).
    public void explain_keeping () {
        var dialog = new Gtk.Window ();
        dialog.title = "Keep Windows";
        dialog.modal = true;
        dialog.transient_for = root as Gtk.Window;
        dialog.resizable = false;
        dialog.add_css_class ("installer");
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        box.margin_top = box.margin_bottom = 24;
        box.margin_start = box.margin_end = 28;
        box.append (Parts.text ("Keep Windows beside Crimson Banner OS", "h2"));
        string[] steps = {
            "Restart into Windows and back up your files to another drive.",
            "If Windows uses BitLocker or device encryption, save its recovery key somewhere else. Windows may ask for it after this.",
            "Turn off fast startup: Control Panel, Power Options, Choose what the power buttons do.",
            "Open Disk Management, right-click C: and choose Shrink Volume. Free at least 20 GiB (20480 MB), or 60 GiB to be comfortable. Leave that space unallocated.",
            "Choose Restart, not Shut down, and start from this USB stick again. Then choose Install alongside."
        };
        for (int i = 0; i < steps.length; i++) {
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            var number = Parts.text ("%d.".printf (i + 1), "choice-title");
            number.valign = Gtk.Align.START;
            row.append (number);
            row.append (Parts.text (steps[i], "choice-text", 62));
            box.append (row);
        }
        var d = chosen_disk ();
        if (d != null && d.esp.length == 0 && d.small_esp > 0)
            box.append (Parts.text (("This disk's EFI partition is %s, and Install alongside needs 256 MiB. After making room, use " +
                                     "Advanced partitioning, and make a new EFI partition of 512 MiB in it.").printf (Disk.human_size (d.small_esp)), "note", 66));
        var close = new Gtk.Button.with_label ("Close");
        close.add_css_class ("pill");
        close.add_css_class ("accent");
        close.halign = Gtk.Align.END;
        close.clicked.connect (() => dialog.close ());
        box.append (close);
        dialog.child = Crimson.glass_page (dialog, box, null, close);
        dialog.default_widget = close;
        last_dialog = dialog;
        dialog.present ();
    }

    private Gtk.Widget partitions () {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        b.add_css_class ("editor");
        part_table = new Gtk.Grid ();
        part_table.add_css_class ("parts");
        part_table.update_property (Gtk.AccessibleProperty.LABEL, "Partitions", -1);
        b.append (part_table);
        var tools = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var start_over = new Gtk.Button.with_label ("Start over");
        start_over.add_css_class ("link-like");
        start_over.valign = Gtk.Align.CENTER;
        start_over.clicked.connect (() => { var d = chosen_disk (); if (d != null) { reset_roles (d); update (); } });
        tools.append (start_over);
        tools.append (Parts.text ("Other partitions are left as they are.", "note"));
        b.append (tools);
        return b;
    }

    // what a role does, as the table says it
    private string role_text (int i) {
        if (roles[i] == "") return "Not used";
        if (roles[i] == "/boot/efi") return "/boot/efi, keep files";
        if (roles[i] == "/") return "/, format as " + plan.fs.label ();
        return roles[i] + (modes[i] == "keep" ? ", keep files" : ", format as " + FileSystem.label_of (modes[i]));
    }

    private void reset_roles (Disk d) {
        roles = new string[d.parts.length];
        modes = new string[d.parts.length];
        for (int i = 0; i < d.parts.length; i++) {
            roles[i] = d.esp.length == 1 && d.parts[i].esp ? "/boot/efi" : "";
            modes[i] = "keep";
        }
    }

    // Partition, Size, Now, Use as, and a Change… button
    private void fill_part_table (Disk d) {
        Gtk.Widget? w;
        while ((w = part_table.get_first_child ()) != null) part_table.remove (w);
        string[] heads = { "Partition", "Size", "Now", "Use as", "" };
        for (int c = 0; c < heads.length; c++) part_table.attach (Parts.text (heads[c], "table-head"), c, 0);
        for (int i = 0; i < d.parts.length; i++) {
            var part = d.parts[i];
            string[] cells = { part.path, Disk.human_size (part.size), part.fstype == "" ? "unformatted" : part.fstype, role_text (i) };
            for (int c = 0; c < cells.length; c++) {
                var l = Parts.text (cells[c], c == 3 && roles[i] != "" ? "table-cell-on" : "table-cell");
                if (c == 3) l.hexpand = true;
                part_table.attach (l, c, i + 1);
            }
            var change = new Gtk.Button.with_label ("Change…");
            change.add_css_class ("link-like");
            change.update_property (Gtk.AccessibleProperty.LABEL, "Change " + part.path, -1);
            int row = i;
            change.clicked.connect (() => change_part (d, row));
            part_table.attach (change, 4, i + 1);
        }
    }

    // The Change dialog: what one partition is used as, and whether it is formatted.
    private void change_part (Disk d, int i) {
        var part = d.parts[i];
        var dialog = new Gtk.Window ();
        dialog.title = "Change " + part.path;
        dialog.modal = true;
        dialog.transient_for = root as Gtk.Window;
        dialog.resizable = false;
        dialog.add_css_class ("installer");
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
        box.margin_top = box.margin_bottom = 24;
        box.margin_start = box.margin_end = 28;
        box.width_request = 420;
        box.append (Parts.text ("Change " + part.path, "h2"));
        box.append (Parts.text (part.label, "note"));

        string[] uses = { "" };
        string[] names = { "Not used" };
        if (part.esp) { uses += "/boot/efi"; names += "/boot/efi: keep its files and add the boot entry"; }
        if (part.system) { uses += "/"; names += "/: the system, formatted as " + plan.fs.label (); }
        if (part.data) {
            foreach (var u in new string[] { "/home", "/srv", "/data" }) { uses += u; names += u; }
            uses += "/mnt/"; names += "A folder under /mnt";
        }
        var use = new Gtk.DropDown.from_strings (names);
        use.add_css_class ("field");
        box.append (Parts.labelled ("Use as", use));
        var folder = Parts.entry ();
        folder.placeholder_text = "projects";
        var folder_box = Parts.labelled ("Folder name under /mnt", folder);
        box.append (folder_box);
        var format = new Gtk.DropDown.from_strings ({ "Keep its files", "Format as ext4", "Format as Btrfs", "Format as XFS" });
        format.add_css_class ("field");
        var format_box = Parts.labelled ("Format", format);
        box.append (format_box);
        var note = Parts.text ("", "note", 56);
        box.append (note);
        string[] mode_ids = { "keep", "ext4", "btrfs", "xfs" };

        uint pick = 0;
        for (int u = 0; u < uses.length; u++) if (roles[i] == uses[u]) pick = u;
        if (roles[i].has_prefix ("/mnt/") && part.data) { pick = uses.length - 1; folder.text = roles[i].substring (5); }
        use.selected = pick;
        for (int m = 0; m < mode_ids.length; m++) if (modes[i] == mode_ids[m]) format.selected = m;

        var buttons = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        buttons.halign = Gtk.Align.END;
        buttons.margin_top = 6;
        var cancel = new Gtk.Button.with_label ("Cancel");
        cancel.add_css_class ("pill");
        var apply = new Gtk.Button.with_label ("Apply");
        apply.add_css_class ("pill");
        apply.add_css_class ("accent");
        buttons.append (apply);
        buttons.append (cancel);
        box.append (buttons);
        dialog.child = Crimson.glass_page (dialog, box, null, buttons);
        dialog.default_widget = apply;

        // the role chosen, or why it can't be
        RoleProblem problem = (out role, out mode) => {
            role = uses[use.selected];
            mode = role == "/" ? plan.fs.id () : role == "/boot/efi" || role == "" ? "keep" : mode_ids[format.selected];
            if (role == "/mnt/") {
                role += folder.text.strip ();
                if (!Regex.match_simple ("^/mnt/[A-Za-z0-9_-][A-Za-z0-9_.-]{0,62}\\z", role))
                    return "Name the folder with letters, digits, -, _ and dots, such as projects.";
            }
            if (role == "/home" && mode == "keep") return "A new /home must be formatted, so it holds only the new account.";
            if (mode == "keep" && role != "" && role != "/boot/efi" && !part.reusable ())
                return "This partition has no ext4, Btrfs or XFS files to keep: choose a format.";
            for (int j = 0; j < roles.length; j++)
                if (j != i && role != "" && roles[j] == role) return "%s is already used as %s. Change that one first.".printf (d.parts[j].path, role);
            return null;
        };
        RoleRefresh refresh = () => {
            string role, mode;
            var why = problem (out role, out mode);
            var u = uses[use.selected];
            folder_box.visible = u == "/mnt/";
            format_box.visible = u != "" && u != "/" && u != "/boot/efi";
            note.label = why ?? (mode == "keep" || u == "" ? "Nothing on it is erased." : "Everything on it is erased when you press Install.");
            note.remove_css_class ("bad");
            if (why != null) note.add_css_class ("bad");
            apply.sensitive = why == null;
        };
        use.notify["selected"].connect (() => refresh ());
        format.notify["selected"].connect (() => refresh ());
        folder.changed.connect (() => refresh ());
        cancel.clicked.connect (() => dialog.close ());
        apply.clicked.connect (() => {
            string role, mode;
            if (problem (out role, out mode) != null) return;
            roles[i] = role;
            modes[i] = mode;
            dialog.close ();
            update ();
        });
        refresh ();
        last_dialog = dialog;
        dialog.present ();
    }

    // ── encryption, the file system and swap ──

    private Gtk.Widget encryption () {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        b.add_css_class ("encryption");
        Gtk.Label t, words;
        encrypt_check = Parts.choice ("Encrypt the disk", "Without its passphrase nobody can read your files, even with the drive in another computer.", null, out t, out words);
        words.max_width_chars = 90;
        b.append (encrypt_check);
        var inner = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        var fields = Parts.two_columns ();
        key_entry = Parts.password ();
        key_again = Parts.password ();
        fields.attach (Parts.labelled ("Disk passphrase", key_entry), 0, 0);
        fields.attach (Parts.labelled ("Disk passphrase again", key_again), 1, 0);
        inner.append (fields);
        inner.append (Parts.text ("You'll type it each time the computer starts. If it's lost, the files are too. The boot files stay unencrypted, and the boot menu can't start older snapshots.", "note", 100));
        inner.visible = false;
        keys = inner;
        b.append (inner);
        encrypt_check.toggled.connect (() => {
            keys.visible = encrypt_check.active;
            if (!encrypt_check.active) { key_entry.text = ""; key_again.text = ""; }
            else show_foot ();
            update ();
        });
        key_entry.changed.connect (() => { plan.passphrase = key_entry.text; update (); });
        key_again.changed.connect (() => { plan.confirm = key_again.text; update (); });
        erase_choice.bind_property ("active", b, "visible", BindingFlags.SYNC_CREATE);   // only a whole disk can be
        return b;
    }

    // brings what has just opened at the page's foot into view, once it has been laid out
    private void show_foot () {
        key_entry.grab_focus ();
        int frames = 0;
        add_tick_callback (() => {
            if (++frames < 3) return Source.CONTINUE;
            var v = ((Gtk.ScrolledWindow) get_first_child ()).vadjustment;
            v.value = v.upper - v.page_size;
            return Source.REMOVE;
        });
    }

    private Gtk.Widget file_system () {
        options = new Gtk.Expander ("");
        options.add_css_class ("options");
        var g = new Gtk.Grid ();
        g.column_spacing = 16;
        g.row_spacing = 12;
        g.margin_top = 12;

        var fl = Parts.text ("File system", "field-label");
        fl.valign = Gtk.Align.CENTER;
        var seg = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        seg.add_css_class ("deck-seg");
        seg.halign = Gtk.Align.START;
        seg.update_relation (Gtk.AccessibleRelation.LABELLED_BY, fl, null, -1);
        foreach (var f in new FileSystem[] { FileSystem.BTRFS, FileSystem.EXT4, FileSystem.XFS }) {
            var b = new Gtk.ToggleButton.with_label (f.label ());
            if (fs_buttons.length > 0) b.group = fs_buttons[0];
            var fs = f;
            b.toggled.connect (() => { if (b.active) { plan.fs = fs; update (); } });
            seg.append (b);
            fs_buttons += b;
        }
        fs_note = Parts.text ("", "note", 50);
        fs_note.valign = Gtk.Align.CENTER;
        g.attach (fl, 0, 0);
        g.attach (seg, 1, 0);
        g.attach (fs_note, 2, 0);

        var sl = Parts.text ("Swap", "field-label");
        sl.valign = Gtk.Align.CENTER;
        swap_drop = new Gtk.DropDown.from_strings ({ "Automatic", "No swap", "Swap partition", "Swap file" });
        swap_drop.add_css_class ("field");
        swap_drop.update_relation (Gtk.AccessibleRelation.LABELLED_BY, sl, null, -1);
        swap_drop.notify["selected"].connect (() => { plan.swap = Plan.SWAP[swap_drop.selected]; update (); });
        swap_note = Parts.text ("", "note", 50);
        swap_note.valign = Gtk.Align.CENTER;
        g.attach (sl, 0, 1);
        g.attach (swap_drop, 1, 1);
        g.attach (swap_note, 2, 1);
        options.child = g;
        fs_buttons[0].active = true;
        advanced_choice.bind_property ("active", options, "visible", BindingFlags.SYNC_CREATE | BindingFlags.INVERT_BOOLEAN);
        return options;
    }

    /// The choices a test plan makes, as a person would make them.
    public void pick_options (string fs, string swap, string? passphrase) {
        if (none_chosen ()) erase_choice.active = true;
        fs_buttons[fs == "ext4" ? 1 : fs == "xfs" ? 2 : 0].active = true;
        for (int i = 0; i < Plan.SWAP.length; i++) if (Plan.SWAP[i] == swap) swap_drop.selected = i;
        if (passphrase == null) return;
        encrypt_check.active = true;
        key_entry.text = passphrase;
        key_again.text = passphrase;
    }

    // ── what it comes to ──

    private void on_disk () {
        var d = chosen_disk ();
        plan.disk = d != null ? d.path : "";
        plan.sequence = d != null ? d.sequence : 0;
        plan.disk_label = d != null ? d.label () : "";
        erase_choice.sensitive = d != null;
        if (d == null) {
            erase_text.label = "Needs a drive of at least 20 GiB.";
            beside_text.label = "Needs 20 GiB that no partition has.";
            manual_text.label = "Needs a Linux partition of at least 20 GiB.";
            beside_choice.sensitive = manual_choice.sensitive = false;
            update ();
            return;
        }
        erase_text.label = "Everything on it is deleted.";
        bool room = !d.measured || d.largest_free >= ROOM;
        beside_choice.sensitive = uefi && d.esp.length == 1 && room;
        string beside = "Uses the largest space no partition has.";
        if (!uefi) beside = "Needs the USB stick started in UEFI mode.";
        else if (d.esp.length == 0 && d.small_esp > 0) beside = "Needs a 256 MiB EFI partition. This disk's is %s.".printf (Disk.human_size (d.small_esp));
        else if (d.esp.length != 1) beside = "Needs exactly one EFI partition on this disk.";
        else if (!room) beside = "Needs 20 GiB that no partition has.";
        else if (d.measured) beside = "Uses the %s that no partition has.".printf (Disk.human_size (d.largest_free));
        beside_text.label = beside;
        manual_choice.sensitive = uefi && d.esp.length > 0 && d.roots.length > 0;
        manual_text.label = manual_choice.sensitive ? "Uses those there. The system's is erased."
                          : !uefi ? "Needs the USB stick started in UEFI mode." : "Needs an EFI and a 20 GiB Linux partition.";
        reset_roles (d);
        // never fall back to erasing: a choice this drive can't have goes to the one that asks again
        if ((!beside_choice.sensitive && beside_choice.active) || (!manual_choice.sensitive && manual_choice.active))
            advanced_choice.active = true;
        // Windows is never erased by a choice nobody made
        if (d.windows && erase_choice.active) erase_choice.active = false;
        else if (!d.windows && none_chosen ()) erase_choice.active = true;
        update ();
    }

    /// Works out the plan, the drawings and the foot from what's chosen.
    private void update () {
        if (!ready_built) return;
        var d = chosen_disk ();
        plan.encrypt = encrypt_check.active && erase_choice.active;
        plan.layout = beside_choice.active ? "free" : manual_choice.active ? "manual" : none_chosen () ? "" : "erase";
        plan.esp_id = plan.root_id = plan.mounts = plan.mount_review = "";
        manual_review = "";

        fs_note.label = plan.fs == FileSystem.BTRFS ? "Takes a snapshot of the system before each update."
                      : plan.fs == FileSystem.EXT4 ? "The long-standing choice, without snapshots."
                      : "Fast with large files, without snapshots.";
        uint64 room = plan.layout == "free" && d != null ? d.largest_free : d != null ? d.size : 0;
        uint64 swap = Layout.swap_bytes (plan.swap, room, memory);
        if (plan.swap == "none") swap_note.label = "Programs may close when memory runs out.";
        else if (plan.layout != "erase") swap_note.label = "Room on the disk for when memory runs short.";
        else if (swap == 0) swap_note.label = "None, as the disk is under 32 GiB.";
        else swap_note.label = Disk.human_size (swap) + " for when memory runs short.";
        string[] swaps = { "automatic swap", "no swap", "a swap partition", "a swap file" };
        options.label = "File system and swap: %s, %s".printf (plan.fs.label (), swaps[swap_drop.selected]);

        editor.visible = manual_choice.active && d != null;
        if (editor.visible) fill_part_table (d);
        picture.visible = d != null;
        after_bar.visible = !advanced && !none_chosen ();
        keeping.visible = d != null && d.windows;
        if (d != null) {
            now_bar.show_pieces (Layout.now (d));
            if (plan.layout == "erase") after_bar.show_pieces (Layout.erased (d.size, plan.swap, plan.encrypt, memory));
            else if (plan.layout != "") after_bar.show_pieces (after_shared (d));
        }
        string said;
        ready = work_out (d, out said);
        foot = said;
        changed ();
    }

    /// The disk once installed, for Review.
    public GenericArray<Piece> after () {
        var d = chosen_disk ();
        if (d == null) return new GenericArray<Piece> ();
        return plan.layout == "erase" ? Layout.erased (d.size, plan.swap, plan.encrypt, memory) : after_shared (d);
    }

    private GenericArray<Piece> after_shared (Disk d) {
        if (plan.layout == "free") return Layout.beside (d);
        string[] paths = {};
        foreach (var p in d.parts) paths += p.path;
        return Layout.chosen (d, paths, roles, modes);
    }

    // whether that's a whole plan, and what the foot says
    private bool work_out (Disk? d, out string said) {
        if (advanced) { said = "Calamares takes it from here, with the choices it offers."; return true; }
        if (d == null) { said = "Connect a drive of at least 20 GiB, then start the installer again."; return false; }
        if (plan.layout == "") { said = "Windows is on this disk: choose what happens to it."; return false; }
        if (plan.layout == "erase") {
            said = "Nothing is erased yet: that happens when you press Erase and install.";
            if (plan.encryption_ready ()) return true;
            said = plan.swap == "small" ? "An encrypted disk can't have a swap partition: choose another kind of swap."
                 : plan.passphrase == "" ? "Choose a passphrase for the disk." : "Type the same disk passphrase twice.";
            return false;
        }
        if (plan.swap == "small") { said = "A swap partition needs the whole disk: choose another kind of swap."; return false; }
        string esp_label = d.esp[0].label;
        if (plan.layout == "manual") {
            said = "Use one partition as /boot/efi and one as /: press Change… beside each.";
            int esp = -1, root = -1;
            for (int i = 0; i < roles.length; i++) {
                if (roles[i] == "/boot/efi") esp = i;
                if (roles[i] == "/") root = i;
            }
            if (esp < 0 || root < 0) return false;
            plan.esp_id = d.parts[esp].id;
            plan.root_id = d.parts[root].id;
            esp_label = d.parts[esp].label;
            manual_review = "\n" + d.parts[root].label + " → / (erase and format as " + plan.fs.label () + ")" +
                            "\n" + esp_label + " → /boot/efi (keep files and add boot loader)";
            for (int i = 0; i < roles.length; i++) {
                if (roles[i] == "" || i == esp || i == root) continue;
                var error = plan.add_mount (d.parts[i], roles[i], modes[i]);
                if (error != null) { said = error; return false; }
            }
        } else plan.esp_id = d.esp[0].id;
        said = "The installer adds its own boot entry to " + esp_label;
        return true;
    }

    // ── the samples ──

    public void sample_erase () { pick_options ("btrfs", "auto", null); }
    public void sample_beside () { beside_choice.active = true; }
    public void sample_encrypted () { pick_options ("btrfs", "auto", "correct horse battery"); }

    public void sample_manual () {
        manual_choice.active = true;
        var d = chosen_disk ();
        if (d == null) return;
        for (int i = 0; i < d.parts.length; i++) {
            if (d.parts[i].system && !("/" in roles)) roles[i] = "/";
            else if (d.parts[i].data && d.parts[i].fstype == "") { roles[i] = "/home"; modes[i] = "ext4"; }
            else if (d.parts[i].data && d.parts[i].reusable ()) roles[i] = "/mnt/projects";
        }
        update ();
        if (!ready || plan.layout != "manual" || !plan.mounts.contains (":/mnt/projects:keep"))
            printerr ("crimson-installer: the manual sample didn't make a plan: %s\n", foot);
    }

    public void sample_change () { var d = chosen_disk (); if (d != null) change_part (d, 3); }
}

}

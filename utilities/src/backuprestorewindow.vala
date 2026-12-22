// SPDX-License-Identifier: GPL-3.0-or-later
// Backup's "Get files back" window (BACKUP-PLAN.md): the backups down the side, a day at a time, and the chosen one's
// files as in Files, each marked when it isn't on the computer now or has changed since. Restore puts the chosen
// files back (backuprestore.vala: nothing on the computer is overwritten; a different file gets the backup's beside
// it). Changing the time keeps the folder, so the same folder can be seen as it was on another day.
using Utility;

class RestoreWindow : Gtk.Window {
    private string folder;
    private string home;
    private string drive;
    private string[] names;
    private int chosen = -1;
    /// the folder shown, relative to the backup (and to the home folder)
    private string rel = "";
    private bool changed_only;
    private bool hidden;
    private bool busy;
    private bool clock24;

    private Gtk.ListBox timeline = new Gtk.ListBox ();
    private Gtk.ListBox files = new Gtk.ListBox ();
    private Gtk.Box list_holder = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Label where = new Gtk.Label ("");
    private Gtk.Button up;
    private Gtk.Label status = new Gtk.Label ("");
    private Gtk.Button restore;
    private Gtk.Button open_b;
    private Gtk.ProgressBar bar = new Gtk.ProgressBar ();
    private string[] shown = {};

    /// `folder`: this computer's backups on the drive (each a dated folder in it).
    public RestoreWindow (Gtk.Window? parent, string folder, string home, string drive, bool clock24) {
        Object (title: "Get files back", transient_for: parent);
        set_default_size (980, 640);
        this.folder = folder;
        this.home = home;
        this.drive = drive;
        this.clock24 = clock24;
        names = backup_names (list_names (folder));

        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        b.margin_start = 18; b.margin_end = 18; b.margin_top = 16; b.margin_bottom = 18;
        var t = new Gtk.Label ("Get files back");
        t.add_css_class ("h1");
        t.xalign = 0;
        b.append (t);
        b.append (Crimson.muted ("From “%s”. Choose a time on the left, then what to put back. Nothing on this computer is overwritten: a file that's different now gets the backup's copy beside it.".printf (drive)));

        var cols = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);
        cols.vexpand = true;
        // the backups, newest first, under their days
        var left = Crimson.panel (Gtk.Orientation.VERTICAL, 6);
        left.width_request = 250;
        left.append (Crimson.kicker ("Backups"));
        timeline.add_css_class ("navigation-sidebar");
        timeline.selection_mode = Gtk.SelectionMode.SINGLE;
        var now = new DateTime.now_local ();
        for (int i = names.length - 1; i >= 0; i--) {
            var when = backup_time (names[i]);
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            row.margin_top = 4; row.margin_bottom = 4; row.margin_start = 4;
            var l = new Gtk.Label (clock_text (when, clock24));
            l.xalign = 0;
            l.hexpand = true;
            row.append (l);
            if (i == names.length - 1) row.append (Crimson.badge ("Newest"));
            timeline.append (row);
        }
        timeline.set_header_func ((row, before) => {
            var day = backup_day (backup_time (names[names.length - 1 - row.get_index ()]), now);
            if (before != null && backup_day (backup_time (names[names.length - 1 - before.get_index ()]), now) == day) { row.set_header (null); return; }
            var k = Crimson.kicker (day);
            k.margin_top = before == null ? 2 : 10;
            k.margin_start = 6;
            row.set_header (k);
        });
        timeline.row_selected.connect ((row) => {
            if (row == null) return;
            chosen = names.length - 1 - row.get_index ();
            // the same folder as it was then, or the nearest one that was there
            while (rel != "" && !FileUtils.test (Path.build_filename (backup_path (), rel), FileTest.IS_DIR)) rel = parent_of (rel);
            fill ();
        });
        var ts = new Gtk.ScrolledWindow ();
        ts.hscrollbar_policy = Gtk.PolicyType.NEVER;
        ts.vexpand = true;
        ts.child = timeline;
        left.append (ts);
        cols.append (left);

        // the chosen backup's files
        var right = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        right.hexpand = true;
        var bar_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        up = new Gtk.Button.from_icon_name ("go-up-symbolic");
        up.add_css_class ("flat");
        up.tooltip_text = "Up a folder (Backspace)";
        up.clicked.connect (go_up);
        bar_row.append (up);
        where.add_css_class ("heading");
        where.xalign = 0;
        where.hexpand = true;
        where.ellipsize = Pango.EllipsizeMode.START;
        bar_row.append (where);
        var only = new Gtk.CheckButton.with_label ("Only what's changed or gone");
        only.toggled.connect (() => { changed_only = only.active; fill (); });
        bar_row.append (only);
        var hid = new Gtk.CheckButton.with_label ("Hidden files");
        hid.tooltip_text = "Settings and other files whose names start with a dot";
        hid.toggled.connect (() => { hidden = hid.active; fill (); });
        bar_row.append (hid);
        right.append (bar_row);
        files.selection_mode = Gtk.SelectionMode.MULTIPLE;
        files.activate_on_single_click = false;
        files.add_css_class ("navigation-sidebar");
        files.selected_rows_changed.connect (update_buttons);
        files.row_activated.connect ((row) => {
            var name = shown[row.get_index ()];
            var r = rel == "" ? name : Path.build_filename (rel, name);
            if (FileUtils.test (Path.build_filename (backup_path (), r), FileTest.IS_DIR) && !FileUtils.test (Path.build_filename (backup_path (), r), FileTest.IS_SYMLINK)) {
                rel = r;
                fill ();
            }
        });
        var fs = new Gtk.ScrolledWindow ();
        fs.hscrollbar_policy = Gtk.PolicyType.NEVER;
        fs.vexpand = true;
        fs.child = list_holder;
        right.append (fs);
        cols.append (right);
        b.append (cols);

        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        words.hexpand = true;
        words.valign = Gtk.Align.CENTER;
        status.add_css_class ("caption");
        status.xalign = 0;
        status.wrap = true;
        words.append (status);
        bar.visible = false;
        words.append (bar);
        foot.append (words);
        open_b = raised_key ("Open in Files");
        open_b.tooltip_text = "This folder as it was then, in Files";
        open_b.clicked.connect (() => show_folder (this, Path.build_filename (backup_path (), rel)));
        foot.append (open_b);
        restore = raised_key ("Restore", true);
        restore.clicked.connect (() => do_restore.begin ());
        foot.append (restore);
        b.append (foot);
        child = glass_page (this, b, foot);

        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if (k == Gdk.Key.Escape && !busy) { close (); return true; }
            if (k == Gdk.Key.BackSpace && !busy) { go_up (); return true; }
            if (k == Gdk.Key.h && (m & Gdk.ModifierType.CONTROL_MASK) != 0) { hid.active = !hid.active; return true; }
            return false;
        });
        ((Gtk.Widget) this).add_controller (keys);

        if (names.length == 0) {
            list_holder.append (Crimson.empty_state ("document-open-recent-symbolic", "No backups on “%s” yet".printf (drive), "Press Back up now in Backup to make the first."));
            restore.sensitive = false;
            open_b.sensitive = false;
            return;
        }
        timeline.select_row (timeline.get_row_at_index (0));
    }

    private string backup_path () { return Path.build_filename (folder, names[chosen]); }

    private static string parent_of (string r) { var p = Path.get_dirname (r); return p == "." ? "" : p; }

    private void go_up () {
        if (rel == "") return;
        rel = parent_of (rel);
        fill ();
    }

    /// The chosen backup's folder `rel`: folders first, then by name.
    private void fill () {
        if (chosen < 0) return;
        Gtk.Widget? c;
        while ((c = list_holder.get_first_child ()) != null) list_holder.remove (c);
        while ((c = files.get_first_child ()) != null) files.remove (c);
        up.sensitive = rel != "";
        where.label = rel == "" ? "Home" : "Home › " + string.joinv (" › ", rel.split ("/"));
        var dir = Path.build_filename (backup_path (), rel);
        var entries = new GenericArray<string> ();
        foreach (var n in list_names (dir)) {
            if (rel == "" && n == BACKUP_APPS) continue;
            if (!hidden && n.has_prefix (".")) continue;
            entries.add (n);
        }
        entries.sort_with_data ((a, b) => {
            bool da = FileUtils.test (Path.build_filename (dir, a), FileTest.IS_DIR), db = FileUtils.test (Path.build_filename (dir, b), FileTest.IS_DIR);
            if (da != db) return da ? -1 : 1;
            return strcmp (a.casefold ().collate_key_for_filename (), b.casefold ().collate_key_for_filename ());
        });
        shown = {};
        var now = new DateTime.now_local ();
        foreach (var n in entries.data) {
            var src = Path.build_filename (dir, n);
            var mine = Path.build_filename (home, rel, n);
            Posix.Stat s, m;
            if (Posix.lstat (src, out s) != 0) continue;
            bool is_dir = Posix.S_ISDIR (s.st_mode);
            bool there = Posix.lstat (mine, out m) == 0;
            bool changed = there && !is_dir && (m.st_size != s.st_size || m.st_mtime != s.st_mtime);
            if (changed_only && there && !changed && !is_dir) continue;
            shown += n;
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            row.margin_top = 5; row.margin_bottom = 5; row.margin_start = 4; row.margin_end = 4;
            Gtk.Image icon;
            if (is_dir) icon = new Gtk.Image.from_icon_name ("folder-symbolic");
            else icon = new Gtk.Image.from_gicon (ContentType.get_symbolic_icon (ContentType.guess (n, null, null)));
            icon.pixel_size = 18;
            row.append (icon);
            var name = new Gtk.Label (n);
            name.xalign = 0;
            name.hexpand = true;
            name.ellipsize = Pango.EllipsizeMode.MIDDLE;
            row.append (name);
            if (!there) row.append (Crimson.badge ("Not here now"));
            else if (changed) row.append (Crimson.badge ("Changed since"));
            var info = new Gtk.Label (is_dir ? "Folder" : "%s · %s".printf (drive_size ((uint64) s.st_size),
                backup_when ((int64) s.st_mtime, now, clock24)));
            info.add_css_class ("caption");
            info.width_chars = 30;
            info.xalign = 1;
            row.append (info);
            files.append (row);
        }
        if (shown.length == 0)
            list_holder.append (Crimson.empty_state ("folder-symbolic", changed_only ? "Nothing changed or gone here" : "Nothing here",
                changed_only ? "Everything in this folder is on this computer now, as it was then. Look in its folders, or choose an earlier time."
                             : "This folder was empty in that backup."));
        else list_holder.append (files);
        update_buttons ();
    }

    private void update_buttons () {
        if (busy) return;
        int n = (int) files.get_selected_rows ().length ();
        restore.label = n == 0 ? (rel == "" ? "Restore everything" : "Restore this folder") : "Restore";
        restore.sensitive = chosen >= 0 && (n > 0 || shown.length > 0);
        var when = chosen >= 0 ? backup_when (backup_time (names[chosen]).to_unix (), new DateTime.now_local (), clock24) : "";
        status.label = n == 0 ? "As it was %s. Choose files to put back, or restore the whole folder.".printf (when)
                              : "%d chosen, as %s %s.".printf (n, n == 1 ? "it was" : "they were", when);
    }

    private async void do_restore () {
        if (busy || chosen < 0) return;
        string[] rels = {};
        foreach (var row in files.get_selected_rows ()) {
            var n = shown[row.get_index ()];
            rels += rel == "" ? n : Path.build_filename (rel, n);
        }
        if (rels.length == 0) {
            if (rel == "") {
                // the whole home folder: say what that means first
                int a = yield Crimson.ask (this, "Restore everything from %s?".printf (backup_when (backup_time (names[chosen]).to_unix (), new DateTime.now_local (), clock24)),
                    "Files that aren't on this computer now are put back. Files that are different now stay as they are, with the backup's copy beside each one. This can take a while.",
                    { "Restore everything", "Cancel" }, 1, 0);
                if (a != 0) return;
                foreach (var n in list_names (backup_path ())) if (n != BACKUP_APPS) rels += n;
            } else rels += rel;
        }
        busy = true;
        restore.sensitive = false;
        open_b.sensitive = false;
        timeline.sensitive = false;
        bar.visible = true;
        bar.fraction = 0;
        status.label = "Putting files back…";
        var r = new Restore (backup_path (), home, backup_time (names[chosen]));
        r.progress.connect ((f, name) => { bar.fraction = f; status.label = "Putting back %s…".printf (name); });
        yield r.run (rels);
        busy = false;
        bar.visible = false;
        timeline.sensitive = true;
        open_b.sensitive = true;
        fill ();
        status.label = r.summary ();
        var place = r.first_place != null ? Path.get_dirname (r.first_place) : Path.build_filename (home, rel);
        int a = yield Crimson.ask (this, r.failed > 0 && r.put + r.beside == 0 ? "The files couldn't be put back" : "Your files are back",
                                   r.summary (), { "Show in Files", "Close" }, 1, 0);
        if (a == 0) show_folder (this, place);
    }
}

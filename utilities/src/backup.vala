// SPDX-License-Identifier: GPL-3.0-or-later
// Backup (BACKUP-PLAN.md): the home folder, every hour, to an external drive the person chooses; old backups kept and
// thinned; each one a plain dated folder readable without this app. The window chooses the drive (preparing it, and
// encrypting it if the person asks), says where things stand, starts a backup, opens old ones to get files back, and
// lists what happened. The backups themselves are made by `crimson-backup run` (backuprun.vala), so one carries on
// when the window is closed, and the hourly timer and the plug-in watcher make them the same way.
//   crimson-backup                   the window
//   crimson-backup --restore-all     after a reinstall (Welcome offers it): everything back from a backup, and the apps
//   crimson-backup run [--if-due]    one backup, if the drive is plugged in (the timer passes --if-due)
//   crimson-backup watch             from sign-in: a backup as soon as the drive is plugged in, when one is due
using Utility;

int main (string[] args) {
    int code = backup_command (args);
    if (code >= 0) return code;
    bool everything = false;
    string[] rest = {};
    foreach (var a in args) { if (a == "--restore-all") everything = true; else rest += a; }
    return Utility.run ("org.redstaros.Backup", rest, (app, sample) => new BackupWindow (app, sample, everything));
}

class BackupWindow : Gtk.ApplicationWindow {
    private bool sample;
    private BackupSettings settings;
    private BackupHistory history;
    private GenericArray<Disk> disks = new GenericArray<Disk> ();
    private bool disks_known;
    /// why the drives can't be listed (UDisks2 isn't there), or null
    private string? disks_error;
    /// the chosen drive, when it's plugged in
    private Disk? drive;
    private DiskPart? part;
    /// what the running backup says (polled from its file in the runtime folder)
    private int run_percent = -1;
    private string run_text = "";
    private bool running;
    private bool busy;

    private Gtk.Stack pages = new Gtk.Stack ();
    private Gtk.Button nav_backups;
    private Gtk.Button nav_history;
    private Gtk.Box backups_page = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
    private Gtk.Box history_page = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.Label status = status_line ();
    /// the drive chosen in the list of drives, before "Use this drive"
    private DiskPart? picked;
    private Disk? picked_disk;

    private uint poll;
    private uint reload_soon;
    private uint subscription;
    private DBusConnection? system_bus;

    /// after a reinstall: the whole home folder back (Welcome's "Restore from a backup")
    private bool everything;
    private Gtk.Box everything_page = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
    private Gtk.Box side;
    /// the backups found on the drives that are open, and the drives that are locked
    private GenericArray<BackupSet> sets = new GenericArray<BackupSet> ();
    private BackupSet? set_chosen;
    private string[] mount_tried = {};
    /// the whole-home restore: -1 not started, 0–100 running, 101 done
    private int all_percent = -1;
    private string all_text = "";
    private string[] apps_back = {};
    private string apps_text = "";

    public BackupWindow (Gtk.Application app, bool sample, bool everything = false) {
        Object (application: app, title: everything ? "Restore from a backup" : "Backup");
        this.everything = everything;
        set_default_size (900, 640);
        this.sample = sample;
        settings = sample ? new BackupSettings () : BackupSettings.load ();
        history = sample ? new BackupHistory () : BackupHistory.load ();

        Crimson.glass_window (this);
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        Gtk.Box actions;
        var head = header ("backup", "Backup", out actions);
        head.margin_start = 18; head.margin_end = 16; head.margin_top = 12; head.margin_bottom = 12;
        Crimson.on_glass (head);
        b.append (head);
        var cols = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        cols.vexpand = true;
        side = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        side.width_request = 180;
        nav_backups = Crimson.nav ("Backups");
        nav_history = Crimson.nav ("History");
        nav_backups.clicked.connect (() => show_page ("backups"));
        nav_history.clicked.connect (() => show_page ("history"));
        side.append (nav_backups);
        side.append (nav_history);
        side.margin_start = 10; side.margin_end = 10;
        Crimson.on_glass (side);
        cols.append (side);

        pages.hexpand = true;
        pages.add_named (scrolled (backups_page), "backups");
        pages.add_named (scrolled (history_page), "history");
        pages.add_named (scrolled (everything_page), "everything");
        cols.append (Crimson.deck_sheet (pages, everything ? "under-bar" : "under-bar beside"));
        b.append (cols);
        child = b;
        show_page ("backups");
        if (everything) { side.visible = false; pages.visible_child_name = "everything"; }

        if (sample) { fill_sample (); return; }
        fill ();
        watch ();
        reload.begin ();
        // the running backup's progress, and the end of one started elsewhere (the timer)
        poll = Timeout.add (1000, () => { follow (); return GLib.Source.CONTINUE; });
        follow ();
        close_request.connect (() => {
            if (poll != 0) GLib.Source.remove (poll);
            if (reload_soon != 0) GLib.Source.remove (reload_soon);
            if (system_bus != null && subscription != 0) system_bus.signal_unsubscribe (subscription);
            return false;
        });
    }

    private static Gtk.Widget scrolled (Gtk.Widget content) {
        var s = new Gtk.ScrolledWindow ();
        s.hscrollbar_policy = Gtk.PolicyType.NEVER;
        s.vexpand = true;
        // inside the scroller, whose edge would cut the panels' shadows off
        content.margin_start = 18; content.margin_end = 18; content.margin_top = 14; content.margin_bottom = 14;
        s.child = content;
        return s;
    }

    private void show_page (string name) {
        pages.visible_child_name = name;
        if (name == "backups") { nav_backups.add_css_class ("on"); nav_history.remove_css_class ("on"); }
        else { nav_history.add_css_class ("on"); nav_backups.remove_css_class ("on"); }
    }

    // ── what's going on ──

    /// UDisks2's news (a drive plugged in or out, unlocked, opened): the drives again, once things settle.
    private void watch () {
        Bus.get.begin (BusType.SYSTEM, null, (o, r) => {
            try {
                system_bus = Bus.get.end (r);
                subscription = system_bus.signal_subscribe (UDISKS, null, null, null, null, DBusSignalFlags.NONE, (c, s, obj, ifn, sig, args) => {
                    if (reload_soon != 0) GLib.Source.remove (reload_soon);
                    reload_soon = Timeout.add (700, () => { reload_soon = 0; if (!busy) reload.begin (); return GLib.Source.REMOVE; });
                });
            } catch (Error e) { }
        });
    }

    private async void reload () {
        try { disks = yield list_disks (); disks_known = true; disks_error = null; }
        catch (Error e) {
            disks = new GenericArray<Disk> ();
            disks_known = false;
            disks_error = "Backup needs udisks2 to find drives. Install it from Software (or with 'sudo pacman -S udisks2'), then open Backup again. (%s)".printf (e.message);
        }
        Disk? d;
        part = find_backup_part (disks, settings, out d);
        drive = d;
        if (everything && all_percent < 0) yield find_sets ();
        fill ();
    }

    /// The running backup, from its file: progress while it runs, and the history again once it's done.
    private void follow () {
        var o = backup_running ();
        bool was = running;
        running = o != null;
        if (running) {
            int pc = (int) o.get_int_member_with_default ("percent", 0);
            var text = o.get_string_member_with_default ("text", "");
            if (!was || pc != run_percent || text != run_text) {
                run_percent = pc;
                run_text = text;
                fill ();
            }
        } else if (was) {
            history = BackupHistory.load ();
            run_percent = -1;
            reload.begin ();
        }
    }

    private BackupState state () {
        int64 now = new DateTime.now_local ().to_unix ();
        return backup_state (settings, history.last, history.last_good, part != null, part != null && part.locked, running, now);
    }

    // ── the pages ──

    private void clear (Gtk.Box box) {
        Gtk.Widget? c;
        while ((c = box.get_first_child ()) != null) box.remove (c);
    }

    private void fill () {
        if (everything) { fill_everything (); return; }
        clear (backups_page);
        if (!settings.chosen) fill_choose ();
        else fill_status ();
        backups_page.append (status);
        fill_history ();
    }

    private void fill_status () {
        var st = state ();
        int64 now = new DateTime.now_local ().to_unix ();
        bool clock24 = sample ? false : clock_24h ();
        var good = history.last_good;
        var last = history.last;

        var card = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var icon = new Gtk.Image.from_icon_name (st == BackupState.BACKED_UP ? "emblem-ok-symbolic"
                                                  : (st == BackupState.FAILED || st == BackupState.WARNING) ? "dialog-warning-symbolic"
                                                  : st == BackupState.LOCKED ? "channel-secure-symbolic"
                                                  : st == BackupState.RUNNING ? "folder-download-symbolic"
                                                  : "drive-removable-media-symbolic");
        icon.pixel_size = 28;
        icon.valign = Gtk.Align.CENTER;
        head.append (icon);
        var title = new Gtk.Label (backup_headline (st, settings.drive_name));
        title.add_css_class ("h1");
        title.xalign = 0;
        title.wrap = true;
        title.hexpand = true;
        head.append (title);
        card.append (head);

        // the last backup, and what happens next
        string line = good == null ? (last == null ? "No backups yet." : "No backup without reported errors yet.")
                    : "Last backup without reported errors: %s, to “%s”.".printf (backup_when (good.finished, new DateTime.from_unix_local (now), clock24), good.drive != "" ? good.drive : settings.drive_name);
        string next = "";
        switch (st) {
        case BackupState.BACKED_UP:
            next = part == null ? "The next one starts when “%s” is plugged in.".printf (settings.drive_name)
                 : settings.hourly ? "The next one starts within the hour." : "Hourly backups are off: press Back up now when you want one.";
            break;
        case BackupState.WAITING:
            next = settings.hourly ? "The next backup starts within the hour, or press Back up now." : "Press Back up now to make one.";
            break;
        case BackupState.NEEDS_DRIVE:
            next = good != null ? "The last one was %s. Backups start by themselves when it's plugged in.".printf (ago_text (good.finished, now))
                                : "The first backup starts by itself when it's plugged in.";
            break;
        case BackupState.WARNING:
            next = last != null ? last.check_text () : "";
            break;
        case BackupState.FAILED:
            next = last != null ? last.message : "";
            break;
        case BackupState.LOCKED:
            next = "Its backups are encrypted. Type its password to open it and back up.";
            break;
        default:
            break;
        }
        card.append (Crimson.muted (line));
        if (next != "") {
            var n = Crimson.muted (next);
            if (st == BackupState.FAILED || st == BackupState.WARNING) n.remove_css_class ("muted");
            card.append (n);
        }

        if (st == BackupState.RUNNING) {
            var bar = new Gtk.ProgressBar ();
            bar.fraction = run_percent.clamp (0, 100) / 100.0;
            bar.margin_top = 6;
            card.append (bar);
            var words = new Gtk.Label (run_text);
            words.add_css_class ("caption");
            words.xalign = 0;
            card.append (words);
        }

        if (st == BackupState.LOCKED) card.append (unlock_row ());

        // the room on the drive
        if (part != null && part.mount_point != null) {
            uint64 free, size;
            if (space (part.mount_point, out free, out size)) {
                // how full the drive is on a dial, with what's used under glass (DESIGN.md, "Deck keys")
                var meter = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);
                meter.margin_top = 8;
                var dial = new Gauge ("DRIVE", 88);
                dial.fraction = (double) (size - free) / size;
                dial.warn_from = 0.9;
                meter.append (dial);
                var lcd = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
                lcd.add_css_class ("lcd");
                lcd.add_css_class ("lcd-glass");
                lcd.add_css_class ("backup-lcd");
                lcd.valign = Gtk.Align.CENTER;
                var ln = new Gtk.Label ("USED");
                ln.add_css_class ("lcd-label");
                ln.xalign = 1;
                var lv = new Gtk.Label (drive_size (size - free));
                lv.add_css_class ("lcd-digits");
                lv.xalign = 1;
                lcd.append (ln);
                lcd.append (lv);
                meter.append (lcd);
                var room = new Gtk.Label ("%s of %s used on “%s”%s".printf (drive_size (size - free), drive_size (size), settings.drive_name,
                                          drive_full (free, size) ? ": the oldest backups are removed to make room" : ""));
                room.add_css_class ("caption");
                room.xalign = 0;
                room.wrap = true;
                room.hexpand = true;
                room.valign = Gtk.Align.CENTER;
                meter.append (room);
                card.append (meter);
            }
        }

        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        row.margin_top = 8;
        if (st == BackupState.RUNNING) {
            var stop = raised_key ("Stop");
            stop.clicked.connect (stop_backup);
            row.append (stop);
        } else {
            var now_b = raised_key ("Back up now", st != BackupState.LOCKED);
            now_b.sensitive = part != null && !part.locked && !busy;
            if (part == null) now_b.tooltip_text = "Plug in “%s” first".printf (settings.drive_name);
            now_b.clicked.connect (start_backup);
            row.append (now_b);
        }
        var back = raised_key ("Get files back…");
        back.clicked.connect (get_files_back);
        row.append (back);
        card.append (row);
        backups_page.append (card);

        // the settings, as sentences
        var set = Crimson.panel (Gtk.Orientation.VERTICAL, 12);
        set.append (Crimson.kicker ("Settings"));
        var hourly = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var hl = new Gtk.Label ("Back up every hour while “%s” is plugged in".printf (settings.drive_name));
        hl.xalign = 0;
        hl.wrap = true;
        hl.hexpand = true;
        hourly.append (hl);
        var sw = new Gtk.Switch ();
        sw.active = settings.hourly;
        sw.valign = Gtk.Align.CENTER;
        sw.notify["active"].connect (() => { settings.hourly = sw.active; save_settings (); });
        hl.mnemonic_widget = sw;
        hourly.append (sw);
        set.append (hourly);

        set.append (setting_row ("What's backed up", settings.what_text (), "Change…", change_what));
        var where = "“%s”%s. Every backup is a plain folder you can open in Files, on any Linux computer.".printf (
            settings.drive_name, settings.crypt_uuid != "" ? ", encrypted with a password" : "");
        set.append (setting_row ("Where", where, "Use another drive…", () => use_another.begin ()));
        backups_page.append (set);
    }

    private delegate void Act ();

    private Gtk.Widget setting_row (string label, string text, string button, owned Act act) {
        var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        words.hexpand = true;
        var l = new Gtk.Label (label);
        l.add_css_class ("heading");
        l.xalign = 0;
        words.append (l);
        words.append (Crimson.muted (text));
        r.append (words);
        var b = raised_key (button);
        b.valign = Gtk.Align.CENTER;
        b.clicked.connect (() => act ());
        r.append (b);
        return r;
    }

    /// An encrypted drive's password, typed in the window.
    private Gtk.Widget unlock_row () {
        var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        r.margin_top = 8;
        var pw = new Gtk.PasswordEntry ();
        pw.show_peek_icon = true;
        pw.placeholder_text = "Password for “%s”".printf (settings.drive_name);
        pw.width_request = 280;
        var go = raised_key ("Unlock and back up", true);
        go.sensitive = false;
        pw.changed.connect (() => go.sensitive = pw.text != "" && !busy);
        go.clicked.connect (() => unlock_and_back_up.begin (pw.text));
        pw.activate.connect (() => { if (pw.text != "") unlock_and_back_up.begin (pw.text); });
        r.append (pw);
        r.append (go);
        Idle.add (() => { pw.grab_focus (); return GLib.Source.REMOVE; });
        return r;
    }

    // ── choosing the drive ──

    private void fill_choose () {
        backups_page.append (Crimson.display ("Back up your files"));
        var intro = Crimson.muted ("Choose a drive, and Backup copies your home folder to it every hour while it's plugged in. "
                                   + "It keeps older copies too, so you can get back a file as it was last week, or everything on a new computer.");
        backups_page.append (intro);
        var k = Crimson.kicker ("Choose a drive");
        k.margin_top = 8;
        backups_page.append (k);

        var list = new Gtk.ListBox ();
        list.add_css_class ("navigation-sidebar");
        list.selection_mode = Gtk.SelectionMode.SINGLE;
        var parts = new GenericArray<DiskPart> ();
        var their = new GenericArray<Disk> ();
        foreach (var d in disks) foreach (var p in d.parts) {
            var fit = drive_fit (d, p);
            if (fit == DriveFit.NO) continue;
            parts.add (p);
            their.add (d);
            list.append (drive_row (d, p, fit));
        }
        var use = raised_key ("Use this drive", true);
        use.sensitive = false;
        list.row_selected.connect ((row) => {
            picked = row != null ? parts[row.get_index ()] : null;
            picked_disk = row != null ? their[row.get_index ()] : null;
            use.sensitive = picked != null && !busy;
        });
        list.row_activated.connect ((row) => use.activate ());
        use.clicked.connect (() => { if (picked != null) choose.begin (picked_disk, picked); });

        if (parts.length == 0) {
            var panel = Crimson.panel ();
            panel.height_request = 200;
            if (disks_error != null)
                panel.append (Crimson.empty_state ("dialog-warning-symbolic", "Backup can't see the drives", disks_error));
            else
                panel.append (Crimson.empty_state ("drive-removable-media-symbolic", disks_known ? "Plug in a drive" : "Looking for drives…",
                    "Use a USB disk with more room than your home folder. It appears here as soon as it's plugged in."));
            backups_page.append (panel);
            return;
        }
        var panel = Crimson.panel ();
        panel.append (list);
        backups_page.append (panel);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        row.append (use);
        backups_page.append (row);
        // the only one there is: chosen already, so it's one press
        if (parts.length == 1) list.select_row (list.get_row_at_index (0));
    }

    private Gtk.Widget drive_row (Disk d, DiskPart p, DriveFit fit) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        row.margin_top = 8; row.margin_bottom = 8; row.margin_start = 6; row.margin_end = 6;
        var icon = new Gtk.Image.from_icon_name (p.encrypted ? "channel-secure-symbolic"
                                                  : d.removable ? "drive-removable-media-symbolic" : "drive-harddisk-symbolic");
        icon.pixel_size = 24;
        row.append (icon);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        words.hexpand = true;
        var n = new Gtk.Label (backup_drive_name (d, p));
        n.add_css_class ("heading");
        n.xalign = 0;
        n.ellipsize = Pango.EllipsizeMode.END;
        words.append (n);
        var what = new Gtk.Label ("%s · %s%s".printf (drive_size (p.size), d.name, p.fs_type != "" && fit != DriveFit.LOCKED ? " · " + fs_name (p.fs_type) : ""));
        what.add_css_class ("caption");
        what.xalign = 0;
        what.ellipsize = Pango.EllipsizeMode.END;
        words.append (what);
        var fits = new Gtk.Label (drive_fit_text (fit, p.fs_type));
        fits.add_css_class ("caption");
        fits.xalign = 0;
        fits.wrap = true;
        words.append (fits);
        row.append (words);
        if (fit == DriveFit.READY) row.append (Crimson.badge ("Ready"));
        return row;
    }

    /// The chosen drive: unlocked, prepared or used as it is; then the first backup.
    private async void choose (Disk d, DiskPart chosen) {
        DiskPart? p = chosen;
        var fit = drive_fit (d, p);
        var name = backup_drive_name (d, p);
        if (fit == DriveFit.LOCKED) {
            var pw = yield ask_password (name);
            if (pw == null) return;
            working ("Unlocking “%s”…".printf (name));
            try { yield unlock_part (p, pw); }
            catch (Error e) { done ("Couldn't unlock “%s”: the password may be wrong. (%s)".printf (name, e.message)); return; }
            p = yield again (p.uuid);
            if (p == null) { done ("“%s” was unplugged.".printf (name)); return; }
            fit = drive_fit (d, p);
            busy = false;
            if (fit == DriveFit.ERASE) { done ("“%s” is unlocked, but what's inside isn't a Linux file system. Choose it again to erase it.".printf (name)); return; }
        }
        if (fit == DriveFit.ERASE) {
            string? passphrase;
            if (!(yield ask_erase (d, p, out passphrase))) return;
            working ("Preparing “%s”… you may be asked for the administrator password.".printf (name));
            try {
                if (d.removable && d.whole_block != null) yield format_disk (d, "ext4", "Backups", passphrase, true);
                else {
                    // one partition of a fixed disk: only that partition
                    var b = new VariantBuilder (new VariantType ("a{sv}"));
                    b.add ("{sv}", "label", new Variant.string ("Backups"));
                    b.add ("{sv}", "take-ownership", new Variant.boolean (true));
                    if (passphrase != null) {
                        b.add ("{sv}", "encrypt.passphrase", new Variant.string (passphrase));
                        b.add ("{sv}", "encrypt.type", new Variant.string ("luks2"));
                    }
                    if (p.mount_point != null) yield unmount (p);
                    yield udisks_call (p.block, "org.freedesktop.UDisks2.Block", "Format",
                                       new Variant.tuple ({ new Variant.string ("ext4"), b.end () }), 600000);
                }
            } catch (Error e) { done ("Couldn't prepare “%s”: %s".printf (name, e.message)); return; }
            // the new file system, found again on the same drive
            p = yield first_part_of (d.path);
            if (p == null) { done ("“%s” was prepared, but can't be found now. Unplug it, plug it in again, and choose it.".printf (name)); return; }
            name = backup_drive_name (d, p);
        }
        working ("Opening “%s”…".printf (name));
        string root;
        try { root = yield open_backup_part (p); }
        catch (Error e) { done ("Couldn't open “%s”: %s".printf (name, e.message)); return; }
        if (Posix.access (root, Posix.W_OK) != 0) {
            busy = false;
            int a = yield Crimson.ask (this, "Let Backup write to “%s”?".printf (name),
                "Its top folder belongs to the administrator. Allow it, and you may be asked for the administrator password. Nothing on the drive changes.",
                { "Allow", "Cancel" }, 1, 0);
            if (a != 0) { done (""); return; }
            working ("Allowing Backup to write to “%s”…".printf (name));
            try { yield take_ownership (p); }
            catch (Error e) { done ("Couldn't change who owns “%s”: %s".printf (name, e.message)); return; }
        }
        settings.drive_uuid = p.fs_uuid;
        settings.crypt_uuid = p.encrypted ? p.uuid : "";
        settings.drive_name = name;
        save_settings ();
        done ("");
        yield reload ();
        start_backup ();
    }

    /// The partition again (its state has changed), by its UUID.
    private async DiskPart? again (string uuid) {
        try { disks = yield list_disks (); } catch (Error e) { return null; }
        foreach (var d in disks) foreach (var p in d.parts) if (p.uuid == uuid) return p;
        return null;
    }

    /// A drive's partition after formatting (UDisks2 takes a moment to see it).
    private async DiskPart? first_part_of (string drive_path) {
        for (int i = 0; i < 10; i++) {
            try { disks = yield list_disks (); } catch (Error e) { return null; }
            foreach (var d in disks) if (d.path == drive_path)
                foreach (var p in d.parts) if (p.fs_type == "ext4" && !p.locked) return p;
            yield pause (500);
        }
        return null;
    }

    /// Asks before erasing a drive, offering encryption (off unless the person ticks it); false when cancelled.
    private async bool ask_erase (Disk d, DiskPart p, out string? passphrase) {
        passphrase = null;
        bool answer = false;
        string? chosen = null;
        SourceFunc resume = ask_erase.callback;
        var dlg = new Gtk.Window ();
        dlg.title = "Backup";
        dlg.modal = true;
        dlg.transient_for = this;
        dlg.resizable = false;
        dlg.default_width = 500;
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        box.margin_start = 24; box.margin_end = 24; box.margin_top = 22; box.margin_bottom = 20;
        var t = new Gtk.Label ("Erase “%s” and use it for backups?".printf (backup_drive_name (d, p)));
        t.add_css_class ("h2");
        t.xalign = 0;
        t.wrap = true;
        box.append (t);
        var warn = new Gtk.Label ("Everything on it (%s) will be erased. It can't be undone.".printf (drive_size (p.size)));
        warn.add_css_class ("danger-text");
        warn.wrap = true;
        warn.xalign = 0;
        warn.max_width_chars = 60;
        box.append (warn);
        box.append (Crimson.muted ("Backup formats it as a Linux drive (ext4), which keeps your files' permissions. Windows and Macs can't open it."));

        var encrypt = new Gtk.CheckButton.with_label ("Encrypt the backups with a password");
        encrypt.margin_top = 6;
        box.append (encrypt);
        var secret = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        secret.margin_start = 28;
        secret.visible = false;
        var pw1 = new Gtk.PasswordEntry ();
        pw1.show_peek_icon = true;
        pw1.placeholder_text = "Password";
        var pw2 = new Gtk.PasswordEntry ();
        pw2.placeholder_text = "Type it again";
        var strength = new Gtk.Label ("");
        strength.add_css_class ("caption");
        strength.xalign = 0;
        strength.wrap = true;
        var why = Crimson.muted ("Anyone who finds the drive can't read it without the password, and neither can you: keep it somewhere other than this computer. You'll type it when the drive is plugged in.");
        why.add_css_class ("caption");
        secret.append (pw1);
        secret.append (pw2);
        secret.append (strength);
        secret.append (why);
        box.append (secret);

        var buttons = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        buttons.halign = Gtk.Align.END;
        buttons.margin_top = 12;
        var go = new Gtk.Button.with_label ("Erase and use");
        go.add_css_class ("pill");
        go.add_css_class ("danger");
        var cancel = Crimson.pill ("Cancel");
        buttons.append (go);
        buttons.append (cancel);
        box.append (buttons);

        Act check = () => {
            bool usable = true;
            if (encrypt.active) {
                strength.label = password_strength (pw1.text, out usable);
                if (usable && pw2.text != "" && pw2.text != pw1.text) { strength.label = "The two passwords aren't the same."; usable = false; }
                else if (usable && pw2.text == "") usable = false;
            }
            go.sensitive = usable;
        };
        encrypt.toggled.connect (() => { secret.visible = encrypt.active; check (); if (encrypt.active) pw1.grab_focus (); });
        pw1.changed.connect (() => check ());
        pw2.changed.connect (() => check ());
        go.clicked.connect (() => { answer = true; if (encrypt.active) chosen = pw1.text; dlg.close (); });
        cancel.clicked.connect (() => dlg.close ());
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => { if (k == Gdk.Key.Escape) { dlg.close (); return true; } return false; });
        box.add_controller (keys);
        dlg.close_request.connect (() => { Idle.add ((owned) resume); return false; });
        dlg.child = Crimson.glass_page (dlg, box, null, buttons);
        dlg.present ();
        cancel.grab_focus ();       // erasing: Enter doesn't act
        yield;
        passphrase = chosen;
        return answer;
    }

    /// An encrypted drive's password, asked in a small window; null when cancelled.
    private async string? ask_password (string name) {
        string? answer = null;
        SourceFunc resume = ask_password.callback;
        var dlg = new Gtk.Window ();
        dlg.title = "Backup";
        dlg.modal = true;
        dlg.transient_for = this;
        dlg.resizable = false;
        dlg.default_width = 420;
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        box.margin_start = 24; box.margin_end = 24; box.margin_top = 22; box.margin_bottom = 20;
        var t = new Gtk.Label ("Unlock “%s”".printf (name));
        t.add_css_class ("h2");
        t.xalign = 0;
        box.append (t);
        box.append (Crimson.muted ("It's encrypted. Type the password it was given."));
        var pw = new Gtk.PasswordEntry ();
        pw.show_peek_icon = true;
        box.append (pw);
        var buttons = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        buttons.halign = Gtk.Align.END;
        buttons.margin_top = 8;
        var go = raised_key ("Unlock", true);
        var cancel = raised_key ("Cancel");
        go.clicked.connect (() => { answer = pw.text; dlg.close (); });
        pw.activate.connect (() => { if (pw.text != "") { answer = pw.text; dlg.close (); } });
        cancel.clicked.connect (() => dlg.close ());
        buttons.append (go);
        buttons.append (cancel);
        box.append (buttons);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => { if (k == Gdk.Key.Escape) { dlg.close (); return true; } return false; });
        box.add_controller (keys);
        dlg.close_request.connect (() => { Idle.add ((owned) resume); return false; });
        dlg.child = Crimson.glass_page (dlg, box, null, buttons);
        dlg.present ();
        pw.grab_focus ();
        yield;
        return answer != null && answer != "" ? answer : null;
    }

    private async void use_another () {
        int a = yield Crimson.ask (this, "Stop backing up to “%s”?".printf (settings.drive_name),
            "The backups already on it stay there, and you can still open them in Files. Then choose another drive.",
            { "Choose another drive", "Cancel" }, 1, 0);
        if (a != 0) return;
        settings.drive_uuid = "";
        settings.crypt_uuid = "";
        settings.drive_name = "";
        save_settings ();
        part = null;
        drive = null;
        fill ();
    }

    // ── backing up ──

    private void start_backup () {
        if (running) return;
        try {
            // the program itself, in the background: the backup carries on if the window is closed
            var exe = FileUtils.read_link ("/proc/self/exe");
            var p = new Subprocess.newv ({ exe, "run" }, SubprocessFlags.NONE);
            p.wait_async.begin (null, (o, r) => { try { p.wait_async.end (r); } catch (Error e) { } follow (); });
            running = true;
            run_percent = 0;
            run_text = "Getting ready…";
            status.label = "";
            fill ();
        } catch (Error e) { status.label = "Couldn't start the backup: %s".printf (e.message); }
    }

    private void stop_backup () {
        var o = backup_running ();
        if (o == null) return;
        Posix.kill ((int) o.get_int_member ("pid"), Posix.Signal.TERM);
        run_text = "Stopping…";
        fill ();
    }

    private async void unlock_and_back_up (string password) {
        if (part == null) return;
        working ("Unlocking “%s”…".printf (settings.drive_name));
        try { yield unlock_part (part, password); }
        catch (Error e) {
            done ("That password didn't open “%s”. Check it and try again.".printf (settings.drive_name));
            return;
        }
        done ("");
        yield reload ();
        start_backup ();
    }

    private void working (string text) {
        busy = true;
        status.label = text;
        fill ();
    }

    private void done (string text) {
        busy = false;
        status.label = text;
        fill ();
    }

    private void save_settings () {
        if (sample) return;
        try { settings.save (); } catch (Error e) { status.label = "Couldn't save the settings: %s".printf (e.message); }
    }

    // ── what's backed up ──

    private void change_what () {
        var dlg = new Gtk.Window ();
        dlg.title = "Backup";
        dlg.modal = true;
        dlg.transient_for = this;
        dlg.default_width = 500;
        dlg.default_height = 440;
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        box.margin_start = 24; box.margin_end = 24; box.margin_top = 22; box.margin_bottom = 20;
        var t = new Gtk.Label ("What's backed up");
        t.add_css_class ("h2");
        t.xalign = 0;
        box.append (t);
        box.append (Crimson.muted ("Your whole home folder, except caches and the Trash, which programs make again by themselves."));
        var dl = new Gtk.CheckButton.with_label ("Back up Downloads too");
        dl.active = settings.include_downloads;
        dl.toggled.connect (() => { settings.include_downloads = dl.active; save_settings (); fill (); });
        box.append (dl);
        var k = Crimson.kicker ("Left out");
        k.margin_top = 8;
        box.append (k);
        var list = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        var sc = new Gtk.ScrolledWindow ();
        sc.vexpand = true;
        sc.hscrollbar_policy = Gtk.PolicyType.NEVER;
        sc.child = list;
        box.append (sc);
        Act fill_list = null;
        fill_list = () => {
            clear (list);
            if (settings.leave_out.length == 0) {
                list.append (Crimson.muted ("Nothing else. Leave out a large folder that's kept elsewhere, such as virtual machines or a game library, to save room."));
                return;
            }
            var home = Environment.get_home_dir ();
            foreach (var f in settings.leave_out) {
                var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
                var shown = f.has_prefix (home + "/") ? "~" + f.substring (home.length) : f;
                var l = new Gtk.Label (shown);
                l.xalign = 0;
                l.hexpand = true;
                l.ellipsize = Pango.EllipsizeMode.MIDDLE;
                r.append (l);
                var rm = new Gtk.Button.with_label ("Back it up");
                rm.add_css_class ("flat");
                var gone = f;
                rm.clicked.connect (() => {
                    string[] kept = {};
                    foreach (var x in settings.leave_out) if (x != gone) kept += x;
                    settings.leave_out = kept;
                    save_settings ();
                    fill_list ();
                    fill ();
                });
                r.append (rm);
                list.append (r);
            }
        };
        fill_list ();
        var buttons = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        buttons.margin_top = 8;
        var add = raised_key ("Leave out a folder…");
        add.hexpand = true;
        add.halign = Gtk.Align.START;
        add.clicked.connect (() => {
            var fd = new Gtk.FileDialog ();
            fd.title = "Leave out a folder";
            fd.initial_folder = File.new_for_path (Environment.get_home_dir ());
            fd.select_folder.begin (dlg, null, (o, r) => {
                try {
                    var f = fd.select_folder.end (r);
                    var path = f.get_path ();
                    var home = Environment.get_home_dir ();
                    if (path == null || !path.has_prefix (home + "/")) {
                        Crimson.tell.begin (dlg, "That folder isn't backed up anyway", "Only what's in your home folder is backed up.");
                        return;
                    }
                    if (path in settings.leave_out) return;
                    string[] more = settings.leave_out;
                    more += path;
                    settings.leave_out = more;
                    save_settings ();
                    fill_list ();
                    fill ();
                } catch (Error e) { }
            });
        });
        var close = raised_key ("Done", true);
        close.clicked.connect (() => dlg.close ());
        buttons.append (add);
        buttons.append (close);
        box.append (buttons);
        dlg.child = Crimson.glass_page (dlg, box, null, buttons);
        dlg.present ();
        close.grab_focus ();
    }

    // ── getting files back ──

    /// The "Get files back" window, on this computer's backups on the drive.
    private void get_files_back () {
        if (sample) { open_sample_restore (); return; }
        if (part == null || part.locked || part.mount_point == null) {
            Crimson.tell.begin (this, part != null && part.locked ? "Unlock “%s” first".printf (settings.drive_name) : "Plug in “%s”".printf (settings.drive_name),
                "Its backups can be looked through once it's open.");
            return;
        }
        var folder = Path.build_filename (part.mount_point, BACKUP_TOP, backup_owner (Environment.get_host_name (), Environment.get_user_name ()));
        new RestoreWindow (this, folder, Environment.get_home_dir (), settings.drive_name, clock_24h ()).present ();
    }

    /// The sample's window: a few backups of a made-up home folder, in the temporary folder.
    private void open_sample_restore () {
        var root = Path.build_filename (Environment.get_tmp_dir (), "crimson-backup-sample");
        var home = Path.build_filename (root, "home");
        var folder = Path.build_filename (root, "drive", BACKUP_TOP, "laptop - ana");
        var now = new DateTime.now_local ();
        string[] files = { "Documents/Speech for the 1st of May.odt", "Documents/Budget 2027.ods", "Documents/Drafts/Leaflet.odt",
                           "Pictures/March.jpg", "Pictures/Banner.png", "Music/Internationale.ogg", "Notes.txt" };
        for (int i = 0; i < 8; i++) {
            var b = Path.build_filename (folder, backup_stamp (now.add_hours (-i * 9)));
            foreach (var f in files) {
                var p = Path.build_filename (b, f);
                DirUtils.create_with_parents (Path.get_dirname (p), 0755);
                try { FileUtils.set_contents (p, "%s, %d".printf (f, i % 3)); } catch (Error e) { }
            }
        }
        foreach (var f in files) {
            if (f.has_prefix ("Documents/Drafts") || f.has_prefix ("Music")) continue;
            var p = Path.build_filename (home, f);
            DirUtils.create_with_parents (Path.get_dirname (p), 0755);
            try { FileUtils.set_contents (p, f == "Notes.txt" ? "changed today" : "%s, 0".printf (f)); } catch (Error e) { }
        }
        new RestoreWindow (this, folder, home, "Red drive", false).present ();
    }

    private static string capital (string s) { return s.length > 0 ? s.substring (0, 1).up () + s.substring (1) : s; }

    // ── everything back, after a reinstall ──

    private void fill_everything () {
        clear (everything_page);
        everything_page.append (Crimson.display ("Restore from a backup"));
        everything_page.append (Crimson.muted ("Plug in the drive with your backups. Your files are copied back into your home folder, "
                                               + "and the apps you had can be installed again."));
        if (all_percent >= 0) { fill_restoring (); return; }

        var k = Crimson.kicker ("Backups found");
        k.margin_top = 8;
        everything_page.append (k);
        var panel = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        var list = new Gtk.ListBox ();
        list.add_css_class ("navigation-sidebar");
        var now = new DateTime.now_local ();
        bool clock24 = sample ? false : clock_24h ();
        foreach (var bs in sets) {
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
            row.margin_top = 8; row.margin_bottom = 8; row.margin_start = 6; row.margin_end = 6;
            var icon = new Gtk.Image.from_icon_name ("computer-symbolic");
            icon.pixel_size = 24;
            row.append (icon);
            var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            words.hexpand = true;
            var n = new Gtk.Label (backup_owner_text (bs.owner));
            n.add_css_class ("heading");
            n.xalign = 0;
            words.append (n);
            var c = new Gtk.Label ("Newest backup %s · %d %s · on “%s”".printf (backup_when (backup_time (bs.newest).to_unix (), now, clock24),
                                   bs.names.length, bs.names.length == 1 ? "backup" : "backups", bs.drive));
            c.add_css_class ("caption");
            c.xalign = 0;
            c.wrap = true;
            words.append (c);
            row.append (words);
            list.append (row);
        }
        var go = raised_key ("Restore my files", true);
        go.sensitive = false;
        list.row_selected.connect ((r) => {
            set_chosen = r != null ? sets[r.get_index ()] : null;
            go.sensitive = set_chosen != null && !busy;
        });
        go.clicked.connect (() => restore_everything.begin ());
        if (sets.length > 0) panel.append (list);
        // drives that might hold backups but can't be read yet
        foreach (var d in disks) foreach (var p in d.parts) {
            if (drive_fit (d, p) != DriveFit.LOCKED) continue;
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
            var icon = new Gtk.Image.from_icon_name ("channel-secure-symbolic");
            icon.pixel_size = 24;
            row.append (icon);
            var l = Crimson.muted ("“%s” is encrypted. Unlock it to look for backups on it.".printf (backup_drive_name (d, p)));
            l.hexpand = true;
            row.append (l);
            var u = raised_key ("Unlock…");
            var dd = d;
            var pp = p;
            u.clicked.connect (() => unlock_to_look.begin (dd, pp));
            row.append (u);
            panel.append (row);
        }
        if (panel.get_first_child () == null)
            panel.append (Crimson.empty_state ("drive-removable-media-symbolic", disks_known ? "No backups found" : "Looking for backups…",
                disks_error ?? "Plug in the drive you backed up to. Backups appear here as soon as it's open."));
        everything_page.append (panel);
        if (sets.length > 0) {
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            row.append (go);
            everything_page.append (row);
            var note = Crimson.muted ("The newest backup is used. Files in your home folder with the same names are replaced by the backup's; everything else stays.");
            note.add_css_class ("caption");
            everything_page.append (note);
            list.select_row (list.get_row_at_index (0));
        }
        everything_page.append (status);
    }

    private void fill_restoring () {
        var card = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        if (all_percent <= 100) {
            var t = new Gtk.Label ("Putting your files back…");
            t.add_css_class ("h2");
            t.xalign = 0;
            card.append (t);
            var bar = new Gtk.ProgressBar ();
            bar.fraction = all_percent / 100.0;
            card.append (bar);
            var w = new Gtk.Label (all_text);
            w.add_css_class ("caption");
            w.xalign = 0;
            card.append (w);
            everything_page.append (card);
            return;
        }
        var t = new Gtk.Label (all_text);
        t.add_css_class ("h2");
        t.xalign = 0;
        t.wrap = true;
        card.append (t);
        card.append (Crimson.muted ("Sign out and back in, so every app reads its settings again."));
        if (apps_back.length > 0 || apps_text != "") {
            var k = Crimson.kicker ("Your apps");
            k.margin_top = 8;
            card.append (k);
            if (apps_text != "") card.append (Crimson.muted (apps_text));
            if (apps_back.length > 0) {
                string[] few = {};
                for (int i = 0; i < apps_back.length && i < 8; i++) few += apps_back[i];
                var more = apps_back.length > 8 ? " and %d more".printf (apps_back.length - 8) : "";
                card.append (Crimson.muted ("%d %s you had %s installed here: %s%s.".printf (apps_back.length, apps_back.length == 1 ? "app" : "apps",
                    apps_back.length == 1 ? "isn't" : "aren't", string.joinv (", ", few), more)));
                var inst = raised_key (apps_back.length == 1 ? "Install it" : "Install them", true);
                inst.halign = Gtk.Align.START;
                inst.sensitive = !busy;
                inst.clicked.connect (() => install_apps.begin ());
                card.append (inst);
            }
        }
        if (set_chosen != null) {
            var keep = raised_key ("Back up to “%s” from now on".printf (set_chosen.drive));
            keep.halign = Gtk.Align.START;
            keep.margin_top = 8;
            keep.clicked.connect (() => keep_backing_up.begin ());
            card.append (keep);
        }
        everything_page.append (card);
        everything_page.append (status);
    }

    /// Opens the drives that may hold backups (not the computer's own), and lists what's on them.
    private async void find_sets () {
        var found = new GenericArray<BackupSet> ();
        foreach (var d in disks) foreach (var p in d.parts) {
            if (drive_fit (d, p) != DriveFit.READY) continue;
            if (p.mount_point == null && !(p.fs_block in mount_tried)) {
                mount_tried += p.fs_block;
                try { p.mount_point = yield mount (p); } catch (Error e) { continue; }
            }
            if (p.mount_point == null) continue;
            var bs = backup_sets (p.mount_point, backup_drive_name (d, p));
            foreach (var x in bs) found.add (x);
        }
        found.sort ((a, b) => strcmp (b.newest, a.newest));
        sets = found;
    }

    private async void unlock_to_look (Disk d, DiskPart p) {
        var pw = yield ask_password (backup_drive_name (d, p));
        if (pw == null) return;
        status.label = "Unlocking…";
        try { yield unlock_part (p, pw); }
        catch (Error e) { status.label = "That password didn't open “%s”. Check it and try again.".printf (backup_drive_name (d, p)); return; }
        status.label = "";
        yield reload ();
    }

    private async void restore_everything () {
        if (set_chosen == null) return;
        var bs = set_chosen;
        var when = backup_when (backup_time (bs.newest).to_unix (), new DateTime.now_local (), clock_24h ());
        int a = yield Crimson.ask (this, "Restore your files from %s?".printf (when),
            "Files in your home folder with the same names are replaced by the backup's. Anything else in your home folder stays.",
            { "Restore", "Cancel" }, 1, 0);
        if (a != 0) return;
        busy = true;
        all_percent = 0;
        all_text = "Starting…";
        fill ();
        var home = Environment.get_home_dir ();
        int code = yield rsync_with_progress (restore_all_args (bs.newest_path, home), new Cancellable (), (pc) => {
            all_percent = pc;
            all_text = "%d%% · from “%s”".printf (pc, bs.drive);
            fill ();
        });
        busy = false;
        all_percent = 101;
        if (!rsync_worked (code)) {
            all_percent = -1;
            status.label = "The restore stopped: %s Files already put back stay; press Restore my files to carry on.".printf (rsync_error (code));
            fill ();
            return;
        }
        all_text = code == 0 ? "Your files are back, as they were %s.".printf (when)
                             : "Your files are back, as they were %s, except a few that couldn't be read from the drive.".printf (when);
        apps_back = reinstallable_apps (bs.newest_path);
        fill ();
    }

    private async void install_apps () {
        busy = true;
        apps_text = "Installing %d apps… you'll be asked for the administrator password. This can take a while.".printf (apps_back.length);
        fill ();
        string[] argv = { "pkexec", "pacman", "-S", "--needed", "--noconfirm" };
        foreach (var n in apps_back) argv += n;
        string said;
        int code = yield run_to_end (argv, 3 * 3600, out said);
        busy = false;
        if (code == 0) { apps_text = "Your apps are installed."; apps_back = {}; }
        else apps_text = "The apps couldn't be installed (%d). Try again, or install them in Software. %s".printf (code, said.length > 300 ? said.substring (0, 300) : said);
        fill ();
    }

    /// The drive the backups came from, chosen for the backups from now on.
    private async void keep_backing_up () {
        foreach (var d in disks) foreach (var p in d.parts) {
            if (p.mount_point == null || set_chosen == null || !set_chosen.folder.has_prefix (p.mount_point + "/")) continue;
            settings.drive_uuid = p.fs_uuid;
            settings.crypt_uuid = p.encrypted ? p.uuid : "";
            settings.drive_name = backup_drive_name (d, p);
            save_settings ();
            everything = false;
            side.visible = true;
            title = "Backup";
            show_page ("backups");
            yield reload ();
            start_backup ();
            return;
        }
        status.label = "“%s” can't be found now. Choose it in Backup.".printf (set_chosen != null ? set_chosen.drive : "");
    }

    // ── the history ──

    private void fill_history () {
        clear (history_page);
        history_page.append (Crimson.display ("History"));
        if (history.items.length == 0) {
            var panel = Crimson.panel ();
            panel.height_request = 220;
            panel.append (Crimson.empty_state ("document-open-recent-symbolic", "No backups yet",
                "Each backup is listed here, with what was checked after it."));
            history_page.append (panel);
            return;
        }
        var now = new DateTime.now_local ();
        bool clock24 = sample ? false : clock_24h ();
        var panel = Crimson.panel (Gtk.Orientation.VERTICAL, 0);
        int shown = 0;
        foreach (var r in history.items.data) {
            if (shown++ >= 100) break;
            if (shown > 1) panel.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
            row.margin_top = 10; row.margin_bottom = 10;
            var icon = new Gtk.Image.from_icon_name (r.clean ? "emblem-ok-symbolic" : "dialog-warning-symbolic");
            icon.pixel_size = 18;
            icon.valign = Gtk.Align.START;
            row.append (icon);
            var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            words.hexpand = true;
            var title = new Gtk.Label ("%s%s".printf (capital (backup_when (r.started, now, clock24)), r.ok ? "" : ": didn't finish"));
            title.add_css_class ("heading");
            title.xalign = 0;
            words.append (title);
            var detail = r.check_text ();
            if (r.ok && r.finished > r.started) detail += " Took %s.".printf (took_text (r.finished - r.started));
            var d = Crimson.muted (detail);
            d.add_css_class ("caption");
            words.append (d);
            row.append (words);
            if (r.drive != "") {
                var on = new Gtk.Label (r.drive);
                on.add_css_class ("caption");
                on.valign = Gtk.Align.START;
                row.append (on);
            }
            panel.append (row);
        }
        history_page.append (panel);
    }

    // ── the sample: a laptop backing up to a 1 TB drive ──

    private string[] sample_names () {
        var now = new DateTime.now_local ();
        string[] n = {};
        for (int i = 30; i >= 0; i--) n += backup_stamp (now.add_hours (-i * 5));
        return n;
    }

    private void fill_sample () {
        settings.drive_uuid = "sample";
        settings.drive_name = "Red drive";
        settings.leave_out = { Path.build_filename (Environment.get_home_dir (), "VMs") };
        var now = new DateTime.now_local ().to_unix ();
        string[] notes = { "", "", "", "Some files couldn't be read, and weren't backed up.", "" };
        for (int i = 6; i >= 0; i--) {
            var r = new BackupRecord ();
            r.started = now - i * 3600 - 3 * 60;
            r.finished = r.started + (i == 6 ? 41 * 60 : 70 + i * 9);
            r.ok = i != 4;
            r.drive = "Red drive";
            r.checked = 100;
            r.message = r.ok ? notes[i % notes.length] : rsync_error (12);
            history.add (r);
        }
        var d = new Disk ();
        d.name = "WD Elements"; d.removable = true; d.size = 1000204886016;
        var p = new DiskPart ();
        p.label = "Red drive"; p.fs_type = "ext4"; p.uuid = "sample"; p.size = d.size;
        p.mount_point = Environment.get_home_dir ();     // for the room on the drive: this computer's own
        d.parts.add (p);
        drive = d;
        part = p;
        if (everything) {
            var bs = new BackupSet ();
            bs.owner = "laptop - ana";
            bs.drive = "Red drive";
            bs.names = sample_names ();
            sets.add (bs);
            disks_known = true;
        }
        fill ();
    }
}

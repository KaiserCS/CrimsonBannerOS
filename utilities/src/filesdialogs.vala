// SPDX-License-Identifier: GPL-3.0-or-later
// Files' smaller windows: asking for a name, compressing, renaming many at once, connecting to a server, opening with
// another program and the keyboard shortcuts.
using Utility;

namespace Utility {

private Gtk.Window small_window (Gtk.Window parent, string title, int width) {
    var w = new Gtk.Window ();
    w.transient_for = parent;
    w.modal = true;
    w.title = title;
    w.default_width = width;
    w.resizable = false;
    return w;
}

private Gtk.Box padded (int spacing = 12) {
    var b = new Gtk.Box (Gtk.Orientation.VERTICAL, spacing);
    b.margin_start = 22; b.margin_end = 22; b.margin_top = 20; b.margin_bottom = 20;
    return b;
}

private Gtk.Box buttons_row (Gtk.Button cancel, Gtk.Button ok) {
    var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    row.halign = Gtk.Align.END;
    row.margin_top = 6;
    row.append (cancel);
    row.append (ok);
    return row;
}

private Gtk.Label heading (string text) {
    var l = new Gtk.Label (text);
    l.add_css_class ("heading");
    l.xalign = 0;
    l.wrap = true;
    return l;
}

/// Asks for a name (to rename, or for something new); null when cancelled. The part before the extension is chosen,
/// so typing replaces the name and keeps the extension.
public async string? ask_text (Gtk.Window parent, string title, string question, string initial, string ok_label, bool stem_only) {
    string? result = null;
    SourceFunc done = ask_text.callback;
    var w = small_window (parent, title, 440);
    var b = padded ();
    b.append (heading (question));
    var entry = new Gtk.Entry ();
    entry.text = initial;
    b.append (entry);
    var cancel = Crimson.pill ("Cancel");
    var ok = Crimson.pill (ok_label, true);
    b.append (buttons_row (cancel, ok));
    ok.clicked.connect (() => { result = entry.text.strip (); w.close (); });
    entry.activate.connect (() => { result = entry.text.strip (); w.close (); });
    cancel.clicked.connect (() => w.close ());
    w.close_request.connect (() => { Idle.add (() => { done (); return GLib.Source.REMOVE; }); return false; });
    w.child = Crimson.glass_page (w, b, null, b.get_last_child ());
    w.present ();
    entry.grab_focus ();
    string stem, ext;
    split_name (initial, out stem, out ext);
    entry.select_region (0, stem_only && ext != "" ? stem.char_count () : -1);
    yield;
    return result;
}

/// Asks what to call an archive and which kind to make; null when cancelled.
public async string? ask_pack (Gtk.Window parent, string initial, out int format) {
    string? result = null;
    int chosen = 0;
    SourceFunc done = ask_pack.callback;
    var w = small_window (parent, "Compress", 460);
    var b = padded ();
    b.append (heading ("Pack into one file"));
    var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    var entry = new Gtk.Entry ();
    entry.text = initial;
    entry.hexpand = true;
    row.append (entry);
    var kinds = Utility.choice (PACK_FORMATS, -1);
    row.append (kinds);
    b.append (row);
    var hint = Crimson.muted (".zip opens anywhere; .tar.xz is smallest; .7z is 7-Zip's.");
    hint.add_css_class ("caption");
    b.append (hint);
    var cancel = Crimson.pill ("Cancel");
    var ok = Crimson.pill ("Compress", true);
    b.append (buttons_row (cancel, ok));
    ok.clicked.connect (() => { result = entry.text.strip (); chosen = (int) kinds.selected; w.close (); });
    entry.activate.connect (() => { result = entry.text.strip (); chosen = (int) kinds.selected; w.close (); });
    cancel.clicked.connect (() => w.close ());
    w.close_request.connect (() => { Idle.add (() => { done (); return GLib.Source.REMOVE; }); return false; });
    w.child = Crimson.glass_page (w, b, null, b.get_last_child ());
    w.present ();
    entry.grab_focus ();
    yield;
    format = chosen;
    return result != null && result != "" ? result : null;
}

/// Renaming many at once: find and replace, add text, number them or change the case, with every new name shown
/// before anything changes.
public class BatchRenameWindow : Gtk.Window {
    private string[] paths;
    private RenameOptions o = new RenameOptions ();
    private Gtk.DropDown mode = new Gtk.DropDown.from_strings ({ "Find and replace", "Add text", "Number them", "Change the case" });
    private Gtk.Stack options = new Gtk.Stack ();
    private Gtk.Entry find = new Gtk.Entry ();
    private Gtk.Entry replace_with = new Gtk.Entry ();
    private Gtk.CheckButton regex = new Gtk.CheckButton.with_label ("A regular expression");
    private Gtk.CheckButton match_case = new Gtk.CheckButton.with_label ("Match case");
    private Gtk.Entry text = new Gtk.Entry ();
    private Gtk.DropDown where = new Gtk.DropDown.from_strings ({ "At the end", "At the start" });
    private Gtk.Entry pattern = new Gtk.Entry ();
    private Gtk.SpinButton start = new Gtk.SpinButton.with_range (0, 100000, 1);
    private Gtk.DropDown case_kind = new Gtk.DropDown.from_strings ({ "lower case", "UPPER CASE", "Title Case", "Sentence case" });
    private Gtk.CheckButton extension = new Gtk.CheckButton.with_label ("Change the extensions too");
    private Gtk.ListBox preview = new Gtk.ListBox ();
    private Gtk.Label problems = new Gtk.Label ("");
    private Gtk.Button go;
    private GenericArray<Renamed> planned = new GenericArray<Renamed> ();
    public signal void renamed (string[] from, string[] to);

    public BatchRenameWindow (Gtk.Window parent, string[] paths) {
        this.paths = paths;
        transient_for = parent;
        modal = true;
        title = "Rename %s".printf (items_text (paths.length));
        default_width = 640;
        default_height = 560;
        var b = padded ();
        b.append (heading ("Rename %s".printf (items_text (paths.length))));
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        top.append (mode);
        top.append (extension);
        b.append (top);

        var r = form ();
        r.append (form_row ("Find", find));
        r.append (form_row ("Replace with", replace_with));
        var checks = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        checks.append (regex);
        checks.append (match_case);
        r.append (form_row ("", checks));
        options.add_named (r, "replace");
        var a = form ();
        a.append (form_row ("Text", text));
        a.append (form_row ("", where));
        options.add_named (a, "add");
        var n = form ();
        pattern.text = "File ###";
        n.append (form_row ("Names", pattern));
        start.value = 1;
        n.append (form_row ("Starting at", start));
        var hint = Crimson.muted ("Each # is a digit of the number (### gives 001); * stands for the old name.");
        hint.add_css_class ("caption");
        n.append (hint);
        options.add_named (n, "number");
        var c = form ();
        c.append (form_row ("Make it", case_kind));
        options.add_named (c, "case");
        b.append (options);

        foreach (var e in new Gtk.Entry[] { find, replace_with, text, pattern }) { e.hexpand = true; e.width_request = 320; e.changed.connect (() => update ()); }
        foreach (var k in new Gtk.CheckButton[] { regex, match_case, extension }) k.toggled.connect (() => update ());
        foreach (var d in new Gtk.DropDown[] { mode, where, case_kind }) d.notify["selected"].connect (() => update ());
        start.value_changed.connect (() => update ());

        b.append (Crimson.kicker ("The new names"));
        preview.selection_mode = Gtk.SelectionMode.NONE;
        preview.add_css_class ("boxed-list");
        var scroll = new Gtk.ScrolledWindow ();
        scroll.child = preview;
        scroll.vexpand = true;
        scroll.min_content_height = 200;
        b.append (scroll);
        problems.add_css_class ("danger-text");
        problems.xalign = 0;
        problems.wrap = true;
        b.append (problems);
        var cancel = Crimson.pill ("Cancel");
        cancel.clicked.connect (() => close ());
        go = Crimson.pill ("Rename", true);
        go.clicked.connect (() => apply ());
        b.append (buttons_row (cancel, go));
        child = Crimson.glass_page (this, b, null, b.get_last_child ());
        update ();
    }

    private Gtk.Box form () {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        return b;
    }

    private void update () {
        string[] ids = { "replace", "add", "number", "case" };
        options.visible_child_name = ids[mode.selected];
        o.mode = (RenameMode) mode.selected;
        o.find = find.text;
        o.replace_with = replace_with.text;
        o.regex = regex.active;
        o.match_case = match_case.active;
        o.text = text.text;
        o.at_start = where.selected == 1;
        o.pattern = pattern.text;
        o.start = (int) start.value;
        o.case_kind = (CaseKind) case_kind.selected;
        o.include_extension = extension.active;
        planned = rename_preview (paths, o);
        var c = preview.get_first_child ();
        while (c != null) { var nx = c.get_next_sibling (); preview.remove (c); c = nx; }
        int changes = 0;
        int bad = 0;
        string? first_problem = null;
        foreach (var it in planned) {
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            row.margin_start = 10; row.margin_end = 10; row.margin_top = 6; row.margin_bottom = 6;
            var old = new Gtk.Label (it.old_name);
            old.xalign = 0;
            old.ellipsize = Pango.EllipsizeMode.MIDDLE;
            old.hexpand = true;
            old.add_css_class ("muted");
            row.append (old);
            row.append (new Gtk.Label ("→"));
            var nw = new Gtk.Label (it.new_name);
            nw.xalign = 0;
            nw.ellipsize = Pango.EllipsizeMode.MIDDLE;
            nw.hexpand = true;
            if (it.problem != null) { nw.add_css_class ("danger-text"); nw.tooltip_text = it.problem; bad++; first_problem = first_problem ?? it.problem; }
            else if (it.changes) changes++;
            row.append (nw);
            preview.append (row);
        }
        problems.label = bad > 0 ? "%s: %s".printf (bad == 1 ? "One name can't be used" : "%d names can't be used".printf (bad), first_problem) : "";
        problems.visible = bad > 0;
        go.sensitive = changes > 0 && bad == 0;
        Crimson.reword_key (go, changes > 0 ? "Rename %s".printf (items_text (changes)) : "Rename");
    }

    private void apply () {
        var from = new GenericArray<string> ();
        var to = new GenericArray<string> ();
        var errors = new GenericArray<string> ();
        rename_apply (planned, from, to, errors);
        if (from.length > 0) {
            // copies, which end in a null as a signal's arrays must; a GenericArray's data doesn't
            string[] was = from.data, now = to.data;
            renamed (was, now);
        }
        if (errors.length > 0) {
            Crimson.tell.begin (transient_for, "Some couldn't be renamed", string.joinv ("\n", errors.data));
        }
        close ();
    }

    public void show_sample () {
        mode.selected = 2;
        pattern.text = "March ###";
        update ();
    }
}

/// Connecting to another computer's files: Samba and Windows shares, SSH, FTP and WebDAV, through GVfs.
public class ConnectWindow : Gtk.Window {
    private Gtk.Entry address = new Gtk.Entry ();
    public signal void chosen (string uri);

    public ConnectWindow (Gtk.Window parent, string[] recent) {
        transient_for = parent;
        modal = true;
        title = "Connect to server";
        default_width = 520;
        resizable = false;
        var b = padded ();
        b.append (heading ("Connect to a server"));
        address.placeholder_text = "sftp://server/folder";
        address.activate.connect (() => connect_now ());
        b.append (address);
        var kinds = new Gtk.Grid ();
        kinds.column_spacing = 14;
        kinds.row_spacing = 4;
        string[,] k = {
            { "smb://", "Windows and Samba shares" }, { "sftp://", "another computer over SSH" },
            { "davs://", "WebDAV, such as Nextcloud" }, { "ftp://", "an FTP server" }
        };
        for (int i = 0; i < k.length[0]; i++) {
            var a = new Gtk.Label (k[i, 0]);
            a.add_css_class ("pkg-name");
            a.xalign = 0;
            var d = Crimson.muted (k[i, 1]);
            kinds.attach (a, 0, i);
            kinds.attach (d, 1, i);
        }
        b.append (kinds);
        if (recent.length > 0) {
            b.append (Crimson.kicker ("Recent servers"));
            foreach (var r in recent) {
                var btn = new Gtk.Button.with_label (r);
                btn.add_css_class ("flat");
                btn.halign = Gtk.Align.START;
                var uri = r;
                btn.clicked.connect (() => { address.text = uri; connect_now (); });
                b.append (btn);
            }
        }
        var note = Crimson.muted ("Asks for a password when the server wants one. It's kept in your keyring only if you say so.");
        note.add_css_class ("caption");
        b.append (note);
        var cancel = Crimson.pill ("Cancel");
        cancel.clicked.connect (() => close ());
        var ok = Crimson.pill ("Connect", true);
        ok.clicked.connect (() => connect_now ());
        b.append (buttons_row (cancel, ok));
        child = Crimson.glass_page (this, b, null, b.get_last_child ());
    }

    private void connect_now () {
        var t = address.text.strip ();
        if (t == "" || !t.contains ("://")) { address.add_css_class ("error"); return; }
        chosen (t);
        close ();
    }
}

/// Opening a file with a program chosen from all of them, and making it the usual one for that kind if asked.
public class OpenWithWindow : Gtk.Window {
    private Entry e;
    private Gtk.ListBox list = new Gtk.ListBox ();
    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.CheckButton always;
    private GenericArray<AppInfo> apps = new GenericArray<AppInfo> ();

    public OpenWithWindow (Gtk.Window parent, Entry e) {
        this.e = e;
        transient_for = parent;
        modal = true;
        title = "Open with";
        default_width = 460;
        default_height = 560;
        var b = padded ();
        b.append (heading ("Open “%s” with".printf (e.name)));
        search.placeholder_text = "Search programs";
        search.search_changed.connect (() => list.invalidate_filter ());
        b.append (search);
        foreach (var a in AppInfo.get_all ()) if (a.should_show ()) apps.add (a);
        apps.sort_with_data ((x, y) => x.get_display_name ().collate (y.get_display_name ()));
        var fit = new GenericSet<string> (str_hash, str_equal);
        if (e.content_type != null) foreach (var a in AppInfo.get_all_for_type (e.content_type)) if (a.get_id () != null) fit.add (a.get_id ());
        foreach (var a in apps) {
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            row.margin_start = 8; row.margin_end = 8; row.margin_top = 6; row.margin_bottom = 6;
            var icon = new Gtk.Image.from_gicon (a.get_icon () ?? new ThemedIcon ("application-x-executable"));
            icon.pixel_size = 24;
            row.append (icon);
            var l = new Gtk.Label (a.get_display_name ());
            l.xalign = 0;
            l.hexpand = true;
            row.append (l);
            if (a.get_id () != null && fit.contains (a.get_id ())) {
                var s = new Gtk.Label ("Opens this kind");
                s.add_css_class ("caption");
                row.append (s);
            }
            list.append (row);
        }
        list.set_filter_func ((r) => {
            var q = search.text.strip ().casefold ();
            if (q == "") return true;
            return apps[r.get_index ()].get_display_name ().casefold ().contains (q);
        });
        list.row_activated.connect ((r) => open_with (apps[r.get_index ()]));
        var scroll = new Gtk.ScrolledWindow ();
        scroll.child = list;
        scroll.vexpand = true;
        b.append (scroll);
        string kind = e.content_type != null ? (ContentType.get_description (e.content_type) ?? kind_name (e.kind)) : kind_name (e.kind);
        always = new Gtk.CheckButton.with_label ("Always open %s files with it".printf (kind));
        always.sensitive = e.content_type != null;
        b.append (always);
        var cancel = Crimson.pill ("Cancel");
        cancel.clicked.connect (() => close ());
        var ok = Crimson.pill ("Open", true);
        ok.clicked.connect (() => { var r = list.get_selected_row (); if (r != null) open_with (apps[r.get_index ()]); });
        b.append (buttons_row (cancel, ok));
        child = Crimson.glass_page (this, b, null, b.get_last_child ());
    }

    private void open_with (AppInfo a) {
        var files = new List<File> ();
        files.append (File.new_for_path (e.path));
        try {
            if (always.active && e.content_type != null) a.set_as_default_for_type (e.content_type);
            a.launch (files, get_display ().get_app_launch_context ());
            close ();
        } catch (Error err) {
            Crimson.tell.begin (this, "Couldn't open it with %s".printf (a.get_display_name ()), err.message);
        }
    }
}

private const string FILES_SHORTCUTS =
    "Ctrl+T  New tab            Ctrl+W  Close the tab\n" +
    "Ctrl+N  New window         Ctrl+Page Up / Down  Other tabs\n" +
    "Alt+Left / Right  Back and forward     Alt+Up or Backspace  The folder above\n" +
    "Ctrl+L  Type a path        Ctrl+F  Search here and below\n" +
    "Ctrl+1 / 2 / 3  List, grid, columns      F3  Side by side\n" +
    "Shift+F5 / F6  Copy / move to the other side\n\n" +
    "Enter  Open                Ctrl+Enter  Open in a new tab\n" +
    "F2  Rename (several: rename them all at once)\n" +
    "Ctrl+C / X / V  Copy, cut, paste      Ctrl+Z / Ctrl+Shift+Z  Undo, redo\n" +
    "Space  A large preview     Type a name  Go to it\n" +
    "Ctrl+D  Put on the Shelf   Ctrl+S  Star\n" +
    "Delete  Move to the Trash  Shift+Delete  Delete for good\n" +
    "Ctrl+Shift+N  New folder   Ctrl+Shift+C  Copy the path\n" +
    "Ctrl+A  Select all         Escape  Select none\n" +
    "Ctrl+H  Show hidden files  F9  Details   F4  Terminal here\n" +
    "F5 or Ctrl+R  Reload       F1  This list\n\n" +
    "Drag to move within a drive and copy to another; hold Ctrl to copy, Shift to move.\n" +
    "Drop files on the Shelf to gather them from several folders, then Move here or Copy here.";

public Gtk.Window shortcuts_window (Gtk.Window parent) {
    var w = small_window (parent, "Keyboard shortcuts", 640);
    var b = padded ();
    b.append (heading ("Keyboard shortcuts"));
    var l = new Gtk.Label (FILES_SHORTCUTS);
    l.add_css_class ("term-help");
    l.xalign = 0;
    l.selectable = true;
    l.wrap = true;
    b.append (l);
    var ok = Crimson.pill ("Close", true);
    ok.halign = Gtk.Align.END;
    ok.clicked.connect (() => w.close ());
    b.append (ok);
    w.child = Crimson.glass_page (w, b, null, b.get_last_child ());
    return w;
}

}

// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;

int main (string[] args) {
    return Utility.run ("org.redstaros.Unpack", args, (app, sample) => new Unpack.Window (app, sample));
}

namespace Unpack {
class Window : Gtk.ApplicationWindow, Utility.Opener {
    private Index? archive;
    private string folder = ".";
    private Gtk.Box start;
    private Gtk.Box browser;
    private Gtk.Box summary;
    private Gtk.Box readout;
    private Gtk.Label compact;
    private Gtk.Button open_button;
    private Gtk.Button extract_button;
    private Gtk.Button up;
    private Gtk.Button select;
    private Gtk.Button show_result;
    private Gtk.Label location;
    private Gtk.Label count;
    private Gtk.Label status = status_line ();
    private Gtk.Box progress;
    private Gtk.Label activity;
    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.ColumnView list = new Gtk.ColumnView (null);
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();
    private Gtk.Box empty;
    private ListStore rows = new ListStore (typeof (Utility.Entry));
    private Gtk.MultiSelection selection;
    private Gtk.ColumnViewColumn modified;
    private Cancellable? job;
    private bool closing;
    private string? output;

    public Window (Gtk.Application app, bool sample) {
        Object (application: app, title: "Unpack", default_width: 780, default_height: 558);
        add_css_class ("deck-look");
        preferences ();
        var css = new Gtk.CssProvider ();
        css.load_from_string ("""
            /* The name, kind and size columns follow the list in Files. */
            .unpack-list, .unpack-list > listview { background-color: transparent; }
            .unpack-list > header { border-bottom: 1px solid @rule; margin-bottom: 4px; }
            .unpack-list > header > button { font-size: 12px; font-weight: normal; color: @muted;
                padding: 5px 10px; background: none; border: none; box-shadow: none; border-radius: 0; }
            .unpack-list > header > button:hover { color: @fg; }
            .unpack-list > listview > row { border-radius: 6px; }
            .unpack-list > listview > row > cell { padding: 4px 10px; font-feature-settings: "tnum"; }
            .unpack-list > listview > row:hover { background-color: @hover; }
            .unpack-list > listview > row:selected { background-color: @accent_soft; box-shadow: inset 0 0 0 1px @accent; }
            .unpack-list > listview > row:selected .muted { color: @fg; }
            .unpack-list checkbutton { min-height: 28px; min-width: 28px; }
            .unpack-well { border-radius: 10px; padding: 6px; }
            window.unpack-window:drop(active) .panel { outline: 2px solid @accent; outline-offset: -2px; }
            window.unpack-window.high-contrast .panel, window.unpack-window.high-contrast .unpack-well {
                background: @lcd_glass; border: 1px solid @lcd_text; box-shadow: none; }
        """);
        Gtk.StyleContext.add_provider_for_display (get_display (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 2);
        add_css_class ("unpack-window");
        notify["default-width"].connect (fit);
        var page = body ();
        Gtk.Box actions;
        page.append (header ("unpack", "Unpack", out actions));
        open_button = raised_key ("Open archive…");
        open_button.clicked.connect (() => choose.begin ());
        open_button.tooltip_text = "Open an archive (Ctrl+O)";
        actions.append (open_button);
        extract_button = raised_key ("Extract all…", true);
        extract_button.clicked.connect (() => extract.begin ());
        actions.append (extract_button);
        actions.append (help_button ());

        start = Crimson.panel ();
        start.vexpand = true;
        var invitation = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        invitation.valign = Gtk.Align.CENTER;
        invitation.halign = Gtk.Align.CENTER;
        invitation.vexpand = true;
        invitation.append (new Zipper (232));
        var headline = new Gtk.Label ("Drop an archive here");
        headline.add_css_class ("h1");
        headline.margin_top = 10;
        invitation.append (headline);
        var formats = Crimson.muted ("ZIP, 7z, RAR, TAR, Gzip, XZ, Bzip2 and Zstandard");
        formats.justify = Gtk.Justification.CENTER;
        invitation.append (formats);
        var open = raised_key ("Open archive…", true);
        open.halign = Gtk.Align.CENTER;
        open.height_request = 38;
        open.margin_top = 16;
        open.clicked.connect (() => choose.begin ());
        invitation.append (open);
        start.append (invitation);
        page.append (start);
        browser = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
        browser.vexpand = true;
        summary = Crimson.panel (Gtk.Orientation.HORIZONTAL, 14);
        browser.append (summary);
        build_list ();
        page.append (browser);

        progress = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        progress.margin_top = 12;
        activity = new Gtk.Label ("");
        activity.hexpand = true;
        activity.xalign = 0;
        var spinner = new Gtk.Spinner ();
        spinner.spinning = Gtk.Settings.get_default ().gtk_enable_animations;
        spinner.visible = spinner.spinning;
        progress.append (spinner);
        progress.append (activity);
        var cancel = raised_key ("Cancel");
        cancel.clicked.connect (() => job.cancel ());
        progress.append (cancel);
        page.append (progress);
        progress.visible = false;
        var message = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        status.hexpand = true;
        status.selectable = true;
        status.wrap_mode = Pango.WrapMode.WORD_CHAR;
        status.margin_top = 10;
        message.append (status);
        show_result = raised_key ("Show folder");
        show_result.margin_top = 10;
        show_result.visible = false;
        show_result.clicked.connect (() => show_folder (this, output));
        message.append (show_result);
        page.append (message);
        child = glass_page (this, page);
        set_loaded (false);
        open.grab_focus ();

        var drop = new Gtk.DropTarget (typeof (Gdk.FileList), Gdk.DragAction.COPY);
        drop.drop.connect ((value, x, y) => {
            var files = ((Gdk.FileList) value.get_boxed ()).get_files ();
            if (job != null) return false;
            if (files.length () != 1 || files.data.get_path () == null) {
                note ("Drop one local archive at a time.");
                return false;
            }
            open_path (files.data.get_path ());
            return true;
        });
        ((Gtk.Widget) this).add_controller (drop);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect (key_press);
        ((Gtk.Widget) this).add_controller (keys);
        close_request.connect (() => {
            if (job == null) return false;
            closing = true;
            job.cancel ();
            return true;
        });
        if (sample) example ();
    }

    private void preferences () {
        try {
            var parser = new Json.Parser ();
            parser.load_from_file (Path.build_filename (Environment.get_user_config_dir (), "redstaros", "settings.json"));
            var root = parser.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return;
            var settings = root.get_object ();
            if (settings.get_boolean_member_with_default ("ReduceMotion", false))
                Gtk.Settings.get_default ().gtk_enable_animations = false;
            if (settings.get_boolean_member_with_default ("HighContrast", false)) add_css_class ("high-contrast");
        } catch (Error err) { /* Use the desktop defaults. */ }
    }

    private Gtk.MenuButton help_button () {
        var help = new Gtk.MenuButton ();
        help.icon_name = "help-about-symbolic";
        help.tooltip_text = "Using Unpack";
        help.update_property (Gtk.AccessibleProperty.LABEL, "Using Unpack", -1);
        var pop = new Gtk.Popover ();
        var box = body ();
        box.spacing = 10;
        var title = new Gtk.Label ("Using Unpack");
        title.add_css_class ("h2");
        title.xalign = 0;
        box.append (title);
        var detail = new Gtk.Label ("Double-click a folder to look inside. Select files or folders to extract just those items. With nothing selected, Unpack extracts the whole archive into a new folder.");
        detail.wrap = true;
        detail.max_width_chars = 38;
        box.append (detail);
        var limits = Crimson.muted ("Up to 100,000 items and 64 GB unpacked. Password-protected files need another tool.");
        limits.max_width_chars = 38;
        box.append (limits);
        box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        string[] names = { "Open an archive", "Search all folders", "Go up a folder", "Select all shown", "Extract", "Cancel or clear selection" };
        string[] keys = { "Ctrl+O", "Ctrl+F", "Alt+↑", "Ctrl+A", "Ctrl+E", "Esc" };
        for (int i = 0; i < keys.length; i++) {
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 16);
            var label = new Gtk.Label (names[i]);
            label.hexpand = true;
            label.xalign = 0;
            row.append (label);
            row.append (Crimson.muted (keys[i]));
            box.append (row);
        }
        pop.child = box;
        help.set_popover (pop);
        return help;
    }

    private bool key_press (uint key, uint code, Gdk.ModifierType state) {
        if (job != null) {
            if (key == Gdk.Key.Escape) job.cancel ();
            return false;
        }
        if ((state & Gdk.ModifierType.CONTROL_MASK) != 0) {
            if (key == Gdk.Key.o) { choose.begin (); return true; }
            if (archive == null) return false;
            if (key == Gdk.Key.f) { search.grab_focus (); return true; }
            if (key == Gdk.Key.e && extract_button.sensitive) { extract.begin (); return true; }
            if (key == Gdk.Key.a) return selection.select_all ();
        }
        if (archive != null && key == Gdk.Key.Up && (state & Gdk.ModifierType.ALT_MASK) != 0) {
            navigate (Path.get_dirname (folder));
            return true;
        }
        if (key == Gdk.Key.Escape && archive != null) {
            if (search.text != "") search.text = "";
            else selection.unselect_all ();
            return true;
        }
        return false;
    }

    private void build_list () {
        var toolbar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        up = new Gtk.Button.from_icon_name ("go-up-symbolic");
        up.add_css_class ("deck-key");
        up.tooltip_text = "Go up a folder (Alt+Up)";
        up.update_property (Gtk.AccessibleProperty.LABEL, "Go up a folder", -1);
        up.clicked.connect (() => navigate (Path.get_dirname (folder)));
        toolbar.append (up);
        location = new Gtk.Label ("");
        location.add_css_class ("h2");
        location.xalign = 0;
        location.ellipsize = Pango.EllipsizeMode.START;
        location.hexpand = true;
        toolbar.append (location);
        search.placeholder_text = "Search archive";
        search.update_property (Gtk.AccessibleProperty.LABEL, "Search archive", -1);
        search.search_changed.connect (refresh);
        search.stop_search.connect (() => { search.text = ""; list.grab_focus (); });
        toolbar.append (search);
        browser.append (toolbar);

        var sorted = new Gtk.SortListModel (rows, list.sorter);
        selection = new Gtk.MultiSelection (sorted);
        list.add_css_class ("unpack-list");
        list.model = selection;
        list.reorderable = false;
        list.enable_rubberband = true;
        list.update_property (Gtk.AccessibleProperty.LABEL, "Archive contents", -1);
        column ("Name", SortBy.NAME);
        column ("Type", SortBy.KIND);
        modified = column ("Modified", SortBy.MODIFIED);
        column ("Size", SortBy.SIZE);
        list.sort_by_column ((Gtk.ColumnViewColumn) list.columns.get_item (0), Gtk.SortType.ASCENDING);
        list.activate.connect ((pos) => {
            var item = (Utility.Entry) selection.get_item (pos);
            if (item.is_dir) navigate (item.path);
            else {
                selection.select_item (pos, true);
                extract.begin ();
            }
        });
        scroll.child = list;
        scroll.vexpand = true;
        scroll.min_content_height = 126;
        scroll.add_css_class ("deck-sunk");
        scroll.add_css_class ("unpack-well");
        browser.append (scroll);
        empty = Crimson.empty_state ("folder-symbolic", "No items here", "Go up a folder or try a different search.");
        empty.vexpand = true;
        browser.append (empty);

        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        count = new Gtk.Label ("");
        count.xalign = 0;
        count.hexpand = true;
        count.add_css_class ("caption");
        foot.append (count);
        select = Crimson.pill ("Select all");
        select.clicked.connect (() => {
            if (selection.get_selection ().is_empty ()) selection.select_all ();
            else selection.unselect_all ();
        });
        foot.append (select);
        browser.append (foot);
        selection.selection_changed.connect (update_selection);
    }

    private Gtk.ColumnViewColumn column (string title, SortBy key) {
        var factory = new Gtk.SignalListItemFactory ();
        factory.setup.connect ((obj) => {
            var cell = (Gtk.ListItem) obj;
            if (key == SortBy.NAME) {
                var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
                row.height_request = 32;
                var check = new Gtk.CheckButton ();
                unowned Gtk.ListItem owner = cell;
                cell.bind_property ("selected", check, "active", BindingFlags.SYNC_CREATE);
                check.toggled.connect (() => {
                    if (owner.position == Gtk.INVALID_LIST_POSITION || check.active == owner.selected) return;
                    if (check.active) selection.select_item (owner.position, false);
                    else selection.unselect_item (owner.position);
                });
                row.append (check);
                var icon = new Gtk.Image ();
                icon.pixel_size = 18;
                row.append (icon);
                var text = new Gtk.Label ("");
                text.xalign = 0;
                text.ellipsize = Pango.EllipsizeMode.MIDDLE;
                text.hexpand = true;
                row.append (text);
                cell.child = row;
            } else {
                var text = new Gtk.Label ("");
                text.xalign = key == SortBy.SIZE ? 1 : 0;
                text.width_chars = 12;
                if (key == SortBy.KIND) text.add_css_class ("muted");
                cell.child = text;
            }
        });
        factory.bind.connect ((obj) => {
            var cell = (Gtk.ListItem) obj;
            var e = (Utility.Entry) cell.item;
            if (key == SortBy.NAME) {
                var check = (Gtk.CheckButton) cell.child.get_first_child ();
                check.active = cell.selected;
                check.update_property (Gtk.AccessibleProperty.LABEL, "Select " + e.path, -1);
                var icon = (Gtk.Image) check.get_next_sibling ();
                icon.icon_name = kind_icon (e.kind);
                var text = (Gtk.Label) icon.get_next_sibling ();
                text.label = search.text.strip () == "" ? e.name : e.path;
                cell.child.tooltip_text = e.path;
            } else if (key == SortBy.KIND) ((Gtk.Label) cell.child).label = kind_name (e.kind);
            else if (key == SortBy.MODIFIED) {
                var time = new DateTime.from_unix_local (e.modified);
                ((Gtk.Label) cell.child).label = e.modified <= 0 || time == null ? "—" : time.format ("%x");
            } else if (e.is_dir) ((Gtk.Label) cell.child).label = items_text (e.items);
            else ((Gtk.Label) cell.child).label = e.size < 0 ? "Unknown" : file_size_text (e.size);
        });
        var col = new Gtk.ColumnViewColumn (title, factory);
        col.expand = key == SortBy.NAME;
        col.sorter = new Gtk.CustomSorter ((a, b) => {
            var left = (Utility.Entry) a;
            var right = (Utility.Entry) b;
            int order = folders_first (left, right);
            return order == 0 ? compare_entries (left, right, key) : order;
        });
        list.append_column (col);
        return col;
    }

    private void navigate (string path) {
        folder = path;
        search.text = "";
        refresh ();
        list.grab_focus ();
    }

    private void refresh () {
        if (archive == null) return;
        var query = search.text.strip ().casefold ();
        up.sensitive = folder != "." || query != "";
        location.label = folder == "." ? "Contents" : folder;
        if (query != "") location.label = "Search results";
        location.tooltip_text = location.label;
        var matches = new GenericArray<Utility.Entry> ();
        foreach (var e in archive.entries) {
            if (query == "" ? e.place == folder : e.name.casefold ().contains (query)) matches.add (e);
        }
        selection.unselect_all ();
        rows.splice (0, rows.get_n_items (), matches.data);
        scroll.vadjustment.value = 0;
        scroll.visible = matches.length > 0;
        empty.visible = !scroll.visible;
        update_selection ();
    }

    private void update_selection () {
        int n = (int) selection.get_selection ().get_size ();
        count.label = n == 0 ? items_text ((int) rows.get_n_items ()) : "%d selected".printf (n);
        select.label = n == 0 ? "Select all" : "Clear selection";
        select.visible = rows.get_n_items () > 0;
        extract_button.label = n == 0 ? "Extract all…" : "Extract selected…";
        extract_button.sensitive = job == null && archive != null && archive.entries.length > 0;
    }

    private void set_loaded (bool loaded) {
        start.visible = !loaded;
        browser.visible = loaded;
        open_button.visible = loaded;
        extract_button.visible = loaded;
        if (!loaded) return;
        while (summary.get_first_child () != null) summary.remove (summary.get_first_child ());
        summary.append (new Zipper (92));
        var info = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        info.hexpand = true;
        info.valign = Gtk.Align.CENTER;
        var name = new Gtk.Label (Path.get_basename (archive.path));
        name.add_css_class ("h2");
        name.ellipsize = Pango.EllipsizeMode.MIDDLE;
        name.tooltip_text = archive.path;
        name.xalign = 0;
        info.append (name);
        string sizes = archive.files == 1 ? "1 file" : "%d files".printf (archive.files);
        int dirs = (int) archive.entries.length - archive.files;
        if (dirs > 0) sizes += dirs == 1 ? ", 1 folder" : ", %d folders".printf (dirs);
        info.append (Crimson.muted (sizes));
        summary.append (info);
        string packed = file_size_text (archive.packed);
        string expanded = archive.expanded < 0 ? "—" : file_size_text (archive.expanded);
        readout = Crimson.lcd ({ "Compressed", "Unpacked" }, { packed, expanded });
        readout.add_css_class ("lcd-glass");
        summary.append (readout);
        compact = new Gtk.Label ("%s compressed, %s unpacked".printf (packed, expanded));
        compact.xalign = 0;
        compact.add_css_class ("caption");
        info.append (compact);
        fit ();
        navigate (".");
    }

    private void fit () {
        if (archive == null) return;
        modified.visible = default_width >= 680;
        summary.get_first_child ().visible = default_width >= 680;
        readout.visible = default_width >= 600;
        compact.visible = !readout.visible;
        open_button.label = default_width < 600 ? "Open…" : "Open archive…";
    }

    private void note (string words, string? result = null) {
        status.label = words;
        output = result;
        show_result.visible = output != null;
    }

    private void busy (string? words) {
        bool active = words != null;
        job = active ? new Cancellable () : null;
        start.sensitive = browser.sensitive = open_button.sensitive = !active;
        progress.visible = active;
        activity.label = words ?? "";
        if (active) note ("");
        update_selection ();
        if (!active && closing) close ();
    }

    private async void choose () {
        var dialog = new Gtk.FileDialog ();
        dialog.title = "Open an archive";
        var filters = new ListStore (typeof (Gtk.FileFilter));
        var archives = new Gtk.FileFilter ();
        archives.name = "Archives";
        foreach (var suffix in new string[] { "zip", "7z", "rar", "tar", "gz", "tgz", "bz2", "tbz", "tbz2", "xz", "txz", "zst", "tzst", "jar", "cbz", "cbr" })
            archives.add_suffix (suffix);
        filters.append (archives);
        var all = new Gtk.FileFilter ();
        all.name = "All files";
        all.add_pattern ("*");
        filters.append (all);
        dialog.filters = filters;
        try {
            var file = yield dialog.open (this, null);
            if (file.get_path () != null) open_path (file.get_path ());
            else note ("Choose an archive on this computer.");
        } catch (Gtk.DialogError.DISMISSED err) { }
        catch (Error err) { note (err.message); }
    }

    public void open_path (string path) {
        if (job == null) load.begin (path);
    }

    private async void load (string path) {
        var next = new Index (path);
        busy ("Reading the archive…");
        try {
            yield next.load (job);
            archive = next;
            set_loaded (true);
            if (archive.skipped > 0)
                note ("Skipped links and special files (%d). Only regular files and folders can be extracted.".printf (archive.skipped));
            else if (archive.entries.length == 0) note ("This archive is empty. Open another archive.");
        } catch (IOError.CANCELLED err) { note ("Opening cancelled."); }
        catch (Error err) { note (err.message); }
        busy (null);
        if (!closing && archive == next) list.grab_focus ();
    }

    private async void extract () {
        if (job != null || archive == null) return;
        var source = archive;
        var chosen = new HashTable<string, bool> (str_hash, str_equal);
        var bits = selection.get_selection ();
        var iter = Gtk.BitsetIter ();
        uint pos;
        for (bool valid = iter.init_first (bits, out pos); valid; valid = iter.next (out pos)) {
            var item = (Utility.Entry) selection.get_item (pos);
            chosen.insert (item.path, true);
        }
        var dialog = new Gtk.FileDialog ();
        dialog.title = "Choose where to extract";
        dialog.accept_label = "Extract";
        dialog.initial_folder = File.new_for_path (Path.get_dirname (source.path));
        try {
            var dest = yield dialog.select_folder (this, null);
            if (source != archive || job != null) return;
            if (dest.get_path () == null) { note ("Choose a local folder."); return; }
            busy ("Extracting files…");
            var made = yield source.extract (dest.get_path (), chosen, job);
            note ("Extracted to “%s”.".printf (Path.get_basename (made)), made);
        } catch (Gtk.DialogError.DISMISSED err) { return; }
        catch (IOError.CANCELLED err) { note ("Extraction cancelled."); }
        catch (Error err) { note (err.message); }
        busy (null);
    }

    // A real, disposable ZIP for the shared --sample screenshot harness.
    private void example () {
        try {
            var dir = DirUtils.make_tmp ("unpack-sample-XXXXXX");
            string path = Path.build_filename (dir, "Print workshop.zip");
            application.shutdown.connect (() => { FileUtils.remove (path); DirUtils.remove (dir); });
            var zip = new WZip (path);
            foreach (var name in new string[] { "calculator", "calendar", "unpack", "notes" }) {
                var bytes = resources_lookup_data ("/org/redstaros/utilities/" + name + ".png", ResourceLookupFlags.NONE);
                zip.add ("Artwork/" + name + ".png", bytes.get_data ());
            }
            zip.add ("Handouts/Materials.txt", "Linoleum, ink, rollers and paper".data);
            zip.add ("Handouts/Instructions.txt", "Transfer the drawing to the block.".data);
            zip.add ("Agenda.txt", "Welcome, demonstration, open studio.".data);
            var supplies = new StringBuilder ("Station,Item,Quantity\n");
            for (int i = 1; i <= 24; i++)
                supplies.append_printf ("%d,Roller,1\n%d,Paper,50\n%d,Ink,2\n%d,Block,1\n", i, i, i, i);
            zip.add ("Supplies.csv", supplies.str.data);
            zip.close ();
            open_path (path);
        } catch (Error err) { note (err.message); }
    }
}
}

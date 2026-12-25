// SPDX-License-Identifier: GPL-3.0-or-later
// The file chooser's window: the places on the left, the folder on a sheet, and what's asked for along the foot.
// It answers once: with paths, or with none when it's cancelled.
using Utility;

namespace Utility {

private bool chooser_css_added;

private void chooser_css () {
    if (chooser_css_added) return;
    chooser_css_added = true;
    var css = new Gtk.CssProvider ();
    css.load_from_string ("""
        .chooser-side { padding: 14px 8px; }
        .chooser-side button.nav { padding: 6px 10px; }
        .chooser-side .group { margin: 12px 10px 4px 10px; }
        .chooser-bar { padding: 12px 14px 8px 14px; }
        .chooser-foot { padding: 12px 16px 14px 16px; }
        window.chooser-window .chooser-bar button.key, window.chooser-window .chooser-bar menubutton > button { padding: 6px; min-width: 18px; min-height: 18px; border-radius: 8px; }
        /* the fields on the glass are dark in light, too */
        window.chooser-window .on-glass entry > text > selection { color: #FFFFFF; }
        .chooser-path button { padding: 4px 6px; min-height: 0; font-weight: normal; }
        .chooser-path button.here { font-weight: 600; }
        .chooser-files columnview, .chooser-files columnview > listview, .chooser-files gridview, .chooser-files scrolledwindow { background-color: transparent; }
        .chooser-files columnview > header { border-bottom: 1px solid @rule; }
        .chooser-files columnview > header > button { font-size: 12px; font-weight: normal; color: @muted; padding: 6px 10px;
            background: none; border: none; box-shadow: none; border-radius: 0; }
        .chooser-files columnview > header > button:hover { color: @fg; }
        .chooser-files columnview > listview > row { border-radius: 6px; }
        .chooser-files columnview > listview > row > cell { padding: 6px 10px; }
        /* the focus ring inside the row: outside it, the list's edge would cut it off */
        .chooser-files columnview > listview > row:focus:focus-visible, .chooser-files gridview > child:focus:focus-visible { outline-offset: -2px; }
        .chooser-files gridview > child { border-radius: 12px; padding: 10px 6px; }
        .chooser-files gridview > child:hover:not(:selected) { background-color: @hover; }
        .chooser-files columnview > listview > row:selected, .chooser-files gridview > child:selected {
            background-color: @accent_soft; box-shadow: inset 0 0 0 1px alpha(@accent, 0.55); color: @fg; }
        .chooser-files columnview > listview > row:selected .muted { color: @fg; }
        .chooser-files .figures { font-feature-settings: "tnum"; }
        .chooser-files .faint { opacity: 0.6; }
        window.high-contrast .chooser-files row:selected, window.high-contrast .chooser-files gridview > child:selected { box-shadow: inset 0 0 0 2px #FFD700; }
    """);
    Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 2);
}

public class FileChooserWindow : Gtk.Window {
    private const string RECENT_PLACE = "recent:";
    private const int NARROW = 680;

    /// Once: the chosen paths, or none when it's cancelled.
    public signal void answered (string[] paths);

    private ChooserRequest request;
    private ChooserMemory memory;
    private string home;
    private bool done;

    private string location = "";
    private GenericArray<string> back = new GenericArray<string> ();
    private Cancellable? loading;
    private FileMonitor? monitor;
    private uint again_id;
    private string? trouble;                   // why the folder can't be read
    private bool fresh;                        // a new place: the files get the keys once they're read
    private string? select_next;               // to choose once the folder is read

    private GLib.ListStore store = new GLib.ListStore (typeof (Entry));
    private Gtk.CustomFilter filter;
    private Gtk.SortListModel sorted;
    private Gtk.SelectionModel selection;
    private Gtk.ColumnView list;
    private Gtk.ColumnViewColumn by_name;
    private Gtk.ColumnViewColumn by_date;
    private Gtk.GridView grid;
    private Thumbs thumbs = new Thumbs ();
    private HashTable<string, Entry> by_path = new HashTable<string, Entry> (str_hash, str_equal);

    private Gtk.Box places = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.ScrolledWindow side = new Gtk.ScrolledWindow ();
    private GenericArray<Gtk.Button> place_buttons = new GenericArray<Gtk.Button> ();
    private VolumeMonitor volumes;
    private Gtk.Widget sheet;
    private Gtk.Button back_key;
    private Gtk.Button up_key;
    private Gtk.Button view_key;
    private Gtk.MenuButton? folder_key;
    private Gtk.Stack path_stack = new Gtk.Stack ();
    private Gtk.Box crumbs_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.ScrolledWindow path_scroll = new Gtk.ScrolledWindow ();
    private Gtk.Entry path_entry = new Gtk.Entry ();
    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.Stack views = new Gtk.Stack ();
    private Gtk.Label empty_title = new Gtk.Label ("");
    private Gtk.Label empty_body = new Gtk.Label ("");
    private Gtk.Entry name_entry = new Gtk.Entry ();
    private Gtk.Label words = new Gtk.Label ("");
    private Gtk.Button accept;
    private string typed = "";
    private int64 typed_at;

    public FileChooserWindow (ChooserRequest request, ChooserMemory memory, string home) {
        Object (title: request.title);
        this.request = request;
        this.memory = memory;
        this.home = home;
        modal = request.modal;
        set_default_size (960, 640);
        add_css_class ("chooser-window");
        Crimson.glass_window (this);
        chooser_css ();
        files_icons ();
        build_model ();
        build ();
        close_request.connect (() => { finish ({}); return false; });
        notify["default-width"].connect (() => fit ());
        volumes = VolumeMonitor.get ();
        volumes.mount_added.connect (() => fill_places ());
        volumes.mount_removed.connect (() => fill_places ());
        volumes.volume_added.connect (() => fill_places ());
        volumes.volume_removed.connect (() => fill_places ());
        fill_places ();
        go (chooser_start (request, memory.folder (request.app), home, special (UserDirectory.DOCUMENTS, "Documents")), false);
        if (request.mode == ChooserMode.SAVE) {
            name_entry.text = request.name;
            name_entry.grab_focus ();
            string stem, ext;
            split_name (request.name, out stem, out ext);
            name_entry.select_region (0, stem.char_count ());
        }
        refresh ();
    }

    /// Answers, once, and goes. Also when the program that asked takes its question back.
    public void finish (string[] paths) {
        if (done) return;
        done = true;
        if (loading != null) loading.cancel ();
        if (again_id != 0) { Source.remove (again_id); again_id = 0; }
        if (monitor != null) monitor.cancel ();
        if (paths.length > 0 && Path.is_absolute (location)) memory.ended_in (request.app, location);
        answered (paths);
        destroy ();
    }

    // ── what's shown ──

    private void build_model () {
        filter = new Gtk.CustomFilter ((o) => shows ((Entry) o));
        var filtered = new Gtk.FilterListModel (store, filter);
        sorted = new Gtk.SortListModel (filtered, null);
        if (request.multiple) selection = new Gtk.MultiSelection (sorted);
        else {
            var one = new Gtk.SingleSelection (null);
            one.autoselect = false;
            one.can_unselect = true;
            one.model = sorted;
            selection = one;
        }
        selection.selection_changed.connect (() => {
            var e = chosen ();
            if (request.mode == ChooserMode.SAVE && e.length == 1 && !e[0].is_dir) name_entry.text = e[0].name;
            refresh ();
        });
        thumbs.ready.connect ((path, texture) => {
            var e = by_path.lookup (path);
            if (e != null) { e.thumb = texture; e.changed (); }
        });
    }

    private bool shows (Entry e) {
        if (e.hidden && !memory.hidden && location != RECENT_PLACE) return false;
        if (e.is_dir) return true;
        if (request.folders_only) return false;
        return request.filter < 0 || request.filters[request.filter].allows (Path.get_basename (e.path), e.content_type);
    }

    private GenericArray<Entry> chosen () {
        var l = new GenericArray<Entry> ();
        var set = selection.get_selection ();
        for (uint64 i = 0; i < set.get_size (); i++) {
            var e = sorted.get_item (set.get_nth ((uint) i)) as Entry;
            if (e != null) l.add (e);
        }
        return l;
    }

    // ── the frame ──

    private void build () {
        var root = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        places.add_css_class ("chooser-side");
        Crimson.on_glass (side);
        side.child = places;
        side.hscrollbar_policy = Gtk.PolicyType.NEVER;
        side.width_request = 208;
        root.append (side);

        var main = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        main.hexpand = true;
        main.append (build_bar ());
        build_list ();
        build_grid ();
        views.add_named (scrolled (list), "list");
        views.add_named (scrolled (grid), "grid");
        views.add_named (build_empty (), "empty");
        views.add_css_class ("chooser-files");
        views.margin_start = 8; views.margin_end = 8; views.margin_top = 6; views.margin_bottom = 6;
        sheet = Crimson.deck_sheet (views, "under-bar over-foot beside");
        main.append (sheet);
        main.append (build_foot ());
        root.append (main);
        child = root;

        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect (key);
        ((Gtk.Widget) root).add_controller (keys);
        fit ();
    }

    /// A small window gives the files the room of the places.
    private void fit () {
        bool narrow = default_width > 0 && default_width < NARROW;
        side.visible = !narrow;
        search.width_request = narrow ? 120 : 190;
        Crimson.sheet_place (sheet, narrow ? "under-bar over-foot" : "under-bar over-foot beside");
    }

    private Gtk.ScrolledWindow scrolled (Gtk.Widget view) {
        var s = new Gtk.ScrolledWindow ();
        s.child = view;
        return s;
    }

    private Gtk.Button bar_key (string icon, string says, string shortcut) {
        var b = new Gtk.Button.from_icon_name (icon);
        b.add_css_class ("key");
        b.tooltip_text = "%s (%s)".printf (says, shortcut);
        b.valign = Gtk.Align.CENTER;
        b.update_property (Gtk.AccessibleProperty.LABEL, says, -1);
        return b;
    }

    private Gtk.Widget build_bar () {
        var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        bar.add_css_class ("chooser-bar");
        Crimson.on_glass (bar);
        back_key = bar_key ("go-previous-symbolic", "Back", "Alt+Left");
        back_key.clicked.connect (go_back);
        bar.append (back_key);
        up_key = bar_key ("go-up-symbolic", "Up a folder", "Alt+Up");
        up_key.clicked.connect (go_up);
        bar.append (up_key);

        crumbs_box.add_css_class ("chooser-path");
        path_scroll.child = crumbs_box;
        path_scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
        path_scroll.hscrollbar_policy = Gtk.PolicyType.EXTERNAL;
        path_scroll.valign = Gtk.Align.CENTER;
        // a path too long for the room shows its end, where the files are
        path_scroll.hadjustment.changed.connect (() => {
            path_scroll.hadjustment.value = path_scroll.hadjustment.upper - path_scroll.hadjustment.page_size;
        });
        path_entry.placeholder_text = "Type a path";
        path_entry.valign = Gtk.Align.CENTER;
        path_entry.add_css_class ("pill-field");
        path_entry.update_property (Gtk.AccessibleProperty.LABEL, "Path", -1);
        path_entry.activate.connect (open_typed);
        path_entry.changed.connect (() => path_entry.remove_css_class ("error"));
        path_stack.add_named (path_scroll, "crumbs");
        path_stack.add_named (path_entry, "entry");
        path_stack.hexpand = true;
        bar.append (path_stack);

        search.add_css_class ("pill-field");
        search.placeholder_text = "Search here";
        search.valign = Gtk.Align.CENTER;
        search.update_property (Gtk.AccessibleProperty.LABEL, "Search here", -1);
        search.search_changed.connect (() => load.begin ());
        search.activate.connect (() => focus_files ());
        search.stop_search.connect (() => {
            if (search.text == "") finish ({}); else search.text = "";
        });
        bar.append (search);

        if (request.saving || request.mode == ChooserMode.FOLDER) {
            folder_key = new Gtk.MenuButton ();
            folder_key.icon_name = "folder-new-symbolic";
            folder_key.tooltip_text = "New folder (Ctrl+Shift+N)";
            folder_key.valign = Gtk.Align.CENTER;
            folder_key.update_property (Gtk.AccessibleProperty.LABEL, "New folder", -1);
            folder_key.popover = new_folder ();
            bar.append (folder_key);
        }
        view_key = bar_key ("view-grid-symbolic", "Show as pictures", "Ctrl+2");
        view_key.clicked.connect (() => show_as (!memory.grid));
        bar.append (view_key);
        return bar;
    }

    private Gtk.Popover new_folder () {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        var name = new Gtk.Entry ();
        name.placeholder_text = "Folder name";
        name.update_property (Gtk.AccessibleProperty.LABEL, "Folder name", -1);
        name.width_chars = 24;
        var problem = Crimson.muted ("");
        problem.xalign = 0;
        problem.wrap = true;
        problem.max_width_chars = 28;
        problem.visible = false;
        var make = Crimson.pill ("Create", true);
        make.halign = Gtk.Align.END;
        box.append (name);
        box.append (problem);
        box.append (make);
        var pop = new Gtk.Popover ();
        pop.child = box;
        pop.show.connect (() => {
            problem.visible = false;
            name.text = Path.is_absolute (location) ? free_name (location, "New folder", false) : "";
            name.grab_focus ();
        });
        make.clicked.connect (() => {
            var why = save_name_problem (name.text);
            var path = Path.build_filename (location, name.text.strip ());
            if (why == null) {
                try { File.new_for_path (path).make_directory (); }
                catch (Error e) { why = (e is IOError.EXISTS) ? "There's already something with that name here." : e.message; }
            }
            problem.label = why ?? "";
            problem.visible = why != null;
            if (why != null) return;
            pop.popdown ();
            go (path);
        });
        name.activate.connect (() => make.clicked ());
        return pop;
    }

    private Gtk.Widget build_empty () {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        b.valign = Gtk.Align.CENTER;
        b.margin_start = 24; b.margin_end = 24;
        empty_title.add_css_class ("heading");
        empty_body.add_css_class ("caption");
        foreach (var l in new Gtk.Label[] { empty_title, empty_body }) {
            l.wrap = true;
            l.justify = Gtk.Justification.CENTER;
            b.append (l);
        }
        return b;
    }

    private Gtk.Widget build_foot () {
        var foot = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        foot.add_css_class ("chooser-foot");
        Crimson.on_glass (foot);
        if (request.mode == ChooserMode.SAVE) {
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            var l = new Gtk.Label.with_mnemonic ("_Name");
            l.mnemonic_widget = name_entry;
            row.append (l);
            name_entry.hexpand = true;
            name_entry.add_css_class ("pill-field");
            name_entry.activate.connect (() => take.begin ());
            name_entry.changed.connect (() => refresh ());
            row.append (name_entry);
            foot.append (row);
        }
        if (request.choices.length > 0 || request.filters.length > 1) {
            var row = new Gtk.FlowBox ();
            row.selection_mode = Gtk.SelectionMode.NONE;
            row.column_spacing = 14;
            row.row_spacing = 8;
            row.max_children_per_line = 4;
            if (request.filters.length > 1) {
                string[] names = {};
                foreach (var f in request.filters) names += f.name;
                var d = choice (names, 190);
                d.selected = request.filter;
                d.notify["selected"].connect (() => {
                    request.filter = (int) d.selected;
                    filter.changed (Gtk.FilterChange.DIFFERENT);
                    show_view ();
                });
                add_option (row, "File type", d);
            }
            foreach (var c in request.choices) {
                if (c.tick) {
                    var t = new Gtk.CheckButton.with_label (c.label);
                    t.active = c.chosen == "true";
                    t.toggled.connect (() => { c.chosen = t.active ? "true" : "false"; });
                    add_option (row, null, t);
                } else {
                    var d = choice (c.labels, 150);
                    for (int i = 0; i < c.ids.length; i++) if (c.ids[i] == c.chosen) d.selected = i;
                    d.notify["selected"].connect (() => { c.chosen = c.ids[d.selected]; });
                    add_option (row, c.label, d);
                }
            }
            foot.append (row);
        }
        var keys = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        words.add_css_class ("caption");
        words.xalign = 0;
        words.hexpand = true;
        words.ellipsize = Pango.EllipsizeMode.MIDDLE;
        keys.append (words);
        var cancel = Crimson.pill ("Cancel");
        cancel.clicked.connect (() => finish ({}));
        keys.append (cancel);
        accept = Crimson.pill (request.accept, true);
        accept.use_underline = true;
        accept.clicked.connect (() => take.begin ());
        keys.append (accept);
        foot.append (keys);
        return foot;
    }

    private void add_option (Gtk.FlowBox row, string? label, Gtk.Widget control) {
        var b = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        b.halign = Gtk.Align.START;
        if (label != null) {
            var l = new Gtk.Label (label);
            b.append (l);
            control.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
        }
        b.append (control);
        row.append (b);
        // the control has the keys, not the cell round it
        b.get_parent ().focusable = false;
    }

    // ── the files, as a list and as pictures ──

    private delegate Gtk.Widget MakeCell ();
    private delegate void FillCell (Gtk.Widget w, Entry e);

    private Gtk.ListItemFactory cells (owned MakeCell make, owned FillCell fill) {
        var f = new Gtk.SignalListItemFactory ();
        f.setup.connect ((o) => { ((Gtk.ListItem) o).child = make (); });
        f.bind.connect ((o) => {
            var li = (Gtk.ListItem) o;
            var e = (Entry) li.item;
            var w = li.child;
            fill (w, e);
            ulong id = e.changed.connect (() => fill (w, e));
            w.set_data<ulong> ("changed", id);
        });
        f.unbind.connect ((o) => {
            var li = (Gtk.ListItem) o;
            ((Entry) li.item).disconnect (li.child.get_data<ulong> ("changed"));
        });
        return f;
    }

    private Gtk.ColumnViewColumn column (string title, SortBy by, int width, owned MakeCell make, owned FillCell fill) {
        var c = new Gtk.ColumnViewColumn (title, cells ((owned) make, (owned) fill));
        c.sorter = new Gtk.CustomSorter ((a, b) => compare_entries ((Entry) a, (Entry) b, by));
        c.resizable = true;
        if (width > 0) c.fixed_width = width; else c.expand = true;
        list.append_column (c);
        return c;
    }

    private Gtk.Widget quiet () {
        var l = new Gtk.Label ("");
        l.xalign = 0;
        l.ellipsize = Pango.EllipsizeMode.END;
        l.add_css_class ("muted");
        l.add_css_class ("figures");
        return l;
    }

    private void build_list () {
        list = new Gtk.ColumnView (selection);
        list.reorderable = false;
        list.enable_rubberband = request.multiple;
        list.update_property (Gtk.AccessibleProperty.LABEL, "Files", -1);
        by_name = column ("Name", SortBy.NAME, 0, () => {
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            var img = new Gtk.Image ();
            img.pixel_size = 18;
            row.append (img);
            var l = new Gtk.Label ("");
            l.xalign = 0;
            l.hexpand = true;
            l.width_chars = 12;
            l.ellipsize = Pango.EllipsizeMode.MIDDLE;
            row.append (l);
            return row;
        }, (w, e) => {
            var img = (Gtk.Image) w.get_first_child ();
            show_kind (img, e);
            name_into ((Gtk.Label) img.get_next_sibling (), e);
        });
        column ("Kind", SortBy.KIND, 150, quiet, (w, e) => {
            // found below here or among the recent ones, a file says where it is instead
            ((Gtk.Label) w).label = e.place != null ? place_text (Filename.display_name (e.place), home) : kind_name (e.kind);
        });
        column ("Size", SortBy.SIZE, 90, quiet, (w, e) => { ((Gtk.Label) w).label = e.is_dir ? "" : file_size_text (e.size); });
        by_date = column ("Modified", SortBy.MODIFIED, 140, quiet, (w, e) => { ((Gtk.Label) w).label = when_text (e.modified); });
        var order = new Gtk.MultiSorter ();
        order.append (new Gtk.CustomSorter ((a, b) => folders_first ((Entry) a, (Entry) b)));
        order.append (list.sorter);
        sorted.sorter = order;
        list.sort_by_column (by_name, Gtk.SortType.ASCENDING);
        list.activate.connect (open_at);
    }

    private void name_into (Gtk.Label l, Entry e) {
        l.label = e.name;
        l.tooltip_text = e.name;
        if (e.hidden) l.add_css_class ("faint"); else l.remove_css_class ("faint");
    }

    private void build_grid () {
        grid = new Gtk.GridView (selection, cells (() => {
            var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            b.halign = Gtk.Align.CENTER;
            var img = new Gtk.Image ();
            img.set_size_request (112, 84);
            var pic = new Gtk.Picture ();
            pic.content_fit = Gtk.ContentFit.CONTAIN;
            pic.can_shrink = true;
            pic.set_size_request (112, 84);
            var l = new Gtk.Label ("");
            l.wrap = true;
            l.wrap_mode = Pango.WrapMode.WORD_CHAR;
            l.lines = 2;
            l.ellipsize = Pango.EllipsizeMode.MIDDLE;
            l.justify = Gtk.Justification.CENTER;
            l.max_width_chars = 14;
            l.width_chars = 12;
            b.append (img);
            b.append (pic);
            b.append (l);
            return b;
        }, (w, e) => {
            var img = (Gtk.Image) w.get_first_child ();
            var pic = (Gtk.Picture) img.get_next_sibling ();
            show_large (img, e, home);
            img.pixel_size = e.is_dir ? 76 : 44;
            var t = (e.thumb as Gdk.Texture) ?? thumbs.lookup (e);
            if (t == null) thumbs.want (e);
            pic.paintable = t;
            pic.visible = t != null;
            img.visible = t == null;
            name_into ((Gtk.Label) pic.get_next_sibling (), e);
        }));
        grid.max_columns = 12;
        grid.min_columns = 2;
        grid.enable_rubberband = request.multiple;
        grid.update_property (Gtk.AccessibleProperty.LABEL, "Files", -1);
        grid.activate.connect (open_at);
    }

    private void show_as (bool pictures) {
        memory.grid = pictures;
        show_view ();
        focus_files ();
    }

    private void focus_files () {
        if (views.visible_child_name != "empty") views.visible_child.child_focus (Gtk.DirectionType.TAB_FORWARD);
    }

    private void show_view () {
        view_key.icon_name = memory.grid ? "view-list-symbolic" : "view-grid-symbolic";
        var says = memory.grid ? "Show as a list" : "Show as pictures";
        view_key.tooltip_text = "%s (%s)".printf (says, memory.grid ? "Ctrl+1" : "Ctrl+2");
        view_key.update_property (Gtk.AccessibleProperty.LABEL, says, -1);
        if (sorted.get_n_items () > 0) { views.visible_child_name = memory.grid ? "grid" : "list"; refresh (); return; }
        if (trouble == null) {
            empty_title.label = search.text.strip () != "" ? "Nothing found" : (request.folders_only ? "No folders here" : "Nothing to choose here");
            empty_body.label = store.get_n_items () > 0 && !request.folders_only ? "There are files of other types, or hidden ones." : "";
        }
        empty_body.visible = empty_body.label != "";
        views.visible_child_name = "empty";
        refresh ();
    }

    // ── going about ──

    private void go (string place, bool remember = true) {
        if (remember && location != "" && place != location) back.add (location);
        location = place;
        fresh = true;
        if (search.text != "") search.text = "";
        path_stack.visible_child_name = "crumbs";
        // nothing of the last place can be chosen while this one is read
        store.remove_all ();
        by_path.remove_all ();
        fill_crumbs ();
        mark_place ();
        list.sort_by_column (place == RECENT_PLACE ? by_date : by_name, place == RECENT_PLACE ? Gtk.SortType.DESCENDING : Gtk.SortType.ASCENDING);
        watch ();
        refresh ();
        load.begin ();
    }

    private void go_back () {
        if (back.length == 0) return;
        var to = back[back.length - 1];
        back.remove_index (back.length - 1);
        go (to, false);
    }

    private void go_up () {
        if (!Path.is_absolute (location) || location == "/") return;
        select_next = location;
        go (Path.get_dirname (location));
    }

    /// Reads the folder again a moment after something in it changed (a download finishing beside the chooser).
    private void watch () {
        if (monitor != null) monitor.cancel ();
        monitor = null;
        if (!Path.is_absolute (location)) return;
        try {
            monitor = File.new_for_path (location).monitor_directory (FileMonitorFlags.WATCH_MOVES);
            monitor.changed.connect (() => {
                if (again_id != 0 || done) return;
                again_id = Timeout.add (400, () => { again_id = 0; load.begin (); return Source.REMOVE; });
            });
        } catch (Error e) { monitor = null; }
    }

    private async void load () {
        if (done) return;
        if (loading != null) loading.cancel ();
        var c = new Cancellable ();
        loading = c;
        var query = search.text.strip ();
        var place = location;
        var got = new GenericArray<Entry> ();
        string? problem = null;
        try {
            if (place == RECENT_PLACE) {
                foreach (var e in recent ()) if (name_matches (e.name, search_words (query))) got.add (e);
            } else if (query != "") got = yield search_below (place, query, memory.hidden, 500, c);
            else got = yield list_folder (place, c);
        } catch (Error e) {
            if (e is IOError.CANCELLED) return;
            problem = e.message;
        }
        if (c.is_cancelled () || done) return;
        update_entries (store, got, false);
        by_path.remove_all ();
        for (uint i = 0; i < store.get_n_items (); i++) {
            var e = (Entry) store.get_item (i);
            by_path.insert (e.path, e);
        }
        trouble = problem;
        if (trouble != null) { empty_title.label = "This folder can't be opened"; empty_body.label = trouble; }
        show_view ();
        if (select_next != null) {
            choose (select_next);
            select_next = null;
        } else if (fresh && !(get_focus () is Gtk.Editable)) focus_files ();
        fresh = false;
    }

    private void choose (string path) {
        for (uint i = 0; i < sorted.get_n_items (); i++)
            if (((Entry) sorted.get_item (i)).path == path) { jump (i); return; }
    }

    private void jump (uint at) {
        var how = Gtk.ListScrollFlags.SELECT | Gtk.ListScrollFlags.FOCUS;
        if (memory.grid) { grid.scroll_to (at, how, null); grid.grab_focus (); }
        else { list.scroll_to (at, null, how, null); list.grab_focus (); }
    }

    private GenericArray<Entry> recent () {
        var l = new GenericArray<Entry> ();
        foreach (var info in Gtk.RecentManager.get_default ().get_items ()) {
            var path = File.new_for_uri (info.get_uri ()).get_path ();
            if (path == null || !exists (path)) continue;
            var e = Entry.for_path (path);
            e.place = Path.get_dirname (path);
            var when = info.get_modified ();
            if (when != null) e.modified = when.to_unix ();
            l.add (e);
            if (l.length >= 200) break;
        }
        return l;
    }

    private void fill_crumbs () {
        for (var c = crumbs_box.get_first_child (); c != null; c = crumbs_box.get_first_child ()) crumbs_box.remove (c);
        if (location == RECENT_PLACE) { crumbs_box.append (crumb ("Recent", RECENT_PLACE, true)); return; }
        var parts = crumbs (location, home);
        for (int i = 0; i < parts.length; i++) {
            if (i > 0) {
                var sep = new Gtk.Label ("›");
                sep.add_css_class ("muted");
                crumbs_box.append (sep);
            }
            crumbs_box.append (crumb (Filename.display_name (parts[i].label), parts[i].path, i == parts.length - 1));
        }
    }

    private Gtk.Button crumb (string label, string to, bool here) {
        var b = new Gtk.Button.with_label (label);
        b.add_css_class ("flat");
        if (here) b.add_css_class ("here");
        b.clicked.connect (() => { if (to != location) go (to); });
        return b;
    }

    // ── the places ──

    private string? special (UserDirectory d, string name) {
        var p = Environment.get_user_special_dir (d);
        if (home != Environment.get_home_dir () || p == null || p == home || !FileUtils.test (p, FileTest.IS_DIR)) p = Path.build_filename (home, name);
        return FileUtils.test (p, FileTest.IS_DIR) ? p : null;
    }

    private Gtk.Box place_group (string title) {
        var k = Crimson.kicker (title);
        k.add_css_class ("group");
        places.append (k);
        var g = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
        places.append (g);
        return g;
    }

    private Gtk.Button place (Gtk.Box g, string label, string icon, string? to) {
        var b = new Gtk.Button ();
        b.add_css_class ("nav");
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var img = new Gtk.Image.from_icon_name (icon);
        img.pixel_size = 16;
        row.append (img);
        var l = new Gtk.Label (label);
        l.xalign = 0;
        l.ellipsize = Pango.EllipsizeMode.END;
        row.append (l);
        b.child = row;
        b.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
        if (to != null) {
            b.set_data<string> ("to", to);
            b.clicked.connect (() => { if (to != location) go (to); });
            place_buttons.add (b);
        }
        g.append (b);
        return b;
    }

    private void fill_places () {
        if (done) return;
        for (var c = places.get_first_child (); c != null; c = places.get_first_child ()) places.remove (c);
        place_buttons.remove_range (0, place_buttons.length);
        var g = place_group ("Places");
        // a recent file is something to open; there's nowhere among them to save to
        if (request.mode == ChooserMode.OPEN) place (g, "Recent", "document-open-recent-symbolic", RECENT_PLACE);
        place (g, "Home", "user-home-symbolic", home);
        UserDirectory[] dirs = { UserDirectory.DESKTOP, UserDirectory.DOCUMENTS, UserDirectory.DOWNLOAD, UserDirectory.PICTURES, UserDirectory.MUSIC, UserDirectory.VIDEOS };
        string[] names = { "Desktop", "Documents", "Downloads", "Pictures", "Music", "Videos" };
        string[] icons = { "user-desktop-symbolic", "folder-documents-symbolic", "folder-download-symbolic", "folder-pictures-symbolic", "folder-music-symbolic", "folder-videos-symbolic" };
        for (int i = 0; i < dirs.length; i++) {
            var p = special (dirs[i], names[i]);
            if (p != null) place (g, names[i], icons[i], p);
        }

        string text;
        try { FileUtils.get_contents (bookmarks_file (), out text); } catch (FileError e) { text = ""; }
        var pins = Bookmarks.parse (text).pins ();
        if (pins.length > 0 && home == Environment.get_home_dir ()) {
            g = place_group ("Pinned");
            foreach (var pin in pins) place (g, Filename.display_name (pin.label), "view-pin-symbolic", pin.path);
        }

        g = place_group ("Drives");
        place (g, "This computer", "computer-symbolic", "/");
        foreach (var m in volumes.get_mounts ()) {
            var path = m.get_root ().get_path ();
            if (m.is_shadowed () || path == null || path == "/") continue;
            bool net = !m.get_root ().get_uri ().has_prefix ("file://") || path.contains ("/gvfs/");
            place (g, m.get_name (), net ? "network-server-symbolic" : (m.can_eject () ? "drive-removable-media-symbolic" : "drive-harddisk-symbolic"), path);
        }
        foreach (var v in volumes.get_volumes ()) {
            if (v.get_mount () != null || !v.can_mount ()) continue;
            var b = place (g, v.get_name (), v.can_eject () ? "drive-removable-media-symbolic" : "drive-harddisk-symbolic", null);
            b.tooltip_text = "Open the drive";
            b.clicked.connect (() => mount.begin (v));
        }
        mark_place ();
    }

    private async void mount (Volume v) {
        try {
            yield v.mount (MountMountFlags.NONE, new Gtk.MountOperation (this), null);
            var m = v.get_mount ();
            var path = m != null ? m.get_root ().get_path () : null;
            if (path != null && !done) go (path);
        } catch (Error e) {
            if (!done && !(e is IOError.FAILED_HANDLED)) yield Crimson.tell (this, "The drive can't be opened", e.message);
        }
    }

    private void mark_place () {
        foreach (var b in place_buttons) {
            bool on = b.get_data<string> ("to") == location;
            if (on) b.add_css_class ("on"); else b.remove_css_class ("on");
            b.update_state (Gtk.AccessibleState.PRESSED, on ? Gtk.AccessibleTristate.TRUE : Gtk.AccessibleTristate.FALSE, -1);
        }
    }

    // ── choosing ──

    private bool can_write { get { return Path.is_absolute (location) && Posix.access (location, Posix.W_OK) == 0; } }

    /// The keys and the words along the foot, from what's chosen.
    private void refresh () {
        if (done) return;
        back_key.sensitive = back.length > 0;
        up_key.sensitive = Path.is_absolute (location) && location != "/";
        if (folder_key != null) folder_key.sensitive = can_write;
        var e = chosen ();
        bool ready = false;
        string say = "";
        switch (request.mode) {
        case ChooserMode.OPEN:
            int files = 0;
            int64 size = 0;
            foreach (var each in e) if (!each.is_dir) { files++; size += each.size; }
            ready = e.length > 0 && (files == e.length || e.length == 1);
            if (files < e.length && e.length > 1) say = "Choose files only, or open one folder";
            else if (files == 1) say = e[0].name;
            else if (files > 1) say = "%d files, %s".printf (files, file_size_text (size));
            break;
        case ChooserMode.FOLDER:
            ready = e.length > 0 || Path.is_absolute (location);
            if (e.length > 1) say = "%d folders".printf (e.length);
            else if (ready) say = place_text (Filename.display_name (e.length == 1 ? e[0].path : location), home);
            break;
        default:
            ready = can_write && (request.mode == ChooserMode.SAVE_FILES || name_entry.text.strip () != "");
            if (!can_write) say = "You can't save in this folder";
            else if (request.mode == ChooserMode.SAVE_FILES) say = "%s to %s".printf (items_text (request.files.length), here ());
            else say = "In %s".printf (here ());
            break;
        }
        accept.sensitive = ready;
        words.label = say;
        words.tooltip_text = say;
    }

    private string here () { return place_text (Filename.display_name (location), home); }

    private void open_at (uint at) {
        var e = sorted.get_item (at) as Entry;
        if (e == null) return;
        if (e.is_dir) { go (e.path); return; }
        selection.select_item (at, true);
        take.begin ();
    }

    /// The path typed over the crumbs: a folder is gone to, a file is chosen, and a name that's new is what to save as.
    private void open_typed () {
        if (path_entry.text.strip () == "") { path_stack.visible_child_name = "crumbs"; return; }
        var path = typed_path (path_entry.text, Path.is_absolute (location) ? location : home, home);
        if (FileUtils.test (path, FileTest.IS_DIR)) { go (path); focus_files (); return; }
        var dir = Path.get_dirname (path);
        bool there = exists (path);
        if (request.mode == ChooserMode.SAVE && FileUtils.test (dir, FileTest.IS_DIR)) {
            go (dir);
            name_entry.text = Filename.display_basename (path);
            name_entry.grab_focus ();
        } else if (request.mode == ChooserMode.OPEN && there) {
            location = dir;
            finish ({ path });
        } else path_entry.add_css_class ("error");
    }

    private bool asking;

    /// The main key: opens the one folder that's chosen, or answers.
    private async void take () {
        if (done || asking || !accept.sensitive) return;
        var e = chosen ();
        string[] paths = {};
        switch (request.mode) {
        case ChooserMode.OPEN:
            if (e.length == 1 && e[0].is_dir) { go (e[0].path); return; }
            foreach (var each in e) paths += each.path;
            break;
        case ChooserMode.FOLDER:
            foreach (var each in e) paths += each.path;
            if (paths.length == 0) paths = { location };
            break;
        case ChooserMode.SAVE_FILES:
            paths = save_targets (location, request.files);
            break;
        case ChooserMode.SAVE:
            var name = name_entry.text;
            // a path can be typed as the name, too
            if (name.contains ("/") || name == "~") { path_entry.text = name; open_typed (); if (path_entry.has_css_class ("error")) words.label = "There's no such folder"; return; }
            var why = save_name_problem (name);
            if (why != null) { words.label = why; return; }
            string raw = name;
            try { raw = Filename.from_utf8 (name, -1, null, null); } catch (ConvertError err) { }
            var path = Path.build_filename (location, raw);
            if (FileUtils.test (path, FileTest.IS_DIR)) { go (path); return; }
            if (exists (path)) {
                asking = true;
                int answer = yield Crimson.ask (this, "Replace “%s”?".printf (name), "There's already a file with this name in %s. What's in it will be lost.".printf (here ()),
                    { "Cancel", "Replace" }, 0, 1, true);
                asking = false;
                if (answer != 1 || done) return;
            }
            paths = { path };
            break;
        }
        if (paths.length > 0) finish (paths);
    }

    // ── the keyboard ──

    private bool key (uint k, uint code, Gdk.ModifierType state) {
        bool ctrl = (state & Gdk.ModifierType.CONTROL_MASK) != 0, alt = (state & Gdk.ModifierType.ALT_MASK) != 0;
        if (k == Gdk.Key.Escape) {
            if (path_stack.visible_child_name == "entry") { path_stack.visible_child_name = "crumbs"; focus_files (); }
            else finish ({});
            return true;
        }
        if (alt) {
            switch (k) {
            case Gdk.Key.Up: go_up (); return true;
            case Gdk.Key.Left: go_back (); return true;
            case Gdk.Key.Home: go (home); return true;
            default: return false;
            }
        }
        if (ctrl) {
            switch (Gdk.keyval_to_lower (k)) {
            case Gdk.Key.l: type_path (Path.is_absolute (location) ? Filename.display_name (location) : ""); return true;
            case Gdk.Key.f: search.grab_focus (); return true;
            case Gdk.Key.h:
                memory.hidden = !memory.hidden;
                filter.changed (Gtk.FilterChange.DIFFERENT);
                if (search.text != "") load.begin (); else show_view ();
                return true;
            case Gdk.Key.n:
                if ((state & Gdk.ModifierType.SHIFT_MASK) == 0 || folder_key == null || !folder_key.sensitive) return false;
                folder_key.popup ();
                return true;
            case Gdk.Key.@1: show_as (false); return true;
            case Gdk.Key.@2: show_as (true); return true;
            default: return false;
            }
        }
        if (get_focus () is Gtk.Editable) return false;
        if (k == Gdk.Key.BackSpace) { go_up (); return true; }
        unichar c = Gdk.keyval_to_unicode (k);
        if (c == 0 || !c.isprint () || (c == ' ' && typed == "")) return false;
        if (c == '/' || c == '~') { type_path (c.to_string ()); return true; }
        // typing goes to the file whose name begins so
        var now = get_monotonic_time ();
        if (now - typed_at > 1000000) typed = "";
        typed_at = now;
        typed += c.to_string ();
        var set = selection.get_selection ();
        uint at = jump_to (sorted, typed, set.get_size () > 0 ? set.get_nth (0) : 0);
        if (at != uint.MAX) jump (at);
        return true;
    }

    private void type_path (string start) {
        path_entry.text = start;
        path_entry.remove_css_class ("error");
        path_stack.visible_child_name = "entry";
        path_entry.grab_focus ();
        path_entry.set_position (-1);
    }
}

}

// SPDX-License-Identifier: GPL-3.0-or-later
// Files' window: places down the left (with drives' fill, pins, tags and the network), tabs, the path and search,
// kinds to narrow the files to, the views, the Shelf (files gathered from anywhere, to move or copy together), the
// status strip (copies under way, in the display's red digits) and the details on the right (a preview, facts, tags
// and earlier versions).
//   crimson-files [--sample [list|grid|columns|split|trash|search|rename|connect|narrow|ask|preview]] [--screenshot FILE] [--light] [FOLDER|FILE…]
using Utility;

namespace Utility {

public delegate void ActFn (Variant? p);
public delegate FilesWindow MakeWindow (string start);

public class FilesWindow : Gtk.ApplicationWindow, Opener {
    public Hub hub;
    private GenericArray<FTab> tabs = new GenericArray<FTab> ();
    private FTab? tab;
    private Gtk.Box tab_strip = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
    private Gtk.Stack tab_stack = new Gtk.Stack ();
    private Gtk.Box side = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Box side_places = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.ScrolledWindow side_scroll = new Gtk.ScrolledWindow ();
    private GenericArray<Gtk.Button> place_buttons = new GenericArray<Gtk.Button> ();
    private VolumeMonitor volumes;
    private string[] remotes = {};
    private Gtk.Button back_btn;
    private Gtk.Button fwd_btn;
    private Gtk.Stack path_stack = new Gtk.Stack ();
    private Gtk.ScrolledWindow path_scroll = new Gtk.ScrolledWindow ();
    private Gtk.Box crumbs_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.Entry path_entry = new Gtk.Entry ();
    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.Button search_key;
    private Gtk.Button[] view_btns = {};
    private Gtk.Button split_btn;
    private Gtk.Box chips = new Crimson.KeyTray ();
    private Gtk.ScrolledWindow chips_scroll = new Gtk.ScrolledWindow ();
    private Gtk.MenuButton more_kinds = new Gtk.MenuButton ();
    private Gtk.Box other_kinds = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
    private Gtk.Button[] kind_keys = {};
    private uint layout_id;
    private Gtk.Box shelf = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
    private Gtk.Box shelf_items = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    private Gtk.ScrolledWindow shelf_scroll = new Gtk.ScrolledWindow ();
    private Gtk.Label shelf_sub = new Gtk.Label ("");
    private Gtk.MenuButton shelf_count = new Gtk.MenuButton ();
    private Gtk.ScrolledWindow shelf_list = new Gtk.ScrolledWindow ();
    private Gtk.Box shelf_actions = new Crimson.KeyTray ();
    private Gtk.Button shelf_move;
    private Gtk.Button shelf_copy;
    private Gtk.Label status_dot = new Gtk.Label ("●");
    private Gtk.Label status_words = new Gtk.Label ("");
    private Gtk.ProgressBar status_bar = new Gtk.ProgressBar ();
    private Gtk.Button status_stop = Crimson.icon_key ("process-stop-symbolic", "Stop");
    private Gtk.Box lcd_sel;
    private Gtk.Box lcd_shelf;
    private Gtk.Widget lcd_rule;
    private Gtk.Box lcd_speed;
    private Gtk.Box lcd_left;
    private Gtk.Box lcd_free;
    private Gtk.Box transfer = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);
    private Gtk.Label lcd_percent = new Gtk.Label ("");
    private Gtk.Box work = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.Overlay browser = new Gtk.Overlay ();
    private Gtk.ScrolledWindow details_scroll = new Gtk.ScrolledWindow ();
    private Gtk.Box details = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
    private string? details_path;
    private int details_gen;
    // the details' counting (a folder's size, all of it): one at a time, stopped when the selection changes, so a
    // rubber-band drag over big folders doesn't pile up walks through them (each holds folders open: enough of them
    // and the program runs out of files and can't draw)
    private Cancellable? counting;
    private uint refresh_id;
    private uint details_id;
    private uint selection_id;
    private uint sidebar_id;
    private uint note_id;
    private bool narrow_details;
    private bool narrow_side;
    private bool compact_search;
    private bool searching;
    private bool? details_requested;
    private string details_location = "";
    private bool quiet_search;
    private bool dragging_in;                  // files are being dragged over the window: the Shelf shows to take them
    private Gtk.Box brand = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private string? free_for;
    private string free_text = "–";
    private string[] clip_paths = {};

    public FilesWindow (Gtk.Application app, Hub hub, string start) {
        Object (application: app, title: "Files");
        this.hub = hub;
        set_default_size (1280, 800);
        add_css_class ("files-window");
        Crimson.glass_window (this);
        files_css ();
        Crimson.glass_pills ();
        files_icons ();
        Gtk.IconTheme.get_for_display (get_display ()).add_resource_path ("/org/redstaros/files/icons");
        build ();
        actions ();
        notify["default-width"].connect (() => fit_to (default_width));
        volumes = VolumeMonitor.get ();
        volumes.mount_added.connect (() => { sidebar_soon (); reload_trash (); });
        volumes.mount_removed.connect (() => { sidebar_soon (); reload_trash (); });
        volumes.mount_changed.connect (() => sidebar_soon ());
        volumes.volume_added.connect (() => sidebar_soon ());
        volumes.volume_removed.connect (() => sidebar_soon ());
        hub.pins_changed.connect (() => sidebar_soon ());
        hub.store.changed.connect (() => { sidebar_soon (); refresh_soon (); });
        hub.transfers_changed.connect (() => refresh_status ());
        hub.transfer_done.connect ((t) => {
            if (t.errors.length > 0) show_error ("Some things couldn't be %s".printf (t.move ? "moved" : "copied"), string.joinv ("\n", t.errors.data));
            else if (t.made_to.length > 0 && active.location == t.dest) active.select_paths (t.made_to.data);
            note (hub.note);
            sidebar_soon ();
        });
        hub.history.changed.connect (() => refresh_soon ());
        hub.thumbs.ready.connect ((path, tx) => { if (path == details_path) details_soon (); });
        load_remotes.begin ();
        new_tab (start);
        rebuild_sidebar ();
        rebuild_shelf ();
    }

    public Pane active { get { return tab.pane; } }

    public void open_path (string path) {
        if (FileUtils.test (path, FileTest.IS_DIR)) { new_tab (path); return; }
        new_tab (Path.get_dirname (path));
        var p = active;
        p.load.begin (path);
    }

    /// Leave room for the list before showing both side panels. Fold the places
    /// before the toolbar and sidebar together would prevent a further resize.
    private void fit_to (int w) {
        if (w <= 0) return;
        bool nd = w < 1240, ns = w < 940, compact = w < 1080;
        if (nd != narrow_details || ns != narrow_side || compact != compact_search) {
            if (nd != narrow_details) details_requested = null;
            narrow_details = nd;
            narrow_side = ns;
            compact_search = compact;
            fit ();
        }
    }

    private void show_details (bool show) {
        // Asking for details in a compact layout needn't change the saved
        // preference for a full window.
        bool temporary = narrow_details || tab.split || active.location == SEARCH;
        details_requested = temporary ? show : (bool?) null;
        if (!temporary) {
            hub.store.details = show;
            hub.store.save ();
        }
        fit_details ();
    }

    private void fit_details () {
        bool was = details_scroll.visible;
        if (details_location != active.location) {
            details_requested = null;
            details_location = active.location;
        }
        bool empty_search = active.location == SEARCH && active.selection.get_selection ().is_empty ();
        details_scroll.visible = details_requested ?? (hub.store.details && !narrow_details && !tab.split && !empty_search);
        // F9 can still inspect a file without widening a small window or
        // squeezing the two panes. Leave the Shelf and the copy controls free.
        bool overlay = narrow_details || tab.split;
        bool moved = details_scroll.visible && overlay != (details_scroll.get_parent () == browser);
        if (moved) {
            if (overlay) {
                work.remove (details_scroll);
                details_scroll.halign = Gtk.Align.END;
                browser.add_overlay (details_scroll);
            } else {
                browser.remove_overlay (details_scroll);
                details_scroll.halign = Gtk.Align.FILL;
                work.append (details_scroll);
            }
        }
        if (moved || was != details_scroll.visible) details_soon ();
        var action = lookup_action ("details") as SimpleAction;
        if (action != null) action.set_state (new Variant.boolean (details_scroll.visible));
    }

    private void fit_search () {
        bool field = (searching || active.location == SEARCH) && path_stack.visible_child_name != "entry";
        path_scroll.visible = !compact_search || !field;
        search.visible = !compact_search || field;
        search.hexpand = compact_search;
        search.width_request = narrow_details ? 150 : 210;
        search_key.visible = compact_search && !field;
        search_key.sensitive = search.sensitive;
    }

    private void fit () {
        fit_details ();
        fit_search ();
        bool was_rail = side.has_css_class ("rail");
        side_scroll.width_request = narrow_side ? 56 : 232;
        if (narrow_side) side.add_css_class ("rail"); else side.remove_css_class ("rail");
        brand.visible = !narrow_side;
        if (was_rail != narrow_side) rebuild_sidebar ();
        refresh_status ();
    }

    // ── the frame ──

    private void build () {
        var root = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);

        side.add_css_class ("fm-side");
        brand.margin_start = 10;
        brand.margin_bottom = 4;
        var name = new Gtk.Label ("Files");
        name.add_css_class ("fm-panel-title");
        name.xalign = 0;
        brand.append (name);
        side.append (brand);
        side.append (side_places);
        Crimson.on_glass (side_scroll);
        side_scroll.child = side;
        side_scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        side_scroll.width_request = 232;
        side_scroll.hexpand = false;
        root.append (side_scroll);

        var main = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        main.hexpand = true;
        var strip_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
        strip_row.add_css_class ("fm-tabs");
        Crimson.on_glass (strip_row);
        var strip_scroll = new Gtk.ScrolledWindow ();
        strip_scroll.child = tab_strip;
        strip_scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
        strip_scroll.hscrollbar_policy = Gtk.PolicyType.EXTERNAL;
        strip_scroll.propagate_natural_width = true;
        strip_scroll.hexpand = false;
        strip_row.append (strip_scroll);
        var plus = Crimson.icon_key ("list-add-symbolic", "New tab", "Ctrl+T");
        plus.action_name = "win.new-tab";
        strip_row.append (plus);
        main.append (strip_row);
        var tools = toolbar ();
        Crimson.on_glass (tools);
        main.append (tools);
        // the work, set into the glass: the folder, the Shelf and the strip, with the details beside them
        var folder = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        folder.hexpand = true;
        work.append (folder);
        main.append (Crimson.deck_sheet (work, "under-bar beside"));
        Crimson.word_menu (more_kinds, "More");
        var kinds = new Gtk.Popover ();
        kinds.child = other_kinds;
        more_kinds.popover = kinds;
        chips.add_css_class ("small");
        chips.halign = Gtk.Align.START;
        chips.margin_top = 12;
        chips.margin_start = 14;
        chips.margin_end = 14;
        chips.margin_bottom = 8;
        chips_scroll.child = chips;
        chips_scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
        chips_scroll.hscrollbar_policy = Gtk.PolicyType.EXTERNAL;
        chips_scroll.propagate_natural_height = true;
        chips_scroll.hadjustment.notify["page-size"].connect (layout_soon);
        var views = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        views.append (chips_scroll);
        tab_stack.vexpand = true;
        tab_stack.hexpand = true;
        tab_stack.margin_start = 10;
        tab_stack.margin_end = 10;
        tab_stack.transition_type = Gtk.StackTransitionType.NONE;
        views.append (tab_stack);
        browser.child = views;
        folder.append (browser);
        folder.append (build_shelf ());
        folder.append (build_status ());
        root.append (main);

        details.add_css_class ("fm-details-box");
        details.margin_start = 18; details.margin_end = 18; details.margin_top = 18; details.margin_bottom = 18;
        details_scroll.child = details;
        details_scroll.add_css_class ("fm-details");
        details_scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        details_scroll.width_request = 300;
        details_scroll.hexpand = false;
        details_scroll.visible = hub.store.details;
        work.append (details_scroll);
        var dragged = new Gtk.DropControllerMotion ();
        dragged.enter.connect (() => { dragging_in = true; show_shelf (); });
        dragged.leave.connect (() => {
            // after the drop has landed (on the Shelf or anywhere): one more look, then the tray goes if it's empty
            Timeout.add (250, () => { dragging_in = false; show_shelf (); return GLib.Source.REMOVE; });
        });
        root.add_controller (dragged);
        file_keys ();
        child = root;
    }

    private Gtk.Widget toolbar () {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        row.add_css_class ("fm-tools");
        back_btn = Crimson.nav_key (Crimson.KeyFace.Sign.BACK, "Back", "Alt+Left");
        back_btn.action_name = "win.back";
        fwd_btn = Crimson.nav_key (Crimson.KeyFace.Sign.FORWARD, "Forward", "Alt+Right");
        fwd_btn.action_name = "win.forward";
        row.append (new Crimson.NavPlate (back_btn, fwd_btn));

        crumbs_box.add_css_class ("crumbs");
        var edit = new Gtk.GestureClick ();
        edit.pressed.connect ((n, x, y) => { if (crumbs_box.pick (x, y, Gtk.PickFlags.DEFAULT) == crumbs_box) edit_path (); });
        crumbs_box.add_controller (edit);
        var entry_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        entry_box.add_css_class ("crumbs");
        path_entry.hexpand = true;
        path_entry.width_request = 360;
        path_entry.activate.connect (() => {
            var t = path_entry.text.strip ();
            if (t.has_prefix ("~")) t = hub.home + t.substring (1);
            if (t.contains ("://") && !t.has_prefix ("file://")) { path_stack.visible_child_name = "crumbs"; mount_server.begin (t); return; }
            if (t.has_prefix ("file://")) { try { t = Filename.from_uri (t); } catch (Error e) { } }
            if (FileUtils.test (t, FileTest.IS_DIR)) { path_stack.visible_child_name = "crumbs"; active.go (t); }
            else if (exists (t)) { path_stack.visible_child_name = "crumbs"; active.go (Path.get_dirname (t), true, t); }
            else path_entry.add_css_class ("error");
        });
        var esc = new Gtk.EventControllerKey ();
        esc.key_pressed.connect ((k, c, s) => {
            if (k == Gdk.Key.Escape) { path_stack.visible_child_name = "crumbs"; fit_search (); return true; }
            return false;
        });
        path_entry.add_controller (esc);
        var focus = new Gtk.EventControllerFocus ();
        focus.leave.connect (() => { path_stack.visible_child_name = "crumbs"; fit_search (); });
        path_entry.add_controller (focus);
        entry_box.append (path_entry);
        path_stack.add_named (crumbs_box, "crumbs");
        path_stack.add_named (entry_box, "entry");
        path_stack.hhomogeneous = false;
        path_stack.valign = Gtk.Align.CENTER;
        path_scroll.child = path_stack;
        path_scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
        path_scroll.hscrollbar_policy = Gtk.PolicyType.EXTERNAL;
        path_scroll.propagate_natural_width = true;
        path_scroll.propagate_natural_height = true;
        path_scroll.valign = Gtk.Align.CENTER;
        path_scroll.hexpand = true;
        path_scroll.min_content_width = 170;
        // where it is matters more than where it starts: a path too long for the room shows its end, once it's laid out
        path_scroll.hadjustment.notify["upper"].connect (() => path_to_end ());
        path_scroll.hadjustment.notify["page-size"].connect (() => {
            Idle.add (() => { fit_crumbs (); return GLib.Source.REMOVE; });
        });
        path_stack.halign = Gtk.Align.START;
        row.append (path_scroll);
        search.width_request = 210;
        search.add_css_class ("pill-field");
        search.valign = Gtk.Align.CENTER;
        search.search_changed.connect (() => { if (!quiet_search) active.search (search.text); });
        search.stop_search.connect (() => {
            search.text = "";
            searching = false;
            fit_search ();
            if (!search.visible) search_key.grab_focus ();
        });
        var search_focus = new Gtk.EventControllerFocus ();
        search_focus.enter.connect (() => searching = true);
        search_focus.leave.connect (() => { searching = false; fit_search (); });
        search.add_controller (search_focus);
        search_key = Crimson.icon_key ("system-search-symbolic", "Search", "Ctrl+F");
        search_key.action_name = "win.find";
        row.append (search_key);
        row.append (search);

        // icons, so the path keeps the room; the words are in the tooltips and for screen readers
        var views = new Crimson.KeyTray ();
        string[] labels = { "List", "Grid", "Columns" };
        string[] ids = { "list", "grid", "columns" };
        for (int i = 0; i < 3; i++) {
            var b = Crimson.icon_key ("crimson-files-%s-symbolic".printf (ids[i]), labels[i], "Ctrl+%d".printf (i + 1));
            b.action_name = "win.view";
            b.action_target = new Variant.string (ids[i]);
            views.append (b);
            view_btns += b;
        }
        split_btn = Crimson.icon_key ("crimson-files-split-symbolic", "Side by side", "F3");
        split_btn.tooltip_text = "Two folders side by side (F3)";
        split_btn.action_name = "win.split";
        views.append (split_btn);
        row.append (views);

        var menu = new Gtk.MenuButton ();
        Crimson.icon_menu (menu, "open-menu-symbolic", "Menu", null, 9);
        menu.menu_model = main_menu ();
        row.append (menu);
        return row;
    }

    private Gtk.Widget build_shelf () {
        shelf.add_css_class ("fm-shelf");
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        words.valign = Gtk.Align.CENTER;
        var t = new Gtk.Label ("Shelf");
        t.add_css_class ("heading");
        t.xalign = 0;
        words.append (t);
        shelf_sub.add_css_class ("caption");
        shelf_sub.xalign = 0;
        shelf_sub.wrap = true;
        words.append (shelf_sub);
        shelf.append (words);
        var pop = new Gtk.Popover ();
        shelf_count.direction = Gtk.ArrowType.UP;
        shelf_list.max_content_height = 320;
        shelf_list.propagate_natural_height = true;
        shelf_list.width_request = 320;
        shelf_list.hscrollbar_policy = Gtk.PolicyType.NEVER;
        pop.child = shelf_list;
        shelf_count.popover = pop;
        shelf_count.valign = Gtk.Align.CENTER;
        shelf_count.halign = Gtk.Align.START;
        shelf_count.hexpand = true;
        shelf.append (shelf_count);
        shelf_items.valign = Gtk.Align.END;
        shelf_scroll.child = shelf_items;
        shelf_scroll.vscrollbar_policy = Gtk.PolicyType.NEVER;
        shelf_scroll.hscrollbar_policy = Gtk.PolicyType.AUTOMATIC;
        shelf_scroll.hexpand = true;
        shelf_scroll.propagate_natural_height = true;
        shelf_scroll.propagate_natural_width = true;
        shelf.append (shelf_scroll);
        shelf_move = Crimson.pill ("Move here", true);
        shelf_move.clicked.connect (() => shelf_send (true));
        shelf_copy = Crimson.pill ("Copy here");
        shelf_copy.clicked.connect (() => shelf_send (false));
        var clear = Crimson.pill ("Clear");
        clear.clicked.connect (() => hub.store.clear_shelf ());
        shelf_actions.add_css_class ("small");
        shelf_actions.append (shelf_move);
        shelf_actions.append (shelf_copy);
        shelf_actions.append (clear);
        shelf_actions.valign = Gtk.Align.END;      // they stand on the shelf's ledge, with the files
        shelf.append (shelf_actions);
        var drop = new Gtk.DropTarget (typeof (Gdk.FileList), Gdk.DragAction.COPY | Gdk.DragAction.MOVE | Gdk.DragAction.LINK);
        drop.enter.connect ((x, y) => { shelf.add_css_class ("drop"); return Gdk.DragAction.LINK; });
        drop.motion.connect ((x, y) => Gdk.DragAction.LINK);
        drop.leave.connect (() => shelf.remove_css_class ("drop"));
        drop.drop.connect ((v, x, y) => {
            shelf.remove_css_class ("drop");
            var fl = (Gdk.FileList) v.get_boxed ();
            string[] paths = {};
            foreach (var f in fl.get_files ()) if (f.get_path () != null) paths += f.get_path ();
            hub.store.shelve (paths);
            return paths.length > 0;
        });
        shelf.add_controller (drop);
        hub.store.changed.connect (() => rebuild_shelf ());
        return shelf;
    }

    /// The Shelf is a tray above the strip: there while it holds files, or while files are dragged over the window
    /// (so there's somewhere to drop them), and away otherwise.
    private void show_shelf () {
        int n = hub.store.shelf.length;
        bool was = shelf.visible;
        shelf.visible = hub.store.shelf_shown && (n > 0 || dragging_in);
        if (was != shelf.visible && tab != null) details_soon ();   // which action carries the accent may change
        if (shelf.visible) status_row.add_css_class ("joined"); else status_row.remove_css_class ("joined");
    }

    private void rebuild_shelf () {
        var c = shelf_items.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); shelf_items.remove (c); c = n; }
        var folders = new GenericSet<string> (str_hash, str_equal);
        foreach (var p in hub.store.shelf) {
            folders.add (Path.get_dirname (p));
            var e = Entry.for_path (p);
            var chip = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            chip.add_css_class ("shelf-item");
            var img = new Gtk.Image ();
            img.pixel_size = 15;
            Pane.icon_into (img, e);
            chip.append (img);
            var go_to = new Gtk.Button ();
            go_to.add_css_class ("flat");
            var words = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            var l = new Gtk.Label (e.name);
            l.ellipsize = Pango.EllipsizeMode.MIDDLE;
            l.width_chars = int.min (e.name.char_count (), 16);
            l.max_width_chars = 22;
            words.append (l);
            var from = new Gtk.Label (Path.get_basename (Path.get_dirname (p)));
            from.add_css_class ("caption");
            from.ellipsize = Pango.EllipsizeMode.END;
            from.max_width_chars = 14;
            words.append (from);
            go_to.child = words;
            go_to.tooltip_text = exists (p) ? place_text (p, hub.home) : "Not there any more";
            if (!exists (p)) chip.add_css_class ("dim");
            var path = p;
            go_to.clicked.connect (() => { shelf_count.popdown (); active.go (Path.get_dirname (path), true, path); });
            chip.append (go_to);
            var drag = new Gtk.DragSource ();
            drag.actions = Gdk.DragAction.COPY | Gdk.DragAction.MOVE;
            drag.prepare.connect ((x, y) => files_content ({ path }, false));
            chip.add_controller (drag);
            var x = new Gtk.Button.from_icon_name ("window-close-symbolic");
            x.add_css_class ("flat");
            x.tooltip_text = "Take %s off the Shelf".printf (e.name);
            x.update_property (Gtk.AccessibleProperty.LABEL, x.tooltip_text, -1);
            x.clicked.connect (() => hub.store.unshelve (path));
            chip.append (x);
            shelf_items.append (chip);
        }
        int n = hub.store.shelf.length;
        show_shelf ();
        refresh_status ();
        shelf_actions.visible = n > 0;
        shelf_sub.label = n == 0 ? "Drag files here from any folder, then move or copy them all at once."
                                 : "%s from %s".printf (n == 1 ? "1 file" : "%d files".printf (n), folders.length == 1 ? "1 folder" : "%u folders".printf (folders.length));
        Crimson.word_menu (shelf_count, shelf_sub.label);
        fit_shelf ();
        update_shelf_buttons ();
    }

    private void fit_shelf () {
        bool filled = hub.store.shelf.length > 0;
        // Keep the very same cards (including their drag sources and remove
        // keys) in a vertical list when they won't fit along the ledge.
        int cards = 0;
        for (var c = shelf_items.get_first_child (); c != null; c = c.get_next_sibling ())
            cards += natural_width (c) + shelf_items.spacing;
        bool compact = filled && folder_width < cards + natural_width (shelf_actions) + 220;
        if (compact && shelf_scroll.child != null) {
            shelf_scroll.child = null;
            shelf_items.orientation = Gtk.Orientation.VERTICAL;
            shelf_list.child = shelf_items;
        } else if (!compact && shelf_list.child != null) {
            shelf_count.popdown ();
            shelf_list.child = null;
            shelf_items.orientation = Gtk.Orientation.HORIZONTAL;
            shelf_scroll.child = shelf_items;
        }
        shelf_scroll.visible = filled && !compact;
        shelf_count.visible = compact;
        shelf_sub.visible = !compact;
    }

    private void update_shelf_buttons () {
        if (tab == null) return;
        var f = active.folder;
        shelf_move.sensitive = f != null;
        shelf_copy.sensitive = f != null;
        shelf_move.tooltip_text = f != null ? "Move them into %s".printf (active.title) : "Open a folder to move them into";
    }

    private void shelf_send (bool move) {
        var f = active.folder;
        if (f == null || hub.store.shelf.length == 0) return;
        string[] paths = {};
        foreach (var p in hub.store.shelf) if (exists (p)) paths += p;
        hub.send.begin (this, paths, f, move, move);
    }

    private Gtk.Box lcd_pair (string label) {
        var b = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        var l = new Gtk.Label (label);
        l.add_css_class ("lcd-label");
        l.valign = Gtk.Align.BASELINE;
        var v = new Gtk.Label ("");
        v.add_css_class ("lcd-digits");
        v.valign = Gtk.Align.BASELINE;
        b.append (l);
        b.append (v);
        return b;
    }

    private void lcd_set (Gtk.Box b, string value) { ((Gtk.Label) b.get_last_child ()).label = value; }

    private Gtk.Box status_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);

    private Gtk.Widget build_status () {
        var row = status_row;
        row.add_css_class ("fm-status");
        status_dot.add_css_class ("dot");
        status_dot.add_css_class ("ready");
        status_dot.valign = Gtk.Align.CENTER;
        row.append (status_dot);
        status_words.add_css_class ("words");
        status_words.xalign = 0;
        status_words.ellipsize = Pango.EllipsizeMode.END;
        status_words.width_chars = 4;
        status_words.hexpand = true;
        status_words.valign = Gtk.Align.CENTER;
        row.append (status_words);
        status_bar.hexpand = false;
        status_bar.add_css_class ("fill");
        status_bar.update_property (Gtk.AccessibleProperty.LABEL, "Transfer progress", -1);
        status_bar.valign = Gtk.Align.CENTER;
        Crimson.on_glass (transfer);
        transfer.append (status_bar);
        lcd_percent.add_css_class ("lcd-digits");
        transfer.append (lcd_percent);
        transfer.visible = false;
        row.append (transfer);
        status_stop.add_css_class ("mini");
        status_stop.visible = false;
        status_stop.clicked.connect (() => { if (hub.running != null) hub.running.cancel.cancel (); });
        row.append (status_stop);
        // what's chosen and what's gathered, as figures; then the copy's, and the room left
        lcd_sel = lcd_pair ("SEL");
        lcd_sel.tooltip_text = "Selected";
        lcd_shelf = lcd_pair ("SHELF");
        lcd_shelf.tooltip_text = "On the Shelf";
        row.append (lcd_sel);
        row.append (lcd_shelf);
        lcd_rule = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        lcd_rule.add_css_class ("lcd-rule");
        lcd_rule.valign = Gtk.Align.CENTER;
        row.append (lcd_rule);
        lcd_speed = lcd_pair ("SPEED");
        lcd_left = lcd_pair ("LEFT");
        lcd_free = lcd_pair ("FREE");
        row.append (lcd_speed);
        row.append (lcd_left);
        row.append (lcd_free);
        // The full set of counters mustn't set the window's minimum width
        // before layout_soon can switch to the compact figures.
        var strip = new Gtk.ScrolledWindow ();
        strip.hscrollbar_policy = Gtk.PolicyType.EXTERNAL;
        strip.vscrollbar_policy = Gtk.PolicyType.NEVER;
        strip.propagate_natural_height = true;
        strip.child = row;
        return strip;
    }

    // ── tabs ──

    public void new_tab (string loc) {
        var t = new FTab ();
        var p = new Pane (this, loc, view_from (hub.store.view));
        hook (t, p);
        t.panes = { p };
        t.widget.append (p.widget);
        t.widget.hexpand = true;
        t.widget.vexpand = true;
        t.label.ellipsize = Pango.EllipsizeMode.END;
        t.label.width_chars = 10;
        t.label.max_width_chars = 18;
        // the close button beside the tab's button, not inside it: there the tab's button took its clicks, so a
        // tab couldn't be closed by its ×
        t.button.child = t.label;
        t.button.add_css_class ("flat");         // the tab is the key: its button has no face of its own
        t.button.add_css_class ("tab-select");
        t.button.clicked.connect (() => switch_to (t));
        t.close.add_css_class ("flat");
        t.close.add_css_class ("tab-close");
        t.close.valign = Gtk.Align.CENTER;
        t.close.tooltip_text = "Close the tab (Ctrl+W)";
        t.close.clicked.connect (() => close_tab (t));
        t.head.add_css_class ("deck-tab");
        t.head.append (t.button);
        t.head.append (t.close);
        var middle = new Gtk.GestureClick ();
        middle.button = Gdk.BUTTON_MIDDLE;
        middle.pressed.connect (() => close_tab (t));
        t.head.add_controller (middle);
        var drop = new Gtk.DropTarget (typeof (Gdk.FileList), Gdk.DragAction.COPY | Gdk.DragAction.MOVE);
        drop.enter.connect ((x, y) => { switch_to (t); return Gdk.DragAction.MOVE; });
        drop.drop.connect (() => false);
        t.head.add_controller (drop);
        tab_strip.append (t.head);
        tab_stack.add_child (t.widget);
        tabs.add (t);
        switch_to (t);
    }

    private void hook (FTab t, Pane p) {
        p.changed.connect (() => { if (tab == t) refresh_soon (); t.label.label = t.pane.title; p.update_head (); });
        p.selection_updated.connect (() => { if (tab == t && t.pane == p) selection_soon (); });
        p.picked_here.connect (() => {
            for (int i = 0; i < t.panes.length; i++) {
                if (t.panes[i] == p && t.active != i) { t.active = i; mark_active (t); refresh_soon (); }
            }
        });
    }

    private void mark_active (FTab t) {
        for (int i = 0; i < t.panes.length; i++) t.panes[i].set_active (i == t.active && t.split);
    }

    private void switch_to (FTab t) {
        tab = t;
        details_requested = null;
        tab_stack.visible_child = t.widget;
        foreach (var o in tabs) { if (o == t) o.head.add_css_class ("on"); else o.head.remove_css_class ("on"); }
        foreach (var o in tabs) o.close.visible = tabs.length > 1;
        fit ();
        refresh_soon ();
    }

    private void close_tab (FTab t) {
        if (tabs.length == 1) { close (); return; }
        int i = 0;
        while (i < tabs.length && tabs[i] != t) i++;
        tab_strip.remove (t.head);
        tab_stack.remove (t.widget);
        tabs.remove_index (i);
        if (tab == t) switch_to (tabs[int.min (i, tabs.length - 1)]);
        else switch_to (tab);
    }

    private void toggle_split () {
        var t = tab;
        details_requested = null;
        if (t.split) {
            var keep = t.pane;
            t.paned.start_child = null;
            t.paned.end_child = null;
            t.widget.remove (t.paned);
            t.panes = { keep };
            t.active = 0;
            t.widget.append (keep.widget);
            keep.set_split (false);
            keep.set_active (false);
        } else {
            var first = t.panes[0];
            t.widget.remove (first.widget);
            var second = new Pane (this, first.folder ?? hub.home, ViewMode.LIST, true);
            hook (t, second);
            t.panes = { first, second };
            t.paned.start_child = first.widget;
            t.paned.end_child = second.widget;
            t.paned.resize_start_child = true;
            t.paned.resize_end_child = true;
            t.paned.shrink_start_child = false;
            t.paned.shrink_end_child = false;
            t.paned.wide_handle = true;
            t.widget.append (t.paned);
            first.set_split (true);
            second.set_split (true);
            first.update_head ();
            second.update_head ();
            t.active = 0;
            mark_active (t);
        }
        fit ();
        refresh_soon ();
    }

    // ── keeping it all up to date ──

    private void refresh_soon () {
        if (refresh_id != 0) return;
        refresh_id = Idle.add (() => { refresh_id = 0; refresh (); return GLib.Source.REMOVE; });
    }

    private void sidebar_soon () {
        if (sidebar_id != 0) return;
        sidebar_id = Timeout.add (200, () => { sidebar_id = 0; rebuild_sidebar (); return GLib.Source.REMOVE; });
    }

    private void selection_soon () {
        // Selection is not navigation: don't rebuild breadcrumbs, filters or the shelf on every drag motion.
        details_soon ();
        if (selection_id != 0) return;
        selection_id = Timeout.add (50, () => {
            selection_id = 0;
            if (active.location == SEARCH) fit_details ();
            refresh_status ();
            return GLib.Source.REMOVE;
        });
    }

    private void details_soon () {
        // Invalidate and cancel old work immediately, not after the debounce interval.
        details_gen++;
        if (counting != null) counting.cancel ();
        if (details_id != 0) GLib.Source.remove (details_id);
        details_id = 0;
        if (!details_scroll.visible) return;
        details_id = Timeout.add (150, () => { details_id = 0; refresh_details (); return GLib.Source.REMOVE; });
    }

    private void refresh () {
        if (tab == null) return;
        var p = active;
        title = "%s – Files".printf (p.title);
        tab.label.label = p.title;
        back_btn.sensitive = p.back.length > 0;
        fwd_btn.sensitive = p.forward.length > 0;
        refresh_crumbs (p);
        quiet_search = true;
        var want = p.location == SEARCH ? p.search_query : "";
        if (search.text != want && !(search.has_focus && p.location == SEARCH)) search.text = want;
        quiet_search = false;
        search.placeholder_text = "Search";
        search.tooltip_text = p.folder != null ? "Search %s and the folders in it (Ctrl+F)".printf (p.title) : (p.location == SEARCH ? "Search %s and the folders in it (Ctrl+F)".printf (Path.get_basename (p.search_root)) : null);
        search.sensitive = p.folder != null || p.location == SEARCH;
        fit_search ();
        fit_details ();
        for (int i = 0; i < view_btns.length; i++) {
            ((Crimson.KeyFace) view_btns[i].child).chosen = view_id (p.mode) == (i == 0 ? "list" : (i == 1 ? "grid" : "columns"));
        }
        ((Crimson.KeyFace) split_btn.child).chosen = tab.split;
        refresh_chips (p);
        highlight_place ();
        update_shelf_buttons ();
        refresh_status ();
        details_soon ();
        var u = lookup_action ("undo") as SimpleAction;
        if (u != null) u.set_enabled (hub.history.next_label != null);
        var r = lookup_action ("redo") as SimpleAction;
        if (r != null) r.set_enabled (hub.history.redo_label != null);
    }

    private void refresh_crumbs (Pane p) {
        var c = crumbs_box.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); crumbs_box.remove (c); c = n; }
        if (!is_folder_place (p.location)) {
            var b = new Gtk.Button.with_label (p.location == SEARCH ? "Search: %s".printf (p.search_query) : p.title);
            b.add_css_class ("flat");
            b.add_css_class ("here");
            crumbs_box.append (b);
            return;
        }
        string? top;
        var arch = archive_source (p.location, out top);
        var parts = new GenericArray<Crumb> ();
        if (arch != null) {
            foreach (var cr in crumbs (Path.get_dirname (arch), hub.home)) parts.add (cr);
            parts.add (new Crumb (Path.get_basename (arch), top));
            var inside = p.location.substring (top.length);
            var at = top;
            foreach (var part in inside.split ("/")) { if (part == "") continue; at += "/" + part; parts.add (new Crumb (part, at)); }
        } else foreach (var cr in crumbs (p.location, hub.home)) parts.add (cr);
        int from = parts.length > 5 ? parts.length - 3 : 1;
        for (int i = 0; i < parts.length; i++) {
            if (i > 0 && i < from) continue;
            if (i == from && from > 1) {
                var more = new Gtk.Button.with_label ("…");
                more.add_css_class ("flat");
                more.tooltip_text = "Type a path (Ctrl+L)";
                more.clicked.connect (() => edit_path ());
                crumbs_box.append (more);
                crumbs_box.append (sep ());
            }
            var cr = parts[i];
            var b = new Gtk.Button.with_label (cr.label);
            b.add_css_class ("flat");
            if (i == parts.length - 1) b.add_css_class ("here");
            var path = cr.path;
            b.clicked.connect (() => { if (path != active.location) active.go (path); });
            var drop = new Gtk.DropTarget (typeof (Gdk.FileList), Gdk.DragAction.COPY | Gdk.DragAction.MOVE);
            drop.drop.connect ((v, x, y) => drop_into (v, path, drop));
            b.add_controller (drop);
            crumbs_box.append (b);
            if (i < parts.length - 1) crumbs_box.append (sep ());
        }
        fit_crumbs ();
    }

    // Drop whole ancestors from the left instead of showing half a word.
    private void fit_crumbs () {
        int width = (int) path_scroll.hadjustment.page_size;
        if (width <= 0 || path_stack.visible_child != crumbs_box) return;
        var first = crumbs_box.get_first_child ();
        for (var c = first; c != null; c = c.get_next_sibling ()) c.visible = true;
        while (first != null && first.get_next_sibling () != null && natural_width (crumbs_box) > width) {
            var separator = first.get_next_sibling ();
            first.visible = false;
            separator.visible = false;
            first = separator.get_next_sibling ();
        }
        path_to_end ();
    }

    private void path_to_end () {
        Idle.add (() => {
            var adj = path_scroll.hadjustment;
            if (adj.upper > adj.page_size) adj.value = adj.upper - adj.page_size;
            return GLib.Source.REMOVE;
        });
    }

    private Gtk.Label sep () {
        var s = new Gtk.Label ("›");
        s.add_css_class ("sep");
        return s;
    }

    private bool drop_into (Value v, string dest, Gtk.DropTarget drop) {
        var fl = (Gdk.FileList) v.get_boxed ();
        string[] paths = {};
        foreach (var f in fl.get_files ()) if (f.get_path () != null && f.get_path () != dest) paths += f.get_path ();
        if (paths.length == 0) return false;
        bool copy = (drop.get_current_event_state () & Gdk.ModifierType.CONTROL_MASK) != 0 || !same_drive (paths[0], dest);
        hub.send.begin (this, paths, dest, !copy);
        return true;
    }

    private void edit_path () {
        var p = active;
        path_stack.visible_child_name = "entry";
        path_scroll.visible = true;
        if (compact_search) search.visible = false;
        path_entry.text = p.folder ?? (p.location == SEARCH ? p.search_root : hub.home);
        path_entry.remove_css_class ("error");
        path_entry.grab_focus ();
        path_entry.select_region (0, -1);
    }

    // The filter strip, Shelf and status all have the same space, after both
    // side panels. Measure it once, after GTK has finished allocating them.
    private int folder_width;

    private void layout_soon () {
        if (layout_id != 0) return;
        layout_id = Idle.add (() => {
            layout_id = 0;
            int width = (int) chips_scroll.hadjustment.page_size;
            if (width > 0 && width != folder_width) {
                folder_width = width;
                fit_chips ();
                fit_shelf ();
                fit_status ();
            }
            return GLib.Source.REMOVE;
        });
    }

    private void refresh_chips (Pane p) {
        more_kinds.popdown ();
        foreach (var key in kind_keys) if (key.get_parent () == other_kinds) other_kinds.remove (key);
        kind_keys = {};
        var c = chips.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); chips.remove (c); c = n; }
        var counts = p.counts ();
        chips.visible = counts[KindGroup.ALL] > 0 || p.group != KindGroup.ALL || p.location == SEARCH;
        for (int g = 0; g < KIND_GROUPS; g++) {
            if (g != KindGroup.ALL && counts[g] == 0 && p.group != (KindGroup) g) continue;
            var kg = (KindGroup) g;
            var b = Crimson.word_key ("%s %d".printf (group_name (kg), counts[g]));
            ((Crimson.KeyFace) b.child).chosen = p.group == kg;
            b.clicked.connect (() => {
                more_kinds.popdown ();
                active.set_group (active.group == kg ? KindGroup.ALL : kg);
            });
            kind_keys += b;
            chips.append (b);
        }
        chips.append (more_kinds);
        if (p.location == SEARCH) {
            chips.append (limit_chip ({ "Any date", "Today", "Past week", "Past month", "Past year" }, "win.search-age", p.limits.age, "When it was changed"));
            chips.append (limit_chip ({ "Any size", "Under 1 MB", "1 to 100 MB", "Over 100 MB" }, "win.search-size", p.limits.size, "How big it is"));
        }
        fit_chips ();
    }

    private static int natural_width (Gtk.Widget w) {
        int width;
        w.measure (Gtk.Orientation.HORIZONTAL, -1, null, out width, null, null);
        return width;
    }

    // Keep All and the chosen kind in sight. The other keys still have their
    // actions and accessible names when they move to More.
    private void fit_chips () {
        if (!chips.visible || folder_width <= 0) return;
        for (int i = 1; i < kind_keys.length; i++) {
            var key = kind_keys[i];
            if (key.get_parent () != other_kinds) continue;
            other_kinds.remove (key);
            chips.insert_child_after (key, kind_keys[i - 1]);
        }
        more_kinds.visible = false;
        if (natural_width (chips) <= folder_width) return;
        more_kinds.visible = true;
        for (int i = kind_keys.length - 1; i > 0 && natural_width (chips) > folder_width; i--) {
            var key = kind_keys[i];
            if (((Crimson.KeyFace) key.child).chosen) continue;
            chips.remove (key);
            other_kinds.prepend (key);
        }
        more_kinds.visible = other_kinds.get_first_child () != null;
    }

    /// A chip that narrows a search, with its choices in a menu.
    private Gtk.Widget limit_chip (string[] choices, string action, int now, string what) {
        var m = new GLib.Menu ();
        for (int i = 0; i < choices.length; i++) m.append (choices[i], "%s(%d)".printf (action, i));
        var b = new Gtk.MenuButton ();
        Crimson.word_menu (b, choices[now]);
        b.menu_model = m;
        b.tooltip_text = what;
        if (now != 0) ((Crimson.KeyFace) b.child).chosen = true;
        return b;
    }

    private void note (string? text, uint seconds = 6) {
        hub.note = text;
        if (note_id != 0) GLib.Source.remove (note_id);
        note_id = 0;
        if (text != null) note_id = Timeout.add_seconds (seconds, () => { note_id = 0; hub.note = null; refresh_status (); return GLib.Source.REMOVE; });
        refresh_status ();
    }

    private bool has_selection;

    private void fit_status () {
        bool copying = hub.running != null;
        bool compact = copying && folder_width < 880;
        bool counts = folder_width >= (copying ? 1020 : 540);
        status_bar.width_request = compact ? 80 : 110;
        lcd_percent.visible = compact;
        lcd_speed.visible = copying && !compact;
        lcd_left.visible = copying && !compact;
        lcd_free.visible = !compact && folder_width >= 400;
        lcd_sel.visible = has_selection && counts;
        lcd_shelf.visible = hub.store.shelf.length > 0 && counts;
        lcd_rule.visible = lcd_sel.visible || lcd_shelf.visible;
    }

    private void refresh_status () {
        if (tab == null) return;
        var t = hub.running;
        status_words.ellipsize = t != null ? Pango.EllipsizeMode.MIDDLE : Pango.EllipsizeMode.END;
        status_words.tooltip_text = null;
        foreach (var k in new string[] { "ready", "busy", "problem" }) status_dot.remove_css_class (k);
        if (t != null) {
            status_dot.add_css_class ("busy");
            status_words.label = hub.running_text () + (hub.waiting.length > 0 ? " (%d more waiting)".printf (hub.waiting.length) : "");
            transfer.visible = true;
            status_bar.fraction = t.fraction;
            status_stop.visible = true;
            var sp = t.speed;
            lcd_set (lcd_speed, sp > 0 ? file_size_text ((int64) sp) + "/s" : "–");
            lcd_set (lcd_left, left_text (t.seconds_left));
            lcd_percent.label = "%d%%".printf ((int) (100 * t.fraction));
            status_words.tooltip_text = "%s\n%s · %s left · %s free".printf (status_words.label,
                sp > 0 ? file_size_text ((int64) sp) + "/s" : "–", left_text (t.seconds_left), free_text);
        } else {
            status_dot.add_css_class ("ready");
            status_words.label = hub.note ?? summary ();
            transfer.visible = false;
            status_stop.visible = false;
        }
        var f = active.folder ?? hub.home;
        if (f != free_for) {
            free_for = f;
            var file = File.new_for_path (f);
            file.query_filesystem_info_async.begin (FileAttribute.FILESYSTEM_FREE, Priority.LOW, null, (o, r) => {
                try {
                    var info = file.query_filesystem_info_async.end (r);
                    free_text = file_size_text ((int64) info.get_attribute_uint64 (FileAttribute.FILESYSTEM_FREE));
                } catch (Error e) { free_text = "–"; }
                lcd_set (lcd_free, free_text);
            });
        }
        lcd_set (lcd_free, free_text);
        int chosen = active.selected ().length, gathered = hub.store.shelf.length;
        has_selection = chosen > 0;
        lcd_set (lcd_sel, chosen.to_string ());
        lcd_set (lcd_shelf, gathered.to_string ());
        fit_status ();
    }

    private string summary () {
        var p = active;
        var sel = p.selected ();
        int n = p.counts ()[KindGroup.ALL];
        var s = items_text (n);
        if (sel.length > 0) {
            int64 bytes = 0;
            bool any_file = false;
            foreach (var e in sel) if (!e.is_dir) { bytes += e.size; any_file = true; }
            // the count is on the glass (SEL); the words give what the count can't
            if (any_file) s += " · %s selected".printf (file_size_text (bytes));
        }
        if (hub.history.next_label != null) s += " · Ctrl+Z undoes " + hub.history.next_label.down ();
        return s;
    }

    // ── the sidebar ──

    private Gtk.Box group (string title) {
        var g = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
        var k = Crimson.kicker (title);
        k.add_css_class ("group");
        g.append (k);
        side_places.append (g);
        return g;
    }

    private static void set_drive_usage (Gtk.ProgressBar bar, double used) {
        bar.fraction = used;
        if (used > 0.85) bar.add_css_class ("nearly-full"); else bar.remove_css_class ("nearly-full");
    }

    private Gtk.Button place (Gtk.Box g, string label, string icon, string loc, string? aside = null, double fill = -1, Gtk.Widget? extra = null) {
        var b = new Gtk.Button ();
        b.add_css_class ("nav");
        b.tooltip_text = is_folder_place (loc) ? place_text (loc, hub.home) : label;
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var img = new Gtk.Image.from_icon_name (icon);
        img.pixel_size = 16;
        img.valign = Gtk.Align.CENTER;
        row.append (img);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        words.hexpand = true;
        words.valign = Gtk.Align.CENTER;
        var l = new Gtk.Label (label);
        l.xalign = 0;
        l.ellipsize = Pango.EllipsizeMode.END;
        words.append (l);
        if (fill >= 0) {
            var bar = new Gtk.ProgressBar ();
            bar.add_css_class ("fill");
            bar.update_property (Gtk.AccessibleProperty.LABEL, "Space used on %s".printf (label), -1);
            set_drive_usage (bar, fill);
            words.append (bar);
        }
        row.append (words);
        if (aside != null) {
            var n = new Gtk.Label (aside);
            n.add_css_class ("note");
            n.valign = Gtk.Align.CENTER;
            row.append (n);
        }
        if (extra != null) row.append (extra);
        b.child = row;
        b.set_data<string> ("loc", loc);
        b.clicked.connect (() => {
            var p = active;
            if (loc == p.location) { p.load.begin (null); return; }
            p.go (loc);
        });
        if (is_folder_place (loc) || loc == TRASH) {
            var drop = new Gtk.DropTarget (typeof (Gdk.FileList), Gdk.DragAction.COPY | Gdk.DragAction.MOVE);
            drop.drop.connect ((v, x, y) => {
                if (loc == TRASH) {
                    var fl = (Gdk.FileList) v.get_boxed ();
                    string[] paths = {};
                    foreach (var f in fl.get_files ()) if (f.get_path () != null) paths += f.get_path ();
                    trash_paths.begin (paths);
                    return true;
                }
                return drop_into (v, loc, drop);
            });
            b.add_controller (drop);
            var right = new Gtk.GestureClick ();
            right.button = Gdk.BUTTON_SECONDARY;
            right.pressed.connect ((n, x, y) => place_menu (b, loc, x, y));
            b.add_controller (right);
        }
        g.append (b);
        place_buttons.add (b);
        return b;
    }

    private void place_menu (Gtk.Button b, string loc, double x, double y) {
        var m = new GLib.Menu ();
        if (is_folder_place (loc)) {
            m.append ("Open in a new tab", "win.go-tab::" + loc);
            m.append (hub.pins.has (loc) ? "Unpin from the sidebar" : "Pin to the sidebar", "win.pin-place::" + loc);
        } else if (loc == TRASH) m.append ("Empty Trash…", "win.empty-trash");
        var pop = new Gtk.PopoverMenu.from_model (m);
        pop.set_parent (b);
        pop.has_arrow = false;
        Gdk.Rectangle r = { (int) x, (int) y, 1, 1 };
        pop.pointing_to = r;
        pop.closed.connect (() => { Idle.add (() => { pop.unparent (); return GLib.Source.REMOVE; }); });
        pop.popup ();
    }

    private string? special (UserDirectory d, string name) {
        if (hub.sample) { var p = Path.build_filename (hub.home, name); return FileUtils.test (p, FileTest.IS_DIR) ? p : null; }
        var p = Environment.get_user_special_dir (d);
        if (p == null || p == hub.home || !FileUtils.test (p, FileTest.IS_DIR)) {
            p = Path.build_filename (hub.home, name);
            if (!FileUtils.test (p, FileTest.IS_DIR)) return null;
        }
        return p;
    }

    private void rebuild_sidebar () {
        var c = side_places.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); side_places.remove (c); c = n; }
        place_buttons.remove_range (0, place_buttons.length);

        var g = group ("Places");
        place (g, "Home", "user-home-symbolic", hub.home);
        place (g, "Recent", "document-open-recent-symbolic", RECENT);
        place (g, "Starred", "starred-symbolic", STARRED, hub.store.starred.length > 0 ? hub.store.starred.length.to_string () : null);
        UserDirectory[] dirs = { UserDirectory.DESKTOP, UserDirectory.DOCUMENTS, UserDirectory.DOWNLOAD, UserDirectory.PICTURES, UserDirectory.MUSIC, UserDirectory.VIDEOS };
        string[] names = { "Desktop", "Documents", "Downloads", "Pictures", "Music", "Videos" };
        string[] icons = { "user-desktop-symbolic", "folder-documents-symbolic", "folder-download-symbolic", "folder-pictures-symbolic", "folder-music-symbolic", "folder-videos-symbolic" };
        for (int i = 0; i < dirs.length; i++) {
            var p = special (dirs[i], names[i]);
            if (p == null) continue;
            var b = place (g, names[i], icons[i], p);
            if (dirs[i] == UserDirectory.DOWNLOAD) new_downloads.begin (p, b);
        }

        var pins = hub.pins.pins ();
        if (pins.length > 0) {
            g = group ("Pinned");
            foreach (var pin in pins) place (g, pin.label, "view-pin-symbolic", pin.path);
        }

        g = group ("Drives");
        var sys = place (g, "This computer", "computer-symbolic", "/", "", 0);
        fill_drive.begin ("/", sys);
        var net = new GenericArray<Mount> ();
        foreach (var m in volumes.get_mounts ()) {
            if (m.is_shadowed ()) continue;
            var root = m.get_root ();
            var path = root.get_path ();
            if (path == null || path == "/") continue;
            if (!root.get_uri ().has_prefix ("file://") || path.contains ("/gvfs/")) { net.add (m); continue; }
            var b = place (g, m.get_name (), m.can_eject () ? "drive-removable-media-symbolic" : "drive-harddisk-symbolic", path, "", 0, eject_button (m));
            fill_drive.begin (path, b);
        }
        foreach (var v in volumes.get_volumes ()) {
            if (v.get_mount () != null || !v.can_mount ()) continue;
            var b = new Gtk.Button ();
            b.add_css_class ("nav");
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            row.append (new Gtk.Image.from_icon_name (v.can_eject () ? "drive-removable-media-symbolic" : "drive-harddisk-symbolic"));
            var l = new Gtk.Label (v.get_name ());
            l.xalign = 0;
            l.hexpand = true;
            l.ellipsize = Pango.EllipsizeMode.END;
            row.append (l);
            var n = new Gtk.Label ("Not open");
            n.add_css_class ("note");
            row.append (n);
            b.child = row;
            b.tooltip_text = "Open it";
            var vol = v;
            b.clicked.connect (() => mount_volume.begin (vol));
            g.append (b);
        }
        if (hub.sample) {
            var usb = Path.build_filename (Path.get_dirname (hub.home), "media", "CRIMSON 26.11");
            if (FileUtils.test (usb, FileTest.IS_DIR)) {
                var e = Crimson.icon_key ("media-eject-symbolic", "Eject");
                e.add_css_class ("mini");
                e.add_css_class ("eject");
                place (g, "CRIMSON 26.11", "drive-removable-media-symbolic", usb, "1.4 GB", 0.91, e);
            }
        }

        g = group ("Network");
        foreach (var m in net) place (g, m.get_name (), "network-server-symbolic", m.get_root ().get_path (), null, -1, eject_button (m));
        foreach (var r in remotes) {
            var dir = Path.build_filename (hub.home, "Cloud", r);
            var b = new Gtk.Button ();
            b.add_css_class ("nav");
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            row.append (new Gtk.Image.from_icon_name ("folder-remote-symbolic"));
            var l = new Gtk.Label (r);
            l.xalign = 0;
            l.hexpand = true;
            row.append (l);
            b.child = row;
            b.set_data<string> ("loc", dir);
            b.tooltip_text = "%s, through rclone, at %s".printf (r, place_text (dir, hub.home));
            var name = r;
            b.clicked.connect (() => open_cloud.begin (name));
            g.append (b);
            place_buttons.add (b);
        }
        if (hub.sample && net.length == 0) place (g, "Party server", "network-server-symbolic", Path.build_filename (Path.get_dirname (hub.home), "server", "shared"));
        var connect = new Gtk.Button ();
        connect.add_css_class ("nav");
        var crow = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        crow.append (new Gtk.Image.from_icon_name ("list-add-symbolic"));
        var cl = new Gtk.Label ("Connect to server…");
        cl.xalign = 0;
        crow.append (cl);
        connect.child = crow;
        connect.action_name = "win.connect";
        g.append (connect);

        var used = new GenericArray<string> ();
        foreach (var t in hub.store.tag_names) {
            foreach (var k in hub.store.tags.get_keys ()) if (hub.store.has_tag (k, t)) { used.add (t); break; }
        }
        if (used.length > 0) {
            g = group ("Tags");
            foreach (var t in used) {
                var b = place (g, t, "tag-symbolic", TAG + t);
                var img = (Gtk.Image) ((Gtk.Box) b.child).get_first_child ();
                img.add_css_class ("t-%d".printf (hub.store.tag_colour (t)));
            }
        }

        g = group ("Other");
        int tn = hub.sample ? 14 : trash_count ();
        place (g, "Trash", tn > 0 ? "user-trash-full-symbolic" : "user-trash-symbolic", TRASH, tn > 0 ? tn.to_string () : null);
        if (narrow_side) to_rail ();
        highlight_place ();
    }

    /// A narrow window's sidebar: each place as its icon alone (its name in the tooltip and for screen readers),
    /// and each group's heading as a rule.
    private void to_rail () {
        for (var g = side_places.get_first_child (); g != null; g = g.get_next_sibling ()) {
            var box = g as Gtk.Box;
            if (box == null) continue;
            var heading = box.get_first_child ();
            if (heading is Gtk.Label) {
                heading.visible = false;
                var rule = new Gtk.Separator (Gtk.Orientation.HORIZONTAL);
                rule.add_css_class ("group");
                box.insert_child_after (rule, heading);
            }
            for (var c = box.get_first_child (); c != null; c = c.get_next_sibling ()) {
                var b = c as Gtk.Button;
                var row = b != null ? b.child as Gtk.Box : null;
                if (row == null) continue;
                string? name = null;
                for (var part = row.get_first_child ().get_next_sibling (); part != null; part = part.get_next_sibling ()) {
                    if (name == null) {
                        var l = part as Gtk.Label;
                        if (l == null && part is Gtk.Box) l = ((Gtk.Box) part).get_first_child () as Gtk.Label;
                        if (l != null) name = l.label;
                    }
                    part.visible = false;
                }
                if (name == null) continue;
                if (b.tooltip_text == null || !b.tooltip_text.has_prefix (name)) b.tooltip_text = b.tooltip_text != null && b.tooltip_text != name ? "%s (%s)".printf (name, b.tooltip_text) : name;
                b.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
                row.halign = Gtk.Align.CENTER;
            }
        }
    }

    private Gtk.Widget? eject_button (Mount m) {
        if (!m.can_eject () && !m.can_unmount ()) return null;
        var b = Crimson.icon_key ("media-eject-symbolic", m.can_eject () ? "Eject “%s”".printf (m.get_name ()) : "Close “%s”".printf (m.get_name ()));
        b.add_css_class ("mini");
        b.add_css_class ("eject");
        var mount = m;
        b.clicked.connect (() => eject.begin (mount));
        return b;
    }

    private async void eject (Mount m) {
        var name = m.get_name ();
        var root = m.get_root ().get_path ();
        foreach (var t in tabs) foreach (var p in t.panes) {
            if (root != null && (p.location == root || p.location.has_prefix (root + "/"))) p.go (hub.home);
        }
        try {
            if (m.can_eject ()) yield m.eject_with_operation (MountUnmountFlags.NONE, new Gtk.MountOperation (this), null);
            else yield m.unmount_with_operation (MountUnmountFlags.NONE, new Gtk.MountOperation (this), null);
            note ("You can take out “%s” now".printf (name));
        } catch (Error e) { show_error ("Couldn't eject “%s”".printf (name), e.message); }
    }

    private async void mount_volume (Volume v) {
        note ("Opening “%s”…".printf (v.get_name ()));
        try {
            yield v.mount (MountMountFlags.NONE, new Gtk.MountOperation (this), null);
            var m = v.get_mount ();
            if (m != null && m.get_root ().get_path () != null) active.go (m.get_root ().get_path ());
            note (null);
        } catch (Error e) { show_error ("Couldn't open “%s”".printf (v.get_name ()), e.message); }
    }

    private async void fill_drive (string path, Gtk.Button b) {
        try {
            var info = yield File.new_for_path (path).query_filesystem_info_async ("filesystem::size,filesystem::free", Priority.LOW, null);
            uint64 size = info.get_attribute_uint64 (FileAttribute.FILESYSTEM_SIZE);
            uint64 free = info.get_attribute_uint64 (FileAttribute.FILESYSTEM_FREE);
            if (size == 0) return;
            var row = (Gtk.Box) b.child;
            var words = (Gtk.Box) row.get_first_child ().get_next_sibling ();
            var bar = words.get_last_child () as Gtk.ProgressBar;
            var n = words.get_next_sibling () as Gtk.Label;
            double used = 1.0 - (double) free / size;
            if (bar != null) set_drive_usage (bar, used);
            if (n != null) { n.label = file_size_text ((int64) free); n.tooltip_text = "%s free of %s".printf (file_size_text ((int64) free), file_size_text ((int64) size)); }
        } catch (Error e) { }
    }

    private async void new_downloads (string dir, Gtk.Button b) {
        if (hub.sample) { add_note (b, "3 new"); return; }
        int n = yield count_newer (dir, hub.store.downloads_seen);
        if (n > 0 && hub.store.downloads_seen > 0) add_note (b, "%d new".printf (n));
    }

    private void add_note (Gtk.Button b, string text) {
        var row = (Gtk.Box) b.child;
        var n = new Gtk.Label (text);
        n.add_css_class ("note");
        row.append (n);
    }

    private void highlight_place () {
        if (tab == null) return;
        var loc = active.location;
        foreach (var b in place_buttons) {
            if (b.get_data<string> ("loc") == loc) b.add_css_class ("on"); else b.remove_css_class ("on");
        }
    }

    private async void load_remotes () {
        if (hub.sample) return;
        var rc = which ("rclone");
        if (rc == null) return;
        try {
            var p = new Subprocess.newv ({ rc, "listremotes" }, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
            string? outs, errs;
            yield p.communicate_utf8_async (null, null, out outs, out errs);
            remotes = parse_remotes (outs ?? "");
            if (remotes.length > 0) sidebar_soon ();
        } catch (Error e) { }
    }

    private bool mounted_at (string dir) {
        string text;
        try { FileUtils.get_contents ("/proc/self/mounts", out text); } catch (Error e) { return false; }
        foreach (var l in text.split ("\n")) {
            var f = l.split (" ");
            if (f.length > 1 && f[1].replace ("\\040", " ") == dir) return true;
        }
        return false;
    }

    private async void open_cloud (string name) {
        var dir = Path.build_filename (hub.home, "Cloud", name);
        DirUtils.create_with_parents (dir, 0700);
        if (!mounted_at (dir)) {
            note ("Opening %s…".printf (name));
            try { yield run_tool ({ which ("rclone"), "mount", name + ":", dir, "--daemon", "--vfs-cache-mode", "writes" }, null, null); }
            catch (Error e) { show_error ("Couldn't open %s".printf (name), e.message); return; }
            note (null);
        }
        active.go (dir);
    }

    public async void mount_server (string uri) {
        var f = File.new_for_uri (uri);
        note ("Connecting to %s…".printf (uri), 30);
        try { yield f.mount_enclosing_volume (MountMountFlags.NONE, new Gtk.MountOperation (this), null); }
        catch (IOError.ALREADY_MOUNTED e) { }
        catch (Error e) { note (null); show_error ("Couldn't connect to %s".printf (uri), e.message); return; }
        note (null);
        hub.store.add_server (uri);
        var path = f.get_path ();
        if (path == null) {
            show_error ("Connected, but Files can't open it",
                        "Files opens network folders through GVfs's FUSE folder (gvfsd-fuse, in Arch's gvfs package), which isn't running.");
            return;
        }
        active.go (path);
        sidebar_soon ();
    }

    // ── the details on the right ──

    private void clear_details () {
        var c = details.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); details.remove (c); c = n; }
    }

    /// The preview's well: as tall as what it shows (a picture or the first lines 176, a file's icon 96), never
    /// stretched to fill the column.
    private Gtk.Box preview_box (int height = 176) {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        b.add_css_class ("preview");
        b.height_request = height;
        b.vexpand = false;
        b.overflow = Gtk.Overflow.HIDDEN;
        details.append (b);
        return b;
    }

    private void preview_icon (Gtk.Box b, Entry e) {
        var img = new Gtk.Image ();
        img.pixel_size = e.kind == FileKind.FOLDER ? 72 : 48;
        Pane.picture_into (img, e, hub.home);
        img.valign = Gtk.Align.CENTER;
        img.halign = Gtk.Align.CENTER;
        img.height_request = 96;
        b.append (img);
    }

    /// The one filled accent: the Shelf's Move here while the tray is out with somewhere to move to, otherwise the
    /// details' main action.
    private bool details_lead () {
        return !(shelf.visible && hub.store.shelf.length > 0 && active.folder != null);
    }

    private Gtk.Label name_label (string text, string? sub) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 3);
        var n = new Gtk.Label (text);
        n.add_css_class ("fm-panel-title");
        n.xalign = 0;
        n.wrap = true;
        n.wrap_mode = Pango.WrapMode.WORD_CHAR;
        if (details_scroll.get_parent () == browser) {
            var heading = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            n.hexpand = true;
            heading.append (n);
            var close = Crimson.icon_key ("window-close-symbolic", "Close details", "F9");
            close.valign = Gtk.Align.START;
            close.action_name = "win.details";
            heading.append (close);
            box.append (heading);
        } else box.append (n);
        var s = new Gtk.Label (sub ?? "");
        s.add_css_class ("muted");
        s.xalign = 0;
        s.wrap = true;
        box.append (s);
        details.append (box);
        return s;
    }

    private Gtk.Box action_row () {
        var b = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        details.append (b);
        return b;
    }

    private Gtk.Grid facts_grid () {
        var g = new Gtk.Grid ();
        g.column_spacing = 12;
        g.row_spacing = 8;
        details.append (g);
        return g;
    }

    private Gtk.Label fact (Gtk.Grid g, string key, string value) {
        int row = 0;
        var c = g.get_first_child ();
        while (c != null) { row++; c = c.get_next_sibling (); }
        row /= 2;
        var k = new Gtk.Label (key);
        k.add_css_class ("fact-key");
        k.xalign = 0;
        k.yalign = 0;
        k.width_chars = 10;
        var v = new Gtk.Label (value);
        v.xalign = 0;
        v.wrap = true;
        v.wrap_mode = Pango.WrapMode.WORD_CHAR;
        v.hexpand = true;
        v.selectable = true;
        g.attach (k, 0, row);
        g.attach (v, 1, row);
        return v;
    }

    private void refresh_details () {
        if (tab == null) return;
        details_gen++;
        int gen = details_gen;
        if (counting != null) counting.cancel ();
        counting = new Cancellable ();
        clear_details ();
        details_path = null;
        var p = active;
        var sel = p.selected ();
        if (sel.length == 1) details_one (sel[0], p, gen);
        else if (sel.length > 1) details_many (sel, gen);
        else details_place (p, gen);
    }

    private void details_place (Pane p, int gen) {
        // a place has nothing to preview: its name and figures lead
        int n = p.counts ()[KindGroup.ALL];
        var sub = name_label (p.title, items_text (n));
        var f = p.folder;
        if (f == null) return;
        if (free_text != "–") sub.label = "%s · %s free".printf (items_text (n), free_text);
        var acts = action_row ();
        var term = Crimson.pill ("Terminal here");
        term.action_name = "win.terminal";
        acts.append (term);
        var pin = Crimson.pill (hub.pins.has (f) ? "Unpin" : "Pin");
        pin.tooltip_text = hub.pins.has (f) ? "Take it out of the sidebar" : "Keep it in the sidebar";
        pin.action_name = "win.pin-place";
        pin.action_target = new Variant.string (f);
        acts.append (pin);
        var g = facts_grid ();
        fact (g, "Where", place_text (f, hub.home));
        try {
            var info = File.new_for_path (f).query_info ("time::modified,access::can-write", FileQueryInfoFlags.NONE);
            var t = info.get_modification_date_time ();
            if (t != null) fact (g, "Modified", when_text (t.to_unix ()));
            fact (g, "Access", info.get_attribute_boolean (FileAttribute.ACCESS_CAN_WRITE) ? "You can add and change things here" : "You can look, not change");
        } catch (Error e) { }
        var dl = Path.build_filename (f);
        var size = fact (g, "Size", "Counting…");
        size_of.begin (File.new_for_path (dl), counting, (o, r) => {
            try { var bytes = size_of.end (r); if (gen == details_gen) size.label = file_size_text (bytes); }
            catch (Error e) { if (gen == details_gen) size.label = "–"; }
        });
    }

    private void details_one (Entry e, Pane p, int gen) {
        details_path = e.path;
        var tx = (e.thumb as Gdk.Texture) ?? hub.thumbs.lookup (e);
        bool lines = (e.kind == FileKind.TEXT || e.kind == FileKind.CODE) && e.size > 0 && e.size < 2 * 1024 * 1024;
        var pv = preview_box (tx != null || lines ? 176 : 96);
        if (tx != null) {
            // the picture lies over a fixed-height space, so its own size can't stretch the well
            var room = new Gtk.Overlay ();
            var space = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            space.height_request = 176;
            room.child = space;
            var pic = new Gtk.Picture.for_paintable (tx);
            pic.content_fit = Gtk.ContentFit.CONTAIN;
            pic.can_shrink = true;
            pic.margin_start = 8; pic.margin_end = 8; pic.margin_top = 8; pic.margin_bottom = 8;
            room.add_overlay (pic);
            pv.append (room);
        } else if (lines) {
            var l = new Gtk.Label ("");
            l.add_css_class ("preview-text");
            l.xalign = 0;
            l.yalign = 0;
            l.valign = Gtk.Align.START;
            l.margin_start = 12; l.margin_end = 12; l.margin_top = 10; l.margin_bottom = 10;
            l.ellipsize = Pango.EllipsizeMode.END;
            pv.append (l);
            first_lines.begin (e.path, (o, r) => { var t = first_lines.end (r); if (gen == details_gen) l.label = t; });
        } else {
            hub.thumbs.want (e);
            preview_icon (pv, e);
        }
        string kind = kind_name (e.kind);
        if (e.content_type != null && !e.is_dir) {
            var d = ContentType.get_description (e.content_type);
            if (d != null && d != "") kind = d;
        }
        var sub = name_label (e.name, e.is_dir ? (e.items >= 0 ? "Folder · %s".printf (items_text (e.items)) : "Folder") : "%s · %s".printf (kind_name (e.kind), file_size_text (e.size)));
        if (e.is_dir) {
            size_of.begin (File.new_for_path (e.path), counting, (o, r) => {
                try { var b = size_of.end (r); if (gen == details_gen) sub.label = "Folder · %s%s".printf (e.items >= 0 ? items_text (e.items) + " · " : "", file_size_text (b)); }
                catch (Error err) { }
            });
        }
        var acts = action_row ();
        bool lead = details_lead ();
        if (p.location == TRASH) {
            var r = Crimson.pill ("Restore", lead);
            r.action_name = "win.restore";
            acts.append (r);
            var d = Crimson.pill ("Delete");
            d.add_css_class ("risky");
            d.action_name = "win.delete";
            acts.append (d);
        } else {
            var o = Crimson.pill ("Open", lead);
            o.action_name = "win.open";
            acts.append (o);
            if (!e.is_dir && e.content_type != null) {
                var w = new Gtk.MenuButton ();
                Crimson.word_menu (w, "Open with…");
                w.menu_model = open_with_menu (e);
                acts.append (w);
            }
            var s = Crimson.pill (hub.store.on_shelf (e.path) ? "On the Shelf" : "Add to Shelf");
            s.sensitive = !hub.store.on_shelf (e.path);
            s.action_name = "win.shelve";
            acts.append (s);
        }
        var g = facts_grid ();
        if (p.location == TRASH && e.place != null) fact (g, "Was in", place_text (e.place, hub.home));
        else fact (g, "Where", place_text (Path.get_dirname (e.path), hub.home));
        if (!e.is_dir && kind != kind_name (e.kind)) fact (g, "Kind", kind);
        fact (g, p.location == TRASH ? "Deleted" : "Modified", when_text (e.modified));
        if (p.location != TRASH) {
            var created = fact (g, "Created", "");
            var file = File.new_for_path (e.path);
            file.query_info_async.begin ("time::created", FileQueryInfoFlags.NOFOLLOW_SYMLINKS, Priority.LOW, null, (o, r) => {
                try {
                    var info = file.query_info_async.end (r);
                    var c = info.get_creation_date_time ();
                    if (gen == details_gen) created.label = c != null ? when_text (c.to_unix ()) : "Not recorded";
                } catch (Error err) { }
            });
            if (!e.is_dir && e.content_type != null) {
                var app = AppInfo.get_default_for_type (e.content_type, false);
                if (app != null) fact (g, "Opens with", app.get_display_name ());
            }
            fact (g, "Access", e.writable ? "You can read and change it" : "You can read it, not change it");
            if (e.is_link) {
                try {
                    var info = File.new_for_path (e.path).query_info ("standard::symlink-target", FileQueryInfoFlags.NOFOLLOW_SYMLINKS);
                    fact (g, "Points to", info.get_symlink_target () ?? "");
                } catch (Error err) { }
            }
            tags_section (e);
            if (versionable (e) && hub.store.versions) versions_section (e, gen);
        }
    }

    private async string first_lines (string path) {
        try {
            var s = yield File.new_for_path (path).read_async (Priority.LOW, null);
            var bytes = yield s.read_bytes_async (3000, Priority.LOW, null);
            var data = bytes.get_data ();
            var buf = new uint8[data.length + 1];
            Memory.copy (buf, data, data.length);
            buf[data.length] = 0;
            var text = ((string) buf).make_valid ();
            var lines = text.split ("\n");
            var b = new StringBuilder ();
            for (int i = 0; i < lines.length && i < 12; i++) {
                if (i > 0) b.append_c ('\n');
                var l = lines[i].replace ("\t", "    ");
                b.append (l.char_count () > 60 ? l.substring (0, l.index_of_nth_char (60)) : l);
            }
            return b.str;
        } catch (Error e) { return ""; }
    }

    private void tags_section (Entry e) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        box.append (Crimson.kicker ("Tags"));
        var flow = new Gtk.FlowBox ();
        flow.selection_mode = Gtk.SelectionMode.NONE;
        flow.max_children_per_line = 6;
        flow.column_spacing = 6;
        flow.row_spacing = 6;
        flow.homogeneous = false;
        foreach (var t in hub.store.tags_of (e.path)) {
            var b = Crimson.word_key ("%s  ×".printf (t), true);        // glass lit in the tag's own colour
            b.update_property (Gtk.AccessibleProperty.LABEL, "Take off the tag %s".printf (t), -1);
            b.add_css_class ("tag");
            b.add_css_class ("t-%d".printf (hub.store.tag_colour (t)));
            b.tooltip_text = "Take the tag off";
            var name = t;
            b.clicked.connect (() => set_tag (name, false));
            flow.append (b);
        }
        var add = new Gtk.MenuButton ();
        Crimson.word_menu (add, "+ Tag");
        add.add_css_class ("add-tag");
        add.add_css_class ("quiet");
        add.popover = tag_popover (e);
        flow.append (add);
        box.append (flow);
        details.append (box);
    }

    private Gtk.Popover tag_popover (Entry e) {
        var pop = new Gtk.Popover ();
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        b.margin_start = 8; b.margin_end = 8; b.margin_top = 8; b.margin_bottom = 8;
        var entry = new Gtk.Entry ();
        entry.placeholder_text = "A new tag";
        entry.activate.connect (() => {
            var t = entry.text.strip ();
            if (t != "") { pop.popdown (); set_tag (t, true); }
        });
        b.append (entry);
        foreach (var t in hub.store.tag_names) {
            var c = new Gtk.CheckButton.with_label (t);
            c.active = hub.store.has_tag (e.path, t);
            var name = t;
            c.toggled.connect (() => set_tag (name, c.active));
            b.append (c);
        }
        pop.child = b;
        return pop;
    }

    private void set_tag (string name, bool on) {
        foreach (var e in active.selected ()) {
            hub.store.tag (e.path, name, on);
            e.changed ();
        }
        details_soon ();
        refresh_soon ();
    }

    private void versions_section (Entry e, int gen) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        box.append (Crimson.kicker ("Earlier versions"));
        details.append (box);
        keep_version.begin (e.path, (o, r) => {
            bool kept = false;
            try { kept = keep_version.end (r); } catch (Error err) { }
            if (gen != details_gen) return;
            var all = versions_of (e.path);
            int shown = 0;
            foreach (var v in all) {
                if (v.when == e.modified) continue;             // the file as it is now
                var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
                row.add_css_class ("det-version");
                var l = new Gtk.Label ("%s · %s".printf (when_text (v.when), file_size_text (v.size)));
                l.xalign = 0;
                l.hexpand = true;
                row.append (l);
                var restore = Crimson.word_key ("Restore");
                restore.add_css_class ("mini");
                var ver = v;
                restore.clicked.connect (() => restore_earlier.begin (e.path, ver));
                row.append (restore);
                box.append (row);
                if (++shown >= 6) break;
            }
            if (shown == 0) {
                var l = Crimson.muted ("None yet. Files keeps a copy each time this document changes while its folder is open, and before it's replaced.");
                l.add_css_class ("caption");
                box.append (l);
            }
        });
    }

    private async void restore_earlier (string path, Version v) {
        int a = yield Crimson.ask (this, "Put back the version from %s?".printf (when_text (v.when)),
                                   "The document as it is now is kept as an earlier version, so this can be undone.", { "Cancel", "Put it back" });
        if (a != 1) return;
        try { yield restore_version (path, v); note ("Put back the version from %s".printf (when_text (v.when))); }
        catch (Error e) { show_error ("Couldn't put it back", e.message); }
        active.reload_soon ();
        details_soon ();
    }

    private void details_many (GenericArray<Entry> sel, int gen) {
        var pv = preview_box (96);
        var stack = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        stack.halign = Gtk.Align.CENTER;
        stack.valign = Gtk.Align.CENTER;
        stack.vexpand = true;
        for (int i = 0; i < sel.length && i < 4; i++) {
            var img = new Gtk.Image ();
            img.pixel_size = 40;
            Pane.picture_into (img, sel[i], hub.home);
            stack.append (img);
        }
        pv.append (stack);
        int64 bytes = 0;
        int folders = 0;
        foreach (var e in sel) { if (e.is_dir) folders++; else bytes += e.size; }
        // A multi-selection is a summary, not a recursive scan of every selected directory.
        // Keep the expensive folder-size calculation for single-folder details.
        name_label (items_text (sel.length), folders == 0 ? "%s in all".printf (file_size_text (bytes)) :
            "%d folders · %s in selected files".printf (folders, file_size_text (bytes)));
        var acts = action_row ();
        var s = Crimson.pill ("Add to Shelf", details_lead ());
        s.action_name = "win.shelve";
        acts.append (s);
        var c = Crimson.pill ("Compress");
        c.action_name = "win.compress";
        acts.append (c);
        var t = Crimson.pill ("Trash");
        t.action_name = "win.trash";
        acts.append (t);
        var names = new StringBuilder ();
        for (int i = 0; i < sel.length && i < 8; i++) { if (i > 0) names.append ("\n"); names.append (sel[i].name); }
        if (sel.length > 8) names.append ("\n… and %d more".printf (sel.length - 8));
        var l = Crimson.muted (names.str);
        details.append (l);
    }

    private async int64 total_size (string[] paths, Cancellable cancel) {
        int64 t = 0;
        foreach (var p in paths) {
            if (cancel.is_cancelled ()) break;
            try { t += yield size_of (File.new_for_path (p), cancel); } catch (Error e) { }
        }
        return t;
    }

    // ── menus ──

    private GLib.Menu main_menu () {
        var m = new GLib.Menu ();
        var a = new GLib.Menu ();
        a.append ("New folder", "win.new-folder");
        a.append_submenu ("New document", new_menu ());
        a.append ("New window", "win.new-window");
        a.append ("Connect to server…", "win.connect");
        m.append_section (null, a);
        var v = new GLib.Menu ();
        v.append ("Show hidden files", "win.show-hidden");
        v.append ("Show details", "win.details");
        v.append ("Show the Shelf", "win.shelf-shown");
        v.append ("Keep earlier versions of documents", "win.versions");
        v.append_submenu ("Sort by", sort_menu ());
        v.append ("Use this view for every folder", "win.view-everywhere");
        m.append_section (null, v);
        var h = new GLib.Menu ();
        h.append ("Keyboard shortcuts", "win.shortcuts");
        m.append_section (null, h);
        return m;
    }

    private GLib.Menu new_menu () {
        var m = new GLib.Menu ();
        m.append ("Writer document", "win.new-document::writer");
        m.append ("Spreadsheet", "win.new-document::sheet");
        m.append ("Presentation", "win.new-document::slides");
        m.append ("Plain text", "win.new-document::text");
        return m;
    }

    private GLib.Menu sort_menu () {
        var s = new GLib.Menu ();
        s.append ("Name", "win.sort::name");
        s.append ("Kind", "win.sort::kind");
        s.append ("Size", "win.sort::size");
        s.append ("Modified", "win.sort::modified");
        var d = new GLib.Menu ();
        d.append ("Reversed", "win.sort-desc");
        s.append_section (null, d);
        return s;
    }

    private GLib.Menu open_with_menu (Entry e) {
        var m = new GLib.Menu ();
        var apps = new GLib.Menu ();
        if (e.content_type != null) {
            foreach (var app in AppInfo.get_all_for_type (e.content_type)) {
                if (app.get_id () == null) continue;
                var item = new GLib.MenuItem (app.get_display_name (), null);
                item.set_action_and_target_value ("win.open-with", new Variant.string (app.get_id ()));
                apps.append_item (item);
            }
        }
        m.append_section (null, apps);
        var other = new GLib.Menu ();
        other.append ("Another program…", "win.open-with-other");
        m.append_section (null, other);
        return m;
    }

    public GLib.MenuModel item_menu (Pane p) {
        var sel = p.selected ();
        var m = new GLib.Menu ();
        if (p.location == TRASH) {
            var t = new GLib.Menu ();
            t.append ("Restore", "win.restore");
            t.append ("Delete for good…", "win.delete");
            m.append_section (null, t);
            var c = new GLib.Menu ();
            c.append ("Copy where it was", "win.copy-path");
            m.append_section (null, c);
            return m;
        }
        bool one = sel.length == 1;
        bool folder = one && sel[0].is_dir;
        bool arch = one && sel[0].kind == FileKind.ARCHIVE;
        var open = new GLib.Menu ();
        open.append (arch ? "Look inside" : "Open", "win.open");
        if (one && !folder) {
            open.append_submenu ("Open with", open_with_menu (sel[0]));
            if (can_run (sel[0].path)) open.append ("Run", "win.run-file");
        }
        if (folder) {
            open.append ("Open in a new tab", "win.open-tab");
            open.append ("Open in a new window", "win.open-window");
            open.append ("Open Terminal here", "win.terminal-at");
        }
        if (p.location == SEARCH || p.location == RECENT || p.location == STARRED || p.location.has_prefix (TAG)) open.append ("Show where it is", "win.show-folder");
        open.append ("Preview", "win.preview");
        m.append_section (null, open);
        var clip = new GLib.Menu ();
        clip.append ("Cut", "win.cut");
        clip.append ("Copy", "win.copy");
        if (folder) clip.append ("Paste into it", "win.paste-into");
        clip.append ("Add to the Shelf", "win.shelve");
        m.append_section (null, clip);
        var change = new GLib.Menu ();
        change.append (one ? "Rename…" : "Rename %d items…".printf (sel.length), "win.rename");
        change.append ("Duplicate", "win.duplicate");
        change.append ("Compress…", "win.compress");
        if (arch) {
            change.append ("Extract here", "win.extract-here");
            change.append ("Extract to…", "win.extract-to");
        }
        m.append_section (null, change);
        var mark = new GLib.Menu ();
        bool all_starred = sel.length > 0;
        foreach (var e in sel) if (!hub.store.is_starred (e.path)) all_starred = false;
        mark.append (all_starred ? "Unstar" : "Star", "win.star");
        if (folder) mark.append (hub.pins.has (sel[0].path) ? "Unpin from the sidebar" : "Pin to the sidebar", "win.pin");
        mark.append ("Copy path", "win.copy-path");
        m.append_section (null, mark);
        var del = new GLib.Menu ();
        del.append ("Move to the Trash", "win.trash");
        del.append ("Delete for good…", "win.delete");
        m.append_section (null, del);
        var d = new GLib.Menu ();
        d.append ("Details", "win.show-details");
        m.append_section (null, d);
        return m;
    }

    public GLib.MenuModel background_menu (Pane p) {
        var m = new GLib.Menu ();
        if (p.location == TRASH) {
            var t = new GLib.Menu ();
            t.append ("Empty Trash…", "win.empty-trash");
            m.append_section (null, t);
            return m;
        }
        if (p.folder != null) {
            var n = new GLib.Menu ();
            n.append ("New folder", "win.new-folder");
            n.append_submenu ("New document", new_menu ());
            n.append ("Paste", "win.paste");
            m.append_section (null, n);
        }
        var s = new GLib.Menu ();
        s.append ("Select all", "win.select-all");
        if (hub.history.next_label != null) s.append ("Undo " + hub.history.next_label.down (), "win.undo");
        if (hub.history.redo_label != null) s.append ("Redo " + hub.history.redo_label.down (), "win.redo");
        if (p.folder != null) s.append ("Open Terminal here", "win.terminal");
        m.append_section (null, s);
        var v = new GLib.Menu ();
        v.append ("Show hidden files", "win.show-hidden");
        v.append_submenu ("Sort by", sort_menu ());
        m.append_section (null, v);
        return m;
    }

    // ── what Files does ──

    private void act (string name, owned ActFn f, string? param = null) {
        var a = new SimpleAction (name, param != null ? new VariantType (param) : null);
        a.activate.connect ((p) => f (p));
        add_action (a);
    }

    private void toggle (string name, bool state, owned ActFn f) {
        var a = new SimpleAction.stateful (name, null, new Variant.boolean (state));
        a.activate.connect ((p) => {
            var on = !a.get_state ().get_boolean ();
            a.set_state (new Variant.boolean (on));
            f (new Variant.boolean (on));
        });
        add_action (a);
    }

    private void actions () {
        act ("run-file", () => { var s = active.selected (); if (active.location != TRASH && s.length == 1) run_file.begin (s[0].path); });
        act ("open", () => { var s = active.selected (); Entry[] es = {}; foreach (var e in s) es += e; open_entries (es, active); });
        act ("open-with", (p) => {
            var id = p.get_string ();
            foreach (var app in AppInfo.get_all ()) {
                if (app.get_id () != id) continue;
                var files = new List<File> ();
                foreach (var e in active.selected ()) files.append (File.new_for_path (e.path));
                try { app.launch (files, get_display ().get_app_launch_context ()); } catch (Error e) { show_error ("Couldn't open it with %s".printf (app.get_display_name ()), e.message); }
                return;
            }
        }, "s");
        act ("open-with-other", () => {
            var s = active.selected ();
            if (s.length == 0) return;
            new OpenWithWindow (this, s[0]).present ();
        });
        act ("open-tab", () => { foreach (var e in active.selected ()) if (e.is_dir) new_tab (e.path); });
        act ("go-tab", (p) => new_tab (p.get_string ()), "s");
        act ("open-window", () => { foreach (var e in active.selected ()) if (e.is_dir) new FilesWindow (application, hub, e.path).present (); });
        act ("new-window", () => new FilesWindow (application, hub, active.folder ?? hub.home).present ());
        act ("terminal", () => terminal_at (active.folder ?? hub.home));
        act ("terminal-at", () => { var s = active.selected (); if (s.length > 0 && s[0].is_dir) terminal_at (s[0].path); });
        act ("show-folder", () => { var s = active.selected (); if (s.length > 0) active.go (Path.get_dirname (s[0].path), true, s[0].path); });
        act ("cut", () => clip (true));
        act ("copy", () => clip (false));
        act ("paste", () => { var f = active.folder; if (f != null) paste_into.begin (f); });
        act ("paste-into", () => { var s = active.selected (); if (s.length == 1 && s[0].is_dir) paste_into.begin (s[0].path); });
        act ("shelve", () => {
            var paths = active.selected_paths ();
            if (paths.length == 0) return;
            hub.store.shelve (paths);
            note ("%s on the Shelf".printf (paths.length == 1 ? "1 file" : "%d files".printf (paths.length)));
            details_soon ();
        });
        act ("rename", () => rename.begin ());
        act ("duplicate", () => { var f = active.folder; var paths = active.selected_paths (); if (f != null && paths.length > 0) hub.send.begin (this, paths, f, false); });
        act ("compress", () => compress.begin ());
        act ("extract-here", () => { var s = active.selected (); if (s.length == 1) extract_archive.begin (s[0].path, Path.get_dirname (s[0].path)); });
        act ("extract-to", () => { var s = active.selected (); if (s.length == 1) extract_archive.begin (s[0].path, null); });
        act ("star", () => {
            var s = active.selected ();
            bool all = s.length > 0;
            foreach (var e in s) if (!hub.store.is_starred (e.path)) all = false;
            foreach (var e in s) { if (hub.store.is_starred (e.path) == all) hub.store.toggle_star (e.path); e.changed (); }
            note (all ? "Unstarred" : "Starred: find it under Starred, wherever it lives");
        });
        act ("pin", () => { var s = active.selected (); if (s.length == 1 && s[0].is_dir) hub.toggle_pin (s[0].path); });
        act ("pin-place", (p) => hub.toggle_pin (p.get_string ()), "s");
        act ("copy-path", () => {
            string[] paths = {};
            foreach (var e in active.selected ()) paths += active.location == TRASH && e.place != null ? Path.build_filename (e.place, e.name) : e.path;
            if (paths.length == 0 && active.folder != null) paths = { active.folder };
            get_clipboard ().set_text (string.joinv ("\n", paths));
            note (paths.length == 1 ? "Copied its path" : "Copied %d paths".printf (paths.length));
        });
        act ("trash", () => {
            if (active.location == TRASH) { delete_forever.begin (); return; }
            trash_paths.begin (active.selected_paths ());
        });
        act ("delete", () => delete_forever.begin ());
        act ("restore", () => restore.begin ());
        act ("empty-trash", () => empty.begin ());
        act ("clear-recent", () => {
            try { Gtk.RecentManager.get_default ().purge_items (); } catch (Error e) { }
            active.reload_soon ();
        });
        act ("new-folder", () => make_new.begin ("folder"));
        act ("new-document", (p) => make_new.begin (p.get_string ()), "s");
        act ("select-all", () => active.select_all ());
        act ("unselect", () => {
            if (details_scroll.visible && details_scroll.get_parent () == browser) show_details (false);
            else active.unselect ();
        });
        act ("undo", () => undo.begin (false));
        act ("redo", () => undo.begin (true));
        act ("preview", () => preview (active));
        act ("back", () => active.go_back ());
        act ("forward", () => active.go_forward ());
        act ("up", () => active.go_up ());
        act ("reload", () => { active.load.begin (null); sidebar_soon (); });
        act ("location", () => edit_path ());
        act ("find", () => {
            if (!search.sensitive) return;
            path_stack.visible_child_name = "crumbs";
            searching = true;
            fit_search ();
            search.grab_focus ();
        });
        act ("new-tab", () => new_tab (active.folder ?? hub.home));
        act ("close-tab", () => close_tab (tab));
        act ("next-tab", () => { int i = tab_index (); switch_to (tabs[(i + 1) % tabs.length]); });
        act ("prev-tab", () => { int i = tab_index (); switch_to (tabs[(i + tabs.length - 1) % tabs.length]); });
        act ("view", (p) => {
            active.choose_view (view_from (p.get_string ()));
        }, "s");
        act ("view-everywhere", () => {
            hub.store.set_view_everywhere (view_id (active.mode));
            note ("Every folder opens in this view until you choose another there");
        });
        act ("search-age", (p) => { active.limits.age = (SearchAge) p.get_int32 (); if (active.location == SEARCH) active.load.begin (null); }, "i");
        act ("search-size", (p) => { active.limits.size = (SearchSize) p.get_int32 (); if (active.location == SEARCH) active.load.begin (null); }, "i");
        act ("split", () => toggle_split ());
        act ("copy-across", () => across (false));
        act ("move-across", () => across (true));
        act ("connect", () => {
            var w = new ConnectWindow (this, hub.store.servers.data);
            w.chosen.connect ((uri) => mount_server.begin (uri));
            w.present ();
        });
        act ("shortcuts", () => shortcuts_window (this).present ());
        act ("show-details", () => show_details (true));
        toggle ("show-hidden", hub.store.show_hidden, (p) => {
            hub.store.show_hidden = p.get_boolean ();
            hub.store.save ();
            foreach (var t in tabs) foreach (var pn in t.panes) pn.refilter ();
        });
        toggle ("details", hub.store.details, (p) => show_details (p.get_boolean ()));
        toggle ("shelf-shown", hub.store.shelf_shown, (p) => { hub.store.shelf_shown = p.get_boolean (); hub.store.save (); rebuild_shelf (); });
        toggle ("versions", hub.store.versions, (p) => { hub.store.versions = p.get_boolean (); hub.store.save (); details_soon (); });
        toggle ("sort-desc", hub.store.descending, (p) => {
            hub.store.descending = p.get_boolean ();
            hub.store.save ();
            foreach (var t in tabs) foreach (var pn in t.panes) pn.apply_sort ();
        });
        var sort = new SimpleAction.stateful ("sort", new VariantType ("s"), new Variant.string (hub.store.sort));
        sort.activate.connect ((p) => {
            sort.set_state (p);
            hub.store.sort = p.get_string ();
            hub.store.save ();
            foreach (var t in tabs) foreach (var pn in t.panes) pn.apply_sort ();
        });
        add_action (sort);
    }

    /// Whether the keys are the files': not while something is being typed (the search, the path) or a menu is open.
    public bool files_have_keys () {
        var f = get_focus ();
        return f == null || !(f is Gtk.Editable || f.get_ancestor (typeof (Gtk.Popover)) != null);
    }

    /// Keys for the files themselves, wherever in the window the focus is, so Ctrl+V works after choosing a place in
    /// the sidebar.
    private void file_keys () {
        var keys = new Gtk.ShortcutController ();
        keys.scope = Gtk.ShortcutScope.LOCAL;
        keys.propagation_phase = Gtk.PropagationPhase.BUBBLE;
        string[,] map = {
            { "Delete", "win.trash" }, { "KP_Delete", "win.trash" }, { "<Shift>Delete", "win.delete" }, { "F2", "win.rename" },
            { "<Control>c", "win.copy" }, { "<Control>x", "win.cut" }, { "<Control>v", "win.paste" }, { "<Control>a", "win.select-all" },
            { "<Control>z", "win.undo" }, { "<Control><Shift>z", "win.redo" }, { "<Control>y", "win.redo" }, { "BackSpace", "win.up" }, { "<Control>d", "win.shelve" }, { "<Control><Shift>c", "win.copy-path" },
            { "<Control>Return", "win.open-tab" }, { "F5", "win.reload" }, { "<Shift>F5", "win.copy-across" }, { "F6", "win.move-across" }, { "Escape", "win.unselect" },
            { "<Alt>Return", "win.show-details" }, { "<Control>s", "win.star" }
        };
        for (int i = 0; i < map.length[0]; i++) {
            var name = map[i, 1];
            keys.add_shortcut (new Gtk.Shortcut (Gtk.ShortcutTrigger.parse_string (map[i, 0]), new Gtk.CallbackAction ((w, a) => {
                if (!files_have_keys ()) return false;
                ((Gtk.Widget) this).activate_action_variant (name, null);
                return true;
            })));
        }
        ((Gtk.Widget) this).add_controller (keys);
    }

    private int tab_index () {
        for (int i = 0; i < tabs.length; i++) if (tabs[i] == tab) return i;
        return 0;
    }

    public void open_entries (Entry[] es, Pane p) {
        if (p.location == TRASH) { note ("Restore it first, to open it"); return; }
        int folders = 0;
        foreach (var e in es) {
            if (e.is_dir) {
                if (folders == 0) p.go (e.path); else new_tab (e.path);
                folders++;
            } else if (e.kind == FileKind.ARCHIVE) browse.begin (e, p);
            else {
                open_file (this, e.path);
                try { Gtk.RecentManager.get_default ().add_item (Filename.to_uri (e.path)); } catch (Error err) { }
            }
        }
    }

    private async void browse (Entry e, Pane p) {
        note ("Opening %s…".printf (e.name), 30);
        try {
            var dir = yield browse_archive (e.path);
            note (null);
            p.go (dir);
        } catch (Error err) { note (null); show_error ("Couldn't look inside “%s”".printf (e.name), err.message); }
    }

    // Only regular local files, and never auto-execute from the normal Open action.
    private bool can_run (string path) {
        return Path.is_absolute (path) && FileUtils.test (path, FileTest.IS_REGULAR) &&
            (FileUtils.test (path, FileTest.IS_EXECUTABLE) || path.down ().has_suffix (".appimage") || path.down ().has_suffix (".sh"));
    }

    private async void run_file (string path) {
        if (!can_run (path)) return;
        try {
            var file = File.new_for_path (path);
            if (!FileUtils.test (path, FileTest.IS_EXECUTABLE)) {
                int answer = yield Crimson.ask (this, "Make executable and run?", 
                    "Only run programs you trust. This will allow “%s” to run with your user permissions.".printf (Path.get_basename (path)),
                    { "Cancel", "Make executable and run" }, 0, 1, false);
                if (answer != 1 || !can_run (path)) return;
                var info = file.query_info (FileAttribute.UNIX_MODE, FileQueryInfoFlags.NONE);
                uint32 mode = info.get_attribute_uint32 (FileAttribute.UNIX_MODE);
                file.set_attribute_uint32 (FileAttribute.UNIX_MODE, mode | 0100, FileQueryInfoFlags.NONE);
            }
            Pid pid;
            Process.spawn_async (Path.get_dirname (path), { path }, null, (SpawnFlags) 0, null, out pid);
        } catch (Error e) { show_error ("Couldn't run “%s”".printf (Path.get_basename (path)), e.message); }
    }

    private void terminal_at (string dir) {
        try { Pid pid; Process.spawn_async (null, { "crimson-terminal", "--dir", dir }, null, SpawnFlags.SEARCH_PATH, null, out pid); }
        catch (Error e) {
            if (!shell_open_app ("terminal", dir)) show_error ("Couldn't open Terminal", e.message);
        }
    }

    private void clip (bool cut) {
        var paths = active.selected_paths ();
        if (paths.length == 0) return;
        get_clipboard ().set_content (files_content (paths, cut));
        clip_paths = paths;
        note ("%s %s: paste them into a folder with Ctrl+V".printf (cut ? "Cut" : "Copied", paths.length == 1 ? "1 item" : "%d items".printf (paths.length)));
    }

    private async void paste_into (string dest) {
        var cb = get_clipboard ();
        string[] paths = {};
        bool cut = false;
        try {
            unowned string? mime;
            var stream = yield cb.read_async ({ "x-special/gnome-copied-files", "text/uri-list" }, Priority.DEFAULT, null, out mime);
            var mem = new MemoryOutputStream.resizable ();
            yield mem.splice_async (stream, OutputStreamSpliceFlags.CLOSE_SOURCE | OutputStreamSpliceFlags.CLOSE_TARGET, Priority.DEFAULT, null);
            var bytes = mem.steal_as_bytes ();
            unowned uint8[] data = bytes.get_data ();
            var buf = new uint8[data.length + 1];
            Memory.copy (buf, data, data.length);
            buf[data.length] = 0;
            var text = ((string) buf).dup ();
            var lines = text.split ("\n");
            int start = 0;
            if (lines.length > 0 && (lines[0].strip () == "cut" || lines[0].strip () == "copy")) { cut = lines[0].strip () == "cut"; start = 1; }
            for (int i = start; i < lines.length; i++) {
                var l = lines[i].strip ();
                if (l == "" || l.has_prefix ("#")) continue;
                try { paths += Filename.from_uri (l); } catch (Error e) { }
            }
        } catch (Error e) {
            try {
                var t = yield cb.read_text_async (null);
                foreach (var l in (t ?? "").split ("\n")) if (l.has_prefix ("/") && exists (l.strip ())) paths += l.strip ();
            } catch (Error e2) { }
        }
        if (paths.length == 0) { note ("Nothing to paste: copy files first"); return; }
        bool sent = yield hub.send (this, paths, dest, cut);
        if (cut && sent) { cb.set_content (null); clip_paths = {}; }
    }

    private void across (bool move) {
        if (!tab.split) { note ("Open two folders side by side first (F3)"); return; }
        var other = tab.panes[1 - tab.active];
        var dest = other.folder;
        var paths = active.selected_paths ();
        if (dest == null || paths.length == 0) return;
        hub.send.begin (this, paths, dest, move);
    }

    public async void trash_paths (owned string[] paths) {
        if (paths.length == 0) return;
        string[] done = {};
        string[] failed = {};
        string[] problems = {};
        foreach (var p in paths) {
            try { yield File.new_for_path (p).trash_async (Priority.DEFAULT, null); done += p; }
            catch (Error e) { failed += p; problems += "%s: %s".printf (Path.get_basename (p), e.message); }
        }
        if (done.length > 0) {
            var s = new Step (Did.TRASHED, "Moving %s to the Trash".printf (done.length == 1 ? "“%s”".printf (Path.get_basename (done[0])) : items_text (done.length)));
            s.from = done;
            hub.history.record (s);
            note ("Moved %s to the Trash: Ctrl+Z puts %s back".printf (done.length == 1 ? "“%s”".printf (Path.get_basename (done[0])) : items_text (done.length), done.length == 1 ? "it" : "them"));
            foreach (var p in done) hub.touched (Path.get_dirname (p));
            hub.touched (trash_home ());
            sidebar_soon ();
        }
        if (failed.length > 0) {
            int a = yield Crimson.ask (this, "%s can't go to the Trash".printf (failed.length == 1 ? "“%s”".printf (Path.get_basename (failed[0])) : items_text (failed.length)),
                                       string.joinv ("\n", problems) + "\n\nDelete for good instead? That can't be undone.", { "Cancel", "Delete for good" }, 0, 1, true);
            if (a == 1) yield delete_paths (failed);
        }
    }

    private async void delete_forever () {
        var p = active;
        var sel = p.selected ();
        if (sel.length == 0) return;
        int a = yield Crimson.ask (this, "Delete %s for good?".printf (sel.length == 1 ? "“%s”".printf (sel[0].name) : items_text (sel.length)),
                                   "This can't be undone.", { "Cancel", "Delete" }, 0, 1, true);
        if (a != 1) return;
        if (p.location == TRASH) {
            foreach (var e in sel) { try { yield delete_from_trash (e.trash_name); } catch (Error err) { show_error ("Couldn't delete “%s”".printf (e.name), err.message); } }
            p.reload_soon ();
            sidebar_soon ();
            return;
        }
        string[] paths = {};
        foreach (var e in sel) paths += e.path;
        yield delete_paths (paths);
    }

    private async void delete_paths (owned string[] paths) {
        foreach (var path in paths) {
            try { yield delete_tree (File.new_for_path (path), null); hub.store.forget (path); }
            catch (Error e) { show_error ("Couldn't delete “%s”".printf (Path.get_basename (path)), e.message); }
            hub.touched (Path.get_dirname (path));
        }
        note ("Deleted %s".printf (paths.length == 1 ? "“%s”".printf (Path.get_basename (paths[0])) : items_text (paths.length)));
    }

    private async void restore () {
        var p = active;
        if (p.location != TRASH) return;
        int n = 0;
        string? last = null;
        foreach (var e in p.selected ()) {
            try { last = yield restore_from_trash (e.trash_name); n++; }
            catch (Error err) { show_error ("Couldn't restore “%s”".printf (e.name), err.message); }
        }
        if (n > 0) note ("Put %s back%s".printf (n == 1 ? "“%s”".printf (Path.get_basename (last)) : items_text (n), n == 1 ? " in " + Path.get_basename (Path.get_dirname (last)) : ""));
        p.reload_soon ();
        sidebar_soon ();
    }

    private async void empty () {
        int n = trash_count ();
        if (n == 0) return;
        int a = yield Crimson.ask (this, "Empty the Trash?", "The %s in it will be deleted for good. This can't be undone.".printf (items_text (n)),
                                   { "Cancel", "Empty Trash" }, 0, 1, true);
        if (a != 1) return;
        int left = yield empty_trash ();
        hub.touched (trash_home ());
        reload_trash ();
        sidebar_soon ();
        if (left == 0) { note ("The Trash is empty"); return; }
        note (null);
        show_error ("%s couldn't be deleted".printf (items_text (left)), "They're still in the Trash. A drive they're on may be read-only, or they may belong to someone else.");
    }

    private void reload_trash () {
        foreach (var t in tabs) foreach (var pn in t.panes) if (pn.location == TRASH) pn.reload_soon ();
    }

    private async void rename () {
        var p = active;
        var sel = p.selected ();
        if (sel.length == 0 || p.location == TRASH) return;
        if (sel.length > 1) {
            string[] paths = {};
            foreach (var e in sel) paths += e.path;
            var w = new BatchRenameWindow (this, paths);
            w.renamed.connect ((from, to) => {
                var s = new Step (Did.RENAMED, "Renaming %s".printf (items_text (from.length)));
                s.from = from;
                s.to = to;
                hub.history.record (s);
                hub.follow (from, to);
                p.load.begin (null);
                note ("Renamed %s".printf (items_text (from.length)));
            });
            w.present ();
            return;
        }
        var e = sel[0];
        var name = yield ask_text (this, "Rename", "New name for “%s”".printf (e.name), e.name, "Rename", !e.is_dir);
        if (name == null || name == e.name) return;
        var bad = name_problem (name);
        if (bad != null) { show_error ("“%s” can't be a name".printf (name), bad); return; }
        var dest = Path.build_filename (Path.get_dirname (e.path), name);
        if (exists (dest) && dest.down () != e.path.down ()) { show_error ("Something called “%s” is already here".printf (name), "Choose another name."); return; }
        try { File.new_for_path (e.path).move (File.new_for_path (dest), FileCopyFlags.NOFOLLOW_SYMLINKS); }
        catch (Error err) { show_error ("Couldn't rename “%s”".printf (e.name), err.message); return; }
        var s = new Step (Did.RENAMED, "Renaming “%s”".printf (e.name));
        s.from = { e.path };
        s.to = { dest };
        hub.history.record (s);
        hub.follow ({ e.path }, { dest });
        if (p.location == e.path) p.go (dest, false);
        else p.load.begin (dest);
    }

    private string? name_problem (string name) {
        if (name.strip () == "") return "A name can't be empty.";
        if (name.contains ("/")) return "A name can't contain “/”.";
        if (name == "." || name == "..") return "That name is kept for the system.";
        return null;
    }

    /// A large look at what's selected (Space).
    public void preview (Pane p) {
        if (p.selected ().length > 0) new PreviewWindow (this, p).present ();
    }

    private async void make_new (string what) {
        bool folder = what == "folder";
        var p = active;
        var dir = p.folder;
        if (dir == null) return;
        string called, first;
        switch (what) {
        case "folder": called = "folder"; first = "New folder"; break;
        case "writer": called = "document"; first = "New document.cbdoc"; break;
        case "sheet": called = "spreadsheet"; first = "New spreadsheet.xlsx"; break;
        case "slides": called = "presentation"; first = "New presentation.cbslides"; break;
        default: called = "document"; first = "New document.txt"; break;
        }
        var start = free_name (dir, first, false);
        var name = yield ask_text (this, "New " + called, "Name of the new " + called, start, "Make it", !folder);
        if (name == null) return;
        var bad = name_problem (name);
        if (bad != null) { show_error ("“%s” can't be a name".printf (name), bad); return; }
        var path = Path.build_filename (dir, name);
        if (exists (path)) { show_error ("Something called “%s” is already here".printf (name), "Choose another name."); return; }
        try {
            if (folder) File.new_for_path (path).make_directory ();
            else if (what == "writer") wdoc_save (WDoc.empty (), path);
            else if (what == "sheet") SheetsXlsx.save (new SheetDocument (), path);
            else if (what == "slides") new SlidesDocument ().save (path);
            else File.new_for_path (path).create (FileCreateFlags.NONE).close ();
        } catch (Error e) { show_error ("Couldn't make “%s”".printf (name), e.message); return; }
        var s = new Step (Did.MADE, "Making “%s”".printf (name));
        s.to = { path };
        hub.history.record (s);
        p.load.begin (path);
    }

    private async void compress () {
        var p = active;
        var sel = p.selected ();
        var dir = p.folder;
        if (sel.length == 0 || dir == null) return;
        string[] names = {};
        foreach (var e in sel) names += Path.get_basename (e.path);
        var base_name = sel.length == 1 ? Path.get_basename (sel[0].path) : p.title;
        if (sel.length == 1 && !sel[0].is_dir) { string st, ex; split_name (base_name, out st, out ex); base_name = st; }
        int format = 0;
        var name = yield ask_pack (this, base_name, out format);
        if (name == null) return;
        var target = Path.build_filename (dir, free_name (dir, name + PACK_FORMATS[format], false));
        note ("Packing %s…".printf (Path.get_basename (target)), 600);
        try { yield pack_new (dir, names, target); }
        catch (Error e) { note (null); show_error ("Couldn't compress", e.message); return; }
        var s = new Step (Did.MADE, "Making “%s”".printf (Path.get_basename (target)));
        s.to = { target };
        hub.history.record (s);
        note ("Packed %s".printf (Path.get_basename (target)));
        p.load.begin (target);
    }

    public async void extract_archive (string archive, string? into) {
        string? dest = into;
        if (dest == null) {
            var d = new Gtk.FileDialog ();
            d.title = "Extract “%s” to".printf (Path.get_basename (archive));
            d.initial_folder = File.new_for_path (Path.get_dirname (archive));
            try { var f = yield d.select_folder (this, null); dest = f != null ? f.get_path () : null; }
            catch (Error e) { return; }
        }
        if (dest == null) return;
        note ("Extracting %s…".printf (Path.get_basename (archive)), 600);
        string made;
        try { made = yield extract (archive, dest); }
        catch (Error e) { note (null); show_error ("Couldn't extract “%s”".printf (Path.get_basename (archive)), e.message); return; }
        var s = new Step (Did.MADE, "Extracting “%s”".printf (Path.get_basename (archive)));
        s.to = { made };
        hub.history.record (s);
        note ("Extracted to %s".printf (Path.get_basename (made)));
        var p = active;
        string? top;
        if (archive_source (p.location, out top) != null) p.go (dest, true, made);
        else if (p.location == dest) p.load.begin (made);
        else hub.touched (dest);
    }

    private async void undo (bool again) {
        try {
            var label = again ? yield hub.history.redo () : yield hub.history.undo ();
            if (label != null) note ((again ? "Done again: %s" : "Undone: %s").printf (label.down ()));
        } catch (Error e) { show_error (again ? "Couldn't do that again" : "Couldn't undo that", e.message); }
        foreach (var t in tabs) foreach (var pn in t.panes) pn.reload_soon ();
        sidebar_soon ();
    }

    public void show_error (string title, string detail) {
        Crimson.tell.begin (this, title, detail);
    }

    // ── the samples CI draws ──

    public void show_sample (string which) {
        var p = active;
        var committee = Path.build_filename (hub.home, "Documents", "Committee");
        var budget = Path.build_filename (committee, "Budget 2027.ods");
        var t = new Transfer ({ "a", "b", "c", "d", "e" }, Path.build_filename (Path.get_dirname (hub.home), "media", "CRIMSON 26.11"), false);
        t.total_bytes = 104857600;
        t.done_bytes = 44040192;
        t.done_items = 1;
        t.started = get_monotonic_time () - (int64) (44040192.0 / (48 * 1048576.0) * 1e6);
        hub.running = t;
        switch (which) {
        case "grid":
            p.set_mode (ViewMode.GRID);
            p.load.begin (budget);
            break;
        case "columns":
            p.set_mode (ViewMode.COLUMNS);
            p.load.begin (budget);
            break;
        case "split":
            toggle_split ();
            tab.panes[1].go (Path.get_dirname (t.dest) + "/CRIMSON 26.11", false);
            p.load.begin (budget);
            break;
        case "trash":
            hub.running = null;
            p.go (TRASH, false);
            break;
        case "search":
            hub.running = null;
            p.search_root = hub.home;
            p.search_query = "minutes";
            p.go (SEARCH, false);
            break;
        case "rename":
            p.load.begin (budget);
            var w = new BatchRenameWindow (this, { Path.build_filename (committee, "Drafts", "IMG_0401.jpg"), Path.build_filename (committee, "Drafts", "IMG_0402.jpg"), Path.build_filename (committee, "Drafts", "IMG_0403.jpg") });
            w.show_sample ();
            w.present ();
            Timeout.add (2300, () => { Crimson.save_screenshot (w, sample_shot); return GLib.Source.REMOVE; });
            break;
        case "connect":
            p.load.begin (budget);
            var c = new ConnectWindow (this, hub.store.servers.data);
            c.present ();
            Timeout.add (2300, () => { Crimson.save_screenshot (c, sample_shot); return GLib.Source.REMOVE; });
            break;
        case "narrow":
            p.load.begin (budget);
            break;
        case "preview":
            p.load.begin (Path.build_filename (committee, "Banner, final.png"));
            Timeout.add (1200, () => {
                var w = new PreviewWindow (this, p);
                w.present ();
                Timeout.add (1100, () => { Crimson.save_screenshot (w, sample_shot); return GLib.Source.REMOVE; });
                return GLib.Source.REMOVE;
            });
            break;
        case "ask":
            hub.running = null;
            p.load.begin (budget);
            Crimson.ask.begin (this, "Delete “Budget 2027.ods” for good?", "This can't be undone.", { "Cancel", "Delete" }, 0, 1, true);
            Timeout.add (2300, () => { if (Crimson.last_ask != null) Crimson.save_screenshot (Crimson.last_ask, sample_shot); return GLib.Source.REMOVE; });
            break;
        default:
            p.load.begin (budget);
            new_tab (Path.build_filename (hub.home, "Downloads"));
            switch_to (tabs[0]);
            break;
        }
        refresh_status ();
    }

    public string? sample_shot;
}

/// Deletes a folder and everything in it, at once (the samples' old one).
private void remove_all (string path) {
    if (FileUtils.test (path, FileTest.IS_DIR) && !FileUtils.test (path, FileTest.IS_SYMLINK)) {
        try {
            var d = Dir.open (path);
            string? n;
            while ((n = d.read_name ()) != null) remove_all (Path.build_filename (path, n));
        } catch (Error e) { }
        DirUtils.remove (path);
    } else FileUtils.remove (path);
}

/// Makes the samples' home: the committee's folders and files, a stick, a Trash, stars, tags, the Shelf and earlier
/// versions.
public string make_sample (string root) {
    remove_all (root);
    var home = Path.build_filename (root, "home");
    var now = new DateTime.now_local ();
    var today = new DateTime.local (now.get_year (), now.get_month (), now.get_day_of_month (), 0, 0, 0);
    string[,] files = {
        { "Documents/Committee/Drafts/Speech draft.odt", "1", "-0.4" },
        { "Documents/Committee/Drafts/Leaflet text.odt", "1", "-1.2" },
        { "Documents/Committee/Drafts/IMG_0401.jpg", "p", "-3" },
        { "Documents/Committee/Drafts/IMG_0402.jpg", "p", "-3" },
        { "Documents/Committee/Drafts/IMG_0403.jpg", "p", "-3" },
        { "Documents/Committee/Drafts/Agenda.md", "t", "-0.4" },
        { "Documents/Committee/Photos from the march/March 01.jpg", "p", "-5" },
        { "Documents/Committee/Photos from the march/March 02.jpg", "p", "-5" },
        { "Documents/Committee/Budget 2027.ods", "84", "10.68" },
        { "Documents/Committee/Minutes 26 November.odt", "31", "-7" },
        { "Documents/Committee/Banner, final.png", "p", "-8" },
        { "Documents/Committee/Meeting recording.ogg", "5800", "-7" },
        { "Documents/Committee/Old minutes 2025.tar.gz", "1200", "-323" },
        { "Documents/Letters/To the council.odt", "12", "-20" },
        { "Documents/Reading group/Notes.txt", "t", "-12" },
        { "Documents/Tenancy.pdf", "220", "-40" },
        { "Downloads/Leaflet print proof.pdf", "910", "-0.1" },
        { "Downloads/Rally map.png", "p", "-0.2" },
        { "Downloads/Contacts.csv", "4", "-0.3" },
        { "Pictures/Banner artwork/Banner.svg", "8", "-9" },
        { "Pictures/Camera/IMG_0412.jpg", "p", "-2" },
        { "Music/Songs of the movement.flac", "300", "-60" },
        { "Videos/Rally 2026.mp4", "900", "-30" },
        { "Desktop/Todo.txt", "t", "-1" },
        { "../media/CRIMSON 26.11/Leaflets/Leaflet A5.pdf", "300", "-2" },
        { "../media/CRIMSON 26.11/Budget 2027.ods", "84", "-1" },
        { "../media/CRIMSON 26.11/Minutes 26 November.odt", "31", "-7" },
        { "../server/shared/Minutes archive.odt", "40", "-90" }
    };
    double hue = 0.0;
    for (int i = 0; i < files.length[0]; i++) {
        var path = Path.build_filename (home, files[i, 0]);
        DirUtils.create_with_parents (Path.get_dirname (path), 0755);
        var what = files[i, 1];
        try {
            if (what == "p") { sample_picture (480, 320, hue).save (path, path.has_suffix (".png") ? "png" : "jpeg"); hue += 0.13; }
            else if (what == "t") FileUtils.set_contents (path, "# Committee meeting, Thursday\n\n1. Minutes of the last meeting\n2. The budget for 2027\n3. The march: what went well\n4. Leaflets for the new estate\n5. Any other business\n");
            else {
                var data = new uint8[int.parse (what) * 1024];
                for (int k = 0; k < data.length; k++) data[k] = (uint8) (k * 31 + i);
                FileUtils.set_data (path, data);
            }
        } catch (Error e) { }
        double days = double.parse (files[i, 2]);
        int64 when = days >= 0 ? today.to_unix () + (int64) (days * 3600) : today.to_unix () + (int64) (days * 86400) + 12 * 3600;
        if (days < 0 && days > -1) when = now.to_unix () + (int64) (days * 86400);
        try { File.new_for_path (path).set_attribute_uint64 (FileAttribute.TIME_MODIFIED, when, FileQueryInfoFlags.NONE); } catch (Error e) { }
    }
    foreach (var d in new string[] { "Documents/Committee/Drafts", "Documents/Committee/Photos from the march" }) {
        try { File.new_for_path (Path.build_filename (home, d)).set_attribute_uint64 (FileAttribute.TIME_MODIFIED, today.to_unix () + 9 * 3600 + 12 * 60, FileQueryInfoFlags.NONE); } catch (Error e) { }
    }
    // a Trash of its own
    var trash = Path.build_filename (root, "Trash");
    DirUtils.create_with_parents (Path.build_filename (trash, "files"), 0700);
    DirUtils.create_with_parents (Path.build_filename (trash, "info"), 0700);
    string[] gone = { "Old leaflet.odt", "Draft speech v1.odt", "Blurry photo.jpg", "Flyer (copy).pdf" };
    for (int i = 0; i < gone.length; i++) {
        try {
            if (gone[i].has_suffix (".jpg")) sample_picture (300, 200, 0.4).save (Path.build_filename (trash, "files", gone[i]), "jpeg");
            else FileUtils.set_contents (Path.build_filename (trash, "files", gone[i]), "old");
            var date = now.add_days (-i - 1).format ("%Y-%m-%dT%H:%M:%S");
            FileUtils.set_contents (Path.build_filename (trash, "info", gone[i] + ".trashinfo"),
                "[Trash Info]\nPath=%s\nDeletionDate=%s\n".printf (Uri.escape_string (Path.build_filename (home, i == 2 ? "Pictures/Camera" : "Documents/Committee", gone[i]), "/"), date));
        } catch (Error e) { }
    }
    return home;
}

}

int main (string[] args) {
    string? sample = null;
    string? shot = null;
    bool light = false;
    string[] paths = {};
    for (int i = 1; i < args.length; i++) {
        if (args[i] == "--light") light = true;
        else if (args[i] == "--sample") sample = i + 1 < args.length && !args[i + 1].has_prefix ("-") ? args[++i] : "list";
        else if (args[i] == "--screenshot" && i + 1 < args.length) shot = args[++i];
        else if (!args[i].has_prefix ("--")) {
            var f = File.new_for_commandline_arg (args[i]);
            if (f.get_path () != null) paths += f.get_path ();
            // the desktop's Trash icon: trash:/// opens the Trash
            else if (f.get_uri_scheme () == "trash") paths += "trash:///";
        }
    }
    bool is_sample = sample != null || shot != null;
    if (is_sample && sample == null) sample = "list";
    var app = new Gtk.Application ("org.redstaros.Files", is_sample ? ApplicationFlags.NON_UNIQUE : ApplicationFlags.HANDLES_OPEN);
    Hub? hub = null;
    app.startup.connect (() => {
        string[,] accels = {
            { "win.new-tab", "<Control>t" }, { "win.close-tab", "<Control>w" }, { "win.new-window", "<Control>n" },
            { "win.location", "<Control>l" }, { "win.find", "<Control>f" }, { "win.details", "F9" }, { "win.show-hidden", "<Control>h" },
            { "win.split", "F3" }, { "win.back", "<Alt>Left" }, { "win.forward", "<Alt>Right" }, { "win.up", "<Alt>Up" },
            { "win.next-tab", "<Control>Page_Down" }, { "win.prev-tab", "<Control>Page_Up" }, { "win.new-folder", "<Control><Shift>n" },
            { "win.terminal", "F4" }, { "win.shortcuts", "F1" }, { "win.reload", "<Control>r" }
        };
        for (int i = 0; i < accels.length[0]; i++) app.set_accels_for_action (accels[i, 0], { accels[i, 1] });
        app.set_accels_for_action ("win.view::list", { "<Control>1" });
        app.set_accels_for_action ("win.view::grid", { "<Control>2" });
        app.set_accels_for_action ("win.view::columns", { "<Control>3" });
    });
    Utility.FilesWindow? first = null;
    Utility.MakeWindow make = (start) => {
        if (light) Crimson.Theme.apply_mode (Crimson.Mode.LIGHT); else Crimson.Theme.apply ();
        if (hub == null) {
            if (is_sample) {
                var root = Path.build_filename (Environment.get_tmp_dir (), "crimson-files-sample-%s".printf (Environment.get_user_name ()));
                var home = Utility.make_sample (root);
                Utility.trash_override = Path.build_filename (root, "Trash");
                hub = new Utility.Hub (true, home, Path.build_filename (root, "files.json"));
                var c = Path.build_filename (home, "Documents", "Committee");
                hub.pins.add (c);
                hub.pins.add (Path.build_filename (home, "Pictures", "Banner artwork"));
                hub.store.tag (Path.build_filename (c, "Budget 2027.ods"), "Committee", true);
                hub.store.tag (Path.build_filename (c, "Minutes 26 November.odt"), "Due Friday", true);
                hub.store.toggle_star (Path.build_filename (c, "Budget 2027.ods"));
                hub.store.shelve ({ Path.build_filename (c, "Drafts", "Speech draft.odt"), Path.build_filename (home, "Pictures", "Banner artwork", "Banner.svg"),
                                    Path.build_filename (home, "Pictures", "Camera", "IMG_0412.jpg") });
                hub.store.servers.add ("sftp://party.example.org/shared");
                hub.store.servers.add ("smb://office.local/committee");
                hub.store.downloads_seen = 1;
                if (sample == "grid") hub.store.view = "grid";
                // two earlier versions of the budget
                var budget = Path.build_filename (c, "Budget 2027.ods");
                try {
                    var dir = Utility.versions_dir (budget);
                    DirUtils.create_with_parents (dir, 0700);
                    var today = new DateTime.now_local ();
                    var t1 = new DateTime.local (today.get_year (), today.get_month (), today.get_day_of_month (), 9, 58, 0).to_unix ();
                    var t2 = today.add_days (-1);
                    var t2u = new DateTime.local (t2.get_year (), t2.get_month (), t2.get_day_of_month (), 17, 20, 0).to_unix ();
                    var bytes = new uint8[80 * 1024];
                    FileUtils.set_data (Path.build_filename (dir, t1.to_string ()), bytes);
                    FileUtils.set_data (Path.build_filename (dir, t2u.to_string ()), new uint8[76 * 1024]);
                } catch (Error e) { }
            } else {
                hub = new Utility.Hub (false, Environment.get_home_dir (), Path.build_filename (Environment.get_user_config_dir (), "redstaros", "files.json"));
            }
        }
        var w = new Utility.FilesWindow (app, hub, is_sample ? Path.build_filename (hub.home, "Documents", "Committee") : start);
        w.sample_shot = shot;
        return w;
    };
    app.activate.connect (() => {
        var existing = app.get_active_window ();
        if (existing != null && !is_sample) { existing.present (); return; }
        var w = make (Environment.get_home_dir ());
        first = w;
        if (sample == "narrow") { w.set_default_size (740, 800); w.maximized = false; }
        w.present ();
        if (is_sample) {
            w.show_sample (sample);
            if (shot != null && sample != "rename" && sample != "connect" && sample != "ask" && sample != "preview")
                Timeout.add (2500, () => { Crimson.save_screenshot (w, shot); app.quit (); return GLib.Source.REMOVE; });
            else if (shot != null) Timeout.add (2800, () => { app.quit (); return GLib.Source.REMOVE; });
        }
    });
    app.open.connect ((files, hint) => {
        var existing = app.get_active_window () as Utility.FilesWindow;
        foreach (var f in files) {
            var p = f.get_path ();
            if (p == null && f.get_uri_scheme () == "trash") {
                if (existing == null) existing = make (Utility.TRASH); else existing.new_tab (Utility.TRASH);
                existing.present ();
                continue;
            }
            if (p == null) continue;
            if (existing == null) {
                existing = make (FileUtils.test (p, FileTest.IS_DIR) ? p : Path.get_dirname (p));
                existing.present ();
                if (!FileUtils.test (p, FileTest.IS_DIR)) existing.active.load.begin (p);
            } else existing.open_path (p);
            existing.present ();
        }
    });
    string[] pass = { args[0] };
    if (!is_sample) foreach (var p in paths) pass += p;
    return app.run (pass);
}

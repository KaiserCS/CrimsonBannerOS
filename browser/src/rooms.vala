// SPDX-License-Identifier: GPL-3.0-or-later
// Rooms: windows whose sign-ins are kept apart. A room has a WebKit session of its own, in folders of its own, so what a site leaves
// there (cookies, storage, the cache) is never sent from another room or from an ordinary window. Each has one window, in its colour.
namespace Online {

public class Rooms : Object {
    public RoomList list;
    /// For the self-test.
    public RoomEditor? editor;
    private unowned App app;
    private string data;
    private string cache;
    private HashTable<string, WebKit.NetworkSession> sessions = new HashTable<string, WebKit.NetworkSession> (str_hash, str_equal);
    private Gtk.CssProvider glass = new Gtk.CssProvider ();

    public Rooms (App app, string data, string cache) {
        this.app = app;
        this.data = Path.build_filename (data, "redstaros", "online-rooms");
        this.cache = Path.build_filename (cache, "redstaros", "online-rooms");
        list = new RoomList (this.data + ".json");
        list.load ();
        // rooms removed last time
        if (list.gone.length > 0) {
            foreach (unowned string id in list.gone) delete_folders (id);
            list.gone = new GenericArray<string> ();
            save ();
        }
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), glass, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 12);
    }

    private void save () { try { list.save (); } catch (Error e) { printerr ("online: the rooms: %s\n", e.message); } }

    private void delete_folders (string id) {
        if (!RoomList.is_id (id)) return;
        Ext.delete_folder (Path.build_filename (data, id));
        Ext.delete_folder (Path.build_filename (cache, id));
    }

    /// The panes' colours, at the person's opacity.
    public void tint (int opacity) {
        var css = new StringBuilder ();
        foreach (unowned string c in RoomList.COLOURS) {
            int r, g, b;
            RoomList.tint (c, out r, out g, out b);
            css.append_printf ("window.online-window.%s.glass-look:not(.high-contrast) { background-color: %s; }\n", style (c), Crimson.window_glass_colour (r, g, b, opacity));
            css.append_printf ("window .room-colour.%s { background-color: rgb(%d, %d, %d); }\n", style (c), r, g, b);
        }
        glass.load_from_string (css.str);
    }
    public static string style (string colour) { return "room-" + colour.down (); }

    // ── what's kept apart ──

    public WebKit.NetworkSession session (Room r) {
        var s = sessions[r.id];
        if (s != null) return s;
        s = app.make_session (Path.build_filename (data, r.id), Path.build_filename (cache, r.id));
        sessions[r.id] = s;
        app.downloads.follow (s);
        return s;
    }

    /// Whose it is; "" for the ordinary windows'.
    public string whose (WebKit.NetworkSession s) {
        foreach (unowned string id in sessions.get_keys ()) if (sessions[id] == s) return id;
        return "";
    }

    public WebKit.NetworkSession? by_id (string id) {
        var r = list.find (id);
        return r != null ? session (r) : null;
    }

    // ── their windows ──

    public BrowserWindow? window (Room r) {
        foreach (var w in app.browsers) if (w.room == r) return w;
        return null;
    }

    /// The room's window, with the tabs it had or with `url`.
    public BrowserWindow open (Room r, string? url = null) {
        var w = window (r);
        if (w == null) {
            w = app.open_window (false, r);
            if (app.store.settings ().restore_session) foreach (unowned string t in r.tabs) w.add_tab (t, w.current == null);
        }
        if (url != null) w.add_tab (url, true);
        if (w.current == null) w.add_tab (START_URL, true);
        w.present ();
        return w;
    }

    /// A page in the room `id`, or in an ordinary window for "".
    public void open_in (string id, string url) {
        var r = id != "" ? list.find (id) : null;
        if (r != null) { open (r, url); return; }
        if (id != "") return;
        var w = app.ordinary_window ();
        w.add_tab (url, true);
        w.present ();
    }

    /// The tabs in each open one, to bring back.
    public void note () {
        bool changed = false;
        foreach (var w in app.browsers) {
            if (w.room == null) continue;
            string[] tabs = {};
            if (app.store.settings ().restore_session) for (int i = 0; i < w.tabs.get_n_pages (); i++) {
                var at = ((Tab) w.tabs.get_nth_page (i)).to_reopen ();
                if (at != "") tabs += at;
            }
            if (string.joinv ("\n", tabs) == string.joinv ("\n", w.room.tabs)) continue;
            w.room.tabs = tabs;
            changed = true;
        }
        if (changed) save ();
    }

    /// "Rooms" in the menu.
    public Menu menu (BrowserWindow w) {
        var m = new Menu ();
        var there = new Menu ();
        foreach (var r in list.all) {
            var it = new MenuItem (r.name.replace ("_", "__"), null);
            it.set_action_and_target_value ("win.room", new Variant.string (r.id));
            there.append_item (it);
        }
        m.append_section (null, there);
        var more = new Menu ();
        more.append ("Make a Room…", "win.new-room");
        if (w.room != null) {
            more.append ("Change This Room…", "win.edit-room");
            more.append ("Remove This Room…", "win.remove-room");
        }
        m.append_section (null, more);
        return m;
    }

    /// The right-click menu: a link, or the page itself, in another room.
    public void add_menu (Tab t, BrowserWindow w, WebKit.ContextMenu menu, WebKit.HitTestResult hit) {
        if (w.private_window || list.all.length == 0) return;
        bool link = hit.context_is_link ();
        if (!link && (hit.context_is_image () || hit.context_is_media () || hit.context_is_editable () || hit.context_is_selection ())) return;
        var to = link ? hit.link_uri : t.address ();
        if (!to.has_prefix ("http://") && !to.has_prefix ("https://")) return;
        var items = new List<WebKit.ContextMenuItem> ();
        if (w.room != null) items.append (way ("open-ordinary", "No Room", () => open_in ("", to)));
        foreach (var r in list.all) if (r != w.room) items.append (way ("open-" + r.id, r.name.replace ("_", "__"), () => open (r, to)));
        if (items.length () == 0) return;
        menu.append (new WebKit.ContextMenuItem.separator ());
        menu.append (new WebKit.ContextMenuItem.with_submenu (link ? "Open Link in a Room" : "Open Page in a Room", new WebKit.ContextMenu.with_items (items)));
    }

    private delegate void Go ();
    private static WebKit.ContextMenuItem way (string name, string title, owned Go go) {
        var act = new SimpleAction (name, null);
        act.activate.connect (() => go ());
        return new WebKit.ContextMenuItem.from_gaction (act, title, null);
    }

    // ── making, changing and removing ──

    public void edit (BrowserWindow w, Room? r) { new RoomEditor (app, w, r).present (); }

    internal void changed (Room r) throws Error {
        list.save ();
        var w = window (r);
        if (w != null) w.show_room ();
        app.rebuild_menus ();
    }
    internal Room make (string name, string colour) throws Error {
        var r = list.add (name, colour);
        app.rebuild_menus ();
        return r;
    }

    public async void remove (BrowserWindow w, Room r) {
        if (!app.self_test && (yield Crimson.ask (w, "Remove the room “%s”?".printf (r.name),
            "Its window closes, and you're signed out of every site you signed in to there. Its sign-ins and what sites kept in it are deleted for good. Bookmarks, passwords, history and the Library stay.",
            { "Cancel", "Remove" }, 0, 1, true)) != 1) return;
        try { list.remove (r); } catch (Error e) { yield Crimson.tell (w, "The room wasn't removed", e.message); return; }
        var its = session (r);
        app.hold ();                        // until it's done, even with no window open
        var open = window (r);
        if (open != null) open.close ();
        app.rebuild_menus ();
        yield wipe (its, (WebKit.WebsiteDataTypes) WebKit.WebsiteDataTypes.ALL);
        sessions.remove (r.id);
        // The folders, with nothing in them that means anything now, go at the next start. WebKit is still closing its files:
        // deleting them under it can bring down its network process, and every page's loading with it
        app.release ();
        app.happened ("room removed");
    }

    /// Settings → Crimson Online's clearing goes for the rooms too.
    public async void clear (WebKit.WebsiteDataTypes types) {
        foreach (var r in list.all.copy ((r) => r)) yield wipe (session (r), types);
    }

    private static async void wipe (WebKit.NetworkSession s, WebKit.WebsiteDataTypes types) {
        try { yield s.get_website_data_manager ().clear (types, 0, null); }
        catch (Error e) { printerr ("online: couldn't clear a room: %s\n", e.message); }
    }
}

/// A room's name and colour.
public class RoomEditor : Gtk.Window {
    private unowned App app;
    private Room? room;
    private Gtk.Entry name_box = new Gtk.Entry ();
    private Gtk.ToggleButton[] colours = {};
    private Gtk.Label wrong = Crimson.muted ("");
    private Gtk.Button done;

    public RoomEditor (App app, BrowserWindow over, Room? old) {
        Object (application: app, transient_for: over, modal: true, resizable: false, title: old == null ? "Make a Room" : "Change a Room", default_width: 440);
        this.app = app;
        room = old;
        app.rooms.editor = this;

        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        if (old == null) {
            var what = Crimson.muted ("A room is a window with its own sign-ins. Sign in to a site here, and no other window knows. You can be somebody else on the same site there.");
            what.wrap = true;
            what.max_width_chars = 46;
            what.xalign = 0;
            page.append (what);
        }
        name_box.text = old != null ? old.name : "";
        name_box.max_length = RoomList.NAME;
        name_box.placeholder_text = "Work, for example";
        name_box.activates_default = true;
        name_box.changed.connect (check);
        page.append (field (name_box, "Name"));

        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        row.homogeneous = true;
        var now = old != null ? old.colour : app.rooms.list.free_colour ();
        foreach (unowned string c in RoomList.COLOURS) {
            var b = new Gtk.ToggleButton ();
            var both = new Gtk.Box (Gtk.Orientation.VERTICAL, 5);
            var spot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            spot.add_css_class ("room-colour");
            spot.add_css_class (Rooms.style (c));
            both.append (spot);
            both.append (new Gtk.Label (c));
            Crimson.key_round (b, both, 10);
            b.add_css_class ("room-key");
            b.add_css_class ("quiet");
            b.update_property (Gtk.AccessibleProperty.LABEL, c, -1);
            if (colours.length > 0) b.group = colours[0];
            b.active = c == now;
            colours += b;
            row.append (b);
        }
        page.append (field (row, "Colour of its glass"));
        wrong.xalign = 0;
        wrong.accessible_role = Gtk.AccessibleRole.ALERT;
        page.append (wrong);

        var cancel = Crimson.pill ("Cancel");
        cancel.clicked.connect (close);
        done = Crimson.pill (old == null ? "Make It" : "Save", true);
        done.clicked.connect (() => keep ());
        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        foot.halign = Gtk.Align.END;
        foot.append (cancel);
        foot.append (done);
        var all = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        all.margin_start = all.margin_end = 18;
        all.margin_top = all.margin_bottom = 16;
        all.append (page);
        all.append (foot);
        add_css_class ("passwords");
        child = Crimson.glass_page (this, all, null, foot);
        default_widget = done;
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if (k != Gdk.Key.Escape) return false;
            close ();
            return true;
        });
        ((Gtk.Widget) this).add_controller (keys);
        check ();
        name_box.grab_focus ();
    }

    private static Gtk.Box field (Gtk.Widget w, string name) {
        var l = new Gtk.Label (name);
        l.xalign = 0;
        l.mnemonic_widget = w;
        w.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        b.append (l);
        b.append (w);
        return b;
    }

    private void check () {
        var name = RoomList.name_from (name_box.text);
        bool twice = app.rooms.list.has_name (name, room), full = room == null && app.rooms.list.all.length >= RoomList.MOST;
        wrong.label = full ? "There are %d rooms already. Remove one first.".printf (RoomList.MOST) : twice ? "There's a room with that name." : "";
        wrong.visible = wrong.label != "";
        done.sensitive = name != "" && !twice && !full;
    }

    /// For the self-test too.
    public Room? keep (string? name = null) {
        if (name != null) name_box.text = name;
        if (!done.sensitive) return null;
        var called = RoomList.name_from (name_box.text);
        string colour = "";
        for (int i = 0; i < colours.length; i++) if (colours[i].active) colour = RoomList.COLOURS[i];
        bool fresh = room == null;
        try {
            if (fresh) room = app.rooms.make (called, colour);
            else {
                room.name = called;
                room.colour = colour;
                app.rooms.changed (room);
            }
        } catch (Error e) { Crimson.tell.begin (this, "The room wasn't saved", e.message); return null; }
        var r = room;
        close ();
        if (fresh) app.rooms.open (r);
        return r;
    }
}

}

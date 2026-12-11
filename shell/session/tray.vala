// SPDX-License-Identifier: GPL-3.0-or-later
// The system tray's D-Bus side, as the C# shell's StatusNotifier.cs: Discord, Steam, Telegram, Qt programs and
// update notifiers register their icons (freedesktop StatusNotifierItem, as KDE defined it) with a "watcher", and
// the desktop's tray (a "host") shows them, with their menus over DBusMenu. Crimson Banner is the watcher when no
// one else is (its own session), and otherwise joins the running one (on KDE) as one more host. Specs:
// freedesktop.org StatusNotifierItem, KDE's org.kde.StatusNotifierWatcher, Canonical's com.canonical.dbusmenu.
namespace Session {

/// An icon as pixels: ARGB32 in network byte order (A, R, G, B per pixel), as StatusNotifierItem sends it.
public class TrayPixmap : Object {
    public int width;
    public int height;
    public Bytes argb;

    public TrayPixmap (int width, int height, Bytes argb) {
        this.width = width;
        this.height = height;
        this.argb = argb;
    }
}

/// An icon another program put in the tray.
public class TrayItem : Object {
    /// As the watcher lists it: bus name and object path, "org.kde.StatusNotifierItem-12-1/StatusNotifierItem".
    public string key = "";
    public string service = "";
    public string path = "/StatusNotifierItem";
    /// The program's unique bus name (":1.42").
    public string owner = "";

    public string id = "";
    public string title = "";
    /// Passive (hidden), Active or NeedsAttention.
    public string status = "Active";
    public string icon_name = "";
    public string attention_icon_name = "";
    public string icon_theme_path = "";
    public TrayPixmap? pixmap = null;
    public TrayPixmap? attention_pixmap = null;
    public string tooltip_title = "";
    public string tooltip_text = "";
    public string menu_path = "";
    /// The program only has a menu: a left click opens it too (libappindicator programs such as Steam).
    public bool item_is_menu = false;

    public bool needs_attention { get { return status == "NeedsAttention"; } }
    public bool hidden { get { return status == "Passive"; } }

    /// What the tooltip says: the program's tooltip, else its title, else its id.
    public string tooltip () {
        var t = tooltip_title != "" ? tooltip_title : title != "" ? title : id;
        return tooltip_text != "" ? t + "\n" + tooltip_text : t;
    }

    /// The icon to show now: its name and its pixels (the attention ones while it asks for attention).
    public string shown_name () {
        return needs_attention && attention_icon_name != "" ? attention_icon_name : icon_name;
    }

    public TrayPixmap? shown_pixmap () {
        return needs_attention && attention_pixmap != null ? attention_pixmap : pixmap;
    }
}

/// One entry of a program's tray menu (DBusMenu). The label keeps its mnemonic underscores, as GTK's menus take.
public class TrayMenuItem : Object {
    public int id;
    public string label = "";
    public bool enabled = true;
    public bool separator = false;
    /// "checkmark" or "radio" with checked, else "".
    public string toggle = "";
    public bool checked = false;
    public GenericArray<TrayMenuItem> children = new GenericArray<TrayMenuItem> ();
}

/// The watcher's object, which Crimson Banner serves when it is the watcher.
[DBus (name = "org.kde.StatusNotifierWatcher")]
public class TrayWatcher : Object {
    private unowned Tray tray;

    public string[] registered_status_notifier_items { owned get { return tray.registered (); } }
    public bool is_status_notifier_host_registered { get { return true; } }
    public int protocol_version { get { return 0; } }

    public signal void status_notifier_item_registered (string service);
    public signal void status_notifier_item_unregistered (string service);
    public signal void status_notifier_host_registered ();
    public signal void status_notifier_host_unregistered ();

    internal TrayWatcher (Tray tray) { this.tray = tray; }

    public void register_status_notifier_item (string service, BusName sender) throws DBusError, IOError {
        if (!tray.register (service, sender)) throw new DBusError.INVALID_ARGS ("no service");
    }

    public void register_status_notifier_host (string service) throws DBusError, IOError {
        status_notifier_host_registered ();
    }
}

public class Tray : Object {
    public const string WATCHER_NAME = "org.kde.StatusNotifierWatcher";
    public const string WATCHER_PATH = "/StatusNotifierWatcher";
    public const string WATCHER_IFACE = "org.kde.StatusNotifierWatcher";
    public const string ITEM_IFACE = "org.kde.StatusNotifierItem";
    public const string MENU_IFACE = "com.canonical.dbusmenu";
    private const string PROPS = "org.freedesktop.DBus.Properties";

    private DBusConnection? bus = null;
    private TrayWatcher? watcher = null;
    private HashTable<string, TrayItem> items = new HashTable<string, TrayItem> (str_hash, str_equal);
    private GenericArray<string> listed = new GenericArray<string> ();   // the watcher's RegisteredStatusNotifierItems
    private bool joined = false;

    /// True when Crimson Banner is the watcher; false when it joined another desktop's.
    public bool is_watcher { get; private set; default = false; }

    /// An icon came or changed (show it again), or went.
    public signal void changed (TrayItem item);
    public signal void removed (string key);

    public async void start () {
        try { bus = yield Bus.get (BusType.SESSION); }
        catch (Error e) { message ("tray: other programs' icons unavailable: %s", e.message); return; }
        bus.signal_subscribe ("org.freedesktop.DBus", "org.freedesktop.DBus", "NameOwnerChanged", "/org/freedesktop/DBus",
                              null, DBusSignalFlags.NONE, owner_changed);
        bus.signal_subscribe (null, ITEM_IFACE, null, null, null, DBusSignalFlags.NONE, item_signal);
        bus.signal_subscribe (null, WATCHER_IFACE, null, WATCHER_PATH, null, DBusSignalFlags.NONE, watcher_signal);
        Bus.own_name_on_connection (bus, host_name (), BusNameOwnerFlags.NONE, null, null);
        watcher = new TrayWatcher (this);
        try { bus.register_object (WATCHER_PATH, watcher); }
        catch (IOError e) { warning ("tray: %s", e.message); }
        Bus.own_name_on_connection (bus, WATCHER_NAME, BusNameOwnerFlags.NONE, () => {
            is_watcher = true;
            watcher.status_notifier_host_registered ();
            message ("tray: showing other programs' icons (Crimson Banner is the watcher)");
        }, () => {
            if (!is_watcher && !joined) join.begin ();
        });
    }

    /// org.kde.StatusNotifierHost-PID-1, as the spec asks hosts to name themselves.
    private string host_name () { return "org.kde.StatusNotifierHost-%d-1".printf ((int) Posix.getpid ()); }

    /// On another desktop's watcher (KDE): show what it has, and hear of what comes.
    private async void join () {
        joined = true;
        try {
            yield bus.call (WATCHER_NAME, WATCHER_PATH, WATCHER_IFACE, "RegisterStatusNotifierHost",
                            new Variant ("(s)", host_name ()), null, DBusCallFlags.NONE, 5000);
            var r = yield bus.call (WATCHER_NAME, WATCHER_PATH, PROPS, "Get",
                                    new Variant ("(ss)", WATCHER_IFACE, "RegisteredStatusNotifierItems"),
                                    new VariantType ("(v)"), DBusCallFlags.NONE, 5000);
            var list = r.get_child_value (0).get_variant ();
            if (list.is_of_type (VariantType.STRING_ARRAY))
                foreach (var k in list.get_strv ()) add.begin (k, null);
            message ("tray: showing other programs' icons (joined the running watcher)");
        } catch (Error e) {
            message ("tray: the running watcher refused us: %s", e.message);
        }
    }

    public string[] registered () { return listed.data; }

    /// "service" and "path" from what a program registered: a bus name ("…-12-1", maybe with a path after it), or
    /// only an object path ("/org/ayatana/NotificationItem/steam"), which belongs to whoever sent it.
    public static void split (string registered, string? sender, out string service, out string path) {
        if (registered.has_prefix ("/")) { service = sender ?? ""; path = registered; return; }
        int slash = registered.index_of_char ('/');
        service = slash < 0 ? registered : registered.substring (0, slash);
        path = slash < 0 ? "/StatusNotifierItem" : registered.substring (slash);
    }

    /// A program registered an icon with us (as the watcher). False when it named nothing.
    internal bool register (string registered, string sender) {
        string service, path;
        split (registered, sender, out service, out path);
        if (service == "") return false;
        // by object path: the icon belongs to whoever registered it; by name: to whoever owns that name
        add.begin (service + path, registered.has_prefix ("/") ? sender : null);
        return true;
    }

    private async void add (string key, string? owner) {
        string service, path;
        split (key, owner, out service, out path);
        string? who = owner;
        if (who == null) {
            if (service.has_prefix (":")) who = service;
            else {
                try {
                    var r = yield bus.call ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                                            "GetNameOwner", new Variant ("(s)", service), new VariantType ("(s)"),
                                            DBusCallFlags.NONE, 5000);
                    who = r.get_child_value (0).get_string ();
                } catch (Error e) { message ("tray: %s: %s", key, e.message); return; }
            }
        }
        if (who == null || who == "" || items.contains (key)) return;
        var item = new TrayItem ();
        item.key = key;
        item.service = service;
        item.path = path;
        item.owner = who;
        items.insert (key, item);
        if (is_watcher) {
            listed.add (key);
            watcher.status_notifier_item_registered (key);
            watcher.notify_property ("registered-status-notifier-items");
        }
        yield refresh (item);
    }

    private void remove (string key) {
        if (!items.remove (key)) return;
        for (uint i = 0; i < listed.length; i++) if (listed[i] == key) { listed.remove_index (i); break; }
        if (is_watcher) {
            watcher.status_notifier_item_unregistered (key);
            watcher.notify_property ("registered-status-notifier-items");
        }
        removed (key);
    }

    /// Reads an icon's properties again (after it said they changed).
    public async void refresh (TrayItem item) {
        Variant r;
        try {
            r = yield bus.call (item.owner, item.path, PROPS, "GetAll", new Variant ("(s)", ITEM_IFACE),
                                new VariantType ("(a{sv})"), DBusCallFlags.NONE, 5000);
        } catch (Error e) {
            message ("tray: %s: %s", item.key, e.message);
            if (e is DBusError.SERVICE_UNKNOWN || e is DBusError.UNKNOWN_OBJECT || e is DBusError.NAME_HAS_NO_OWNER)
                remove (item.key);
            return;
        }
        if (!items.contains (item.key)) return;
        apply (item, r.get_child_value (0));
        changed (item);
    }

    private static string text_of (Variant props, string name) {
        var v = props.lookup_value (name, null);
        if (v == null) return "";
        if (v.is_of_type (VariantType.STRING) || v.is_of_type (VariantType.OBJECT_PATH)) return v.get_string ();
        return "";
    }

    /// Copies StatusNotifierItem properties (a{sv}) onto an item.
    public static void apply (TrayItem item, Variant props) {
        item.id = text_of (props, "Id");
        item.title = text_of (props, "Title");
        var st = text_of (props, "Status");
        item.status = st != "" ? st : "Active";
        item.icon_name = text_of (props, "IconName");
        item.attention_icon_name = text_of (props, "AttentionIconName");
        item.icon_theme_path = text_of (props, "IconThemePath");
        var menu = text_of (props, "Menu");
        item.menu_path = menu == "/NO_DBUSMENU" || menu == "/" ? "" : menu;
        var im = props.lookup_value ("ItemIsMenu", VariantType.BOOLEAN);
        item.item_is_menu = im != null && im.get_boolean ();
        var px = props.lookup_value ("IconPixmap", null);
        item.pixmap = px != null ? best_pixmap (px) : null;
        var apx = props.lookup_value ("AttentionIconPixmap", null);
        item.attention_pixmap = apx != null ? best_pixmap (apx) : null;
        item.tooltip_title = item.tooltip_text = "";
        // ToolTip (sa(iiay)ss): icon name, icon pixmaps, title, text (which may have a little HTML)
        var tt = props.lookup_value ("ToolTip", null);
        if (tt != null && tt.is_of_type (new VariantType ("(sa(iiay)ss)"))) {
            item.tooltip_title = plain_text (tt.get_child_value (2).get_string ());
            item.tooltip_text = plain_text (tt.get_child_value (3).get_string ());
        }
    }

    /// The pixmap (a(iiay)) closest to tray size: the smallest at least want wide, else the biggest.
    public static TrayPixmap? best_pixmap (Variant value, int want = 22) {
        if (!value.is_of_type (new VariantType ("a(iiay)"))) return null;
        TrayPixmap? best = null, biggest = null;
        for (size_t i = 0; i < value.n_children (); i++) {
            var c = value.get_child_value (i);
            int w = c.get_child_value (0).get_int32 (), h = c.get_child_value (1).get_int32 ();
            var data = c.get_child_value (2).get_data_as_bytes ();
            if (w <= 0 || h <= 0 || data.get_size () < (size_t) w * h * 4) continue;
            var p = new TrayPixmap (w, h, data);
            if (w >= want && (best == null || w < best.width)) best = p;
            if (biggest == null || w > biggest.width) biggest = p;
        }
        return best ?? biggest;
    }

    /// A tooltip's little HTML as plain text.
    public static string plain_text (string s) {
        var t = s.replace ("<br>", "\n").replace ("<br/>", "\n").replace ("<br />", "\n");
        try { t = new Regex ("<[^>]+>").replace (t, -1, 0, ""); } catch (RegexError e) { }
        t = t.replace ("&lt;", "<").replace ("&gt;", ">").replace ("&quot;", "\"").replace ("&#39;", "'")
             .replace ("&apos;", "'").replace ("&nbsp;", " ").replace ("&amp;", "&");
        return t.strip ();
    }

    /// "_Quit" → "Quit"; "__" is a literal underscore.
    public static string mnemonic (string label) {
        return label.replace ("__", "\x01").replace ("_", "").replace ("\x01", "_");
    }

    private void owner_changed (DBusConnection c, string? sender, string path, string iface, string signal, Variant args) {
        // a program left the bus: its icons go
        string name, old, now;
        args.get ("(sss)", out name, out old, out now);
        if (now != "") return;
        var gone = new GenericArray<string> ();
        items.foreach ((k, i) => { if (i.owner == name || i.service == name) gone.add (k); });
        foreach (var k in gone) remove (k);
    }

    private void item_signal (DBusConnection c, string? sender, string path, string iface, string signal, Variant args) {
        if (!(signal in new string[] { "NewIcon", "NewAttentionIcon", "NewOverlayIcon", "NewTitle", "NewToolTip",
                                       "NewStatus", "NewMenu", "NewIconThemePath" })) return;
        var hit = new GenericArray<TrayItem> ();
        items.foreach ((k, i) => { if (i.owner == sender && i.path == path) hit.add (i); });
        foreach (var i in hit) refresh.begin (i);
    }

    private void watcher_signal (DBusConnection c, string? sender, string path, string iface, string signal, Variant args) {
        if (is_watcher || !joined || !args.is_of_type (new VariantType ("(s)"))) return;
        var k = args.get_child_value (0).get_string ();
        if (signal == "StatusNotifierItemRegistered") add.begin (k, null);
        else if (signal == "StatusNotifierItemUnregistered") remove (k);
    }

    // ── what clicks do ──

    /// Left click (Activate). False when the program has no such action (it then wants its menu).
    public async bool activate (TrayItem item, int x = 0, int y = 0) {
        try {
            yield bus.call (item.owner, item.path, ITEM_IFACE, "Activate", new Variant ("(ii)", x, y), null,
                            DBusCallFlags.NONE, 5000);
            return true;
        } catch (Error e) {
            return !(e is DBusError.UNKNOWN_METHOD);
        }
    }

    private void quiet (TrayItem item, string method, Variant args) {
        bus.call.begin (item.owner, item.path, ITEM_IFACE, method, args, null, DBusCallFlags.NONE, 5000, null, (o, r) => {
            try { bus.call.end (r); } catch (Error e) { }
        });
    }

    public void secondary_activate (TrayItem item) { quiet (item, "SecondaryActivate", new Variant ("(ii)", 0, 0)); }

    /// Right click on a program without a DBusMenu: it shows its own menu.
    public void context_menu (TrayItem item) { quiet (item, "ContextMenu", new Variant ("(ii)", 0, 0)); }

    public void scroll (TrayItem item, int delta, bool horizontal = false) {
        quiet (item, "Scroll", new Variant ("(is)", delta, horizontal ? "horizontal" : "vertical"));
    }

    // ── menus (DBusMenu) ──

    /// The program's menu as it is now, or null without one.
    public async GenericArray<TrayMenuItem>? menu (TrayItem item) {
        if (item.menu_path == "") return null;
        try {
            yield bus.call (item.owner, item.menu_path, MENU_IFACE, "AboutToShow", new Variant ("(i)", 0), null,
                            DBusCallFlags.NONE, 1000);
        } catch (Error e) { }                                   // optional
        try {
            var r = yield bus.call (item.owner, item.menu_path, MENU_IFACE, "GetLayout",
                                    new Variant.tuple ({ new Variant.int32 (0), new Variant.int32 (-1), new Variant.strv ({}) }), null, DBusCallFlags.NONE, 5000);
            if (r.n_children () < 2) return null;
            return parse_layout (r.get_child_value (1)).children;
        } catch (Error e) {
            message ("tray: %s menu: %s", item.key, e.message);
            return null;
        }
    }

    private static Variant? prop (Variant props, string name) {
        var v = props.lookup_value (name, null);
        return v != null && v.is_of_type (VariantType.VARIANT) ? v.get_variant () : v;
    }

    /// A GetLayout node, (ia{sv}av): id, properties, children (each a variant holding a node).
    public static TrayMenuItem parse_layout (Variant node) {
        var m = new TrayMenuItem ();
        if (!node.is_of_type (new VariantType ("(ia{sv}av)"))) return m;
        m.id = node.get_child_value (0).get_int32 ();
        var props = node.get_child_value (1);
        var vis = prop (props, "visible");
        bool visible = vis == null || !vis.is_of_type (VariantType.BOOLEAN) || vis.get_boolean ();
        var label = prop (props, "label");
        m.label = visible && label != null && label.is_of_type (VariantType.STRING) ? label.get_string () : "";
        var en = prop (props, "enabled");
        m.enabled = en == null || !en.is_of_type (VariantType.BOOLEAN) || en.get_boolean ();
        var type = prop (props, "type");
        m.separator = visible && type != null && type.is_of_type (VariantType.STRING) && type.get_string () == "separator";
        var tg = prop (props, "toggle-type");
        m.toggle = tg != null && tg.is_of_type (VariantType.STRING) ? tg.get_string () : "";
        var ts = prop (props, "toggle-state");
        m.checked = ts != null && ts.is_of_type (VariantType.INT32) && ts.get_int32 () == 1;
        if (!visible) return m;
        var kids = node.get_child_value (2);
        for (size_t i = 0; i < kids.n_children (); i++) {
            var k = kids.get_child_value (i);
            if (k.is_of_type (VariantType.VARIANT)) k = k.get_variant ();
            var c = parse_layout (k);
            if (c.label != "" || c.separator || c.children.length > 0) m.children.add (c);
        }
        return m;
    }

    /// A menu entry was clicked.
    public void menu_clicked (TrayItem item, int id) {
        bus.call.begin (item.owner, item.menu_path, MENU_IFACE, "Event",
                        new Variant ("(isvu)", id, "clicked", new Variant.int32 (0), (uint32) (get_real_time () / 1000)),
                        null, DBusCallFlags.NONE, 5000, null, (o, r) => {
            try { bus.call.end (r); } catch (Error e) { }
        });
    }
}

}

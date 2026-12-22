// SPDX-License-Identifier: GPL-3.0-or-later
// The taskbar's tray: other programs' icons (Discord, Steam, Telegram…; session/tray.vala), beside the status
// button, as the C# shell's taskbar showed them. A left click activates the program (or opens its menu, for one that
// has only a menu), a right click opens its menu, a middle click is its second action and the wheel scrolls it.
namespace Shell {

public class TrayIcons : Gtk.Box {
    /// Where the icons' menus open: away from the screen's edge the taskbar is on.
    public Gtk.PositionType menu_side = Gtk.PositionType.TOP;
    private const int SIZE = 18;
    private Session.Tray tray = new Session.Tray ();
    private HashTable<string, Gtk.Button> buttons = new HashTable<string, Gtk.Button> (str_hash, str_equal);
    private GenericSet<string> paths = new GenericSet<string> (str_hash, str_equal);   // theme paths added

    public TrayIcons () {
        Object (orientation: Gtk.Orientation.HORIZONTAL, spacing: 2);
        add_css_class ("tray");
        valign = Gtk.Align.CENTER;
        visible = false;
        tray.changed.connect (show_item);
        tray.removed.connect (drop);
        tray.start.begin ();
    }

    private void show_item (Session.TrayItem item) {
        var b = buttons.lookup (item.key);
        if (item.hidden) { if (b != null) drop (item.key); return; }
        if (b == null) {
            b = make (item);
            buttons.insert (item.key, b);
            append (b);
        }
        b.tooltip_text = item.tooltip ();
        b.update_property (Gtk.AccessibleProperty.LABEL, item.tooltip () != "" ? item.tooltip () : item.id, -1);
        if (item.needs_attention) b.add_css_class ("attention"); else b.remove_css_class ("attention");
        set_icon ((Gtk.Image) b.child, item);
        visible = true;
    }

    private void drop (string key) {
        var b = buttons.lookup (key);
        if (b == null) return;
        buttons.remove (key);
        remove (b);
        visible = buttons.size () > 0;
    }

    private Gtk.Button make (Session.TrayItem item) {
        var b = new Gtk.Button ();
        b.add_css_class ("flat");
        b.add_css_class ("tray-icon");
        b.valign = Gtk.Align.CENTER;
        var img = new Gtk.Image ();
        img.pixel_size = SIZE;
        b.child = img;
        b.clicked.connect (() => {
            if (item.item_is_menu && item.menu_path != "") { open_menu (b, item); return; }
            tray.activate.begin (item, 0, 0, (o, r) => {
                if (tray.activate.end (r)) return;
                if (item.menu_path != "") open_menu (b, item); else tray.context_menu (item);
            });
        });
        var right = new Gtk.GestureClick ();
        right.button = Gdk.BUTTON_SECONDARY;
        right.pressed.connect (() => {
            right.set_state (Gtk.EventSequenceState.CLAIMED);
            if (item.menu_path != "") open_menu (b, item); else tray.context_menu (item);
        });
        b.add_controller (right);
        on_hold (b, () => { if (item.menu_path != "") open_menu (b, item); else tray.context_menu (item); });
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((key, code, mods) => {
            if (!b.has_focus || !StartMenu.menu_key (key, mods)) return false;
            if (item.menu_path != "") open_menu (b, item); else tray.context_menu (item);
            return true;
        });
        b.add_controller (keys);
        var middle = new Gtk.GestureClick ();
        middle.button = Gdk.BUTTON_MIDDLE;
        middle.pressed.connect (() => { middle.set_state (Gtk.EventSequenceState.CLAIMED); tray.secondary_activate (item); });
        b.add_controller (middle);
        var wheel = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.BOTH_AXES | Gtk.EventControllerScrollFlags.DISCRETE);
        wheel.scroll.connect ((dx, dy) => {
            if (dy != 0) tray.scroll (item, dy < 0 ? 120 : -120);
            else if (dx != 0) tray.scroll (item, dx < 0 ? 120 : -120, true);
            return true;
        });
        b.add_controller (wheel);
        return b;
    }

    /// By name (a file, the program's own folder, the icon themes), else the pixels it sent.
    private void set_icon (Gtk.Image img, Session.TrayItem item) {
        var name = item.shown_name ();
        if (name.has_prefix ("/")) {
            if (FileUtils.test (name, FileTest.EXISTS)) { img.set_from_file (name); return; }
        } else if (name != "") {
            var theme = Gtk.IconTheme.get_for_display (get_display ());
            if (item.icon_theme_path != "" && !paths.contains (item.icon_theme_path)) {
                paths.add (item.icon_theme_path);
                theme.add_search_path (item.icon_theme_path);
            }
            if (theme.has_icon (name)) { img.icon_name = name; return; }
        }
        var px = item.shown_pixmap ();
        if (px != null) {
            img.paintable = new Gdk.MemoryTexture (px.width, px.height, Gdk.MemoryFormat.A8R8G8B8, px.argb, px.width * 4);
            return;
        }
        img.icon_name = "application-x-executable-symbolic";
    }

    // ── the program's menu ──

    private void open_menu (Gtk.Button b, Session.TrayItem item) {
        tray.menu.begin (item, (o, r) => {
            var entries = tray.menu.end (r);
            if (entries == null || entries.length == 0) { tray.context_menu (item); return; }
            var group = new SimpleActionGroup ();
            var model = build (entries, group, item);
            b.insert_action_group ("tray", group);
            var pop = new Gtk.PopoverMenu.from_model_full (model, Gtk.PopoverMenuFlags.NESTED);
            pop.has_arrow = false;
            pop.position = menu_side;
            pop.set_parent (b);
            pop.closed.connect (() => Idle.add (() => { pop.unparent (); return Source.REMOVE; }));
            pop.popup ();
        });
    }

    /// DBusMenu entries as a GTK menu: separators start sections, toggles are check items.
    private Menu build (GenericArray<Session.TrayMenuItem> entries, SimpleActionGroup group, Session.TrayItem item) {
        var menu = new Menu ();
        var section = new Menu ();
        foreach (var e in entries) {
            if (e.separator) {
                if (section.get_n_items () > 0) menu.append_section (null, section);
                section = new Menu ();
                continue;
            }
            if (e.children.length > 0) {
                section.append_submenu (e.label, build (e.children, group, item));
                continue;
            }
            var name = "i%d".printf (e.id);
            SimpleAction act;
            if (e.toggle != "") act = new SimpleAction.stateful (name, null, new Variant.boolean (e.checked));
            else act = new SimpleAction (name, null);
            int id = e.id;
            act.activate.connect (() => tray.menu_clicked (item, id));
            act.set_enabled (e.enabled);
            group.add_action (act);
            section.append (e.label, "tray." + name);
        }
        if (section.get_n_items () > 0) menu.append_section (null, section);
        return menu;
    }
}

}

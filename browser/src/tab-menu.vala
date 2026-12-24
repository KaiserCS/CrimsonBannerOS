// SPDX-License-Identifier: GPL-3.0-or-later
// The right-click menu on a tab, in the rack or across the top: what's done to that tab, whichever one is in front.
namespace Online {

public class TabMenu : Object {
    private unowned BrowserWindow win;
    private Gtk.PopoverMenu pop = new Gtk.PopoverMenu.from_model (null);
    private SimpleActionGroup acts = new SimpleActionGroup ();
    private weak Tab? tab;
    public bool up { get { return pop.visible; } }

    private const string[] NAMES = { "reload", "duplicate", "copy", "bookmark", "pin", "mute", "close", "others", "after" };

    /// `on` is a widget of the window that stays, as a tab's own go with it.
    public TabMenu (BrowserWindow win, Gtk.Widget on) {
        this.win = win;
        foreach (unowned string n in NAMES) {
            var a = new SimpleAction (n, null);
            a.activate.connect (chosen);
            acts.add_action (a);
        }
        var to = new SimpleAction ("room", VariantType.STRING);
        to.activate.connect (chosen);
        acts.add_action (to);
        pop.insert_action_group ("tab", acts);
        pop.has_arrow = false;
        pop.halign = Gtk.Align.START;
        pop.position = Gtk.PositionType.BOTTOM;
        pop.set_parent (on);
    }

    public void shut () { pop.unparent (); }

    /// Opens it for `t` at a place on `from`; under it all for the keyboard, with x below 0.
    public void open (Tab t, Gtk.Widget from, double x = -1, double y = -1) {
        tab = t;
        pop.menu_model = model (t);
        Graphene.Point at;
        if (!from.compute_point (pop.get_parent (), { (float) (x < 0 ? 12 : x), (float) (x < 0 ? from.get_height () : y) }, out at)) return;
        pop.set_pointing_to ({ (int) at.x, (int) at.y, 1, 1 });
        pop.popup ();
    }

    public static bool asks (uint key, Gdk.ModifierType mods) {
        return key == Gdk.Key.Menu || key == Gdk.Key.F10 && (mods & Gdk.ModifierType.SHIFT_MASK) != 0;
    }

    private Menu model (Tab t) {
        var at = t.address ();
        bool site = at.has_prefix ("http://") || at.has_prefix ("https://");
        int n = win.tabs.get_n_pages ();
        turn_on ("duplicate", at != "");
        turn_on ("copy", at != "");
        turn_on ("bookmark", at != "");
        turn_on ("pin", at != "");
        turn_on ("others", n > 1);
        turn_on ("after", t.place < n - 1);

        var m = new Menu ();
        var page = new Menu ();
        page.append ("Reload", "tab.reload");
        page.append ("Duplicate", "tab.duplicate");
        page.append (t.view.is_muted ? "Unmute" : "Mute", "tab.mute");
        m.append_section (null, page);
        var keep = new Menu ();
        keep.append ("Copy Address", "tab.copy");
        keep.append (win.app.store.is_bookmarked (at) ? "Remove Bookmark" : "Bookmark", "tab.bookmark");
        keep.append (win.app.store.is_pinned (at) ? "Unpin from Home" : "Pin to Home", "tab.pin");
        var rooms = new Menu ();
        if (site && !win.private_window) {
            if (win.room != null) rooms.append_item (room ("No Room", ""));
            foreach (var r in win.app.rooms.list.all) if (r != win.room) rooms.append_item (room (r.name.replace ("_", "__"), r.id));
        }
        if (rooms.get_n_items () > 0) keep.append_submenu ("Open in a Room", rooms);
        m.append_section (null, keep);
        var close = new Menu ();
        close.append ("Close", "tab.close");
        close.append ("Close the Others", "tab.others");
        close.append (win.app.store.settings ().tabs_on_top ? "Close Those to the Right" : "Close Those Below", "tab.after");
        close.append ("Reopen the Last Closed", "win.reopen-tab");
        m.append_section (null, close);
        return m;
    }

    private void turn_on (string name, bool on) { ((SimpleAction) acts.lookup_action (name)).set_enabled (on); }

    private static MenuItem room (string name, string id) {
        var it = new MenuItem (name, null);
        it.set_action_and_target_value ("tab.room", new Variant.string (id));
        return it;
    }

    private void chosen (SimpleAction a, Variant? which) {
        var t = tab;
        if (t == null || t.gone) return;
        var to = which != null ? which.get_string () : "";
        var name = a.name;
        Idle.add (() => { if (!t.gone) act (t, name, to); return Source.REMOVE; });        // once the menu has gone
    }

    private void act (Tab t, string name, string room) {
        switch (name) {
        case "reload": t.view.reload (); break;
        case "duplicate": win.add_tab_after (t); break;
        case "mute": t.view.is_muted = !t.view.is_muted; break;
        case "copy": win.get_clipboard ().set_text (t.address ()); win.say ("Address copied"); break;
        case "bookmark": win.bookmark_tab (t); break;
        case "pin": win.pin_tab (t); break;
        case "room": win.app.rooms.open_in (room, t.address ()); break;
        case "close": t.shut (); break;
        case "others": win.close_others (t, 0); break;
        case "after": win.close_others (t, t.place + 1); break;
        }
    }

    /// For the self-test: what it says for `t`, and one of them chosen.
    public string in_words (Tab t) {
        var s = new StringBuilder ();
        var m = model (t);
        for (int i = 0; i < m.get_n_items (); i++) {
            var part = m.get_item_link (i, Menu.LINK_SECTION);
            for (int k = 0; k < part.get_n_items (); k++) {
                string label = "", does = "";
                part.get_item_attribute (k, Menu.ATTRIBUTE_LABEL, "s", out label);
                bool on = !part.get_item_attribute (k, Menu.ATTRIBUTE_ACTION, "s", out does) || !does.has_prefix ("tab.") || acts.get_action_enabled (does.substring (4));
                s.append (on ? label : "(" + label + ")").append (k + 1 < part.get_n_items () ? "," : ";");
            }
        }
        return s.str;
    }
    public void put_down () { pop.popdown (); }
    public void choose (Tab t, string name) { tab = t; model (t); acts.activate_action (name, null); }
}
}

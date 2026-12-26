// SPDX-License-Identifier: GPL-3.0-or-later
// The right-click menu over selected words: a search for them, with the search engine the address bar uses. Nothing is sent until
// it's chosen. The words come with the menu from the page's own process (selection.c).
namespace Online {

public class SearchMenu {
    /// `template` is for the self-test, which searches nothing on the network.
    public static void add (Tab t, BrowserWindow w, WebKit.ContextMenu menu, string? template = null) {
        unowned Variant? given = menu.get_user_data ();
        if (given == null || !given.is_of_type (VariantType.STRING)) return;
        unowned Store store = w.app.store;
        var to = search_url (given.get_string (), template ?? store.search_template ());
        if (to == null) return;
        var words = menu_label (string.joinv (" ", /\s+/.split (given.get_string ().strip ())), null, 32);
        // (one it doesn't know is searched with the first)
        unowned string engine = Store.engines ()[0];
        foreach (unowned string name in Store.engines ()) if (name == store.settings ().search_engine) engine = name;
        var act = new SimpleAction ("search-selection", null);
        act.activate.connect (() => { if (!t.gone) w.add_tab_beside (t, to); });
        menu.insert (new WebKit.ContextMenuItem.from_gaction (act, "Search %s for “%s”".printf (engine, words), null), place (menu));
    }

    /// After Copy and what's with it, or at the end.
    private static int place (WebKit.ContextMenu menu) {
        int n = (int) menu.get_n_items (), at = 0;
        while (at < n && menu.get_item_at_position (at).get_stock_action () != WebKit.ContextMenuAction.COPY) at++;
        while (at < n && !menu.get_item_at_position (at).is_separator ()) at++;
        return at;
    }
}
}

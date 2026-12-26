// SPDX-License-Identifier: GPL-3.0-or-later
// The emoji panel (Super+.), what crimson-panels shows for "emoji": a search, the groups, the emoji and, at the foot, the
// name of the one chosen and the skin tones. Typing searches, the arrows go through the emoji and Enter types the
// chosen one into the window that was in use. With Shift the panel stays open for more, and they go in together.
// The pictures are the system's emoji font: Crimson Emoji, our own drawings with Noto's for the rest.

class EmojiPanel : Gtk.Box {
    private const int COLUMNS = 9;
    private const int MOST = 20;             // how many may wait, with Shift

    /// These were picked: they're to be typed, and the panel closed.
    public signal void picked (string text);

    private Emoji.Item[] all = {};
    private Emoji.Recent recent;
    private string group;
    private string waiting = "";
    private int waiting_count;
    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.ToggleButton[] tabs = {};
    private Gtk.Label title = new Gtk.Label ("");
    private Gtk.Button clear = new Gtk.Button.with_label ("Clear");
    private ListStore shown = new ListStore (typeof (Emoji.Item));
    private Gtk.SingleSelection chosen;
    private Gtk.GridView grid;
    private Gtk.Stack stack = new Gtk.Stack ();
    private Gtk.Label nothing = new Gtk.Label ("");
    private Gtk.Label big = new Gtk.Label ("");
    private Gtk.Label name_label = new Gtk.Label ("");

    public EmojiPanel (Gtk.Window window, bool sample) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 10);
        // a sample keeps nothing: its list of recent ones is in a file that isn't there
        recent = new Emoji.Recent (sample ? "/dev/null/emoji" : null);
        try {
            var bytes = resources_lookup_data ("/org/redstaros/emoji/emoji.tsv", ResourceLookupFlags.NONE);
            all = Emoji.parse ((string) Bytes.unref_to_data (bytes));
        } catch (Error e) { warning ("the emoji: %s", e.message); }

        search.placeholder_text = "Search emoji";
        search.update_property (Gtk.AccessibleProperty.LABEL, "Search emoji", -1);
        search.search_delay = 60;
        search.set_key_capture_widget (window);
        search.search_changed.connect (show_list);
        search.stop_search.connect (() => window.close ());
        search.activate.connect (() => { show_list (); pick (chosen.selected, false); });
        var down = new Gtk.EventControllerKey ();
        down.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        down.key_pressed.connect ((val, code, mods) => {
            if (is_enter (val) && (mods & Gdk.ModifierType.SHIFT_MASK) != 0) {
                show_list ();
                pick (chosen.selected, true);
                search.select_region (0, -1);        // the next word typed is another search
                return true;
            }
            if (val != Gdk.Key.Down && val != Gdk.Key.KP_Down || shown.n_items == 0) return false;
            window.set_focus_visible (true);
            return grid.grab_focus ();
        });
        search.add_controller (down);
        append (search);

        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        row.homogeneous = true;
        row.add_css_class ("emoji-groups");
        for (int i = 0; i < Emoji.GROUPS.length; i++) {
            var id = Emoji.GROUPS[i];
            var tab = new Gtk.ToggleButton ();
            tab.icon_name = Emoji.GROUP_ICONS[i];
            tab.add_css_class ("flat");
            tab.tooltip_text = Emoji.GROUP_NAMES[i];
            tab.update_property (Gtk.AccessibleProperty.LABEL, Emoji.GROUP_NAMES[i], -1);
            if (i > 0) tab.group = tabs[0];
            tab.toggled.connect (() => {
                if (!tab.active) return;
                group = id;
                if (search.text != "") search.text = "";
                show_list ();
            });
            tabs += tab;
            row.append (tab);
        }
        append (row);

        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        title.add_css_class ("caption");
        title.xalign = 0;
        title.hexpand = true;
        head.append (title);
        clear.add_css_class ("flat");
        clear.add_css_class ("link-button");
        clear.tooltip_text = "Forget the emoji used lately";
        clear.clicked.connect (() => { recent.clear (); show_list (); search.grab_focus (); });
        head.append (clear);
        append (head);

        chosen = new Gtk.SingleSelection (shown);
        chosen.notify["selected"].connect (show_chosen);
        var factory = new Gtk.SignalListItemFactory ();
        factory.setup.connect ((o) => {
            var label = new Gtk.Label ("");
            label.add_css_class ("emoji");
            ((Gtk.ListItem) o).child = label;
        });
        factory.bind.connect ((o) => {
            var cell = (Gtk.ListItem) o;
            var e = (Emoji.Item) cell.item;
            ((Gtk.Label) cell.child).label = Emoji.toned (e, recent.tone);
            cell.accessible_label = e.name;
        });
        grid = new Gtk.GridView (chosen, factory);
        grid.min_columns = grid.max_columns = COLUMNS;
        grid.single_click_activate = true;
        grid.tab_behavior = Gtk.ListTabBehavior.ITEM;
        grid.update_property (Gtk.AccessibleProperty.LABEL, "Emoji", -1);
        grid.activate.connect ((i) => pick (i, shift_held ()));
        var more = new Gtk.EventControllerKey ();
        more.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        more.key_pressed.connect ((val, code, mods) => {
            if (is_enter (val) && (mods & Gdk.ModifierType.SHIFT_MASK) != 0) { pick (chosen.selected, true); return true; }
            // up from the first row goes back to the search
            if ((val == Gdk.Key.Up || val == Gdk.Key.KP_Up) && chosen.selected < COLUMNS) return search.grab_focus ();
            return false;
        });
        grid.add_controller (more);
        var scroller = new Gtk.ScrolledWindow ();
        scroller.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroller.height_request = 292;
        scroller.child = grid;
        nothing.add_css_class ("caption");
        nothing.wrap = true;
        nothing.justify = Gtk.Justification.CENTER;
        stack.add_named (scroller, "grid");
        stack.add_named (nothing, "nothing");
        append (stack);

        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        foot.add_css_class ("emoji-foot");
        big.add_css_class ("emoji");
        foot.append (big);
        name_label.xalign = 0;
        name_label.hexpand = true;
        name_label.wrap = true;
        name_label.lines = 2;
        name_label.ellipsize = Pango.EllipsizeMode.END;
        name_label.max_width_chars = 10;
        foot.append (name_label);
        var tones = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        tones.valign = Gtk.Align.CENTER;
        Gtk.ToggleButton? first = null;
        for (int i = 0; i < Emoji.TONES.length; i++) {
            int n = i;
            var b = new Gtk.ToggleButton ();
            b.add_css_class ("tone");
            var dot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
            dot.add_css_class ("tone-%d".printf (i));
            dot.halign = dot.valign = Gtk.Align.CENTER;
            b.child = dot;
            b.tooltip_text = Emoji.TONE_NAMES[i];
            b.update_property (Gtk.AccessibleProperty.LABEL, Emoji.TONE_NAMES[i], -1);
            if (first == null) first = b;
            else b.group = first;
            b.active = i == recent.tone;
            b.toggled.connect (() => {
                if (!b.active) return;
                recent.choose_tone (n);
                // the same emoji drawn again: a list that hasn't changed keeps the cells it has
                grid.factory = null;
                grid.factory = factory;
                show_chosen ();
            });
            tones.append (b);
        }
        foot.append (tones);
        append (foot);

        // what was used lately, and the first time our own drawings
        tabs[recent.texts.length > 0 ? 0 : 1].active = true;
    }

    /// The keyboard to the search, once the panel is in its window.
    public override bool grab_focus () { return search.grab_focus (); }

    private static bool is_enter (uint key) { return key == Gdk.Key.Return || key == Gdk.Key.KP_Enter || key == Gdk.Key.ISO_Enter; }

    private bool shift_held () {
        var seat = get_display ().get_default_seat ();
        var keyboard = seat != null ? seat.get_keyboard () : null;
        return keyboard != null && (keyboard.modifier_state & Gdk.ModifierType.SHIFT_MASK) != 0;
    }

    /// The emoji used lately, each with the name it has in the list. They keep the tone they were typed in.
    private Emoji.Item[] used_lately () {
        var by_text = new HashTable<string, Emoji.Item> (str_hash, str_equal);
        foreach (var e in all) {
            by_text[e.text] = e;
            if (e.toned) for (int t = 1; t < Emoji.TONES.length; t++) by_text[Emoji.toned (e, t)] = e;
        }
        Emoji.Item[] list = {};
        foreach (var text in recent.texts) {
            var e = by_text[text];
            if (e != null) list += new Emoji.Item ("recent", text, "", e.name, {});
        }
        return list;
    }

    private void show_list () {
        var typed = search.text.strip ();
        Emoji.Item[] list = {};
        if (typed != "") list = Emoji.search (all, typed);
        else if (group == "recent") list = used_lately ();
        else foreach (var e in all) if (group == "ours" ? e.ours : e.group == group) list += e;
        Object[] items = {};
        foreach (var e in list) items += e;
        shown.splice (0, shown.n_items, items);
        int at = 0;
        for (int i = 0; i < Emoji.GROUPS.length; i++) if (Emoji.GROUPS[i] == group) at = i;
        title.label = typed != "" ? "Found" : Emoji.GROUP_NAMES[at];
        clear.visible = typed == "" && group == "recent" && list.length > 0;
        nothing.label = typed != "" ? "No emoji for “%s”.".printf (typed) : "The emoji you use are kept here, on this computer only.";
        stack.visible_child_name = list.length > 0 ? "grid" : "nothing";
        if (list.length > 0) { chosen.selected = 0; grid.scroll_to (0, Gtk.ListScrollFlags.NONE, null); }
        show_chosen ();
    }

    private void show_chosen () {
        var e = (Emoji.Item?) chosen.selected_item;
        big.visible = waiting == "" && e != null;
        if (waiting != "") { name_label.label = waiting; name_label.add_css_class ("waiting"); }
        else if (e != null) { big.label = Emoji.toned (e, recent.tone); name_label.label = e.name; }
        else name_label.label = "";
        name_label.tooltip_text = waiting != "" ? "Enter types them with the next one" : "Hold Shift to pick several";
    }

    private void pick (uint position, bool more) {
        var e = (Emoji.Item?) shown.get_item (position);
        if (e == null) return;
        var text = Emoji.toned (e, recent.tone);
        recent.used (text);
        waiting += text;
        if (more && ++waiting_count < MOST) { show_chosen (); return; }
        picked (waiting);
    }
}

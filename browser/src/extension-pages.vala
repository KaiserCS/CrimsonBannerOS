// SPDX-License-Identifier: GPL-3.0-or-later
// Where the person meets their extensions: the button in the toolbar, the window that lists what's on this computer, and
// an extension's own settings window.
namespace Online.Ext {

/// Its picture, or the ordinary one.
internal Gtk.Image picture (Extension x, int size) {
    var i = new Gtk.Image.from_icon_name ("application-x-addon-symbolic");
    var file = x.icon_file ();
    if (file != null) try { i.set_from_paintable (Gdk.Texture.from_filename (file)); } catch (Error e) { }
    i.pixel_size = size;
    i.accessible_role = Gtk.AccessibleRole.PRESENTATION;
    return i;
}

private async void said (Gtk.Window? w, Error e) { yield Crimson.tell (w, "That couldn't be saved", e.message); }

/// Asks what it may do, and adds it. True when it was.
internal async bool bring_in (Gtk.Window w, Runner runner, Extension x) {
    if (yield agreed (w, x, runner.catalogue)) { try { runner.add (x); return true; } catch (Error e) { said.begin (w, e); } }
    runner.leave_package (x);
    return false;
}

/// It sees no site until it's let: most people want it on all it's for, so that's asked at once.
internal async void ask_where (Gtk.Window w, Runner runner, Extension x) {
    if (x.manifest.sites ().length == 0) return;
    if ((yield Crimson.ask (w, "%s is added. Where may it work?".printf (x.name),
        "On those sites it can read and change what you see and type, passwords too. If you choose one at a time, allow each from the Extensions button while you're on it.",
        { "One Site at a Time", "Every Site It Asks For" }, 0, 0)) != 1) return;
    try { runner.allow_everywhere (x, true); } catch (Error e) { said.begin (w, e); }
}

private async bool agreed (Gtk.Window w, Extension x, Catalogue store) {
    var l = x.choice.listing != null ? store.find (x.choice.listing) : null;
    var can = "";
    if (x.listed) can = "It was tried here and ran without faults, but nobody has reviewed its code. ";
    else if (l != null) can = "It's experimental and has known faults. %s Nobody has reviewed its code. ".printf (l.fault);
    else if (x.own) can = "Nobody has reviewed this one. ";
    can += "It can:\n• " + string.joinv ("\n• ", x.manifest.in_words ());
    var wont = x.manifest.wont_work ();
    if (wont.length > 0) can += "\n\nIt also asks for these, which Crimson Online doesn't offer, so parts of it won't work:\n• " + string.joinv ("\n• ", wont);
    if ((yield Crimson.ask (w, "Add %s?".printf (x.name), can, { "Cancel", "Add" }, 0, 1)) != 1) return false;
    // the two that reach furthest are each asked about alone
    if (x.manifest.has ("cookies") && (yield Crimson.ask (w, "Let %s use your cookies?".printf (x.name),
        "Cookies keep you signed in. On the sites you allow, it could copy them and act as you, from another computer too, without your password.",
        { "Don't Add", "Allow Cookies" }, 0, 1, true)) != 1) return false;
    if (x.manifest.has ("webRequest") && (yield Crimson.ask (w, "Let %s watch what pages load?".printf (x.name),
        x.manifest.has ("webRequestBlocking") ? "On the sites you allow, it sees everything pages ask for, and can stop it, change it or send it elsewhere. Blockers need this. Pages wait for it, so they may open more slowly."
            : "On the sites you allow, it sees the address of everything pages ask for.",
        { "Don't Add", "Allow" }, 0, 1, true)) != 1) return false;
    return true;
}

/// The extensions' place on the bar: a few small icons, and the button whose list has every one that's on, whether it may
/// see the site in front, and what it opens.
public class Tray : Crimson.KeyTray {
    public Gtk.MenuButton button = new Gtk.MenuButton ();
    private unowned BrowserWindow win;
    private Gtk.Popover pop = new Gtk.Popover ();
    private Extension? open;
    private WebKit.WebView? page;
    private int most = 5;
    private Gtk.Box icons = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
    private GenericArray<Icon> shown = new GenericArray<Icon> ();
    /// The icon the popover is for, and whether it's to say what that one may do rather than open it.
    private Icon? from;
    private bool about;

    public Tray (BrowserWindow win) {
        this.win = win;
        Crimson.nav_menu (button, Crimson.KeyFace.Sign.PUZZLE, "Extensions");
        bare = true;
        button.popover = pop;
        add_css_class ("extension-bar");
        valign = Gtk.Align.CENTER;
        append (icons);
        append (button);
        pop.add_css_class ("extension-tray");
        pop.show.connect (list);
        pop.closed.connect (() => Idle.add (() => { if (!pop.visible) put_away (); return Source.REMOVE; }));      // not under the click that closed it
        win.app.extensions.changed.connect (show_state);
        show_state ();
    }

    public void show_state () {
        bool any = false;
        var r = win.app.extensions;
        for (int i = 0; i < r.all.length; i++) if (r.shown_in (r.all[i], win.private_window)) any = true;
        visible = any;
        if (!any && pop.visible) pop.popdown ();
        fill_icons ();
    }

    public void show_most (int n) { if (n == most) return; most = n; fill_icons (); }

    private void fill_icons () {
        var r = win.app.extensions;
        var want = new GenericArray<Extension> ();
        for (int i = 0; i < r.all.length && want.length < most; i++) {
            var x = r.all[i];
            if (r.shown_in (x, win.private_window) && (x.manifest.has_action || x.panel != null) && !x.choice.off_bar) want.add (x);
        }
        bool same = want.length == shown.length;
        for (int i = 0; same && i < want.length; i++) same = shown[i].ext == want[i] && shown[i].of == want[i].manifest;
        if (!same) {
            if (from != null) { pop.popdown (); point (null); }
            for (int i = 0; i < shown.length; i++) icons.remove (shown[i]);
            shown.length = 0;
            for (int i = 0; i < want.length; i++) add_icon (new Icon (want[i]));
            icons.visible = shown.length > 0;
            bare = shown.length == 0;
            if (bare) remove_css_class ("with-icons"); else add_css_class ("with-icons");
        }
        var at = win.current != null ? win.current.shown_uri : "";
        for (int i = 0; i < shown.length; i++) shown[i].show_at (at);
    }

    private void add_icon (Icon i) {
        // (each is handed the icon: holding on to it here would keep it, and the window's bar, for good)
        i.clicked.connect ((b) => press ((Icon) b));
        i.about.connect ((b) => rise (b, true));
        shown.add (i);
        icons.append (i);
    }

    private void press (Icon i) {
        var t = win.current;
        if (t == null) return;
        // nothing opens: it's told, as it is from the list
        if (i.ext.popup == null && i.ext.id != BLOCKER) { win.app.extensions.opened_on (i.ext, t); return; }
        rise (i, false);
    }

    /// Opens it as its icon does, whether that's shown or not: by its key, or because it asked.
    public void bring_up (Extension x) {
        var t = win.current;
        if (t == null) return;
        for (int i = 0; i < shown.length; i++) if (shown[i].ext == x) { press (shown[i]); return; }
        if (x.popup == null && x.id != BLOCKER) { win.app.extensions.opened_on (x, t); return; }
        if (!pop.visible) button.popup ();
        show_popup (x);
    }

    private void rise (Icon i, bool about) {
        if (pop.visible) pop.popdown ();
        shut ();
        point (i);
        this.about = about;
        button.popup ();
    }

    private void put_away () {
        var f = win.get_focus ();
        if (from != null && (f == null || f == button || f.is_ancestor (button))) from.grab_focus ();       // back where it was opened, not on the button
        shut ();
        point (null);
    }

    /// The popover belongs to the button, and points at an icon when it's that one's.
    private void point (Icon? i) {
        if (from != null) { ((Crimson.KeyFace) from.child).chosen = false; from.has_tooltip = true; }
        from = i;
        about = false;
        if (i == null) { pop.set_pointing_to (null); remove_css_class ("from-icon"); return; }
        ((Crimson.KeyFace) i.child).chosen = true;
        i.has_tooltip = false;              // it would lie over what opens
        add_css_class ("from-icon");
        Graphene.Rect r;
        if (i.compute_bounds (button, out r)) pop.set_pointing_to ({ (int) r.origin.x, (int) r.origin.y, (int) r.size.width, (int) r.size.height });
    }

    private void list () {
        if (from != null && !about) { show_popup (from.ext); return; }
        // Cordon alone needs no list, unless its icon opens it
        var r = win.app.extensions;
        Extension? only = null;
        int n = 0;
        for (int i = 0; i < r.all.length; i++) if (r.shown_in (r.all[i], win.private_window)) { only = r.all[i]; n++; }
        if (n == 1 && shown.length == 0 && only.id == BLOCKER && only.choice.everywhere && win.current != null) { show_popup (only); return; }
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        box.width_request = 300;
        for (int i = 0; i < r.all.length; i++) if (r.shown_in (r.all[i], win.private_window) && (from == null || r.all[i] == from.ext)) box.append (row (r.all[i]));
        var all = Crimson.word_key ("Extensions…");
        all.add_css_class ("quiet");
        all.halign = Gtk.Align.CENTER;
        all.clicked.connect (() => { pop.popdown (); win.app.show_extensions (win); });
        box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        box.append (all);
        pop.child = box;
    }

    private Gtk.Widget row (Extension x) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        box.add_css_class ("extension-row");
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        top.append (picture (x, 20));
        var name = new Gtk.Label (x.name);
        name.xalign = 0;
        name.hexpand = true;
        name.ellipsize = Pango.EllipsizeMode.END;
        top.append (name);
        if (x.own) top.append (Crimson.badge ("Yours"));
        if (x.badge != "") top.append (Crimson.badge (x.badge));
        if (x.manifest.has_action || x.panel != null) {
            var go = Crimson.word_key ("Open");
            go.add_css_class ("mini");
            go.tooltip_text = x.title;
            go.update_property (Gtk.AccessibleProperty.LABEL, "Open " + x.name, -1);
            go.clicked.connect (() => show_popup (x));
            top.append (go);
            var pin = new Gtk.ToggleButton ();
            pin.icon_name = "view-pin-symbolic";
            Crimson.glass_key (pin);
            pin.add_css_class ("mini");
            pin.active = !x.choice.off_bar;
            pin.tooltip_text = "Show its icon on the bar";
            pin.update_property (Gtk.AccessibleProperty.LABEL, "Show %s on the bar".printf (x.name), -1);
            pin.toggled.connect ((b) => {
                bool on = b.active;
                Idle.add (() => { try { win.app.extensions.show_on_bar (x, on); } catch (Error e) { said.begin (win, e); } return Source.REMOVE; });
            });
            top.append (pin);
        }
        box.append (top);

        var at = win.current != null ? win.current.shown_uri : "";
        var site = Choice.site_of (at);
        bool asks = false;
        var places = x.manifest.sites ();
        for (int i = 0; i < places.length; i++) if (places[i].matches (at)) asks = true;
        if (asks && Pattern.is_host (site)) {
            if (x.choice.everywhere) box.append (Crimson.muted ("On for every site it asks for"));
            else {
                var on = new Gtk.CheckButton.with_label ("Let it read and change " + site);
                on.active = x.choice.has_site (site);
                // not from a private window: the choice is saved with the site's name
                on.sensitive = !win.private_window;
                on.toggled.connect (() => {
                    try { win.app.extensions.allow_site (x, site, on.active); } catch (Error e) { said.begin (win, e); }
                    if (win.current != null) win.current.view.reload ();
                });
                box.append (on);
            }
        }
        return box;
    }

    public void show_popup (Extension x) {
        var t = win.current;
        if (t != null) win.app.extensions.opened_on (x, t);
        if (t != null && x.id == BLOCKER) { show_cordon (x, t); return; }
        show_page (x);
    }

    private void show_cordon (Extension x, Tab t) {
        drop ();
        var p = new CordonPanel (win.app, x, t);
        p.done.connect (() => pop.popdown ());
        p.rules.connect (() => show_page (x));
        var all = Crimson.word_key ("Extensions…");
        all.add_css_class ("quiet");
        all.halign = Gtk.Align.CENTER;
        all.clicked.connect (() => { pop.popdown (); win.app.show_extensions (win); });
        p.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        p.append (all);
        pop.child = p;
        Idle.add (() => { if (pop.child == p) p.start (); return Source.REMOVE; });         // (once it's up: a popover picks a place of its own as it opens)
    }

    private void show_page (Extension x) {
        if (x.popup == null) { pop.popdown (); return; }
        drop ();
        open = x;
        page = win.app.extensions.open_page (x, x.popup);
        page.set_size_request (340, 120);
        page.update_property (Gtk.AccessibleProperty.LABEL, x.name, -1);
        page.load_changed.connect ((v, ev) => { if (ev == WebKit.LoadEvent.FINISHED) fit.begin (v); });
        page.close.connect ((v) => { if (page == v) pop.popdown (); });
        pop.child = page;
        page.grab_focus ();
    }

    /// As big as what's on it, within reason.
    private async void fit (WebKit.WebView v) {
        try {
            var got = yield v.evaluate_javascript ("document.documentElement.scrollWidth+'x'+Math.ceil(document.body.getBoundingClientRect().bottom+parseFloat(getComputedStyle(document.body).marginBottom))", -1, null, null);
            var size = got.to_string ().split ("x");
            if (page != v || size.length != 2) return;
            v.set_size_request (int.parse (size[0]).clamp (200, 640), int.parse (size[1]).clamp (60, 560));
            win.app.happened ("popup");
        } catch (Error e) { }
    }

    /// For the self-test: the icons as "Name|badge|state", and one of them pressed.
    public string in_words () {
        var s = new StringBuilder ();
        for (int i = 0; i < shown.length; i++) s.append ("%s|%s|%s;".printf (shown[i].ext.name, shown[i].ext.badge, shown[i].tooltip_text.substring (shown[i].tooltip_text.last_index_of_char ('\n') + 1)));
        return s.str;
    }
    public void press_icon (Extension x, bool what = false) {
        for (int i = 0; i < shown.length; i++) if (shown[i].ext == x) { if (what) shown[i].about (); else shown[i].clicked (); return; }
    }
    public WebKit.WebView? shown_page { get { return page; } }
    public CordonPanel? shown_cordon { get { return pop.child as CordonPanel; } }

    private void drop () {
        if (page == null) return;
        var old = page;
        page = null;
        pop.child = null;
        win.app.extensions.close_page (open, old);
        open = null;
    }

    /// The popup goes with the popover, as everywhere else.
    public void shut () { drop (); pop.child = null; }
}

/// An extension's settings, or another page of its own.
public class PageWindow : Gtk.Window {
    /// As big as it asks, within reason.
    public PageWindow (App app, Extension x, string path, int width = 0, int height = 0) {
        Object (application: app, title: x.name, default_width: width > 0 ? width.clamp (300, 1200) : 640, default_height: height > 0 ? height.clamp (200, 900) : 560);
        var page = app.extensions.open_page (x, path, "page", true);
        page.update_property (Gtk.AccessibleProperty.LABEL, x.name, -1);
        Crimson.glass_window (this);
        child = Crimson.deck_sheet (page);
        page.close.connect ((v) => ((Gtk.Window) v.get_root ()).close ());
        var runner = app.extensions;
        // closed with the extension, when it's taken off
        ulong h = runner.changed.connect (() => { if (!x.running) Idle.add (() => { close (); return Source.REMOVE; }); });
        close_request.connect (() => { runner.disconnect (h); runner.close_page (x, page); return false; });
    }
}

/// The key for something an extension does. Pressed, it waits for another.
private class KeyButton : Gtk.Button {
    public signal void wrong (Error e);
    private unowned Runner runner;
    private Extension ext;
    private Command command;
    private string does;
    private bool waits;

    public KeyButton (Runner runner, Extension x, Command c, string does) {
        this.runner = runner;
        ext = x;
        command = c;
        this.does = does;
        label = "No Key";
        Crimson.glass_key (this);
        add_css_class ("mini");
        tooltip_text = "Press to choose another key";
        show_key ();
        clicked.connect (() => {
            waits = true;
            say ("Press the keys…", "Press the keys for “%s”. Escape leaves it as it was, Backspace takes the key away.".printf (does));
        });
        var keys = new Gtk.EventControllerKey ();
        keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        keys.key_pressed.connect (pressed);
        add_controller (keys);
        var focus = new Gtk.EventControllerFocus ();
        focus.leave.connect (() => { if (waits) show_key (); });
        add_controller (focus);
    }

    private void show_key () {
        waits = false;
        var key = runner.key_for (ext, command);
        say (key != "" ? key : "No Key", "%s: %s".printf (does, key != "" ? key : "no key"));
    }

    private void say (string words, string aloud) {
        Crimson.reword_key (this, words);
        update_property (Gtk.AccessibleProperty.LABEL, aloud, -1);
        if (waits) announce (aloud, Gtk.AccessibleAnnouncementPriority.MEDIUM);
    }

    private bool pressed (uint key, uint code, Gdk.ModifierType mods) {
        if (!waits) return false;
        bool ctrl = (mods & Gdk.ModifierType.CONTROL_MASK) != 0, alt = (mods & Gdk.ModifierType.ALT_MASK) != 0, shift = (mods & Gdk.ModifierType.SHIFT_MASK) != 0;
        if (key == Gdk.Key.Tab || key == Gdk.Key.ISO_Left_Tab) return false;            // the keyboard can always leave
        if (key == Gdk.Key.Escape) { show_key (); return true; }
        if (key == Gdk.Key.BackSpace && !ctrl && !alt) { choose (""); return true; }
        // the key itself, not what Shift makes of it
        uint plain = key;
        uint[] vals;
        Gdk.KeymapKey[] at;
        if (get_display ().map_keycode (code, out at, out vals)) for (int i = 0; i < at.length; i++) if (at[i].level == 0 && at[i].group == 0) { plain = vals[i]; break; }
        unowned string? name = Gdk.keyval_name (plain);
        if (name == null || name.has_prefix ("Control") || name.has_prefix ("Shift") || name.has_prefix ("Alt") || name.has_prefix ("Meta") || name.has_prefix ("Super") || name.has_prefix ("ISO_")) return true;
        var said = Shortcuts.pressed (name, ctrl, alt, shift);
        if (said == null) { say ("Use Ctrl or Alt…", "It needs Ctrl or Alt with it, and can't be a key for typing or copying."); return true; }
        var other = runner.taken (said, ext, command, true);
        if (other != null) { say (said + " is taken…", "%s has %s. Press another.".printf (other, said)); return true; }
        choose (said);
        return true;
    }

    private void choose (string key) {
        waits = false;
        // the list is made again: not from under the key that was pressed
        Idle.add (() => {
            try { ext.choose_key (command.name, key); } catch (Error e) { wrong (e); }
            runner.look_again ();
            return Source.REMOVE;
        });
    }
}

/// What's on this computer: add, take off, and what each may do.
public class Manager : Gtk.Window {
    private unowned App app;
    private Gtk.Box list = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);

    public Manager (App app) {
        Object (application: app, title: "Extensions", default_width: 720, default_height: 620);
        this.app = app;
        Crimson.glass_window (this);
        add_css_class ("online-window");
        list.margin_start = list.margin_end = 22;
        list.margin_top = list.margin_bottom = 20;
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.child = list;
        child = Crimson.deck_sheet (scroll);
        app.extensions.changed.connect (fill);
        fill ();
    }

    private void fill () {
        Gtk.Widget? old;
        while ((old = list.get_first_child ()) != null) list.remove (old);
        list.append (Crimson.display ("Extensions"));
        list.append (Crimson.muted ("Cordon, the ad blocker, is on from the start. Any other extension does nothing until you add it, and then sees only the sites you allow."));
        var store = Crimson.pill ("Open the Store");
        store.halign = Gtk.Align.START;
        store.clicked.connect (() => { app.open_store (); close (); });
        list.append (store);
        list.append (tick ("Update extensions from Mozilla", app.extensions.choices.updates, (on) => app.shop.set_updates (on)));
        list.append (Crimson.muted ("Once a day, for those from the store and files that Mozilla signed. Mozilla sees this computer's address and which extensions are asked about. A version that asks for more than you agreed to waits for you."));
        var now = Crimson.pill ("Check for Updates");
        now.halign = Gtk.Align.START;
        now.clicked.connect (() => app.shop.ask_now.begin (this));
        list.append (now);
        if (app.extensions.choices.damaged)
            list.append (Crimson.muted ("Your choices couldn't be read, so no extension is on. The file is online-extensions.json, in ~/.config/redstaros."));
        var all = app.extensions.all;
        bool any = false;
        for (int i = 0; i < all.length; i++) if (!all[i].own || all[i].listed) any = true;
        if (!any) list.append (Crimson.empty_state ("application-x-addon-symbolic", "None yet", "Add one from the store."));
        for (int i = 0; i < all.length; i++) if (!all[i].own || all[i].listed) list.append (panel (all[i]));
        developer ();
    }

    /// The person's own, at the end and marked: anyone may, for their own account.
    private void developer () {
        var r = app.extensions;
        list.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
        var on = new Gtk.CheckButton.with_label ("Developer mode");
        on.active = r.choices.developer;
        on.toggled.connect (() => { bool now = on.active; Idle.add (() => { turn_developer.begin (now); return Source.REMOVE; }); });
        list.append (on);
        if (!r.choices.developer) {
            list.append (Crimson.muted ("Load extensions of your own, and ones made for Firefox and Chrome. The store then lists experimental ones too. Nobody has reviewed those."));
            return;
        }
        list.append (Crimson.muted ("Extensions from your own folders, and files made for Firefox (.xpi) or Chrome (.crx, .zip). Nobody has reviewed them. The store lists experimental ones too. Turning this off stops all of these, but not the rest from the store."));
        for (int i = 0; i < r.all.length; i++) if (r.all[i].own && !r.all[i].listed) list.append (panel (r.all[i]));
        var load = Crimson.pill ("Load a folder…");
        load.clicked.connect (() => load_own.begin ());
        var file = Crimson.pill ("Open a file…");
        file.clicked.connect (() => load_file.begin ());
        var both = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        both.append (load);
        both.append (file);
        list.append (both);
    }

    private async void turn_developer (bool on) {
        if (on && (yield Crimson.ask (this, "Turn on developer mode?",
            "You can then load any extension from a folder on this computer. Nobody has checked it, and on the sites you allow it can read everything, passwords too. Only load one you wrote or trust.",
            { "Cancel", "Turn On" }, 0, 1, true)) != 1) { fill (); return; }
        try { app.extensions.set_developer (on); } catch (Error e) { fill (); said.begin (this, e); }
    }

    private async void load_own () {
        var d = new Gtk.FileDialog ();
        d.title = "Load an Extension's Folder";
        File? f = null;
        try { f = yield d.select_folder (this, null); } catch (Error e) { return; }     // cancelled
        if (f == null || f.get_path () == null) return;
        try { yield bring_in (this, app.extensions, app.extensions.open_own (f.get_path ())); }
        catch (Error e) { yield Crimson.tell (this, "That extension can't be loaded", e.message); }
    }

    /// Firefox's and Chrome's own way of handing one out.
    private async void load_file () {
        var d = new Gtk.FileDialog ();
        d.title = "Open an Extension";
        var kinds = new GLib.ListStore (typeof (Gtk.FileFilter));
        var kind = new Gtk.FileFilter ();
        kind.name = "Extensions (.xpi, .crx, .zip)";
        foreach (unowned string end in new string[] { "xpi", "crx", "zip" }) kind.add_suffix (end);
        kinds.append (kind);
        d.filters = kinds;
        File? f = null;
        try { f = yield d.open (this, null); } catch (Error e) { return; }     // cancelled
        if (f == null || f.get_path () == null) return;
        try {
            var here = app.extensions.already (f.get_path ());
            // whoever made the file could have given it another's name, and would get what the person let that one do
            if (here != null && (yield Crimson.ask (this, "Replace %s?".printf (here.name),
                "You already have version %s. The one in this file takes over its settings, its data and the sites you allowed. Only go on if you got it from the same place.".printf (here.manifest != null ? here.manifest.version : "?"),
                { "Cancel", "Replace" }, 0, 1, true)) != 1) return;
            Extension? older;
            var x = app.extensions.open_package (f.get_path (), out older);
            if (older == null || x.waiting) yield bring_in (this, app.extensions, x);
            else yield Crimson.tell (this, "%s was replaced".printf (x.name), "It's now version %s.".printf (x.manifest.version));
        } catch (Error e) { yield Crimson.tell (this, "That extension can't be opened", e.message); }
    }

    private static string version_of (Extension x) {
        if (x.manifest == null) return "";
        return ". Version " + x.manifest.version;
    }

    private Gtk.Widget panel (Extension x) {
        var p = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);
        top.append (picture (x, 32));
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        words.hexpand = true;
        var name = new Gtk.Label (x.name);
        name.xalign = 0;
        name.wrap = true;
        name.add_css_class ("heading");
        words.append (name);
        if (x.choice.listing != null) {
            var l = app.shop.catalogue.find (x.choice.listing);
            words.append (Crimson.muted ("From the store" + version_of (x)));
            if (l != null && l.experimental) words.append (Crimson.muted ("Experimental. " + l.fault));
        } else if (x.own && app.extensions.from_file (x)) {
            unowned string how = app.shop.follows (x) ? "From a file, updated from Mozilla" : "From a file, not updated by itself";
            words.append (Crimson.muted (how + version_of (x)));
        } else if (x.own) words.append (Crimson.muted (x.root));
        words.append (Crimson.muted (x.problem != null ? "It can't be used: %s.".printf (x.problem) : x.manifest.description));
        top.append (words);
        p.append (top);
        var newer = app.shop.newer_of (x);
        if (newer != "") {
            p.append (Crimson.muted ("Mozilla has version %s. It asks for more than you agreed to, or can't be used here, so it wasn't put in by itself.".printf (newer)));
            var get = Crimson.pill ("Update…");
            get.halign = Gtk.Align.START;
            get.update_property (Gtk.AccessibleProperty.LABEL, "Update " + x.name, -1);
            get.clicked.connect (() => app.shop.renew.begin (this, x));
            p.append (get);
        }
        if (x.own && (!x.listed || x.problem != null)) {
            var tools = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            var again = Crimson.pill ("Reload");
            again.tooltip_text = app.extensions.from_file (x) ? "Start it again" : "Read its folder again";
            again.update_property (Gtk.AccessibleProperty.LABEL, "Reload " + x.name, -1);
            again.clicked.connect (() => Idle.add (() => { app.extensions.reload (x); return Source.REMOVE; }));
            tools.append (again);
            if (x.background != null) {
                var look = Crimson.pill ("Inspect Background");
                look.update_property (Gtk.AccessibleProperty.LABEL, "Inspect the background of " + x.name, -1);
                look.clicked.connect (() => { if (x.background != null) x.background.get_inspector ().show (); });
                tools.append (look);
            }
            p.append (tools);
            if (x.problem != null) {
                var off = Crimson.pill ("Remove");
                off.update_property (Gtk.AccessibleProperty.LABEL, "Remove " + x.name, -1);
                off.clicked.connect (() => take_off.begin (x));
                tools.append (off);
            }
        }
        if (x.problem != null) return p;

        var does = x.waiting ? "Review" : x.choice.on ? "Remove" : "Add";
        var act = Crimson.pill (does, !x.choice.on || x.waiting);
        act.valign = Gtk.Align.CENTER;
        act.update_property (Gtk.AccessibleProperty.LABEL, does + " " + x.name, -1);
        act.clicked.connect (() => { if (x.choice.on && !x.waiting) take_off.begin (x); else bring.begin (x); });
        top.append (act);
        if (x.waiting) p.append (Crimson.muted ("Off: this version asks for more than you agreed to."));
        if (x.resting && x.choice.on) p.append (Crimson.muted ("Not blocking now: “Block Ads and Trackers” is off in the browser's menu."));
        if (x.given_up) p.append (Crimson.muted ("It kept crashing, so it was stopped until the browser starts again."));
        if (!x.running) return p;

        p.append (Crimson.kicker ("What it can do"));
        foreach (var w in x.manifest.in_words ()) p.append (Crimson.muted (w));
        var wont = x.manifest.wont_work ();
        if (wont.length > 0) p.append (Crimson.kicker ("What won't work here"));
        foreach (var w in wont) p.append (Crimson.muted (w));
        var runner = app.extensions;
        if (x.manifest.sites ().length > 0) {
            p.append (tick ("On every site it asks for", x.choice.everywhere, (on) => runner.allow_everywhere (x, on)));
            if (!x.choice.everywhere) {
                if (x.choice.sites.length == 0) p.append (Crimson.muted ("No sites yet. Allow one from the Extensions button while you're on it."));
                for (int i = 0; i < x.choice.sites.length; i++) {
                    var site = x.choice.sites[i];
                    p.append (tick (site, true, (on) => runner.allow_site (x, site, on)));
                }
            }
        }
        if (x.manifest.may_send.length > 0) {
            p.append (Crimson.kicker ("What you let it send to its maker or others"));
            foreach (var kind in x.manifest.may_send) {
                if (kind in x.manifest.sends) continue;
                var what = kind;
                p.append (tick (Manifest.send_words (kind), x.manifest.sends_now (kind), (on) => runner.let_send (x, what, on)));
            }
        }
        if (x.manifest.commands.length > 0) {
            p.append (Crimson.kicker ("Keys"));
            for (int i = 0; i < x.manifest.commands.length; i++) p.append (key_row (x, x.manifest.commands[i]));
        }
        p.append (tick ("In private windows too (what it saves there is kept)", x.choice.in_private, (on) => runner.allow_private (x, on)));
        if (x.manifest.options != null) {
            var b = Crimson.pill ("Settings");
            b.halign = Gtk.Align.START;
            b.update_property (Gtk.AccessibleProperty.LABEL, x.name + " settings", -1);
            b.clicked.connect (() => app.show_extension_settings (x));
            p.append (b);
        }
        return p;
    }

    private Gtk.Widget key_row (Extension x, Command c) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var does = c.description != "" ? c.description : c.opens ? "Open it" : c.name;
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        words.hexpand = true;
        var name = new Gtk.Label (does);
        name.xalign = 0;
        name.wrap = true;
        words.valign = Gtk.Align.CENTER;
        words.append (name);
        var wanted = x.wanted_key (c);
        var other = wanted != "" ? app.extensions.taken (wanted, x, c) : null;
        if (other != null) words.append (Crimson.muted ("It asks for %s, which %s has already.".printf (wanted, other)));
        row.append (words);
        var b = new KeyButton (app.extensions, x, c, does);
        b.wrong.connect ((e) => said.begin (this, e));
        row.append (b);
        return row;
    }

    private delegate void Turn (bool on) throws Error;
    private Gtk.Widget tick (string words, bool on, owned Turn turn) {
        var c = new Gtk.CheckButton.with_label (words);
        c.active = on;
        c.toggled.connect (() => {
            bool now = c.active;
            // not while it's still being clicked: the list is made again
            Idle.add (() => { try { turn (now); } catch (Error e) { said.begin (this, e); } return Source.REMOVE; });
        });
        return c;
    }

    private async void bring (Extension x) {
        bool first = !x.waiting;
        if ((yield bring_in (this, app.extensions, x)) && first && !x.own) yield ask_where (this, app.extensions, x);
    }

    private async void take_off (Extension x) {
        if ((yield Crimson.ask (this, "Remove %s?".printf (x.name), app.extensions.from_file (x) ? "It's deleted from this computer, with its settings and data." : x.own ? "Its settings and data are deleted. Your folder isn't touched."
            : x.id == BLOCKER ? "Its settings and data are deleted. A simpler blocker, built into the browser, works in its place. You can add Cordon again from here." : "Its settings and data are deleted. You can add it again from here.", { "Cancel", "Remove" }, 0, 1, true)) != 1) return;
        try { app.extensions.remove (x); } catch (Error e) { said.begin (this, e); }
    }
}

}

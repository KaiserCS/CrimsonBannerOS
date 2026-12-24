// SPDX-License-Identifier: GPL-3.0-or-later
// Saved passwords on pages: offering to save one, and putting one in. data/passwords.js finds the boxes, in a script world the page
// can't reach, and password-model.vala keeps them. What it holds to:
//   • The site is the browser's own word for the page that's there. A password goes back only to the very origin it was saved for.
//   • Nothing is put in until the person chooses it, from a list the page can neither draw nor cover.
//   • Only over an encrypted connection, and only in the page itself, not in frames.
//   • Nothing typed in a private window is offered for saving.
namespace Online.Passwords {

private const string WORLD = "crimson-passwords";

public class PasswordDesk : Object {
    public Vault vault { get; private set; }
    private unowned App app;
    private string script;
    private weak PasswordWindow? manager;

    public PasswordDesk (App app) {
        this.app = app;
        if (app.self_test) vault = new Pretend (); else vault = new Keyring ();
        try { script = (string) resources_lookup_data ("/org/redstaros/Online/passwords.js", ResourceLookupFlags.NONE).get_data (); }
        catch (Error e) { error ("%s", e.message); }
    }

    /// A new tab. Before the runner settles its scripts (extensions.vala).
    public PasswordSeat follow (Tab t) {
        var seat = new PasswordSeat (app, t);
        t.seat.scripts.add (new WebKit.UserScript.for_world (script, WebKit.UserContentInjectedFrames.TOP_FRAME, WebKit.UserScriptInjectionTime.START, WORLD, null, null));
        return seat;
    }

    public void show_all (Gtk.Window over) {
        var w = manager;
        if (w == null) {
            w = new PasswordWindow (app, over);
            manager = w;
            w.close_request.connect (() => { manager = null; return false; });
        }
        w.present ();
    }
    /// Some were saved by the import: the open window shows them too.
    public void changed () { if (manager != null) manager.fill.begin (); }
    /// For the self-test.
    public PasswordWindow? open_manager { get { return manager; } }
}

/// What the browser knows of signing in, in one tab.
public class PasswordSeat : Object {
    /// The line over the page that offers to save.
    public Bar bar { get; private set; }
    private unowned App app;
    private weak Tab tab;
    private PageList list;
    private GenericArray<Login> known = new GenericArray<Login> ();       // those in the list
    private uint turn;                      // the last box that was asked about
    private string named = "";              // the name given on an earlier page of the same site
    private string named_at = "";
    private Login? sent;                    // on its way to the site: whether it was right isn't known yet
    private int64 sent_when;
    private int pages_since;

    public PasswordSeat (App app, Tab tab) {
        this.app = app;
        this.tab = tab;
        bar = new Bar (this);
        list = new PageList (tab, "Saved passwords");
        list.chosen.connect ((i) => { if (i < known.length) fill.begin (known[i]); else manage (); });
        Signal.connect_object (tab.seat.ucm, "script-message-received::crimson_password", (Callback) got, this, 0);
        tab.seat.ucm.register_script_message_handler ("crimson_password", WORLD);
    }

    private static void got (WebKit.UserContentManager ucm, JSC.Value value, PasswordSeat self) { if (value.is_string ()) self.hear (value.to_string ()); }

    private string site () { return tab != null ? tab.trusted_site () : ""; }

    internal void hear (string message) {
        if (message.length > 64 * 1024) return;
        Json.Object? o = null;
        try {
            var p = new Json.Parser ();
            p.load_from_data (message);
            if (p.get_root () != null && p.get_root ().get_node_type () == Json.NodeType.OBJECT) o = p.get_root ().get_object ();
        } catch (Error e) { }
        var here = site ();
        // (one from the page before, or from a page's process that's been taken over)
        if (o == null || here == "" || o.get_string_member_with_default ("site", "") != here) return;
        var user = o.get_string_member_with_default ("user", "").strip ();
        switch (o.get_string_member_with_default ("op", "")) {
        case "at":
            show_choices.begin (here, PageList.box_in (o));
            break;
        case "away": put_away (false); break;
        case "named": named = user; named_at = here; break;
        case "sent":
            if (user == "" && named_at == here) user = named;
            sent = new Login (here, user, o.get_string_member_with_default ("password", ""));
            sent_when = get_monotonic_time ();
            break;
        case "gone": offer.begin (); break;
        case "here":
            // the same site asking again: it was most likely wrong
            if (sent != null && sent.site == here && o.get_boolean_member_with_default ("asks", false)) sent = null;
            else offer.begin ();
            break;
        }
    }

    /// Another page is there.
    public void went () {
        put_away (true);
        // the offer outlasts the page it's about, though not the next few
        if (bar.visible && ++pages_since > 3) bar.dismiss ();
    }

    /// The tab is closing.
    public void shut () {
        turn++;
        sent = null;
        list.shut ();
    }

    // ── putting one in ──

    private async void show_choices (string site, Graphene.Rect box) {
        uint mine = ++turn;
        GenericArray<Login> known;
        try { known = yield app.passwords.vault.find (site, false); } catch (Error e) { return; }      // no keyring
        var t = tab;
        if (mine != turn || t == null || t.gone || !t.in_front || known.length == 0 || this.site () != site) return;
        this.known = known;
        string[] names = {}, lines = {};
        foreach (var l in known) {
            names += l.user != "" ? l.user : "No name";
            lines += l.password == null ? "The keyring is locked" : "Password for " + l.host;
        }
        if (!list.show_for (box, null, "dialog-password-symbolic", names, lines, "Passwords…")) return;
        ((BrowserWindow) t.window).say (known.length == 1 ? "1 saved password. Press Down to choose it" : "%d saved passwords. Press Down to choose".printf (known.length));
        app.happened ("passwords-shown");
    }

    /// The page's box lost the keyboard: to the list itself, perhaps.
    private void put_away (bool now) {
        turn++;
        list.put_away (now);
    }

    /// A key pressed in the page while the list is up. True when it was for the list.
    public bool key (uint key) { return list.key (key); }

    internal void back_to_page () { if (tab != null && !tab.gone) tab.view.grab_focus (); }

    internal async void fill (Login chosen) {
        var password = chosen.password;
        if (password == null) {
            try {
                foreach (var l in yield app.passwords.vault.find (chosen.site, true)) if (l.user == chosen.user) password = l.password;
            } catch (Error e) { printerr ("online: the keyring: %s\n", e.message); }
        }
        var t = tab;
        if (password == null || t == null || t.gone || site () != chosen.site) return;
        t.view.grab_focus ();
        var put = new VariantDict ();
        put.insert_value ("site", chosen.site);
        put.insert_value ("user", chosen.user);
        put.insert_value ("password", password);
        try {
            var done = (yield t.view.call_async_javascript_function ("return crimsonFill(site, user, password)", -1, put.end (), WORLD, null)).to_string ();
            named = chosen.user;                    // the password may be asked for on the next page
            named_at = chosen.site;
            var w = t.window as BrowserWindow;
            if (w != null && !t.gone) w.say (done == "password" ? "Password filled in" : done == "name" ? "Name filled in"
                : done == "not encrypted" ? "Not filled in: this page would send it without encryption" : "Nothing was filled in");
            app.happened ("password-filled");
        } catch (Error e) { printerr ("online: passwords: %s\n", e.message); }
    }

    /// For the self-test: who's in the list, and choosing one.
    public string listed {
        owned get {
            var s = new StringBuilder ();
            if (list.up) foreach (var l in known) s.append (l.user + "\n");
            return s.str;
        }
    }
    public void choose (int i) { list.choose (i); }

    internal void manage () { if (tab != null) app.passwords.show_all (tab.window); }

    // ── saving one ──

    private async void offer () {
        var one = sent;
        sent = null;
        var t = tab;
        if (one == null || t == null || t.gone || t.in_private || get_monotonic_time () - sent_when > 120 * TimeSpan.SECOND) return;
        if (!app.store.settings ().save_passwords || app.store.permission (host (one.site), "passwords") == 0) return;
        GenericArray<Login> known;
        try { known = yield app.passwords.vault.find (one.site, false); } catch (Error e) { return; }
        var user = one.user;
        var what = offer_for (known, ref user, one.password);
        if (what == Offer.NONE || t.gone) return;
        pages_since = 0;
        bar.ask (new Login (one.site, user, one.password), what == Offer.CHANGE);
        if (t.in_front) ((BrowserWindow) t.window).say (bar.shown_words);
        app.happened ("password-offered");
    }

    internal async void save (Login one) {
        try {
            yield app.passwords.vault.save (one.site, one.user, one.password);
            bar.dismiss ();
            var t = tab;
            if (t != null && !t.gone) ((BrowserWindow) t.window).say ("Password saved");
        } catch (Error e) {
            printerr ("online: the keyring: %s\n", e.message);
            bar.failed ();
        }
        app.happened ("password-saved");
    }

    internal void never (Login one) {
        app.store.set_permission (host (one.site), "passwords", false);
        bar.dismiss ();
    }
}

/// "Save the password for ana on example.org?", over the page.
public class Bar : Gtk.Box {
    private weak PasswordSeat seat;
    private Login? one;
    private Gtk.Label words = new Gtk.Label (null);
    private Gtk.Button yes = Crimson.pill ("Save", true);
    private Gtk.Button no = Crimson.pill ("Not Now");
    private Gtk.Button never = Crimson.pill ("Never for This Site");
    public string shown_words { get { return visible ? words.label : ""; } }

    public Bar (PasswordSeat seat) {
        Object (orientation: Gtk.Orientation.HORIZONTAL, spacing: 8, visible: false);
        this.seat = seat;
        add_css_class ("copy-notice");
        words.xalign = 0;
        words.hexpand = true;
        words.wrap = true;
        words.wrap_mode = Pango.WrapMode.WORD_CHAR;
        append (new Gtk.Image.from_icon_name ("dialog-password-symbolic"));
        append (words);
        foreach (var b in new Gtk.Button[] { never, no, yes }) {
            b.add_css_class ("small-key");
            b.valign = Gtk.Align.CENTER;
            append (b);
        }
        yes.clicked.connect (() => {
            if (one == null || this.seat == null) return;
            sensitive = false;
            this.seat.save.begin (one);
        });
        no.clicked.connect (dismiss);
        never.clicked.connect (() => { if (one != null && this.seat != null) this.seat.never (one); });
    }

    public void ask (Login one, bool change) {
        this.one = one;
        string what = change ? "Change the saved password" : "Save the password";
        if (one.user != "") words.label = "%s for %s on %s?".printf (what, one.user, one.host);
        else words.label = "%s for %s?".printf (what, one.host);
        yes.label = change ? "Change" : "Save";
        never.visible = !change;
        sensitive = visible = true;
    }

    /// Put away, and forgotten.
    public void dismiss () {
        visible = false;
        one = null;
        if (seat != null && get_root () != null && (get_root () as Gtk.Window).focus_widget == null) seat.back_to_page ();
    }

    public void failed () {
        words.label = "The password wasn't saved, because the keyring didn't open.";
        yes.label = "Try Again";
        never.visible = false;
        sensitive = true;
    }

    /// For the self-test.
    public void press (string label) { foreach (var b in new Gtk.Button[] { never, no, yes }) if (b.visible && b.label == label) b.clicked (); }
}

/// Every saved password, to look at, copy or remove, and the sites that aren't asked about.
public class PasswordWindow : Gtk.Window {
    private unowned App app;
    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.ListBox list = new Gtk.ListBox ();
    private Gtk.Box note = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
    private Gtk.Box quiet = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    private Gtk.Box passkeys = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    private bool closed;

    private class Row : Gtk.ListBoxRow {
        public string text;
        public Row (PasswordWindow m, Login l) {
            text = (l.host + " " + l.user).casefold ();
            var host = new Gtk.Label (l.host);
            var user = Crimson.muted (l.user != "" ? l.user : "No name");
            var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
            words.hexpand = true;
            words.valign = Gtk.Align.CENTER;
            foreach (var s in new Gtk.Label[] { host, user }) {
                s.xalign = 0;
                s.wrap = false;
                s.ellipsize = Pango.EllipsizeMode.END;
                words.append (s);
            }
            var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            box.append (words);
            var name = l.user != "" ? "%s on %s".printf (l.user, l.host) : l.host;
            var show = m.tool ("view-reveal-symbolic", "Show", name);
            show.clicked.connect (() => {
                bool on = show.icon_name == "view-reveal-symbolic";
                user.label = on ? l.password : l.user != "" ? l.user : "No name";
                user.selectable = on;
                show.icon_name = on ? "view-conceal-symbolic" : "view-reveal-symbolic";
                show.tooltip_text = on ? "Hide" : "Show";
                show.update_property (Gtk.AccessibleProperty.LABEL, (on ? "Hide the password for " : "Show the password for ") + name, -1);
            });
            var copy = m.tool ("edit-copy-symbolic", "Copy", name);
            copy.clicked.connect (() => m.copy (l));
            var drop = m.tool ("user-trash-symbolic", "Remove", name);
            drop.clicked.connect (() => m.remove_one.begin (l, name));
            box.append (show);
            box.append (copy);
            box.append (drop);
            child = box;
            activatable = false;
            focusable = false;
        }
    }

    public PasswordWindow (App app, Gtk.Window over) {
        Object (application: app, transient_for: over, title: "Passwords", default_width: 560, default_height: 560);
        this.app = app;
        add_css_class ("passwords");
        search.placeholder_text = "Search by site or name";
        search.update_property (Gtk.AccessibleProperty.LABEL, "Search by site or name", -1);
        search.search_changed.connect (() => list.invalidate_filter ());
        list.selection_mode = Gtk.SelectionMode.NONE;
        list.set_filter_func ((r) => search.text.strip ().casefold () in ((Row) r).text);
        var nothing = Crimson.muted ("Nothing matches.");
        nothing.margin_top = 24;
        list.set_placeholder (nothing);
        var all = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
        all.append (note);
        all.append (list);
        all.append (passkeys);
        all.append (quiet);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.child = all;
        var page = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        page.margin_start = page.margin_end = 18;
        page.margin_top = page.margin_bottom = 16;
        page.append (search);
        page.append (scroll);
        child = Crimson.glass_page (this, page, null);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if (k != Gdk.Key.Escape) return false;
            close ();
            return true;
        });
        ((Gtk.Widget) this).add_controller (keys);
        close_request.connect (() => { closed = true; return false; });
        fill.begin ();
    }

    internal Gtk.Button tool (string icon, string word, string name) {
        var b = new Gtk.Button.from_icon_name (icon);
        b.valign = Gtk.Align.CENTER;
        b.add_css_class ("flat");
        b.tooltip_text = word;
        b.update_property (Gtk.AccessibleProperty.LABEL, "%s the password for %s".printf (word, name), -1);
        return b;
    }

    internal async void fill () {
        GenericArray<Login>? all = null;
        try { all = yield app.passwords.vault.find (null, true); }
        catch (Error e) { printerr ("online: the keyring: %s\n", e.message); }
        if (closed) return;
        Gtk.Widget? old;
        while ((old = list.get_row_at_index (0)) != null) list.remove (old);
        while ((old = note.get_first_child ()) != null) note.remove (old);
        bool locked = false;
        if (all != null) foreach (var l in all) if (l.password == null) locked = true; else list.append (new Row (this, l));
        bool some = list.get_row_at_index (0) != null;
        search.visible = list.visible = some;
        note.visible = !some || locked;
        if (all == null)
            note.append (Crimson.empty_state ("dialog-password-symbolic", "No keyring", "Saved passwords are kept in the desktop's keyring, and it isn't answering. Installing gnome-keyring adds one."));
        else if (locked) {
            if (!some) note.append (Crimson.empty_state ("dialog-password-symbolic", "The keyring is locked", "Unlock it to see your saved passwords."));
            var open = Crimson.pill ("Unlock", true);
            open.halign = Gtk.Align.CENTER;
            open.clicked.connect (() => fill.begin ());
            note.append (open);
        } else if (!some)
            note.append (Crimson.empty_state ("dialog-password-symbolic", "No saved passwords", "When you sign in to a site, Crimson Online offers to save the password here."));
        show_quiet ();
        yield show_passkeys ();
        app.happened ("passwords-listed");
    }

    /// Those kept on this computer (passkey-safe.vala).
    private async void show_passkeys () {
        GenericArray<Keys.Held> all;
        try { all = yield app.keys.safe.find (null, false); } catch (Error e) { all = new GenericArray<Keys.Held> (); }
        if (closed) return;
        Gtk.Widget? old;
        while ((old = passkeys.get_first_child ()) != null) passkeys.remove (old);
        passkeys.visible = all.length > 0;
        if (all.length == 0) return;
        passkeys.append (Crimson.kicker ("Passkeys on this computer"));
        foreach (var h in all) {
            var one = h;
            var words = new Gtk.Label ("%s on %s".printf (h.title, h.rp));
            words.xalign = 0;
            words.hexpand = true;
            words.ellipsize = Pango.EllipsizeMode.END;
            var drop = new Gtk.Button.from_icon_name ("user-trash-symbolic");
            drop.add_css_class ("flat");
            drop.tooltip_text = "Remove";
            drop.update_property (Gtk.AccessibleProperty.LABEL, "Remove the passkey for " + words.label, -1);
            drop.clicked.connect (() => remove_passkey.begin (one));
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            row.margin_start = 12;
            row.margin_end = 6;
            row.append (words);
            row.append (drop);
            passkeys.append (row);
        }
    }

    internal async void remove_passkey (Keys.Held h) {
        if (!app.self_test && (yield Crimson.ask (this, "Remove the passkey for %s on %s?".printf (h.title, h.rp),
            "It can't be brought back. Make sure that you can sign in there another way first.", { "Cancel", "Remove" }, 0, 1, true)) != 1) return;
        try { yield app.keys.safe.remove (h); }
        catch (Error e) {
            printerr ("online: the keyring: %s\n", e.message);
            Crimson.tell.begin (this, "The passkey wasn't removed", "The keyring didn't open.");
        }
        yield show_passkeys ();
    }

    private void show_quiet () {
        Gtk.Widget? old;
        while ((old = quiet.get_first_child ()) != null) quiet.remove (old);
        var sites = app.store.refused ("passwords");
        quiet.visible = sites.length > 0;
        if (sites.length == 0) return;
        quiet.append (Crimson.kicker ("Never asked about"));
        foreach (unowned string s in sites) {
            var name = s;
            var words = new Gtk.Label (name);
            words.xalign = 0;
            words.hexpand = true;
            words.ellipsize = Pango.EllipsizeMode.END;
            var again = Crimson.pill ("Ask Again");
            again.add_css_class ("small-key");
            again.update_property (Gtk.AccessibleProperty.LABEL, "Ask again about " + name, -1);
            again.clicked.connect (() => { app.store.set_permission (name, "passwords", true); show_quiet (); });
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            row.append (words);
            row.append (again);
            quiet.append (row);
        }
    }

    /// Marked as a password, so the desktop's clipboard history leaves it out.
    internal void copy (Login l) {
        Value text = l.password;
        get_clipboard ().set_content (new Gdk.ContentProvider.union ({ new Gdk.ContentProvider.for_value (text),
            new Gdk.ContentProvider.for_bytes ("x-kde-passwordManagerHint", new Bytes ("secret".data)) }));
        announce ("Password copied", Gtk.AccessibleAnnouncementPriority.MEDIUM);
    }

    internal async void remove_one (Login l, string name) {
        if (!app.self_test && (yield Crimson.ask (this, "Remove the password for %s?".printf (name), "It can't be brought back.", { "Cancel", "Remove" }, 0, 1, true)) != 1) return;
        try { yield app.passwords.vault.remove (l.site, l.user); }
        catch (Error e) {
            printerr ("online: the keyring: %s\n", e.message);
            Crimson.tell.begin (this, "The password wasn't removed", "The keyring didn't open.");
            return;
        }
        yield fill ();
    }

    /// For the self-test: the sites and names listed.
    public string rows () {
        var out = new StringBuilder ();
        for (int i = 0; list.get_row_at_index (i) != null; i++) out.append (((Row) list.get_row_at_index (i)).text + "\n");
        return out.str;
    }
}

}

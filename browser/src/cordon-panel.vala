// SPDX-License-Identifier: GPL-3.0-or-later
// Cordon's panel (blocker/): what it did on this page, and what it may do here, in the browser's own controls. It stands
// in for the popup that comes with uBlock Origin, and asks Cordon the same questions by the same way in as that does.

namespace Online.Ext {

/// One question to Cordon, as from a page of its own.
private async Json.Object? ask_cordon (Extension x, string js, VariantDict v) throws Error {
    if (x.background == null) throw new IOError.CLOSED ("Cordon isn't running");
    var got = yield x.background.call_async_javascript_function ("""
        if (typeof vAPI !== 'object' || !vAPI.messaging) return null;       // still starting
        const ask = msg => vAPI.messaging.onDispatch({ channel: 'popupPanel', msg }, { origin: location.origin, url: location.href });
        """ + js, -1, v.end (), null, null, null);
    if (!got.is_string ()) return null;
    var p = new Json.Parser ();
    p.load_from_data (got.to_string ());
    return Manifest.as_object (p.get_root ());
}

public class CordonPanel : Gtk.Box {
    /// The switches: uBlock Origin's name for each, ours, and whether on means the same as there.
    private const string[,] KINDS = {
        { "no-cosmetic-filtering", "Hide what's left of ads", "" },
        { "no-popups", "Stop pop-ups", "yes" },
        { "no-large-media", "Stop large pictures and video", "yes" },
        { "no-remote-fonts", "Stop web fonts", "yes" },
        { "no-scripting", "Stop scripts", "yes" }
    };

    /// It's done with, and the popover can go.
    public signal void done ();
    /// uBlock Origin's own popup is wanted: it has the rules for each site.
    public signal void rules ();

    private unowned App app;
    private Extension x;
    private weak Tab tab;
    private Gtk.Label site = new Gtk.Label ("");
    private Gtk.Label state = Crimson.muted ("");
    private Gtk.Switch power = new Gtk.Switch ();
    private Gtk.Label[] figures = {};
    private Gtk.Label total = Crimson.muted ("");
    private Gtk.Button[] tools = {};
    private Gtk.Switch[] kinds = {};
    private Gtk.Box here = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
    private Gtk.Box again = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
    private Gtk.Label why = Crimson.muted ("");
    private Gtk.Button more = Crimson.word_key ("Rules for Each Site…");
    private bool filling;
    private bool has_rules;
    private string page = "";
    private string host = "";
    private uint timer;
    /// All but the top and the line about loading again: the sites take its place.
    private Gtk.Box front = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
    private Gtk.Button reached = new Gtk.Button ();
    private Gtk.Label reached_words = new Gtk.Label ("Sites This Page Reaches");
    public CordonSites sites { get; private set; }

    public CordonPanel (App app, Extension x, Tab tab) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 14);
        this.app = app;
        this.x = x;
        this.tab = tab;
        add_css_class ("cordon");
        width_request = 344;

        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        top.append (picture (x, 30));
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
        words.hexpand = true;
        site.xalign = 0;
        site.ellipsize = Pango.EllipsizeMode.START;         // the end of it says whose it is
        site.max_width_chars = 24;
        site.add_css_class ("cordon-site");
        words.append (site);
        words.append (state);
        top.append (words);
        power.valign = Gtk.Align.CENTER;
        power.update_property (Gtk.AccessibleProperty.LABEL, "Block on this site", -1);
        power.notify["active"].connect (() => { if (!filling) trust.begin (); });
        by_space (power);
        Crimson.glass_switch (power);
        top.append (power);
        append (top);

        var lcd = Crimson.lcd ({ "Blocked", "Of all", "Sites reached" }, { "0", "0%", "0/0" });
        lcd.halign = Gtk.Align.FILL;
        for (var c = lcd.get_first_child (); c != null; c = c.get_next_sibling ()) { c.hexpand = true; figures += (Gtk.Label) c.get_last_child (); }
        front.append (lcd);
        total.add_css_class ("caption");
        front.append (total);

        var go = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        reached_words.hexpand = true;
        reached_words.xalign = 0;
        go.append (reached_words);
        go.append (new Gtk.Image.from_icon_name ("go-next-symbolic"));
        Crimson.key_round (reached, go, 10);
        reached.add_css_class ("cordon-more");
        reached.add_css_class ("quiet");
        reached.update_property (Gtk.AccessibleProperty.LABEL, "Sites This Page Reaches", -1);
        reached.clicked.connect (() => show_sites (true));
        front.append (reached);
        sites = new CordonSites (app, x, tab);
        sites.visible = false;
        sites.left.connect (() => { show_sites (false); reached.grab_focus (); });
        sites.changed.connect (() => look.begin ());

        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        row.homogeneous = true;
        row.append (tool ("edit-cut-symbolic", "Hide Once", "Choose something to hide on this page until it's loaded again", () => pick.begin (true)));
        row.append (tool ("color-select-symbolic", "Always Hide", "Choose something to hide on this site from now on", () => pick.begin (false)));
        row.append (tool ("view-list-symbolic", "Log", "See what this page asks for, and what happens to it", () => open_page ("logger-ui.html#_+%d".printf (this.tab != null ? this.tab.seat.number : 0))));
        row.append (tool ("preferences-system-symbolic", "Settings", "Cordon's lists, rules and settings", () => open_page (x.manifest.options)));
        front.append (row);

        here.append (Crimson.kicker ("On this site"));
        for (int i = 0; i < KINDS.length[0]; i++) {
            var line = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
            var l = new Gtk.Label (KINDS[i, 1]);
            l.xalign = 0;
            l.hexpand = true;
            var s = new Gtk.Switch ();
            s.valign = Gtk.Align.CENTER;
            s.update_property (Gtk.AccessibleProperty.LABEL, KINDS[i, 1], -1);
            int n = i;
            s.notify["active"].connect (() => { if (!filling) turn.begin (n); });
            by_space (s);
            Crimson.glass_switch (s);
            kinds += s;
            line.append (l);
            line.append (s);
            here.append (line);
        }
        front.append (here);
        append (front);
        append (sites);

        why.hexpand = true;
        why.max_width_chars = 24;
        why.valign = Gtk.Align.CENTER;
        again.append (why);
        var load = Crimson.pill ("Reload", true);
        load.valign = Gtk.Align.CENTER;
        load.clicked.connect (() => reload.begin ());
        again.append (load);
        again.visible = false;
        append (again);

        more.add_css_class ("quiet");
        more.halign = Gtk.Align.CENTER;
        more.visible = false;
        more.clicked.connect (() => rules ());
        append (more);

        map.connect (() => { look.begin (); timer = Timeout.add (1500, () => { look.begin (); return Source.CONTINUE; }); });
        unmap.connect (() => { if (timer != 0) Source.remove (timer); timer = 0; });
    }

    /// In a popover GTK's switches take Enter and not Space.
    internal static void by_space (Gtk.Switch s) {
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((key, code, mods) => {
            if (key != Gdk.Key.space && key != Gdk.Key.KP_Space) return false;
            ((Gtk.Switch) keys.widget).activate ();
            return true;
        });
        s.add_controller (keys);
    }

    private delegate void Act ();

    private Gtk.Button tool (string icon, string name, string tip, owned Act act) {
        var b = new Gtk.Button ();
        var in_it = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        var i = new Gtk.Image.from_icon_name (icon);
        i.accessible_role = Gtk.AccessibleRole.PRESENTATION;
        in_it.append (i);
        in_it.append (new Gtk.Label (name));
        Crimson.key_round (b, in_it, 10);
        b.add_css_class ("cordon-tool");
        b.tooltip_text = tip;
        b.update_property (Gtk.AccessibleProperty.LABEL, name, Gtk.AccessibleProperty.DESCRIPTION, tip, -1);
        b.clicked.connect (() => act ());
        tools += b;
        return b;
    }

    public void show_sites (bool on) {
        front.visible = !on;
        more.visible = !on && has_rules;
        sites.visible = on;
        if (!on) return;
        sites.look.begin ();
        sites.start ();
    }

    /// Where the keyboard starts.
    public void start () { if (power.sensitive) power.grab_focus (); else tools[3].grab_focus (); }

    /// For the self-test.
    public string in_words () {
        var s = "%s|%s|%s".printf (site.label, power.active ? "on" : "off", state.label);
        foreach (var f in figures) s += "|" + f.label;
        foreach (var k in kinds) s += k.active ? "|yes" : "|no";
        return s + (again.visible ? "|reload" : "|");
    }
    public Gtk.Switch switch_at (int i) { return i < 0 ? power : kinds[i]; }

    // ── what Cordon says ──

    private const string LOOK = """
        const d = await ask({ what: 'getPopupData', tabId: tab });
        const sites = new Map();
        for (const [name, h] of Object.entries(d.hostnameDict || {})) if (name !== '*') sites.set(h.domain, sites.get(h.domain) || h.counts.allowed.any > 0);
        const c = d.pageCounts || { blocked: { any: 0 }, allowed: { any: 0 } };
        return JSON.stringify({ page: d.pageURL || '', host: d.pageHostname || '', web: /^https?:/.test(d.rawURL || ''), trusted: !!d.isTrustedSite,
            blocked: c.blocked.any, all: c.blocked.any + c.allowed.any, sites: sites.size, reached: [...sites.values()].filter(Boolean).length,
            ever: d.globalBlockedRequestCount || 0, late: !!d.hasUnprocessedRequest, own: d.userFiltersAreEnabled !== false, rules: !!d.advancedUserEnabled,
            on: [d.noCosmeticFiltering, d.noPopups, d.noLargeMedia, d.noRemoteFonts, d.noScripting].map(Boolean) });
        """;

    private VariantDict about_tab () {
        var v = new VariantDict ();
        v.insert ("tab", "d", (double) (tab != null ? tab.seat.number : 0));
        return v;
    }

    private async void look () {
        Json.Object? o = null;
        try { o = yield ask_cordon (x, LOOK, about_tab ()); } catch (Error e) { printerr ("online: Cordon's panel: %s\n", e.message); }
        if (o == null) {
            site.label = "Cordon";
            state.label = x.background == null ? "It isn't running" : "It's still starting";
            can (false, false);
            return;
        }
        filling = true;
        page = o.get_string_member ("page");
        host = o.get_string_member ("host");
        bool web = o.get_boolean_member ("web"), on = web && !o.get_boolean_member ("trusted");
        site.label = web ? shown (host) : "Cordon";
        state.label = !web ? "Nothing to block on this page" : on ? "Blocking on this site" : "Off on this site";
        power.active = on;
        can (web, on);
        tools[1].sensitive = on && o.get_boolean_member ("own");
        int64 blocked = o.get_int_member ("blocked"), all = o.get_int_member ("all");
        figures[0].label = blocked > 9999 ? "9999+" : blocked.to_string ();
        figures[1].label = "%d%%".printf (all > 0 ? (int) (blocked * 100 / all) : 0);
        figures[2].label = "%d/%d".printf ((int) o.get_int_member ("reached"), (int) o.get_int_member ("sites"));
        total.label = "%'lld blocked since it was added".printf (o.get_int_member ("ever"));
        var had = o.get_array_member ("on");
        for (int i = 0; i < kinds.length; i++) kinds[i].active = had.get_boolean_element (i) == (KINDS[i, 2] != "");
        has_rules = o.get_boolean_member ("rules");
        more.visible = has_rules && front.visible;
        reached.sensitive = web;
        if (sites.visible) sites.look.begin ();
        bool late = o.get_boolean_member ("late"), changed = tab != null && tab.seat.stale;
        again.visible = web && (changed || late);
        why.label = changed ? "The page follows once it's loaded again." : "Some of this page loaded before Cordon was ready.";
        filling = false;
        app.happened ("cordon");
    }

    private static string shown (string host) { return Hostname.to_unicode (host) ?? host; }

    private void can (bool web, bool on) {
        power.sensitive = web;
        here.sensitive = on;
        tools[0].sensitive = tools[1].sensitive = on;
        tools[2].sensitive = web;
    }

    // ── what it's told ──

    private async void tell (string js, VariantDict v) {
        try { yield ask_cordon (x, js, v); } catch (Error e) { yield Crimson.tell (get_root () as Gtk.Window, "Cordon didn't do that", e.message); }
    }

    private async void trust () {
        var v = about_tab ();
        v.insert ("page", "s", page);
        v.insert ("off", "s", power.active ? "" : "yes");           // (it takes no booleans)
        if (tab != null) tab.seat.stale = !tab.seat.stale;
        yield tell ("await ask({ what: 'toggleTrustedStatus', url: page, scope: '', state: off !== '', tabId: tab });", v);
        yield look ();
    }

    private async void turn (int i) {
        var v = about_tab ();
        v.insert ("name", "s", KINDS[i, 0]);
        v.insert ("host", "s", host);
        v.insert ("on", "s", kinds[i].active == (KINDS[i, 2] != "") ? "yes" : "");
        // hiding follows at once
        if (i > 0 && tab != null) tab.seat.stale = true;
        yield tell ("await ask({ what: 'toggleHostnameSwitch', name, hostname: host, state: on !== '', tabId: tab, persist: true });", v);
        yield look ();
    }

    private async void reload () {
        yield tell ("await ask({ what: 'dismissUnprocessedRequest', tabId: tab });", about_tab ());
        if (tab != null) tab.view.reload_bypass_cache ();
        again.visible = false;
    }

    private async void pick (bool once) {
        var v = about_tab ();
        v.insert ("once", "s", once ? "yes" : "");
        done ();
        if (tab != null) tab.view.grab_focus ();
        yield tell ("await ask({ what: 'launchElementPicker', tabId: tab, zap: once !== '' });", v);
    }

    private void open_page (string path) {
        done ();
        app.show_extension_page (x, path);
    }
}

}

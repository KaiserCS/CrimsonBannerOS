// SPDX-License-Identifier: GPL-3.0-or-later
// The sites a page reached, in Cordon's panel (cordon-panel.vala): what each was for, where Cordon's lists know, what came of it,
// and a switch to stop one here. The engine is asked and told as uBlock Origin's own pages do it, by its own modules, unchanged.
namespace Online.Ext {

/// A few of a page's requests to one place, to look up what it's for. They're kept while the page is open, and only in memory.
public class Asked : Object {
    public const int MOST = 6;
    public GenericArray<string> kinds = new GenericArray<string> ();        // of all of them
    public GenericArray<string> urls = new GenericArray<string> ();
    public GenericArray<string> types = new GenericArray<string> ();        // one for each of urls

    public bool has_kind (string type) { return kinds.find_with_equal_func (type, str_equal); }
    public void add (string url, string type) {
        if (!has_kind (type)) kinds.add (type);
        if (urls.length >= MOST || url.length > 2000 || urls.find_with_equal_func (url, str_equal)) return;
        urls.add (url);
        types.add (type);
    }
}

public class CordonSites : Gtk.Box {
    /// Back to the rest of the panel.
    public signal void left ();
    /// One was stopped here, or isn't any more.
    public signal void changed ();

    private unowned App app;
    private Extension x;
    private weak Tab tab;
    private Gtk.Label words = Crimson.muted ("");
    private Gtk.Box list = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Button back = new Gtk.Button.from_icon_name ("go-previous-symbolic");
    private Site[] sites = {};
    private HashTable<string, string> purposes = new HashTable<string, string> (str_hash, str_equal);
    private string shown = "";
    private bool looking;
    private bool telling;

    private class Site : Object {
        public string name;
        public int blocked;
        public int allowed;
        public bool own;
        public bool stopped;
        public string[] hosts = {};
        public Gtk.Switch? stop;
        public Gtk.Label? line;
    }

    public CordonSites (App app, Extension x, Tab? tab) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 10);
        this.app = app;
        this.x = x;
        this.tab = tab;
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        back.add_css_class ("flat");
        back.tooltip_text = "Back";
        back.update_property (Gtk.AccessibleProperty.LABEL, "Back", -1);
        back.clicked.connect (() => left ());
        top.append (back);
        var name = Crimson.kicker ("Sites this page reaches");
        name.hexpand = true;
        name.valign = Gtk.Align.CENTER;
        top.append (name);
        var stop = Crimson.muted ("Stop");
        stop.valign = Gtk.Align.CENTER;
        stop.margin_end = 12;
        top.append (stop);
        append (top);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.propagate_natural_height = true;
        scroll.max_content_height = 380;
        scroll.child = list;
        append (scroll);
        words.wrap = true;
        words.xalign = 0;
        words.max_width_chars = 40;
        append (words);
    }

    public void start () { back.grab_focus (); }

    // ── what Cordon knows ──

    /// The person's own filter for a site they stopped. It covers every part of that site, and only on this one.
    private const string LINE = "const line = s => `||${s}^$important,domain=${page}`;\n";
    private const string SITES = """
        const d = await ask({ what: 'getPopupData', tabId: tab }), page = d.pageHostname || '';
        """ + LINE + """
        const { default: engine } = await import(location.origin + '/js/background.js');
        const mine = new Set(((await engine.loadUserFilters()).content || '').split('\n').map(l => l.trim()));
        const sites = {};
        for (const [name, h] of Object.entries(d.hostnameDict || {})) {
            if (name === '*' || !h.domain) continue;
            const s = sites[h.domain] ||= { name: h.domain, blocked: 0, allowed: 0, hosts: [], own: name === page || h.domain === d.pageDomain, stopped: mine.has(line(h.domain)) };
            s.blocked += h.counts.blocked?.any || 0; s.allowed += h.counts.allowed?.any || 0; s.hosts.push(name); s.own ||= name === page;
        }
        return JSON.stringify({ sites: Object.values(sites), can: d.userFiltersAreEnabled !== false && !d.isTrustedSite });
        """;

    /// Which lists have a request in them, by the lists' own names and groups. (One a list makes an exception for counts as not listed.)
    private const string PURPOSE = """
        const { default: engine } = await import(location.origin + '/js/background.js');
        const { staticFilteringReverseLookup: lookup } = await import(location.origin + '/js/reverselookup.js');
        const nets = engine.staticNetFilteringEngine, got = new Set();
        for (const [url, type] of JSON.parse(asked)) {
            if (nets.matchRequest(engine.filteringContext.duplicate().setURL(url).setDocOriginFromURL(at).setType(type)) !== 1) continue;
            const raw = nets.toLogData()?.raw, found = raw && await lookup.fromNetFilter(raw);
            for (const l of found?.[raw] || []) { got.add(l.assetKey); got.add('group:' + (engine.availableFilterLists[l.assetKey]?.group || '')); }
        }
        return JSON.stringify({ lists: [...got] });
        """;

    /// What a list is about, by its name or its group, the plainest first.
    private const string[,] ABOUT = {
        { "group:malware", "Known to be harmful" }, { "ublock-badware", "Known to be harmful" },
        { "group:privacy", "Tracking" }, { "ublock-privacy", "Tracking" },
        { "group:ads", "Adverts" }, { "ublock-filters", "Adverts" }, { "plowe-0", "Adverts and tracking" }, { "group:multipurpose", "Adverts and tracking" },
        { "group:annoyances", "Extras such as social buttons and notices" }
    };
    private const string[,] KINDS = {
        { "script", "scripts" }, { "image", "pictures" }, { "stylesheet", "styles" }, { "font", "fonts" }, { "media", "sound and video" },
        { "sub_frame", "pages inside this one" }, { "xmlhttprequest", "data" }
    };

    private VariantDict about_tab () {
        var v = new VariantDict ();
        v.insert ("tab", "d", (double) (tab != null ? tab.seat.number : 0));
        return v;
    }

    /// Again every moment while the panel's open: a page goes on asking.
    public async void look () {
        if (looking || telling || tab == null) return;
        looking = true;
        Json.Object? o = null;
        try { o = yield ask_cordon (x, SITES, about_tab ()); } catch (Error e) { printerr ("online: the sites a page reached: %s\n", e.message); }
        if (o != null && !telling) {
            show_sites (o);
            foreach (var s in sites) if (!s.own && !purposes.contains (s.name) && tab != null) yield learn (s);
            app.happened ("cordon sites");
        } else if (o == null) words.label = "Cordon is still starting.";
        looking = false;
    }

    private async void learn (Site s) {
        var asked = new Json.Array ();
        string kinds = "";
        foreach (unowned string h in s.hosts) {
            var a = tab.seat.asked[h];
            if (a == null) continue;
            for (int i = 0; i < a.urls.length && asked.get_length () < 12; i++) {
                var one = new Json.Array ();
                one.add_string_element (a.urls[i]);
                one.add_string_element (a.types[i]);
                asked.add_array_element (one);
            }
            for (int i = 0; i < KINDS.length[0]; i++)
                if (a.has_kind (KINDS[i, 0]) && !(KINDS[i, 1] in kinds)) kinds += (kinds != "" ? ", " : "") + KINDS[i, 1];
        }
        string about = "";
        if (asked.get_length () > 0) {
            var n = new Json.Node (Json.NodeType.ARRAY);
            n.set_array (asked);
            var v = new VariantDict ();
            v.insert ("asked", "s", Json.to_string (n, false));
            v.insert ("at", "s", tab.shown_uri);
            try {
                var o = yield ask_cordon (x, PURPOSE, v);
                if (o != null) about = said_by (o.get_array_member ("lists"));
            } catch (Error e) { printerr ("online: what a site is for: %s\n", e.message); }
        }
        purposes[s.name] = (about != "" ? about : "Not on the lists") + (kinds != "" ? ": " + kinds : "");
        if (s.line != null) s.line.label = line_of (s);
    }

    private static string said_by (Json.Array lists) {
        for (int i = 0; i < ABOUT.length[0]; i++) for (uint k = 0; k < lists.get_length (); k++) if (lists.get_string_element (k) == ABOUT[i, 0]) return ABOUT[i, 1];
        return "";
    }

    // ── showing it ──

    private string line_of (Site s) {
        var about = s.own ? "The site you're on" : purposes[s.name] ?? "Looking it up…";
        if (s.stopped) return about + ". You stopped it here";
        if (s.blocked == 0 || s.allowed == 0) return about;
        return about + ". %d of %d stopped".printf (s.blocked, s.blocked + s.allowed);
    }

    private void show_sites (Json.Object o) {
        Site[] got = {};
        var key = new StringBuilder ();
        foreach (var n in o.get_array_member ("sites").get_elements ()) {
            var one = n.get_object ();
            var s = new Site ();
            s.name = one.get_string_member ("name");
            s.blocked = (int) one.get_int_member ("blocked");
            s.allowed = (int) one.get_int_member ("allowed");
            s.own = one.get_boolean_member ("own");
            s.stopped = one.get_boolean_member ("stopped");
            string[] hosts = {};
            foreach (var h in one.get_array_member ("hosts").get_elements ()) hosts += h.get_string ();
            s.hosts = hosts;
            got += s;
        }
        // this site, then those that were reached, then those that weren't
        for (int i = 1; i < got.length; i++) for (int k = i; k > 0 && before (got[k], got[k - 1]); k--) { var t = got[k]; got[k] = got[k - 1]; got[k - 1] = t; }
        bool can = o.get_boolean_member ("can"), private_page = tab.in_private;
        foreach (var s in got) key.append ("%s %d %s %s\n".printf (s.name, s.allowed > 0 ? 1 : 0, s.stopped.to_string (), can.to_string ()));
        words.label = got.length == 0 ? "None yet." : private_page ? "Sites can't be stopped from a private window: which ones you stop is saved." :
            !can ? "To stop a site here, blocking has to be on for this site, and “My filters” on in Cordon's settings." : "";
        words.visible = words.label != "";
        if (key.str == shown) {                 // the same rows: only what they say is new, and the keyboard stays where it is
            for (int i = 0; i < got.length; i++) {
                got[i].line = sites[i].line;
                got[i].stop = sites[i].stop;
                got[i].line.label = line_of (got[i]);
            }
            sites = got;
            return;
        }
        shown = key.str;
        string kept = "";                       // the switch the keyboard is on
        foreach (var s in sites) if (s.stop != null && s.stop.has_focus) kept = s.name;
        sites = got;
        Gtk.Widget? old;
        while ((old = list.get_first_child ()) != null) list.remove (old);
        foreach (var s in sites) {
            list.append (row (s, can && !private_page));
            if (s.name == kept && s.stop != null) s.stop.grab_focus ();
        }
    }

    private static bool before (Site a, Site b) {
        if (a.own != b.own) return a.own;
        if ((a.allowed > 0) != (b.allowed > 0)) return a.allowed > 0;
        return strcmp (a.name, b.name) < 0;
    }

    private Gtk.Widget row (Site s, bool can) {
        var name = new Gtk.Label (Hostname.to_unicode (s.name) ?? s.name);
        name.xalign = 0;
        name.ellipsize = Pango.EllipsizeMode.START;
        name.max_width_chars = 24;
        name.tooltip_text = string.joinv ("\n", s.hosts);
        s.line = Crimson.muted (line_of (s));
        s.line.xalign = 0;
        s.line.wrap = true;
        s.line.max_width_chars = 32;
        s.line.add_css_class ("caption");
        var both = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
        both.hexpand = true;
        both.append (name);
        both.append (s.line);
        var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        r.add_css_class ("cordon-reached");
        r.append (both);
        if (s.own) return r;
        if (s.allowed == 0 && !s.stopped) {     // the lists have done it already
            var done = Crimson.badge ("Stopped");
            r.append (done);
            return r;
        }
        s.stop = new Gtk.Switch ();
        s.stop.valign = Gtk.Align.CENTER;
        s.stop.active = s.stopped;
        s.stop.sensitive = can;
        s.stop.update_property (Gtk.AccessibleProperty.LABEL, "Stop " + name.label + " on this site", -1);
        CordonPanel.by_space (s.stop);
        var site = s.name;
        s.stop.notify["active"].connect ((w, p) => tell.begin (site, ((Gtk.Switch) w).active));
        r.append (s.stop);
        return r;
    }

    // ── stopping one ──

    private const string STOP = """
        const d = await ask({ what: 'getPopupData', tabId: tab }), page = d.pageHostname;
        """ + LINE + """
        const { default: engine } = await import(location.origin + '/js/background.js');
        const { staticFilteringReverseLookup: lookup } = await import(location.origin + '/js/reverselookup.js');
        const text = (await engine.loadUserFilters()).content || '', all = text.split('\n'), there = all.some(l => l.trim() === line(site));
        if (stop !== '' && !there) await engine.appendUserFilters(line(site), {});
        if (stop === '' && there) { await engine.saveUserFilters(all.filter(l => l.trim() !== line(site)).join('\n')); await engine.loadFilterLists(); }
        lookup.resetLists();
        return '{}';
        """;

    private async void tell (string site, bool stop) {
        telling = true;
        list.sensitive = false;                 // (taking one off has the lists read again, which takes a moment)
        var v = about_tab ();
        v.insert ("site", "s", site);
        v.insert ("stop", "s", stop ? "yes" : "");
        string? why = null;
        try { yield ask_cordon (x, STOP, v); } catch (Error e) { why = e.message; }
        list.sensitive = true;
        telling = false;
        shown = "";
        if (why == null) {
            if (tab != null) tab.seat.stale = true;
            changed ();
        } else yield Crimson.tell (get_root () as Gtk.Window, "Cordon didn't do that", why);
        yield look ();
        foreach (var s in sites) if (s.name == site && s.stop != null) s.stop.grab_focus ();
    }

    /// For the self-test.
    public string in_words () {
        var s = "";
        foreach (var one in sites) s += "%s (%s)%s|".printf (one.name, one.line.label, one.stop == null ? "" : one.stop.active ? " on" : " off");
        return s;
    }
    public void press (string site) { foreach (var s in sites) if (s.name == site && s.stop != null) s.stop.active = !s.stop.active; }
}

}

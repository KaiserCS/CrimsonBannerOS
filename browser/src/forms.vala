// SPDX-License-Identifier: GPL-3.0-or-later
// Filling in names and addresses. data/forms.js finds the boxes, in a script world the page can't reach, and form-model.vala keeps the
// addresses. It holds to what passwords.vala does: nothing goes in until the person chooses it from the browser's own list, only over
// an encrypted connection, and not in frames. The list says what will go in, so a page can't quietly ask for more.
namespace Online.Forms {

private const string WORLD = "crimson-forms";

public class FormDesk : Object {
    public AddressBook book { get; private set; }
    private unowned App app;
    private string script;
    private weak AddressWindow? window;
    /// Those the person didn't want kept, until the browser closes.
    internal GenericSet<string> refused = new GenericSet<string> (str_hash, str_equal);

    public FormDesk (App app, string file) {
        this.app = app;
        book = new AddressBook (file);
        try { script = (string) resources_lookup_data ("/org/redstaros/Online/forms.js", ResourceLookupFlags.NONE).get_data (); }
        catch (Error e) { error ("%s", e.message); }
    }

    /// A new tab. Before the runner settles its scripts (extensions.vala).
    public FormSeat follow (Tab t) {
        var seat = new FormSeat (app, t);
        t.seat.scripts.add (new WebKit.UserScript.for_world (script, WebKit.UserContentInjectedFrames.TOP_FRAME, WebKit.UserScriptInjectionTime.START, WORLD, null, null));
        return seat;
    }

    public void show_all (Gtk.Window over) {
        var w = window;
        if (w == null) {
            w = new AddressWindow (app, over);
            window = w;
            w.close_request.connect (() => { window = null; return false; });
        }
        w.present ();
    }
    internal void changed () { if (window != null) window.show_list (); }
    /// For the self-test.
    public AddressWindow? open_window { get { return window; } }
}

/// What the browser knows of forms, in one tab.
public class FormSeat : Object {
    /// The line over the page that offers to save.
    public OfferBar bar { get; private set; }
    private unowned App app;
    private weak Tab tab;
    private PageList list;
    private GenericArray<Address> known = new GenericArray<Address> ();       // those in the list
    private int pages_since;

    public FormSeat (App app, Tab tab) {
        this.app = app;
        this.tab = tab;
        bar = new OfferBar (this);
        list = new PageList (tab, "Saved addresses");
        list.chosen.connect ((i) => { if (i < known.length) fill.begin (known[i]); else if (this.tab != null) this.app.forms.show_all (this.tab.window); });
        Signal.connect_object (tab.seat.ucm, "script-message-received::crimson_form", (Callback) got, this, 0);
        tab.seat.ucm.register_script_message_handler ("crimson_form", WORLD);
    }

    private static void got (WebKit.UserContentManager ucm, JSC.Value value, FormSeat self) { if (value.is_string ()) self.hear (value.to_string ()); }

    internal void hear (string message) {
        if (message.length > 64 * 1024) return;
        Json.Object? o = null;
        try {
            var p = new Json.Parser ();
            p.load_from_data (message);
            if (p.get_root () != null && p.get_root ().get_node_type () == Json.NodeType.OBJECT) o = p.get_root ().get_object ();
        } catch (Error e) { }
        var t = tab;
        // (one from the page before, or from a page's process that's been taken over)
        if (o == null || t == null || t.trusted_site () == "" || o.get_string_member_with_default ("site", "") != t.trusted_site ()) return;
        switch (o.get_string_member_with_default ("op", "")) {
        case "at": show_choices (t, o); break;
        case "away": list.put_away (false); break;
        case "sent":
            var typed = o.get_member ("typed");
            if (typed != null && typed.get_node_type () == Json.NodeType.OBJECT) offer (t, Address.typed (typed.get_object ()));
            break;
        }
    }

    /// Another page is there.
    public void went () {
        list.put_away (true);
        // the offer outlasts the page it's about, though not the next few
        if (bar.visible && ++pages_since > 3) bar.dismiss ();
    }
    public bool key (uint key) { return list.key (key); }
    /// The tab is closing.
    public void shut () { list.shut (); }

    // ── putting one in ──

    private void show_choices (Tab t, Json.Object o) {
        var boxes = o.get_member ("boxes");
        if (!t.in_front || boxes == null || boxes.get_node_type () != Json.NodeType.ARRAY) return;
        string[] kinds = {}, names = {}, lines = {};
        foreach (var n in boxes.get_array ().get_elements ()) if (n.get_value_type () == typeof (string)) kinds += n.get_string ();
        known = new GenericArray<Address> ();
        foreach (var a in app.forms.book.all) {
            known.add (a);
            names += a.title ();
            lines += a.line () != "" && a.line () != a.title () ? a.line () : a["email"] != "" ? a["email"] : a["phone"];
        }
        var words = words_for (kinds);
        if (known.length == 0 || words == "") return;
        if (!list.show_for (PageList.box_in (o), "Fills in " + words, "contact-new-symbolic", names, lines, "Addresses…")) return;
        ((BrowserWindow) t.window).say ("%s. It fills in %s. Press Down to choose".printf (known.length == 1 ? "1 saved address" : "%d saved addresses".printf (known.length), words));
        app.happened ("addresses-shown");
    }

    internal async void fill (Address chosen) {
        var t = tab;
        var site = t != null ? t.trusted_site () : "";
        if (site == "") return;
        t.view.grab_focus ();
        var put = new VariantDict ();
        put.insert_value ("site", site);
        put.insert_value ("address", chosen.to_page ());
        try {
            var done = (yield t.view.call_async_javascript_function ("return crimsonFillForm(site, address)", -1, put.end (), WORLD, null)).to_string ();
            var w = t.window as BrowserWindow;
            int n = int.parse (done);
            if (w != null && !t.gone) w.say (n > 0 ? (n == 1 ? "1 box filled in" : "%d boxes filled in".printf (n))
                : done == "not encrypted" ? "Not filled in: this page would send it without encryption" : "Nothing was filled in");
            app.happened ("address-filled");
        } catch (Error e) { printerr ("online: forms: %s\n", e.message); }
    }

    // ── saving one ──

    private void offer (Tab t, Address one) {
        if (t.in_private || !app.store.settings ().save_addresses || !one.whole || app.forms.book.has (one) || app.forms.refused.contains (one.sameness ())) return;
        pages_since = 0;
        bar.ask (one);
        if (t.in_front) ((BrowserWindow) t.window).say (bar.shown_words);
        app.happened ("address-offered");
    }

    internal void save (Address one) {
        try {
            app.forms.book.save (one);
            app.forms.changed ();
            bar.dismiss ();
            if (tab != null && !tab.gone) ((BrowserWindow) tab.window).say ("Address saved");
        } catch (Error e) {
            printerr ("online: addresses: %s\n", e.message);
            bar.failed ();
        }
    }
    internal void refuse (Address one) {
        app.forms.refused.add (one.sameness ());
        bar.dismiss ();
    }
    internal void back_to_page () { if (tab != null && !tab.gone) tab.view.grab_focus (); }

    /// For the self-test: who's in the list and what it says over them, and choosing one.
    public string listed {
        owned get {
            if (!list.up) return "";
            var s = new StringBuilder (list.above);
            foreach (var a in known) s.append ("|" + a.title ());
            return s.str;
        }
    }
    public void choose (int i) { list.choose (i); }
}

/// "Save the address of Ana Ruiz, 12 Long Street, for other forms?", over the page.
public class OfferBar : Gtk.Box {
    private weak FormSeat seat;
    private Address? one;
    private Gtk.Label words = new Gtk.Label (null);
    private Gtk.Button yes = Crimson.pill ("Save", true);
    private Gtk.Button no = Crimson.pill ("Not Now");
    public string shown_words { get { return visible ? words.label : ""; } }

    public OfferBar (FormSeat seat) {
        Object (orientation: Gtk.Orientation.HORIZONTAL, spacing: 8, visible: false);
        this.seat = seat;
        add_css_class ("copy-notice");
        words.xalign = 0;
        words.hexpand = true;
        words.wrap = true;
        words.wrap_mode = Pango.WrapMode.WORD_CHAR;
        append (new Gtk.Image.from_icon_name ("contact-new-symbolic"));
        append (words);
        foreach (var b in new Gtk.Button[] { no, yes }) {
            b.add_css_class ("small-key");
            b.valign = Gtk.Align.CENTER;
            append (b);
        }
        yes.clicked.connect (() => { if (one != null && this.seat != null) this.seat.save (one); });
        no.clicked.connect (() => { if (one != null && this.seat != null) this.seat.refuse (one); });
    }

    public void ask (Address one) {
        this.one = one;
        words.label = "Save the address of %s, %s, for other forms?".printf (one.name, one["street"].replace ("\n", ", "));
        visible = true;
    }

    /// Put away, and forgotten.
    public void dismiss () {
        visible = false;
        one = null;
        var w = get_root () as Gtk.Window;
        if (seat != null && w != null && w.focus_widget == null) seat.back_to_page ();
    }
    public void failed () { words.label = "The address wasn't saved. Its file can't be written."; }

    /// For the self-test.
    public void press (bool save) { if (save) yes.clicked (); else no.clicked (); }
}

/// Every address, to add, change or remove.
public class AddressWindow : Gtk.Window {
    private unowned App app;
    private Gtk.Box page = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.Box foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
    private Address? edited;
    private Gtk.Widget[] boxes = {};

    public AddressWindow (App app, Gtk.Window over) {
        Object (application: app, transient_for: over, title: "Addresses", default_width: 520, default_height: 600);
        this.app = app;
        add_css_class ("passwords");
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.child = page;
        var all = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        all.margin_start = all.margin_end = 18;
        all.margin_top = all.margin_bottom = 16;
        all.append (scroll);
        all.append (foot);
        foot.halign = Gtk.Align.END;
        child = Crimson.glass_page (this, all, null, foot);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if (k != Gdk.Key.Escape) return false;
            if (edited != null) { edited = null; show_list (); } else close ();
            return true;
        });
        ((Gtk.Widget) this).add_controller (keys);
        show_list ();
    }

    private void clear () {
        Gtk.Widget? old;
        while ((old = page.get_first_child ()) != null) page.remove (old);
        while ((old = foot.get_first_child ()) != null) foot.remove (old);
        boxes = {};
    }

    private Gtk.Button key (string name, bool main) {
        var b = Crimson.pill (name, main);
        foot.append (b);
        return b;
    }

    internal void show_list () {
        if (edited != null) return;                 // being typed in
        clear ();
        if (app.forms.book.all.length == 0)
            page.append (Crimson.empty_state ("contact-new-symbolic", "No saved addresses", "Add one here, or type it into a form: Crimson Online then offers to save it. They stay on this computer."));
        else {
            var list = new Gtk.ListBox ();
            list.selection_mode = Gtk.SelectionMode.NONE;
            foreach (var a in app.forms.book.all) list.append (row (a));
            page.append (list);
        }
        var add = key ("Add an Address…", true);
        add.clicked.connect (() => edit (new Address ()));
    }

    private Gtk.ListBoxRow row (Address a) {
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
        words.hexpand = true;
        words.valign = Gtk.Align.CENTER;
        var name = new Gtk.Label (a.title ());
        var line = Crimson.muted (a.line ());
        foreach (var l in new Gtk.Label[] { name, line }) {
            l.xalign = 0;
            l.wrap = false;
            l.ellipsize = Pango.EllipsizeMode.END;
            words.append (l);
        }
        var box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        box.append (words);
        var change = tool ("document-edit-symbolic", "Change", a.title ());
        change.clicked.connect (() => edit (a));
        var drop = tool ("user-trash-symbolic", "Remove", a.title ());
        drop.clicked.connect (() => remove_one.begin (a));
        box.append (change);
        box.append (drop);
        var r = new Gtk.ListBoxRow ();
        r.child = box;
        r.activatable = r.focusable = false;
        return r;
    }

    private static Gtk.Button tool (string icon, string word, string name) {
        var b = new Gtk.Button.from_icon_name (icon);
        b.valign = Gtk.Align.CENTER;
        b.add_css_class ("flat");
        b.tooltip_text = word;
        b.update_property (Gtk.AccessibleProperty.LABEL, "%s the address of %s".printf (word, name), -1);
        return b;
    }

    public void edit (Address a) {
        clear ();
        edited = a;
        Gtk.Widget[] all = {};
        for (int i = 0; i < FIELDS.length; i++) {
            var name = new Gtk.Label (LABELS[i]);
            name.xalign = 0;
            Gtk.Widget box;
            if (FIELDS[i] == "street") {
                var t = new Gtk.TextView ();
                t.accepts_tab = false;
                t.wrap_mode = Gtk.WrapMode.WORD_CHAR;
                t.buffer.text = a["street"];
                t.height_request = 56;
                t.top_margin = t.bottom_margin = 8;
                t.left_margin = t.right_margin = 10;
                t.add_css_class ("address-street");
                box = t;
            } else {
                var e = new Gtk.Entry ();
                e.text = a[FIELDS[i]];
                e.input_purpose = FIELDS[i] == "phone" ? Gtk.InputPurpose.PHONE : FIELDS[i] == "email" ? Gtk.InputPurpose.EMAIL : Gtk.InputPurpose.FREE_FORM;
                e.activate.connect (() => keep ());
                box = e;
            }
            name.mnemonic_widget = box;
            box.update_property (Gtk.AccessibleProperty.LABEL, LABELS[i], -1);
            var both = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
            both.append (name);
            both.append (box);
            page.append (both);
            all += box;
        }
        boxes = all;
        key ("Cancel", false).clicked.connect (() => { edited = null; show_list (); });
        key ("Save", true).clicked.connect (() => keep ());
        boxes[0].grab_focus ();
    }

    /// For the self-test too.
    public void type (int field, string text) {
        var entry = boxes[field] as Gtk.Entry;
        if (entry != null) entry.text = text; else ((Gtk.TextView) boxes[field]).buffer.text = text;
    }

    public void keep () {
        var a = edited;
        if (a == null) return;
        var before = new Address ();
        foreach (unowned string f in FIELDS) before[f] = a[f];
        for (int i = 0; i < FIELDS.length; i++) {
            var entry = boxes[i] as Gtk.Entry;
            if (entry != null) a[FIELDS[i]] = entry.text; else a[FIELDS[i]] = ((Gtk.TextView) boxes[i]).buffer.text;
        }
        try {
            if (a.empty) app.forms.book.remove (a); else app.forms.book.save (a);
            edited = null;
            show_list ();
        } catch (Error e) {
            foreach (unowned string f in FIELDS) a[f] = before[f];
            Crimson.tell.begin (this, "The address wasn't saved", e.message);
        }
    }

    internal async void remove_one (Address a) {
        if (!app.self_test && (yield Crimson.ask (this, "Remove the address of %s?".printf (a.title ()), "It can't be brought back.", { "Cancel", "Remove" }, 0, 1, true)) != 1) return;
        try { app.forms.book.remove (a); }
        catch (Error e) { Crimson.tell.begin (this, "The address wasn't removed", e.message); }
        show_list ();
    }
}

}

// SPDX-License-Identifier: GPL-3.0-or-later
// Site Builder's window: the list of sites, or one site with its pages and parts on the left, the page in the middle and a form on the
// right. In a narrow window one of the three shows at a time. What's changed is saved as it's changed.
namespace SiteBuilder {

/// What the shared look has no class for.
public void dress () {
    var css = new Gtk.CssProvider ();
    css.load_from_string (".words-field { background-color: @field; border: 1px solid @border; border-radius: 8px; } .words-field textview, .words-field textview text { background: none; }"
        + " .words-field:focus-within { border-color: @accent; } .open-page { font-weight: bold; }");
    Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1);
}

public class BuilderWindow : Gtk.ApplicationWindow, Desk {
    private const int COMPACT = 1000;

    public Site site { get { return _site; } }
    public string folder { get { return _folder; } }
    private Site _site = new Site ("");
    private string _folder = "";
    private bool at_work = false;           // a site is open
    private int page_at = 0;
    private int part_at = -1;
    private bool whole = false;             // the form is the site's own
    private History history = new History ();
    private string message = "";
    private uint save_timer = 0;
    private bool unsaved = false;
    private bool told = false;              // that saving fails
    private bool from_page = false;         // what's changing was typed on the page itself
    private bool compact = false;

    private Gtk.Stack stack = new Gtk.Stack ();
    private Gtk.ScrolledWindow list = new Gtk.ScrolledWindow ();
    private Gtk.Label title_label = new Gtk.Label ("");
    private Gtk.Button undo;
    private Gtk.Button redo;
    private Gtk.ToggleButton trying = new Gtk.ToggleButton.with_label ("Try it");
    private Gtk.Label note = Crimson.muted ("");
    private Gtk.Box outline = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
    private Gtk.MenuButton add_part = new Gtk.MenuButton ();
    private Gtk.MenuButton add_page = new Gtk.MenuButton ();
    private Gtk.Widget left_side;
    private Gtk.Widget middle_side;
    private Gtk.Widget right_side;
    private Gtk.Box switcher = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.ToggleButton[] sides = {};
    public Canvas canvas { get; private set; }
    public Form form { get; private set; }

    public static string home () {
        var docs = Environment.get_user_special_dir (UserDirectory.DOCUMENTS) ?? Path.build_filename (Environment.get_home_dir (), "Documents");
        return Path.build_filename (docs, "Sites");
    }

    public BuilderWindow (Gtk.Application app) {
        Object (application: app, title: "Site Builder");
        set_default_size (1380, 860);
        Crimson.glass_window (this);
        canvas = new Canvas ();
        form = new Form (this);
        list.hscrollbar_policy = Gtk.PolicyType.NEVER;
        stack.add_named (Crimson.deck_sheet (list), "list");
        stack.add_named (desk_page (), "site");
        // lets the window go narrower than its three columns need, so that one at a time can take over (as Weather's)
        var spread = new Gtk.ScrolledWindow ();
        spread.vscrollbar_policy = Gtk.PolicyType.NEVER;
        spread.kinetic_scrolling = false;
        spread.child = stack;
        child = spread;
        ((Gtk.Widget) this).realize.connect (() => {
            get_surface ().layout.connect ((w, h) => {
                if (compact != (w < COMPACT)) Idle.add (() => { compact = w < COMPACT; arrange (); return Source.REMOVE; });
            });
        });

        canvas.picked.connect ((part, entry, key) => {
            history.rest ();
            if (part < 0 && key == "page-title") { choose (-1, false); form.go (-1, key, false); return; }
            if (part < 0 || part >= page.parts.length) return;
            choose (part, false);
            form.go (entry, key, false);
        });
        canvas.typed.connect (type);
        canvas.left.connect (() => { history.rest (); draw (); });
        canvas.banner.connect (() => show_whole ());
        canvas.act.connect ((what, part) => {
            if (what == "undo") step (false);
            else if (what == "redo") step (true);
            else if (part != part_at || part_at < 0) return;
            else if (what == "up") move (-1);
            else if (what == "down") move (1);
            else if (what == "remove") remove_part ();
            else if (what == "add") { if (compact) show_side (0); add_part.popup (); }
        });
        canvas.elsewhere.connect ((to) => say ("In the finished site this opens %s.".printf (to.has_prefix ("files/") ? "the document " + to.substring (6) : to)));
        form.move_part.connect (move);
        form.remove_part.connect (remove_part);
        form.remove_page.connect (() => drop_page.begin ());
        form.coloured.connect (() => canvas.recolour ());

        key ("<Control>z", () => step (false));
        key ("<Control><Shift>z|<Control>y", () => step (true));
        key ("<Alt>Up", () => move (-1));
        key ("<Alt>Down", () => move (1));
        key ("<Control>Return", () => publish ());
        key ("<Control>e", () => { trying.active = !trying.active; });
        key ("F6", () => next_side ());

        close_request.connect (() => {
            if (flush ()) return false;
            leave_unsaved.begin ();
            return true;
        });
        var trial = new SimpleAction ("try", null);
        trial.activate.connect (() => { trying.active = !trying.active; });
        add_action (trial);
        foreach (var ahead in new bool[] { false, true }) {
            var a = new SimpleAction (ahead ? "redo" : "undo", null);
            a.activate.connect (() => { if (at_work) step (a.name == "redo"); });
            add_action (a);
        }
        show_list ();
    }

    private delegate void Act ();
    private void key (string trigger, owned Act act) {
        var c = new Gtk.ShortcutController ();
        c.scope = Gtk.ShortcutScope.MANAGED;
        c.propagation_phase = Gtk.PropagationPhase.CAPTURE;         // (before a field's own undo)
        c.add_shortcut (new Gtk.Shortcut (Gtk.ShortcutTrigger.parse_string (trigger), new Gtk.CallbackAction (() => {
            if (!at_work) return false;
            act ();
            return true;
        })));
        ((Gtk.Widget) this).add_controller (c);
    }

    public Page page { get { return _site.pages[page_at]; } }

    // ── one site ──

    private Gtk.Widget desk_page () {
        var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        bar.margin_start = bar.margin_end = 14;
        bar.margin_top = bar.margin_bottom = 10;
        var sites = Crimson.pill ("Sites");
        sites.tooltip_text = "Your sites";
        sites.clicked.connect (() => { if (flush ()) show_list (); else tell_unsaved (); });
        bar.append (sites);
        title_label.add_css_class ("h2");
        title_label.ellipsize = Pango.EllipsizeMode.END;
        title_label.xalign = 0;
        title_label.hexpand = true;
        bar.append (title_label);
        undo = Form.small ("edit-undo-symbolic", "Undo (Ctrl+Z)", () => step (false));
        redo = Form.small ("edit-redo-symbolic", "Redo (Ctrl+Shift+Z)", () => step (true));
        bar.append (undo);
        bar.append (redo);
        trying.add_css_class ("pill");
        trying.tooltip_text = "See the pages as readers will, links and all (Ctrl+E)";
        trying.toggled.connect (() => try_it (trying.active));
        bar.append (trying);
        var go = Crimson.pill ("Publish…", true);
        go.tooltip_text = "Look the site over and sign it (Ctrl+Enter)";
        go.clicked.connect (() => publish ());
        bar.append (go);
        Crimson.on_glass (bar);

        // one at a time, in a narrow window
        switcher.add_css_class ("deck-seg");
        switcher.halign = Gtk.Align.CENTER;
        switcher.margin_bottom = 8;
        string[] names = { "Parts", "Page", "Details" };
        for (int i = 0; i < 3; i++) {
            int n = i;
            var b = new Gtk.ToggleButton.with_label (names[i]);
            if (i > 0) b.group = sides[0];
            b.toggled.connect (() => { if (b.active) arrange (); });
            sides += b;
            switcher.append (b);
            if (n == 1) b.active = true;
        }
        Crimson.on_glass (switcher);

        outline.margin_start = outline.margin_end = 10;
        outline.margin_bottom = 12;
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.width_request = 236;
        scroll.vexpand = true;
        scroll.child = outline;
        Crimson.on_glass (scroll);
        left_side = scroll;
        add_part.label = "Add a part";
        add_part.add_css_class ("pill");
        add_page.label = "Add a page";
        add_page.add_css_class ("pill");
        add_part.popover = part_menu ();
        add_page.popover = page_menu ();

        var middle = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        middle.append (canvas);
        middle_side = Crimson.deck_sheet (middle, "under-bar over-foot beside");
        middle_side.overflow = Gtk.Overflow.HIDDEN;
        var forms = new Gtk.ScrolledWindow ();
        forms.hscrollbar_policy = Gtk.PolicyType.NEVER;
        forms.vexpand = true;
        forms.child = form;
        forms.width_request = 330;
        right_side = Crimson.deck_sheet (forms, "under-bar over-foot beside");
        right_side.hexpand = false;

        var work = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        work.vexpand = true;
        foreach (var w in new Gtk.Widget[] { left_side, middle_side, right_side }) work.append (w);
        note.margin_start = note.margin_end = 16;
        note.margin_top = 8;
        note.margin_bottom = 10;
        note.max_width_chars = -1;
        note.accessible_role = Gtk.AccessibleRole.STATUS;
        Crimson.on_glass (note);
        var all = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        foreach (var w in new Gtk.Widget[] { bar, switcher, work, note }) all.append (w);
        arrange ();
        return all;
    }

    private void arrange () {
        if (right_side == null) return;
        switcher.visible = compact;
        left_side.visible = !compact || sides[0].active;
        middle_side.visible = !compact || sides[1].active;
        right_side.visible = !compact || sides[2].active;
        foreach (var w in new Gtk.Widget[] { middle_side, right_side }) Crimson.sheet_place (w, compact ? "under-bar over-foot" : "under-bar over-foot beside");
        left_side.hexpand = right_side.hexpand = compact;
    }
    private void show_side (int n) { if (compact) sides[n].active = true; }

    /// F6: the list, the page, the form, and round again.
    private void next_side () {
        Gtk.Widget[] all = { left_side, middle_side, right_side };
        int at = -1;
        for (int i = 0; i < 3; i++) if (get_focus () != null && get_focus ().is_ancestor (all[i])) at = i;
        at = (at + 1) % 3;
        show_side (at);
        if (at == 1) canvas.view.grab_focus (); else all[at].child_focus (Gtk.DirectionType.TAB_FORWARD);
    }

    /// Why Try it can't follow a link, or that a save went wrong; the resting words otherwise.
    private void say (string words) {
        if (words != "") note.label = words;
        else if (canvas.trying) note.label = "Trying it: this is what readers will see. Press Try it again to go on writing.";
        else note.label = "Saved in %s as you write.".printf (_folder.replace (Environment.get_home_dir (), "~"));
        note.update_property (Gtk.AccessibleProperty.LABEL, note.label, -1);
    }

    private void use_site (Site s, string folder) {
        _site = s;
        _folder = folder;
        at_work = true;
        page_at = 0;
        part_at = -1;
        whole = false;
        history = new History ();
        canvas.show_site (s, folder);
        trying.active = false;
        stack.visible_child_name = "site";
        refresh (true);
        draw ();
        say ("");
        add_part.grab_focus ();
    }

    /// The list, the keys and, when it has to be made again, the form.
    private void refresh (bool with_form) {
        title_label.label = _site.name != "" ? _site.name : "No name yet";
        title = title_label.label;
        undo.sensitive = history.can_undo && !canvas.trying;
        redo.sensitive = history.can_redo && !canvas.trying;
        fill_outline ();
        if (!with_form) return;
        if (whole) form.show_site ();
        else if (part_at >= 0) form.show_part (page.parts[part_at], part_at, page.parts.length);
        else form.show_page (page, page.parts.length);
    }
    private void draw (bool to = false) { canvas.draw (_site, page, whole ? -1 : part_at, to); }

    // ── the pages and the parts ──

    private string outlined = "";
    private void fill_outline () {
        // what the list shows, in one line: it's made again only when that changes, so the keyboard stays where it is while typing
        var now = new StringBuilder ("%d %d %s\n".printf (page_at, part_at, whole.to_string ()));
        for (int i = 0; i < _site.pages.length; i++) now.append (_site.pages[i].title + "\n");
        for (int i = 0; i < page.parts.length; i++) now.append (page.parts[i].kind.name + "\t" + page.parts[i].name + "\t" + page.parts[i].place + "\n");
        if (now.str == outlined) return;
        outlined = now.str;
        // (the row the keyboard was on, to go back to)
        int row = -1, n = 0;
        for (var c = outline.get_first_child (); c != null; c = c.get_next_sibling (), n++) if (get_focus () != null && (get_focus () == c || get_focus ().is_ancestor (c))) row = n;
        Gtk.Widget? w;
        while ((w = outline.get_first_child ()) != null) outline.remove (w);
        outline.append (place ("Name and colours", "", whole, () => show_whole ()));
        outline.append (Crimson.kicker ("Pages"));
        for (int i = 0; i < _site.pages.length; i++) {
            int to = i;
            var p = _site.pages[i];
            outline.append (place (p.front ? "Homepage" : p.title != "" ? p.title : "No title yet", "", !whole && i == page_at && part_at < 0, () => go_page (to), i == page_at));
        }
        add_page.halign = add_part.halign = Gtk.Align.START;
        add_page.margin_top = add_part.margin_top = 4;
        add_page.margin_bottom = 10;
        outline.append (add_page);
        outline.append (Crimson.kicker ("Parts of this page"));
        for (int i = 0; i < page.parts.length; i++) {
            int to = i;
            var p = page.parts[i];
            var side = p.place == "" ? "" : p.place + " column";
            var under = p.name == p.kind.name ? "" : p.kind.name;
            if (side != "") under = under == "" ? side.substring (0, 1).up () + side.substring (1) : under + ", " + side;
            outline.append (place (p.name, under, !whole && i == part_at, () => choose (to, true)));
        }
        outline.append (add_part);
        if (row >= 0) {
            var c = outline.get_first_child ();
            for (int i = 0; i < row && c != null; i++) c = c.get_next_sibling ();
            if (part_at >= 0 && !whole) for (var d = outline.get_first_child (); d != null; d = d.get_next_sibling ()) if (d.has_css_class ("on")) c = d;
            if (c != null) c.grab_focus ();
        }
    }
    private Gtk.Button place (string name, string under, bool on, owned Act act, bool open = false) {
        var b = Crimson.nav (name);
        var l = (Gtk.Label) b.child;
        l.ellipsize = Pango.EllipsizeMode.END;
        if (open) l.add_css_class ("open-page");
        if (under != "") {
            b.child = null;
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
            box.append (l);
            var u = new Gtk.Label (under);
            u.add_css_class ("caption");
            u.xalign = 0;
            box.append (u);
            b.child = box;
        }
        if (on) b.add_css_class ("on");
        b.update_property (Gtk.AccessibleProperty.LABEL, under != "" ? "%s, %s".printf (name, under) : name, -1);
        b.update_state (Gtk.AccessibleState.SELECTED, on, -1);
        b.clicked.connect (() => { act (); show_side (whole || part_at >= 0 ? 2 : 1); });
        return b;
    }

    /// Picks a part (-1: the page itself). `to`: brings it into view on the page.
    public void choose (int part, bool to) {
        if (canvas.trying) trying.active = false;
        bool other = whole || part_at != part;
        whole = false;
        part_at = part;
        if (!other) { if (to) canvas.pick (part, true); return; }
        history.rest ();
        refresh (true);
        if (to) canvas.pick (part, true);
    }
    public void show_whole () {
        if (canvas.trying) trying.active = false;
        whole = true;
        part_at = -1;
        refresh (true);
        canvas.pick (-1, false);
    }
    public void go_page (int to) {
        if (canvas.trying) trying.active = false;
        history.rest ();
        whole = false;
        page_at = to;
        part_at = -1;
        refresh (true);
        draw ();
    }

    private Gtk.Popover part_menu () {
        var pop = new Gtk.Popover ();
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        foreach (var k in Kind.all ()) {
            var b = Crimson.nav (k.name);
            var l = b.child;
            b.child = null;
            var two = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
            two.append (l);
            var u = new Gtk.Label (k.about);
            u.add_css_class ("caption");
            u.xalign = 0;
            two.append (u);
            b.child = two;
            b.update_property (Gtk.AccessibleProperty.LABEL, "%s: %s".printf (k.name, k.about), -1);
            b.clicked.connect (() => { pop.popdown (); insert (k.id); });
            box.append (b);
        }
        var s = new Gtk.ScrolledWindow ();
        s.hscrollbar_policy = Gtk.PolicyType.NEVER;
        s.propagate_natural_height = s.propagate_natural_width = true;
        s.max_content_height = 560;
        s.child = box;
        pop.child = s;
        return pop;
    }
    /// A new part under the one that's picked, or at the end.
    public void insert (string kind) {
        if (canvas.trying) trying.active = false;
        before ();
        var p = Part.fresh (kind);
        int to = part_at >= 0 && !whole ? part_at + 1 : page.parts.length;
        if (part_at >= 0 && !whole) p.place = page.parts[part_at].place;
        page.parts.insert (to, p);
        whole = false;
        part_at = to;
        changed (true);
        draw (true);
        show_side (2);
        // the first thing to fill in: a list's heading is there already
        if (p.kind.entry != "" && p.kind.heading != "") form.go (0, p.kind.entry_fields[0].key, true);
        else form.go (-1, p.kind.fields[0].key, true);
    }

    private Gtk.Popover page_menu () {
        var pop = new Gtk.Popover ();
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        box.margin_start = box.margin_end = box.margin_top = box.margin_bottom = 8;
        var name = new Gtk.Entry ();
        name.placeholder_text = "Title, such as Minutes of 10 December";
        name.width_chars = 32;
        name.update_property (Gtk.AccessibleProperty.LABEL, "Title of the new page", -1);
        var go = Crimson.pill ("Add the page", true);
        go.halign = Gtk.Align.START;
        go.sensitive = false;
        name.changed.connect (() => { go.sensitive = name.text.strip () != ""; });
        go.clicked.connect (() => { pop.popdown (); new_page (name.text.strip ()); name.text = ""; });
        name.activate.connect (() => { if (go.sensitive) go.clicked (); });
        box.append (name);
        box.append (go);
        pop.child = box;
        return pop;
    }
    public void new_page (string title) {
        before ();
        var p = _site.new_page (title, _folder);
        p.parts.add (Part.fresh ("words"));
        _site.pages.add (p);
        page_at = _site.pages.length - 1;
        part_at = 0;
        whole = false;
        changed (true);
        show_side (2);
        form.go (-1, "title", true);
    }
    private async void drop_page () {
        var p = page;
        if (p.front) return;
        int links = 0;
        for (int i = 0; i < _site.pages.length; i++) for (int j = 0; j < _site.pages[i].parts.length; j++) {
            var t = _site.pages[i].parts[j];
            for (int k = -1; k < t.entries.length; k++) if (_site.pages[i] != p && t.at (k)["link"] == p.file) links++;
        }
        var lost = "";
        if (links == 1) lost = "A link to it will go nowhere. "; else if (links > 1) lost = "%d links to it will go nowhere. ".printf (links);
        if ((yield Crimson.ask (this, "Remove “%s”?".printf (p.title), lost + "Undo brings it back until you close the site.", { "Remove", "Cancel" }, 1, 0, true)) != 0) return;
        if (page != p) return;
        before ();
        _site.pages.remove (p);
        page_at = 0;
        part_at = -1;
        changed (true);
    }

    private void move (int by) {
        int to = part_at + by;
        if (whole || part_at < 0 || to < 0 || to >= page.parts.length || canvas.trying) return;
        before ();
        var p = page.parts[part_at];
        page.parts.remove_index (part_at);
        page.parts.insert (to, p);
        part_at = to;
        changed (true);
        draw (true);
    }
    private void remove_part () {
        if (whole || part_at < 0) return;
        before ();
        var name = page.parts[part_at].name;
        page.parts.remove_index (part_at);
        part_at = -1;
        changed (true);
        say ("“%s” was removed. Undo brings it back.".printf (name));
    }

    // ── changes ──

    public void before (string where = "") {
        // (the same field of another part is another place)
        history.before (_site, where == "" ? "" : "%d %d %s %s".printf (page_at, part_at, whole.to_string (), where));
    }
    public void changed (bool form_too = false) {
        refresh (form_too);
        if (!from_page) draw ();
        unsaved = true;
        if (save_timer != 0) Source.remove (save_timer);
        save_timer = Timeout.add (700, () => { save_timer = 0; if (!flush ()) tell_unsaved (); return Source.REMOVE; });
    }

    /// What somebody typed on the page.
    private void type (int part, int entry, string key, string text) {
        from_page = true;
        if (part < 0 && key == "page-title" && !page.front) {
            before ("-1/page-title");
            page.title = text;
            changed ();
            form.typed (-1, key, text);
        } else if (part >= 0 && part < page.parts.length && page.parts[part].kind.field (key, entry >= 0) != null && page.parts[part].at (entry) != null) {
            if (part != part_at || whole) choose (part, false);
            before ("%d/%s".printf (entry, key));
            page.parts[part].at (entry)[key] = text;
            changed ();
            form.typed (entry, key, text);
        }
        from_page = false;
    }

    private void step (bool ahead) {
        if (canvas.trying) return;
        var s = ahead ? history.redo (_site) : history.undo (_site);
        if (s == null) return;
        _site = s;
        page_at = int.min (page_at, s.pages.length - 1);
        if (part_at >= page.parts.length) part_at = -1;
        // (the files first: a picture that comes back is shown from the folder)
        changed (true);
        canvas.recolour ();
    }

    private void try_it (bool on) {
        if (!at_work || canvas.trying == on) return;
        if (on && !flush ()) { trying.active = false; tell_unsaved (); return; }
        // back on the page it was left at
        if (!on && canvas.tried != null) for (int i = 0; i < _site.pages.length; i++) if (_site.pages[i].file == canvas.tried && i != page_at) { page_at = i; part_at = -1; }
        if (!on) draw ();
        canvas.try_it (on);
        if (!on) draw ();
        show_side (1);
        refresh (true);
        right_side.sensitive = !on;
        say ("");
    }

    // ── saving ──

    /// Saves what's waiting. False, with the reason in `message`, when it can't be.
    public bool flush () {
        if (save_timer != 0) { Source.remove (save_timer); save_timer = 0; }
        if (!unsaved || !at_work) return true;
        try {
            _site.save (_folder);
            unsaved = false;
            told = false;
            return true;
        } catch (Error e) {
            message = "Your changes couldn't be saved in %s: %s.".printf (_folder, e.message);
            return false;
        }
    }
    /// Said once, not at every try.
    private void tell_unsaved () {
        if (!told) Crimson.tell.begin (this, "Your changes aren't saved", message);
        told = true;
        say (message);
        message = "";
    }
    private async void leave_unsaved () {
        if ((yield Crimson.ask (this, "Close without saving?", message, { "Close without saving", "Cancel" }, 1, 0, true)) == 0) { unsaved = false; close (); } else message = "";
    }

    public void publish () {
        if (!flush ()) { tell_unsaved (); return; }
        new PublishWindow (this).present ();
    }
    /// To where the look over the site found something.
    public void visit (Finding f) {
        if (f.page < 0) { show_whole (); show_side (2); return; }
        go_page (f.page);
        if (f.part >= 0) choose (f.part, true);
        show_side (2);
    }

    // ── your sites ──

    public void open_folder (string path) {
        if (!flush ()) { tell_unsaved (); return; }          // what's open stays open until it's safe
        try { use_site (Site.load (path), path); }
        catch (Error e) {
            message = "%s can't be opened. %s.".printf (Path.get_basename (path), e.message);
            show_list ();
        }
    }
    /// A site that was made up for the occasion, in a folder of its own.
    public void open_new (Site s, string folder) throws Error {
        s.save (folder);
        use_site (s, folder);
    }

    private static Gtk.Label plain (string text, bool strong = false) {
        var l = new Gtk.Label (text);
        l.wrap = true;
        l.wrap_mode = Pango.WrapMode.WORD_CHAR;
        l.xalign = 0;
        if (strong) l.add_css_class ("h2");
        return l;
    }

    private void show_list () {
        at_work = false;
        outlined = "";
        title = "Site Builder";
        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
        col.margin_start = col.margin_end = 22;
        col.margin_top = col.margin_bottom = 20;
        col.append (Crimson.display ("Your sites"));
        col.append (Crimson.muted ("Make a site for the intranet by filling in its pages. You don't need to know any HTML. Sites are kept in Documents, in the Sites folder, and nothing is published until you sign it."));
        if (message != "") {
            var p = Crimson.panel ();
            p.append (plain (message));
            col.append (p);
            message = "";
        }
        var make = Crimson.panel ();
        make.append (Crimson.kicker ("New site"));
        var name = new Gtk.Entry ();
        name.placeholder_text = "Name of the site, such as Millbrook Branch";
        name.update_property (Gtk.AccessibleProperty.LABEL, "Name of the new site", -1);
        make.append (name);
        Gtk.CheckButton[] starts = {};
        for (int i = 0; i < Starts.LIST.length[0]; i++) {
            var c = new Gtk.CheckButton ();
            var two = new Gtk.Box (Gtk.Orientation.VERTICAL, 1);
            two.append (plain (Starts.LIST[i, 0]));
            var u = Crimson.muted (Starts.LIST[i, 1]);
            u.add_css_class ("caption");
            two.append (u);
            c.child = two;
            c.update_property (Gtk.AccessibleProperty.LABEL, "%s: %s".printf (Starts.LIST[i, 0], Starts.LIST[i, 1]), -1);
            if (i > 0) c.group = starts[0]; else c.active = true;
            starts += c;
            make.append (c);
        }
        var go = Crimson.pill ("Start the site", true);
        go.halign = Gtk.Align.START;
        go.sensitive = false;
        name.changed.connect (() => { go.sensitive = name.text.strip () != ""; });
        go.clicked.connect (() => {
            int which = 0;
            for (int i = 0; i < starts.length; i++) if (starts[i].active) which = i;
            start (name.text.strip (), which);
        });
        name.activate.connect (() => { if (go.sensitive) go.clicked (); });
        make.append (go);
        col.append (make);

        var here = Crimson.panel ();
        here.append (Crimson.kicker ("On this computer"));
        var found = new GenericArray<string> ();
        try {
            var dir = Dir.open (home ());
            string? f;
            while ((f = dir.read_name ()) != null) if (FileUtils.test (Path.build_filename (home (), f, Site.SOURCE), FileTest.EXISTS)) found.add (Path.build_filename (home (), f));
        } catch (Error e) { }               // no folder yet
        found.sort ((a, b) => Path.get_basename (a).collate (Path.get_basename (b)));
        for (int i = 0; i < found.length; i++) here.append (site_row (found[i]));
        if (found.length == 0) here.append (Crimson.empty_state ("text-x-generic-symbolic", "No sites yet", "Give one a name above to start it."));
        var open = Crimson.pill ("Open another folder…");
        open.halign = Gtk.Align.START;
        open.clicked.connect (() => pick_folder.begin ());
        here.append (open);
        col.append (here);
        list.child = col;
        stack.visible_child_name = "list";
        name.grab_focus ();
    }

    private Gtk.Widget site_row (string path) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        words.hexpand = true;
        row.append (words);
        try {
            var s = Site.load (path);
            words.append (plain (s.name != "" ? s.name : Path.get_basename (path), true));
            words.append (Crimson.muted ("%s%s".printf (s.pages.length == 1 ? "1 page" : "%d pages".printf (s.pages.length), s.about != "" ? ". " + s.about : "")));
            var k = Crimson.pill ("Open");
            k.valign = Gtk.Align.CENTER;
            k.update_property (Gtk.AccessibleProperty.LABEL, "Open " + s.name, -1);
            k.clicked.connect (() => open_folder (path));
            row.append (k);
        } catch (Error e) {
            words.append (plain (Path.get_basename (path), true));
            words.append (Crimson.muted (e.message + "."));
        }
        return row;
    }

    public void start (string name, int which) {
        try {
            open_new (Starts.make (name, which), Site.free_folder (home (), name));
        } catch (Error e) {
            message = "The site couldn't be started: %s.".printf (e.message);
            show_list ();
        }
    }

    private async void pick_folder () {
        var d = new Gtk.FileDialog ();
        d.title = "Open a Site's Folder";
        try {
            var f = yield d.select_folder (this, null);
            if (f.get_path () != null) open_folder (f.get_path ());
        } catch (Error e) { }                // cancelled
    }
}

}

// SPDX-License-Identifier: GPL-3.0-or-later
// The encyclopedias on this computer, Kiwix's list of others to download, and copying ProleWiki. Nothing is asked for
// before a person presses the key for it.
namespace Encyclopedia {

public class GetPage : Gtk.Box {
    private const string[] KINDS = { "wikipedia", "Wikipedia", "vikidia", "For children", "wiktionary", "Dictionaries", "wikivoyage", "Travel guides" };

    private Library library;
    private Kiwix kiwix;
    private Gtk.Box here = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.Box work = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
    private Gtk.Label work_label = Crimson.muted ("");
    private Gtk.ProgressBar work_bar = new Gtk.ProgressBar ();
    private Gtk.Box list = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.Box choice = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
    private Gtk.DropDown kinds;
    private Gtk.DropDown language;
    private ListStore languages = new ListStore (typeof (Language));
    private string kind = "wikipedia";
    private string code = "eng";
    private bool filling;
    private GenericArray<Offer>? offers;
    private Cancellable? asking;
    private Cancellable? downloading;
    private bool working;
    private Gtk.Button show = Crimson.pill ("Show what there is", true);
    private WikiSite[] sites = WikiSite.all ();
    private Gtk.DropDown site;
    private Gtk.CheckButton extras = new Gtk.CheckButton.with_label ("Its library, essays, quotations and portals too");
    private Gtk.CheckButton pictures = new Gtk.CheckButton.with_label ("Pictures too");
    private Gtk.Button copy_key = Crimson.pill ("Make a copy", true);
    private Gtk.Button again_key = Crimson.pill ("Delete what was copied");
    private Gtk.Label folder_line = Crimson.muted ("");

    public signal void read (Book b);
    /// What's on this computer changed; `added` is a new file, to open when nothing else is.
    public signal void changed (string? added);

    public GetPage (Library library, Kiwix kiwix) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 18);
        this.library = library;
        this.kiwix = kiwix;
        margin_start = 24; margin_end = 24; margin_top = 20; margin_bottom = 32;
        append (Crimson.display ("Encyclopedias"));

        append (Crimson.kicker ("On this computer"));
        append (here);
        var keys = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var add = Crimson.pill ("Add a file…");
        add.tooltip_text = "Use a ZIM file you have already. It stays where it is";
        add.clicked.connect (() => choose_file.begin ());
        var move = Crimson.pill ("Change folder…");
        move.tooltip_text = "Where downloads are kept from now on";
        move.clicked.connect (() => choose_folder.begin ());
        keys.append (add);
        keys.append (move);
        append (keys);
        folder_line.wrap_mode = Pango.WrapMode.WORD_CHAR;
        append (folder_line);

        work.add_css_class ("panel");
        work.append (work_label);
        work.append (work_bar);
        var stop = Crimson.pill ("Stop");
        stop.halign = Gtk.Align.START;
        stop.tooltip_text = "What has arrived is kept, so it can be carried on later";
        stop.clicked.connect (() => { if (downloading != null) downloading.cancel (); });
        work.append (stop);
        work.visible = false;
        append (work);

        append (Crimson.kicker ("Download"));
        append (Crimson.muted ("Free copies of Wikipedia and its sister projects, made by the Kiwix project. The list and the files come from Kiwix's server and the mirrors it names, which see this computer's address and what it asks for, as any website does. After that, reading and searching need no network."));
        string[] names = {};
        for (int i = 0; i < KINDS.length; i += 2) names += KINDS[i + 1];
        kinds = new Gtk.DropDown.from_strings (names);
        kinds.tooltip_text = "Kind";
        kinds.update_property (Gtk.AccessibleProperty.LABEL, "Kind", -1);
        kinds.notify["selected"].connect (() => { kind = KINDS[kinds.selected * 2]; ask.begin (); });
        languages.append (new Language ("eng", "English"));
        language = new Gtk.DropDown (languages, new Gtk.PropertyExpression (typeof (Language), null, "name"));
        language.enable_search = true;
        language.search_match_mode = Gtk.StringFilterMatchMode.PREFIX;
        language.tooltip_text = "Language";
        language.update_property (Gtk.AccessibleProperty.LABEL, "Language", -1);
        language.notify["selected"].connect (() => {
            var l = (Language?) language.selected_item;
            if (filling || l == null || l.code == code) return;
            code = l.code;
            ask.begin ();
        });
        var what = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        what.append (kinds);
        what.append (language);
        choice.append (what);
        choice.append (list);
        append (choice);
        show.halign = Gtk.Align.START;
        show.clicked.connect (() => { choice.visible = true; show.visible = false; ask.begin (); });
        choice.visible = false;
        append (show);
        build_wiki ();
        fill_here ();
    }

    private void build_wiki () {
        append (Crimson.kicker ("Copy ProleWiki"));
        append (Crimson.muted ("ProleWiki, the communist encyclopedia, has no ready-made copy to download. Encyclopedia can make one on this computer by reading the wiki within its rules for programs, about one page a second to go easy on its server. That takes hours. You can stop and carry on another day. ProleWiki's server sees this computer's address and what it reads. If somebody you know has a copy, add their file instead."));
        string[] names = {};
        foreach (var x in sites) names += x.name;
        site = new Gtk.DropDown.from_strings (names);
        site.halign = Gtk.Align.START;
        site.tooltip_text = "ProleWiki's language";
        site.update_property (Gtk.AccessibleProperty.LABEL, "ProleWiki's language", -1);
        site.notify["selected"].connect (fill_wiki);
        extras.toggled.connect (fill_wiki);
        pictures.toggled.connect (fill_wiki);
        copy_key.clicked.connect (() => copy.begin ());
        again_key.clicked.connect (() => forget.begin ());
        var keys = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        keys.append (copy_key);
        keys.append (again_key);
        var p = Crimson.panel (Gtk.Orientation.VERTICAL, 10);
        foreach (var w in new Gtk.Widget[] { site, extras, pictures, keys }) p.append (w);
        append (p);
        fill_wiki ();
    }

    private static void empty (Gtk.Box b) { Gtk.Widget? c; while ((c = b.get_first_child ()) != null) b.remove (c); }

    // ── on this computer ──

    public void fill_here () {
        empty (here);
        for (int i = 0; i < library.books.length; i++) here.append (book_row (library.books[i]));
        if (library.books.length == 0) here.append (Crimson.muted ("None yet. Download one below, or add a ZIM file you have."));
        for (int i = 0; i < library.troubles.length; i++) {
            var t = Crimson.muted (library.troubles[i]);
            t.wrap_mode = Pango.WrapMode.WORD_CHAR;
            here.append (t);
        }
        folder_line.label = "Downloads are kept in " + library.folder;
    }

    private Gtk.Widget book_row (Book b) {
        var row = Crimson.panel (Gtk.Orientation.HORIZONTAL, 12);
        row.append (picture_of (b, 32));
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        words.hexpand = true;
        words.valign = Gtk.Align.CENTER;
        words.append (strong (b.title));
        words.append (small (facts (b)));
        row.append (words);
        var read_it = Crimson.pill ("Read");
        read_it.valign = Gtk.Align.CENTER;
        read_it.update_property (Gtk.AccessibleProperty.LABEL, "Read " + b.title, -1);
        read_it.clicked.connect (() => read (b));
        row.append (read_it);
        var remove = new Gtk.Button.from_icon_name ("user-trash-symbolic");
        remove.add_css_class ("flat");
        remove.valign = Gtk.Align.CENTER;
        remove.tooltip_text = library.ours (b) ? "Delete" : "Take off the list";
        remove.update_property (Gtk.AccessibleProperty.LABEL, "%s %s".printf (library.ours (b) ? "Delete" : "Take off the list:", b.title), -1);
        remove.clicked.connect (() => take_away.begin (b));
        row.append (remove);
        return row;
    }

    public static string facts (Book b) {
        string[] f = {};
        if (b.flavour != "") f += Book.flavour_text (b.flavour);
        if (b.month_text != "") f += b.month_text;
        f += Kiwix.size_text (b.zim.size);
        return string.joinv (" · ", f);
    }

    public static Gtk.Widget picture_of (Book b, int size) {
        var image = new Gtk.Image.from_icon_name ("accessories-dictionary-symbolic");
        try {
            var p = b.zim.picture ();
            if (p != null) {
                image = new Gtk.Image.from_paintable (Gdk.Texture.from_bytes (p));
                image.add_css_class ("book-picture");
            }
        } catch (Error e) { }
        image.pixel_size = size;
        image.valign = Gtk.Align.CENTER;
        image.accessible_role = Gtk.AccessibleRole.PRESENTATION;
        return image;
    }

    private static Gtk.Label strong (string text) {
        var l = new Gtk.Label (text);
        l.add_css_class ("h2");
        l.xalign = 0;
        l.wrap = true;
        l.wrap_mode = Pango.WrapMode.WORD_CHAR;
        return l;
    }

    private static Gtk.Label small (string text) {
        var l = Crimson.muted (text);
        l.add_css_class ("caption");
        return l;
    }

    private Gtk.Window? window () { return get_root () as Gtk.Window; }

    private async void take_away (Book b) {
        bool ours = library.ours (b);
        var answer = yield Crimson.ask (window (), ours ? "Delete %s?".printf (b.title) : "Take %s off the list?".printf (b.title),
            ours ? "This deletes its file (%s). To read it again you'd have to download it again. Articles you saved stay in your list.".printf (Kiwix.size_text (b.zim.size))
                 : "The file stays where it is: " + b.file, { ours ? "Delete" : "Take off", "Cancel" }, 1, 0, ours);
        if (answer != 0) return;
        try { library.remove (b); }
        catch (Error e) { yield Crimson.tell (window (), "That couldn't be done", e.message); }
        ArticleView.forget (b);
        changed (null);
        fill_here ();
        fill_list ();
    }

    private async void choose_file () {
        var d = new Gtk.FileDialog ();
        d.title = "Add an encyclopedia";
        var f = new Gtk.FileFilter ();
        f.name = "ZIM files";
        f.add_suffix ("zim");
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (f);
        d.filters = filters;
        File? file = null;
        try { file = yield d.open (window (), null); } catch (Error e) { return; }      // dismissed
        if (file != null && file.get_path () != null) yield add_file (file.get_path ());
    }

    public async void add_file (string file) {
        try {
            var b = library.add (file);
            fill_here ();
            changed (b.file);
        } catch (Error e) { yield Crimson.tell (window (), "%s can't be read".printf (Path.get_basename (file)), e.message); }
    }

    private async void choose_folder () {
        var d = new Gtk.FileDialog ();
        d.title = "Where to keep encyclopedias";
        File? to = null;
        try { to = yield d.select_folder (window (), null); } catch (Error e) { return; }
        if (to == null || to.get_path () == null) return;
        try { library.move_to (to.get_path ()); library.look (); }
        catch (Error e) { yield Crimson.tell (window (), "The folder couldn't be changed", e.message); }
        changed (null);
        fill_here ();
        fill_list ();
    }

    // ── the list ──

    private void say (string text, bool again = false) {
        empty (list);
        var l = Crimson.muted (text);
        list.append (l);
        if (!again) return;
        var b = Crimson.pill ("Try again");
        b.halign = Gtk.Align.START;
        b.clicked.connect (() => ask.begin ());
        list.append (b);
    }

    private async void ask () {
        if (asking != null) asking.cancel ();
        var mine = asking = new Cancellable ();
        offers = null;
        say ("Asking Kiwix…");
        try {
            var got = yield kiwix.offers (kind, code, mine);
            if (mine != asking) return;
            offers = got;
            fill_list ();
            if (languages.n_items <= 1) take_languages (yield kiwix.languages (mine));
        } catch (Error e) {
            if (mine != asking) return;
            if (offers == null) say ((e is NetError) ? e.message : "Kiwix's list couldn't be fetched. Check the connection. (%s)".printf (e.message), true);
        }
    }

    private void take_languages (GenericArray<Language> l) {
        if (l.length == 0) return;
        filling = true;
        languages.remove_all ();
        for (int i = 0; i < l.length; i++) {
            languages.append (l[i]);
            if (l[i].code == code) language.selected = i;
        }
        filling = false;
    }

    /// For the pictures CI draws: a list that's here already.
    public void show_offers (GenericArray<Offer> list) {
        offers = list;
        choice.visible = true;
        show.visible = false;
        fill_list ();
    }

    private void fill_list () {
        fill_wiki ();
        if (offers == null) return;
        empty (list);
        if (offers.length == 0) { say ("Kiwix has none of these in this language."); return; }
        for (int i = 0; i < offers.length; i++) list.append (offer_panel (offers[i]));
    }

    private Gtk.Widget offer_panel (Offer o) {
        var p = Crimson.panel (Gtk.Orientation.VERTICAL, 8);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        words.append (strong (o.title));
        if (o.summary != "") words.append (small (o.summary));
        p.append (words);
        for (int i = 0; i < o.editions.length; i++) p.append (edition_row (o.editions[i]));
        return p;
    }

    private Gtk.Widget edition_row (Edition e) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var l = new Gtk.Label ("%s · %s · %s".printf (Book.flavour_text (e.flavour), Kiwix.size_text (e.size), Book.month (e.date)));
        l.xalign = 0;
        l.wrap = true;
        l.hexpand = true;
        row.append (l);
        Book? had = null;
        for (int i = 0; i < library.books.length; i++) {
            var b = library.books[i];
            if (b.name == e.name && b.flavour == e.flavour && (had == null || strcmp (b.date, had.date) > 0)) had = b;
        }
        if (had != null && strcmp (had.date, e.date) >= 0) { row.append (Crimson.badge ("On this computer")); return row; }
        var get = Crimson.pill (Kiwix.begun (e, library.folder) > 0 ? "Carry on" : had != null ? "Get newer edition" : "Download");
        get.valign = Gtk.Align.CENTER;
        get.sensitive = !working;
        get.update_property (Gtk.AccessibleProperty.LABEL, "%s: %s, %s".printf (get.label, e.title, Book.flavour_text (e.flavour)), -1);
        get.clicked.connect (() => download.begin (e));
        row.append (get);
        return row;
    }

    // ── a download ──

    public bool busy { get { return working; } }
    public void stop () { if (downloading != null) downloading.cancel (); if (asking != null) asking.cancel (); }

    public void show_work (Edition e, int64 got, int64 total, bool checking) {
        work.visible = true;
        work_bar.fraction = total > 0 ? (double) got / total : 0;
        work_label.label = checking ? "Checking %s against Kiwix's checksum…".printf (e.title)
            : "Downloading %s: %s of %s".printf (e.title, Kiwix.size_text (got), Kiwix.size_text (total));
        work_bar.update_property (Gtk.AccessibleProperty.LABEL, checking ? "Checking" : "Downloading", -1);
    }

    private async void download (Edition e) {
        if (working) return;
        working = true;
        var mine = downloading = new Cancellable ();
        fill_list ();
        show_work (e, Kiwix.begun (e, library.folder), e.size, false);
        string? file = null, wrong = null;
        try { file = yield kiwix.download (e, library.folder, (got, total, checking) => show_work (e, got, total, checking), mine); }
        catch (Error x) { if (!mine.is_cancelled ()) wrong = (x is NetError) ? x.message : "%s. Download it again to carry on from there.".printf (x.message); }
        working = false;
        downloading = null;
        work.visible = false;
        if (file != null) library.look ();
        fill_here ();
        fill_list ();
        if (file != null) changed (file);
        if (wrong != null) yield Crimson.tell (window (), "%s wasn't downloaded".printf (e.title), wrong);
    }

    // ── ProleWiki ──

    private ProleWiki chosen_wiki () { return new ProleWiki (sites[site.selected], extras.active, pictures.active, library.folder); }

    private void fill_wiki () {
        bool begun = chosen_wiki ().begun;
        copy_key.label = begun ? "Carry on" : "Make a copy";
        copy_key.update_property (Gtk.AccessibleProperty.LABEL, begun ? "Carry on copying ProleWiki" : "Make a copy of ProleWiki", -1);
        copy_key.sensitive = !working;
        again_key.visible = begun && !working;
    }

    private async void forget () {
        var w = chosen_wiki ();
        var answer = yield Crimson.ask (window (), "Delete what was copied so far?", "The copy of ProleWiki that was stopped would have to begin again from the start.", { "Delete", "Cancel" }, 1, 0, true);
        if (answer != 0 || working) return;
        w.forget ();
        fill_wiki ();
    }

    public void show_copying (ProleWiki.Stage stage, int done, int known) {
        work.visible = true;
        work_bar.fraction = known > 0 ? (double) done / known : 0;
        switch (stage) {
        case ProleWiki.Stage.PAGES: work_label.label = "Copying ProleWiki: %'d pages read, %'d more found so far".printf (done, known - done); break;
        case ProleWiki.Stage.PICTURES: work_label.label = "Copying ProleWiki's pictures: %'d of %'d".printf (done, known); break;
        default: work_label.label = "Putting the copy of ProleWiki together: %'d of %'d pages".printf (done, known); break;
        }
        work_bar.update_property (Gtk.AccessibleProperty.LABEL, "Copying ProleWiki", -1);
    }

    private async void copy () {
        if (working) return;
        working = true;
        var mine = downloading = new Cancellable ();
        var w = chosen_wiki ();
        fill_list ();
        work.visible = true;
        work_bar.fraction = 0;
        work_label.label = "Asking ProleWiki…";
        string? file = null, wrong = null;
        try { file = yield w.copy ((stage, done, known) => { if (working) show_copying (stage, done, known); }, mine); }
        catch (Error e) { if (!mine.is_cancelled ()) wrong = e.message; }
        working = false;
        downloading = null;
        work.visible = false;
        if (file != null) library.look ();
        fill_here ();
        fill_list ();
        if (file != null) changed (file);
        if (wrong != null) yield Crimson.tell (window (), "ProleWiki wasn't copied", wrong);
        else if (file != null && w.missing > 0) yield Crimson.tell (window (), "ProleWiki was copied", "Its server couldn't give %d of the pages, so they're missing.".printf (w.missing));
    }
}

}

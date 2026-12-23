// SPDX-License-Identifier: GPL-3.0-or-later
// Installed models highlight the Assistant selection. Downloads show progress in place.
namespace Models {

public class LibraryPage : Gtk.Box {
    private weak ModelsWindow win;
    private Gtk.Box message_slot = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    // what's updated in place while a download, a check or an import runs, by model ID
    private HashTable<string, Gtk.ProgressBar> bars = new HashTable<string, Gtk.ProgressBar> (str_hash, str_equal);
    private HashTable<string, Gtk.Label> figures = new HashTable<string, Gtk.Label> (str_hash, str_equal);
    private Gtk.ProgressBar? import_bar = null;

    public LibraryPage (ModelsWindow win) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 14);
        this.win = win;
        margin_start = 22;
        margin_top = 18;
        margin_end = 28;
        margin_bottom = 28;
    }

    public void build () {
        for (var c = get_first_child (); c != null; c = get_first_child ()) remove (c);
        bars.remove_all ();
        figures.remove_all ();
        import_bar = null;

        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var title = Crimson.display ("Library");
        title.hexpand = true;
        top.append (title);
        var add = Crimson.pill ("Add a model file…");
        add.name = "library:add";
        add.valign = Gtk.Align.CENTER;
        add.clicked.connect (() => win.choose_file.begin ());
        top.append (add);
        append (top);
        append (Crimson.muted ("Drop a GGUF file here or choose a model below."));
        message_slot = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        append (message_slot);
        show_message ();

        var lib = win.lib;
        if (lib == null) {
            if (win.problem != "") append (Crimson.empty_state ("dialog-warning-symbolic", "Models can't see its library", win.problem));
            return;
        }
        append (Crimson.lcd ({ "Free on this drive", "Models", "Memory" },
                             { Words.size (lib.free), "%u".printf (lib.models.length), lib.memory > 0 ? Words.size (lib.memory) : "—" }));

        append (Crimson.kicker ("Installed", true));
        if (win.importing != "") {
            var p = Crimson.panel (Gtk.Orientation.HORIZONTAL, 14);
            var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
            words.hexpand = true;
            words.append (strong ("Adding %s".printf (win.importing)));
            import_bar = new Gtk.ProgressBar ();
            import_bar.fraction = win.import_fraction;
            import_bar.update_property (Gtk.AccessibleProperty.LABEL, "Copying %s".printf (win.importing), -1);
            words.append (import_bar);
            p.append (words);
            var stop = Crimson.pill ("Stop");
            stop.valign = Gtk.Align.CENTER;
            stop.clicked.connect (() => win.stop_import ());
            p.append (stop);
            append (p);
        }
        if (lib.models.length == 0) {
            var empty = Crimson.empty_state ("folder-download-symbolic", "No models yet",
                "Download one below (the smallest is the quickest to try), or add a GGUF file of your own.");
            empty.margin_top = 8;
            empty.margin_bottom = 8;
            append (empty);
        } else {
            var list = Crimson.panel (Gtk.Orientation.VERTICAL, 0);
            for (int i = 0; i < lib.models.length; i++) {
                if (i > 0) list.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
                list.append (installed_row (lib.models[i], lib.entry (lib.models[i].id)));
            }
            append (list);
        }

        var offered = lib.to_download ();
        var plain = new GenericArray<CatalogEntry> ();
        var abliterated = new GenericArray<CatalogEntry> ();
        foreach (var e in offered) (e.abliterated_by == "" ? plain : abliterated).add (e);
        if (plain.length > 0)
            offer_list ("Available to download", "Downloads share your IP address and the file name with Hugging Face.", plain);
        if (abliterated.length > 0)
            offer_list ("Abliterated versions", "The same models, changed by huihui-ai, not by Qwen or Google, so that they seldom refuse. " +
                "They can write harmful or untrue things the originals would decline, and can be less accurate. " +
                "Not for children, or for a computer people share.", abliterated);
        var note = new Gtk.Label ("While it answers, a model can take more memory than its file. Close other programs if this computer has less than 8 GB.");
        note.add_css_class ("caption");
        note.xalign = 0;
        note.wrap = true;
        append (note);
    }

    private void offer_list (string title, string about, GenericArray<CatalogEntry> entries) {
        append (Crimson.kicker (title, true));
        var words = Crimson.muted (about);
        words.wrap = true;
        words.xalign = 0;
        append (words);
        var list = Crimson.panel (Gtk.Orientation.VERTICAL, 0);
        for (int i = 0; i < entries.length; i++) {
            if (i > 0) list.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));
            list.append (offer_row (entries[i]));
        }
        append (list);
    }

    public void show_message () {
        message_slot.visible = win.message != "";
        for (var c = message_slot.get_first_child (); c != null; c = message_slot.get_first_child ()) message_slot.remove (c);
        if (win.message == "") return;
        var l = new Gtk.Label (win.message);
        l.wrap = true;
        l.xalign = 0;
        l.halign = Gtk.Align.START;
        l.add_css_class (win.message_bad ? "badge" : "status");
        if (win.message_bad) l.add_css_class ("accent");
        l.accessible_role = Gtk.AccessibleRole.STATUS;
        message_slot.append (l);
        l.announce (win.message, win.message_bad ? Gtk.AccessibleAnnouncementPriority.HIGH : Gtk.AccessibleAnnouncementPriority.MEDIUM);
    }

    private static Gtk.Label strong (string text) {
        var l = new Gtk.Label (text);
        l.add_css_class ("h2");
        l.xalign = 0;
        l.wrap = true;
        l.wrap_mode = Pango.WrapMode.WORD_CHAR;
        return l;
    }

    private static Gtk.Label sentence (string text) {
        var l = new Gtk.Label (text);
        l.add_css_class ("caption");
        l.xalign = 0;
        l.wrap = true;
        l.wrap_mode = Pango.WrapMode.WORD_CHAR;
        l.max_width_chars = 70;
        return l;
    }

    private Gtk.Box row_frame (string name, string badge, out Gtk.Box words) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 14);
        row.margin_top = 12;
        row.margin_bottom = 12;
        row.margin_start = 4;
        row.margin_end = 4;
        words = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        words.hexpand = true;
        words.valign = Gtk.Align.CENTER;
        var line = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        line.append (strong (name));
        if (badge != "") line.append (Crimson.badge (badge));
        words.append (line);
        row.append (words);
        return row;
    }

    private Gtk.Label size_label (int64 bytes) {
        var l = new Gtk.Label (Words.size (bytes));
        l.add_css_class ("muted");
        l.valign = Gtk.Align.CENTER;
        return l;
    }

    private Gtk.Widget installed_row (ModelInfo m, CatalogEntry? e) {
        Gtk.Box words;
        bool checking = win.checks.contains (m.id);
        var row = row_frame (m.name, checking ? "Checking" : Words.badge (m), out words);
        words.append (sentence (Words.provenance (m, e)));
        if (checking) {
            var bar = new Gtk.ProgressBar ();
            bar.fraction = win.check_fraction.get (m.id) ?? 0;
            bar.update_property (Gtk.AccessibleProperty.LABEL, "Checking %s".printf (m.name), -1);
            words.append (bar);
            bars.insert (m.id, bar);
        }
        row.append (size_label (m.size));
        bool selected = win.assistant.selected_model == m.id;
        var ask = Crimson.pill (selected ? "Assistant" : "Use model", selected);
        ask.name = "ask:" + m.id;
        ask.valign = Gtk.Align.CENTER;
        ask.update_property (Gtk.AccessibleProperty.LABEL, "Use %s in Assistant".printf (m.name), -1);
        ask.tooltip_text = selected ? "Open Assistant with this model" : "Use this model in Assistant";
        ask.clicked.connect (() => {
            win.show_page ("assistant");
            win.assistant.choose (m.id);
        });
        row.append (ask);

        var more = new Gtk.MenuButton ();
        more.icon_name = "view-more-symbolic";
        more.name = "more:" + m.id;
        more.has_frame = false;
        more.valign = Gtk.Align.CENTER;
        more.tooltip_text = "More for %s".printf (m.name);
        more.update_property (Gtk.AccessibleProperty.LABEL, "More for %s".printf (m.name), -1);
        var pop = new Gtk.Popover ();
        var items = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        items.append (menu_item ("Ask model directly", pop, () => win.ask_with (m.id)));
        items.append (menu_item ("Check again", pop, () => win.check (m), !checking));
        items.append (menu_item ("Details", pop, () => win.details.begin (m)));
        items.append (menu_item ("Remove…", pop, () => win.remove.begin (m), !checking));
        pop.child = items;
        more.popover = pop;
        row.append (more);
        return row;
    }

    private delegate void Then ();

    private static Gtk.Button menu_item (string text, Gtk.Popover pop, owned Then then, bool sensitive = true) {
        var b = new Gtk.Button.with_label (text);
        b.add_css_class ("flat");
        ((Gtk.Label) b.child).xalign = 0;
        b.sensitive = sensitive;
        b.clicked.connect (() => { pop.popdown (); then (); });
        return b;
    }

    private Gtk.Widget offer_row (CatalogEntry e) {
        var d = win.downloads.get (e.id);
        Gtk.Box words;
        string badge = d != null ? "Downloading" : e.partial > 0 ? "Paused" : "";
        var row = row_frame (e.name, badge, out words);
        words.append (sentence (Words.offer (e, d != null)));
        if (d != null) {
            var bar = new Gtk.ProgressBar ();
            bar.fraction = d.fraction;
            bar.update_property (Gtk.AccessibleProperty.LABEL, "Downloading %s".printf (e.name), -1);
            bar.margin_top = 4;
            words.append (bar);
            var fig = new Gtk.Label (Words.progress (d.stage, d.done, d.total, d.rate));
            fig.add_css_class ("caption");
            fig.xalign = 0;
            words.append (fig);
            bars.insert (e.id, bar);
            figures.insert (e.id, fig);
        }
        row.append (size_label (e.size));
        if (d != null) {
            var pause = Crimson.pill ("Pause");
            pause.name = "pause:" + e.id;
            pause.valign = Gtk.Align.CENTER;
            pause.update_property (Gtk.AccessibleProperty.LABEL, "Pause %s".printf (e.name), -1);
            pause.clicked.connect (() => win.downloads.pause (e.id));
            row.append (pause);
        } else if (e.partial > 0) {
            if (e.size > 0) {
                var progress = new Gtk.ProgressBar ();
                progress.fraction = ((double) e.partial / e.size).clamp (0, 1);
                progress.update_property (Gtk.AccessibleProperty.LABEL, "Paused download of %s".printf (e.name), -1);
                words.append (progress);
            }
            var discard = Crimson.pill ("Discard…");
            discard.name = "discard:" + e.id;
            discard.valign = Gtk.Align.CENTER;
            discard.update_property (Gtk.AccessibleProperty.LABEL, "Discard what's downloaded of %s".printf (e.name), -1);
            discard.clicked.connect (() => win.discard.begin (e));
            row.append (discard);
            var resume = Crimson.pill ("Resume");
            resume.name = "download:" + e.id;
            resume.valign = Gtk.Align.CENTER;
            resume.update_property (Gtk.AccessibleProperty.LABEL, "Resume %s".printf (e.name), -1);
            resume.clicked.connect (() => win.download (e));
            row.append (resume);
        } else {
            var get = Crimson.pill ("Download");
            get.name = "download:" + e.id;
            get.valign = Gtk.Align.CENTER;
            get.update_property (Gtk.AccessibleProperty.LABEL, "Download %s, %s".printf (e.name, Words.size (e.size)), -1);
            get.clicked.connect (() => win.download (e));
            row.append (get);
        }
        return row;
    }

    /// A download's progress, on its row; false when the row isn't drawn for it yet (the page is redrawn then).
    public bool update_progress (Download d) {
        var bar = bars.get (d.id);
        var fig = figures.get (d.id);
        if (bar == null || fig == null) return false;
        bar.fraction = d.fraction;
        fig.label = Words.progress (d.stage, d.done, d.total, d.rate);
        return true;
    }

    public void update_check (string id) {
        var bar = bars.get (id);
        if (bar != null) bar.fraction = win.check_fraction.get (id) ?? 0;
    }

    public void update_import () {
        if (import_bar != null) import_bar.fraction = win.import_fraction;
    }
}

}

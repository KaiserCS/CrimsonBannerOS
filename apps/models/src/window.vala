// SPDX-License-Identifier: GPL-3.0-or-later
// Models' window (PLAN.md, "Design"): a sidebar with the app's name and Library, Ask, Assistant and How it works,
// as the planning suite's are. The window draws; the helper does everything to the files. The answers on the Ask
// page live as long as this window, and asking stops when it closes; downloads belong to the application.
namespace Models {

public class ModelsWindow : Gtk.ApplicationWindow {
    public Library? lib = null;
    public string? program;
    public Downloads downloads;
    /// The last model asked, also used by the taskbar microphone.
    public string last_used = "";
    /// The page's message: what was just done, or what went wrong.
    public string message = "";
    public bool message_bad;
    /// A file being copied in, with its progress.
    public string importing = "";
    public double import_fraction;
    /// Installed models being checked again, by ID, with their progress.
    public HashTable<string, Request> checks = new HashTable<string, Request> (str_hash, str_equal);
    public HashTable<string, double?> check_fraction = new HashTable<string, double?> (str_hash, str_equal);
    private Request? import_request = null;
    private bool discovering = false;
    private bool discover_again = false;
    private string discover_error = "";

    private Gtk.Stack stack = new Gtk.Stack ();
    private string page = "assistant";
    private Gtk.Box nav = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Button[] nav_buttons = {};
    private Gtk.ScrolledWindow library_scroll = new Gtk.ScrolledWindow ();
    public LibraryPage library_page;
    public AskPage ask_page;
    public AssistantPage assistant;

    private const string[] PAGES = { "assistant", "Assistant", "ask", "Ask model", "library", "Library", "how", "How it works" };

    public ModelsWindow (Gtk.Application app, Downloads downloads) {
        Object (application: app, title: "Models");
        this.downloads = downloads;
        program = downloads.program;
        set_default_size (1040, 760);
        Crimson.glass_window (this);   // DESIGN.md, "Glass"
        last_used = Assistant.last_model ();

        var side = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        side.width_request = 168;
        side.margin_start = 14;
        side.margin_top = 16;
        side.margin_end = 14;
        side.margin_bottom = 14;
        var k = Crimson.kicker ("Crimson Banner OS", true);
        k.wrap = false;
        k.margin_start = 10;
        side.append (k);
        var name = Crimson.display ("Models");
        name.wrap = false;
        name.margin_start = 10;
        name.margin_bottom = 14;
        side.append (name);
        string[] icons = { "audio-input-microphone-symbolic", "document-edit-symbolic",
                           "folder-symbolic", "help-about-symbolic" };
        nav.accessible_role = Gtk.AccessibleRole.LIST;
        for (int i = 0; i < PAGES.length; i += 2) {
            var id = PAGES[i];
            var b = Crimson.nav (PAGES[i + 1]);
            var line = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            line.append (new Gtk.Image.from_icon_name (icons[i / 2]));
            line.append (new Gtk.Label (PAGES[i + 1]));
            b.child = line;
            b.update_property (Gtk.AccessibleProperty.LABEL, PAGES[i + 1], -1);
            b.clicked.connect (() => show_page (id));
            nav.append (b);
            nav_buttons += b;
        }
        side.append (nav);
        var spacer = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        spacer.vexpand = true;
        side.append (spacer);
        var foot = new Gtk.Label ("Questions stay on\nthis computer.");
        foot.add_css_class ("caption");
        foot.xalign = 0;
        foot.margin_start = 10;
        foot.margin_end = 6;
        side.append (foot);

        library_page = new LibraryPage (this);
        library_scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        library_scroll.child = library_page;
        stack.add_named (library_scroll, "library");
        ask_page = new AskPage (this);
        stack.add_named (ask_page, "ask");
        assistant = new AssistantPage (this);
        stack.add_named (assistant, "assistant");
        var how_scroll = new Gtk.ScrolledWindow ();
        how_scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        how_scroll.child = how_page ();
        stack.add_named (how_scroll, "how");
        stack.hexpand = true;
        stack.vexpand = true;

        var root = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        Crimson.on_glass (side);
        root.append (side);
        root.append (Crimson.deck_sheet (stack, "beside"));
        child = root;

        // F6 moves between the sidebar and the page, as in Settings and Software; Escape stops an answer
        var keys = new Gtk.EventControllerKey ();
        keys.propagation_phase = Gtk.PropagationPhase.CAPTURE;
        keys.key_pressed.connect ((k, c, m) => {
            if (k == Gdk.Key.F6) {
                var current = get_focus ();
                if (current != null && current.is_ancestor (stack)) {
                    for (int i = 0; i < PAGES.length; i += 2)
                        if (PAGES[i] == page) return nav_buttons[i / 2].grab_focus ();
                }
                return stack.visible_child.child_focus (Gtk.DirectionType.TAB_FORWARD);
            }
            if (page == "ask" && ask_page.tab_key (k, m)) return true;
            if (page == "assistant") {
                if (assistant.tab_key (k, m)) return true;
                if (k == Gdk.Key.Escape) return assistant.stop ();
                if (k == Gdk.Key.space && (m & Gdk.ModifierType.CONTROL_MASK) != 0) {
                    assistant.toggle_talk ();
                    return true;
                }
            }
            if (k == Gdk.Key.Escape && page == "ask" && ask_page.stop ()) return true;
            return false;
        });
        ((Gtk.Widget) this).add_controller (keys);

        // a .gguf dropped on the window is added as if chosen with Add a model file…
        var drop = new Gtk.DropTarget (typeof (Gdk.FileList), Gdk.DragAction.COPY);
        drop.drop.connect ((v, x, y) => {
            var files = ((Gdk.FileList) v.get_boxed ()).get_files ();
            foreach (var f in files) {
                if (f.get_basename () != null && f.get_basename ().down ().has_suffix (".gguf")) {
                    confirm_import.begin (f);
                    return true;
                }
            }
            say ("Only GGUF files can be added: their names end in .gguf.", true);
            return false;
        });
        ((Gtk.Widget) this).add_controller (drop);

        downloads.changed.connect (on_progress);
        downloads.ended.connect (on_download_ended);
        // what's still running when the window closes: an answer stops, a download carries on
        close_request.connect (() => {
            assistant.stop ();
            ask_page.stop ();
            if (import_request != null) import_request.cancel ();
            foreach (var r in checks.get_values ()) r.cancel ();
            downloads.changed.disconnect (on_progress);
            downloads.ended.disconnect (on_download_ended);
            return false;
        });

        show_page ("assistant");
        refresh ();
    }

    public void show_page (string id) {
        if (page == "assistant" && id != page) assistant.stop ();
        page = id;
        stack.visible_child_name = id;
        for (int i = 0; i < PAGES.length; i += 2) {
            if (PAGES[i] == id) nav_buttons[i / 2].add_css_class ("on");
            else nav_buttons[i / 2].remove_css_class ("on");
        }
        if (id == "ask") ask_page.focus_question ();
        if (id == "library" && lib != null) library_page.build ();
    }

    public string current_page { get { return page; } }

    // ── what the helper says ──

    /// Ask the helper what's here again, and redraw the Library and the Ask page's models.
    public void refresh () {
        if (discovering) { discover_again = true; return; }
        discovering = true;
        var r = new Request (program, Helper.request ("discover"), 30);
        r.done.connect ((ev) => {
            discovering = false;
            var found = Library.from_event (ev);
            if (found == null) discover_error = "Models' helper is a different version from this window. Reinstall Models.";
            else { lib = found; discover_error = ""; }
            redraw ();
            if (discover_again) { discover_again = false; refresh (); }
        });
        r.failed.connect ((code, msg) => {
            discovering = false;
            discover_error = code == "helper_missing"
                ? "Models' helper, crimson-models-helper, isn't installed. Reinstall Models from Software."
                : "Models' helper didn't answer: " + msg;
            redraw ();
            if (discover_again) { discover_again = false; refresh (); }
        });
    }

    public string problem { get { return discover_error; } }

    private void redraw () {
        var v = library_scroll.vadjustment.value;
        var focused = get_focus ();
        string? focus_name = focused != null ? focused.name : null;
        ask_page.models_changed ();
        assistant.models_changed ();
        library_page.build ();
        Idle.add (() => {
            library_scroll.vadjustment.value = v;
            // refreshing redraws rows; focus stays on the control that was used (PLAN.md, "Keyboard")
            if (focus_name != null && focus_name != "" && focus_name.contains (":")) {
                var w = find_named (library_page, focus_name);
                if (w != null) w.grab_focus ();
            }
            return Source.REMOVE;
        });
    }

    private static Gtk.Widget? find_named (Gtk.Widget root, string name) {
        if (root.name == name) return root;
        for (var c = root.get_first_child (); c != null; c = c.get_next_sibling ()) {
            var w = find_named (c, name);
            if (w != null) return w;
        }
        return null;
    }

    public void say (string text, bool bad = false) {
        message = text;
        message_bad = bad;
        library_page.show_message ();
    }

    // ── downloads ──

    public void download (CatalogEntry e) {
        message = "";
        downloads.start (e.id, e.name, e.partial, e.size);
        redraw ();
    }

    private void on_progress (Download d) {
        if (!library_page.update_progress (d)) redraw ();
    }

    private void on_download_ended (string id, string name, string? code, string msg) {
        if (code == null) say ("%s is ready to ask.".printf (name));
        else if (code == "cancelled") say ("%s is paused. Resume carries on from where it stopped.".printf (name));
        else say ("%s didn't finish downloading. %s".printf (name, msg), true);
        refresh ();
    }

    public async void discard (CatalogEntry e) {
        int answer = yield Crimson.ask (this, "Discard what's downloaded of %s?".printf (e.name),
            "%s of %s is on this computer. Discarding deletes it, and a download later starts from the beginning.".printf (
                Words.size (e.partial), Words.size (e.size)), { "Cancel", "Discard" }, 0, 1, true);
        if (answer != 1) return;
        var req = Helper.request ("remove");
        req.set_string_member ("model", e.id);
        req.set_boolean_member ("partial", true);
        run_simple (req, "What was downloaded of %s is discarded.".printf (e.name));
    }

    // ── the models on this computer ──

    public async void remove (ModelInfo m) {
        int answer = yield Crimson.ask (this, "Remove %s?".printf (m.name),
            "Its file is deleted from this computer, freeing %s.%s".printf (Words.size (m.size),
                m.source == "qwen" ? " You can download it again later." : " To have it again, you'll need your own copy."),
            { "Cancel", "Remove" }, 0, 1, true);
        if (answer != 1) return;
        var req = Helper.request ("remove");
        req.set_string_member ("model", m.id);
        if (last_used == m.id) remember_last ("");
        run_simple (req, "%s is removed.".printf (m.name));
    }

    private void run_simple (Json.Object req, string done) {
        var r = new Request (program, req, 60);
        r.done.connect (() => { say (done); refresh (); });
        r.failed.connect ((code, msg) => { say (msg, true); refresh (); });
    }

    public void check (ModelInfo m) {
        if (checks.contains (m.id)) return;
        var req = Helper.request ("check");
        req.set_string_member ("model", m.id);
        var r = new Request (program, req, 3600);
        checks.insert (m.id, r);
        check_fraction.insert (m.id, 0);
        string id = m.id, name = m.name, source = m.source;
        r.progress.connect ((stage, done, total, rate) => {
            check_fraction.insert (id, total > 0 ? (double) done / total : 0);
            library_page.update_check (id);
        });
        r.done.connect ((ev) => {
            checks.remove (id);
            bool matched = ev.has_member ("matched") && ev.get_boolean_member ("matched");
            if (source == "qwen")
                say (matched ? "%s still matches its published SHA-256.".printf (name)
                             : "%s no longer matches its published SHA-256. Remove it and download it again.".printf (name),
                     !matched);
            else say ("%s is checked: its SHA-256 is recorded, in Details. There's no publisher's digest to compare it with.".printf (name));
            refresh ();
        });
        r.failed.connect ((code, msg) => {
            checks.remove (id);
            say (code == "cancelled" ? "Checking %s stopped.".printf (name) : msg, code != "cancelled");
            refresh ();
        });
        redraw ();
    }

    public async void details (ModelInfo m) {
        var e = lib != null ? lib.entry (m.id) : null;
        var lines = new GenericArray<string> ();
        if (m.source == "qwen" && e != null) {
            lines.add ("Address: " + e.url);
            lines.add ("Revision: " + e.revision);
            lines.add ("Published by: " + e.publisher);
            if (e.abliterated_by != "") lines.add ("Abliterated by: " + e.abliterated_by);
            lines.add ("Published SHA-256: " + e.sha256);
            if (m.sha256 != "" && m.sha256 != e.sha256) lines.add ("This file's SHA-256: " + m.sha256);
            lines.add ("Licence: " + e.licence);
        } else {
            if (m.original != "") lines.add ("Original file: " + m.original);
            if (m.added != "") lines.add ("Added: " + Words.date (m.added));
            lines.add (m.sha256 != "" ? "SHA-256: " + m.sha256 : "SHA-256: not worked out yet. Check again works it out.");
            lines.add ("Licence: not known. A model file doesn't say; ask whoever gave it to you.");
        }
        lines.add ("Size: " + Words.size (m.size));
        lines.add ("File: " + m.id + ".gguf, in " + library_folder ());
        yield Crimson.tell (this, m.name, string.joinv ("\n", lines.data));
    }

    public static string library_folder () {
        return Path.build_filename (Environment.get_user_data_dir (), "crimson-models");
    }

    // ── adding a file of your own ──

    public async void choose_file () {
        var dialog = new Gtk.FileDialog ();
        dialog.title = "Add a model file";
        var filter = new Gtk.FileFilter ();
        filter.name = "GGUF models";
        filter.add_pattern ("*.gguf");
        filter.add_pattern ("*.GGUF");
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (filter);
        dialog.filters = filters;
        try {
            var f = yield dialog.open (this, null);
            if (f != null) yield confirm_import (f);
        } catch (Error e) { }
    }

    public async void confirm_import (File f) {
        if (import_request != null) { say ("Wait for the file being added to finish.", true); return; }
        if (f.get_path () == null) { say ("Models can add a file only from this computer's own folders.", true); return; }
        int answer = yield Crimson.ask (this, "Add %s?".printf (f.get_basename ()),
            "It's copied into your library as it is. There's no publisher's digest to check it against, so only add a file from somewhere you trust.",
            { "Cancel", "Add" }, 0, 1);
        if (answer != 1) return;
        var req = Helper.request ("import");
        req.set_string_member ("path", f.get_path ());
        importing = f.get_basename ();
        import_fraction = 0;
        message = "";
        var r = new Request (program, req, 3600);
        import_request = r;
        r.progress.connect ((stage, done, total, rate) => {
            import_fraction = total > 0 ? (double) done / total : 0;
            library_page.update_import ();
        });
        r.done.connect ((ev) => {
            import_request = null;
            string name = importing;
            importing = "";
            say ("%s is in your library.".printf (name));
            refresh ();
        });
        r.failed.connect ((code, msg) => {
            import_request = null;
            importing = "";
            say (code == "exists" ? "A file of that name is in your library already. Rename yours to add it too." : msg, true);
            refresh ();
        });
        redraw ();
    }

    public void stop_import () {
        if (import_request != null) import_request.cancel ();
    }

    // ── asking ──

    // Leave room for Voice setup alongside long imported filenames.
    public static void limit_model_name (Gtk.DropDown dropdown) {
        dropdown.factory = model_labels (false);
        dropdown.list_factory = model_labels (true);
    }

    private static Gtk.ListItemFactory model_labels (bool menu) {
        var factory = new Gtk.SignalListItemFactory ();
        factory.setup.connect ((obj) => {
            var label = new Gtk.Label (null);
            label.xalign = 0;
            label.ellipsize = Pango.EllipsizeMode.MIDDLE;
            label.max_width_chars = menu ? 42 : 22;
            if (menu) label.width_chars = 26;
            ((Gtk.ListItem) obj).child = label;
        });
        factory.bind.connect ((obj) => {
            var item = (Gtk.ListItem) obj;
            var name = ((Gtk.StringObject) item.item).string;
            ((Gtk.Label) item.child).label = name;
            item.child.tooltip_text = name;
        });
        return factory;
    }

    public void ask_with (string id) {
        ask_page.choose (id);
        show_page ("ask");
    }

    public void remember_last (string id) {
        last_used = id;
        // only the model's file name, never a question or an answer
        var dir = Path.build_filename (Environment.get_user_config_dir (), "crimson-models");
        DirUtils.create_with_parents (dir, 0700);
        try { FileUtils.set_contents (Path.build_filename (dir, "last-model"), id); } catch (Error e) { }
    }

    // ── How it works ──

    private Gtk.Widget how_page () {
        var col = page_column ();
        col.append (Crimson.display ("How it works"));
        string[,] topics = {
            { "Assistant or Ask model?",
              "Assistant handles desktop commands, speech and questions about project policy or literature. Choose Ask model to skip those and adjust answer length and CPU use." },
            { "What is every model told?",
              "Each local model run is asked to be a loyal, helpful comrade who gives honest advice on economic matters and everyday tasks. It starts with the project’s socialist values: solidarity, workers’ dignity and democratic control of shared resources. They guide advice. They never replace facts, and Planner’s rules about figures still apply." },
            { "What stays private?",
              "Your questions and answers stay on this computer. A model sees what was said earlier in the same tab, and nothing from the others. Closing a tab or the window clears it. Models remembers your last model and voice preferences." },
            { "When does Models go online?",
              "Only downloads you request contact their hosts. Hugging Face sees your IP address and the requested model. Downloads continue after you close Models. Pause or resume them in Library." },
            { "Which files can I trust?",
              "Models checks catalogue downloads against the SHA-256 their publisher gives. Imported files have no publisher check. Only import files you trust. Even verified models can give wrong answers." },
            { "Can a model use the graphics card?",
              "Yes, when ggml-vulkan and the card's Vulkan driver are installed. As much of the model as fits goes on the card, and the rest stays in memory. The processor answers when the card can't." },
            { "Where are the models stored?",
              "Each model is a GGUF file. You can copy it to another computer and add it there. Removing Models leaves this folder in place." }
        };
        for (int i = 0; i < topics.length[0]; i++) {
            var title = new Gtk.Label (topics[i, 0]);
            title.add_css_class ("h2");
            title.xalign = 0;
            title.wrap = true;
            var section = new Gtk.Box (Gtk.Orientation.VERTICAL, 5);
            section.append (title);
            var detail = new Gtk.Label (topics[i, 1]);
            detail.xalign = 0;
            detail.wrap = true;
            detail.max_width_chars = 78;
            section.append (detail);
            col.append (section);
        }
        var path = Crimson.muted (library_folder ());
        path.selectable = true;
        path.wrap_mode = Pango.WrapMode.WORD_CHAR;
        col.append (path);
        return col;
    }

    public static Gtk.Box page_column () {
        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
        col.margin_start = 22;
        col.margin_top = 18;
        col.margin_end = 28;
        col.margin_bottom = 28;
        return col;
    }
}

}

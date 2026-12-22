// SPDX-License-Identifier: GPL-3.0-or-later
// Quizzes' window: a sidebar of places, as Council's, and a page for each: the questions and the one being written,
// practising with cards, presenting to a group, and printing or passing on. What's written is saved as it's written.
namespace Quizzes {

public class QuizWindow : Gtk.ApplicationWindow {
    private const int COMPACT = 760;        // narrower than this, the places go behind a key

    private Quiz? quiz;
    private bool persist;                   // false: the example
    private Progress progress = new Progress ("");
    private Round? round;
    private int picked = -2;                // the card's choice; -2: not answered yet, -1: "I don't know"
    private string page = "quizzes";
    private string selected = "";
    private string message = "";
    private uint save_timer = 0;
    private bool unsaved = false;
    private bool told = false;              // that saving fails
    private bool named = false;             // room for a name on the printed sheet
    private bool compact = false;
    private bool navigating = false;
    private Gtk.Widget? focus_next;         // what has the focus once the page is shown again

    public Presenter? presenter { get; private set; }

    private Gtk.Box side = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Box bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
    private Gtk.Button menu = Crimson.pill ("Places");
    private Gtk.Widget sheet;
    private Gtk.Box nav = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Label quiz_name = new Gtk.Label ("");
    private Gtk.Label file_line = new Gtk.Label ("");
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();

    public static string folder () {
        var docs = Environment.get_user_special_dir (UserDirectory.DOCUMENTS) ?? Path.build_filename (Environment.get_home_dir (), "Documents");
        return Path.build_filename (docs, "Quizzes");
    }

    /// example: a quiz to try, never saved; null: the list of the person's own.
    public QuizWindow (Gtk.Application app, Quiz? example) {
        Object (application: app, title: "Quizzes");
        set_default_size (1080, 780);
        Crimson.glass_window (this);

        side.width_request = 220;
        side.margin_start = 14;
        side.margin_top = 16;
        side.margin_bottom = 14;
        var k = Crimson.kicker ("Quizzes", true);
        k.margin_start = 10;
        side.append (k);
        quiz_name.add_css_class ("h2");
        quiz_name.xalign = 0;
        quiz_name.wrap = true;
        quiz_name.wrap_mode = Pango.WrapMode.WORD_CHAR;
        quiz_name.max_width_chars = 18;
        quiz_name.margin_start = 10;
        quiz_name.margin_bottom = 4;
        side.append (quiz_name);
        nav.margin_top = 10;
        side.append (nav);
        var spacer = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        spacer.vexpand = true;
        side.append (spacer);
        file_line.add_css_class ("caption");
        file_line.xalign = 0;
        file_line.wrap = true;
        file_line.wrap_mode = Pango.WrapMode.CHAR;
        file_line.max_width_chars = 24;
        file_line.margin_start = 10;
        side.append (file_line);
        Crimson.on_glass (side);

        bar.margin_start = bar.margin_end = 14;
        bar.margin_top = bar.margin_bottom = 10;
        menu.clicked.connect (() => { navigating = !navigating; lay_out (); });
        bar.append (menu);
        Crimson.on_glass (bar);

        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.hexpand = scroll.vexpand = true;
        sheet = Crimson.deck_sheet (scroll, "beside");
        var root = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        root.append (side);
        root.append (sheet);
        // lets the window go narrower than the arrangement on screen needs, so the next one can take over (as Weather's)
        var spread = new Gtk.ScrolledWindow ();
        spread.vscrollbar_policy = Gtk.PolicyType.NEVER;
        spread.hexpand = spread.vexpand = true;
        spread.child = root;
        var whole = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        whole.append (bar);
        whole.append (spread);
        child = whole;
        lay_out ();
        ((Gtk.Widget) this).realize.connect (() => {
            get_surface ().layout.connect ((w, h) => {
                if (compact != (w < COMPACT))
                    Idle.add (() => { compact = w < COMPACT; navigating = false; lay_out (); return Source.REMOVE; });
            });
        });

        shortcut ("<Control>n", () => { if (quiz != null) add_question (); });
        shortcut ("<Control>o", () => open_file.begin ());
        shortcut ("<Control>p", () => { if (quiz != null) go ("print"); });
        shortcut ("F5", () => { if (quiz != null) start_presenting (); });
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if (k == Gdk.Key.Escape && page == "question") { go ("questions"); return true; }
            if (page == "practise" && round != null && picked == -2 && (m & Gdk.ModifierType.CONTROL_MASK) == 0) {
                var q = round.current;
                unichar u = Gdk.keyval_to_unicode (Gdk.keyval_to_upper (k));
                int right, n = q != null && q.kind == Kind.CHOICE ? q.written_choices (out right).length : 0;
                if (u >= 'A' && u < 'A' + n) { choose_answer ((int) (u - 'A')); return true; }
            }
            return false;
        });
        ((Gtk.Widget) this).add_controller (keys);

        close_request.connect (() => {
            tidy ();
            if (flush ()) return false;
            leave_unsaved.begin ();
            return true;
        });

        if (example != null) { quiz = example; go ("questions"); } else go ("quizzes");
    }

    private delegate void Act ();

    private void shortcut (string trigger, owned Act act) {
        var c = new Gtk.ShortcutController ();
        c.scope = Gtk.ShortcutScope.GLOBAL;
        c.add_shortcut (new Gtk.Shortcut (Gtk.ShortcutTrigger.parse_string (trigger), new Gtk.CallbackAction (() => { act (); return true; })));
        ((Gtk.Widget) this).add_controller (c);
    }

    private void lay_out () {
        bar.visible = compact;
        side.visible = !compact || navigating;
        side.hexpand = compact;
        side.margin_end = compact ? 14 : 6;
        sheet.visible = !compact || !navigating;
        Crimson.sheet_place (sheet, compact ? "under-bar" : "beside");
        menu.label = navigating ? "Back" : "Places";
    }

    // ── the quiz that's open ──

    public void open_path (string path) {
        try {
            use (Quiz.load (path));
        } catch (Error e) {
            say ("%s can't be opened. %s.".printf (Path.get_basename (path), e.message));
            go ("quizzes");
        }
    }

    private void use (Quiz z) {
        tidy ();
        if (!flush ()) { go (page); return; }         // what's open stays open until it's safe
        quiz = z;
        persist = true;
        progress = Progress.load (Progress.path_for (z.id));
        round = null;
        go ("questions");
    }

    private void changed () {
        if (!persist) return;
        unsaved = true;
        if (save_timer != 0) Source.remove (save_timer);
        save_timer = Timeout.add (700, () => { save_timer = 0; if (!flush ()) tell_unsaved (); return Source.REMOVE; });
    }

    /// Saves what's waiting. False, with the reason in words, when it can't be.
    private bool flush () {
        if (save_timer != 0) { Source.remove (save_timer); save_timer = 0; }
        if (!unsaved || quiz == null) return true;
        try {
            quiz.save ();
            unsaved = false;
            told = false;
            return true;
        } catch (Error e) {
            say ("Your changes couldn't be saved: %s. Use Save a copy, under Print and share, to keep them somewhere else.".printf (e.message));
            return false;
        }
    }

    /// Said once, over the page: drawing the page again would move the place someone is typing at.
    private void tell_unsaved () {
        if (!told) Crimson.tell.begin (this, "Your changes aren't saved", message);
        told = true;
        message = "";
    }

    private async void leave_unsaved () {
        int a = yield Crimson.ask (this, "Close without saving?", message, { "Close without saving", "Cancel" }, 1, 0, true);
        if (a == 0) { unsaved = false; close (); } else go (page);
    }

    /// Drops the question being written if nothing was written in it.
    private void tidy () {
        if (page != "question" || quiz == null) return;
        var q = quiz.question (selected);
        if (q == null || q.prompt.strip () != "" || q.answer.strip () != "" || q.source.strip () != "") return;
        for (int i = 0; i < q.choices.length; i++) if (q.choices[i].strip () != "") return;
        quiz.questions.remove (q);
        changed ();
    }

    private void say (string text) { message = text; }

    // ── the pages ──

    private const string[] PLACES = { "questions", "Questions", "practise", "Practise", "present", "Present", "print", "Print and share",
                                      "quizzes", "Your quizzes" };

    private void go (owned string id, owned string sel = "") {
        if (page == "question" && (id != "question" || sel != "")) tidy ();
        if (quiz == null) id = "quizzes";
        if (id != page) scroll.vadjustment.value = 0;
        page = id;
        if (sel != "") selected = sel;
        Gtk.Widget? c;
        while ((c = nav.get_first_child ()) != null) nav.remove (c);
        for (int i = 0; i < PLACES.length; i += 2) {
            var place = PLACES[i];
            if (quiz == null && place != "quizzes") continue;
            var b = Crimson.nav (PLACES[i + 1]);
            if (page == place || (page == "question" && place == "questions")) {
                b.add_css_class ("on");
                b.update_state (Gtk.AccessibleState.SELECTED, 1, -1);
            }
            b.clicked.connect (() => { navigating = false; go (place); lay_out (); });
            nav.append (b);
        }
        quiz_name.label = quiz == null ? "" : title_of (quiz);
        quiz_name.visible = quiz != null;
        file_line.label = "";
        if (quiz != null) file_line.label = persist ? quiz.path : "An example: nothing is saved";
        focus_next = null;
        Gtk.Widget content;
        switch (page) {
        case "questions": content = questions_page (); break;
        case "question": content = question_page (); break;
        case "practise": content = practise_page (); break;
        case "present": content = present_page (); break;
        case "print": content = print_page (); break;
        default: content = quizzes_page (); break;
        }
        scroll.child = content;
        if (focus_next != null) focus_next.grab_focus ();
    }

    /// Where --page starts.
    public void start_on (string id) {
        if (quiz == null) return;
        if (id == "question" && quiz.questions.length > 0) go ("question", quiz.questions[0].id);
        else if (id == "answer") {
            go ("practise");
            if (round == null) start_round (true, false);
            choose_answer (0);
        } else if (id == "practise") {
            go ("practise");
            start_round (true, false);
        } else if (id == "present-answer") {
            start_presenting ();
            if (presenter != null) presenter.show_answer ();
        } else if (id == "presenting") start_presenting ();
        else go (id);
    }

    private static string title_of (Quiz z) { return z.title.strip () == "" ? "Untitled quiz" : z.title.strip (); }

    private static string count (int n) { return n == 1 ? "1 question" : "%d questions".printf (n); }

    private Gtk.Box page_box (string title, string? about) {
        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
        col.margin_start = col.margin_end = 22;
        col.margin_top = 18;
        col.margin_bottom = 40;
        var t = Crimson.display (title);
        t.wrap = true;
        col.append (t);
        if (about != null) col.append (Crimson.muted (about));
        if (message != "") {
            var p = Crimson.panel ();
            p.append (plain (message));
            p.update_property (Gtk.AccessibleProperty.LABEL, message, -1);
            col.append (p);
            message = "";
        }
        return col;
    }

    private static Gtk.Label plain (string text, bool strong = false) {
        var l = new Gtk.Label (text);
        l.wrap = true;
        l.wrap_mode = Pango.WrapMode.WORD_CHAR;
        l.xalign = 0;
        l.max_width_chars = 76;
        if (strong) l.add_css_class ("h2");
        return l;
    }

    /// Keys side by side.
    private static Gtk.Box keys_row (Gtk.Widget[] keys) {
        var b = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        foreach (var k in keys) b.append (k);
        return b;
    }

    private static Gtk.Box labelled (string label, Gtk.Widget field, Gtk.Widget named) {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        var l = new Gtk.Label (label);
        l.add_css_class ("caption");
        l.xalign = 0;
        b.append (l);
        b.append (field);
        named.update_property (Gtk.AccessibleProperty.LABEL, label, -1);
        return b;
    }

    private delegate void Written (string text);

    private Gtk.Entry entry (string text, string placeholder, owned Written written) {
        var e = new Gtk.Entry ();
        e.text = text;
        e.placeholder_text = placeholder;
        e.hexpand = true;
        e.changed.connect (() => { written (e.text); changed (); });
        return e;
    }

    private Gtk.Widget area (string label, string text, int height, out Gtk.TextView view, owned Written written) {
        var tv = new Gtk.TextView ();
        tv.wrap_mode = Gtk.WrapMode.WORD_CHAR;
        tv.accepts_tab = false;             // Tab goes on to the next field
        tv.buffer.text = text;
        tv.top_margin = tv.bottom_margin = 8;
        tv.left_margin = tv.right_margin = 10;
        tv.buffer.changed.connect (() => { written (tv.buffer.text); changed (); });
        var f = new Gtk.Frame (null);
        f.child = tv;
        tv.height_request = height;
        view = tv;
        return labelled (label, f, tv);
    }

    // ── your quizzes ──

    private Gtk.Widget quizzes_page () {
        var col = page_box ("Your quizzes", "Write questions once, then practise them, present them to a group or print them. Quizzes are kept in Documents, in the Quizzes folder.");
        var start = Crimson.panel ();
        start.append (Crimson.kicker ("New quiz"));
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var name = new Gtk.Entry ();
        name.placeholder_text = "What it's about";
        name.hexpand = true;
        name.update_property (Gtk.AccessibleProperty.LABEL, "Title of the new quiz", -1);
        var make = Crimson.pill ("Start writing", true);
        make.sensitive = false;
        name.changed.connect (() => { make.sensitive = name.text.strip () != ""; });
        name.activate.connect (() => { if (make.sensitive) new_quiz (name.text.strip ()); });
        make.clicked.connect (() => new_quiz (name.text.strip ()));
        focus_next = name;
        row.append (name);
        row.append (make);
        start.append (row);
        col.append (start);

        var list = Crimson.panel ();
        list.append (Crimson.kicker ("On this computer"));
        var paths = new GenericArray<string> ();
        try {
            var dir = Dir.open (folder ());
            string? f;
            while ((f = dir.read_name ()) != null) if (f.has_suffix (".quiz")) paths.add (Path.build_filename (folder (), f));
        } catch (Error e) { }                // no folder yet
        paths.sort ((a, b) => Path.get_basename (a).collate (Path.get_basename (b)));
        for (int i = 0; i < paths.length; i++) list.append (quiz_row (paths[i]));
        if (paths.length == 0) list.append (Crimson.empty_state ("text-x-generic-symbolic", "No quizzes yet", "Name one above, or open one you've been given."));
        var open = Crimson.pill ("Open a file…");
        open.halign = Gtk.Align.START;
        open.clicked.connect (() => open_file.begin ());
        list.append (open);
        col.append (list);
        return col;
    }

    private Gtk.Widget quiz_row (string path) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        words.hexpand = true;
        row.append (words);
        try {
            var z = Quiz.load (path);
            var due = Round.due_count (z, Progress.load (Progress.path_for (z.id)), new DateTime.now_local ());
            words.append (plain (title_of (z), true));
            words.append (Crimson.muted (count (z.questions.length) + (due > 0 ? ", %d to practise today".printf (due) : "")));
            var b = Crimson.pill ("Open");
            b.valign = Gtk.Align.CENTER;
            b.update_property (Gtk.AccessibleProperty.LABEL, "Open " + title_of (z), -1);
            b.clicked.connect (() => open_path (path));
            row.append (b);
        } catch (Error e) {
            words.append (plain (Path.get_basename (path), true));
            words.append (Crimson.muted (e.message + "."));
        }
        return row;
    }

    private void new_quiz (string title) {
        var z = new Quiz (title);
        DirUtils.create_with_parents (folder (), 0755);
        z.path = Quiz.free_path (folder (), title);
        try {
            z.save ();
            use (z);
        } catch (Error e) {
            say ("The quiz couldn't be started: %s.".printf (e.message));
            go ("quizzes");
        }
    }

    private async void open_file () {
        var f = yield choose ("Open a quiz", "Quizzes", { "*.quiz" });
        if (f != null) open_path (f);
    }

    /// A file on this computer the person picks, or null.
    private async string? choose (string title, string kind, string[] patterns) {
        var d = new Gtk.FileDialog ();
        d.title = title;
        var filter = new Gtk.FileFilter ();
        filter.name = kind;
        foreach (var p in patterns) filter.add_pattern (p);
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (filter);
        d.filters = filters;
        try {
            var f = yield d.open (this, null);
            if (f.get_path () != null) return f.get_path ();
            yield Crimson.tell (this, "That file isn't on this computer", "Copy it here first, then open the copy.");
        } catch (Error e) { }                // cancelled
        return null;
    }

    private async string? choose_new (string title, string name) {
        var d = new Gtk.FileDialog ();
        d.title = title;
        d.initial_name = name;
        try {
            var f = yield d.save (this, null);
            if (f.get_path () != null) return f.get_path ();
            yield Crimson.tell (this, "That place isn't on this computer", "Save it here first, then copy it there.");
        } catch (Error e) { }                // cancelled
        return null;
    }

    // ── the questions ──

    private Gtk.Widget questions_page () {
        var col = page_box ("Questions", null);
        var z = quiz;
        var head = Crimson.panel ();
        var title = entry (z.title, "What it's about", (t) => { z.title = t; quiz_name.label = title_of (z); });
        head.append (labelled ("Title", title, title));
        var about = entry (z.about, "Who it's for, or how to go about it", (t) => { z.about = t; });
        head.append (labelled ("Note at the top of the printed sheet", about, about));
        col.append (head);

        var add = Crimson.pill ("New question", true);
        add.tooltip_text = "New question (Ctrl+N)";
        add.clicked.connect (() => add_question ());
        var from = Crimson.pill ("Add from a spreadsheet…");
        from.tooltip_text = "A CSV file whose first line names its columns: question, answer, wrong, source";
        from.clicked.connect (() => import_file.begin ());
        col.append (keys_row ({ add, from }));

        int waiting = z.questions.length - z.ready ().length;
        if (waiting > 0) col.append (Crimson.muted (waiting == 1 ? "1 question isn't finished, so it's left out of practice, presenting and printing."
                                                                 : "%d questions aren't finished, so they're left out of practice, presenting and printing.".printf (waiting)));
        for (int i = 0; i < z.questions.length; i++) col.append (question_row (z.questions[i], i));
        if (z.questions.length == 0) col.append (Crimson.empty_state ("text-x-generic-symbolic", "No questions yet", "Write the first with New question, or add many at once from a spreadsheet."));
        return col;
    }

    private Gtk.Widget question_row (Question q, int i) {
        var id = q.id;
        var p = Crimson.panel (Gtk.Orientation.HORIZONTAL, 12);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        words.hexpand = true;
        words.append (plain ("%d. %s".printf (i + 1, q.prompt.strip () == "" ? "(nothing written yet)" : q.prompt.strip ()), true));
        var missing = q.missing ();
        words.append (Crimson.muted (missing == null ? q.kind.label () : "%s. %s.".printf (q.kind.label (), missing)));
        p.append (words);
        var keys = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        keys.valign = Gtk.Align.CENTER;
        var n = "question %d".printf (i + 1);
        keys.append (move_key ("go-up-symbolic", "Move %s up".printf (n), id, -1, i > 0));
        keys.append (move_key ("go-down-symbolic", "Move %s down".printf (n), id, 1, i + 1 < quiz.questions.length));
        var edit = Crimson.pill ("Edit");
        edit.update_property (Gtk.AccessibleProperty.LABEL, "Edit " + n, -1);
        edit.clicked.connect (() => go ("question", id));
        keys.append (edit);
        p.append (keys);
        return p;
    }

    private string moved = "";              // the question just moved, and which way, so its key keeps the focus
    private int moved_by = 0;

    private Gtk.Button move_key (string icon, string tip, string id, int by, bool can) {
        var b = new Gtk.Button.from_icon_name (icon);
        b.add_css_class ("flat");
        b.tooltip_text = tip;
        b.update_property (Gtk.AccessibleProperty.LABEL, tip, -1);
        b.sensitive = can;
        b.clicked.connect (() => {
            if (!quiz.move (id, by)) return;
            moved = id;
            moved_by = by;
            changed ();
            go ("questions");
            moved = "";
        });
        // at the top or the bottom the same key can't be pressed again: the other one takes the focus
        if (id == moved && can && (by == moved_by || focus_next == null || !focus_next.sensitive)) focus_next = b;
        return b;
    }

    private void add_question () {
        tidy ();
        var q = new Question ();
        // the next is likely of the same kind as the last
        if (quiz.questions.length > 0) q.kind = quiz.questions[quiz.questions.length - 1].kind;
        for (int i = 0; i < 4; i++) q.choices.add ("");
        quiz.questions.add (q);
        changed ();
        page = "questions";
        go ("question", q.id);
    }

    private async void import_file () {
        var path = yield choose ("Add questions from a spreadsheet", "Spreadsheets saved as CSV", { "*.csv", "*.tsv", "*.txt" });
        if (path == null) return;
        Imported found;
        try {
            string data;
            FileUtils.get_contents (path, out data);
            found = Spreadsheet.read (data);
        } catch (Error e) {
            yield Crimson.tell (this, "The file can't be read", e.message);
            return;
        }
        var left = new StringBuilder ();
        for (int i = 0; i < found.problems.length && i < 8; i++) left.append (found.problems[i] + "\n");
        if (found.problems.length > 8) left.append ("And %d more.".printf (found.problems.length - 8));
        if (found.questions.length == 0) {
            yield Crimson.tell (this, "No questions were found", left.str.strip ());
            return;
        }
        var into = quiz;
        int a = yield Crimson.ask (this, "Add %s?".printf (count (found.questions.length)),
            found.problems.length == 0 ? "They go after the ones already here." : "These lines will be left out:\n" + left.str.strip (), { "Add", "Cancel" }, 1, 0);
        if (a != 0 || into != quiz) return;
        for (int i = 0; i < found.questions.length; i++) quiz.questions.add (found.questions[i]);
        changed ();
        say ("Added %s.".printf (count (found.questions.length)));
        go ("questions");
    }

    // ── one question ──

    private Gtk.Widget question_page () {
        var q = quiz.question (selected);
        if (q == null) { page = "questions"; return questions_page (); }
        var col = page_box ("Question %d".printf (quiz.index_of (q.id) + 1), null);
        var state = Crimson.muted ("");
        // said again at every change, beside the writing rather than after it
        Act tell_state = () => {
            var m = q.missing ();
            state.label = m == null ? "Ready to use." : "Not finished. %s.".printf (m);
        };

        var kinds = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        kinds.add_css_class ("deck-seg");
        kinds.halign = Gtk.Align.START;
        foreach (var k in new Kind[] { Kind.CHOICE, Kind.SHORT, Kind.DISCUSSION }) {
            var b = new Gtk.ToggleButton.with_label (k.label ());
            b.active = q.kind == k;
            if (q.kind == k) b.add_css_class ("on");
            var kind = k;
            b.clicked.connect (() => {
                q.kind = kind;
                if (kind == Kind.CHOICE) while (q.choices.length < 4) q.choices.add ("");
                changed ();
                go ("question");
            });
            kinds.append (b);
        }
        col.append (kinds);

        var p = Crimson.panel ();
        Gtk.TextView prompt;
        p.append (area ("Question", q.prompt, 66, out prompt, (t) => { q.prompt = t; tell_state (); }));
        focus_next = prompt;
        if (q.kind == Kind.CHOICE) {
            p.append (Crimson.kicker ("Choices: mark the right one"));
            Gtk.CheckButton? first = null;
            for (int i = 0; i < q.choices.length; i++) {
                int n = i;
                var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
                var mark = new Gtk.CheckButton ();
                if (first == null) first = mark; else mark.group = first;
                mark.active = q.right == n;
                mark.tooltip_text = "This is the right choice";
                mark.update_property (Gtk.AccessibleProperty.LABEL, "Choice %s is right".printf (letter (n)), -1);
                mark.toggled.connect (() => { if (mark.active) { q.right = n; changed (); tell_state (); } });
                row.append (mark);
                row.append (new Gtk.Label (letter (n)));
                var e = entry (q.choices[n], n < 2 ? "" : "Leave empty if there are fewer", (t) => { q.choices[n] = t; tell_state (); });
                e.update_property (Gtk.AccessibleProperty.LABEL, "Choice " + letter (n), -1);
                row.append (e);
                p.append (row);
            }
            if (q.choices.length < Question.MAX_CHOICES) {
                var more = Crimson.pill ("Another choice");
                more.halign = Gtk.Align.START;
                more.clicked.connect (() => { q.choices.add (""); changed (); go ("question"); });
                p.append (more);
            }
        } else {
            Gtk.TextView answer;
            p.append (area (q.kind == Kind.SHORT ? "Answer" : "Points to raise (optional)", q.answer, 66, out answer, (t) => { q.answer = t; tell_state (); }));
        }
        var source = entry (q.source, "A book and page, a rule, a web address", (t) => { q.source = t; });
        p.append (labelled ("Where to read more (optional)", source, source));
        tell_state ();
        p.append (state);
        col.append (p);

        var done = Crimson.pill ("Done", true);
        done.clicked.connect (() => go ("questions"));
        var again = Crimson.pill ("Write another");
        again.clicked.connect (() => add_question ());
        var drop = Crimson.pill ("Delete…");
        drop.clicked.connect (() => delete_question.begin (q));
        col.append (keys_row ({ done, again, drop }));
        return col;
    }

    private async void delete_question (Question q) {
        var from = quiz;
        int a = yield Crimson.ask (this, "Delete this question?", q.prompt.strip (), { "Delete", "Cancel" }, 1, 0, true);
        if (a != 0 || from != quiz) return;
        quiz.questions.remove (q);
        changed ();
        go ("questions");
    }

    // ── practising ──

    private Gtk.Widget practise_page () {
        var col = page_box ("Practise", round != null ? null : "One card at a time. A question you know comes back after longer and longer rests. One you miss comes back the same day.");
        if (round != null) {
            if (round.current != null) card (col, round.current); else round_over (col);
            return col;
        }
        int all = Round.askable (quiz).length, due = Round.due_count (quiz, progress, new DateTime.now_local ());
        if (all == 0) {
            col.append (Crimson.empty_state ("text-x-generic-symbolic", "Nothing to practise yet", "Finish a multiple choice or short answer question first."));
            return col;
        }
        col.append (Crimson.lcd ({ "To practise today", "Resting" }, { due.to_string (), (all - due).to_string () }));
        if (due == 0) col.append (plain ("You've done today's. The rest can wait, or go through them all anyway."));
        var today = Crimson.pill ("Start", true);
        today.clicked.connect (() => start_round (false));
        var every = Crimson.pill ("Go through all %d".printf (all), due == 0);
        every.clicked.connect (() => start_round (true));
        var forget = Crimson.pill ("Forget my results…");
        forget.clicked.connect (() => forget_results.begin ());
        Gtk.Widget[] keys = {};
        if (due > 0) keys += today;
        if (due < all) keys += every;
        if (progress.any) keys += forget;
        focus_next = keys[0];
        col.append (keys_row (keys));
        col.append (Crimson.muted ("Your results stay on this computer. They aren't part of the quiz's file, so nobody you give it to sees them."));
        return col;
    }

    private void start_round (bool everything, bool shuffled = true) {
        round = new Round (quiz, progress, new DateTime.now_local (), everything, shuffled ? new Rand () : null);
        picked = -2;
        if (round.total == 0) round = null;
        go ("practise");
    }

    private void card (Gtk.Box col, Question q) {
        col.append (Crimson.muted ("%d of %d known".printf (round.known, round.total)));
        var p = Crimson.panel (Gtk.Orientation.VERTICAL, 12);
        p.append (plain (q.prompt.strip (), true));
        bool open = picked == -2;
        int right = -1;
        if (q.kind == Kind.CHOICE) {
            var list = q.written_choices (out right);
            for (int i = 0; i < list.length; i++) {
                int n = i;
                var said = "%s.  %s".printf (letter (i), list[i]);
                if (!open && i == right) said += "  (right)";
                else if (!open && i == picked) said += "  (your choice)";
                var b = new Gtk.Button ();
                b.add_css_class ("deck-key");
                b.child = plain (said);
                if (!open && i == right) b.add_css_class ("on");
                b.can_target = b.focusable = open;
                b.clicked.connect (() => choose_answer (n));
                if (open && i == 0) { focus_next = b; b.update_property (Gtk.AccessibleProperty.DESCRIPTION, q.prompt, -1); }
                p.append (b);
            }
        }
        if (!open) {
            string verdict = "The answer";
            if (q.kind == Kind.CHOICE) verdict = picked == right ? "Right" : "The answer is " + letter (right);
            p.append (Crimson.kicker (verdict, true));
            if (q.kind != Kind.CHOICE) p.append (plain (q.answer_text ()));
            if (q.source.strip () != "") p.append (Crimson.muted ("Source: " + q.source.strip ()));
        }
        col.append (p);

        Gtk.Widget[] keys = {};
        if (open) {
            var show = Crimson.pill (q.kind == Kind.CHOICE ? "I don't know" : "Show the answer", q.kind != Kind.CHOICE);
            show.clicked.connect (() => choose_answer (-1));
            if (q.kind != Kind.CHOICE) { focus_next = show; show.update_property (Gtk.AccessibleProperty.DESCRIPTION, q.prompt, -1); }
            keys += show;
        } else if (q.kind == Kind.CHOICE) {
            var next = Crimson.pill ("Next", true);
            bool knew = picked == right;
            next.clicked.connect (() => answered (knew));
            next.update_property (Gtk.AccessibleProperty.DESCRIPTION, (knew ? "Right. " : "The answer is ") + q.answer_text (), -1);
            focus_next = next;
            keys += next;
        } else {
            var yes = Crimson.pill ("I knew it", true);
            yes.clicked.connect (() => answered (true));
            yes.update_property (Gtk.AccessibleProperty.DESCRIPTION, q.answer_text (), -1);
            var no = Crimson.pill ("Not yet");
            no.clicked.connect (() => answered (false));
            focus_next = yes;
            keys += yes;
            keys += no;
        }
        var stop = Crimson.pill ("Stop");
        stop.clicked.connect (() => { round = null; go ("practise"); });
        keys += stop;
        col.append (keys_row (keys));
    }

    private void choose_answer (int n) { picked = n; go ("practise"); }

    private void answered (bool knew) {
        round.answer (knew);
        picked = -2;
        try { progress.save (); } catch (Error e) { say ("Your results couldn't be kept: %s.".printf (e.message)); }
        go ("practise");
    }

    private void round_over (Gtk.Box col) {
        col.append (plain ("That's all of them.", true));
        int missed = round.missed_count;
        string how = "You knew every one the first time.";
        if (missed == 1) how = "1 took more than one try. It comes back tomorrow.";
        else if (missed > 1) how = "%d took more than one try. They come back tomorrow.".printf (missed);
        col.append (plain (how));
        var done = Crimson.pill ("Done", true);
        done.clicked.connect (() => { round = null; go ("practise"); });
        focus_next = done;
        col.append (keys_row ({ done }));
    }

    private async void forget_results () {
        int a = yield Crimson.ask (this, "Forget your results?", "Every question in this quiz starts again as new. The questions themselves stay.", { "Forget", "Cancel" }, 1, 0, true);
        if (a != 0) return;
        try { progress.forget (); } catch (Error e) { say (e.message + "."); }
        go ("practise");
    }

    // ── presenting ──

    private Gtk.Widget present_page () {
        var col = page_box ("Present", "Fills the screen with one question at a time, for a group to answer together.");
        int n = quiz.ready ().length;
        if (n == 0) {
            col.append (Crimson.empty_state ("text-x-generic-symbolic", "Nothing to present yet", "Finish a question first."));
            return col;
        }
        var start = Crimson.pill ("Present " + count (n), true);
        start.tooltip_text = "Present (F5)";
        start.clicked.connect (() => start_presenting ());
        focus_next = start;
        col.append (keys_row ({ start }));
        var p = Crimson.panel ();
        p.append (Crimson.kicker ("Keys"));
        p.append (plain ("Space or →: show the answer, then go on"));
        p.append (plain ("← or Backspace: go back"));
        p.append (plain ("Escape: end"));
        col.append (p);
        return col;
    }

    private void start_presenting () {
        if (presenter != null) { presenter.present (); return; }
        if (quiz.ready ().length == 0) { go ("present"); return; }
        presenter = new Presenter (this, quiz);
        presenter.close_request.connect (() => { presenter = null; return false; });
        presenter.fullscreen ();
        presenter.present ();
    }

    // ── printing and passing on ──

    private Gtk.Widget print_page () {
        var col = page_box ("Print and share", null);
        int n = quiz.ready ().length;
        var p = Crimson.panel ();
        p.append (Crimson.kicker ("On paper"));
        if (n == 0) p.append (plain ("Finish a question first, then print it here."));
        else {
            var name = new Gtk.CheckButton.with_label ("Room for a name and the date");
            name.active = named;
            name.toggled.connect (() => { named = name.active; });
            p.append (plain ("%s, with room to write.".printf (count (n))));
            p.append (name);
            p.append (sheet_keys (false));
            p.append (plain ("The answer key, on a sheet of its own."));
            p.append (sheet_keys (true));
        }
        col.append (p);
        var s = Crimson.panel ();
        s.append (Crimson.kicker ("As a file"));
        s.append (plain ("A copy holds the questions, answers and sources, and nothing about you or how you've done. Put it on a USB drive or send it, and open it in Quizzes on another computer."));
        var copy = Crimson.pill ("Save a copy…");
        copy.halign = Gtk.Align.START;
        copy.clicked.connect (() => save_copy.begin ());
        s.append (copy);
        col.append (s);
        return col;
    }

    private Gtk.Widget sheet_keys (bool key) {
        var what = key ? "the answer key" : "the questions";
        var print = Crimson.pill ("Print…", !key);
        print.update_property (Gtk.AccessibleProperty.LABEL, "Print " + what, -1);
        print.clicked.connect (() => print_sheet (key));
        var pdf = Crimson.pill ("Save as PDF…");
        pdf.update_property (Gtk.AccessibleProperty.LABEL, "Save %s as PDF".printf (what), -1);
        pdf.clicked.connect (() => save_pdf.begin (key));
        return keys_row ({ print, pdf });
    }

    /// The title as a file's name.
    private string file_name (string more) {
        return Path.get_basename (Quiz.free_path ("/", title_of (quiz))).replace (".quiz", "") + more;
    }

    private void print_sheet (bool key) {
        var op = new Gtk.PrintOperation ();
        op.unit = Gtk.Unit.POINTS;
        op.use_full_page = true;            // the sheet has margins of its own
        op.job_name = title_of (quiz);
        Learning.Pages? sheet = null;
        op.begin_print.connect ((c) => {
            sheet = Sheet.lay (c.create_pango_context (), quiz, key, named, c.get_width (), c.get_height ());
            op.n_pages = sheet.pages;
        });
        op.draw_page.connect ((c, n) => sheet.draw (c.get_cairo_context (), n));
        try {
            op.run (Gtk.PrintOperationAction.PRINT_DIALOG, this);
        } catch (Error e) {
            Crimson.tell.begin (this, "It couldn't be printed", e.message);
        }
    }

    private async void save_pdf (bool key) {
        var path = yield choose_new ("Save as PDF", file_name (key ? " (answers).pdf" : ".pdf"));
        if (path == null) return;
        var paper = new Gtk.PaperSize (Gtk.PaperSize.get_default ());
        try {
            Sheet.write_pdf (path, quiz, key, named, paper.get_width (Gtk.Unit.POINTS), paper.get_height (Gtk.Unit.POINTS));
            say ("Saved %s.".printf (path));
        } catch (Error e) {
            say (e.message + ".");
        }
        go ("print");
    }

    private async void save_copy () {
        var path = yield choose_new ("Save a copy", file_name (".quiz"));
        if (path == null) return;
        try {
            quiz.write_to (path);
            say ("Saved %s.".printf (path));
        } catch (Error e) {
            say ("The copy couldn't be saved: %s.".printf (e.message));
        }
        go ("print");
    }
}

}

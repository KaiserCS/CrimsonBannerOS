// SPDX-License-Identifier: GPL-3.0-or-later
// Lessons' window: a sidebar of places, as Quizzes', and a page for each: the course and its sessions, one session, the
// dates, printing and passing on. What's written is saved as it's written.
namespace Lessons {

public class LessonsWindow : Gtk.ApplicationWindow {
    private const int COMPACT = 760;        // narrower than this, the places go behind a key

    private Course? course;
    private bool persist;                   // false: the example
    private string page = "courses";
    private string selected = "";
    private string message = "";
    private uint save_timer = 0;
    private bool unsaved = false;
    private bool told = false;              // that saving fails
    private bool busy = false;              // a pack is being written or opened
    private bool dated = false;             // a pack with the dates in it
    private uint printed = 0;               // what's printed: 0 the course, else a session
    private int apart = 7;                  // days between sessions
    private bool compact = false;
    private bool navigating = false;
    private Gtk.Widget? focus_next;         // what has the focus once the page is shown again

    private Gtk.Box side = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Box bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
    private Gtk.Button menu = Crimson.pill ("Places");
    private Gtk.Widget sheet;
    private Gtk.Box nav = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Label course_name = new Gtk.Label ("");
    private Gtk.Label file_line = new Gtk.Label ("");
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();

    public static string home () {
        var docs = Environment.get_user_special_dir (UserDirectory.DOCUMENTS) ?? Path.build_filename (Environment.get_home_dir (), "Documents");
        return Path.build_filename (docs, "Lessons");
    }

    /// example: a course to try, never saved; null: the list of the person's own.
    public LessonsWindow (Gtk.Application app, Course? example) {
        Object (application: app, title: "Lessons");
        set_default_size (1080, 780);
        Crimson.glass_window (this);

        side.width_request = 220;
        side.margin_start = 14;
        side.margin_top = 16;
        side.margin_bottom = 14;
        var k = Crimson.kicker ("Lessons", true);
        k.margin_start = 10;
        side.append (k);
        course_name.add_css_class ("h2");
        course_name.xalign = 0;
        course_name.wrap = true;
        course_name.wrap_mode = Pango.WrapMode.WORD_CHAR;
        course_name.max_width_chars = 18;
        course_name.margin_start = 10;
        course_name.margin_bottom = 4;
        side.append (course_name);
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

        shortcut ("<Control>n", () => { if (course != null && !busy) add_session (); });
        shortcut ("<Control>o", () => { if (!busy) open_pack.begin (); });
        shortcut ("<Control>p", () => { if (course != null && !busy) go ("print"); });
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if (k == Gdk.Key.Escape && page == "session" && !busy) { go ("course"); return true; }
            return false;
        });
        ((Gtk.Widget) this).add_controller (keys);

        close_request.connect (() => {
            if (busy) return true;          // a pack half written is no use to anyone
            tidy ();
            if (flush ()) return false;
            leave_unsaved.begin ();
            return true;
        });

        if (example != null) { course = example; go ("course"); } else go ("courses");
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

    // ── the course that's open ──

    /// A pack, or the folder of a course.
    public void open_path (string path) {
        if (FileUtils.test (path, FileTest.IS_DIR)) use_folder (path);
        else if (Path.get_basename (path) == Course.INDEX) use_folder (Path.get_dirname (File.new_for_path (path).get_path ()));
        else unpack.begin (path);
    }

    private void use_folder (string folder) {
        Course c;
        try {
            c = Course.load (folder);
        } catch (Error e) {
            say ("%s can't be opened. %s.".printf (Path.get_basename (folder), e.message));
            go ("courses");
            return;
        }
        tidy ();
        if (!flush ()) { go (page); return; }         // what's open stays open until it's safe
        course = c;
        persist = true;
        printed = 0;
        go ("course");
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
        if (!unsaved || course == null) return true;
        try {
            course.save ();
            unsaved = false;
            told = false;
            return true;
        } catch (Error e) {
            say ("Your changes couldn't be saved: %s. Make a course pack, under Print and share, to keep them somewhere else.".printf (e.message));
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

    /// Drops the session being written if nothing was written in it.
    private void tidy () {
        if (page != "session" || course == null) return;
        var s = course.session (selected);
        if (s == null || !s.empty ()) return;
        course.sessions.remove (s);
        changed ();
    }

    private void say (string text) { message = text; }

    // ── the pages ──

    private const string[] PLACES = { "course", "Course", "dates", "Dates", "print", "Print and share", "courses", "Your courses" };

    private void go (owned string id, owned string sel = "") {
        if (page == "session" && (id != "session" || sel != "")) tidy ();
        if (course == null) id = "courses";
        if (id != page) scroll.vadjustment.value = 0;
        page = id;
        if (sel != "") selected = sel;
        Gtk.Widget? c;
        while ((c = nav.get_first_child ()) != null) nav.remove (c);
        for (int i = 0; i < PLACES.length; i += 2) {
            var place = PLACES[i];
            if (course == null && place != "courses") continue;
            var b = Crimson.nav (PLACES[i + 1]);
            if (page == place || (page == "session" && place == "course")) {
                b.add_css_class ("on");
                b.update_state (Gtk.AccessibleState.SELECTED, 1, -1);
            }
            b.clicked.connect (() => { navigating = false; go (place); lay_out (); });
            nav.append (b);
        }
        course_name.label = course == null ? "" : course.name;
        course_name.visible = course != null;
        file_line.label = "";
        if (course != null) file_line.label = persist ? course.folder : "An example: nothing is saved";
        focus_next = null;
        Gtk.Widget content;
        switch (page) {
        case "course": content = course_page (); break;
        case "session": content = session_page (); break;
        case "dates": content = dates_page (); break;
        case "print": content = print_page (); break;
        default: content = courses_page (); break;
        }
        scroll.child = content;
        if (focus_next != null) focus_next.grab_focus ();
    }

    /// Where --page starts.
    public void start_on (string id) {
        if (course == null) return;
        if (id == "session" && course.sessions.length > 0) go ("session", course.sessions[0].id); else go (id);
    }

    /// Scrolls down that share of the page, 0 to 1, for a picture of a long one.
    public void scroll_to (double share) {
        Timeout.add (600, () => { var a = scroll.vadjustment; a.value = (a.upper - a.page_size) * share; return Source.REMOVE; });
    }

    private static string count (int n) { return n == 1 ? "1 session" : "%d sessions".printf (n); }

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

    // ── your courses ──

    private Gtk.Widget courses_page () {
        var col = page_box ("Your courses", "Lay a course out as sessions, each with its aim, readings, questions and files. Print it, put its dates in Calendar and pass it on. Courses are kept in Documents, in the Lessons folder.");
        var start = Crimson.panel ();
        start.append (Crimson.kicker ("New course"));
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var name = new Gtk.Entry ();
        name.placeholder_text = "What it's about";
        name.hexpand = true;
        name.update_property (Gtk.AccessibleProperty.LABEL, "Title of the new course", -1);
        var make = Crimson.pill ("Start planning", true);
        make.sensitive = false;
        name.changed.connect (() => { make.sensitive = name.text.strip () != ""; });
        name.activate.connect (() => { if (make.sensitive) new_course (name.text.strip ()); });
        make.clicked.connect (() => new_course (name.text.strip ()));
        focus_next = name;
        make.valign = Gtk.Align.CENTER;
        row.append (name);
        row.append (make);
        start.append (row);
        col.append (start);

        var list = Crimson.panel ();
        list.append (Crimson.kicker ("On this computer"));
        var folders = new GenericArray<string> ();
        try {
            var dir = Dir.open (home ());
            string? f;
            while ((f = dir.read_name ()) != null)
                if (!f.has_prefix (".") && FileUtils.test (Path.build_filename (home (), f, Course.INDEX), FileTest.EXISTS)) folders.add (Path.build_filename (home (), f));
        } catch (Error e) { }                // no folder yet
        folders.sort ((a, b) => Path.get_basename (a).collate (Path.get_basename (b)));
        for (int i = 0; i < folders.length; i++) list.append (course_row (folders[i]));
        if (folders.length == 0) list.append (Crimson.empty_state ("text-x-generic-symbolic", "No courses yet", "Name one above, or open a course pack you've been given."));
        var open = Crimson.pill ("Open a course pack…");
        open.halign = Gtk.Align.START;
        open.clicked.connect (() => open_pack.begin ());
        list.append (open);
        col.append (list);
        return col;
    }

    private Gtk.Widget course_row (string folder) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        words.hexpand = true;
        row.append (words);
        try {
            var c = Course.load (folder);
            words.append (plain (c.name, true));
            words.append (Crimson.muted (count (c.sessions.length)));
            var b = Crimson.pill ("Open");
            b.valign = Gtk.Align.CENTER;
            b.update_property (Gtk.AccessibleProperty.LABEL, "Open " + c.name, -1);
            b.clicked.connect (() => use_folder (folder));
            row.append (b);
        } catch (Error e) {
            words.append (plain (Path.get_basename (folder), true));
            words.append (Crimson.muted (e.message + "."));
        }
        return row;
    }

    private void new_course (string title) {
        var c = new Course (title);
        try {
            c.folder = Course.make_folder (home (), title);
            c.save ();
            use_folder (c.folder);
        } catch (Error e) {
            say ("The course couldn't be started: %s.".printf (e.message));
            go ("courses");
        }
    }

    private async void open_pack () {
        var f = yield choose ("Open a course pack", "Course packs", { "*.course" });
        if (f != null) yield unpack (f);
    }

    private delegate void Work () throws Error;

    /// Long work off the window's thread, the window waiting; throws what the work threw.
    private async void work (string doing, Work job) throws Error {
        Error? failed = null;
        SourceFunc done = work.callback;
        busy = true;
        scroll.sensitive = nav.sensitive = false;
        var was = file_line.label;
        file_line.label = doing;
        var t = new Thread<bool> ("pack", () => {
            try { job (); } catch (Error e) { failed = e; }
            Idle.add ((owned) done);
            return true;
        });
        yield;
        t.join ();
        file_line.label = was;
        scroll.sensitive = nav.sensitive = true;
        busy = false;
        if (failed != null) throw failed;
    }

    private async void unpack (string path) {
        if (!FileUtils.test (path, FileTest.EXISTS)) {
            say ("%s isn't there any more.".printf (Path.get_basename (path)));
            go (course == null ? "courses" : page);
            return;
        }
        string folder = "";
        var into = home ();
        try {
            yield work ("Opening the course pack…", () => { folder = Pack.open (path, into); });
            use_folder (folder);
        } catch (Error e) {
            say ("%s can't be opened. %s.".printf (Path.get_basename (path), e.message));
            go (course == null ? "courses" : page);
        }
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

    // ── the course ──

    private Gtk.Widget course_page () {
        var col = page_box ("Course", null);
        var c = course;
        var head = Crimson.panel ();
        var title = entry (c.title, "What it's about", (t) => { c.title = t; course_name.label = c.name; });
        head.append (labelled ("Title", title, title));
        Gtk.TextView about;
        head.append (area ("Who it's for and what they'll be able to do", c.about, 48, out about, (t) => { c.about = t; }));
        col.append (head);
        var add = Crimson.pill ("New session", true);
        add.tooltip_text = "New session (Ctrl+N)";
        add.clicked.connect (() => add_session ());
        col.append (keys_row ({ add }));
        for (int i = 0; i < c.sessions.length; i++) col.append (session_row (c.sessions[i], i));
        if (c.sessions.length == 0) col.append (Crimson.empty_state ("text-x-generic-symbolic", "No sessions yet", "Add the first with New session."));
        return col;
    }

    private Gtk.Widget session_row (Session s, int i) {
        var id = s.id;
        var p = Crimson.panel (Gtk.Orientation.HORIZONTAL, 12);
        var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        words.hexpand = true;
        words.append (plain ("%d. %s".printf (i + 1, Course.session_name (s, i)), true));
        if (s.aim.strip () != "") words.append (plain (s.aim.strip ()));
        var when = s.when_and_where ();
        if (when != "") words.append (Crimson.muted (when));
        p.append (words);
        var keys = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
        keys.valign = Gtk.Align.CENTER;
        var n = "session %d".printf (i + 1);
        keys.append (move_key ("go-up-symbolic", "Move %s up".printf (n), id, -1, i > 0));
        keys.append (move_key ("go-down-symbolic", "Move %s down".printf (n), id, 1, i + 1 < course.sessions.length));
        var edit = Crimson.pill ("Edit");
        edit.update_property (Gtk.AccessibleProperty.LABEL, "Edit " + n, -1);
        edit.clicked.connect (() => go ("session", id));
        keys.append (edit);
        p.append (keys);
        return p;
    }

    private string moved = "";              // the session just moved, and which way, so its key keeps the focus
    private int moved_by = 0;

    private Gtk.Button move_key (string icon, string tip, string id, int by, bool can) {
        var b = new Gtk.Button.from_icon_name (icon);
        b.add_css_class ("flat");
        b.tooltip_text = tip;
        b.update_property (Gtk.AccessibleProperty.LABEL, tip, -1);
        b.sensitive = can;
        b.clicked.connect (() => {
            if (!course.move (id, by)) return;
            moved = id;
            moved_by = by;
            changed ();
            go ("course");
            moved = "";
        });
        // at the top or the bottom the same key can't be pressed again: the other one takes the focus
        if (id == moved && can && (by == moved_by || focus_next == null || !focus_next.sensitive)) focus_next = b;
        return b;
    }

    private void add_session () {
        tidy ();
        var s = new Session ();
        // the next is likely as long as the last
        if (course.sessions.length > 0) s.minutes = course.sessions[course.sessions.length - 1].minutes;
        course.sessions.add (s);
        changed ();
        page = "course";
        go ("session", s.id);
    }

    // ── one session ──

    private Gtk.Widget session_page () {
        var s = course.session (selected);
        if (s == null) { page = "course"; return course_page (); }
        int at = course.index_of (s.id);
        var col = page_box ("Session %d".printf (at + 1), null);

        var p = Crimson.panel ();
        var title = entry (s.title, "What it's about", (t) => { s.title = t; });
        focus_next = title;
        p.append (labelled ("Title", title, title));
        Gtk.TextView aim;
        p.append (area ("Aim: what people can do by the end", s.aim, 48, out aim, (t) => { s.aim = t; }));
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        var day = day_key (s);
        row.append (labelled ("Date", day, day));
        var time = entry (s.time, "18:30", (t) => { });
        time.hexpand = false;
        time.width_chars = 7;
        time.max_width_chars = 7;
        row.append (labelled ("Time", time, time));
        var minutes = new Gtk.SpinButton.with_range (0, 1440, 5);
        minutes.value = s.minutes;
        minutes.value_changed.connect (() => { s.minutes = minutes.get_value_as_int (); changed (); });
        p.append (row);
        var wrong = Crimson.muted ("Write the time as 18:30.");
        wrong.visible = false;
        time.changed.connect (() => {
            var t = Dates.time (time.text);
            wrong.visible = t == null;
            if (t != null) { s.time = t; changed (); }
        });
        p.append (wrong);
        var place = entry (s.place, "", (t) => { s.place = t; });
        place.width_chars = 6;
        var row2 = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        row2.append (labelled ("Minutes", minutes, minutes));
        var there = labelled ("Place", place, place);
        there.hexpand = true;
        row2.append (there);
        p.append (row2);
        col.append (p);

        var r = Crimson.panel ();
        r.append (Crimson.kicker ("To read"));
        for (int i = 0; i < s.readings.length; i++) r.append (reading_row (s, s.readings[i], i));
        var another = Crimson.pill (s.readings.length == 0 ? "Add a reading" : "Another reading");
        another.clicked.connect (() => add_reading (s, "", true));
        Gtk.Widget[] keys = { another };
        var shelf = Shelf.books (Shelf.index ());
        if (shelf.length > 0) keys += shelf_key (s, shelf);
        r.append (keys_row (keys));
        Gtk.TextView questions;
        r.append (area ("Questions to discuss, one on each line", s.questions, 70, out questions, (t) => { s.questions = t; }));
        col.append (r);

        var l = Crimson.panel ();
        l.append (Crimson.kicker ("For whoever leads it"));
        Gtk.TextView plan, notes;
        l.append (area ("How it runs", s.plan, 90, out plan, (t) => { s.plan = t; }));
        l.append (area ("Notes", s.notes, 48, out notes, (t) => { s.notes = t; }));
        l.append (Crimson.kicker ("Files"));
        for (int i = 0; i < s.files.length; i++) l.append (file_row (s, s.files[i]));
        if (persist) {
            if (s.files.length == 0) l.append (Crimson.muted ("Slides, a quiz, a document: a copy of each is kept with the course and goes in its pack."));
            var files = Crimson.pill ("Add files…");
            files.halign = Gtk.Align.START;
            files.clicked.connect (() => add_files.begin (s));
            l.append (files);
        } else l.append (Crimson.muted ("Files can be added to a course of your own."));
        col.append (l);

        var done = Crimson.pill ("Done", true);
        done.clicked.connect (() => go ("course"));
        var again = Crimson.pill ("Add another");
        again.clicked.connect (() => add_session ());
        var drop = Crimson.pill ("Delete…");
        drop.clicked.connect (() => delete_session.begin (s));
        col.append (keys_row ({ done, again, drop }));
        return col;
    }

    /// The session's day, chosen on a month.
    private Gtk.Widget day_key (Session s) {
        var b = new Gtk.MenuButton ();
        b.add_css_class ("deck-dropdown");
        var month = new Gtk.Calendar ();
        var none = Crimson.pill ("No date");
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        box.append (month);
        box.append (none);
        var pop = new Gtk.Popover ();
        pop.child = box;
        b.popover = pop;
        Act show = () => {
            var d = Dates.parse (s.date);
            b.label = d == null ? "No date" : d.format ("%a %-d %b %Y");
        };
        var d = Dates.parse (s.date);
        if (d != null) month.select_day (new DateTime.local (d.get_year (), d.get_month (), d.get_day_of_month (), 0, 0, 0));
        month.day_selected.connect (() => { s.date = month.get_date ().format ("%Y-%m-%d"); show (); changed (); });
        none.clicked.connect (() => { s.date = ""; show (); changed (); pop.popdown (); });
        show ();
        return b;
    }

    private Gtk.Widget reading_row (Session s, Reading r, int i) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var title = entry (r.title, "Title", (t) => { r.title = t; });
        title.update_property (Gtk.AccessibleProperty.LABEL, "Reading %d".printf (i + 1), -1);
        var where = entry (r.where, "Pages, or where to find it", (t) => { r.where = t; });
        where.update_property (Gtk.AccessibleProperty.LABEL, "Where to find reading %d".printf (i + 1), -1);
        title.width_chars = where.width_chars = 6;
        row.append (title);
        row.append (where);
        row.append (cross ("Take reading %d out".printf (i + 1), () => { s.readings.remove (r); changed (); go ("session"); }));
        if (r == new_reading) focus_next = title;
        return row;
    }

    private Reading? new_reading;

    private void add_reading (Session s, string title, bool writing) {
        var r = new Reading ();
        r.title = title;
        s.readings.add (r);
        changed ();
        new_reading = r;
        go ("session");
        new_reading = null;
    }

    private Gtk.Button cross (string tip, owned Act act) {
        var b = new Gtk.Button.from_icon_name ("window-close-symbolic");
        b.add_css_class ("flat");
        b.valign = Gtk.Align.CENTER;
        b.tooltip_text = tip;
        b.update_property (Gtk.AccessibleProperty.LABEL, tip, -1);
        b.clicked.connect (() => act ());
        return b;
    }

    private Gtk.Widget shelf_key (Session s, GenericArray<Book> books) {
        var b = new Gtk.MenuButton ();
        b.add_css_class ("pill");
        b.label = "From People's Archive";
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        var pop = new Gtk.Popover ();
        for (int i = 0; i < books.length; i++) {
            var name = books[i].author == "" ? books[i].title : "%s, by %s".printf (books[i].title, books[i].author);
            var k = Crimson.nav (name);
            ((Gtk.Label) k.child).ellipsize = Pango.EllipsizeMode.END;
            ((Gtk.Label) k.child).max_width_chars = 44;
            k.clicked.connect (() => { pop.popdown (); add_reading (s, name, false); });
            box.append (k);
        }
        var sc = new Gtk.ScrolledWindow ();
        sc.hscrollbar_policy = Gtk.PolicyType.NEVER;
        sc.propagate_natural_height = sc.propagate_natural_width = true;
        sc.max_content_height = 320;
        sc.child = box;
        pop.child = sc;
        b.popover = pop;
        return b;
    }

    // ── a session's files ──

    private Gtk.Widget file_row (Session s, string name) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var l = plain (name);
        l.hexpand = true;
        row.append (l);
        if (FileUtils.test (course.file_path (name), FileTest.IS_REGULAR)) {
            var open = Crimson.pill ("Open");
            open.update_property (Gtk.AccessibleProperty.LABEL, "Open " + name, -1);
            open.clicked.connect (() => open_file.begin (course.file_path (name)));
            row.append (open);
        } else row.append (Crimson.muted ("Not in the course's folder any more"));
        row.append (cross ("Take %s out".printf (name), () => take_out.begin (s, name)));
        return row;
    }

    private async void open_file (string path) {
        try {
            yield new Gtk.FileLauncher (File.new_for_path (path)).launch (this, null);
        } catch (Error e) {
            if (!(e is Gtk.DialogError)) yield Crimson.tell (this, "It can't be opened", e.message);
        }
    }

    private async void add_files (Session s) {
        var d = new Gtk.FileDialog ();
        d.title = "Add files";
        ListModel files;
        try { files = yield d.open_multiple (this, null); } catch (Error e) { return; }        // cancelled
        if (course == null || course.session (s.id) != s) return;
        string[] paths = {}, failed = {};
        for (uint i = 0; i < files.get_n_items (); i++) {
            var f = (File) files.get_item (i);
            if (f.get_path () != null) paths += f.get_path (); else failed += "%s isn't on this computer".printf (f.get_basename ());
        }
        var c = course;
        string[] errors = {};
        try {
            yield work ("Copying the files…", () => {
                foreach (var path in paths)
                    try { c.add_file (s, path); } catch (Error e) { errors += "%s: %s".printf (Path.get_basename (path), e.message); }
            });
        } catch (Error e) { }
        foreach (var e in errors) failed += e;
        if (failed.length > 0) say ("Some files weren't added. " + string.joinv (". ", failed) + ".");
        changed ();
        go ("session");
    }

    private async void take_out (Session s, string name) {
        int a = yield Crimson.ask (this, "Take %s out?".printf (name), "The course's copy goes to the Trash. The file you added it from stays where it is.", { "Take out", "Cancel" }, 1, 0, true);
        if (a != 0 || course == null || course.session (s.id) != s) return;
        for (int i = 0; i < s.files.length; i++) if (s.files[i] == name) { s.files.remove_index (i); break; }
        drop_copy (name);
        changed ();
        go ("session");
    }

    /// The course's copy of a file no session uses any more, to the Trash; where there's none, it stays in the folder.
    private void drop_copy (string name) {
        if (course.uses (name)) return;
        try { File.new_for_path (course.file_path (name)).trash (); } catch (Error e) { }
    }

    private async void delete_session (Session s) {
        int at = course.index_of (s.id);
        int a = yield Crimson.ask (this, "Delete this session?", Course.session_name (s, at) + (s.files.length > 0 ? ". The course's copies of its files go to the Trash." : ""), { "Delete", "Cancel" }, 1, 0, true);
        if (a != 0 || course == null || course.session (s.id) != s) return;
        course.sessions.remove (s);
        for (int i = 0; i < s.files.length; i++) drop_copy (s.files[i]);
        changed ();
        go ("course");
    }

    // ── dates ──

    private Gtk.Widget dates_page () {
        var col = page_box ("Dates", null);
        var c = course;
        if (c.sessions.length == 0) {
            col.append (Crimson.empty_state ("text-x-generic-symbolic", "No sessions yet", "Add a session first, then give it a date here."));
            return col;
        }
        int with = 0;
        var p = Crimson.panel ();
        for (int i = 0; i < c.sessions.length; i++) {
            var s = c.sessions[i];
            if (Dates.parse (s.date) != null) with++;
            var words = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            words.hexpand = true;
            words.append (plain ("%d. %s".printf (i + 1, Course.session_name (s, i))));
            if (s.time != "" || s.place != "") words.append (Crimson.muted (string.joinv (", ", s.time == "" ? new string[] { s.place } : s.place == "" ? new string[] { s.time } : new string[] { s.time, s.place })));
            var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            row.append (words);
            var k = day_key (s);
            k.valign = Gtk.Align.CENTER;
            k.update_property (Gtk.AccessibleProperty.LABEL, "Date of session %d".printf (i + 1), -1);
            row.append (k);
            p.append (row);
        }
        col.append (p);

        var spread = Crimson.panel ();
        spread.append (Crimson.kicker ("Set them all from the first"));
        var row2 = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var days = new Gtk.SpinButton.with_range (1, 365, 1);
        days.value = apart;
        days.value_changed.connect (() => { apart = days.get_value_as_int (); });
        days.update_property (Gtk.AccessibleProperty.LABEL, "Days between sessions", -1);
        row2.append (days);
        row2.append (new Gtk.Label ("days apart"));
        var set = Crimson.pill ("Set the dates");
        set.clicked.connect (() => {
            if (Dates.space_out (c, apart)) { changed (); say ("The sessions are now %d days apart.".printf (apart)); }
            else say ("Give the first session a date, then set the rest from it.");
            go ("dates");
        });
        set.halign = Gtk.Align.START;
        spread.append (row2);
        spread.append (Crimson.muted ("Sessions without a time or place take the first's."));
        spread.append (set);
        col.append (spread);

        var cal = Crimson.panel ();
        cal.append (Crimson.kicker ("Calendar"));
        cal.append (plain ("Puts the dated sessions in Calendar, which reminds you when one with a time starts. Press it again after changing a date: they're replaced, not added twice."));
        var to = Crimson.pill ("Put in Calendar", true);
        to.halign = Gtk.Align.START;
        to.sensitive = persist;
        if (!persist) cal.append (Crimson.muted ("The example's dates stay out of your Calendar."));
        to.clicked.connect (() => {
            try {
                int n = Dates.to_calendar (c, Dates.calendar_file ());
                say (n == 0 ? "No session has a date, so Calendar has none of this course's." : "%s in Calendar.".printf (count (n)));
            } catch (Error e) { say ("They couldn't be put in Calendar. %s.".printf (e.message)); }
            go ("dates");
        });
        cal.append (to);
        col.append (cal);
        return col;
    }

    // ── printing and passing on ──

    private Gtk.Widget print_page () {
        var col = page_box ("Print and share", null);
        var p = Crimson.panel ();
        p.append (Crimson.kicker ("On paper"));
        if (course.sessions.length == 0) p.append (plain ("Add a session first, then print it here."));
        else {
            string[] names = { "The whole course" };
            for (int i = 0; i < course.sessions.length; i++) names += "%d. %s".printf (i + 1, Course.session_name (course.sessions[i], i));
            if (printed >= names.length) printed = 0;
            var what = new Gtk.DropDown (new Gtk.StringList (names), null);
            what.selected = printed;
            what.halign = Gtk.Align.START;
            what.notify["selected"].connect (() => { printed = what.selected; });
            p.append (labelled ("What to print", what, what));
            p.append (plain ("A handout for everyone: the aim, readings and questions."));
            p.append (paper_keys (false));
            p.append (plain ("The plan for whoever leads: how it runs, the notes and the files as well."));
            p.append (paper_keys (true));
        }
        col.append (p);

        var s = Crimson.panel ();
        s.append (Crimson.kicker ("As a course pack"));
        s.append (plain ("One file with the whole course in it: sessions, notes and files. Someone who opens it in Lessons gets a copy of their own to adapt."));
        var gone = persist ? Pack.missing (course) : new string[0];
        if (gone.length > 0) s.append (plain ("Not in the course's folder any more: %s. Take them out of their sessions, or put them back, first.".printf (string.joinv (", ", gone))));
        var with = new Gtk.CheckButton.with_label ("With my dates, times and places");
        with.active = dated;
        with.toggled.connect (() => { dated = with.active; });
        s.append (with);
        var make = Crimson.pill ("Make a course pack…");
        make.halign = Gtk.Align.START;
        make.sensitive = gone.length == 0;
        make.clicked.connect (() => make_pack.begin ());
        s.append (make);
        s.append (Crimson.muted ("Your notes for leading go in the pack. Files can carry their author's name inside them."));
        col.append (s);
        return col;
    }

    private Gtk.Widget paper_keys (bool leading) {
        var what = leading ? "the plan" : "the handout";
        var print = Crimson.pill ("Print…", !leading);
        print.update_property (Gtk.AccessibleProperty.LABEL, "Print " + what, -1);
        print.clicked.connect (() => print_pages (leading));
        var pdf = Crimson.pill ("Save as PDF…");
        pdf.update_property (Gtk.AccessibleProperty.LABEL, "Save %s as PDF".printf (what), -1);
        pdf.clicked.connect (() => save_pdf.begin (leading));
        return keys_row ({ print, pdf });
    }

    private Session? printing () { return printed == 0 || printed > course.sessions.length ? null : course.sessions[(int) printed - 1]; }

    private string paper_name () {
        var s = printing ();
        return Course.clean (s == null ? course.name : Course.session_name (s, (int) printed - 1), 100);
    }

    private void print_pages (bool leading) {
        var op = new Gtk.PrintOperation ();
        op.unit = Gtk.Unit.POINTS;
        op.use_full_page = true;            // the pages have margins of their own
        op.job_name = paper_name ();
        Learning.Pages? pages = null;
        op.begin_print.connect ((c) => {
            pages = Handout.lay (c.create_pango_context (), course, printing (), leading, c.get_width (), c.get_height ());
            op.n_pages = pages.pages;
        });
        op.draw_page.connect ((c, n) => pages.draw (c.get_cairo_context (), n));
        try {
            op.run (Gtk.PrintOperationAction.PRINT_DIALOG, this);
        } catch (Error e) {
            Crimson.tell.begin (this, "It couldn't be printed", e.message);
        }
    }

    private async void save_pdf (bool leading) {
        var path = yield choose_new ("Save as PDF", paper_name () + (leading ? " (plan).pdf" : ".pdf"));
        if (path == null) return;
        var paper = new Gtk.PaperSize (Gtk.PaperSize.get_default ());
        double w = paper.get_width (Gtk.Unit.POINTS), h = paper.get_height (Gtk.Unit.POINTS);
        try {
            Learning.Pages.write_pdf (path, w, h, (c) => Handout.lay (c, course, printing (), leading, w, h));
            say ("Saved %s.".printf (path));
        } catch (Error e) {
            say (e.message + ".");
        }
        go ("print");
    }

    private async void make_pack () {
        var path = yield choose_new ("Make a course pack", Course.clean (course.name, 100) + ".course");
        if (path == null) return;
        // it's known by its name; one that's there already is never written over without being asked about
        if (!path.has_suffix (".course") && !FileUtils.test (path + ".course", FileTest.EXISTS)) path += ".course";
        var c = course;
        var with = dated;
        try {
            yield work ("Making the course pack…", () => { Pack.write (c, path, with); });
            say ("Saved %s.".printf (path));
        } catch (Error e) {
            say ("The course pack couldn't be made: %s.".printf (e.message));
        }
        go ("print");
    }
}

}

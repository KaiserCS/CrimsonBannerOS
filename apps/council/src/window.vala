// SPDX-License-Identifier: GPL-3.0-or-later
// Council's window: a sidebar of places (as Planner's) and a page for each. The meeting page follows a meeting in
// the order it's held: open it with its chair and secretary, take attendance and check quorum, review the last
// minutes, work through the agenda (proposals, amendments first, then the motion, decided by vote or by the named
// authority as the rules say), hand out responsibilities, close and write the minutes.
namespace Council {

public class CouncilWindow : Gtk.ApplicationWindow {
    private Organization org;
    private Crimson.Core.RecentDocuments preferences;
    private bool persist;
    private string page = "overview";
    private string selected = "";
    private string message = "";
    private bool message_bad;

    private Gtk.Box nav = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
    private Gtk.Label org_name = new Gtk.Label ("");
    private Exchange.SaveWarning save_warning = new Exchange.SaveWarning ("crimson-council");
    private Gtk.Label file_line = new Gtk.Label ("");
    private Gtk.Entry recorder = new Gtk.Entry ();
    private Gtk.ScrolledWindow scroll = new Gtk.ScrolledWindow ();

    // a local model's panels (local-panel.vala), kept while their pages are rebuilt
    private ExplainMotionPanel? explaining = null;
    private DraftAgendaPanel? drafting = null;

    public static string folder () {
        var docs = Environment.get_user_special_dir (UserDirectory.DOCUMENTS) ?? Path.build_filename (Environment.get_home_dir (), "Documents");
        return Path.build_filename (docs, "Council");
    }

    public CouncilWindow (Gtk.Application app, Organization org, bool persist, Crimson.Core.RecentDocuments preferences) {
        Object (application: app, title: "Council");
        this.org = org;
        this.persist = persist;
        this.preferences = preferences;
        set_default_size (1240, 860);
        Crimson.glass_window (this);   // DESIGN.md, "Glass"

        var side = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        side.width_request = 230;
        side.margin_start = 14;
        side.margin_top = 16;
        side.margin_end = 6;
        side.margin_bottom = 14;
        var k = Crimson.kicker ("Council", true);
        k.margin_start = 10;
        side.append (k);
        org_name.add_css_class ("h2");
        org_name.xalign = 0;
        org_name.wrap = true;
        org_name.max_width_chars = 18;
        org_name.width_chars = 18;
        org_name.margin_start = 10;
        org_name.margin_bottom = 14;
        side.append (org_name);
        side.append (nav);
        var spacer = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        spacer.vexpand = true;
        side.append (spacer);
        var foot = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        foot.margin_start = 10;
        foot.margin_end = 6;
        foot.append (Crimson.kicker ("Recorded by"));
        recorder.text = org.recorder;
        recorder.placeholder_text = "Your name";
        recorder.changed.connect (() => { this.org.recorder = recorder.text.strip (); });
        recorder.activate.connect (() => save ());
        foot.append (recorder);
        var open_b = Crimson.pill ("Open or new…");
        open_b.halign = Gtk.Align.START;
        open_b.clicked.connect (() => show_page ("organisations"));
        foot.append (open_b);
        file_line.add_css_class ("caption");
        file_line.xalign = 0;
        file_line.wrap = true;
        file_line.wrap_mode = Pango.WrapMode.CHAR;
        file_line.max_width_chars = 24;
        foot.append (file_line);
        save_warning.retry.connect (() => { save (); });
        save_warning.copy_requested.connect (() => {
            try {
                org.save_copy (folder ());
                preferences.remember_document (org.path);
                save_warning.recovery.finished ();
                save_warning.visible = false;
                say ("Saved a separate copy. Further edits will go to the copy.");
                refresh ();
            } catch (Error e) { save_warning.failed (e); }
        });
        save_warning.review_requested.connect (() => {
            save_warning.resolve.begin (this, (out destination, out edits) => {
                destination = org.path;
                edits = org.to_json ();
                return org.working;
            }, (text) => {
                var record = Organization.from_json (text);
                return "%s · %u members · %u meetings · %u decisions · %u audit entries".printf (
                    record.name, record.members.length, record.meetings.length, record.decisions.length, record.audit.length);
            });
        });
        save_warning.replaced.connect ((backup) => {
            say ("Saved your edits. The previous file is beside it as " + backup);
            refresh ();
        });
        foot.append (save_warning);
        close_request.connect (() => { save_warning.recovery.leave (); return false; });
        side.append (foot);

        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.hexpand = true;
        scroll.vexpand = true;
        var root = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        Crimson.on_glass (side);
        root.append (side);
        root.append (Crimson.deck_sheet (scroll, "beside"));
        child = root;
        show_page ("overview");
        close_request.connect (() => { drop_panels (); return false; });
    }

    /// Stops a model that's writing, and forgets what it wrote.
    private void drop_panels () {
        if (explaining != null) explaining.stop ();
        if (drafting != null) drafting.stop ();
        explaining = null;
        drafting = null;
    }

    /// A kept panel moves from the page that was to the one being built.
    private static Gtk.Widget moved (Gtk.Widget panel) {
        var parent = panel.get_parent () as Gtk.Box;
        if (parent != null) parent.remove (panel);
        return panel;
    }

    private Gtk.Widget explain_panel (Proposal p) {
        if (explaining == null || explaining.proposal_id != p.id) {
            if (explaining != null) explaining.stop ();
            explaining = new ExplainMotionPanel (org, p);
        } else explaining.changed ();
        return moved (explaining);
    }

    private Gtk.Widget draft_panel (Meeting m) {
        if (drafting == null || drafting.meeting != m) {
            if (drafting != null) drafting.stop ();
            drafting = new DraftAgendaPanel (org, m);
            drafting.add_item.connect ((motion, title, background) => {
                act (() => { Local.add_to_agenda (org, m, motion, title, background); }, "%s is on the agenda.".printf (motion.id));
            });
        } else drafting.changed ();
        return moved (drafting);
    }

    private const string[] PLACES = { "overview", "Overview", "meetings", "Meetings", "proposals", "Proposals",
                                       "members", "Members", "rules", "Rules", "tasks", "Tasks", "history", "History" };

    private void build_nav () {
        Gtk.Widget? c;
        while ((c = nav.get_first_child ()) != null) nav.remove (c);
        for (int i = 0; i < PLACES.length; i += 2) {
            var id = PLACES[i];
            var b = Crimson.nav (PLACES[i + 1]);
            if (page == id || (page == "meeting" && id == "meetings") || (page == "proposal" && id == "proposals")) b.add_css_class ("on");
            b.clicked.connect (() => { selected = ""; show_page (id); });
            nav.append (b);
        }
        org_name.label = org.name;
        file_line.label = persist ? org.path : "An example: nothing is saved";
    }

    // owned: the page is often shown again by its own name (refresh), and assigning it would free what was passed
    public void show_page (owned string id, owned string sel = "") {
        page = id;
        if (sel.length > 0) selected = sel;
        build_nav ();
        Gtk.Widget content;
        switch (id) {
        case "meetings": content = meetings_page (); break;
        case "meeting": content = meeting_page (); break;
        case "proposals": content = proposals_page (); break;
        case "proposal": content = proposal_page (); break;
        case "members": content = members_page (); break;
        case "rules": content = rules_page (); break;
        case "tasks": content = tasks_page (); break;
        case "history": content = history_page (); break;
        case "organisations": content = organisations_page (); break;
        default: content = overview_page (); break;
        }
        scroll.child = content;
    }

    /// Scrolls the page to a share of its height (for screenshots of a long page).
    public void scroll_to (double share) {
        Timeout.add (600, () => {
            var a = scroll.vadjustment;
            a.value = (a.upper - a.page_size) * share;
            return Source.REMOVE;
        });
    }

    private void refresh () {
        var v = scroll.vadjustment.value;
        show_page (page);
        Idle.add (() => { scroll.vadjustment.value = v; return Source.REMOVE; });
    }

    private bool save () {
        if (!persist) return true;
        try {
            org.save (save_warning.recovery);
            save_warning.visible = false;
            return true;
        } catch (Error e) {
            save_warning.failed (e);
            return false;
        }
    }

    /// An action that changes the record: done, saved, the page shown again; a refusal said plainly.
    private delegate void Act () throws Error;

    private void act (Act a, string done = "") {
        message = "";
        try {
            a ();
            if (save () && done.length > 0) say (done);
        } catch (Error e) {
            say (e.message, true);
        }
        refresh ();
    }

    private void say (string text, bool bad = false) {
        message = text;
        message_bad = bad;
    }

    // ── parts ──

    private Gtk.Box page_box (string kicker, string title, string? about) {
        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 14);
        col.margin_start = 22;
        col.margin_top = 18;
        col.margin_end = 28;
        col.margin_bottom = 40;
        col.append (Crimson.kicker (kicker, true));
        col.append (Crimson.display (title));
        if (about != null) col.append (Crimson.muted (about));
        if (message.length > 0) {
            var l = new Gtk.Label (message);
            l.wrap = true;
            l.xalign = 0;
            l.add_css_class (message_bad ? "badge" : "status");
            if (message_bad) l.add_css_class ("accent");
            l.halign = Gtk.Align.START;
            col.append (l);
            message = "";
        }
        return col;
    }

    private static Gtk.Label plain (string text, bool strong = false) {
        var l = new Gtk.Label (text);
        l.wrap = true;
        l.xalign = 0;
        l.max_width_chars = 90;
        l.selectable = true;
        if (strong) l.add_css_class ("h2");
        return l;
    }

    private static Gtk.Widget quoted (string text) {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        b.add_css_class ("card");
        var l = plain (text);
        l.add_css_class ("h2");
        b.append (l);
        return b;
    }

    private static Gtk.Box row (int spacing = 8) {
        var r = new Gtk.Box (Gtk.Orientation.HORIZONTAL, spacing);
        return r;
    }

    private static Gtk.Box labelled (string label, Gtk.Widget w) {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        var l = new Gtk.Label (label);
        l.add_css_class ("caption");
        l.xalign = 0;
        b.append (l);
        b.append (w);
        return b;
    }

    private static Gtk.Entry entry (string placeholder, string text = "", int width = 260) {
        var e = new Gtk.Entry ();
        e.placeholder_text = placeholder;
        e.text = text;
        e.width_request = width;
        return e;
    }

    private delegate void Commit (string text);
    private delegate void Sync ();

    /// A text area that keeps what's written when it loses focus.
    private Gtk.Widget area (string text, owned Commit commit, int height = 70) {
        var tv = new Gtk.TextView ();
        tv.wrap_mode = Gtk.WrapMode.WORD_CHAR;
        tv.buffer.text = text;
        tv.top_margin = 8;
        tv.bottom_margin = 8;
        tv.left_margin = 10;
        tv.right_margin = 10;
        string last = text;
        var focus = new Gtk.EventControllerFocus ();
        focus.leave.connect (() => { if (tv.buffer.text != last) { last = tv.buffer.text; commit (last); save (); } });
        tv.add_controller (focus);
        var f = new Gtk.Frame (null);
        f.child = tv;
        f.height_request = height;
        return f;
    }

    /// A text area for a form: what's in it is read when the form's button is pressed.
    private static Gtk.Widget form_area (string text, int height, out Gtk.TextBuffer buffer) {
        var tv = new Gtk.TextView ();
        tv.wrap_mode = Gtk.WrapMode.WORD_CHAR;
        tv.buffer.text = text;
        tv.top_margin = 8;
        tv.bottom_margin = 8;
        tv.left_margin = 10;
        tv.right_margin = 10;
        buffer = tv.buffer;
        var f = new Gtk.Frame (null);
        f.child = tv;
        f.height_request = height;
        return f;
    }

    private static Gtk.DropDown choice (string[] items, int selected) {
        string[] ended = items;        // GTK reads to a NULL, which Vala's copy has and a const array needn't
        var d = new Gtk.DropDown.from_strings (ended);
        if (selected >= 0 && selected < items.length) d.selected = (uint) selected;
        d.halign = Gtk.Align.START;
        return d;
    }

    private static int index_of (string[] items, string item) {
        for (int i = 0; i < items.length; i++) if (items[i] == item) return i;
        return -1;
    }

    private Gtk.Box step (Gtk.Box col, string n, string title) {
        var p = Crimson.panel ();
        var head = row (12);
        var num = new Gtk.Label (n);
        num.add_css_class ("badge");
        num.add_css_class ("accent");
        head.append (num);
        var t = new Gtk.Label (title);
        t.add_css_class ("h2");
        t.xalign = 0;
        head.append (t);
        p.append (head);
        col.append (p);
        return p;
    }

    private static string status_word (string s) {
        return s.length > 0 ? s.substring (0, 1).up () + s.substring (1) : s;
    }

    // ── overview ──

    private Gtk.Widget overview_page () {
        var col = page_box (org.name, "Overview", "Meetings and decisions, as this organisation's own adopted rules say. Council records and checks; it adds no rules of its own.");
        var r = org.rules;
        var rules_p = Crimson.panel ();
        rules_p.append (Crimson.kicker ("Rules in force"));
        rules_p.append (plain (r.version == 0 ? "No rules adopted yet. Adopt them under Rules: either a named authority who decides, or voting rules." : r.describe ()));
        if (r.version > 0) rules_p.append (Crimson.muted ("Adopted %s, %s.".printf (r.adopted_on, r.adopted_how)));
        col.append (rules_p);

        Meeting? current = null;
        for (int i = org.meetings.length - 1; i >= 0; i--) if (org.meetings[i].state != "closed") { current = org.meetings[i]; break; }
        var mp = Crimson.panel ();
        mp.append (Crimson.kicker ("Meetings"));
        if (current != null) {
            mp.append (plain ("%s: %s, %s (%s)".printf (current.id, current.title, current.date, current.state), true));
            var go = Crimson.pill ("Go to the meeting", true);
            go.halign = Gtk.Align.START;
            var mid = current.id;
            go.clicked.connect (() => show_page ("meeting", mid));
            mp.append (go);
        } else {
            mp.append (plain ("No meeting is planned or open."));
        }
        col.append (mp);

        int open_p = 0, open_t = 0;
        for (int i = 0; i < org.proposals.length; i++) if (org.proposals[i].open) open_p++;
        for (int i = 0; i < org.tasks.length; i++) if (org.tasks[i].status == "open") open_t++;
        int broken = org.broken_at ();
        string[] labels = { "Members", "Open proposals", "Open tasks", "Decisions" };
        int active = 0;
        for (int i = 0; i < org.members.length; i++) if (org.members[i].active) active++;
        string[] values = { "%02d".printf (active), "%02d".printf (open_p), "%02d".printf (open_t), "%02d".printf (org.decisions.length) };
        col.append (Crimson.lcd (labels, values));

        var hp = Crimson.panel ();
        hp.append (Crimson.kicker ("The record"));
        hp.append (plain (broken == 0
            ? "The audit history holds: %d entries, each sealed to the one before.".printf (org.audit.length)
            : "The audit history is broken at entry %d: it was changed or removed after it was recorded.".printf (broken), broken != 0));
        col.append (hp);
        return col;
    }

    // ── organisations ──

    private Gtk.Widget organisations_page () {
        var col = page_box ("Organisations", "Open or start one", "Each organisation is one file in %s, in an open JSON format: its members, rules, meetings, decisions and history.".printf (folder ()));
        var p = Crimson.panel ();
        p.append (Crimson.kicker ("A new organisation"));
        var r = row ();
        var name = entry ("Its name, e.g. Digital Infrastructure Committee", "", 380);
        r.append (name);
        var create = Crimson.pill ("Start it", true);
        create.clicked.connect (() => {
            var n = name.text.strip ();
            if (n.length == 0) { say ("Give it a name first.", true); refresh (); return; }
            var fresh = new Organization (n);
            fresh.recorder = org.recorder;
            fresh.path = Path.build_filename (folder (), safe (n) + ".council.json");
            if (FileUtils.test (fresh.path, FileTest.EXISTS)) { say ("There's already an organisation by that name here.", true); refresh (); return; }
            fresh.record ("organisation started", n);
            drop_panels ();
            org = fresh;
            persist = true;
            preferences.enabled = true;
            if (save ()) {
                preferences.remember_document (fresh.path);
                say ("Started. Next, add its members, then adopt its rules.");
            }
            show_page ("members");
        });
        r.append (create);
        p.append (r);
        col.append (p);

        Exchange.append_recent (col, preferences, persist ? org.path : null, open_document);
        var list = Crimson.panel ();
        list.append (Crimson.kicker ("In %s".printf (folder ())));
        int n = 0;
        try {
            var d = Dir.open (folder ());
            string? f;
            while ((f = d.read_name ()) != null) {
                if (!f.has_suffix (".council.json")) continue;
                n++;
                var path = Path.build_filename (folder (), f);
                var b = Crimson.nav (f.replace (".council.json", ""));
                b.clicked.connect (() => open_document (path));
                list.append (b);
            }
        } catch (Error e) { }
        if (n == 0) list.append (Crimson.muted ("None yet."));
        col.append (list);
        return col;
    }

    private void open_document (string path) {
        try {
            var other = Organization.load (path);
            drop_panels ();
            org = other;
            save_warning.recovery.leave ();
            save_warning.visible = false;
            persist = true;
            preferences.enabled = true;
            recorder.text = org.recorder;
            preferences.remember_document (path);
            show_page ("overview");
        } catch (Error e) { say (Crimson.Core.DocumentAction.OPEN.report (e), true); refresh (); }
    }

    public static string safe (string name) {
        var sb = new StringBuilder ();
        unichar c;
        int i = 0;
        while (name.get_next_char (ref i, out c)) sb.append_unichar (c.isalnum () ? c : (c == ' ' ? '-' : '_'));
        return sb.str;
    }

    // ── members ──

    private Gtk.Widget members_page () {
        var col = page_box ("Membership", "Members", "The organisation's register. Membership is granted as the organisation decides; voting is a separate permission its rules give. Every change is recorded in the history.");
        var add = Crimson.panel ();
        add.append (Crimson.kicker ("Add a member"));
        var r = row ();
        var name = entry ("Name");
        r.append (name);
        var st = choice (MEMBER_STATUSES, 0);
        r.append (st);
        var cv = new Gtk.CheckButton.with_label ("May vote");
        r.append (cv);
        var b = Crimson.pill ("Add", true);
        b.clicked.connect (() => {
            if (name.text.strip ().length == 0) { say ("Write their name first.", true); refresh (); return; }
            var nm = name.text;
            var status = MEMBER_STATUSES[st.selected];
            var vote = cv.active;
            act (() => { org.add_member (nm, status, vote); }, "%s added.".printf (nm.strip ()));
        });
        r.append (b);
        add.append (r);
        col.append (add);

        var list = Crimson.panel ();
        list.append (Crimson.kicker ("%d members".printf (org.members.length)));
        for (int i = 0; i < org.members.length; i++) {
            var m = org.members[i];
            var line = row (12);
            var n = new Gtk.Label (m.name);
            n.xalign = 0;
            n.hexpand = true;
            n.add_css_class ("h2");
            line.append (n);
            var id = new Gtk.Label (m.id);
            id.add_css_class ("caption");
            line.append (id);
            var s = choice (MEMBER_STATUSES, index_of (MEMBER_STATUSES, m.status));
            s.notify["selected"].connect (() => {
                var ns = MEMBER_STATUSES[s.selected];
                act (() => { org.set_status (m, ns); });
            });
            line.append (s);
            var v = new Gtk.CheckButton.with_label ("May vote");
            v.active = m.can_vote;
            v.toggled.connect (() => {
                var can = v.active;
                act (() => { org.set_can_vote (m, can); });
            });
            line.append (v);
            list.append (line);
            if (m.note.length > 0) list.append (Crimson.muted (m.note));
        }
        col.append (list);
        return col;
    }

    // ── rules ──

    private Gtk.Widget rules_page () {
        var cur = org.rules;
        var col = page_box ("Governance", "Rules", "Council enforces the rules this organisation has adopted, and no others. Each change is adopted as a new version; meetings, votes and decisions keep the version they were held under.");
        var now = Crimson.panel ();
        now.append (Crimson.kicker (cur.version == 0 ? "No rules adopted yet" : "In force"));
        now.append (plain (cur.version == 0 ? "Until rules are adopted, proposals and discussion can be recorded, but nothing can be decided." : cur.describe ()));
        col.append (now);

        var draft = cur.version == 0 ? new Ruleset () : cur.copy ();
        var ed = Crimson.panel ();
        ed.append (Crimson.kicker ("Adopt a new version"));
        string[] modes = { "A named authority decides (no member vote)", "Decided by vote" };
        var mode = choice (modes, draft.voting ? 1 : 0);
        ed.append (labelled ("How decisions are made", mode));
        var authority = entry ("e.g. the head of the Digital Infrastructure Committee", draft.authority, 420);
        var authority_box = labelled ("Who decides (under a named authority)", authority);
        ed.append (authority_box);
        var officers = entry ("e.g. the chair and secretary are appointed by the head", draft.officers, 420);
        ed.append (labelled ("How the chair and secretary are chosen", officers));

        var grid = new Gtk.Grid ();
        grid.column_spacing = 18;
        grid.row_spacing = 10;
        string[] elig = { "Active members granted the vote", "Every active member" };
        var eligibility = choice (elig, draft.eligibility == "all-active" ? 1 : 0);
        grid.attach (labelled ("Who may vote", eligibility), 0, 0, 2, 1);
        string[] qk = { "No quorum", "A number present", "A share of the electorate present" };
        var quorum = choice (qk, draft.quorum_kind == "none" ? 0 : draft.quorum_kind == "count" ? 1 : 2);
        grid.attach (labelled ("Quorum", quorum), 0, 1);
        var qcount = new Gtk.SpinButton.with_range (0, 10000, 1);
        qcount.value = draft.quorum_count;
        var qcount_box = labelled ("Members present", qcount);
        grid.attach (qcount_box, 1, 1);
        var qfrac = new Gtk.SpinButton.with_range (1, 100, 1);
        qfrac.value = (int) (draft.quorum_fraction * 100 + 0.5);
        var qfrac_box = labelled ("Share of the electorate (%)", qfrac);
        grid.attach (qfrac_box, 1, 1);
        string[] th = { "Simple majority", "Absolute majority", "Supermajority" };
        var threshold = choice (th, draft.threshold == "absolute" ? 1 : draft.threshold == "super" ? 2 : 0);
        grid.attach (labelled ("Majority needed", threshold), 0, 2);
        var sup = new Gtk.SpinButton.with_range (51, 100, 1);
        sup.value = (int) (draft.super_fraction * 100 + 0.5);
        var sup_box = labelled ("Supermajority (%)", sup);
        grid.attach (sup_box, 1, 2);
        string[] ties = { "A tie fails", "The chair's casting vote decides", "It's voted again" };
        var tie = choice (ties, draft.tie == "casting" ? 1 : draft.tie == "revote" ? 2 : 0);
        grid.attach (labelled ("A tie", tie), 0, 3);
        ed.append (grid);
        var abst = new Gtk.CheckButton.with_label ("Abstentions count toward the total");
        abst.active = draft.abstentions_count;
        var secret = new Gtk.CheckButton.with_label ("Secret ballots may be held");
        secret.active = draft.secret_allowed;
        var proxies = new Gtk.CheckButton.with_label ("Proxy voting is permitted");
        proxies.active = draft.proxies_allowed;
        var checks = row (18);
        checks.append (abst);
        checks.append (secret);
        checks.append (proxies);
        ed.append (checks);
        // only what applies: the authority's name, or the voting rules; one quorum figure; the supermajority's share
        Sync sync = () => {
            bool voting = mode.selected == 1;
            authority_box.visible = !voting;
            grid.visible = voting;
            checks.visible = voting;
            qcount_box.visible = quorum.selected == 1;
            qfrac_box.visible = quorum.selected == 2;
            sup_box.visible = threshold.selected == 2;
        };
        sync ();
        mode.notify["selected"].connect (() => sync ());
        quorum.notify["selected"].connect (() => sync ());
        threshold.notify["selected"].connect (() => sync ());
        var how = entry ("How it was adopted, e.g. by the head, 29 Nov 2026; by a two-thirds vote", "", 520);
        ed.append (labelled ("How this version was adopted (required)", how));
        var adopt = Crimson.pill ("Adopt as version %d".printf (cur.version + 1), true);
        adopt.halign = Gtk.Align.START;
        adopt.clicked.connect (() => {
            var nr = new Ruleset ();
            nr.mode = mode.selected == 1 ? "voting" : "authority";
            nr.authority = authority.text.strip ();
            nr.officers = officers.text.strip ();
            nr.eligibility = eligibility.selected == 1 ? "all-active" : "with-vote";
            nr.quorum_kind = quorum.selected == 0 ? "none" : quorum.selected == 1 ? "count" : "fraction";
            nr.quorum_count = (int) qcount.value;
            nr.quorum_fraction = qfrac.value / 100.0;
            nr.threshold = threshold.selected == 1 ? "absolute" : threshold.selected == 2 ? "super" : "simple";
            nr.super_fraction = sup.value / 100.0;
            nr.tie = tie.selected == 1 ? "casting" : tie.selected == 2 ? "revote" : "fails";
            nr.abstentions_count = abst.active;
            nr.secret_allowed = secret.active;
            nr.proxies_allowed = proxies.active;
            var h = how.text.strip ();
            if (h.length == 0) { say ("Say how this version was adopted: it's part of the record.", true); refresh (); return; }
            if (!nr.voting && nr.authority.length == 0) { say ("Name who decides under these rules.", true); refresh (); return; }
            act (() => { org.adopt (nr, h); }, "Version %d adopted.".printf (cur.version + 1));
        });
        ed.append (adopt);
        col.append (ed);

        if (org.rulesets.length > 1) {
            var past = Crimson.panel ();
            past.append (Crimson.kicker ("Earlier versions"));
            for (int i = org.rulesets.length - 2; i >= 0; i--) {
                past.append (plain (org.rulesets[i].describe ()));
                past.append (Crimson.muted ("Adopted %s, %s.".printf (org.rulesets[i].adopted_on, org.rulesets[i].adopted_how)));
            }
            col.append (past);
        }
        return col;
    }

    // ── proposals ──

    /// Opens a signed record another app sent: Planner's quota or a Resources request. Its signature is checked and
    /// its terms shown before it's submitted; submitting leaves the decision open, under the organisation's rules.
    private async void import_signed () {
        try {
            var dialog = new Gtk.FileDialog ();
            dialog.title = "Open a signed proposal from Planner or Resources";
            var filter = new Gtk.FileFilter ();
            filter.name = "Planner quotas and Resources requests";
            filter.add_pattern ("*.quota");
            filter.add_pattern ("*.request");
            var filters = new ListStore (typeof (Gtk.FileFilter));
            filters.append (filter);
            dialog.filters = filters;
            var file = yield dialog.open (this, null);
            var active = org;
            var stream = yield file.read_async ();
            uint8[] data = new uint8[65537];
            size_t count;
            yield stream.read_all_async (data, Priority.DEFAULT, null, out count);
            yield stream.close_async ();
            if (count > 65536 || !((string) data).validate ((ssize_t) count))
                throw new IOError.INVALID_DATA ("Choose a UTF-8 signed file up to 64 KiB.");
            data[count] = 0;
            var text = (string) data;
            var preview = yield ImportPreview.read (active, file.get_basename (), text);
            if (active != org) throw new IOError.BUSY ("The organisation changed. Review this file again.");
            if (!(yield Exchange.review_import (this, preview, persist ? org.path : null, "Submit motion"))) return;
            org = preview.accept (org, persist);
            if (persist) { save_warning.recovery.finished (); save_warning.visible = false; }
            drop_panels ();
            say ("Submitted for consideration. The motion is open.");
            show_page ("proposal", preview.motion);
        } catch (Error e) {
            if (!(e is Gtk.DialogError.DISMISSED)) yield Exchange.review (this, "Import failed", "No motion was created.", e.message);
        }
    }

    private async void show_original (MotionSource source) {
        try {
            var text = yield checked_original (source);
            yield Exchange.review (this, "Signed original", "Signature checked against " + Exchange.Signed.spaced (source.signer), text);
        } catch (Error e) {
            yield Exchange.review (this, "Original could not be verified", "Check the motion with the sender.", e.message);
        }
    }

    /// Signs the decision on a motion another app sent and saves it, to go back to that app; the record's
    /// reference is kept with the motion. It carries figures and the outcome only: no names, ballots or attendance.
    private async void sign_decision (Proposal p) {
        try {
            var d = org.decision_record (p, today ());
            var to = p.source.kind == Exchange.Decision.PLANNER ? "Planner" : "Resources";
            int answer = yield Crimson.ask (this, "Sign this decision for %s?".printf (to),
                d.summary () + "\n\nIt goes back to %s, matched to the record it answers%s. Uses your default GnuPG signing key; anyone with the file can read it.".printf (
                    p.source.issuer, d.supersedes != "" ? ", and replaces the decision record sent before" : ""),
                { "Cancel", "Sign decision" }, 0, 1, true);
            if (answer != 1) return;
            var dialog = new Gtk.FileDialog ();
            dialog.title = "Save the signed decision";
            dialog.initial_name = "%s-%s.decision".printf (p.id, d.reference ().substring (0, 12));
            var file = yield dialog.save (this, null);
            var data = yield d.sign ();
            var stream = yield file.create_async (FileCreateFlags.PRIVATE, Priority.DEFAULT, null);
            size_t written;
            yield stream.write_all_async (data.data, Priority.DEFAULT, null, out written);
            yield stream.close_async ();
            act (() => { org.decision_returned (p, d); }, "Signed and saved: send %s to %s.".printf (file.get_basename (), p.source.issuer));
        } catch (IOError.EXISTS e) {
            yield Crimson.tell (this, "Choose a new name", "A signed decision cannot replace an existing file.");
        } catch (Error e) {
            if (!(e is Gtk.DialogError.DISMISSED)) yield Crimson.tell (this, "Couldn't sign the decision", e.message);
        }
    }

    /// Where a motion came from, as figures: what the decision going back answers.
    private Gtk.Widget source_panel (Proposal p) {
        var s = p.source;
        var box = Crimson.panel ();
        var planner = s.kind == Exchange.Decision.PLANNER;
        box.append (Crimson.kicker (planner ? "Sent by Planner, signed" : "Sent by Resources, signed"));
        var g = new Gtk.Grid ();
        g.column_spacing = 18;
        g.row_spacing = 4;
        string[] keys = { planner ? "Plan" : "Council", "Period", planner ? "Product" : "Item", "Proposed", "Stands at", "Signed by" };
        string from = s.issuer, period = "no calendar";
        if (s.number != "") from = s.issuer + " · " + s.number;
        if (s.period > 0) period = s.period.to_string ();
        string[] values = { from, period,
                            "%s (%s)".printf (s.name, s.item), "%s %s".printf (s.amount.to_string (), s.unit),
                            "%s %s".printf (p.amount_now ().to_string (), s.unit), s.signer };
        for (int i = 0; i < keys.length; i++) {
            var k = Crimson.muted (keys[i]);
            k.xalign = 0;
            g.attach (k, 0, i);
            var v = plain (values[i]);
            v.selectable = true;
            g.attach (v, 1, i);
        }
        box.append (g);
        if (s.signed_record != "") {
            var original = Crimson.pill ("Check signed original");
            original.halign = Gtk.Align.START;
            original.clicked.connect (() => show_original.begin (s));
            box.append (original);
        } else box.append (Crimson.muted ("The signed original isn't stored with this earlier motion."));
        if (s.returned.length > 0)
            box.append (Crimson.muted ("Decision record%s signed and sent back: %d. The last: %s.".printf (s.returned.length == 1 ? "" : "s", s.returned.length, s.returned[s.returned.length - 1].substring (0, 16))));
        if (p.status in new string[] { "adopted", "rejected", "withdrawn" }) {
            var b = Crimson.pill ("Sign the decision for %s…".printf (planner ? "Planner" : "Resources"), true);
            b.halign = Gtk.Align.START;
            b.clicked.connect (() => sign_decision.begin (p));
            box.append (b);
        } else box.append (Crimson.muted ("Once it's decided (adopted or rejected) or withdrawn, the decision is signed here and goes back as figures."));
        return box;
    }

    private async void attach_scenario (Gtk.TextBuffer? notes, Proposal? proposal = null) {
        try {
            var dialog = new Gtk.FileDialog ();
            var active = org;
            dialog.title = "Choose a signed Planner scenario";
            var file = yield dialog.open (this, null);
            string? path = file.get_path ();
            if (path == null) throw new IOError.INVALID_ARGUMENT ("Choose a local scenario file.");
            var data = Crimson.Core.read_text (path);
            string evidence = yield scenario_evidence (data, proposal == null ? null : proposal.source);
            string digest = Exchange.sha256 (data);
            if ((proposal == null ? notes.text : proposal.explanation).contains (digest))
                throw new IOError.EXISTS ("This comparison is already in the explanation.");
            if (!(yield Exchange.review (this, "Add comparison to the explanation?",
                "The resolution and voting rules stay unchanged.", evidence, "Add comparison"))) return;
            if (org != active) throw new IOError.BUSY ("The organisation changed. Review the comparison again.");
            if (proposal == null) notes.text = (notes.text + "\n\n" + evidence).strip ();
            else act (() => {
                if (!proposal.open || org.proposal (proposal.id) != proposal || proposal.explanation.contains (digest))
                    throw new IOError.BUSY ("Check the proposal before attaching this comparison.");
                proposal.explanation += "\n\n" + evidence;
                proposal.log ("Comparison attached " + digest);
                org.record ("scenario", proposal.id + " " + digest);
            });
        } catch (Error e) {
            if (!(e is Gtk.DialogError.DISMISSED)) yield Crimson.tell (this, "Could not attach comparison", e.message);
        }
    }

    private Gtk.Widget proposals_page () {
        var col = page_box ("Proposals", "Proposals and motions", "Each has a number, its author, the exact resolution, and its history. They're decided in meetings, amendments first.");
        var add = Crimson.panel ();
        var load_quota = Crimson.pill ("Import from Planner or Resources…");
        load_quota.halign = Gtk.Align.START;
        load_quota.clicked.connect (() => import_signed.begin ());
        var history = Crimson.pill ("Import history");
        history.clicked.connect (() => Exchange.show_history.begin (this, org.imports));
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        actions.append (load_quota);
        actions.append (history);
        add.append (actions);
        add.append (Crimson.kicker ("Submit a proposal"));
        var title = entry ("Title", "", 420);
        var author = entry ("Author or submitting committee", org.recorder, 420);
        add.append (labelled ("Title", title));
        add.append (labelled ("Author", author));
        Gtk.TextBuffer res_buf, ex_buf;
        add.append (labelled ("The exact resolution proposed", form_area ("", 80, out res_buf)));
        add.append (labelled ("Explanation", form_area ("", 60, out ex_buf)));
        var attach = Crimson.pill ("Add signed scenario…");
        attach.halign = Gtk.Align.START;
        attach.clicked.connect (() => attach_scenario.begin (ex_buf));
        add.append (attach);
        var b = Crimson.pill ("Submit", true);
        b.halign = Gtk.Align.START;
        b.clicked.connect (() => {
            var resolution = res_buf.text;
            if (title.text.strip ().length == 0 || resolution.strip ().length == 0) { say ("A proposal needs a title and its exact resolution.", true); refresh (); return; }
            var t = title.text; var a = author.text; var res = resolution; var ex = ex_buf.text;
            act (() => { org.propose (t, a, res, ex); }, "Submitted.");
        });
        add.append (b);
        col.append (add);

        var list = Crimson.panel ();
        list.append (Crimson.kicker ("%d proposals".printf (org.proposals.length)));
        for (int i = org.proposals.length - 1; i >= 0; i--) {
            var p = org.proposals[i];
            var line = row (10);
            var go = Crimson.nav ("%s  %s".printf (p.id, p.title));
            go.hexpand = true;
            var pid = p.id;
            go.clicked.connect (() => show_page ("proposal", pid));
            line.append (go);
            line.append (Crimson.badge (p.status, p.status == "adopted"));
            list.append (line);
        }
        col.append (list);
        return col;
    }

    private Gtk.Widget proposal_page () {
        var p = org.proposal (selected);
        if (p == null) return proposals_page ();
        var col = page_box (p.id, p.title, "By %s. %s".printf (p.author, status_word (p.status) + "."));
        var w = Crimson.panel ();
        w.append (Crimson.kicker (p.resolution == p.original ? "The resolution" : "The resolution, as amended"));
        w.append (quoted (p.resolution));
        if (p.resolution != p.original) {
            w.append (Crimson.kicker ("As submitted"));
            w.append (quoted (p.original));
        }
        if (p.explanation.length > 0) w.append (plain (p.explanation));
        if (p.open && p.source != null && p.source.kind == Exchange.Decision.PLANNER) {
            var comparison = Crimson.pill ("Add signed comparison for this quota…");
            comparison.halign = Gtk.Align.START;
            comparison.clicked.connect (() => attach_scenario.begin (null, p));
            w.append (comparison);
        }
        if (p.documents.length > 0) for (int i = 0; i < p.documents.length; i++) w.append (Crimson.muted (p.documents[i]));
        var attach = Crimson.pill ("Attach a document…");
        attach.halign = Gtk.Align.START;
        attach.clicked.connect (() => choose_file ((path) => {
            act (() => { p.documents.add (path); p.log ("Document attached: " + Path.get_basename (path)); org.record ("document attached", "%s: %s".printf (p.id, path)); });
        }));
        w.append (attach);
        col.append (w);
        if (p.source != null) col.append (source_panel (p));
        if (p.open) col.append (explain_panel (p));

        var am = Crimson.panel ();
        am.append (Crimson.kicker ("Amendments"));
        if (p.amendments.length == 0) am.append (Crimson.muted ("None moved."));
        for (int i = 0; i < p.amendments.length; i++) {
            var a = p.amendments[i];
            var head = row ();
            head.append (plain ("%s, moved by %s".printf (a.id, a.author), true));
            head.append (Crimson.badge (a.status, a.status == "adopted"));
            am.append (head);
            am.append (quoted (a.wording));
            if (a.reason.length > 0) am.append (Crimson.muted (a.reason));
        }
        if (p.open && p.source != null) {
            // a motion sent with figures is amended by its amount, so the decision goes back as a number
            var by = entry ("Moved by", org.recorder);
            var r = row ();
            r.valign = Gtk.Align.END;
            r.append (labelled ("Moved by", by));
            var amount = entry ("Amount (%s)".printf (p.source.unit), "", 120);
            amount.input_purpose = Gtk.InputPurpose.NUMBER;
            r.append (labelled ("Amend the amount to, in %s".printf (p.source.unit), amount));
            var why = entry ("Why (optional)", "", 320);
            r.append (labelled ("Why", why));
            var move = Crimson.pill ("Move it", true);
            move.valign = Gtk.Align.END;
            move.clicked.connect (() => {
                var bt = by.text; var yt = why.text;
                double v = 0;
                if (!double.try_parse (amount.text.strip (), out v)) { say ("Give the amended amount as a number, in %s.".printf (p.source.unit), true); refresh (); return; }
                act (() => { org.amend_amount (p, bt, v, yt); }, "Amendment moved: it's decided before the motion.");
            });
            r.append (move);
            am.append (r);
        }
        if (p.open && p.source == null) {
            var by = entry ("Moved by", org.recorder);
            Gtk.TextBuffer wording;
            am.append (labelled ("Move an amendment: the whole resolution as it would read", form_area (p.resolution, 80, out wording)));
            var r = row ();
            r.append (by);
            var why = entry ("Why (optional)", "", 320);
            r.append (why);
            var move = Crimson.pill ("Move it", true);
            move.clicked.connect (() => {
                var bt = by.text; var wt = wording.text; var yt = why.text;
                if (wt.strip () == p.resolution.strip ()) { say ("The amendment reads the same as the motion: change the wording first.", true); refresh (); return; }
                act (() => { org.amend (p, bt, wt, yt); }, "Amendment moved: it's decided before the motion.");
            });
            r.append (move);
            am.append (r);
        }
        if (p.open) {
            var st = row ();
            foreach (var s in new string[] { "withdrawn", "deferred" }) {
                var sb = Crimson.pill (s == "withdrawn" ? "Withdraw it" : "Defer it");
                var ss = s;
                sb.clicked.connect (() => act (() => { org.set_proposal_status (p, ss); }));
                st.append (sb);
            }
            am.append (st);
        }
        col.append (am);

        var h = Crimson.panel ();
        h.append (Crimson.kicker ("History"));
        for (int i = 0; i < p.history.length; i++) h.append (plain ("%s  %s".printf (p.history[i].time.substring (0, int.min (16, p.history[i].time.length)).replace ("T", " "), p.history[i].text)));
        col.append (h);
        return col;
    }

    private delegate void Chosen (string path);

    private void choose_file (owned Chosen chosen) {
        var d = new Gtk.FileDialog ();
        d.title = "Attach a document";
        d.open.begin (this, null, (o, res) => {
            try {
                var f = d.open.end (res);
                if (f != null && f.get_path () != null) chosen (f.get_path ());
            } catch (Error e) { /* cancelled */ }
        });
    }

    // ── meetings ──

    private Gtk.Widget meetings_page () {
        var col = page_box ("Meetings", "Meetings", "Plan a meeting, then hold it: open it, take attendance, review the last minutes, work through the agenda, close it and write the minutes.");
        var add = Crimson.panel ();
        add.append (Crimson.kicker ("Plan a meeting"));
        var r = row ();
        var title = entry ("Title", "Meeting", 320);
        var date = entry ("Date (YYYY-MM-DD)", today (), 160);
        r.append (title);
        r.append (date);
        var b = Crimson.pill ("Plan it", true);
        b.clicked.connect (() => {
            var t = title.text.strip (); var dt = date.text.strip ();
            Meeting? made = null;
            act (() => { made = org.new_meeting (t.length > 0 ? t : "Meeting", dt); });
            if (made != null) show_page ("meeting", made.id);
        });
        r.append (b);
        add.append (r);
        col.append (add);
        var list = Crimson.panel ();
        list.append (Crimson.kicker ("%d meetings".printf (org.meetings.length)));
        for (int i = org.meetings.length - 1; i >= 0; i--) {
            var m = org.meetings[i];
            var line = row (10);
            var go = Crimson.nav ("%s  %s, %s".printf (m.id, m.title, m.date));
            go.hexpand = true;
            var mid = m.id;
            go.clicked.connect (() => show_page ("meeting", mid));
            line.append (go);
            line.append (Crimson.badge (m.state, m.state == "open"));
            list.append (line);
        }
        col.append (list);
        return col;
    }

    private Gtk.Widget meeting_page () {
        var m = org.meeting (selected);
        if (m == null) return meetings_page ();
        var r = org.ruleset (m.ruleset_version) ?? org.rules;
        var col = page_box ("%s · %s".printf (m.id, m.date), m.title, null);
        var badges = row ();
        badges.append (Crimson.badge (m.state, m.state == "open"));
        badges.append (Crimson.badge (r.voting ? "decided by vote" : "decided by " + (r.authority.length > 0 ? r.authority : "no one named")));
        badges.append (Crimson.badge ("rules v%d".printf (r.version)));
        col.append (badges);
        bool open = m.state == "open";

        // 1 · open
        var s1 = step (col, "1", "Open the meeting");
        if (m.state == "planned") {
            if (r.officers.length > 0) s1.append (Crimson.muted (r.officers + "."));
            var rr = row ();
            var chair = entry ("Chair", "", 240);
            var sec = entry ("Secretary", org.recorder, 240);
            rr.append (chair);
            rr.append (sec);
            var ob = Crimson.pill ("Open it", true);
            ob.clicked.connect (() => { var c = chair.text; var s = sec.text; act (() => { org.open_meeting (m, c, s); }, "The meeting is open."); });
            rr.append (ob);
            s1.append (rr);
            s1.append (Crimson.muted ("The chair facilitates: the agenda, the speakers, the motions and the voting. It carries no more say in decisions than any member's."));
            return col;
        }
        s1.append (plain ("Chair: %s. Secretary: %s. Opened %s.".printf (m.chair, m.secretary, m.opened.length >= 16 ? m.opened.substring (11, 5) : m.opened)));

        // 2 · attendance and quorum
        var s2 = step (col, "2", "Attendance and quorum");
        var grid = new Gtk.FlowBox ();
        grid.selection_mode = Gtk.SelectionMode.NONE;
        grid.max_children_per_line = 4;
        for (int i = 0; i < org.members.length; i++) {
            var mb = org.members[i];
            if (!mb.active) continue;
            var c = new Gtk.CheckButton.with_label (mb.name + (mb.can_vote || r.eligibility == "all-active" ? "" : " (no vote)"));
            c.active = in_list (m.present, mb.id);
            c.sensitive = open;
            var id = mb.id;
            c.toggled.connect (() => { var here = c.active; act (() => { org.set_attendance (m, id, here); }); });
            grid.append (c);
        }
        s2.append (grid);
        var guests = entry ("Names, separated by commas", join_list (m.guests), 520);
        guests.sensitive = open;
        guests.activate.connect (() => {
            var g = guests.text;
            act (() => {
                m.guests = new GenericArray<string> ();
                foreach (var part in g.split (",")) if (part.strip ().length > 0) m.guests.add (part.strip ());
                org.record ("guests", "%s: %s".printf (m.id, g));
            });
        });
        s2.append (labelled ("Guests and observers (they don't vote; press Enter to record)", guests));
        if (r.proxies_allowed) s2.append (proxy_row (m));
        string q;
        bool ok = org.quorate (m, out q);
        var ql = plain (q, true);
        s2.append (ql);
        if (r.voting && !ok) s2.append (Crimson.muted ("Without quorum, votes can be held but decide nothing."));

        // 3 · previous minutes
        var s3 = step (col, "3", "The previous meeting's minutes");
        var prev = org.meeting (m.previous_meeting_id);
        if (prev == null || prev.latest_minutes () == null) {
            s3.append (plain ("There are no earlier minutes to review."));
        } else if (m.previous_minutes.length > 0) {
            s3.append (plain ("%s's minutes: %s (revision %d).".printf (prev.id, m.previous_minutes == "corrected" ? "approved with corrections" : m.previous_minutes, prev.latest_minutes ().number)));
        } else {
            var cur = prev.latest_minutes ();
            s3.append (plain ("%s's minutes, revision %d (%s). Read them under %s.".printf (prev.id, cur.number, cur.state, prev.id)));
            var see = Crimson.pill ("Read them");
            var pid = prev.id;
            see.clicked.connect (() => show_page ("meeting", pid));
            Gtk.TextBuffer corrected;
            var rr = row ();
            var ap = Crimson.pill ("Approve them", true);
            ap.clicked.connect (() => act (() => { org.previous_minutes (m, "approved"); }, "Approved."));
            var na = Crimson.pill ("Not approved");
            na.clicked.connect (() => act (() => { org.previous_minutes (m, "not approved"); }));
            rr.append (see);
            rr.append (ap);
            rr.append (na);
            s3.append (rr);
            s3.append (labelled ("Or correct them here, then approve them as corrected (a new revision; the old one is kept)", form_area (cur.text, 120, out corrected)));
            var cb = Crimson.pill ("Approve with these corrections");
            cb.halign = Gtk.Align.START;
            cb.clicked.connect (() => { var t = corrected.text; act (() => { org.previous_minutes (m, "corrected", t); }, "Approved as corrected."); });
            s3.append (cb);
        }

        // 4 · agenda
        var s4 = step (col, "4", "The agenda");
        for (int i = 0; i < m.agenda.length; i++) s4.append (agenda_item (m, m.agenda[i], i + 1, r, open));
        if (open) {
            var ar = row ();
            var t = entry ("A new agenda item", "", 380);
            ar.append (t);
            string[] props = { "No proposal" };
            var ids = new GenericArray<string> ();
            for (int i = 0; i < org.proposals.length; i++) if (org.proposals[i].open) { props += "%s %s".printf (org.proposals[i].id, org.proposals[i].title); ids.add (org.proposals[i].id); }
            var pd = choice (props, 0);
            ar.append (pd);
            var add = Crimson.pill ("Add it");
            add.clicked.connect (() => {
                var tt = t.text.strip ();
                var sel = pd.selected;
                if (tt.length == 0 && sel == 0) { say ("Give the item a title, or choose a proposal.", true); refresh (); return; }
                act (() => {
                    var it = new AgendaItem ();
                    it.proposal_id = sel > 0 ? ids[(int) sel - 1] : "";
                    it.title = tt.length > 0 ? tt : org.proposal (it.proposal_id).title;
                    m.agenda.add (it);
                    org.record ("agenda", "%s: item %d, %s%s".printf (m.id, m.agenda.length, it.title, it.proposal_id.length > 0 ? " (" + it.proposal_id + ")" : ""));
                });
            });
            ar.append (add);
            s4.append (ar);
            s4.append (draft_panel (m));
        }

        // 5 · responsibilities
        var s5 = step (col, "5", "Responsibilities");
        for (int i = 0; i < org.tasks.length; i++) {
            var tk = org.tasks[i];
            if (tk.meeting_id != m.id) continue;
            s5.append (plain ("%s  %s: %s, by %s".printf (tk.id, tk.text, tk.person, tk.deadline.length > 0 ? tk.deadline : "no date")));
        }
        if (open) {
            var tr = row ();
            var what = entry ("What's to be done", "", 320);
            var who = entry ("Who", "", 180);
            var when = entry ("By (YYYY-MM-DD)", "", 140);
            tr.append (what);
            tr.append (who);
            tr.append (when);
            var give = Crimson.pill ("Assign it");
            give.clicked.connect (() => {
                var a = what.text; var b = who.text; var c = when.text;
                if (a.strip ().length == 0) { say ("Say what's to be done.", true); refresh (); return; }
                act (() => { org.assign (m, a, b, c); });
            });
            tr.append (give);
            s5.append (tr);
        }

        // 6 · close, and the minutes
        var s6 = step (col, "6", open ? "Close the meeting" : "The minutes");
        if (open) {
            s6.append (Crimson.muted ("Closing writes the minutes from this record: who was here, the exact wording of every motion and amendment, the votes, the decisions and the responsibilities. They're approved at the next meeting."));
            var cl = Crimson.pill ("Close and write the minutes", true);
            cl.halign = Gtk.Align.START;
            cl.clicked.connect (() => act (() => { org.close_meeting (m); }, "Closed. The minutes are written (revision 1, a draft until approved)."));
            s6.append (cl);
        } else {
            minutes_panel (s6, m);
        }
        return col;
    }

    private static string join_list (GenericArray<string> list) {
        var sb = new StringBuilder ();
        for (int i = 0; i < list.length; i++) { if (i > 0) sb.append (", "); sb.append (list[i]); }
        return sb.str;
    }

    private Gtk.Widget proxy_row (Meeting m) {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        foreach (var holder in m.proxies.get_keys ())
            b.append (plain ("%s holds %s's proxy".printf (org.member_name (holder), org.member_name (m.proxies.get (holder)))));
        string[] names = {};
        var ids = new GenericArray<string> ();
        for (int i = 0; i < org.members.length; i++) if (org.members[i].active) { names += org.members[i].name; ids.add (org.members[i].id); }
        if (names.length < 2 || m.state != "open") return b;
        var r = row ();
        var holder_d = choice (names, 0);
        var for_d = choice (names, 1);
        r.append (holder_d);
        r.append (new Gtk.Label ("votes for"));
        r.append (for_d);
        var add = Crimson.pill ("Record the proxy");
        add.clicked.connect (() => {
            var h = ids[(int) holder_d.selected]; var f = ids[(int) for_d.selected];
            if (h == f) { say ("A member can't hold their own proxy.", true); refresh (); return; }
            act (() => { m.proxies.insert (h, f); org.record ("proxy", "%s: %s holds %s's proxy".printf (m.id, org.member_name (h), org.member_name (f))); });
        });
        r.append (add);
        b.append (r);
        return b;
    }

    // ── an agenda item, and deciding its proposal ──

    private Gtk.Widget agenda_item (Meeting m, AgendaItem it, int n, Ruleset r, bool open) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        box.add_css_class ("card");
        box.margin_top = 4;
        box.append (plain ("%d. %s".printf (n, it.title), true));
        if (open) {
            box.append (labelled ("Background", area (it.background, (t) => { it.background = t; org.record ("agenda", "%s, item %d: background".printf (m.id, n)); })));
        } else if (it.background.length > 0) {
            box.append (plain (it.background));
        }
        for (int i = 0; i < it.attachments.length; i++) box.append (Crimson.muted ("Attached: " + it.attachments[i]));
        if (open) {
            var at = Crimson.pill ("Attach…");
            at.halign = Gtk.Align.START;
            at.clicked.connect (() => choose_file ((path) => {
                act (() => { it.attachments.add (path); org.record ("attachment", "%s, item %d: %s".printf (m.id, n, path)); });
            }));
            box.append (at);
        }
        var p = it.proposal_id.length > 0 ? org.proposal (it.proposal_id) : null;
        if (p != null) box.append (motion_panel (m, p, r, open));
        if (open) {
            box.append (labelled ("Discussion", area (it.discussion, (t) => { it.discussion = t; org.record ("agenda", "%s, item %d: discussion".printf (m.id, n)); })));
            box.append (labelled ("Outcome (in words)", area (it.decision, (t) => { it.decision = t; org.record ("agenda", "%s, item %d: outcome".printf (m.id, n)); }, 40)));
        } else {
            if (it.discussion.length > 0) box.append (plain ("Discussion: " + it.discussion));
            if (it.decision.length > 0) box.append (plain ("Outcome: " + it.decision));
        }
        return box;
    }

    private Gtk.Widget motion_panel (Meeting m, Proposal p, Ruleset r, bool open) {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        var head = row ();
        var go = Crimson.nav ("%s: %s, by %s".printf (p.id, p.title, p.author));
        var pid = p.id;
        go.clicked.connect (() => show_page ("proposal", pid));
        head.append (go);
        head.append (Crimson.badge (p.status, p.status == "adopted"));
        b.append (head);
        b.append (quoted (p.resolution));
        // amendments first, each decided on its own
        for (int i = 0; i < p.amendments.length; i++) {
            var a = p.amendments[i];
            var ah = row ();
            ah.append (plain ("Amendment %s, by %s".printf (a.id, a.author), true));
            ah.append (Crimson.badge (a.status, a.status == "adopted"));
            b.append (ah);
            b.append (quoted (a.wording));
            b.append (decide_row (m, a.id, a.status == "proposed", r, open));
        }
        b.append (decide_row (m, p.id, p.open && p.pending_amendments () == 0, r, open));
        if (p.open && p.pending_amendments () > 0)
            b.append (Crimson.muted ("The motion waits for its amendments: decide them first."));
        return b;
    }

    /// The votes on a motion in this meeting, and what can be done next: a vote (voting rules) or the authority's
    /// decision (current-authority rules).
    private Gtk.Widget decide_row (Meeting m, string motion_id, bool decidable, Ruleset r, bool open) {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        Vote? running = null;
        for (int i = 0; i < org.votes.length; i++) {
            var v = org.votes[i];
            if (v.motion_id != motion_id || v.meeting_id != m.id) continue;
            if (v.state == "open" || v.state == "awaiting casting vote") running = v;
            else b.append (vote_result (v));
        }
        if (running != null) { b.append (vote_panel (running)); return b; }
        if (!decidable || !open) return b;
        var rr = row ();
        if (r.voting) {
            var ov = Crimson.pill ("Vote: open ballot", true);
            ov.clicked.connect (() => act (() => { org.start_vote (m, motion_id, "open"); }, "The vote is open: the electorate and the rules are fixed as they stand."));
            rr.append (ov);
            if (r.secret_allowed) {
                var sv = Crimson.pill ("Vote: secret ballot");
                sv.clicked.connect (() => act (() => { org.start_vote (m, motion_id, "secret"); }, "The secret ballot is open: record the count when the ballots are counted."));
                rr.append (sv);
            }
        } else {
            var l = new Gtk.Label ("Record the decision of %s:".printf (r.authority.length > 0 ? r.authority : "(no one named: adopt rules first)"));
            l.add_css_class ("caption");
            rr.append (l);
            foreach (var oc in new string[] { "adopted", "rejected", "deferred" }) {
                var ob = Crimson.pill (oc == "adopted" ? "Adopted" : oc == "rejected" ? "Rejected" : "Deferred", oc == "adopted");
                var o = oc;
                ob.clicked.connect (() => act (() => { org.decide_by_authority (m, motion_id, o, ""); }, "Recorded as %s's decision. No vote is claimed.".printf (r.authority)));
                rr.append (ob);
            }
        }
        b.append (rr);
        return b;
    }

    private Gtk.Widget vote_result (Vote v) {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        var o = v.outcome ?? v.count ();
        var head = row ();
        head.append (Crimson.badge (Rules.said (o.result), o.adopted));
        head.append (new Gtk.Label ("%s, %s ballot".printf (v.id, v.ballot)));
        b.append (head);
        string[] labels = { "For", "Against", "Abstain", "Present" };
        string[] values = { "%02d".printf (o.votes_for), "%02d".printf (o.against), "%02d".printf (o.abstain), "%02d/%02d".printf (o.present, o.electorate) };
        b.append (Crimson.lcd (labels, values));
        b.append (Crimson.muted (o.explanation));
        for (int i = 0; i < v.events.length; i++) b.append (Crimson.muted (v.events[i].text));
        // recount (secret) and challenge
        var rr = row ();
        if (v.ballot == "secret") {
            var f = new Gtk.SpinButton.with_range (0, 100000, 1);
            var a = new Gtk.SpinButton.with_range (0, 100000, 1);
            var ab = new Gtk.SpinButton.with_range (0, 100000, 1);
            f.value = v.secret_for; a.value = v.secret_against; ab.value = v.secret_abstain;
            rr.append (labelled ("For", f)); rr.append (labelled ("Against", a)); rr.append (labelled ("Abstain", ab));
            var why = entry ("Why the recount", "", 200);
            rr.append (labelled ("Reason", why));
            var rc = Crimson.pill ("Record a recount");
            rc.valign = Gtk.Align.END;
            rc.clicked.connect (() => {
                int x = (int) f.value, y = (int) a.value, z = (int) ab.value; var w = why.text;
                act (() => { org.recount (v, x, y, z, w.strip ().length > 0 ? w : "recount"); }, "The recount is recorded.");
            });
            rr.append (rc);
        }
        var ch = entry ("A challenge to the result", "", 240);
        var ch_b = Crimson.pill ("Record it");
        ch_b.valign = Gtk.Align.END;
        ch_b.clicked.connect (() => { var t = ch.text; if (t.strip ().length > 0) act (() => { org.challenge (v, t, ""); }, "The challenge is recorded."); });
        rr.append (labelled ("Challenge", ch));
        rr.append (ch_b);
        b.append (rr);
        return b;
    }

    private Gtk.Widget vote_panel (Vote v) {
        var b = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        b.add_css_class ("panel");
        b.append (Crimson.kicker ("Vote %s, %s ballot: open".printf (v.id, v.ballot), true));
        b.append (Crimson.muted ("Electorate of %d, fixed when the vote began; %d present (with proxies). Rules version %d.".printf (v.electorate.length, v.present_with_proxies (), v.rules.version)));
        if (v.state == "awaiting casting vote") {
            b.append (plain ("A tie. Under the rules, the chair's casting vote decides it.", true));
            var r = row ();
            foreach (var c in new string[] { "for", "against" }) {
                var cb = Crimson.pill (c == "for" ? "The chair votes for" : "The chair votes against", c == "for");
                var cc = c;
                cb.clicked.connect (() => act (() => { org.casting_vote (v, cc); }));
                r.append (cb);
            }
            b.append (r);
            return b;
        }
        if (v.ballot == "open") {
            for (int i = 0; i < v.electorate.length; i++) {
                var id = v.electorate[i];
                bool here = in_list (v.present, id);
                bool proxied = false;
                foreach (var h in v.proxies.get_keys ()) if (v.proxies.get (h) == id && in_list (v.present, h)) proxied = true;
                var line = row (10);
                var n = new Gtk.Label (org.member_name (id) + (proxied && !here ? " (by proxy)" : ""));
                n.xalign = 0;
                n.width_request = 220;
                line.append (n);
                if (!here && !proxied) {
                    line.append (Crimson.muted ("not present"));
                    b.append (line);
                    continue;
                }
                var cur = v.choices.get (id) ?? "";
                foreach (var c in new string[] { "for", "against", "abstain" }) {
                    var cb = Crimson.pill (c);
                    if (cur == c) cb.add_css_class ("on");
                    var cc = c;
                    cb.clicked.connect (() => act (() => { org.cast (v, id, cur == cc ? "" : cc); }));
                    line.append (cb);
                }
                b.append (line);
            }
        } else {
            b.append (Crimson.muted ("A secret ballot: Council keeps only the count and the number of ballots given out, never who chose what."));
            var r = row ();
            var ballots = new Gtk.SpinButton.with_range (0, 100000, 1);
            ballots.value = v.ballots_issued.length > 0 ? v.ballots_issued.length : v.present_with_proxies ();
            var f = new Gtk.SpinButton.with_range (0, 100000, 1);
            var a = new Gtk.SpinButton.with_range (0, 100000, 1);
            var ab = new Gtk.SpinButton.with_range (0, 100000, 1);
            f.value = v.secret_for; a.value = v.secret_against; ab.value = v.secret_abstain;
            r.append (labelled ("Ballots given out", ballots));
            r.append (labelled ("For", f));
            r.append (labelled ("Against", a));
            r.append (labelled ("Abstain", ab));
            var set = Crimson.pill ("Record the count");
            set.valign = Gtk.Align.END;
            set.clicked.connect (() => {
                int x = (int) f.value, y = (int) a.value, z = (int) ab.value, n = (int) ballots.value;
                act (() => { org.set_secret_count (v, x, y, z, n); });
            });
            r.append (set);
            b.append (r);
        }
        var o = v.count ();
        b.append (plain ("So far: %d for, %d against, %d abstaining. %s".printf (o.votes_for, o.against, o.abstain,
            o.quorum ? "Quorum is met." : "No quorum: as it stands, this would decide nothing.")));
        var close = Crimson.pill ("Close the vote and count it", true);
        close.halign = Gtk.Align.START;
        close.clicked.connect (() => act (() => { var res = org.close_vote (v); say (Rules.said (res.result) + ". " + res.explanation, !res.binding); }));
        b.append (close);
        return b;
    }

    // ── minutes ──

    private void minutes_panel (Gtk.Box s, Meeting m) {
        var cur = m.latest_minutes ();
        if (cur == null) { s.append (plain ("No minutes were written.")); return; }
        s.append (plain (cur.state == "approved" && cur.approved_at.length > 0
            ? "Revision %d, approved at %s.".printf (cur.number, cur.approved_at)
            : "Revision %d, %s.".printf (cur.number, cur.state), true));
        if (cur.note.length > 0 && cur.state != "approved") s.append (Crimson.muted (cur.note));
        var tv = new Gtk.TextView ();
        tv.editable = false;
        tv.monospace = true;
        tv.wrap_mode = Gtk.WrapMode.WORD_CHAR;
        tv.buffer.text = cur.text;
        tv.top_margin = 10; tv.left_margin = 12; tv.right_margin = 12; tv.bottom_margin = 10;
        var f = new Gtk.Frame (null);
        f.child = tv;
        s.append (f);
        if (m.minutes.length > 1) {
            for (int i = m.minutes.length - 2; i >= 0; i--)
                s.append (Crimson.muted ("Revision %d, %s: %s".printf (m.minutes[i].number, m.minutes[i].state, m.minutes[i].note)));
        }
        var ex = row ();
        foreach (var kind in new string[] { "Markdown", "PDF", "JSON" }) {
            var kb = Crimson.pill ("Export " + kind);
            var k = kind;
            kb.clicked.connect (() => export (m, k));
            ex.append (kb);
        }
        s.append (ex);
        if (cur.state != "approved") {
            Gtk.TextBuffer text;
            s.append (labelled ("Correct them (a new revision; this one stays, superseded)", form_area (cur.text, 140, out text)));
            var why = entry ("What was corrected", "", 320);
            var cr = row ();
            cr.append (why);
            var cb = Crimson.pill ("Save as a new revision");
            cb.clicked.connect (() => { var t = text.text; var w = why.text; act (() => { org.correct_minutes (m, t, w.strip ().length > 0 ? w : "corrected"); }, "A new revision is recorded."); });
            cr.append (cb);
            s.append (cr);
        }
    }

    private void export (Meeting m, string kind) {
        var dir = Path.build_filename (folder (), "Exports", CouncilWindow.safe (org.name));
        var cur = m.latest_minutes ();
        var name = "%s-%s-minutes-r%d".printf (m.date, m.id, cur != null ? cur.number : 0);
        try {
            DirUtils.create_with_parents (dir, 0755);
            string path;
            if (kind == "Markdown") { path = Path.build_filename (dir, name + ".md"); FileUtils.set_contents (path, cur.text); }
            else if (kind == "PDF") { path = Path.build_filename (dir, name + ".pdf"); Minutes.pdf (cur.text, path); }
            else { path = Path.build_filename (dir, "%s-%s.json".printf (m.date, m.id)); FileUtils.set_contents (path, Minutes.meeting_json (org, m)); }
            org.record ("exported", "%s: %s".printf (m.id, path));
            if (save ()) say ("Written to %s".printf (path));
        } catch (Error e) { say ("Couldn't export: " + e.message, true); }
        refresh ();
    }

    // ── tasks and history ──

    private Gtk.Widget tasks_page () {
        var col = page_box ("Responsibilities", "Tasks", "What meetings handed to whom, and by when.");
        var p = Crimson.panel ();
        if (org.tasks.length == 0) p.append (Crimson.muted ("None yet: they're assigned in meetings."));
        string[] states = { "open", "done", "dropped" };
        for (int i = 0; i < org.tasks.length; i++) {
            var t = org.tasks[i];
            var line = row (10);
            var l = plain ("%s  %s. %s, by %s (%s)".printf (t.id, t.text, t.person, t.deadline.length > 0 ? t.deadline : "no date", t.meeting_id));
            l.hexpand = true;
            line.append (l);
            var d = choice (states, index_of (states, t.status));
            d.notify["selected"].connect (() => { var s = states[d.selected]; act (() => { org.set_task_status (t, s); }); });
            line.append (d);
            p.append (line);
        }
        col.append (p);
        return col;
    }

    private Gtk.Widget history_page () {
        int broken = org.broken_at ();
        var col = page_box ("Accountability", "History", broken == 0
            ? "Every action, in order. Each entry is sealed to the one before it (SHA-256), so an entry changed or removed later shows. %d entries: the chain holds.".printf (org.audit.length)
            : "The chain is broken at entry %d: it was changed or removed after it was recorded.".printf (broken));
        var p = Crimson.panel ();
        for (int i = org.audit.length - 1; i >= 0 && i >= org.audit.length - 300; i--) {
            var e = org.audit[i];
            var line = row (12);
            var n = new Gtk.Label ("%d".printf (e.seq));
            n.add_css_class ("caption");
            n.width_request = 34;
            n.xalign = 1;
            line.append (n);
            var t = new Gtk.Label (e.time.length >= 16 ? e.time.substring (0, 16).replace ("T", " ") : e.time);
            t.add_css_class ("caption");
            line.append (t);
            var a = new Gtk.Label (e.action);
            a.add_css_class ("badge");
            line.append (a);
            var d = plain ("%s (%s)".printf (e.details, e.actor));
            d.hexpand = true;
            line.append (d);
            p.append (line);
        }
        col.append (p);
        return col;
    }
}

}

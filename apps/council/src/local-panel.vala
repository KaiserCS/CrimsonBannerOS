// SPDX-License-Identifier: GPL-3.0-or-later
// Council's two panels for a model on this computer (LOCAL-AI-PLAN.md, "Council"), through Models' helper: a motion
// explained on its page, and agenda items drafted for chosen proposals in a meeting. Each shows what the model is
// given before it's asked. An explanation is never saved; a draft reaches the agenda only when a person adds it. The
// window keeps a panel while its page is rebuilt, and closing it stops the model. Without Models, a model or its
// sandbox, the panel says what's missing.
namespace Council {

/// What the two have in common: the model, one button that asks and stops, and one request at a time.
public abstract class LocalPanel : Gtk.Box {
    protected Organization org;
    protected Models.ModelPicker picker;
    protected Gtk.Button go;
    protected Models.Request? asking = null;
    protected StringBuilder raw = new StringBuilder ();
    protected string writer = "";
    protected Gtk.Label given = new Gtk.Label ("");
    private Gtk.Label small = Crimson.muted ("This is a small model. Small models can make up what a motion says, so choose a larger one if you have it.");
    private string verb;
    /// Ask as soon as a model is found (main.vala's --local, for the pictures).
    public static bool ask_at_once = false;

    protected LocalPanel (Organization org, string task, string title, string about, string verb) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 10);
        this.org = org;
        this.verb = verb;
        add_css_class ("panel");
        append (Crimson.kicker (title, true));
        append (Crimson.muted (about));
        go = Crimson.pill (verb, true);
        go.halign = Gtk.Align.START;
        go.clicked.connect (() => { if (asking != null) asking.cancel (); else ask (); });
        picker = new Models.ModelPicker (task);
        picker.switched.connect (() => update ());
        picker.looked.connect (() => {
            update ();
            if (ask_at_once && go.visible && go.sensitive) ask ();
        });
    }

    /// The model, the button and what's given, in that order.
    protected void append_controls () {
        append (picker);
        small.visible = false;
        append (small);
        given.xalign = 0;
        given.wrap = true;
        given.selectable = true;
        given.add_css_class ("caption");
        given.margin_top = 6;
        var e = new Gtk.Expander ("What the model is given");
        e.child = given;
        append (e);
        append (go);
    }

    /// Why it can't be asked now; "" when it can.
    protected abstract string problem ();
    protected abstract void ask ();

    protected virtual void update () {
        go.visible = picker.ready;
        go.sensitive = asking != null || (picker.ready && problem () == "");
        go.label = (asking != null ? "Stop" : verb).up ();
        picker.sensitive = asking == null;
        var m = picker.chosen ();
        small.visible = m != null && m.size < Local.SMALL_MODEL;
    }

    protected Models.Request? start (string task) {
        var m = picker.chosen ();
        if (m == null) return null;
        writer = m.name;
        raw.truncate ();
        var o = Models.Helper.request (task);
        o.set_string_member ("model", m.id);
        fill (o);
        asking = new Models.Request (picker.program, o, 900);
        return asking;
    }

    /// Puts what the model is given in the request.
    protected abstract void fill (Json.Object request);

    /// The organisation's record changed: what's here may no longer stand.
    public abstract void changed ();

    public void stop () {
        picker.stop ();
        if (asking != null) asking.cancel ();
    }

    protected static string at () { return new DateTime.now_local ().format ("%-l:%M %p"); }
}

/// On a proposal's page: the motion in plain words.
public class ExplainMotionPanel : LocalPanel {
    public string proposal_id { get; private set; }
    private Local.Motion motion;
    /// What the explanation shown was written from.
    private Local.Motion? explained = null;
    private Models.AnswerSheet sheet = new Models.AnswerSheet ();
    private Gtk.Label why_not = Crimson.muted ("");

    public ExplainMotionPanel (Organization org, Proposal p) {
        base (org, "explain_motion", "In plain words",
              "A model on this computer says what the motion would do, what each amendment would change and what the text leaves open. It isn't told who moved it and doesn't say how to vote. Nothing it writes is kept in the record.",
              "Explain this motion");
        proposal_id = p.id;
        motion = new Local.Motion (org, p);
        given.label = motion.text ();
        append_controls ();
        append (why_not);
        sheet.visible = false;
        var clear = new Gtk.Button.with_label ("Clear");
        clear.add_css_class ("flat");
        clear.clicked.connect (() => {
            if (asking != null) asking.cancel ();
            explained = null;
            sheet.visible = false;
        });
        sheet.add_action (clear);
        append (sheet);
        update ();
    }

    protected override string problem () { return motion.problem (); }

    protected override void update () {
        base.update ();
        why_not.label = problem ();
        why_not.visible = picker.ready && problem () != "";
    }

    protected override void fill (Json.Object request) { request.set_object_member ("motion", motion.facts ()); }

    protected override void ask () {
        var r = start ("explain_motion");
        if (r == null) return;
        explained = motion;
        sheet.visible = true;
        sheet.mark (null);
        sheet.text = "";
        sheet.note = "";
        sheet.who_line = "Loading %s… The first answer takes longest.".printf (writer);
        r.status.connect ((t) => {
            if (t.has_prefix ("Generating")) sheet.who_line = "%s is reading and writing on this computer…".printf (writer);
        });
        r.delta.connect ((t) => {
            raw.append (t);
            if (explained != null) sheet.markup = Local.explained (explained, raw.str).markup;
        });
        r.done.connect ((ev) => {
            asking = null;
            update ();
            if (explained != null) finished (ev.has_member ("cut"));
        });
        r.failed.connect ((code, message) => {
            asking = null;
            update ();
            if (explained == null) return;     // cleared meanwhile
            if (explained.text () != motion.text ()) sheet.who_line = "The motion changed, so %s was stopped. Ask again for it as it stands.".printf (writer);
            else sheet.who_line = code == "cancelled" ? "You stopped %s.".printf (writer) : Models.ModelPicker.failure (writer, code, message);
            if (raw.len > 0) {
                sheet.mark ("Incomplete");
                sheet.note = "What's there is unfinished.";
            }
        });
        update ();
    }

    private void finished (bool cut) {
        var e = Local.explained (explained, raw.str);
        sheet.markup = e.markup;
        sheet.who_line = "Written by %s on this computer at %s. It can be wrong: the resolution above is what's decided.".printf (writer, at ());
        string[] notes = {};
        if (cut) { sheet.mark ("Incomplete"); notes += "It ran out of room before it finished."; }
        if (e.figures != "") notes += e.figures;
        if (e.known == 0) notes += "It doesn't say which part of the motion it's drawn from, so check it with more care.";
        if (e.unknown > 0) notes += "It also referred to parts the motion doesn't have; those references were taken out.";
        sheet.note = string.joinv (" ", notes);
        sheet.announce ("Explanation from %s ready".printf (writer), Gtk.AccessibleAnnouncementPriority.MEDIUM);
        changed ();
    }

    public override void changed () {
        var p = org.proposal (proposal_id);
        if (p == null) return;
        var now = new Local.Motion (org, p);
        if (now.text () == motion.text () && (explained == null || explained.text () == now.text ())) return;
        motion = now;
        given.label = motion.text ();
        // one still being written is of the motion as it was
        if (asking != null) asking.cancel ();
        else if (explained != null) {
            sheet.mark ("Out of date");
            sheet.note = "The motion has changed since this was written. Ask again for it as it stands.";
        }
        update ();
    }
}

/// In an open meeting's agenda: items drafted for the proposals the secretary chooses.
public class DraftAgendaPanel : LocalPanel {
    /// Puts an item on the agenda, through the window, so it's saved and shown like any other change.
    public signal void add_item (Local.Motion motion, string title, string background);

    public Meeting meeting { get; private set; }
    private Gtk.Box list = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
    private GenericArray<Gtk.CheckButton> checks = new GenericArray<Gtk.CheckButton> ();
    private GenericArray<Local.Motion> offered = new GenericArray<Local.Motion> ();
    /// What the running or last draft was made from.
    private GenericArray<Local.Motion> asked = new GenericArray<Local.Motion> ();
    private Gtk.Label line = Crimson.muted ("");
    private Gtk.Label why_not = Crimson.muted ("");
    private Gtk.Box cards = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private string listed = "";

    public DraftAgendaPanel (Organization org, Meeting meeting) {
        base (org, "draft_agenda", "Draft agenda items",
              "Choose proposals, and a model on this computer drafts a title and background for each. It isn't told who moved them. You edit each draft, and add it to the agenda or not; their order is yours.",
              "Draft items");
        this.meeting = meeting;
        append (list);
        append_controls ();
        append (why_not);
        line.visible = false;
        append (line);
        append (cards);
        changed ();
    }

    private GenericArray<Local.Motion> ticked () {
        var some = new GenericArray<Local.Motion> ();
        for (int i = 0; i < checks.length; i++) if (checks[i].active) some.add (offered[i]);
        return some;
    }

    protected override string problem () { return Local.agenda_problem (ticked ()); }

    protected override void update () {
        base.update ();
        list.sensitive = asking == null;
        var some = ticked ();
        string[] texts = {};
        for (int i = 0; i < some.length; i++) texts += some[i].text ();
        given.label = texts.length > 0 ? string.joinv ("\n\n", texts) : "Nothing until you choose a proposal.";
        why_not.label = problem ();
        why_not.visible = asking == null && some.length > 0 && picker.ready && problem () != "";
    }

    protected override void fill (Json.Object request) {
        var motions = new Json.Array ();
        for (int i = 0; i < asked.length; i++) motions.add_object_element (asked[i].facts ());
        request.set_array_member ("motions", motions);
    }

    protected override void ask () {
        asked = ticked ();
        var r = start ("draft_agenda");
        if (r == null) return;
        clear_cards ();
        line.visible = true;
        line.label = "Loading %s… The first answer takes longest.".printf (writer);
        r.status.connect ((t) => {
            if (t.has_prefix ("Generating")) line.label = "%s is drafting on this computer…".printf (writer);
        });
        r.delta.connect ((t) => { raw.append (t); });
        r.done.connect ((ev) => { asking = null; update (); drafted (); });
        r.failed.connect ((code, message) => {
            asking = null;
            update ();
            line.label = code == "cancelled" ? "You stopped %s. What it had written was discarded.".printf (writer)
                                             : Models.ModelPicker.failure (writer, code, message);
        });
        update ();
    }

    private void clear_cards () {
        for (var c = cards.get_first_child (); c != null; c = cards.get_first_child ()) cards.remove (c);
    }

    private void drafted () {
        var drafts = Local.agenda_parse (raw.str, asked);
        if (drafts == null) {
            line.label = "%s's answer wasn't one item for each proposal, so it was set aside. Try again, or another model.".printf (writer);
            return;
        }
        line.label = "Drafted by %s on this computer at %s. Check each one against its proposal before you add it.".printf (writer, at ());
        for (int i = 0; i < drafts.length; i++) cards.append (card (drafts[i], asked[i]));
        line.announce ("%d drafts ready".printf (drafts.length), Gtk.AccessibleAnnouncementPriority.MEDIUM);
    }

    private Gtk.Widget card (Local.Draft d, Local.Motion m) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        box.add_css_class ("card");
        box.set_data<string> ("proposal", d.proposal_id);
        var title = new Gtk.Entry ();
        title.text = d.title;
        title.update_property (Gtk.AccessibleProperty.LABEL, "Title of the item for %s".printf (d.proposal_id), -1);
        box.append (Crimson.muted ("%s: %s".printf (m.id, m.title)));
        box.append (title);
        var view = new Gtk.TextView ();
        view.wrap_mode = Gtk.WrapMode.WORD_CHAR;
        view.buffer.text = d.background;
        view.top_margin = view.bottom_margin = 8;
        view.left_margin = view.right_margin = 10;
        view.accepts_tab = false;
        view.update_property (Gtk.AccessibleProperty.LABEL, "Background of the item for %s".printf (d.proposal_id), -1);
        var frame = new Gtk.Frame (null);
        frame.child = view;
        frame.height_request = 80;
        box.append (frame);
        if (d.figures != "") box.append (Crimson.muted (d.figures));
        if (m.wordings.length > 0)
            box.append (Crimson.muted (m.wordings.length == 1 ? "An amendment to this motion is undecided. Check that the background doesn't treat it as agreed."
                : "%d amendments to this motion are undecided. Check that the background doesn't treat them as agreed.".printf (m.wordings.length)));
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var add = Crimson.pill ("Add to the agenda", true);
        add.update_property (Gtk.AccessibleProperty.LABEL, "Add the item for %s to the agenda".printf (d.proposal_id), -1);
        add.clicked.connect (() => add_item (m, title.text, view.buffer.text));
        var dismiss = new Gtk.Button.with_label ("Dismiss");
        dismiss.add_css_class ("flat");
        dismiss.update_property (Gtk.AccessibleProperty.LABEL, "Dismiss the draft for %s".printf (d.proposal_id), -1);
        dismiss.clicked.connect (() => cards.remove (box));
        row.append (add);
        row.append (dismiss);
        box.append (row);
        return box;
    }

    /// The proposals that can be chosen now, keeping what's ticked; a draft whose proposal is on the agenda goes.
    public override void changed () {
        var now = Local.choices (org, meeting);
        var key = new StringBuilder ();
        var motions = new GenericArray<Local.Motion> ();
        for (int i = 0; i < now.length; i++) {
            motions.add (new Local.Motion (org, now[i]));
            key.append (motions[i].id + "\n" + motions[i].text () + "\n");
        }
        Gtk.Widget? next = null;
        for (var c = cards.get_first_child (); c != null; c = next) {
            next = c.get_next_sibling ();
            if (Local.on_agenda (meeting, c.get_data<string> ("proposal"))) cards.remove (c);
        }
        if (key.str == listed && listed != "") return;
        listed = key.str;
        var on = new GenericArray<string> ();
        for (int i = 0; i < checks.length; i++) if (checks[i].active) on.add (offered[i].id);
        for (var c = list.get_first_child (); c != null; c = list.get_first_child ()) list.remove (c);
        checks = new GenericArray<Gtk.CheckButton> ();
        offered = motions;
        for (int i = 0; i < motions.length; i++) {
            var b = new Gtk.CheckButton.with_label ("%s  %s".printf (motions[i].id, now[i].title));
            // the pictures choose the first
            b.active = in_list (on, motions[i].id) || (ask_at_once && i == 0);
            b.toggled.connect (() => update ());
            checks.add (b);
            list.append (b);
        }
        if (motions.length == 0) list.append (Crimson.muted ("Every open proposal is on the agenda already."));
        update ();
    }
}

}

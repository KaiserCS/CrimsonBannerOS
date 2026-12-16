// SPDX-License-Identifier: GPL-3.0-or-later
// The Copilot page (LOCAL-AI-PLAN.md, "Planner's copilot"): a model on this computer, through Models' helper, answers
// questions about this period's plan and drafts changes to the plan's own settings. Each draft is checked and previewed
// (copilot.vala); the planner applies it or dismisses it, and can undo what they applied. The page keeps its answers and
// drafts while the window is open and the plan stands: when the plan changes some other way, they're marked as no
// longer standing. Without Models, a model or llama.cpp it says so, and the rest of Planner works as before.
using Planner;
using Planner.Ui;

public class CopilotPanel : Gtk.Box {
    private unowned PlannerWindow window;
    private string? program;
    private Models.Discovery? found = null;
    private Models.Request? discovering = null;
    private Models.Request? asking = null;
    /// What the running request is: "advise" or "suggest".
    private string asking_for = "";
    private Copilot.Context? context = null;
    private StringBuilder raw = new StringBuilder ();
    private string writer = "";
    /// The plan is being changed by applying a draft (so it isn't "changed some other way").
    private bool applying = false;
    /// For the pictures: ask, then draft, as soon as a model is found (main.vala's --copilot).
    public static bool ask_at_once = false;

    private Gtk.Box status_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.Box ask_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.Box draft_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.DropDown? picker = null;
    private Gtk.Entry question = new Gtk.Entry ();
    private Gtk.Button ask_button;
    private Gtk.Button draft_button;
    private Models.AnswerSheet? sheet = null;
    private Gtk.Box cards = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.Label draft_line;
    private Gtk.Box set_aside_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
    private GenericArray<Copilot.Suggestion> drafts = new GenericArray<Copilot.Suggestion> ();

    public CopilotPanel (PlannerWindow window) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 16);
        this.window = window;

        status_box.add_css_class ("panel");
        append (status_box);

        ask_box.add_css_class ("panel");
        ask_box.append (Crimson.kicker ("Ask about this plan", true));
        question.placeholder_text = "What needs attention this period?";
        question.hexpand = true;
        question.max_length = 500;
        question.update_property (Gtk.AccessibleProperty.LABEL, "Your question about this plan", -1);
        question.activate.connect (() => { if (ask_button.sensitive && asking == null) advise (); });
        ask_button = Crimson.pill ("Ask", true);
        ask_button.clicked.connect (() => { if (asking != null && asking_for == "advise") asking.cancel (); else advise (); });
        var ask_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        ask_row.append (question);
        ask_row.append (ask_button);
        ask_box.append (ask_row);
        ask_box.append (PlannerWindow.muted ("Leave it empty to ask what needs attention. The answer refers to this period's figures; where it names one, Planner puts in its own."));
        append (ask_box);

        draft_box.add_css_class ("panel");
        draft_box.append (Crimson.kicker ("Suggested changes", true));
        draft_box.append (PlannerWindow.muted ("Drafts to the plan's own settings: how much of each product to hold in stock, how much new figures count, the normal turnover band and how quickly stock gaps are made up. Planner checks each draft and shows what it would do to this period's proposals. Nothing changes until you apply it."));
        draft_button = Crimson.pill ("Suggest changes", true);
        draft_button.halign = Gtk.Align.START;
        draft_button.clicked.connect (() => { if (asking != null && asking_for == "suggest") asking.cancel (); else suggest (); });
        draft_box.append (draft_button);
        draft_line = PlannerWindow.muted ("");
        draft_line.visible = false;
        draft_box.append (draft_line);
        draft_box.append (cards);
        draft_box.append (set_aside_box);
        append (draft_box);

        set_ready (false);
        program = Models.Helper.find ();
        if (program == null) {
            status ("Install Models to have a model on this computer read this plan. Everything else in Planner works without it.");
            return;
        }
        status ("Looking for models on this computer…");
        discovering = new Models.Request (program, Models.Helper.request ("discover"), 15);
        discovering.done.connect ((ev) => { discovering = null; discovered (Models.Discovery.from_event (ev)); });
        discovering.failed.connect ((code, message) => {
            discovering = null;
            status ("Models' helper didn't answer: %s".printf (message));
        });
    }

    private void clear (Gtk.Box box) {
        for (var c = box.get_first_child (); c != null; c = box.get_first_child ()) box.remove (c);
    }

    private void status (string text) {
        clear (status_box);
        picker = null;
        status_box.append (Crimson.kicker ("On this computer", true));
        status_box.append (PlannerWindow.muted (text));
    }

    private void set_ready (bool ready) {
        ask_button.sensitive = ready;
        draft_button.sensitive = ready;
        question.sensitive = ready;
    }

    /// The window's figures for its period, now.
    private Copilot.Context current () {
        return new Copilot.Context (window.plan, window.result ());
    }

    private void discovered (Models.Discovery? d) {
        found = d;
        if (d == null || !d.can ("advise_plan") || !d.can ("suggest_changes")) {
            status ("This version of Models can't read a whole plan. Update Models to use the copilot.");
            return;
        }
        if (!Local.allowed (window.plan, d.isolation)) {
            status ("Models can't keep a model away from the network and your files on this computer (it needs bubblewrap), so a real plan's figures aren't given to one. The copilot works on the example economy, unchanged, until then: open it from Plans to try it.");
            return;
        }
        if (!d.runtime) {
            status ("llama.cpp isn't installed. Install llama-cpp from Software, then open this page again.");
            return;
        }
        if (d.models.length == 0) {
            status ("There's no model on this computer yet. Download one in Models, then open this page again.");
            return;
        }
        var c = current ();
        if (!c.fits) {
            status ("The copilot reads plans of up to %d products for now; this one has %d.".printf (Copilot.MAX_PRODUCTS, c.result.products.length));
            return;
        }
        clear (status_box);
        status_box.append (Crimson.kicker ("On this computer", true));
        var names = new Gtk.StringList (null);
        for (int i = 0; i < d.models.length; i++) names.append (d.models[i].name);
        picker = new Gtk.DropDown (names, null);
        picker.update_property (Gtk.AccessibleProperty.LABEL, "Model", -1);
        picker.halign = Gtk.Align.START;
        status_box.append (labelled ("Model", picker));
        string where;
        if (d.isolation == "none") where = "This is the example economy: Models can't yet keep a model away from the network and your files here.";
        else where = "The model runs on this computer with no network and none of your files, and sends nothing anywhere.";
        status_box.append (PlannerWindow.muted ("It reads each product's name, unit and this period's figures, and the plan's settings: never the councils' names, their reports or the ledger. " + where));
        var given = new Gtk.Expander ("What the model is given");
        var list = new Gtk.Label (c.facts_text ());
        list.xalign = 0;
        list.selectable = true;
        list.wrap = true;
        list.add_css_class ("caption");
        list.add_css_class ("monospace");
        list.margin_top = 6;
        given.child = list;
        status_box.append (given);
        set_ready (true);
        if (ask_at_once) advise ();
    }

    private bool start (string task, string what) {
        if (picker == null || found == null) return false;
        // another plan may have been opened since: the same checks again, for it
        if (!Local.allowed (window.plan, found.isolation) || !current ().fits) {
            set_ready (false);
            discovered (found);
            return false;
        }
        var m = found.models[(int) picker.selected];
        writer = m.name;
        raw.truncate ();
        context = current ();
        var req = Models.Helper.request (task);
        req.set_string_member ("model", m.id);
        req.set_object_member ("facts", context.facts);
        if (task == "advise_plan") req.set_string_member ("question", question.text.strip ());
        asking = new Models.Request (program, req, 300);
        asking_for = what;
        picker.sensitive = false;
        question.sensitive = false;
        ask_button.sensitive = what == "advise";
        draft_button.sensitive = what == "suggest";
        if (what == "advise") ask_button.label = "Stop".up ();
        else draft_button.label = "Stop".up ();
        return true;
    }

    private void idle () {
        asking = null;
        asking_for = "";
        ask_button.label = "Ask".up ();
        draft_button.label = "Suggest changes".up ();
        if (picker != null) picker.sensitive = true;
        set_ready (picker != null);
    }

    // ── asking ──

    private void advise () {
        if (sheet == null) {
            sheet = new Models.AnswerSheet ();
            var clear_button = new Gtk.Button.with_label ("Clear");
            clear_button.add_css_class ("flat");
            clear_button.clicked.connect (() => {
                if (asking != null && asking_for == "advise") asking.cancel ();
                ask_box.remove (sheet);
                sheet = null;
            });
            sheet.add_action (clear_button);
            ask_box.append (sheet);
        }
        if (!start ("advise_plan", "advise")) return;
        sheet.mark (null);
        var q = question.text.strip ();
        sheet.question = q == "" ? "What needs attention this period?" : q;
        sheet.text = "";
        sheet.note = "";
        sheet.who_line = "Loading %s… The first answer takes longest.".printf (writer);
        asking.status.connect ((text) => {
            if (text.has_prefix ("Generating") && sheet != null) sheet.who_line = "%s is writing on this computer…".printf (writer);
        });
        asking.delta.connect ((text) => {
            raw.append (text);
            if (sheet != null) sheet.text = context.render (raw.str, false).text;
        });
        asking.done.connect ((ev) => { advised (); });
        asking.failed.connect ((code, message) => { stopped (code, message); });
    }

    private void advised () {
        idle ();
        if (ask_at_once) {
            ask_at_once = false;
            Idle.add (() => { suggest (); return Source.REMOVE; });
        }
        if (sheet == null) return;
        var r = context.render (raw.str, true);
        string at = new DateTime.now_local ().format ("%-l:%M %p");
        if (r.ok) {
            sheet.who_line = "Written by %s on this computer at %s, for period %d. The figures are Planner's; check what it says about them.".printf (writer, at, context.result.period);
            sheet.text = r.text;
            sheet.update_property (Gtk.AccessibleProperty.DESCRIPTION, "Answer from %s".printf (writer), -1);
        } else {
            sheet.mark ("Set aside");
            sheet.who_line = "%s's answer was set aside at %s: %s. Ask again, or try another model.".printf (writer, at, string.joinv ("; ", r.problems.data));
            sheet.text = "";
        }
    }

    // ── drafting ──

    private void suggest () {
        if (!start ("suggest_changes", "suggest")) return;
        clear (cards);
        clear (set_aside_box);
        drafts = new GenericArray<Copilot.Suggestion> ();
        draft_line.visible = true;
        draft_line.label = "Loading %s… The first answer takes longest.".printf (writer);
        asking.status.connect ((text) => {
            if (text.has_prefix ("Generating")) draft_line.label = "%s is drafting on this computer…".printf (writer);
        });
        asking.delta.connect ((text) => { raw.append (text); });
        asking.done.connect ((ev) => { drafted (); });
        asking.failed.connect ((code, message) => { stopped (code, message); });
    }

    private void drafted () {
        idle ();
        var d = Copilot.parse (raw.str, context);
        string at = new DateTime.now_local ().format ("%-l:%M %p");
        drafts = d.changes;
        if (d.changes.length == 0 && d.set_aside.length == 0)
            draft_line.label = "%s suggested no changes at %s, for period %d.".printf (writer, at, context.result.period);
        else if (d.changes.length == 0)
            draft_line.label = "%s's drafts at %s were all set aside; see why below.".printf (writer, at);
        else
            draft_line.label = "Drafted by %s on this computer at %s, for period %d. Check each one against the figures before you apply it.".printf (writer, at, context.result.period);
        for (int i = 0; i < d.changes.length; i++) cards.append (card (d.changes[i]));
        if (d.set_aside.length > 0) {
            var e = new Gtk.Expander (d.set_aside.length == 1 ? "1 draft set aside" : "%d drafts set aside".printf (d.set_aside.length));
            var why = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
            why.margin_top = 6;
            for (int i = 0; i < d.set_aside.length; i++) why.append (PlannerWindow.muted (d.set_aside[i]));
            e.child = why;
            set_aside_box.append (e);
        }
    }

    private Gtk.Widget card (Copilot.Suggestion s) {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        box.add_css_class ("card");
        box.margin_top = 4;
        var title = plain (s.title (), true);
        box.append (title);
        box.append (plain (s.change_text ()));
        var effect = PlannerWindow.muted (s.effect_text ());
        box.append (effect);
        box.append (PlannerWindow.muted ("Why, in %s's words: %s".printf (writer, s.why)));
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var apply = Crimson.pill ("Apply", true);
        var dismiss = flat ("Dismiss");
        var result_line = PlannerWindow.muted ("");
        result_line.visible = false;
        apply.update_property (Gtk.AccessibleProperty.LABEL, "Apply: %s".printf (s.change_text ()), -1);
        dismiss.update_property (Gtk.AccessibleProperty.LABEL, "Dismiss: %s".printf (s.change_text ()), -1);
        apply.clicked.connect (() => {
            if (s.applied) { undo (s, apply, result_line, effect); return; }
            applying = true;
            bool done = s.apply (window.plan);
            if (done) window.changed ();
            applying = false;
            if (!done) {
                result_line.label = "Not applied: the plan no longer has what this draft was made from.";
                result_line.visible = true;
                return;
            }
            apply.label = "Undo".up ();
            apply.update_property (Gtk.AccessibleProperty.LABEL, "Undo: %s".printf (s.change_text ()), -1);
            dismiss.visible = false;
            result_line.label = "Applied, and the plan saved. It's yours now, as any change you make by hand is.";
            result_line.visible = true;
            repreview ();
        });
        dismiss.clicked.connect (() => {
            drafts.remove (s);
            cards.remove (box);
        });
        actions.append (apply);
        actions.append (dismiss);
        box.append (actions);
        box.append (result_line);
        box.set_data<Copilot.Suggestion> ("draft", s);
        box.set_data<Gtk.Label> ("effect", effect);
        return box;
    }

    private void undo (Copilot.Suggestion s, Gtk.Button apply, Gtk.Label line, Gtk.Label effect) {
        applying = true;
        bool done = s.undo (window.plan);
        if (done) window.changed ();
        applying = false;
        if (!done) {
            line.label = "Not undone: the setting has changed since. Change it on the Economy page.";
            return;
        }
        apply.label = "Apply".up ();
        apply.update_property (Gtk.AccessibleProperty.LABEL, "Apply: %s".printf (s.change_text ()), -1);
        line.label = "Undone.";
        repreview ();
    }

    /// After one draft is applied or undone, the others' effects are worked out again against the plan as it is now.
    private void repreview () {
        if (asking != null) asking.cancel ();
        if (sheet != null && sheet.text != "") {
            sheet.mark ("Out of date");
            sheet.note = "The plan has changed since this was written. Ask again for an answer about it as it is now.";
        }
        context = current ();
        for (var c = cards.get_first_child (); c != null; c = c.get_next_sibling ()) {
            var s = c.get_data<Copilot.Suggestion> ("draft");
            var effect = c.get_data<Gtk.Label> ("effect");
            if (s == null || effect == null || s.applied) continue;
            Copilot.preview (s, window.plan, context.result.period);
            effect.label = s.effect_text ();
        }
    }

    private void stopped (string code, string message) {
        string what = asking_for;
        idle ();
        string text;
        if (code == "cancelled") text = "You stopped %s. What it had written was discarded.".printf (writer);
        else if (code == "busy") text = "Another answer is being written on this computer, in Models or another window. Wait for it to finish, or stop it, then try again.";
        else text = "%s didn't finish: %s".printf (writer, message);
        if (what == "advise" && sheet != null) {
            sheet.mark (code == "cancelled" ? "Stopped" : null);
            sheet.who_line = text;
            sheet.text = "";
        } else {
            draft_line.label = text;
        }
    }

    /// The window's plan or period may have changed. By applying a draft: nothing to do. Some other way: what's
    /// here no longer stands.
    public void plan_changed () {
        if (applying || context == null) return;
        if (!context.stale (window.plan) && context.result.period == window.result ().period) return;
        if (asking != null) asking.cancel ();
        if (sheet != null) {
            sheet.mark ("Out of date");
            sheet.note = "The plan has changed since this was written. Ask again for an answer about it as it is now.";
        }
        bool any = false;
        for (var c = cards.get_first_child (); c != null; c = c.get_next_sibling ()) {
            var s = c.get_data<Copilot.Suggestion> ("draft");
            if (s != null && !s.applied) { c.sensitive = false; any = true; }
        }
        if (any) draft_line.label = "The plan has changed since these were drafted, so they're no longer offered. Suggest changes again.";
        context = null;
    }

    public void stop () {
        if (discovering != null) discovering.cancel ();
        if (asking != null) asking.cancel ();
    }
}

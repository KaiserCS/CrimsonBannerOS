// SPDX-License-Identifier: GPL-3.0-or-later
// Explain locally: a pilot (PLAN.md 3, LOCAL-AI-PLAN.md step 3). Under "How was this calculated?", a model on this
// computer, through Models' helper (apps/models/client), explains the same figures in its own words, on the answer
// sheet. What it's given is shown before it's asked; its figures are Planner's, put in where it refers to them; an
// answer that doesn't check out is set aside for Planner's own explanation (local.vala). It reads the plan and
// changes nothing. Without Models, a model or llama.cpp, it says so and the window works as before.
using Planner;
using Planner.Ui;

public class LocalExplainPanel : Gtk.Box {
    private Plan plan;
    private Explanation e;
    private string? program;
    private Models.Request? asking = null;
    private Models.Request? discovering = null;
    private Models.Discovery? found = null;

    private Gtk.Box body;
    private Gtk.DropDown? picker = null;
    private Gtk.Button? go = null;
    private Models.AnswerSheet? sheet = null;
    private StringBuilder raw = new StringBuilder ();
    private string writer = "";
    /// Ask the first model as soon as it's found (main.vala's --explain-locally, for the pictures).
    public static bool ask_at_once = false;

    public LocalExplainPanel (Plan plan, Explanation e) {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 10);
        this.plan = plan;
        this.e = e;
        add_css_class ("panel");
        append (Crimson.kicker ("Explain locally (pilot)", true));
        body = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        append (body);
        program = Models.Helper.find ();
        if (program == null) {
            say ("Install Models to have a model on this computer put this in its own words. Planner's explanation above doesn't need it.");
            return;
        }
        say ("Looking for models on this computer…");
        var req = Models.Helper.request ("discover");
        discovering = new Models.Request (program, req, 15);
        discovering.done.connect ((ev) => { discovering = null; discovered (Models.Discovery.from_event (ev)); });
        discovering.failed.connect ((code, message) => {
            discovering = null;
            clear_body ();
            say ("Models' helper didn't answer: %s".printf (message));
        });
    }

    private void clear_body () {
        for (var c = body.get_first_child (); c != null; c = body.get_first_child ()) body.remove (c);
        picker = null; go = null; sheet = null;
    }

    private Gtk.Label say (string text) {
        var l = PlannerWindow.muted (text);
        body.append (l);
        return l;
    }

    private void discovered (Models.Discovery? d) {
        clear_body ();
        found = d;
        if (d == null || !d.can ("explain_proposal")) {
            say ("This version of Models can't explain a proposal. Update Models to try it.");
            return;
        }
        if (!Local.allowed (plan, d.isolation)) {
            say ("For now a local model only explains the example economy, unchanged. Models doesn't yet keep a model " +
                 "away from the network and the rest of your files, so a real plan's figures aren't given to one. " +
                 "Open the example from Plans to try it.");
            return;
        }
        if (!d.runtime) {
            say ("llama.cpp isn't installed. Install llama-cpp from Software, then open this again.");
            return;
        }
        if (d.models.length == 0) {
            say ("There's no model on this computer yet. Download one in Models, then open this again.");
            return;
        }

        var names = new Gtk.StringList (null);
        for (int i = 0; i < d.models.length; i++) names.append (d.models[i].name);
        picker = new Gtk.DropDown (names, null);
        picker.update_property (Gtk.AccessibleProperty.LABEL, "Model", -1);
        go = Crimson.pill ("Explain locally", true);
        go.clicked.connect (() => { if (asking != null) asking.cancel (); else ask (); });
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        row.append (picker);
        row.append (go);
        body.append (row);

        var given = new Gtk.Expander ("What the model is given");
        var list = new Gtk.Label (Local.facts_text (e));
        list.xalign = 0;
        list.selectable = true;
        list.add_css_class ("caption");
        var tabular = new Pango.AttrList ();
        tabular.insert (Pango.AttrFontFeatures.@new ("tnum 1"));
        list.attributes = tabular;
        list.margin_top = 6;
        given.child = list;
        body.append (given);
        say ("These figures by name, and nothing else: not the product's name, its unit or the councils. The model runs " +
             "on this computer and sends nothing anywhere. Where it refers to a figure, Planner puts in its own.");
        if (ask_at_once) ask ();
    }

    private void ask () {
        var m = found.models[(int) picker.selected];
        writer = m.name;
        raw.truncate ();
        if (sheet == null) {
            sheet = new Models.AnswerSheet ();
            var clear = new Gtk.Button.with_label ("Clear");
            clear.add_css_class ("flat");
            clear.clicked.connect (() => {
                if (asking != null) asking.cancel ();
                body.remove (sheet);
                sheet = null;
            });
            sheet.add_action (clear);
            body.append (sheet);
        }
        sheet.mark (null);
        sheet.text = "";
        sheet.note = "";
        sheet.who_line = "Loading %s… The first answer takes longest.".printf (writer);
        go.label = "Stop".up ();
        picker.sensitive = false;

        var req = Models.Helper.request ("explain_proposal");
        req.set_string_member ("model", m.id);
        req.set_object_member ("facts", Local.facts (e));
        asking = new Models.Request (program, req, 300);
        asking.status.connect ((text) => {
            if (text.has_prefix ("Generating")) sheet.who_line = "%s is writing on this computer…".printf (writer);
        });
        asking.delta.connect ((text) => {
            raw.append (text);
            sheet.text = Local.render (raw.str, e, false).text;
        });
        asking.done.connect ((ev) => { finished (); });
        asking.failed.connect ((code, message) => { stopped (code, message); });
    }

    private void idle () {
        asking = null;
        if (go != null) go.label = "Explain locally".up ();
        if (picker != null) picker.sensitive = true;
    }

    private void finished () {
        idle ();
        if (sheet == null) return;
        var r = Local.render (raw.str, e, true);
        string at = new DateTime.now_local ().format ("%-l:%M %p");
        if (r.ok) {
            sheet.who_line = "Written by %s on this computer at %s. The figures are Planner's; check what it says about them against the steps above.".printf (writer, at);
            sheet.text = r.text;
            sheet.note = "";
            sheet.update_property (Gtk.AccessibleProperty.DESCRIPTION, "Explanation from %s".printf (writer), -1);
        } else {
            sheet.mark ("Set aside");
            sheet.who_line = "%s's answer was set aside at %s: %s. This is Planner's own explanation.".printf (
                writer, at, string.joinv ("; ", r.problems.data));
            sheet.text = e.summary ();
            sheet.note = "";
        }
    }

    private void stopped (string code, string message) {
        idle ();
        if (sheet == null) return;
        var r = Local.render (raw.str, e, false);
        if (code == "cancelled") {
            sheet.mark ("Incomplete");
            sheet.who_line = "You stopped %s.".printf (writer);
            sheet.text = r.text == "" ? "" : r.text + "…";
            sheet.note = "What's there is unfinished and wasn't checked.";
        } else if (code == "busy") {
            sheet.who_line = "Another answer is being written on this computer, in Models or another window. Wait for it to finish, or stop it, then try again.";
            sheet.note = "";
        } else {
            sheet.mark (r.text == "" ? null : "Incomplete");
            sheet.who_line = "%s didn't finish: %s".printf (writer, message);
            sheet.text = r.text == "" ? "" : r.text + "…";
            sheet.note = r.text == "" ? "" : "What's there is unfinished and wasn't checked.";
        }
    }

    /// Closing the window, or its figures going stale, stops the model.
    public void stop () {
        if (discovering != null) discovering.cancel ();
        if (asking != null) asking.cancel ();
    }
}

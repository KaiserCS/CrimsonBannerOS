// SPDX-License-Identifier: GPL-3.0-or-later
// Explain locally (PLAN.md 3, LOCAL-AI-PLAN.md step 3), the part without GTK: what a local model is given, and what
// Planner does with what it writes. The model gets the trace's figures by step ID and three yes/no facts: never the
// product's name, its unit, the councils or the period. It is asked to refer to a figure only as {step_id}; Planner
// puts in its own rounded figure there. When the answer is finished it is checked: a reference to a figure that isn't
// one, or a number the model wrote itself, sets the answer aside, and Planner's own explanation is shown in its place.
// A reference that checks out doesn't make the sentence around it true; the window says so.
namespace Planner {

namespace Local {

    /// The facts for the helper's explain_proposal task: every step's figure (null where nobody gave it) and the flags.
    public Json.Object facts (Explanation e) {
        var o = new Json.Object ();
        for (int i = 0; i < e.steps.length; i++) {
            var s = e.steps[i];
            if (s.value == null) o.set_null_member (s.id);
            else o.set_double_member (s.id, (double) s.value);
        }
        o.set_boolean_member ("at_own_capacity", e.at_own_capacity);
        o.set_boolean_member ("plan_short_of_labour", e.plan_short_of_labour);
        o.set_boolean_member ("plan_held_by_other_capacity", e.plan_held_by_other_capacity);
        return o;
    }

    /// The facts as a person reads them, one a line, for "What the model is given".
    public string facts_text (Explanation e) {
        var b = new StringBuilder ();
        for (int i = 0; i < e.steps.length; i++) {
            var s = e.steps[i];
            string figure;
            if (s.value == null) figure = "unknown";
            else figure = "%.6g".printf ((double) s.value);
            b.append ("%s = %s\n".printf (s.id, figure));
        }
        b.append ("at_own_capacity = %s\n".printf (e.at_own_capacity ? "yes" : "no"));
        b.append ("plan_short_of_labour = %s\n".printf (e.plan_short_of_labour ? "yes" : "no"));
        b.append ("plan_held_by_other_capacity = %s".printf (e.plan_held_by_other_capacity ? "yes" : "no"));
        return b.str;
    }

    /// What the model wrote, with Planner's figures put in, and whether it can be shown as the model's explanation.
    public class Rendered : Object {
        public string text = "";
        /// Why it was set aside; empty when it checks out.
        public GenericArray<string> problems = new GenericArray<string> ();
        public int references;
        public bool ok { get { return problems.length == 0; } }
    }

    /// A reference's figure as Planner shows it, or null when it isn't one.
    public delegate string? Shown (string id);

    /// raw: the model's words so far. finished: the whole answer, so it's checked; while it's being written, an
    /// unfinished {reference at the end is held back rather than shown half-typed.
    public Rendered render (string raw, Explanation e, bool finished) {
        return render_with (raw, (id) => {
            var step = e.step (id);
            return step == null ? null : step.shown ();
        }, finished);
    }

    /// The same for any figures (the copilot's, copilot.vala): shown puts in Planner's figure for a reference.
    public Rendered render_with (string raw, Shown shown, bool finished) {
        var r = new Rendered ();
        var b = new StringBuilder ();
        bool own_number = false;
        var unknown = new GenericArray<string> ();
        int i = 0;
        while (i < raw.length) {
            int open = raw.index_of_char ('{', i);
            string before;
            if (open < 0) before = raw.substring (i);
            else before = raw.substring (i, open - i);
            for (int k = 0; k < before.length; k++) if (before[k].isdigit ()) own_number = true;
            b.append (before);
            if (open < 0) break;
            int close = raw.index_of_char ('}', open);
            if (close < 0) {
                // a reference still being written; finished, it's a stray brace
                if (finished) unknown.add (raw.substring (open));
                break;
            }
            string id = raw.substring (open + 1, close - open - 1).strip ();
            var figure = shown (id);
            if (figure == null) {
                unknown.add ("{" + id + "}");
                b.append ("[?]");
            } else {
                b.append (figure);
                r.references++;
            }
            i = close + 1;
        }
        r.text = b.str.strip ();
        if (!finished) return r;
        if (r.text == "") r.problems.add ("it wrote nothing");
        if (unknown.length > 0)
            r.problems.add ("it referred to %s, which %s".printf (string.joinv (", ", unknown.data),
                unknown.length == 1 ? "isn't one of the figures" : "aren't figures it was given"));
        if (own_number) r.problems.add ("it wrote a number of its own instead of referring to a figure");
        return r;
    }

    /// The pilot runs on the example economy only, unchanged, until Models keeps a model away from the network and
    /// unrelated files (LOCAL-AI-PLAN.md step 2): then on any plan.
    public bool allowed (Plan plan, string isolation) {
        if (isolation != "none") return true;
        return plan.to_json () == Example.small_economy ().to_json ();
    }
}

}

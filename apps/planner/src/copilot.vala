// SPDX-License-Identifier: GPL-3.0-or-later
// The copilot (LOCAL-AI-PLAN.md, "Planner's copilot"), the part without GTK. A model on this computer, through
// Models' helper, reads the period's figures for the whole plan, answers the planner's questions about them, drafts a
// note on them for the councils and drafts changes for the planner to check. It may draft changes only to the plan's own planning choices: a product's stock
// cover, and the smoothing, the normal turnover band and the correction periods. What the councils state (capacity,
// labour, what each product takes), their reports, the rules they decide by, their decisions, the ledger and the
// files Planner signs are never among them. Nothing it drafts is applied until a person applies it, one change at a
// time, after Planner has checked it and shown what it would do to the proposals.
//
// What the model is given: each product by reference (P1, P2…) with its name, unit and the period's figures, and the
// plan's settings. Never the councils' names, their reports, the ledger or anyone's name. It refers to a product as
// {P1} and a figure as {P1.stock} or {plan.smoothing}; Planner puts in its own, as for Explain locally (local.vala).
namespace Planner {

namespace Copilot {

    public const int MAX_PRODUCTS = 30;

    public string signal_word (StockSignal s) {
        switch (s) {
        case StockSignal.RAPID: return "rapid";
        case StockSignal.LOW: return "low";
        case StockSignal.NO_STOCK: return "no_stock";
        default: return "normal";
        }
    }

    private double? finite (double? v) {
        if (v == null || !((double) v).is_finite ()) return null;
        return v;
    }

    /// What the model reads, for one period, and how its references read back.
    public class Context : Object {
        public Plan plan;
        public PlanResult result;
        public Json.Object facts = new Json.Object ();
        /// The plan as it stood: anything drafted against it is stale once the plan changes.
        private string snapshot;

        public Context (Plan plan, PlanResult r) {
            this.plan = plan;
            this.result = r;
            snapshot = plan.to_json ();
            var s = plan.settings;
            var settings = new Json.Object ();
            settings.set_double_member ("smoothing", s.smoothing);
            settings.set_double_member ("turnover_band", s.turnover_band);
            settings.set_double_member ("correction_periods", s.correction_periods);
            put (settings, "labour_available", s.labour_available);
            settings.set_double_member ("labour_required", r.labour_required);
            settings.set_double_member ("labour_scale", r.labour_scale);
            facts.set_object_member ("settings", settings);
            facts.set_int_member ("councils_reporting", r.councils_reporting.length);
            facts.set_int_member ("councils_missing", r.councils_missing.length);
            var limits = new Json.Array ();
            for (int i = 0; i < r.limits.length; i++) {
                if (r.limits[i] == "labour") { limits.add_string_element ("labour"); continue; }
                for (int k = 0; k < r.products.length; k++)
                    if (r.limits[i] == r.products[k].product.name + " capacity") limits.add_string_element (ref_of (k));
            }
            facts.set_array_member ("limits", limits);
            var products = new Json.Array ();
            for (int k = 0; k < r.products.length; k++) {
                var p = r.products[k];
                var o = new Json.Object ();
                o.set_string_member ("ref", ref_of (k));
                o.set_string_member ("name", p.product.name);
                o.set_string_member ("unit", p.product.unit);
                o.set_string_member ("signal", signal_word (p.sig));
                o.set_double_member ("stock_cover", p.product.stock_cover);
                string[] keys = { "produced", "depleted", "stock", "lost", "turnover", "target_turnover",
                                  "expected_demand", "needs", "gross_output", "capacity", "proposed",
                                  "last_enacted", "change", "labour_value" };
                foreach (var key in keys) put (o, key, figure (p, key));
                products.add_object_element (o);
            }
            facts.set_array_member ("products", products);
        }

        private static void put (Json.Object o, string key, double? v) {
            var f = finite (v);
            if (f == null) o.set_null_member (key);
            else o.set_double_member (key, (double) f);
        }

        public static string ref_of (int k) { return "P%d".printf (k + 1); }

        public bool fits { get { return result.products.length > 0 && result.products.length <= MAX_PRODUCTS; } }

        /// The plan has changed since: what was answered or drafted no longer stands.
        public bool stale (Plan now) { return now != plan || now.to_json () != snapshot; }

        /// A product by its reference (P1…), or null.
        public ProductResult? product (string reference) {
            if (!reference.has_prefix ("P")) return null;
            int k = int.parse (reference.substring (1)) - 1;
            if (ref_of (k) != reference || k < 0 || k >= result.products.length) return null;
            return result.products[k];
        }

        public static double? figure (ProductResult p, string key) {
            switch (key) {
            case "produced": return p.produced;
            case "depleted": return p.depleted;
            case "stock": return p.stock;
            case "lost": return p.lost;
            case "turnover": return p.turnover;
            case "target_turnover": return p.target_turnover;
            case "expected_demand": return p.expected_demand;
            case "needs": return p.needs;
            case "gross_output": return p.gross_output;
            case "capacity": return p.capacity;
            case "proposed": return p.proposed;
            case "last_enacted": return p.last_enacted;
            case "change": return p.change;
            case "labour_value": return p.labour_value;
            case "stock_cover": return p.product.stock_cover;
            default: return null;
            }
        }

        private static bool known_figure (string key) {
            string[] keys = { "produced", "depleted", "stock", "lost", "turnover", "target_turnover", "expected_demand",
                              "needs", "gross_output", "capacity", "proposed", "last_enacted", "change", "labour_value",
                              "stock_cover" };
            foreach (var k in keys) if (k == key) return true;
            return false;
        }

        /// A reference as Planner shows it: {P1} is the product's name, {P1.stock} its figure with its unit,
        /// {plan.smoothing} a setting. null: not a reference the model was given.
        public string? shown (string id) {
            int dot = id.index_of_char ('.');
            if (dot < 0) {
                var p = product (id);
                return p == null ? null : p.product.name;
            }
            string head = id.substring (0, dot), key = id.substring (dot + 1);
            if (head == "plan") return plan_shown (key);
            var p = product (head);
            if (p == null || !known_figure (key)) return null;
            var v = finite (figure (p, key));
            if (v == null) return "not known";
            double x = (double) v;
            switch (key) {
            case "turnover":
            case "target_turnover": return Engine.fixed (x, 2);
            case "change": return Engine.signed_percent (x);
            case "stock_cover": return Engine.fmt (x) + (x == 1 ? " period" : " periods");
            case "labour_value": return Engine.fmt (x) + " h";
            default: return Engine.fmt (x) + " " + p.product.unit;
            }
        }

        private string? plan_shown (string key) {
            var s = plan.settings;
            switch (key) {
            case "smoothing": return Engine.fixed (s.smoothing, 2);
            case "turnover_band": return "±" + Engine.fmt (s.turnover_band * 100) + "%";
            case "correction_periods": return Engine.fmt (s.correction_periods) + " periods";
            case "labour_available":
                return s.labour_available == null ? "not known" : Engine.fmt ((double) s.labour_available) + " h";
            case "labour_required": return Engine.fmt (result.labour_required) + " h";
            case "labour_scale": return "× " + Engine.fixed (result.labour_scale, 3);
            case "councils_reporting": return "%d".printf (result.councils_reporting.length);
            case "councils_missing": return "%d".printf (result.councils_missing.length);
            default: return null;
            }
        }

        /// What the model is given, as a person reads it.
        public string facts_text () {
            var g = new Json.Generator ();
            g.pretty = true;
            g.indent = 2;
            var root = new Json.Node (Json.NodeType.OBJECT);
            root.set_object (facts);
            g.set_root (root);
            return g.to_data (null);
        }

        /// A product's reference written without its braces ("P4 is piling up") is still a reference, not a number.
        private string braced (string raw) {
            try {
                return new Regex ("\\{[^{}]*\\}?|\\bP[0-9]+\\b").replace_eval (raw, -1, 0, 0, (m, b) => {
                    var found = m.fetch (0);
                    b.append (product (found) != null ? "{" + found + "}" : found);
                    return false;
                });
            } catch (RegexError e) {
                return raw;
            }
        }

        /// The model's answer to a question, checked as Explain locally's is.
        public Local.Rendered render (string raw, bool finished) {
            return Local.render_with (braced (raw), (id) => shown (id), finished);
        }
    }

    // ── the conversation ──

    /// Questions answered about one context, as the helper takes them: the model's own words, its references unread,
    /// so they still name figures and never carry one.
    public class Conversation : Object {
        private GenericArray<string> questions = new GenericArray<string> ();
        private GenericArray<string> answers = new GenericArray<string> ();
        /// About what fits beside a plan: Models' helper (apps/models/helper.py) leaves out the oldest that don't.
        public const int MAX_TURNS = 6;

        public int length { get { return questions.length; } }

        public void add (string question, string answer) {
            if (question.strip () == "" || answer.strip () == "") return;
            questions.add (question);
            answers.add (answer);
            if (questions.length > MAX_TURNS) { questions.remove_index (0); answers.remove_index (0); }
        }

        public Json.Array to_array () {
            var list = new Json.Array ();
            for (int i = 0; i < questions.length; i++) {
                var o = new Json.Object ();
                o.set_string_member ("question", questions[i]);
                o.set_string_member ("answer", answers[i]);
                list.add_object_element (o);
            }
            return list;
        }
    }

    // ── the note to the councils ──

    /// A checked draft as the planner gets it to edit: what it's about before it, and how it was written after it.
    public string briefing (string body, Plan plan, int period, string writer) {
        return "%s, period %d: a note to the councils\n\n%s\n\nDrafted with %s, a model on the planner's computer. The figures are Planner's. The councils decide.\n".printf (
            plan.name, period, body.strip (), writer);
    }

    // ── drafted changes ──

    /// What a draft may change, and the values Planner takes for it.
    public class Setting {
        public string id;
        public double low;
        public double high;
        public Setting (string id, double low, double high) { this.id = id; this.low = low; this.high = high; }
    }

    public Setting? setting (string id) {
        switch (id) {
        case "stock_cover": return new Setting (id, 0.01, 12);
        case "smoothing": return new Setting (id, 0.01, 1);
        case "turnover_band": return new Setting (id, 0, 5);
        case "correction_periods": return new Setting (id, 1, 24);
        default: return null;
        }
    }

    /// How one change would move a product's proposal.
    public class Effect : Object {
        public string product;
        public string unit;
        public double before;
        public double after;
    }

    public class Suggestion : Object {
        /// "" for one of the plan's settings.
        public string product_id = "";
        public string product_name = "";
        public string setting = "";
        public double from;
        public double to;
        /// Why, in the model's words, Planner's figures put in.
        public string why = "";
        public GenericArray<Effect> effects = new GenericArray<Effect> ();
        public bool applied;

        public double value_in (Plan plan) {
            switch (setting) {
            case "smoothing": return plan.settings.smoothing;
            case "turnover_band": return plan.settings.turnover_band;
            case "correction_periods": return plan.settings.correction_periods;
            default:
                var p = plan.product (product_id);
                return p == null ? double.NAN : p.stock_cover;
            }
        }

        public void set_in (Plan plan, double v) {
            switch (setting) {
            case "smoothing": plan.settings.smoothing = v; break;
            case "turnover_band": plan.settings.turnover_band = v; break;
            case "correction_periods": plan.settings.correction_periods = v; break;
            default:
                var p = plan.product (product_id);
                if (p != null) p.stock_cover = v;
                break;
            }
        }

        /// The change, in the plan the window has open. false: the plan no longer has what it changes, or the value
        /// is no longer the one it was drafted from.
        public bool apply (Plan plan) {
            if (applied || !same (value_in (plan), from)) return false;
            set_in (plan, to);
            applied = true;
            return true;
        }

        public bool undo (Plan plan) {
            if (!applied || !same (value_in (plan), to)) return false;
            set_in (plan, from);
            applied = false;
            return true;
        }

        public string title () {
            bool up = to > from;
            switch (setting) {
            case "smoothing": return up ? "Let new figures count for more" : "Let new figures count for less";
            case "turnover_band": return up ? "Widen the normal turnover band" : "Narrow the normal turnover band";
            case "correction_periods": return up ? "Make up stock gaps more slowly" : "Make up stock gaps more quickly";
            default: return (up ? "Hold more %s in stock" : "Hold less %s in stock").printf (product_name);
            }
        }

        public string change_text () {
            switch (setting) {
            case "smoothing": return "Smoothing: %s → %s".printf (Engine.fixed (from, 2), Engine.fixed (to, 2));
            case "turnover_band":
                return "Normal turnover band: ±%s%% → ±%s%%".printf (Engine.fmt (from * 100), Engine.fmt (to * 100));
            case "correction_periods":
                return "Stock gaps made up over %s → %s periods".printf (Engine.fmt (from), Engine.fmt (to));
            default:
                return "%s's stock cover: %s → %s periods of demand".printf (product_name, Engine.fmt (from), Engine.fmt (to));
            }
        }

        /// The proposals it moves, as "Grain: 52 → 61 tonnes", or that it moves none.
        public string effect_text () {
            if (effects.length == 0) return "It doesn't change any proposal this period.";
            var parts = new GenericArray<string> ();
            for (int i = 0; i < effects.length; i++) {
                var e = effects[i];
                parts.add ("%s %s → %s %s".printf (e.product, Engine.fmt (e.before), Engine.fmt (e.after), e.unit));
            }
            return "Proposals this period: " + string.joinv ("; ", parts.data) + ".";
        }
    }

    private bool same (double a, double b) { return Math.fabs (a - b) <= 1e-9 * double.max (1, Math.fabs (b)); }

    /// What came back: the changes that check out, and why the others were set aside.
    public class Drafts : Object {
        public GenericArray<Suggestion> changes = new GenericArray<Suggestion> ();
        public GenericArray<string> set_aside = new GenericArray<string> ();
    }

    /// The model's draft, checked against the plan it was drafted for: each change must be one the copilot may draft,
    /// for a product the model was given, to a value Planner takes, different from what's there, given once, with a
    /// reason that refers only to figures it was given. Each one that checks out is previewed.
    public Drafts parse (string raw, Context c) {
        var d = new Drafts ();
        Json.Array? list = null;
        try {
            var parser = new Json.Parser ();
            parser.load_from_data (raw);
            var root = parser.get_root ();
            if (root != null && root.get_node_type () == Json.NodeType.OBJECT)
                list = J.arr (root.get_object (), "suggestions");
        } catch (Error e) {
            list = null;
        }
        if (list == null) {
            d.set_aside.add ("What it wrote wasn't the list of changes Planner asked for.");
            return d;
        }
        var seen = new GenericArray<string> ();
        for (uint i = 0; i < list.get_length (); i++) {
            var node = list.get_element (i);
            if (node.get_node_type () != Json.NodeType.OBJECT) { d.set_aside.add ("A change wasn't written as one."); continue; }
            var o = node.get_object ();
            string reference = J.s (o, "product"), id = J.s (o, "setting");
            double? to = J.dn (o, "to");
            var s = setting (id);
            string what = id == "" ? "a change" : "a change to " + id.replace ("_", " ");
            if (s == null) { d.set_aside.add ("It suggested changing %s, which the copilot may not change.".printf (id == "" ? "something unnamed" : id)); continue; }
            ProductResult? p = null;
            if (id == "stock_cover") {
                p = c.product (reference);
                if (p == null) { d.set_aside.add ("It suggested %s for a product it wasn't given.".printf (what)); continue; }
                what = "a change to %s's stock cover".printf (p.product.name);
            } else if (reference != "") {
                d.set_aside.add ("It suggested %s for one product, but that setting is the whole plan's.".printf (what));
                continue;
            }
            var key = reference + "/" + id;
            bool twice = false;
            for (int k = 0; k < seen.length; k++) if (seen[k] == key) twice = true;
            if (twice) { d.set_aside.add ("It suggested %s twice; the first is kept.".printf (what)); continue; }
            seen.add (key);
            if (to == null || !((double) to).is_finite () || (double) to < s.low || (double) to > s.high) {
                d.set_aside.add ("It suggested %s outside what Planner takes (%s to %s).".printf (what, Engine.fmt (s.low), Engine.fmt (s.high)));
                continue;
            }
            var change = new Suggestion ();
            change.setting = id;
            change.to = (double) to;
            if (p != null) { change.product_id = p.product.id; change.product_name = p.product.name; }
            change.from = change.value_in (c.plan);
            if (same (change.from, change.to)) { d.set_aside.add ("It suggested %s to what it already is.".printf (what)); continue; }
            var why = c.render (J.s (o, "why"), true);
            if (!why.ok) {
                d.set_aside.add ("It suggested %s, set aside because in its reason %s.".printf (what, string.joinv ("; ", why.problems.data)));
                continue;
            }
            change.why = why.text;
            preview (change, c.plan, c.result.period);
            d.changes.add (change);
        }
        return d;
    }

    /// What the change would do to the period's proposals, worked out on a copy of the plan.
    public void preview (Suggestion s, Plan plan, int period) {
        s.effects = new GenericArray<Effect> ();
        Plan copy;
        try { copy = Plan.from_json (plan.to_json ()); } catch (Error e) { return; }
        var before = Engine.run (plan, period);
        s.set_in (copy, s.to);
        var after = Engine.run (copy, period);
        for (int i = 0; i < before.products.length && i < after.products.length; i++) {
            var b = before.products[i];
            var a = after.products[i];
            if (same (b.proposed, a.proposed)) continue;
            var e = new Effect ();
            e.product = b.product.name;
            e.unit = b.product.unit;
            e.before = b.proposed;
            e.after = a.proposed;
            s.effects.add (e);
        }
    }
}

}

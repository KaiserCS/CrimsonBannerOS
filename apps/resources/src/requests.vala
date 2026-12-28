// SPDX-License-Identifier: GPL-3.0-or-later
// Requests (RESOURCES-PLAN.md, step 5): asking the council's Council for more of something. Resources doesn't decide a
// request: it signs it (apps/exchange/records.vala) for Council to take in as a motion, decided under the council's
// adopted rules, and records the signed decision that comes back, matched to the exact request. An agreement
// authorises the delivery; only the receipts recorded against the request (`received` movements whose purpose is its
// number) change stock, and what's still to come is worked out from them, never kept as a figure of its own. No GTK.
namespace Resources {

public class Request : Object {
    /// R-2026-001, numbered by year as Council numbers proposals.
    public string number = "";
    /// The day it was asked.
    public string date = "";
    public string item = "";
    public double quantity;
    /// The day it's needed by, or "".
    public string needed_by = "";
    /// The workplace it's for (a place's id), or "".
    public string workplace = "";
    /// Why, in words: it goes to Council as written.
    public string reason = "";
    /// "asked" (not sent yet), "sent", "agreed", "refused" or "withdrawn"; "met" is worked out from the receipts.
    public string state = "asked";
    /// The signed request's reference (SHA-256), once sent, and when it was signed.
    public string reference = "";
    public string sent_on = "";
    /// Period on the signed record, including 0 for no calendar. Older files didn't keep it separately.
    public int sent_period = -1;
    /// Council's decision: its record's reference, the key that signed it, the motion and decision numbers, the
    /// amount agreed (as amended), how it was decided, and the day.
    public string decision = "";
    public string signer = "";
    public string motion = "";
    public string decision_id = "";
    public double agreed;
    public string how = "";
    public string decided_on = "";
    /// What Planner was first told of it in a needs file (period.vala): the amount and the period it's due. Fixed
    /// from then on, as Planner holds a request to its first terms; 0 until a closing sends it.
    public double planner_amount;
    public int planner_due;

    public void write (Json.Builder b) {
        b.begin_object ();
        J.put (b, "number", number); J.put (b, "date", date); J.put (b, "item", item); J.putd (b, "quantity", quantity);
        J.put (b, "needed-by", needed_by); J.put (b, "workplace", workplace); J.put (b, "reason", reason); J.put (b, "state", state);
        J.put (b, "reference", reference); J.put (b, "sent-on", sent_on); J.put (b, "decision", decision); J.put (b, "signer", signer);
        if (sent_period >= 0) J.puti (b, "sent-period", sent_period);
        J.put (b, "motion", motion); J.put (b, "decision-id", decision_id); J.putd (b, "agreed", agreed); J.put (b, "how", how);
        J.put (b, "decided-on", decided_on);
        if (planner_due > 0) { J.putd (b, "planner-amount", planner_amount); J.puti (b, "planner-due", planner_due); }
        b.end_object ();
    }

    public static Request read (Json.Object o) {
        var r = new Request ();
        r.number = J.s (o, "number"); r.date = J.s (o, "date"); r.item = J.s (o, "item"); r.quantity = J.d (o, "quantity");
        r.needed_by = J.s (o, "needed-by"); r.workplace = J.s (o, "workplace"); r.reason = J.s (o, "reason");
        var st = J.s (o, "state", "asked");
        r.state = st in new string[] { "asked", "sent", "agreed", "refused", "withdrawn" } ? st : "asked";
        r.reference = J.s (o, "reference"); r.sent_on = J.s (o, "sent-on"); r.decision = J.s (o, "decision"); r.signer = J.s (o, "signer");
        r.sent_period = J.i (o, "sent-period", -1);
        r.motion = J.s (o, "motion"); r.decision_id = J.s (o, "decision-id"); r.agreed = J.d (o, "agreed"); r.how = J.s (o, "how");
        r.decided_on = J.s (o, "decided-on");
        r.planner_amount = J.d (o, "planner-amount"); r.planner_due = J.i (o, "planner-due");
        return r;
    }
}

public Request? find_request (Store s, string number) {
    for (int i = 0; i < s.requests.length; i++) if (s.requests[i].number == number) return s.requests[i];
    return null;
}

/// The next number for a request asked on `date`: R-2026-001, R-2026-002…
public string next_request_number (Store s, string date) {
    var year = date.substring (0, 4);
    int n = 0;
    for (int i = 0; i < s.requests.length; i++) if (s.requests[i].number.has_prefix ("R-%s-".printf (year))) n++;
    return "R-%s-%03d".printf (year, n + 1);
}

/// Asks for more of something. Nothing is sent: send_request's record is signed and sent by the window.
public Request ask_for (Store s, string item_id, double quantity, string needed_by, string workplace, string reason,
                        string date = today ()) throws StoreError {
    var it = s.item (item_id);
    if (it == null) throw new StoreError.REFUSED ("Choose what's asked for.");
    if (!(quantity > 0) || !quantity.is_finite ()) throw new StoreError.REFUSED ("Say how much is asked for, more than nothing.");
    if (!is_date (date)) throw new StoreError.REFUSED ("Give the date as 2026-12-15.");
    if (needed_by.length > 0 && (!is_date (needed_by) || needed_by < date))
        throw new StoreError.REFUSED ("Give the day it's needed by as 2027-01-15, on or after the day it's asked.");
    if (workplace.length > 0 && s.place (workplace) == null) throw new StoreError.REFUSED ("That workplace isn't in this file.");
    var why = reason.strip ();
    if (why.length == 0) throw new StoreError.REFUSED ("Say why it's needed: Council decides on the reason given.");
    if (why.length > 400 || why.contains ("\n")) throw new StoreError.REFUSED ("Keep the reason to a line or two, on one line.");
    var r = new Request ();
    r.number = next_request_number (s, date);
    r.date = date; r.item = it.id; r.quantity = quantity; r.needed_by = needed_by; r.workplace = workplace; r.reason = why;
    s.requests.add (r);
    return r;
}

/// The signed record a request goes to Council as (before signing). The same request gives the same record, so a
/// lost file can be signed and sent again.
public Exchange.Request request_record (Store s, Request r) throws Error {
    if (r.state != "asked" && r.state != "sent")
        throw new StoreError.REFUSED ("%s has been %s: it isn't sent again. Ask again with a new request.".printf (r.number, r.state));
    var it = s.item (r.item);
    if (it == null) throw new StoreError.REFUSED ("%s's item isn't in this file any more.".printf (r.number));
    var x = new Exchange.Request ();
    x.council = s.council; x.number = r.number; x.period = r.sent_period >= 0 ? r.sent_period : s.period_of (r.date);
    x.item = it.id; x.name = it.name; x.unit = it.unit;
    x.quantity = r.quantity; x.needed_by = r.needed_by; x.for_whom = r.workplace.length > 0 ? s.place_name (r.workplace) : "";
    x.reason = r.reason; x.product = it.product; x.date = r.date;
    x.body ();
    return x;
}

/// A request's signed record was saved to go to Council.
public void request_sent (Store s, Request r, Exchange.Request x, string date = today ()) throws Error {
    var reference = x.reference ();
    if (r.reference.length > 0 && r.reference != reference) throw new StoreError.REFUSED ("That isn't %s's record.".printf (r.number));
    r.reference = reference;
    r.sent_period = x.period;
    if (r.state == "asked") { r.state = "sent"; r.sent_on = date; }
}

/// A request not sent yet can be withdrawn here; once Council has it, Council withdraws it and says so.
public void withdraw_request (Store s, Request r) throws StoreError {
    if (r.state != "asked")
        throw new StoreError.REFUSED ("%s is with Council: withdrawing it is Council's, and its decision comes back here.".printf (r.number));
    r.state = "withdrawn";
}

/// Takes in Council's signed decision on a request, given the key that signed it (Exchange.Decision.verify's
/// signer). Refused, in words, unless it's for this council, answers a request sent from here exactly as it was sent,
/// is signed by one of the council's keys (when any are set), and is new. A later decision replaces an earlier one only
/// when it names it. Nothing is received: only receipts recorded against the request change stock.
public Request take_request_decision (Store s, Exchange.Decision d, string signer) throws Error {
    if (d.answers != Exchange.Decision.RESOURCES) throw new StoreError.REFUSED ("This decision answers a Planner proposal: take it in in Planner.");
    if (d.recipient != s.council) throw new StoreError.REFUSED ("This decision is for %s, not %s.".printf (d.recipient, s.council));
    if (signer == "" || (d.signer != "" && (d.signer != signer || !d.verified ())))
        throw new StoreError.REFUSED ("Check the decision's signature first.");
    if (s.council_keys.length > 0 && !Exchange.Signed.trusted (signer, s.council_keys))
        throw new StoreError.REFUSED ("It's signed by %s, which isn't one of the council's keys (Requests).".printf (Exchange.Signed.spaced (signer)));
    Request? r = null;
    for (int i = 0; i < s.requests.length; i++) if (s.requests[i].reference == d.proposal && d.proposal.length > 0) r = s.requests[i];
    if (r == null) throw new StoreError.REFUSED ("It answers a request this file has no record of sending (%s, %s).".printf (d.motion, d.name));
    if (d.period != (r.sent_period >= 0 ? r.sent_period : s.period_of (r.date)))
        throw new StoreError.REFUSED ("The decision's period doesn't match %s. Check the signed request with Council.".printf (r.number));
    if (d.item != r.item || Math.fabs (d.proposed - r.quantity) > 1e-9)
        throw new StoreError.REFUSED ("The decision's item or amount asked for doesn't match %s.".printf (r.number));
    var it = s.item (r.item);
    if (it == null || d.unit != it.unit)
        throw new StoreError.REFUSED ("The decision's unit doesn't match the item on %s. Check the request with Council.".printf (r.number));
    var reference = d.reference ();
    if (r.decision == reference) throw new StoreError.REFUSED ("This decision on %s was already taken in.".printf (r.number));
    if (r.decision.length > 0 && d.supersedes != r.decision)
        throw new StoreError.REFUSED ("%s already has Council's decision, and this one doesn't say it replaces it. Ask Council which stands.".printf (r.number));
    if (r.decision.length == 0 && d.supersedes.length > 0)
        throw new StoreError.REFUSED ("This decision replaces one this file hasn't taken in. Take in the earlier one first.");
    r.decision = reference; r.signer = signer; r.motion = d.motion; r.decision_id = d.decision_id; r.how = d.how; r.decided_on = d.date;
    r.agreed = d.outcome == "adopted" ? d.amount : 0;
    r.state = d.outcome == "adopted" ? "agreed" : d.outcome == "rejected" ? "refused" : "withdrawn";
    return r;
}

/// What's come in against a request: its receipts, less any put right.
public double received_for (Store s, Request r) {
    double sum = 0;
    for (int i = 0; i < s.movements.length; i++) {
        var m = s.movements[i];
        if (m.kind == "received" && m.item == r.item && m.purpose == r.number) sum += m.sign () * m.quantity;
    }
    return sum;
}

/// What's come in against a request by the end of a day (receipts dated on or before it, less any put right).
public double received_by (Store s, Request r, string end) {
    double sum = 0;
    for (int i = 0; i < s.movements.length; i++) {
        var m = s.movements[i];
        if (m.kind == "received" && m.item == r.item && m.purpose == r.number && m.date <= end) sum += m.sign () * m.quantity;
    }
    return sum;
}

/// What's still to come of an agreed request; 0 otherwise.
public double outstanding (Store s, Request r) {
    if (r.state != "agreed") return 0;
    return double.max (0, r.agreed - received_for (s, r));
}

/// The request's state, with "met" once everything agreed has come in.
public string request_state (Store s, Request r) {
    if (r.state == "agreed" && received_for (s, r) >= r.agreed - 1e-9) return "met";
    return r.state;
}

/// Agreed requests still waiting for some of what was agreed: what a receipt can be recorded against.
public GenericArray<Request> requests_to_receive (Store s) {
    var list = new GenericArray<Request> ();
    for (int i = 0; i < s.requests.length; i++) if (outstanding (s, s.requests[i]) > 0) list.add (s.requests[i]);
    return list;
}

/// "Asked", "With Council since 3 Dec", "Agreed: 20 of 30 units in", in words, for the list.
public string request_words (Store s, Request r, string now = today ()) {
    var it = s.item (r.item);
    string unit = it != null ? it.unit : "";
    switch (request_state (s, r)) {
    case "asked": return "Not sent to Council yet";
    case "sent": return "With Council since %s".printf (day_text (r.sent_on, now));
    case "agreed":
        string agreed = "Agreed";
        if (r.agreed != r.quantity) agreed = "Agreed %s %s (of %s asked)".printf (quantity_text (r.agreed), unit, quantity_text (r.quantity));
        return "%s: %s %s still to come".printf (agreed, quantity_text (outstanding (s, r)), unit);
    case "met": return "Met: %s %s came in".printf (quantity_text (received_for (s, r)), unit);
    case "refused": return "Refused by Council (%s)".printf (r.motion);
    default:
        if (r.motion.length > 0) return "Withdrawn (%s)".printf (r.motion);
        return "Withdrawn before it was sent";
    }
}

}

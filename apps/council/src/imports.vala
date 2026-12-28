// SPDX-License-Identifier: GPL-3.0-or-later
// A verified source can be considered by the organisation. Verification confers no voting or decision authority.
namespace Council {

public async string scenario_evidence (string data, MotionSource? source = null) throws Error {
    int split = data.index_of (Exchange.Signed.ARMOR);
    if (!data.has_prefix ("Planner scenario v1\n") || split <= 0 || split > 65536 || !data.validate ())
        throw new IOError.INVALID_DATA ("Choose a signed Planner scenario.");
    string body = data.substring (0, split);
    string signer = yield Exchange.Signed.verify (body, data.substring (split));
    if (source != null && (source.kind != Exchange.Decision.PLANNER || source.signer != signer ||
        !body.contains ("\nProposal " + source.reference + "\n")))
        throw new IOError.INVALID_DATA ("The comparison must identify this exact proposal and its signing key.");
    return "Advisory comparison · check the signing key with the sender before relying on these figures.\nKey %s\nSource %s\n%s".printf (
        Exchange.Signed.spaced (signer), Exchange.sha256 (data), body);
}

public class ImportPreview : Exchange.ImportReview {
    private Organization target;
    private Organization candidate;
    public string motion { get; private set; default = ""; }

    private ImportPreview (Organization org, string file, string text, string signer) throws Error {
        base (org.to_json (), file, text, signer);
        target = org;
        candidate = Organization.from_json (org.to_json ());
        candidate.path = org.path;
        version = 1;
    }

    public static async ImportPreview read (Organization org, string file, string text) throws Error {
        if (text.length > 65536 || !text.validate ())
            throw new IOError.INVALID_DATA ("Choose a UTF-8 signed file up to 64 KiB.");
        Exchange.Quota? quota = null;
        Exchange.Request? request = null;
        if (text.has_prefix (Exchange.Request.HEADER + "\n")) request = yield Exchange.Request.verify (text);
        else quota = yield Exchange.Quota.verify (text);
        var preview = new ImportPreview (org, file, text, quota != null ? quota.signer : request.signer);
        preview.kind = quota != null ? "Planner quota" : "Resources request";
        preview.details.append_printf ("For consideration by %s\n\n", org.name);
        if (quota != null) {
            preview.details.append (quota.resolution () + "\nLedger   " + quota.ledger);
            preview.details.append ("\n\nThis version supplies no previous target, production requirements, alternatives or explanation.");
        } else {
            preview.details.append (request.resolution () + "\nItem ID   " + request.item + "\nRequested   " + request.date);
            if (request.period == 0) preview.details.append ("\nNo calendar period was supplied.");
            if (request.product != "") preview.details.append ("\nPlanner product   " + request.product);
        }
        try {
            Proposal p;
            if (quota != null) p = preview.candidate.submit_quota (quota);
            else p = preview.candidate.submit_request (request);
            p.source.signed_record = text;
            preview.motion = p.id;
            preview.compare (p.source);
            // A related local motion is not a signed supersession. Keep a separate receipt for each proposal.
            preview.record (preview.candidate.imports, p.source.issuer, p.source.period, p.id, p.source.reference);
        } catch (IOError.EXISTS e) {
            preview.duplicates++;
            preview.details.append ("\n\n" + e.message);
        } catch (Error e) { preview.reject (e.message); }
        return preview;
    }

    private void compare (MotionSource incoming) {
        bool familiar = false;
        int latest = 0;
        var related = new StringBuilder ();
        foreach (var p in target.proposals) {
            var s = p.source;
            if (s == null || s.kind != incoming.kind || s.issuer != incoming.issuer) continue;
            if (s.signer == incoming.signer) familiar = true;
            if (incoming.kind == Exchange.Decision.PLANNER) {
                if (s.item != incoming.item) continue;
                latest = int.max (latest, s.period);
                if (s.period != incoming.period) continue;
            } else if (s.number != incoming.number) continue;
            related.append_printf ("%s   ·   %s   ·   period %d   ·   %s %s %s\n", p.id, p.status,
                s.period, s.name, s.amount.to_string (), s.unit);
            if (s.signer != incoming.signer) related.append ("    A different key signed that motion.\n");
            if (s.period != incoming.period || s.item != incoming.item || s.unit != incoming.unit)
                related.append ("    Check the different period, item or unit with the sender.\n");
        }
        if (latest > incoming.period) {
            obsolete++;
            details.append_printf ("\n\nA proposal for this product in period %d is already here. Check that this earlier period is still needed.", latest);
        }
        if (related.len > 0) {
            details.append ("\n\nRELATED MOTIONS\n" + related.str);
            details.append ("The signed file gives no revision order. Check which proposal stands with the sender. Submission creates a separate motion.");
        }
        details.append ("\n\nReference   " + incoming.reference + "\n");
        if (!familiar) details.append ("No earlier motion from this sender in this file used this key. ");
        details.append ("Compare the full fingerprint with the sender through a separate trusted channel. Submission leaves the decision open.");
    }

    public Organization accept (Organization active, bool persist = false) throws Error {
        if (active != target || active.path != candidate.path)
            throw new IOError.BUSY ("The organisation changed. Review this file again.");
        check_current (active.to_json (), persist ? active.path : null);
        candidate.working = active.working.copy ();
        if (persist) candidate.save ();
        finish ();
        return candidate;
    }
}

/// Check the retained bytes again, including their agreement with the motion's saved source, before displaying them.
public async string checked_original (MotionSource source) throws Error {
    if (source.signed_record == "" || source.signed_record.length > 65536)
        throw new IOError.INVALID_DATA ("The original signed record is unavailable.");
    bool matches;
    if (source.kind == Exchange.Decision.PLANNER) {
        var q = yield Exchange.Quota.verify (source.signed_record);
        matches = q.reference () == source.reference && q.signer == source.signer && q.plan == source.issuer &&
            q.period == source.period && q.product == source.item && q.name == source.name && q.unit == source.unit && q.amount == source.amount;
    } else {
        var r = yield Exchange.Request.verify (source.signed_record);
        matches = source.kind == Exchange.Decision.RESOURCES && r.reference () == source.reference && r.signer == source.signer &&
            r.council == source.issuer && r.number == source.number && r.period == source.period && r.item == source.item &&
            r.name == source.name && r.unit == source.unit && r.quantity == source.amount;
    }
    if (!matches) throw new IOError.INVALID_DATA ("The signed original no longer matches the source recorded on this motion.");
    return source.signed_record;
}

}

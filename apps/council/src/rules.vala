// SPDX-License-Identifier: GPL-3.0-or-later
// Counting a vote under an organisation's adopted rules: quorum, the threshold, abstentions, ties. Nothing here is a
// rule of Council's own: every choice comes from the Ruleset, and where the rules say nothing, nothing is assumed
// (a tie fails unless the rules adopt another way).
namespace Council {

namespace Rules {

    /// How many eligible members must be present (in person, or by proxy where the rules allow).
    public int quorum_needed (Ruleset r, int electorate) {
        if (r.quorum_kind == "none") return 0;
        if (r.quorum_kind == "count") return r.quorum_count.clamp (0, int.MAX);
        return (int) Math.ceil (r.quorum_fraction * electorate - 1e-9);
    }

    /// Who may vote under the rules: active members, and of them those granted the vote (unless the rules give it
    /// to every active member).
    public GenericArray<string> electorate (Ruleset r, GenericArray<Member> members) {
        var ids = new GenericArray<string> ();
        for (int i = 0; i < members.length; i++) {
            var m = members[i];
            if (!m.active) continue;
            if (r.eligibility == "with-vote" && !m.can_vote) continue;
            ids.add (m.id);
        }
        return ids;
    }

    /// The result of a vote. A vote without quorum decides nothing; a tie fails unless the rules adopted a casting
    /// vote (decided once the chair gives it) or a second vote.
    public Outcome count (Ruleset r, int electorate, int present, int f, int a, int ab, string casting = "") {
        var o = new Outcome ();
        o.electorate = electorate;
        o.present = present;
        o.votes_for = f;
        o.against = a;
        o.abstain = ab;
        o.quorum_needed = quorum_needed (r, electorate);
        o.quorum = present >= o.quorum_needed && (r.quorum_kind == "none" || present > 0);
        if (!o.quorum) {
            o.result = "no-quorum";
            o.binding = false;
            o.explanation = "No quorum: %d of %d eligible members were present, and %d were needed. Nothing was decided.".printf (present, electorate, o.quorum_needed);
            return o;
        }
        int counted = r.abstentions_count ? f + a + ab : f + a;
        bool tie = false;
        bool pass = false;
        switch (r.threshold) {
        case "absolute":
            o.denominator = electorate;
            o.needed = electorate / 2 + 1;
            pass = f >= o.needed;
            tie = electorate > 0 && f * 2 == electorate;
            break;
        case "super":
            o.denominator = counted;
            o.needed = (int) Math.ceil (r.super_fraction * counted - 1e-9);
            if (o.needed < 1) o.needed = 1;
            pass = counted > 0 && f >= o.needed;
            break;
        default:
            o.denominator = counted;
            o.needed = counted / 2 + 1;
            // more for than against; with abstentions counted, more than half of all the votes
            pass = r.abstentions_count ? f * 2 > counted : f > a;
            tie = f == a && (f + a) > 0 && !pass;
            break;
        }
        o.binding = true;
        if (pass) {
            o.result = "adopted";
        } else if (tie) {
            switch (r.tie) {
            case "casting":
                if (casting == "for" || casting == "against") {
                    o.result = casting == "for" ? "adopted" : "rejected";
                    o.explanation = "A tie, decided by the chair's casting vote %s, as the rules provide.".printf (casting);
                } else {
                    o.result = "tie-casting";
                    o.binding = false;
                    o.explanation = "A tie: under the rules, the chair's casting vote decides it.";
                }
                return finish (o, r);
            case "revote":
                o.result = "tie-revote";
                o.binding = false;
                o.explanation = "A tie: under the rules, the motion is voted on again.";
                return o;
            default:
                o.result = "tie-fails";
                o.explanation = "A tie: the motion fails.";
                return o;
            }
        } else {
            o.result = "rejected";
        }
        return finish (o, r);
    }

    private Outcome finish (Outcome o, Ruleset r) {
        if (o.explanation.length > 0) return o;
        string basis = r.threshold == "absolute" ? "of the electorate of %d".printf (o.electorate)
            : r.abstentions_count ? "of %d votes, abstentions included".printf (o.denominator)
            : "of %d votes for and against".printf (o.denominator);
        string rule = r.threshold == "simple" ? (r.abstentions_count ? "more than half" : "more for than against")
            : r.threshold == "absolute" ? "more than half"
            : percent (r.super_fraction);
        o.explanation = "%s: %d for, %d against, %d abstaining; %s %s was needed (%d).".printf (
            o.result == "adopted" ? "Adopted" : "Rejected", o.votes_for, o.against, o.abstain, rule, basis, o.needed);
        return o;
    }

    /// Plain words for an outcome's result.
    public string said (string result) {
        switch (result) {
        case "adopted": return "Adopted";
        case "rejected": return "Rejected";
        case "tie-fails": return "Tied, so it fails";
        case "tie-casting": return "Tied: waiting for the chair's casting vote";
        case "tie-revote": return "Tied: to be voted again";
        case "no-quorum": return "No quorum: nothing decided";
        default: return result;
        }
    }
}

}

// SPDX-License-Identifier: GPL-3.0-or-later
// An example organisation to try Council with: a tenants' association (made up) with voting rules it adopted, one
// meeting held and minuted, and a second under way with an amendment waiting and a proposal not yet on its agenda. Every step goes through the same
// actions as the window, so its audit history holds.
namespace Council {

public Organization example () {
    var org = new Organization ("Riverside Tenants' Association (example)");
    org.recorder = "Ben Carter";
    string[] names = { "Amina Yusuf", "Ben Carter", "Chen Wei", "Dolores Ruiz", "Emeka Obi" };
    foreach (var n in names) org.add_member (n, "active", true);
    org.add_member ("Gus Novak", "active", false).note = "Joined this year; voting from next year, as the rules set out";
    org.add_member ("Fatima Haddad", "pending", false);

    var r = new Ruleset ();
    r.mode = "voting";
    r.officers = "The chair and the secretary are elected at the annual meeting";
    r.eligibility = "with-vote";
    r.quorum_kind = "fraction";
    r.quorum_fraction = 0.5;
    r.threshold = "simple";
    r.secret_allowed = true;
    r.proxies_allowed = false;
    r.tie = "fails";
    org.adopt (r, "by the founding meeting, two thirds in favour");

    try {
        var m1 = org.new_meeting ("Monthly meeting", "2026-10-27");
        org.open_meeting (m1, "Amina Yusuf", "Ben Carter");
        for (int i = 0; i < 5; i++) org.set_attendance (m1, org.members[i].id, true);
        var p1 = org.propose ("A repair fund", "Dolores Ruiz",
            "The association keeps a repair fund of 300 a month from dues, for repairs the landlord delays.",
            "Three repairs waited more than two months this year.");
        var it1 = new AgendaItem ();
        it1.title = "The repair fund";
        it1.proposal_id = p1.id;
        it1.discussion = "Agreed the fund is for tenants' own urgent repairs, with receipts kept.";
        m1.agenda.add (it1);
        var v1 = org.start_vote (m1, p1.id, "open");
        for (int i = 0; i < 4; i++) org.cast (v1, org.members[i].id, "for");
        org.cast (v1, org.members[4].id, "against");
        org.close_vote (v1);
        org.assign (m1, "Open the fund's account", "Chen Wei", "2026-11-15", p1.decision_id);
        org.close_meeting (m1);

        var m2 = org.new_meeting ("Monthly meeting", "2026-11-24");
        org.open_meeting (m2, "Amina Yusuf", "Ben Carter");
        for (int i = 0; i < 5; i++) if (i != 3) org.set_attendance (m2, org.members[i].id, true);
        org.set_attendance (m2, org.members[5].id, true);
        m2.guests.add ("A housing organiser from the next street");
        org.previous_minutes (m2, "approved");
        var p2 = org.propose ("Heating complaints", "Emeka Obi",
            "The association sends the landlord a joint letter on the heating, signed by every flat that will.",
            "Eleven flats reported no heating for a week or more.");
        org.amend (p2, "Chen Wei",
            "The association sends the landlord a joint letter on the heating, signed by every flat that will, and asks the council's housing office to inspect.",
            "The landlord has ignored letters before");
        var it2 = new AgendaItem ();
        it2.title = "Heating";
        it2.background = "Eleven of the forty flats had no heating for a week or more in November.";
        it2.proposal_id = p2.id;
        m2.agenda.add (it2);
        var it3 = new AgendaItem ();
        it3.title = "The garden";
        it3.discussion = "Volunteers for the spring planting: to be asked at the door.";
        m2.agenda.add (it3);
        // submitted for a later item: nothing on the agenda takes it up yet
        org.propose ("A shared tool store", "Dolores Ruiz",
            "The association keeps a store of shared tools in the ground-floor room, open on Saturdays from 10:00 to 12:00, with a book for what's borrowed.",
            "Most flats own the same few tools and use them twice a year. The room has stood empty since March.");
        org.assign (m2, "Ask for volunteers for the garden", "Gus Novak", "2026-12-10");
    } catch (Error e) {
        critical ("council: the example: %s", e.message);
    }
    return org;
}

}

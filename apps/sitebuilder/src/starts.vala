// SPDX-License-Identifier: GPL-3.0-or-later
// What a new site can start with, and the made-up one for --example: the homepage template's branch, made of parts.
namespace SiteBuilder {

public class Starts : Object {
    /// name, what it has
    public const string[,] LIST = {
        { "Homepage for a branch or committee", "Next meeting, notices, dates, decisions, papers, who to ask and other sites" },
        { "Bulletin", "A picture, a few articles, and a page about it" },
        { "Empty page", "Add the parts yourself" }
    };

    /// A new site. Its parts are empty and say what goes in them, so nothing made up can be published by mistake.
    public static Site make (string name, int start) {
        var s = new Site (name);
        var p = s.pages[0];
        if (start == 0) {
            p.parts.add (Part.fresh ("event"));
            foreach (var k in new string[] { "notices", "decisions" }) p.parts.add (side (k, "left"));
            foreach (var k in new string[] { "dates", "papers" }) p.parts.add (side (k, "right"));
            foreach (var k in new string[] { "ask", "sites" }) p.parts.add (Part.fresh (k));
        } else if (start == 1) {
            foreach (var k in new string[] { "picture", "words", "words", "dates" }) p.parts.add (Part.fresh (k));
            var about = s.new_page ("About this bulletin", null);
            about.parts.add (Part.fresh ("words"));
            s.pages.add (about);
        }
        return s;
    }
    private static Part side (string kind, string place) {
        var p = Part.fresh (kind);
        p.place = place;
        return p;
    }

    private static void fill (Values v, string[] pairs) { for (int i = 0; i + 1 < pairs.length; i += 2) v[pairs[i]] = pairs[i + 1]; }
    private static void add (Part p, string[] pairs) {
        var v = new Values ();
        fill (v, pairs);
        p.entries.add (v);
    }

    public static Site example () {
        var s = make ("Millbrook Branch", 0);
        s.about = "Meetings, notices and papers";
        var p = s.pages[0].parts;
        for (int i = 0; i < p.length; i++) p[i].entries.length = 0;
        fill (p[0].values, { "title", "General meeting", "date", "2027-01-14", "where", "7:00 PM at the Carpenters' Hall, 40 Mill Street",
            "words", "We vote on the budget for the first quarter and choose two delegates to the regional conference. Every member can speak and vote.", "key", "Read the agenda", "link", "agenda.html" });
        add (p[1], { "title", "Volunteers wanted for the food table", "date", "2026-12-26", "words", "We need four people each Saturday from 9 AM to noon. Tell the branch secretary which weeks suit you.", "open", "yes" });
        add (p[1], { "title", "The hall is closed until 4 January", "date", "2026-12-22", "words", "The heating is being replaced. The study circle on 29 December meets at the library instead, at the usual time." });
        add (p[2], { "title", "Print the bulletin every month", "words", "General meeting, 10 December 2026. Carried, 31 to 4. The first monthly issue is due on 1 February." });
        add (p[2], { "title", "Open the hall on Saturday mornings", "words", "Branch committee, 3 December 2026. Agreed. It starts on 9 January, for three months." });
        add (p[3], { "date", "2026-12-29", "words", "Study circle, 6:30 PM, Mill Street library" });
        add (p[3], { "date", "2027-01-09", "words", "Food table, 9 AM, the hall" });
        add (p[3], { "date", "2027-01-14", "words", "General meeting, 7 PM, the hall" });
        add (p[3], { "date", "2027-01-30", "words", "Regional conference, 10 AM, Ashford" });
        add (p[4], { "title", "Agenda", "note", "General meeting, 14 January", "link", "agenda.html" });
        add (p[5], { "title", "Joining, moving or leaving", "who", "Membership secretary" });
        add (p[5], { "title", "Meetings, motions and minutes", "who", "Branch secretary" });
        add (p[5], { "title", "Dues and expenses", "who", "Treasurer" });
        add (p[5], { "title", "This site", "who", "Press officer" });
        p[5].values["words"] = "Find them in Messenger's members' directory, or at any meeting.";
        add (p[6], { "title", "The Bulletin", "note", "the region's monthly paper", "link", "crimson-site://0000000000000000000000000000000000000000/" });

        var a = new Page ("agenda.html", "Agenda for the general meeting");
        var words = Part.fresh ("words");
        words.values["words"] = "Thursday 14 January 2027, 7:00 PM, at the Carpenters' Hall, 40 Mill Street";
        a.parts.add (words);
        var steps = Part.fresh ("steps");
        steps.entries.length = 0;
        add (steps, { "title", "Minutes of 10 December.", "words", "Corrections, then a vote to accept them." });
        add (steps, { "title", "Budget for January to March.", "words", "The treasurer presents the draft. Questions, amendments and a vote." });
        add (steps, { "title", "Delegates to the regional conference.", "words", "Two are chosen. Names are taken from the floor." });
        add (steps, { "title", "Any other business.", "words", "Tell the branch secretary before the meeting if you can." });
        a.parts.add (steps);
        var motion = Part.fresh ("words");
        fill (motion.values, { "title", "To bring a motion", "words", "Write it in a sentence or two, find another member to second it, and give it to the branch secretary by **Monday 11 January**. It's read out before the vote, so nobody needs a copy." });
        a.parts.add (motion);
        s.pages.add (a);
        return s;
    }
}

}

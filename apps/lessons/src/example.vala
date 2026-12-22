// SPDX-License-Identifier: GPL-3.0-or-later
// The course to try Lessons with (--example, and the tests): a short one on running meetings. Nothing done with it is
// saved.
namespace Lessons {

public Course example () {
    var c = new Course ("Running our own meetings");
    c.id = "example";
    c.about = "Three evenings for new chairs and secretaries. By the end each person has chaired part of a meeting.";
    var s = add (c, "What a meeting is for", "Tell apart what a meeting should decide, discuss and only report.", "2027-01-12");
    read (s, "Your organisation's rules", "the part on meetings");
    read (s, "The minutes of the last two meetings", "ask the secretary");
    s.questions = "Which decision in the last meeting mattered most?\nWhat could have been a written report instead?";
    s.plan = "10 min: everyone says who they are and one thing meetings do badly.\n30 min: read the minutes in pairs and mark each item decide, discuss or report.\n35 min: the questions, together.\n15 min: agree next week's roles.";
    s.notes = "Print enough minutes for each pair.";
    s = add (c, "Chairing", "Open a meeting, keep to an agenda and bring in people who haven't spoken.", "2027-01-19");
    read (s, "Your organisation's rules", "the part on the chair");
    s.questions = "When should a chair speak on the matter being discussed?\nTwo people have done most of the talking. What can the chair do?";
    s.plan = "Take turns chairing a made-up agenda, ten minutes each.";
    s = add (c, "Motions and minutes", "Move, amend and record a decision so that someone absent can follow it.", "");
    s.questions = "What does someone who wasn't there need from the minutes?";
    return c;
}

private Session add (Course c, string title, string aim, string date) {
    var s = new Session ();
    s.id = "example-%d".printf (c.sessions.length + 1);
    s.title = title;
    s.aim = aim;
    s.date = date;
    if (date != "") { s.time = "18:30"; s.place = "The library"; }
    s.minutes = 90;
    c.sessions.add (s);
    return s;
}

private void read (Session s, string title, string where) {
    var r = new Reading ();
    r.title = title;
    r.where = where;
    s.readings.add (r);
}

}

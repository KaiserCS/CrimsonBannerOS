// SPDX-License-Identifier: GPL-3.0-or-later
// The quiz to try Quizzes with (--example, and the tests): how meetings are run. Nothing done with it is saved.
namespace Quizzes {

public Quiz example () {
    var z = new Quiz ("Running a good meeting");
    z.id = "example";
    z.about = "For new chairs and secretaries. Go through it alone first, then together.";
    choice (z, "What is a quorum?", { "The number of votes a motion needs to pass", "The fewest members who must be present to decide anything",
                                      "The list of members who sent apologies", "The time a meeting has to end" }, 1, "Your organisation's rules, on meetings");
    choice (z, "An amendment to a motion has been moved. What is decided first?", { "The motion", "The amendment", "Both at once" }, 1,
            "Your organisation's rules, on motions");
    brief (z, "Who writes down what was decided?", "The secretary, in the minutes", "");
    brief (z, "What are the minutes?", "The written record of a meeting: who attended, what was moved and what was decided", "");
    choice (z, "A member abstains. What have they done?", { "Voted against", "Left the meeting", "Chosen not to vote for or against" }, 2, "");
    talk (z, "Two people have done most of the talking. What can the chair do?",
          "Ask to hear from those who haven't spoken. Go round the room. Set a time for each speaker.");
    return z;
}

private void choice (Quiz z, string prompt, string[] choices, int right, string source) {
    var q = make (z, Kind.CHOICE, prompt);
    foreach (var c in choices) q.choices.add (c);
    q.right = right;
    q.source = source;
}

private void brief (Quiz z, string prompt, string answer, string source) {
    var q = make (z, Kind.SHORT, prompt);
    q.answer = answer;
    q.source = source;
}

private void talk (Quiz z, string prompt, string points) {
    make (z, Kind.DISCUSSION, prompt).answer = points;
}

private Question make (Quiz z, Kind kind, string prompt) {
    var q = new Question ();
    q.id = "example-%d".printf (z.questions.length + 1);
    q.kind = kind;
    q.prompt = prompt;
    z.questions.add (q);
    return q;
}

}

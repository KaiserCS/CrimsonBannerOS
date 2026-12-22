// SPDX-License-Identifier: GPL-3.0-or-later
// What's printed, on the learning suite's pages (apps/learning/pages.vala): a handout for everyone, or the plan for
// whoever leads, which adds how each session runs, the notes and the files.
namespace Lessons {

namespace Handout {
    /// only: one session; null: the whole course.
    public Learning.Pages lay (Pango.Context context, Course c, Session? only, bool leading, double width, double height) {
        var p = new Learning.Pages (context, width, height);
        p.add (c.name, "Sans Bold 17", 0, 6);
        if (only == null && c.about.strip () != "") p.add (c.about.strip (), "Sans 10", 0, 6);
        p.gap (10);
        for (int i = 0; i < c.sessions.length; i++) {
            var s = c.sessions[i];
            if (only != null && only != s) continue;
            // the heading stays with the aim; long parts can go over the page
            if (i > 0 && only == null) p.block ();
            p.add ("%d. %s".printf (i + 1, Course.session_name (s, i)), "Sans Bold 13", 0, 3);
            var when = s.when_and_where ();
            if (when != "") p.add (when, "Sans 10", 0, 4);
            if (s.aim.strip () != "") p.add (s.aim.strip (), "Sans Italic 11", 0, 6);
            listed (p, "To read", s.reading_list (), false);
            listed (p, "To discuss", s.question_list (), true);
            if (leading) {
                if (s.plan.strip () != "") part (p, "How it runs", s.plan.strip ());
                if (s.notes.strip () != "") part (p, "Notes", s.notes.strip ());
                listed (p, "Files", s.files.data, false);
            }
            p.gap (16);
        }
        p.finish ();
        return p;
    }

    private void part (Learning.Pages p, string heading, string text) {
        p.block ();
        p.add (heading, "Sans Bold 10", 0, 2);
        p.add (text, "Sans 11", 14, 8);
    }

    private void listed (Learning.Pages p, string heading, string[] items, bool numbered) {
        if (items.length == 0) return;
        p.block ();
        p.add (heading, "Sans Bold 10", 0, 2);
        for (int i = 0; i < items.length; i++) p.add (numbered ? "%d.  %s".printf (i + 1, items[i]) : "•  " + items[i], "Sans 11", 14, 3);
        p.gap (5);
    }
}

}

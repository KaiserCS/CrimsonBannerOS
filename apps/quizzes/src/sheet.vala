// SPDX-License-Identifier: GPL-3.0-or-later
// The printed sheet and its answer key, on the learning suite's pages (apps/learning/pages.vala). A question is never
// split across two pages unless it's longer than a page.
namespace Quizzes {

namespace Sheet {
    /// key: the answers rather than the questions. named: room for a name and the date at the top.
    public Learning.Pages lay (Pango.Context context, Quiz quiz, bool key, bool named, double width, double height) {
        var p = new Learning.Pages (context, width, height);
        var title = quiz.title.strip () == "" ? "Quiz" : quiz.title.strip ();
        p.add (key ? title + ": answers" : title, "Sans Bold 17", 0, 6);
        if (!key && quiz.about.strip () != "") p.add (quiz.about.strip (), "Sans 10", 0, 6);
        if (!key && named) {
            p.gap (12);
            p.add ("Name ______________________________     Date ________________", "Sans 10", 0, 10);
        }
        p.gap (10);
        var list = quiz.ready ();
        for (int i = 0; i < list.length; i++) {
            p.block ();
            if (key) answer (p, list[i], i + 1); else question (p, list[i], i + 1);
        }
        p.finish ();
        return p;
    }

    private void question (Learning.Pages p, Question q, int n) {
        p.add ("%d. %s".printf (n, q.prompt.strip ()), "Sans Bold 11", 0, 5);
        if (q.kind == Kind.CHOICE) {
            int at;
            var list = q.written_choices (out at);
            for (int i = 0; i < list.length; i++) p.add ("%s.  %s".printf (letter (i), list[i]), "Sans 11", 20, 4);
        } else {
            for (int i = 0; i < (q.kind == Kind.SHORT ? 2 : 5); i++) p.rule ();
        }
        p.gap (14);
    }

    private void answer (Learning.Pages p, Question q, int n) {
        p.add ("%d. %s".printf (n, q.prompt.strip ()), "Sans 10", 0, 3);
        var a = q.answer_text ();
        if (a == "") a = "For discussion";
        p.add (a, "Sans Bold 11", 20, 3);
        if (q.source.strip () != "") p.add ("Source: " + q.source.strip (), "Sans Italic 9", 20, 3);
        p.gap (10);
    }

    /// The whole sheet as a PDF, sizes in points.
    public void write_pdf (string path, Quiz quiz, bool key, bool named, double width, double height) throws Error {
        Learning.Pages.write_pdf (path, width, height, (c) => lay (c, quiz, key, named, width, height));
    }
}

}

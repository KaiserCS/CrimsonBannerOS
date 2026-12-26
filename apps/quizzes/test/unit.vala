// SPDX-License-Identifier: GPL-3.0-or-later
// Quizzes' model, tested: what a question still needs, the file (round trip, damage, newer versions, a failed write),
// questions from a spreadsheet, the boxes and rounds of practice, and the printed sheet's pages.
using Quizzes;

string scratch;

DateTime on (int day) { return new DateTime.utc (2026, 12, day, 12, 0, 0); }

string refusal (string data) {
    try { Quiz.from_text (data); } catch (Error e) { return e.message; }
    return "";
}

int main (string[] args) {
    Test.init (ref args);
    try { scratch = DirUtils.make_tmp ("quizzes-XXXXXX"); } catch (Error e) { error ("%s", e.message); }

    Test.add_func ("/question/missing", () => {
        var q = new Question ();
        assert (q.missing () == "Write the question");
        q.prompt = "Which?";
        q.choices.add ("One"); q.choices.add (" ");
        assert (q.missing () == "Write at least two choices");
        q.choices.add ("Two");
        assert (q.missing () == "Mark the right choice");
        q.right = 1;                                    // the empty one
        assert (q.missing () == "Mark the right choice");
        q.right = 2;
        assert (q.missing () == null);
        assert (q.answer_text () == "B. Two");          // lettered as it's shown, without the empty choice
        q.kind = Kind.SHORT;
        assert (q.missing () == "Write the answer");
        q.kind = Kind.DISCUSSION;
        assert (q.missing () == null);
    });

    Test.add_func ("/file/round-trip", () => {
        try {
            var z = example ();
            z.questions[0].prompt = "Quotes \" and\nlines, ünïcode ✓";
            z.path = Quiz.free_path (scratch, "../a/b");
            assert (Path.get_dirname (z.path) == scratch);
            z.save ();
            var back = Quiz.load (z.path);
            assert (back.to_text () == z.to_text ());
            assert (back.questions.length == 6 && back.questions[0].right == 1);
            assert (Quiz.free_path (scratch, "../a/b") != z.path);       // never over one that's there
            // one from before .cbquiz opens, and its name is taken too
            var old = Path.build_filename (scratch, "Old one.quiz");
            z.write_to (old);
            assert (Quiz.is_name (old) && Quiz.is_name (z.path) && !Quiz.is_name ("a.json") && Quiz.load (old).to_text () == z.to_text ());
            assert (Path.get_basename (Quiz.free_path (scratch, "Old one")) == "Old one 2.cbquiz");
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/file/long-name", () => {
        var name = Path.get_basename (Quiz.free_path (scratch, string.nfill (100, 'a') + "éééééééééééééééééééééééééééééé"));
        assert (name.validate () && name.length < 130);
        assert (Path.get_basename (Quiz.free_path (scratch, " .. ")) == "Quiz.cbquiz");
    });

    Test.add_func ("/file/refused", () => {
        assert (refusal ("").length > 0);
        assert (refusal ("[]").length > 0);
        assert (refusal ("{\"format\":\"crimson-quiz\",\"version\":1,\"questions\":[{").length > 0);
        assert (refusal ("{\"format\":\"other\",\"version\":1}") == "It isn't a quiz");
        assert (refusal ("{\"format\":\"crimson-quiz\",\"version\":2}").contains ("newer version"));
        assert (refusal ("{\"format\":\"crimson-quiz\",\"version\":1,\"title\":7}").contains ("title"));
        assert (refusal ("{\"format\":\"crimson-quiz\",\"version\":1,\"questions\":[{\"kind\":\"essay\"}]}").contains ("essay"));
        assert (refusal ("{\"format\":\"crimson-quiz\",\"version\":1,\"questions\":[{\"kind\":\"choice\",\"choices\":[1]}]}").contains ("isn't text"));
    });

    Test.add_func ("/file/mended", () => {
        // a right answer that isn't there is asked for again; two questions never share an id
        try {
            var z = Quiz.from_text ("""{"format":"crimson-quiz","version":1,"questions":[
                {"id":"a","kind":"choice","question":"Q","choices":["x","y"],"right":5},{"id":"a","kind":"short","question":"R","answer":"s"}]}""");
            assert (z.questions[0].missing () == "Mark the right choice");
            assert (z.questions[0].id != z.questions[1].id);
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/file/failed-write", () => {
        var z = example ();
        z.path = Path.build_filename (scratch, "no such folder", "a.cbquiz");
        bool refused = false;
        try { z.save (); } catch (Error e) { refused = true; }
        assert (refused);
    });

    Test.add_func ("/quiz/move", () => {
        var z = example ();
        assert (!z.move ("example-1", -1));
        assert (z.move ("example-1", 1));
        assert (z.questions[1].id == "example-1" && z.questions[0].id == "example-2" && z.questions.length == 6);
        assert (z.move ("example-6", -1) && z.questions[4].id == "example-6");
        assert (!z.move ("example-5", 1));
    });

    Test.add_func ("/import/kinds", () => {
        var r = Spreadsheet.read ("\xEF\xBB\xBFQuestion,Answer,Wrong 1,Wrong 2,Source,Kind\r\n"
            + "\"Two, or \"\"three\"\"?\nReally\",Two,Three,Four,Page 3,\r\n"
            + "What?,That,,,,\r\n,,,,,\r\nWhy?,,,,,discussion\r\n");
        assert (r.problems.length == 0 && r.questions.length == 3);
        var q = r.questions[0];
        assert (q.prompt == "Two, or \"three\"?\nReally" && q.source == "Page 3");
        assert (q.kind == Kind.CHOICE && q.choices.length == 3 && q.choices[q.right] == "Two");
        assert (r.questions[1].kind == Kind.SHORT && r.questions[1].answer == "That");
        assert (r.questions[2].kind == Kind.DISCUSSION);
    });

    Test.add_func ("/import/separators", () => {
        assert (Spreadsheet.read ("question;answer\nOne, or two?;One\n").questions.length == 1);
        assert (Spreadsheet.read ("question\tanswer\nOne, or two?\tOne\n").questions[0].prompt == "One, or two?");
    });

    Test.add_func ("/import/problems", () => {
        var r = Spreadsheet.read ("question,answer,wrong,kind\n\"a\nb\",,,\nq,,x,\nq,a,,choice\nq,a,x,short\nq,a,,essay\nq,a,,\n");
        assert (r.questions.length == 1);
        assert (r.problems.length == 5);
        assert (r.problems[0] == "Line 2: there's no answer.");
        assert (r.problems[1] == "Line 4: there's no answer.");          // line 2's cell held a line break
        assert (r.problems[2].contains ("needs a wrong answer"));
        assert (r.problems[4].contains ("essay"));
        assert (Spreadsheet.read ("a,b\n1,2\n").problems[0].contains ("name the columns"));
        assert (Spreadsheet.read ("").problems.length == 1);
        assert (Spreadsheet.read ("question,answer\n").problems.length == 1);
        assert (Spreadsheet.read ("question,answer\n\xff,b\n").problems[0].contains ("UTF-8"));
    });

    Test.add_func ("/practice/boxes", () => {
        var p = new Progress ("");
        assert (p.due ("q", "2026-12-01"));
        p.answered ("q", true, false, on (1));
        assert (p.box ("q") == 1 && !p.due ("q", "2026-12-01") && p.due ("q", "2026-12-02"));
        p.answered ("q", true, false, on (2));
        assert (p.box ("q") == 2 && !p.due ("q", "2026-12-04") && p.due ("q", "2026-12-05"));
        p.answered ("q", false, false, on (5));
        assert (p.box ("q") == 0 && p.due ("q", "2026-12-05"));
        p.answered ("q", true, true, on (5));
        assert (p.box ("q") == 1);
        for (int i = 0; i < 9; i++) p.answered ("q", true, false, on (5));
        assert (p.box ("q") == Progress.RESTS.length);
    });

    Test.add_func ("/practice/round", () => {
        var z = example ();
        var p = new Progress ("");
        var r = new Round (z, p, on (1));
        assert (r.total == 5);                          // not the discussion
        r.answer (false);                               // the first is missed: back after three others
        string[] order = {};
        while (r.current != null) { order += r.current.id; r.answer (true); }
        assert (string.joinv (" ", order) == "example-2 example-3 example-4 example-1 example-5");
        assert (r.known == 5 && r.missed_count == 1);
        assert (Round.due_count (z, p, on (1)) == 0 && Round.due_count (z, p, on (2)) == 5);
        assert (new Round (z, p, on (1)).total == 0 && new Round (z, p, on (1), true, new Rand.with_seed (1)).total == 5);
    });

    Test.add_func ("/practice/kept", () => {
        try {
            var path = Path.build_filename (scratch, "kept", "p.json");
            var p = new Progress (path);
            p.answered ("q", true, false, on (1));
            p.save ();
            var back = Progress.load (path);
            assert (back.box ("q") == 1 && !back.due ("q", "2026-12-01"));
            back.forget ();
            assert (!back.any && !FileUtils.test (path, FileTest.EXISTS));
            FileUtils.set_contents (path, "damaged");
            assert (!Progress.load (path).any);
            assert (!Progress.path_for ("../../x").contains (".."));
            assert (!example ().to_text ().contains ("due"));             // results never travel with the quiz
        } catch (Error e) { error ("%s", e.message); }
    });

    Test.add_func ("/sheet/pages", () => {
        var surface = new Cairo.ImageSurface (Cairo.Format.ARGB32, 10, 10);
        var context = Pango.cairo_create_context (new Cairo.Context (surface));
        var z = example ();
        assert (Sheet.lay (context, z, true, false, 595, 842).pages == 1);
        for (int i = 0; i < 60; i++) {
            var q = new Question ();
            q.kind = Kind.SHORT; q.prompt = "Question"; q.answer = "Answer";
            z.questions.add (q);
        }
        assert (Sheet.lay (context, z, false, true, 595, 842).pages > 3);
        z.questions[0].prompt = string.nfill (9000, 'x');              // longer than a page: still ends
        assert (Sheet.lay (context, z, false, true, 595, 842).pages > 3);
        try {
            var path = Path.build_filename (scratch, "a.pdf");
            Sheet.write_pdf (path, example (), false, true, 595, 842);
            uint8[] data;
            FileUtils.get_data (path, out data);
            assert (((string) data).has_prefix ("%PDF"));
            assert (!FileUtils.test (path + ".part", FileTest.EXISTS));
            bool refused = false;
            try { Sheet.write_pdf (Path.build_filename (scratch, "none", "a.pdf"), example (), false, true, 595, 842); } catch (Error e) { refused = true; }
            assert (refused);
        } catch (Error e) { error ("%s", e.message); }
    });

    int status = Test.run ();
    Posix.system ("rm -rf '%s'".printf (scratch));
    return status;
}

// SPDX-License-Identifier: GPL-3.0-or-later
// The utilities' model: the calculator's arithmetic and keys, times as the clock shows them, notes on disk (saved,
// pinned, searched, deleted), and Voice Memos' recording pipeline.
using Utility;

void eq (string? got, string? want, string what) {
    if (got != want) error ("%s: got «%s», expected «%s»", what, got ?? "(null)", want ?? "(null)");
}

void yes (bool ok, string what) { if (!ok) error ("%s", what); }

Calc keys (string seq) {
    var c = new Calc ();
    foreach (var k in seq.split (" ")) {
        switch (k) {
        case "C": c.clear_all (); break;
        case "CE": c.clear_entry (); break;
        case "<": c.backspace (); break;
        case "=": c.equals (); break;
        case "+": case "-": case "*": case "/": c.apply_op (k); break;
        default: foreach (var ch in k.to_utf8 ()) c.digit (ch.to_string ()); break;
        }
    }
    return c;
}

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/calculator", () => {
        eq (keys ("12 + 30 =").display, "42", "12 + 30");
        eq (keys ("2 + 3 + 4 =").display, "9", "chained");
        eq (keys ("2 + 3 *").pending, "5 ×", "the pending sum, worked out as the next operator comes");
        eq (keys ("7 / 2 =").display, "3.5", "a point, whatever the locale");
        eq (keys ("1 / 0 =").display, "Error", "dividing by nothing");
        eq (keys ("1 / 0 = 5").display, "5", "a digit after an error starts again");
        eq (keys ("0.1 + 0.2 =").display, "0.3", "fifteen figures, as .NET's G15");
        eq (keys ("1.2.3").display, "1.23", "one point");
        eq (keys (".5").display, "0.5", "a point first");
        eq (keys ("123 <").display, "12", "backspace");
        eq (keys ("5 <").display, "0", "backspace to nothing");
        eq (keys ("9 + 8 CE 1 =").display, "10", "CE clears only this number");
        var c = keys ("9 + 8 C");
        yes (c.display == "0" && c.pending == "", "C clears everything");
        eq (Calc.format (1e20), "1E+20", "large numbers");
        eq (Calc.format (-0.25), "-0.25", "negative");
    });

    Test.add_func ("/clock", () => {
        eq (stopwatch_text (0), "00:00.00", "nothing yet");
        eq (stopwatch_text (187250000), "03:07.25", "3:07.25");
        eq (stopwatch_text (3723990000), "62:03.99", "minutes past the hour");
        eq (timer_text (299000001), "05:00", "rounded up to the second");
        eq (timer_text (0), "00:00", "time's up");
        eq (timer_text (-5), "00:00", "not below nothing");
        eq (duration_text (65000000), "1:05", "a minute");
        eq (duration_text (3723000000), "1:02:03", "an hour");
    });

    Test.add_func ("/notes", () => {
        string dir;
        try { dir = DirUtils.make_tmp ("notes-test-XXXXXX"); } catch (Error e) { error (e.message); }
        var s = new NoteStore (dir);
        s.load ();
        yes (s.notes.length == 0, "none yet");
        Note a, b;
        try {
            a = s.create ();
            s.save (a, "\n  Shopping list  \nBread\nTea\n");
            b = s.create ();
            s.save (b, "Committee\nThe next release");
        } catch (Error e) { error (e.message); }
        eq (a.title, "Shopping list", "the first line, trimmed");
        eq (a.preview, "Bread", "the next line");
        eq (new Note ("x").title, "New note", "an empty note");
        eq (new Note ("x").preview, "No additional text", "nothing more");
        a.pinned = true;
        s.save_pins ();
        var again = new NoteStore (dir);
        again.load ();
        yes (again.notes.length == 2, "two notes read back");
        var l = again.list ("");
        eq (l[0].title, "Shopping list", "pinned first");
        yes (l[0].pinned && !l[1].pinned, "the pin kept");
        yes (again.list ("RELEASE").length == 1, "searched in any case");
        yes (again.list ("nothing").length == 0, "not found");
        var gone = l[1];
        again.take (gone);
        yes (FileUtils.test (gone.path, FileTest.EXISTS), "the file stays until the undo's over");
        again.give_back (gone);
        again.take (gone);
        again.forget (gone);
        yes (!FileUtils.test (gone.path, FileTest.EXISTS), "then it goes");
        eq (word_count ("two words\n"), "2 words  ·  10 characters", "words and characters");
        eq (word_count ("one"), "1 word  ·  3 characters", "one word");
        try { new Subprocess.newv ({ "rm", "-rf", dir }, SubprocessFlags.NONE).wait (); } catch (Error e) { }
    });

    Test.add_func ("/voice-memos", () => {
        var a = record_args ("/tmp/m.ogg");
        eq (a[0], "-e", "end-of-stream on Ctrl+C: the file is closed properly");
        bool opus = false;
        foreach (var x in a) if (x == "opusenc") opus = true;
        yes (opus, "Opus");
        eq (a[a.length - 1], "location=/tmp/m.ogg", "into the file");
        eq (memo_name (new DateTime.local (2026, 12, 2, 19, 4, 5)), "Memo 2026-12-02 19-04-05.ogg", "a memo's name");
        eq (safe_name ("  a/b\tc  "), "abc", "no slashes or control characters");
        eq (safe_name (".."), "", "not a folder's name");
        yes (memos_folder ().has_suffix ("/Music/Voice Memos"), "in Music");
    });

    return Test.run ();
}

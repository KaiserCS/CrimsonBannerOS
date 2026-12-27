// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;

int main (string[] args) {
    Test.init (ref args);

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

    return Test.run ();
}

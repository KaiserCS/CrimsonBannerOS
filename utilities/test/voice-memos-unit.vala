// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;

int main (string[] args) {
    Test.init (ref args);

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

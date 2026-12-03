// SPDX-License-Identifier: GPL-3.0-or-later
// The utilities' model: the calculator's arithmetic and keys, times as the clock shows them, notes on disk (saved,
// pinned, searched, deleted), Voice Memos' recording pipeline; Image Viewer's folder, turns and zooms, the screenshot
// and recording programs, Camera's FFmpeg and the calendar's events.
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

    Test.add_func ("/image-viewer", () => {
        try {
            yes (is_image ("a.JPG") && is_image ("b.webp") && !is_image ("c.txt") && !is_image ("png"), "pictures by their ending");
            var dir = DirUtils.make_tmp ("viewer-XXXXXX");
            foreach (var n in new string[] { "b.png", "A.jpg", "notes.txt", ".hidden.png", "c.gif" })
                FileUtils.set_contents (Path.build_filename (dir, n), "x");
            var found = images_in (dir);
            eq (found.length.to_string (), "3", "three pictures, hidden ones left out");
            eq (Path.get_basename (found[0]), "A.jpg", "by name, capitals aside");
            eq (Path.get_basename (found[2]), "c.gif", "by name");
            eq (images_in (dir, 2).length.to_string (), "2", "at most as many as asked");
            try { new Subprocess.newv ({ "rm", "-rf", dir }, SubprocessFlags.NONE).wait (); } catch (Error e) { }

            int rot; bool h, v;
            orientation (6, out rot, out h, out v);
            yes (rot == 90 && !h && !v, "EXIF 6: turned right");
            orientation (5, out rot, out h, out v);
            yes (rot == 270 && h && !v, "EXIF 5: flipped, then turned left");
            orientation (1, out rot, out h, out v);
            yes (rot == 0 && !h && !v, "EXIF 1: as it is");

            yes (fit_zoom (4000, 2000, 0, 1000, 1000, false) == 0.25, "a large picture shrinks to fit");
            yes (fit_zoom (400, 200, 0, 1000, 1000, false) == 1, "fit: a small one stays its size");
            yes (fit_zoom (400, 200, 0, 1000, 1000, true) == 2.5, "zoom to fit: a small one fills");
            yes (fit_zoom (2000, 1000, 90, 1000, 1000, false) == 0.5, "sideways: its height across");
            yes (clamp_zoom (100) == 32 && clamp_zoom (0) == 0.02, "zoom kept to 2%–3200%");
            eq (zoom_text (0.8649), "86%", "zoom as a percentage");
            eq (size_text (500), "1 KB", "at least a kilobyte");
            eq (size_text (655360), "640 KB", "kilobytes");
            eq (size_text (2516582), "2.4 MB", "megabytes, one place, with a point");
            eq (size_text (3145728), "3 MB", "no .0");
        } catch (Error e) { error (e.message); }
    });

    Test.add_func ("/screenshots", () => {
        var w = screenshot_command ("/tmp/s.png", null, true, (p) => p == "grim" ? "/usr/bin/grim" : null);
        eq (string.joinv (" ", w), "/usr/bin/grim /tmp/s.png", "grim on Wayland");
        var g = screenshot_command ("/tmp/s.png", "10,20 300x200", true, (p) => p == "grim" ? "/usr/bin/grim" : null);
        eq (string.joinv (" ", g), "/usr/bin/grim -g 10,20 300x200 /tmp/s.png", "a part, with -g");
        yes (screenshot_command ("/tmp/s.png", null, true, (p) => null) == null, "nothing installed: null");
        var x = screenshot_command ("/tmp/s.png", null, false, (p) => p == "maim" || p == "import" ? "/usr/bin/" + p : null);
        eq (string.joinv (" ", x), "/usr/bin/maim /tmp/s.png", "maim before ImageMagick on X11");
        var s = screenshot_command ("/tmp/s.png", null, false, (p) => "/usr/bin/" + p);
        eq (string.joinv (" ", s), "/usr/bin/scrot -o /tmp/s.png", "scrot first");
        yes (screenshot_missing (true).contains ("grim") && screenshot_missing (false).contains ("maim"), "what to install");
        eq (screenshot_name (new DateTime.local (2026, 12, 2, 19, 4, 5)), "Screenshot 2026-12-02 19-04-05.png", "a screenshot's name");
        yes (screenshots_folder ().has_suffix ("/Screenshots"), "in Pictures/Screenshots");
    });

    Test.add_func ("/screen-recorder", () => {
        Area screen = { 0, 0, 1920, 1080 };
        Area part = { 10, 20, 300, 200 };
        eq (string.joinv (" ", recorder_args (true, "/tmp/r.mp4", part, screen, true, ":0")), "-g 10,20 300x200 --audio -f /tmp/r.mp4",
            "wf-recorder with the area and the microphone");
        eq (string.joinv (" ", recorder_args (true, "/tmp/r.mp4", null, screen, false, ":0")), "-f /tmp/r.mp4", "wf-recorder, everything");
        Area odd = { 5, 6, 301, 201 };
        var a = string.joinv (" ", recorder_args (false, "/tmp/r.mp4", odd, screen, false, ":1"));
        yes (a.contains ("-video_size 300x200"), "even sizes for H.264: " + a);
        yes (a.contains ("-i :1+5,6"), "from the area's corner on the display: " + a);
        yes (!a.contains ("pulse"), "no microphone");
        yes (a.has_suffix (" /tmp/r.mp4"), "into the file");
        var m = string.joinv (" ", recorder_args (false, "/tmp/r.mp4", null, screen, true, ":0"));
        yes (m.contains ("-video_size 1920x1080") && m.contains ("-f pulse -i default") && m.contains ("-c:a aac"), "the screen and the microphone: " + m);
        eq (recording_name (new DateTime.local (2026, 12, 2, 19, 4, 5)), "Recording 2026-12-02 19-04-05.mp4", "a recording's name");
    });

    Test.add_func ("/camera", () => {
        try {
            var p = string.joinv (" ", photo_args ("/dev/video0", "/tmp/p.jpg"));
            eq (p, "-loglevel error -y -f v4l2 -i /dev/video0 -frames:v 1 /tmp/p.jpg", "one frame");
            yes (!string.joinv (" ", video_args ("/dev/video0", "/tmp/v.mp4")).contains ("frames"), "a video runs until it's stopped");
            yes (is_camera_photo ("Photo 2026-12-02 19-04-05.jpg") && is_camera_photo ("RedStar_20261202_190405.jpg"), "its photos, and earlier ones");
            yes (!is_camera_photo ("Holiday.jpg") && !is_camera_photo ("Photo.png"), "not other pictures");
            var dev = DirUtils.make_tmp ("dev-XXXXXX");
            foreach (var n in new string[] { "video1", "video0", "null" }) FileUtils.set_contents (Path.build_filename (dev, n), "");
            var cams = camera_devices (dev);
            yes (cams.length == 2 && cams[0].has_suffix ("/video0"), "the video devices, in order");
            try { new Subprocess.newv ({ "rm", "-rf", dev }, SubprocessFlags.NONE).wait (); } catch (Error e) { }
        } catch (Error e) { error (e.message); }
    });

    Test.add_func ("/calendar", () => {
        try {
            eq (parse_time ("9:30"), "09:30", "an hour of one figure");
            eq (parse_time (" 14:05 "), "14:05", "spaces aside");
            eq (parse_time (""), "", "no time: all day");
            yes (parse_time ("24:00") == null && parse_time ("9:7") == null && parse_time ("noon") == null && parse_time ("9:60") == null, "not times");
            var dir = DirUtils.make_tmp ("calendar-XXXXXX");
            var file = Path.build_filename (dir, "events.json");
            // as the shell writes it (System.Text.Json), with a reminder already shown
            FileUtils.set_contents (file, "[{\"Id\":\"abc\",\"Date\":\"2026-12-02\",\"Time\":\"14:00\",\"Title\":\"Library\",\"Notified\":true}]");
            var s = new EventStore (file);
            s.add ("2026-12-02", "", "Rent");
            s.add ("2026-12-02", "09:30", "Committee");
            s.add ("2026-12-20", "18:00", "Choir");
            var day = s.on ("2026-12-02");
            eq (day.length.to_string (), "3", "the day's three");
            eq (day[0].text (), "All day  Rent", "all day first");
            eq (day[1].title, "Committee", "then by time");
            eq (day[2].id, "abc", "the shell's own, kept");
            var again = new EventStore (file);
            yes (again.on ("2026-12-02")[2].notified, "the reminder shown stays shown");
            var busy = again.busy_days (2026, 12);
            yes (busy.length == 2, "two busy days in December");
            yes (again.busy_days (2026, 11).length == 0, "none in November");
            again.remove (day[1].id);
            eq (new EventStore (file).on ("2026-12-02").length.to_string (), "2", "removed, and saved");
            string text;
            FileUtils.get_contents (file, out text);
            yes (text.contains ("\"Title\"") && text.contains ("\"Notified\""), "the shell's names for the fields: " + text);
            try { new Subprocess.newv ({ "rm", "-rf", dir }, SubprocessFlags.NONE).wait (); } catch (Error e) { }
        } catch (Error e) { error (e.message); }
    });

    return Test.run ();
}

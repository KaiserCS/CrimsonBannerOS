// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/video-pointer", () => {
        var pointer = new VideoPointer ();
        yes (pointer.moved (0, 0), "first position");
        for (int frame = 0; frame < 180; frame++)
            yes (!pointer.moved (0, 0), "stationary motion must leave the fade deadline alone");
        yes (!pointer.moved (1, 0) && pointer.moved (2, 0), "small movements accumulate");
        yes (pointer.moved (2, -3), "vertical movement wakes the controls");
    });

    Test.add_func ("/dvd", () => {
        string tmp = "";
        try { tmp = DirUtils.make_tmp ("dvd-XXXXXX"); } catch (Error e) { error (e.message); }
        // the least of an ISO 9660 disc: its descriptor in sector 16, and its top folder in sector 20
        foreach (var top in new string[] { "VIDEO_TS", "PICTURES" }) {
            var d = new uint8[21 * 2048];
            d[16 * 2048] = 1;
            Memory.copy (&d[16 * 2048 + 1], "CD001".data, 5);
            Memory.copy (&d[16 * 2048 + 40], "NIGHT_TRAINS                    ".data, 32);
            d[16 * 2048 + 156 + 2] = 20;
            d[16 * 2048 + 156 + 10 + 1] = 8;                // 2048 bytes
            int at = 20 * 2048;
            d[at] = 34; d[at + 25] = 2; d[at + 32] = 1;     // the folder itself
            at += 34;
            d[at] = 42; d[at + 25] = 2; d[at + 32] = 8;
            Memory.copy (&d[at + 33], top.data, 8);
            try { FileUtils.set_data (Path.build_filename (tmp, top + ".iso"), d); FileUtils.set_data (Path.build_filename (tmp, "cut short.iso"), d[0:19 * 2048]); }
            catch (Error e) { error (e.message); }
        }
        eq (dvd_label (Path.build_filename (tmp, "VIDEO_TS.iso")), "NIGHT_TRAINS", "a DVD's label from its image");
        eq (dvd_label (Path.build_filename (tmp, "PICTURES.iso")), null, "another disc isn't one");
        eq (dvd_label (Path.build_filename (tmp, "cut short.iso")), null, "nor is half of one");
        eq (dvd_label ("/nowhere.iso"), null, "nor nothing");
        yes (dvd_at (Path.build_filename (tmp, "VIDEO_TS.iso")) && !dvd_at (Path.build_filename (tmp, "PICTURES.iso")) && !dvd_at (tmp), "what plays as a DVD");
        var film = Path.build_filename (tmp, "Harvest (1931)");
        DirUtils.create_with_parents (Path.build_filename (film, "VIDEO_TS"), 0700);
        try { FileUtils.set_contents (Path.build_filename (film, "VIDEO_TS", "VIDEO_TS.IFO"), "x"); } catch (Error e) { error (e.message); }
        eq (dvd_folder (film), film, "a DVD copied as a folder");
        eq (dvd_folder (Path.build_filename (film, "VIDEO_TS")), film, "given the folder inside it");
        eq (dvd_name (film), "Harvest (1931)", "a folder's name");
        eq (dvd_title ("NIGHT_TRAINS_D1") + "," + dvd_title ("Night Trains") + "," + dvd_title ("DVD_VIDEO") + "," + dvd_title (null), "Night Trains D1,Night Trains,DVD,DVD", "a label as a title");
        Variant drives = null;
        try {
            drives = Variant.parse (new VariantType ("a{oa{sa{sv}}}"), """{
                '/d/full': {'org.freedesktop.UDisks2.Drive': {'MediaAvailable': <true>, 'Optical': <true>, 'OpticalNumDataTracks': <uint32 1>}},
                '/d/song': {'org.freedesktop.UDisks2.Drive': {'MediaAvailable': <true>, 'Optical': <true>, 'OpticalNumDataTracks': <uint32 0>}},
                '/d/none': {'org.freedesktop.UDisks2.Drive': {'MediaAvailable': <false>, 'Optical': <false>}},
                '/d/disk': {'org.freedesktop.UDisks2.Drive': {'MediaAvailable': <true>, 'Optical': <false>}},
                '/b/sda': {'org.freedesktop.UDisks2.Block': {'Drive': <objectpath '/d/disk'>, 'Device': <b'/dev/sda'>}},
                '/b/sr0': {'org.freedesktop.UDisks2.Block': {'Drive': <objectpath '/d/full'>, 'Device': <b'/dev/sr0'>}},
                '/b/sr1': {'org.freedesktop.UDisks2.Block': {'Drive': <objectpath '/d/song'>, 'Device': <b'/dev/sr1'>}},
                '/b/sr2': {'org.freedesktop.UDisks2.Block': {'Drive': <objectpath '/d/none'>, 'Device': <b'/dev/sr2'>}}}""");
        } catch (Error e) { error (e.message); }
        var discs = parse_discs (drives);
        yes (discs.length == 1 && discs[0].device == "/dev/sr0" && discs[0].drive == "/d/full", "the drives with a disc of files in them");
    });

    Test.add_func ("/video", () => {
        eq (video_time_text (7000) + " " + video_time_text (724000) + " " + video_time_text (3891000), "0:07 12:04 1:04:51", "times on the deck");
        eq (video_total_text (2460000) + " " + video_total_text (9660000) + " " + video_total_text (7200000), "41 min 2 h 41 min 2 h", "totals in words");
        eq (video_speed_text (1) + " " + video_speed_text (0.75) + " " + video_speed_text (1.5), "1× 0.75× 1.5×", "speeds");
        eq (video_speed_text (video_step_speed (1, 1)) + " " + video_speed_text (video_step_speed (3, 1)) + " " + video_speed_text (video_step_speed (0.25, -1)), "1.25× 3× 0.25×", "a step up or down, kept in range");
        eq (video_next_repeat ("off") + video_next_repeat ("all") + video_next_repeat ("one"), "alloneoff", "repeat goes round");
        yes (video_file ("/v/Film.MKV") && !video_file ("/v/notes.txt") && subtitle_file ("/v/film.en.srt"), "what it opens");
        eq (video_title ("/v/Harbour_at.dusk.mkv"), "Harbour at dusk", "a video's name");
        eq (language_name ("eng") + "," + language_name ("fr") + "," + language_name (null) + "," + language_name ("tlh"), "English,French,Unknown language,tlh", "track languages");
        var l = new VideoList ();
        eq (l.track_text () + " " + l.summary (), "--/-- Empty", "an empty playlist");
        eq (l.add ({ "/a.mp4", "/b.mkv", "/c.webm" }).to_string (), "0", "added; the first given plays");
        eq (l.add ({ "/b.mkv", "/d.mp4" }).to_string () + " " + l.count.to_string (), "1 4", "each once");
        l.index = 3;
        eq (l.after_end ("off").to_string () + l.after_end ("all").to_string () + l.after_end ("one").to_string (), "-103", "after the last: stop, start again, or again");
        eq (l.next ("off").to_string () + l.previous ("off").to_string (), "32", "next stays on the last; previous goes back");
        l.index = 0;
        eq (l.previous ("all").to_string () + l.previous ("off").to_string (), "30", "previous from the first");
        eq (l.track_text (), "01/04", "the deck's track");
        l.lengths.insert ("/a.mp4", 2460000); l.lengths.insert ("/b.mkv", 3600000); l.lengths.insert ("/c.webm", 60000);
        eq (l.summary (), "4 videos", "no total until every length is known");
        l.lengths.insert ("/d.mp4", 3540000);
        eq (l.summary (), "4 videos · 2 h 41 min", "the total");
        l.index = 2;
        l.remove_at (0);
        eq (l.index.to_string () + l.current, "1/c.webm", "removing one before keeps the one playing");
        l.remove_at (1);
        eq (l.index.to_string () + l.current, "1/d.mp4", "removing the one playing moves on");
        l.clear ();
        eq (l.index.to_string () + l.count.to_string (), "-10", "cleared");

        string tmp = "";
        try { tmp = DirUtils.make_tmp ("video-XXXXXX"); } catch (Error e) { error (e.message); }
        foreach (var n in new string[] { "Part 10.mp4", "Part 2.mp4", "notes.txt", ".hidden.mkv", "Intro.webm" }) {
            try { FileUtils.set_contents (Path.build_filename (tmp, n), "x"); } catch (Error e) { error (e.message); }
        }
        eq (string.joinv (",", videos_in (tmp)).replace (tmp + "/", ""), "Intro.webm,Part 2.mp4,Part 10.mp4", "a folder's videos, numbers in order");
        var m = new VideoMemory (Path.build_filename (tmp, "video.json"));
        var a = Path.build_filename (tmp, "Part 2.mp4");
        var b = Path.build_filename (tmp, "Part 10.mp4");
        m.remember (a, 724000, 2600000, 100);
        m.remember (b, 10000, 2600000, 200);
        eq (m.places.length.to_string (), "1", "barely started: not kept");
        m.remember (b, 2580000, 2600000, 300);
        eq (m.places.length.to_string (), "1", "finished: not kept");
        m.remember (b, 600000, 2600000, 400);
        eq (m.recent ().length.to_string () + Path.get_basename (m.recent ()[0].path), "2Part 10.mp4", "the most recent first");
        eq (m.start_at (a).to_string () + " " + m.start_at ("/none.mp4").to_string (), "719000 0", "starts a few seconds back, or from the beginning");
        m.volume = 55; m.repeat = "one"; m.speed = 1.5;
        m.save ();
        var m2 = new VideoMemory (m.file);
        m2.load ();
        eq ("%d %s %s %d".printf (m2.volume, m2.repeat, video_speed_text (m2.speed), m2.places.length), "55 one 1.5× 2", "remembered");
        FileUtils.remove (b);
        eq (m2.recent ().length.to_string (), "1", "a video no longer here isn't offered");
        m2.forget (a);
        eq (m2.recent ().length.to_string (), "0", "forgotten");
        eq (video_when_text (1764900000, 1764900000 + 3600), new DateTime.from_unix_local (1764900000).get_day_of_year () == new DateTime.from_unix_local (1764903600).get_day_of_year () ? "today" : "yesterday", "when, in words");

        // thumbnails: where the specification keeps them, which frame, and how big
        eq (video_thumb_file ("/home/ana/Videos/Harbour at dusk.mkv", "large", "/c"), "/c/thumbnails/large/" +
            Checksum.compute_for_string (ChecksumType.MD5, "file:///home/ana/Videos/Harbour%20at%20dusk.mkv") + ".png", "a thumbnail's place: the MD5 of the URI");
        eq (video_thumb_file ("/v/a.mp4", "normal", "/c").replace (Checksum.compute_for_string (ChecksumType.MD5, "file:///v/a.mp4"), "#"),
            "/c/thumbnails/normal/#.png", "and its size's folder");
        var c = Path.build_filename (tmp, "Intro.webm");
        try { File.new_for_path (c).set_attribute_uint64 (FileAttribute.TIME_MODIFIED, 1764900000, FileQueryInfoFlags.NONE); }
        catch (Error e) { error (e.message); }
        eq (video_modified (c).to_string () + " " + video_modified ("/none.mp4").to_string (), "1764900000 -1", "when a video was changed, to the second");
        var times = video_thumb_times (600000);
        eq ("%lld %lld %lld".printf (times[0], times[1], times[2]), "60000 200000 400000", "a tenth of the way in, then a third, then two thirds");
        eq (video_thumb_times (0).length.to_string () + video_thumb_times (-1)[0].to_string (), "10", "the start, when the length isn't known");
        int tw, th;
        int[] sizes = { 1920, 1080, 720, 1280, 320, 180, 100, 60, 4000, 10, 0, 0 };
        string fits = "";
        for (int i = 0; i < sizes.length; i += 2) { video_thumb_fit (sizes[i], sizes[i + 1], 256, out tw, out th); fits += "%dx%d ".printf (tw, th); }
        eq (fits.strip (), "256x144 144x256 256x144 100x60 256x1 256x256", "made to fit, the shape kept; a small one as it is");
        uint8[] black = new uint8[4 * 3 * 3];
        eq (video_frame_variety (black, 3, 3, 12, 4).to_string (), "0", "a black frame doesn't vary");
        uint8[] halves = new uint8[2 * 8];     // two rows of two RGB pixels, two bytes of padding each
        for (int i = 0; i < 6; i++) halves[i] = 255;
        halves[6] = 7; halves[7] = 7;          // padding, not counted
        eq ("%.0f".printf (video_frame_variety (halves, 2, 2, 8, 3)), "16256", "white over black: well above the flat mark");
        yes (video_frame_variety (halves, 2, 2, 8, 3) > VIDEO_FRAME_FLAT && video_frame_variety (black, 4, 4, 12, 3) == 0,
             "a frame's variety, and none from too few bytes");
        Posix.system ("rm -rf '%s'".printf (tmp));
    });

    return Test.run ();
}

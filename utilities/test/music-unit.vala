// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/music/library", () => {
        string[,] cases = {
            { "/m/Music/Kraftwerk/Radio-Activity/03 - Airwaves.flac", "3", "Airwaves", "Kraftwerk", "Radio-Activity" },
            { "/m/Music/Kraftwerk - Computer World/01. Pocket Calculator.mp3", "1", "Pocket Calculator", "Kraftwerk", "Computer World" },
            { "/m/Music/Mix/07 Laibach - Life Is Life.ogg", "7", "Life Is Life", "Laibach", "Mix" },
            { "/m/Music/song_title.opus", "0", "song title", UNKNOWN_ARTIST, LOOSE_TRACKS },
            { "/m/Music/Artist/Album/CD1-02 Second.flac", "2", "Second", "Artist", "Album" }
        };
        for (int i = 0; i < cases.length[0]; i++) {
            var t = track_from_path (cases[i, 0]);
            eq ("%d|%s|%s|%s".printf (t.number, t.title, t.artist, t.album), "%s|%s|%s|%s".printf (cases[i, 1], cases[i, 2], cases[i, 3], cases[i, 4]), "read from its path: " + cases[i, 0]);
        }
        var albums = group_albums ({ "/m/B/Second/02 b.mp3", "/m/B/Second/01 a.mp3", "/m/B/Second/notes.txt",
                                     "/m/A/First/10 ten.flac", "/m/A/First/2 two.flac", "/m/A/First/bonus.flac" }, (d) => null);
        eq (albums[0].title + "," + albums[1].title, "First,Second", "albums by artist");
        eq (albums[0].tracks[0].title + "," + albums[0].tracks[1].title + "," + albums[0].tracks[2].title, "two,ten,bonus", "numbered order, the rest last");
        eq (albums[0].artist + " " + albums[1].tracks.length.to_string (), "A 2", "the artist, and only music");
        yes (album_matches (albums[0], "two") && album_matches (albums[0], "first a") && !album_matches (albums[0], "first second") && album_matches (albums[1], "  "), "search: every word, songs too");
        var loose = loose_album ({ "/x/One - Song.mp3", "/y/Two - Other.mp3" });
        eq (loose.title + "|" + loose.artist + "|" + loose.tracks[1].number.to_string (), "Loaded tracks|Various artists|2", "loose tracks, in the order given");

        // two discs: in one folder (CD1-01, CD2-01), or a folder each (Album/CD1, Album/Disc 2)
        var d1 = track_from_path ("/m/Music/Artist/Album/CD1-02 Second.flac");
        var d2 = track_from_path ("/m/Music/Artist/Album/Disc 2/01 - Song B.flac");
        eq ("%d %d|%d %d %s %s %s".printf (d1.disc, d1.number, d2.disc, d2.number, d2.title, d2.artist, d2.album), "1 2|2 1 Song B Artist Album", "a disc from the name or its folder");
        var two = group_albums ({ "/m/Music/Band/Live/CD2-01 Song B.flac", "/m/Music/Band/Live/CD1-02 Song A.flac",
                                  "/m/Music/Band/Live/CD2-02 Encore.flac", "/m/Music/Band/Live/CD1-01 Intro.flac" }, (d) => null);
        var order = new StringBuilder ();
        foreach (var t in two[0].tracks) order.append (t.title + ",");
        eq (order.str, "Intro,Song A,Song B,Encore,", "two discs in one folder: the first, then the second");
        var split = group_albums ({ "/m/Music/Band/Live/CD2/01 Song B.flac", "/m/Music/Band/Live/CD1/01 Intro.flac" }, (d) => null);
        eq ("%d %s %s %s %s".printf (split.length, split[0].title, split[0].artist, split[0].tracks[0].title, track_label (split[0].tracks[1], 1, split[0].multi_disc ())),
            "1 Live Band Intro 2-01", "a folder per disc: one album");
        var own = group_albums ({ "/m/Music/CD1/01 a.flac" }, (d) => null);
        eq (own[0].title + " " + track_label (own[0].tracks[0], 0, own[0].multi_disc ()), "CD1 1", "a CD1 folder in the Music folder is an album of its own");
        var guest = group_albums ({ "/m/Music/Singer - Record/01 - Opening.flac", "/m/Music/Singer - Record/02 - Singer feat. Guest - Duet.flac" }, (d) => null);
        eq (guest[0].artist, "Singer", "a guest on one song leaves the album its artist's");

        string tmp = "";
        try { tmp = DirUtils.make_tmp ("music-XXXXXX"); } catch (Error e) { error (e.message); }
        var dir = Path.build_filename (tmp, "Band", "Record");
        DirUtils.create_with_parents (dir, 0755);
        DirUtils.create_with_parents (Path.build_filename (tmp, "Podcasts", "Show"), 0755);
        foreach (var n in new string[] { "Band/Record/01 a.mp3", "Band/Record/back.jpg", "Podcasts/Show/ep.mp3", ".hidden.mp3" }) {
            try { FileUtils.set_contents (Path.build_filename (tmp, n), ""); } catch (Error e) { error (e.message); }
        }
        eq (Path.get_basename (find_cover (dir)), "back.jpg", "the only picture is the cover");
        try { FileUtils.set_contents (Path.build_filename (dir, "Folder.PNG"), ""); } catch (Error e) { }
        eq (Path.get_basename (find_cover (dir)), "Folder.PNG", "folder.* before others");
        try { FileUtils.set_contents (Path.build_filename (dir, "cover.jpg"), ""); } catch (Error e) { }
        eq (Path.get_basename (find_cover (dir)), "cover.jpg", "cover.* first");
        yes (find_cover (Path.build_filename (dir, "none")) == null, "no folder, no cover");
        var files = music_files_in (tmp);
        eq (files.length.to_string () + Path.get_basename (files[0]), "101 a.mp3", "the library leaves out hidden files and Podcasts");
        // music on another drive, linked in; a link back up doesn't loop, and a folder linked twice is read once
        string other = "";
        try { other = DirUtils.make_tmp ("music-other-XXXXXX"); } catch (Error e) { error (e.message); }
        DirUtils.create_with_parents (Path.build_filename (other, "Elsewhere"), 0755);
        try { FileUtils.set_contents (Path.build_filename (other, "Elsewhere", "01 o.mp3"), ""); } catch (Error e) { error (e.message); }
        FileUtils.symlink (Path.build_filename (other, "Elsewhere"), Path.build_filename (tmp, "Elsewhere"));
        FileUtils.symlink (tmp, Path.build_filename (dir, "up"));
        FileUtils.symlink (dir, Path.build_filename (tmp, "Record again"));
        var linked = music_files_in (tmp);
        string[] names = {};
        foreach (var f in linked) names += Path.get_basename (f);
        eq ("%d %s".printf (linked.length, string.joinv (",", names).contains ("01 o.mp3") ? "o" : "-"), "2 o", "links followed, each folder once");
        eq (music_files_in (tmp, 1).length.to_string (), "1", "no more than the most asked for");
        Posix.system ("rm -rf '%s' '%s'".printf (tmp, other));
    });

    Test.add_func ("/music/queue", () => {
        var list = new GenericArray<Track> ();
        for (int i = 0; i < 5; i++) { var t = new Track (); t.title = "t%d".printf (i); list.add (t); }
        var q = new PlayQueue ();
        q.load (list, 2);
        eq (q.current.title + " " + q.track_text (), "t2 03/05", "starts where asked");
        // one call a line: C leaves the order of calls inside one expression open
        var n1 = q.next ();
        var n2 = q.next ();
        var n3 = q.next ();
        eq (n1.title + n2.title + (n3 == null ? "end" : "more"), "t3t4end", "to the end, then stops");
        q.repeat = "all";
        eq (q.after_end ().title, "t0", "repeat all goes round");
        q.repeat = "one";
        var a1 = q.after_end ();
        var a2 = q.next ();
        eq (a1.title + a2.title, "t0t1", "repeat one: again when it ends, on with Next");
        q.repeat = "off";
        var extra = new Track (); extra.title = "x";
        q.put_next (extra);
        var x1 = q.next ();
        var x2 = q.next ();
        eq (x1.title + x2.title, "xt2", "a song put next, then the disc goes on");
        eq (q.previous ().title, "t1", "previous");
        q.set_shuffle (true, 42);
        eq (q.current.title, "t1", "shuffling keeps the one playing first");
        var seen = new HashTable<string, bool> (str_hash, str_equal);
        seen.insert (q.current.title, true);
        for (int i = 0; i < 4; i++) { var n = q.next (); if (n != null) seen.insert (n.title, true); }
        eq (seen.size ().to_string (), "5", "shuffled, each once");
        eq (lcd_time (102000) + " " + lcd_time (3785000), "01:42 63:05", "the deck's time");
        var empty = new PlayQueue ();
        empty.load (new GenericArray<Track> ());
        eq (empty.track_text () + (empty.next () == null ? " none" : ""), "--/-- none", "nothing loaded");

        // tags read while the disc plays: their order, and the song playing kept
        var tagged = new GenericArray<Track> ();
        string[] named = { "Alpha", "Mid", "Zeta" };
        int[] tag_numbers = { 2, 3, 1 };
        for (int i = 0; i < 3; i++) { var t = new Track (); t.title = named[i]; t.path = "/m/" + named[i] + ".flac"; tagged.add (t); }
        var tq = new PlayQueue ();
        tq.load (tagged, 0);
        for (int i = 0; i < 3; i++) tagged[i].number = tag_numbers[i];
        tq.sort_tracks ();
        var after = tq.next ();
        eq ("%s %s %s %s".printf (tagged[0].title, tq.track_text (), after.title, tq.previous ().title), "Zeta 03/03 Mid Alpha", "in tag order, the song playing kept");
        var sq = new PlayQueue ();
        sq.shuffle = true;
        var mixed = new GenericArray<Track> ();
        for (int i = 0; i < 4; i++) { var t = new Track (); t.title = "s%d".printf (i); t.number = 4 - i; mixed.add (t); }
        sq.load (mixed, 1, 7);
        Track[] before = {};
        foreach (var i in sq.order) before += mixed[i];
        sq.sort_tracks ();
        Track[] now_order = {};
        foreach (var i in sq.order) now_order += mixed[i];
        yes (before[0] == now_order[0] && before[1] == now_order[1] && before[3] == now_order[3] && sq.current.title == "s1", "shuffled: the same order and song after sorting");

        // songs that won't play are skipped, until each has failed
        var bad = new PlayQueue ();
        bad.load (list, 0);
        var f1 = bad.after_failure ();
        var f2 = bad.after_failure ();
        bad.played ();
        var f3 = bad.after_failure ();
        eq (f1.title + f2.title + f3.title, "t1t2t3", "a failed song skipped, the count forgotten once one plays");
        var f4 = bad.after_failure ();
        var f5 = bad.after_failure ();
        var f6 = bad.after_failure ();
        var f7 = bad.after_failure ();
        eq ((f4 != null ? f4.title : "-") + (f5 == null && f6 == null && f7 == null ? " stop" : " more"), "t4 stop", "every song on the disc failed: stop");
        var single = new GenericArray<Track> ();
        single.add (list[0]);
        var one_q = new PlayQueue ();
        one_q.repeat = "all";
        one_q.load (single, 0);
        yes (one_q.after_failure () == null, "one song that won't play, repeating: stop");
    });

    Test.add_func ("/music/podcasts", () => {
        var feed = """<?xml version="1.0"?><rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
          <channel><title>The Organiser&apos;s Hour</title><link>https://o.example</link>
          <itunes:author>Local 12</itunes:author><description><![CDATA[<p>Talk about <b>organising</b>.</p>]]></description>
          <image><url>https://o.example/small.png</url></image><itunes:image href="https://o.example/big.png"/>
          <item><title>Ep. 1</title><guid>e1</guid><pubDate>Mon, 01 Dec 2026 09:00:00 GMT</pubDate>
            <enclosure url="https://o.example/1.mp3?x=1" length="1234" type="audio/mpeg"/><itunes:duration>1:02:03</itunes:duration></item>
          <item><title>Ep. 2</title><guid>e2</guid><pubDate>Thu, 04 Dec 2026 09:00:00 -0500</pubDate>
            <enclosure url="https://o.example/2.m4a" type="audio/x-m4a"/><itunes:duration>2730</itunes:duration></item>
          <item><title>No sound</title><guid>e3</guid></item>
          </channel></rss>""";
        var p = parse_feed (feed, "https://o.example/feed");
        yes (p != null, "a feed read");
        eq (p.title + "|" + p.author + "|" + p.image + "|" + p.description, "The Organiser's Hour|Local 12|https://o.example/big.png|Talk about organising.", "the podcast");
        eq (p.episodes.length.to_string () + " " + p.episodes[0].title, "2 Ep. 2", "episodes with sound, newest first");
        eq (p.episodes[1].length.to_string () + " " + p.episodes[0].length.to_string (), "3723000 2730000", "lengths");
        eq (p.episodes[0].date.to_string (), new DateTime.utc (2026, 12, 4, 14, 0, 0).to_unix ().to_string (), "a date with its zone");
        eq (rss_date ("Sun, 30 Nov 2026 23:15:00 EST").to_string (), new DateTime.utc (2026, 12, 1, 4, 15, 0).to_unix ().to_string (), "a US zone");
        eq (rss_date ("nonsense").to_string (), "0", "not a date");
        yes (parse_feed ("<html><body>no</body></html>", "x") == null, "not a feed");
        var local = parse_feed (feed.replace ("https://o.example/2.m4a", "file:///home/someone/secret.m4a"), "https://o.example/feed");
        eq (local.episodes.length.to_string () + " " + local.episodes[0].title, "1 Ep. 1", "an episode that isn't on the web is left out");
        yes (web_address ("HTTPS://a.example/x") && !web_address ("file:///x") && !web_address ("cdda://1"), "web addresses only");

        var kept = new Podcast ();
        kept.feed = p.feed;
        var first_new = merge_feed (kept, p, true);
        eq (first_new.to_string () + (kept.episodes[1].fresh ? "f" : "s"), "1s", "a first read: only the newest is new");
        kept.episodes[0].position = 60000;
        kept.episodes[1].file = "/m/Podcasts/x.mp3";
        var again = parse_feed (feed.replace ("<item><title>Ep. 1</title>", "<item><title>Ep. 3</title><guid>e9</guid><pubDate>Fri, 05 Dec 2026 09:00:00 GMT</pubDate><enclosure url=\"https://o.example/3.mp3\"/></item><item><title>Ep. 1</title>"), p.feed);
        var then_new = merge_feed (kept, again, false);
        eq (then_new.to_string () + " " + kept.episodes[0].title, "1 Ep. 3", "a new episode comes in as new");
        eq (kept.find ("e2").position.to_string () + " " + kept.find ("e1").file, "60000 /m/Podcasts/x.mp3", "what was known keeps its state");
        eq (to_download (kept).length.to_string (), "2", "the newest not heard nor downloaded, to download");
        kept.auto_download = false;
        eq (to_download (kept).length.to_string (), "0", "unless the podcast says not to");
        eq (Path.get_basename (episode_path (kept, kept.find ("e1"), "/m")), "2026-12-01 Ep. 1.mp3", "where an episode goes");
        eq (episode_file_name ("a/b:c?"), "a b c", "a safe name");

        var one = new GenericArray<Podcast> ();
        one.add (kept);
        var opml = make_opml (one);
        var feeds = parse_opml (opml + "");
        eq (string.joinv (",", feeds), "https://o.example/feed", "a list exported and read back");
        eq (parse_opml ("<opml><body><outline text=\"g\"><outline xmlUrl=\"https://a/f\"/><outline xmlUrl=\"https://a/f\"/><outline xmlUrl=\"file:///x\"/></outline></body></opml>").length.to_string (), "1", "nested lists, each feed once, web addresses only");

        eq (index_search_url ("https://gpodder.net/", "tenants union"), "https://gpodder.net/search.json?q=tenants%20union&scale_logo=64", "the index's search");
        var hits = parse_index ("[{\"url\":\"https://a/feed\",\"title\":\"A\",\"subscribers\":5,\"scaled_logo_url\":\"https://a/l.png\"},{\"url\":\"https://b/feed\",\"title\":\"B\",\"subscribers\":50},{\"url\":\"javascript:x\",\"title\":\"bad\"}]");
        eq (hits.length.to_string () + hits[0].title + hits[1].logo, "2Bhttps://a/l.png", "the index's answers: feeds only, most followed first");

        string tmp = "";
        try { tmp = DirUtils.make_tmp ("pods-XXXXXX"); } catch (Error e) { error (e.message); }
        var s = new PodcastStore (Path.build_filename (tmp, "podcasts.json"));
        s.podcasts.add (kept);
        s.index = "https://my.example";
        s.save ();
        var s2 = new PodcastStore (s.file);
        s2.load ();
        eq ("%d %s %s %s".printf (s2.podcasts.length, s2.index, s2.podcasts[0].find ("e2").position.to_string (), s2.podcasts[0].auto_download ? "auto" : "by hand"), "1 https://my.example 60000 by hand", "kept");
        var c = s2.counts ();
        eq ("%d %d %d".printf (c[0], c[1], c[2]), "2 1 1", "new, in progress, downloaded");
        var mine = s2.episodes_of (s2.podcasts[0]);
        var owners = s2.owners ();
        eq ("%d %s %s %d".printf (mine.length, mine[0].title, owners.lookup (mine[2]) == s2.podcasts[0] ? "theirs" : "?", s2.episodes_of (null).length), "3 Ep. 3 theirs 3",
            "one podcast's episodes, newest first, and whose each is");
        eq (episode_day (new DateTime.now_local ().to_unix (), new DateTime.now_local ().to_unix ()), "today", "today");
        Posix.system ("rm -rf '%s'".printf (tmp));
    });

    // the emoji panel (Super+.): the list, finding, skin tones, and the ones used lately

    return Test.run ();
}

// SPDX-License-Identifier: GPL-3.0-or-later
// A DVD through Video's player (test/dvd.sh makes the disc): what the disc says of itself, its menu worked with the
// arrows and with the pointer, its chapters, its languages and its subtitles, seen in the frames.
using Utility;

Player player;
Gdk.Texture? shown;

void wait (int ms) {
    var loop = new MainLoop ();
    Timeout.add (ms, () => { loop.quit (); return Source.REMOVE; });
    loop.run ();
}
delegate bool Ask ();
void until (string what, Ask ask) {
    for (int i = 0; i < 100; i++) { if (ask ()) { print ("ok: %s\n", what); return; } wait (100); player.dvd.look (); }
    error ("%s: menu %s, chapter %d of %d, at %s of %s, sound %d of %d, words %d of %d", what, player.dvd.in_menu.to_string (), player.dvd.chapter,
        player.dvd.chapters, player.position_ms ().to_string (), player.length_ms.to_string (), player.current ("audio"), player.count ("audio"),
        player.current ("text"), player.count ("text"));
}

/// The pitch of what's heard, from how often the sound crosses nothing.
double pitch;
void listen () {
    try {
        var b = (Gst.Bin) Gst.parse_bin_from_description ("audioconvert ! audioresample ! audio/x-raw,format=S16LE,channels=1,rate=48000 ! appsink name=heard max-buffers=50 drop=true", true);
        var sink = (Gst.App.Sink) b.get_by_name ("heard");
        sink.emit_signals = true;
        int crossed = 0, heard = 0, last = 0;
        sink.new_sample.connect ((s) => {
            Gst.MapInfo map;
            var buf = s.pull_sample ().get_buffer ();
            if (!buf.map (out map, Gst.MapFlags.READ)) return Gst.FlowReturn.OK;
            for (int i = 0; i + 1 < map.data.length; i += 2) {
                int v = (int16) (map.data[i] | map.data[i + 1] << 8);
                if ((v >= 0) != (last >= 0)) crossed++;
                last = v;
                if (++heard == 24000) { pitch = crossed; crossed = heard = 0; }     // half a second, two crossings a turn
            }
            buf.unmap (map);
            return Gst.FlowReturn.OK;
        });
        player.bin.set ("audio-sink", b);
    } catch (Error e) { error ("%s", e.message); }
}

/// How much of a part of the picture (hundredths) is near a colour.
double share (int x0, int y0, int x1, int y1, int r, int g, int b) {
    if (shown == null) return 0;
    int w = shown.width, h = shown.height, n = 0, all = 0;
    var px = new uint8[w * h * 4];
    shown.download (px, w * 4);
    for (int y = h * y0 / 100; y < h * y1 / 100; y++) for (int x = w * x0 / 100; x < w * x1 / 100; x++) {
        int i = (y * w + x) * 4;                            // B8G8R8A8
        all++;
        if ((px[i] - b).abs () < 60 && (px[i + 1] - g).abs () < 60 && (px[i + 2] - r).abs () < 60) n++;
    }
    return (double) n / all;
}
bool ringed (int top, int foot) { return share (5, top, 60, foot, 255, 255, 0) > 0.03; }
bool words () { return share (10, 80, 90, 97, 255, 255, 255) > 0.01; }

int main (string[] args) {
    Gst.init (ref args);
    player = new Player ();
    if (player.paintable != null) { print ("SKIP: frames can't be read from GTK 4's own sink\n"); return 77; }
    listen ();
    player.frame.connect ((t) => shown = t);
    player.failed.connect ((why) => error ("couldn't play it: %s", why));
    player.lacking.connect ((what) => error ("%s", what));

    assert (dvd_at (args[1]));
    assert (dvd_name (args[1]) == args[2]);
    player.open (args[1], 0);
    until ("it opens on its menu", () => player.dvd.in_menu);
    until ("the first button is lit", () => ringed (24, 48) && !ringed (56, 79));
    player.dvd.press (Gst.Video.NavigationCommand.DOWN);
    until ("Down lights the second", () => ringed (56, 79) && !ringed (24, 48));
    player.dvd.press (Gst.Video.NavigationCommand.ACTIVATE);
    until ("Enter plays the second film", () => !player.dvd.in_menu && player.length_ms > 9000 && player.length_ms < 11000);
    player.dvd.menu ();
    until ("back to the menu", () => player.dvd.in_menu && ringed (24, 79));
    player.dvd.point (0.3, 0.36, false);
    until ("the pointer lights the first", () => ringed (24, 48));
    player.dvd.point (0.3, 0.36, true);
    until ("a click plays the first film", () => !player.dvd.in_menu && player.length_ms > 19000 && player.length_ms < 21000);
    until ("its chapters, languages and subtitles are known", () => player.dvd.chapters == 4 && player.count ("audio") == 2 && player.count ("text") == 2);
    assert (player.track_name ("audio", 0) == "English" && player.track_name ("audio", 1) == "French");
    assert (player.track_name ("text", 1) == "French");
    until ("the first language is heard", () => (pitch - 440).abs () < 20);
    player.choose ("text", 1);
    until ("subtitles on", () => player.subtitles_on && player.current ("text") == 1 && words ());
    int was = player.dvd.chapter;                          // (it reads a second ahead of the picture, so perhaps the second by now)
    player.dvd.step_chapter (1);
    until ("the next chapter, with them still on", () => player.dvd.chapter > was && player.position_ms () >= was * 5000 - 100 && words ());
    player.subtitles_on = false;
    until ("subtitles off", () => !player.subtitles_on && !words ());
    player.choose ("audio", 1);
    until ("the second language is", () => player.current ("audio") == 1 && (pitch - 880).abs () < 20);
    player.seek_to (2000);
    until ("back near the start", () => player.position_ms () < 5000 && player.dvd.chapter == 1);
    player.play_pause ();
    until ("paused", () => !player.playing);
    player.stop ();
    return 0;
}

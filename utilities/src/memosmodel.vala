// SPDX-License-Identifier: GPL-3.0-or-later
namespace Utility {

/// ~/Music/Voice Memos.
public string memos_folder () {
    return Path.build_filename (Environment.get_home_dir (), "Music", "Voice Memos");
}

/// The recording pipeline: the default microphone to Ogg Opus; -e finishes the file properly when it's stopped.
public string[] record_args (string file) {
    return { "-e", "-q", "autoaudiosrc", "!", "audioconvert", "!", "audioresample", "!", "opusenc", "bitrate=64000", "!",
             "oggmux", "!", "filesink", "location=" + file };
}

/// A memo's file name, from the time it was started: "Memo 2026-12-02 19-04-05.ogg".
public string memo_name (DateTime t) { return t.format ("Memo %Y-%m-%d %H-%M-%S.ogg"); }

/// A name a person typed, made safe for a file: no slashes or control characters.
public string safe_name (string name) {
    var sb = new StringBuilder ();
    unichar c;
    int i = 0;
    var s = name.strip ();
    while (s.get_next_char (ref i, out c)) if (c != '/' && c != 0 && !c.iscntrl ()) sb.append_unichar (c);
    var r = sb.str.strip ();
    return r == "." || r == ".." ? "" : r;
}

}

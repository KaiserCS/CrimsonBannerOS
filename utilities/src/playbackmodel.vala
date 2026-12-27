// SPDX-License-Identifier: GPL-3.0-or-later
namespace Utility {

/// A time on the deck: 0:07, 12:04, 1:04:51.
public string video_time_text (int64 ms) {
    if (ms < 0) ms = 0;
    int s = (int) (ms / 1000);
    if (s >= 3600) return "%d:%02d:%02d".printf (s / 3600, (s / 60) % 60, s % 60);
    return "%d:%02d".printf (s / 60, s % 60);
}

/// A total, in words: 41 min, 2 h 41 min.
public string video_total_text (int64 ms) {
    int m = (int) ((ms + 30000) / 60000);
    if (m < 60) return "%d min".printf (m);
    return m % 60 == 0 ? "%d h".printf (m / 60) : "%d h %d min".printf (m / 60, m % 60);
}

/// off → all → one → off.
public string video_next_repeat (string r) {
    return r == "off" ? "all" : r == "all" ? "one" : "off";
}

}

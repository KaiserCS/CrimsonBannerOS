// SPDX-License-Identifier: GPL-3.0-or-later
namespace Utility {

/// A stopwatch's time: minutes, seconds and hundredths ("03:07.25").
public string stopwatch_text (int64 usec) {
    int64 cs = usec / 10000;
    return "%02lld:%02lld.%02lld".printf (cs / 6000, (cs / 100) % 60, cs % 100);
}

/// A timer's time left, rounded up to the second ("04:59").
public string timer_text (int64 usec) {
    int64 secs = (usec + 999999) / 1000000;
    if (secs < 0) secs = 0;
    return "%02lld:%02lld".printf (secs / 60, secs % 60);
}

}

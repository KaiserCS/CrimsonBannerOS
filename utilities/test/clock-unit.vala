// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;

int main (string[] args) {
    Test.init (ref args);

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

    return Test.run ();
}

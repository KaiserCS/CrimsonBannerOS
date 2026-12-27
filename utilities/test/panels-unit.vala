// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/panels/emoji", () => {
        string tsv = "";
        try { FileUtils.get_contents (Environment.get_variable ("EMOJI_TSV"), out tsv); } catch (Error e) { Test.message ("%s", e.message); Test.fail (); return; }
        var all = Emoji.parse (tsv);
        yes (all.length > 1800, "the whole of Unicode's list");
        int ours = 0;
        foreach (var e in all) {
            if (e.ours) ours++;
            yes (e.name != "" && e.group in Emoji.GROUPS, e.text + " has a name and a group that is shown");
        }
        yes (ours > 90, "with our own drawings marked");
        yes (Emoji.search (all, "heart")[0].name.has_suffix (" heart"), "a heart before the faces with hearts for eyes");
        eq (Emoji.search (all, "Solidarity")[0].text, "✊", "found by what it means");
        eq (Emoji.search (all, "red fla")[0].text, "🚩", "two words, the last half typed");
        eq (Emoji.search (all, "sickle")[0].text, "☭", "the hammer and sickle, which Unicode's list lacks");
        eq (Emoji.search (all, "norw")[0].text, "🇳🇴", "a country's flag");
        eq (Emoji.search (all, "🚀")[0].name, "rocket", "one pasted finds itself");
        yes (Emoji.search (all, "zzqx").length == 0 && Emoji.search (all, " - ").length == 0, "nothing for nonsense");
        eq (Emoji.toned (Emoji.search (all, "raised fist")[0], 3), "✊🏽", "a skin tone");
        eq (Emoji.toned (Emoji.search (all, "victory hand")[0], 1), "✌🏻", "in place of the variation selector");
        eq (Emoji.toned (Emoji.search (all, "woman astronaut")[0], 5), "👩🏿‍🚀", "on the person, not what they do");
        eq (Emoji.toned (Emoji.search (all, "rocket")[0], 5), "🚀", "and only where there is one");

        var file = Path.build_filename (Environment.get_tmp_dir (), "emoji-%d".printf ((int) Posix.getpid ()));
        var r = new Emoji.Recent (file);
        yes (r.texts.length == 0 && r.tone == 0, "nothing at first");
        r.used ("😀"); r.used ("🚩"); r.used ("😀");
        r.choose_tone (4);
        r = new Emoji.Recent (file);
        eq (string.joinv ("", r.texts), "😀🚩", "kept, the newest first and each once");
        yes (r.tone == 4, "and the tone");
        for (int i = 0; i < 60; i++) r.used ("e%d".printf (i));
        yes (r.texts.length == Emoji.Recent.MAX && r.texts[0] == "e59", "no more than fit");
        r.clear ();
        r = new Emoji.Recent (file);
        yes (r.texts.length == 0 && r.tone == 4, "forgotten when asked, the tone stays");
        try { FileUtils.set_contents (file, "tone 99\n\xff\xfe"); } catch (Error e) { Test.fail (); }
        yes (new Emoji.Recent (file).texts.length == 0, "a spoilt file is only an empty list");
        FileUtils.unlink (file);
    });

    // the shell's panels (crimson-panels): Ctrl+Alt+Delete's choices, the clock's month, times, copies and volume
    Test.add_func ("/panels/model", () => {
        eq (string.joinv (",", Panels.power_labels (true)), "Lock,Log off,Restart,Shut down,Task Manager", "the session's menu");
        eq (Panels.power_labels (false)[3], "Close Crimson Banner OS", "on another desktop, Shut down only closes it");
        eq (string.joinv (",", Panels.POWER_ACTIONS), "lock,logoff,restart,shutdown,taskmgr", "what each choice does");
        yes (Panels.known ("calendar") && !Panels.known ("terminal"), "only its own panels");
        yes (Panels.canonical ("notifications") == "sidebar" && Panels.canonical ("calendar") == "sidebar"
             && Panels.canonical ("quick") == "sidebar" && Panels.canonical ("power") == "power",
             "Quick Settings', the clock's and the bell's old panels open the sidebar");
        yes (Panels.title_of ("calendar") == Panels.title_of ("sidebar"), "one window, one title");
        yes (Panels.app_of ("Messenger · Comrade Ana") == "Messenger" && Panels.subject_of ("Messenger · Comrade Ana") == "Comrade Ana",
             "a title is split into its program and its subject");
        yes (Panels.app_of ("Software Updates") == "Software Updates" && Panels.subject_of ("Software Updates") == "",
             "a title that's only the program");
        // Thursday 10 December 2026: its week from Monday 7th, or from Sunday 6th
        var wk = Panels.week_days (new DateTime.local (2026, 12, 10, 9, 0, 0), 1);
        yes (wk.length == 7 && wk[0].get_day_of_month () == 7 && wk[6].get_day_of_month () == 13, "the week, Monday first");
        var wk7 = Panels.week_days (new DateTime.local (2026, 12, 10, 9, 0, 0), 7);
        yes (wk7[0].get_day_of_month () == 6 && wk7[0].get_day_of_week () == 7, "the week, Sunday first");
        var edge = Panels.week_days (new DateTime.local (2027, 1, 1, 9, 0, 0), 1);
        yes (edge[0].get_month () == 12 && edge[0].get_day_of_month () == 28 && edge[6].get_day_of_month () == 3, "a week across the new year");
        var order = Panels.group_order ({ "messenger", "", "messenger", "calendar", "" },
                                        { "Messenger · Ana", "Steam · Sale", "Messenger · Ben", "Calendar · Meeting", "Steam · Update" });
        yes (order.length == 3 && order[0] == "messenger" && order[1] == "Steam" && order[2] == "calendar",
             "grouped by program, newest group first: %s".printf (string.joinv (",", order)));
        // November 2026 begins on a Sunday: six weeks, from the 1st (Sunday first) or Monday 26 October
        var sun = Panels.page_days (2026, 11, 7);
        eq ("%d %s %s".printf (sun.length, date_key (sun[0]), date_key (sun[41])), "42 2026-11-01 2026-12-12", "a week from Sunday");
        var mon = Panels.page_days (2026, 11, 1);
        eq (date_key (mon[0]), "2026-10-26", "the week before, from its Monday");
        for (int i = 0; i < 42; i += 7) yes (mon[i].get_day_of_week () == 1, "every row starts on Monday");
        eq ("%d %d".printf (Panels.week_order (7)[0], Panels.week_order (7)[6]), "7 6", "Sunday to Saturday");
        eq ("%d %d %d".printf (Panels.first_weekday ("en_US.UTF-8"), Panels.first_weekday ("de_DE.UTF-8"), Panels.first_weekday (null)), "7 1 1",
            "the week starts where the person lives");
        var now = new DateTime.local (2026, 12, 9, 15, 0, 0);
        eq (Panels.when (new DateTime.local (2026, 12, 9, 9, 5, 0).to_unix (), now, true), "09:05", "today: its time");
        eq (Panels.when (new DateTime.local (2026, 12, 8, 9, 5, 0).to_unix (), now, true).has_suffix ("8 Dec").to_string (), "true", "before: its day");
        // GLib pads a single-digit hour or day with a figure space (U+2007), which strip () leaves: a digit-wide gap
        var morning = Panels.when (new DateTime.local (2026, 12, 9, 9, 5, 0).to_unix (), now, false);
        yes (morning.has_prefix ("9:05") && !("\u2007" in morning), "a 12-hour time has no padding before its hour");
        yes (!("\u2007" in Panels.when (new DateTime.local (2026, 12, 8, 9, 5, 0).to_unix (), now, true)), "nor a day before 10");
        eq (Panels.preview ("  a\r\nb  "), "a\nb", "trimmed, no carriage returns");
        yes (Panels.preview (string.nfill (300, 'x')).char_count () == 221, "long copies end in an ellipsis");
        eq (Panels.volume_of ("Volume: front-left: 42598 /  65% / -11.23 dB,   front-right: 42598 /  65% / -11.23 dB").to_string (), "65", "pactl's volume");
        eq (Panels.volume_of ("nothing").to_string (), "-1", "no volume");
        yes (Panels.muted_of ("Mute: yes\n") && !Panels.muted_of ("Mute: no"), "pactl's mute");
    });

    // the panels' glass, and where sound plays (pactl --format=json list sinks, as PipeWire's pipewire-pulse writes it)
    Test.add_func ("/panels/glass-and-outputs", () => {
        eq ("%d %d %d %d".printf (Panels.glass_alpha (30), Panels.glass_alpha (60), Panels.glass_alpha (100), Panels.glass_alpha (5)),
            "65 80 100 65", "halfway from the taskbar's opacity to solid, never under its 30%");
        var sinks = """[
          {"index": 52, "name": "alsa_output.pci-0000_00_1f.3.analog-stereo", "description": "Built-in Audio Analog Stereo",
           "active_port": "analog-output-headphones", "properties": {"device.form_factor": "internal", "device.bus": "pci"},
           "ports": [{"name": "analog-output-speaker", "description": "Speakers", "type": "Speaker", "availability": "availability unknown"},
                     {"name": "analog-output-headphones", "description": "Headphones", "type": "Headphones", "availability": "available"},
                     {"name": "analog-output-lineout", "description": "Line Out", "type": "Line", "availability": "not available"}]},
          {"index": 60, "name": "alsa_output.pci-0000_01_00.1.hdmi-stereo", "description": "GA102 HDMI",
           "active_port": "hdmi-output-0", "properties": {"device.bus": "pci"},
           "ports": [{"name": "hdmi-output-0", "description": "HDMI / DisplayPort", "type": "HDMI", "availability": "available"}]},
          {"index": 71, "name": "bluez_output.00_1B_66_A1_B2_C3.1", "description": "WH-1000XM4",
           "properties": {"device.bus": "bluetooth"}, "ports": []},
          {"index": 0, "name": "auto_null", "description": "Dummy Output", "ports": []},
          "not a sink"
        ]""";
        var outs = Panels.outputs_of (sinks, "alsa_output.pci-0000_00_1f.3.analog-stereo");
        eq ("%d".printf (outs.length), "4", "the laptop's two plugged-in ports, the screen and the headphones; no stand-in, no unplugged line out");
        eq ("%s|%s|%s|%s".printf (outs[0].label, outs[0].detail, outs[0].port, outs[0].icon),
            "Speakers|Built-in Audio Analog Stereo|analog-output-speaker|audio-speakers-symbolic", "a port: its name over its device's");
        yes (!outs[0].current && outs[1].current && outs[1].icon == "audio-headphones-symbolic",
             "the default sink's active port is the one chosen");
        eq ("%s|%s|%s|%s".printf (outs[2].label, outs[2].detail, outs[2].port, outs[2].icon),
            "GA102 HDMI||" + "|video-display-symbolic", "a sink with one port: the sink, no port to set");
        yes (!outs[2].current && outs[3].icon == "bluetooth-symbolic" && outs[3].label == "WH-1000XM4", "Bluetooth");
        eq (string.joinv (";", Panels.switch_commands (outs[0])),
            "set-sink-port\talsa_output.pci-0000_00_1f.3.analog-stereo\tanalog-output-speaker;set-default-sink\talsa_output.pci-0000_00_1f.3.analog-stereo",
            "a port, then its sink as the default");
        eq (string.joinv (";", Panels.switch_commands (outs[3])), "set-default-sink\tbluez_output.00_1B_66_A1_B2_C3.1", "a sink alone");
        eq ("%d %d".printf (Panels.outputs_of ("", "x").length, Panels.outputs_of ("{\"name\": 1}", "x").length), "0 0", "nothing readable: none");
        eq (Panels.output_icon ("headset-output", "", "usb"), "audio-headset-symbolic", "a headset");
    });

    return Test.run ();
}

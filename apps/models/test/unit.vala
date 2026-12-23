// SPDX-License-Identifier: GPL-3.0-or-later
// Models' library and words without GTK: discover read, each model listed once, the sentences, and the answers kept
// in memory.
using Models;

Json.Object parse (string text) {
    var p = new Json.Parser ();
    try { p.load_from_data (text); } catch (Error e) { assert_not_reached (); }
    return p.get_root ().get_object ();
}

const string DISCOVER = """{"id":"d","event":"done","protocol":1,"tasks":["discover","ask","download"],"runtime":true,
 "isolation":"bubblewrap","free":62700000000,"memory":15600000000,"cores":8,
 "models":[{"id":"Qwen3-0.6B-Q8_0","name":"Qwen3 0.6B","size":639446688,"source":"qwen","verified":true,
            "sha256":"9465","added":"2026-12-16"},
           {"id":"Local - mistral","name":"mistral","size":4100000000,"source":"your-file","verified":false,
            "added":"2026-12-16","original":"mistral.gguf"}],
 "catalog":[{"id":"Qwen3-0.6B-Q8_0","name":"Qwen3 0.6B","quant":"Q8_0","licence":"Apache-2.0","about":"Small.",
             "size":639446688,"sha256":"9465","url":"https://x/resolve/abc/Qwen3-0.6B-Q8_0.gguf","revision":"abc",
             "partial":0,"installed":true},
            {"id":"Qwen3-1.7B-Q8_0","name":"Qwen3 1.7B","quant":"Q8_0","licence":"Apache-2.0","about":"Steadier.",
             "size":1834426016,"sha256":"061b","url":"u","revision":"r","partial":700000000,"installed":false},
            {"id":"Qwen3-4B-Q4_K_M","name":"Qwen3 4B","size":"not a number","partial":0},
            {"id":"Converted","name":"Converted","publisher":"ggml-org","retired":false},
            {"id":"Old","name":"Old","retired":true,"partial":0}, {"id":"Older","name":"Older","retired":true,"partial":5},
            {"name":"no id"}, 5]}""";

void test_discover () {
    var lib = Library.from_event (parse (DISCOVER));
    assert (lib != null);
    assert (lib.runtime);
    assert (lib.free == 62700000000 && lib.memory == 15600000000 && lib.cores == 8);
    assert (lib.models.length == 2);
    assert (lib.catalog.length == 6);
    assert (lib.entry ("Qwen3-0.6B-Q8_0").publisher == "Qwen");
    assert (lib.entry ("Converted").publisher == "ggml-org");
    assert (lib.entry ("Qwen3-4B-Q4_K_M").size == 0);
    var m = lib.model ("Local - mistral");
    assert (m.original == "mistral.gguf" && m.added == "2026-12-16");
    // each model once: the installed one isn't offered again
    var offered = lib.to_download ();
    assert (offered.length == 4);
    // a retired model only while its download is waiting to be finished
    assert (offered[3].id == "Older");
    assert (offered[0].id == "Qwen3-1.7B-Q8_0");
    assert (Library.from_event (parse ("""{"event":"done","protocol":2}""")) == null);
    // a helper from before the catalogue still gives a library
    var old = Library.from_event (parse ("""{"event":"done","protocol":1,"models":[]}"""));
    assert (old != null && old.catalog.length == 0 && old.cores == 1);
}

void test_words () {
    assert (Words.size (639446688) == "639 MB");
    assert (Words.size (1834426016) == "1.8 GB");
    assert (Words.size (512) == "512 bytes");
    assert (Words.licence ("Apache-2.0") == "Apache 2.0 licence");
    assert (Words.date ("2026-12-16") == "16 December 2026");
    assert (Words.date ("nonsense") == "");
    var lib = Library.from_event (parse (DISCOVER));
    var q = lib.model ("Qwen3-0.6B-Q8_0");
    assert (Words.provenance (q, lib.entry (q.id)) == "From Qwen, and matches the SHA-256 they published. Apache 2.0 licence, Q8_0.");
    assert (Words.provenance (q, lib.entry ("Converted")) == "Qwen's model, converted by ggml-org, and matches the SHA-256 they published.");
    lib.entry ("Converted").abliterated_by = "huihui-ai";
    assert (Words.provenance (q, lib.entry ("Converted")).has_prefix ("Qwen's model, changed by huihui-ai to seldom refuse and converted by ggml-org, and matches"));
    lib.entry ("Converted").maker = "Google";
    assert (Words.provenance (q, lib.entry ("Converted")).has_prefix ("Google's model, changed by huihui-ai"));
    lib.entry ("Converted").abliterated_by = "";
    lib.entry ("Converted").publisher = "google";
    assert (Words.provenance (q, lib.entry ("Converted")) == "From Google, and matches the SHA-256 they published.");
    assert (Words.badge (q) == "Verified");
    q.verified = false;
    assert (Words.badge (q) == "Doesn't match");
    assert (Words.provenance (q, null).contains ("no longer matches"));
    var mine = lib.model ("Local - mistral");
    assert (Words.provenance (mine, null) == "Added from your own file, mistral.gguf, on 16 December 2026. No publisher's digest to check it against, so only use it if you trust where it came from.");
    assert (Words.badge (mine) == "Your file");
    mine.original = "";
    mine.added = "";
    assert (Words.provenance (mine, null).has_prefix ("Added from your own file. No publisher's"));
    var e = lib.entry ("Qwen3-1.7B-Q8_0");
    assert (Words.offer (e, false) == "Steadier. 700 MB of 1.8 GB downloaded so far.");
    assert (Words.offer (e, true) == "Steadier.");
    assert (Words.progress ("downloading", 1100000000, 2500000000, 4200000) == "1.1 GB of 2.5 GB · 4.2 MB a second · about 6 minutes left");
    assert (Words.progress ("downloading", 0, 2500000000, 0) == "0 bytes of 2.5 GB");
    assert (Words.progress ("checking", 50, 100, 0) == "Checking it against the published SHA-256… 50%");
    assert (Words.time_left (100, 1000) == "less than a minute left");
    assert (Words.time_left (3600 * 1000 + 600 * 1000, 1000) == "about 1 hour 10 minutes left");
    assert (Words.time_left (100, 0) == "");
    assert (Words.count_words ("  Stock on hand\nlets supply ") == 5);
    assert (Words.answer_caption (64, 14.2, 87) == "64 words in 14 seconds · 6.1 tokens a second");
    assert (Words.answer_caption (6, 0.01, 7) == "6 words in less than a second");
}

void test_answer () {
    var a = new Answer ("q", "Qwen3 0.6B", "Why?");
    assert (a.who ().has_prefix ("Loading Qwen3 0.6B…"));
    assert (a.badge () == null);
    a.add ("Stock ");
    a.add ("on hand");
    assert (a.state == AnswerState.WRITING);
    assert (a.who () == "Qwen3 0.6B is writing on this computer… 3 words");
    a.finish (AnswerState.STOPPED);
    assert (a.shown () == "Stock on hand…");
    assert (a.badge () == "Incomplete");
    assert (a.note () == "You stopped this answer after 3 words. What's there is unfinished.");
    assert (a.who ().has_prefix ("Written by Qwen3 0.6B on this computer at "));
    var f = new Answer ("q", "Qwen3 0.6B", "Why?");
    f.finish (AnswerState.FAILED, "Install llama.cpp.");
    assert (f.badge () == "Not answered" && f.note () == "Install llama.cpp." && f.shown () == "");
    var d = new Answer ("q", "Qwen3 0.6B", "Why?");
    d.add ("Fine.");
    d.finish (AnswerState.DONE);
    assert (d.shown () == "Fine." && d.badge () == null);
    assert (d.announcement () == "Answer from Qwen3 0.6B, 1 word");
}

void test_answers_kept () {
    var kept = new Answers ();
    int gone = 0;
    kept.removed.connect (() => gone++);
    for (int i = 0; i < Answers.LIMIT + 3; i++) kept.add (new Answer ("q", "Q", "question %d".printf (i)));
    assert (kept.list.length == Answers.LIMIT);
    assert (kept.dropped == 3 && gone == 3);
    assert (kept.list[0].question == "question 3");
    kept.forget ();
    assert (kept.list.length == 0 && kept.dropped == 0 && gone == Answers.LIMIT + 3);

    // what goes with the next question: a model's finished answers, never the desktop's replies, newest first to fit
    var talk = new Answers ();
    foreach (string said in new string[] { "first", "battery", "stopped", "blank", "last" }) {
        var a = talk.add (new Answer ("q", "Q", said));
        if (said != "blank") a.add (said + " answer");
        a.desktop = said == "battery";
        a.finish (said == "stopped" ? AnswerState.STOPPED : AnswerState.DONE);
    }
    var history = talk.history ();
    assert (history.get_length () == 2);
    assert (history.get_object_element (0).get_string_member ("question") == "first");
    assert (history.get_object_element (1).get_string_member ("answer") == "last answer");
    var long = talk.add (new Answer ("q", "Q", "long"));
    long.add (string.nfill (Answers.ROOM - 10, 'x'));
    long.finish (AnswerState.DONE);
    assert (talk.history ().get_length () == 1);
    long.add (string.nfill (30, 'x'));
    assert (talk.history ().get_length () == 0);
}

void test_commands () {
    var instant = new DateTime.local (2026, 11, 8, 13, 52, 0);
    assert (Assistant.local_reply ("What time is it?", instant) == "It's 13:52.");
    assert (Assistant.local_reply ("What’s today's date?", instant).contains ("2026"));
    assert (Assistant.local_reply ("What time is it now?", instant) == "It's 13:52.");
    assert (Assistant.local_reply ("What time is it in Madrid?", instant) == null);
    assert (Assistant.desktop_reply ("How does rain form?", instant) == null);
    try {
        var root = DirUtils.make_tmp ("installed-apps-XXXXXX");
        var dir = Path.build_filename (root, "applications");
        DirUtils.create (dir, 0700);
        Environment.set_variable ("XDG_DATA_HOME", root, true);
        Environment.set_variable ("XDG_DATA_DIRS", root, true);
        string[] fixtures = { "Paint", "Weather", "System Settings", "Task Manager", "Firefox", "Hidden", "Double", "Double" };
        for (int i = 0; i < fixtures.length; i++) {
            var entry = "[Desktop Entry]\nType=Application\nName=%s\nExec=/usr/bin/true\n".printf (fixtures[i]);
            if (fixtures[i] == "Hidden") entry += "NoDisplay=true\n";
            FileUtils.set_contents (Path.build_filename (dir, "%d.desktop".printf (i)), entry);
        }
        assert (Assistant.desktop_reply ("Could you open Weather?", instant) == "Opened Weather.");
        assert (Assistant.desktop_reply ("Open up Paint", instant) == "Opened Paint.");
        assert (Assistant.desktop_reply ("Open the Weather app.", instant) == "Opened Weather.");
        assert (Assistant.desktop_reply ("Open Weather app", instant) == "Opened Weather.");
        assert (Assistant.desktop_reply ("Launch Settings", instant) == "Opened System Settings.");
        assert (Assistant.desktop_reply ("Start Task Manager.", instant) == "Opened Task Manager.");
        assert (Assistant.desktop_reply ("Open Firefox, please!", instant) == "Opened Firefox.");
        foreach (var bad in new string[] { "/bin/sh", "paint; id", "paint --help", "paint and files", "paint\nopen files",
                                        "unknown", "hidden", "double" }) {
            var reply = Assistant.desktop_reply ("Open " + bad, instant);
            assert (reply != null);
        }
        for (int i = 0; i < fixtures.length; i++) FileUtils.remove (Path.build_filename (dir, "%d.desktop".printf (i)));
        DirUtils.remove (dir);
        DirUtils.remove (root);
    } catch (Error e) { assert_not_reached (); }
}

void test_app_data () {
    try {
        var dir = DirUtils.make_tmp ("assistant-XXXXXX");
        var settings = Path.build_filename (dir, "settings.json");
        var cache = Path.build_filename (dir, "forecast-10.00_20.00.json");
        var events = Path.build_filename (dir, "events.json");
        var now = new DateTime.utc (2026, 11, 8, 13, 52, 0);
        int64 day = new DateTime.utc (2026, 11, 8, 0, 0, 0).to_unix ();
        FileUtils.set_contents (settings, """{"Temperature":"fahrenheit","Shown":"10.00_20.00"}""");
        assert (Assistant.forecast_reply (settings, dir, now.to_unix (), false).has_prefix ("Open Weather"));
        FileUtils.set_contents (cache, """{"Fetched":%lld,"Place":{"Name":"Leeds"},"Forecast":{
            "latitude":10,"longitude":20,"current":{"time":%lld,"temperature_2m":10,"weather_code":61},
            "daily":{"time":[%lld,%lld],"temperature_2m_max":[20,15],"temperature_2m_min":[5,0],
            "weather_code":[61,0],"precipitation_probability_max":[80,5]}}}""".printf (
                now.to_unix () - 120, now.to_unix () - 180, day, day + 86400));
        var today = Assistant.forecast_reply (settings, dir, now.to_unix (), false);
        assert (today.contains ("Leeds") && today.contains ("light rain") && today.contains ("50°") && today.contains ("80%"));
        var tomorrow = Assistant.forecast_reply (settings, dir, now.to_unix (), true);
        assert (tomorrow.contains ("tomorrow") && tomorrow.contains ("clear sky") && !tomorrow.contains ("50°"));
        assert (Assistant.forecast_reply (settings, dir, now.to_unix () + 86400, false).has_prefix ("Open Weather"));
        FileUtils.set_contents (settings, """{"Temperature":"celsius"}""");
        assert (Assistant.forecast_reply (settings, dir, now.to_unix (), false).contains ("10°"));
        FileUtils.set_contents (cache, "broken");
        assert (Assistant.forecast_reply (settings, dir, now.to_unix (), false).has_prefix ("Open Weather"));
        FileUtils.set_contents (events, """[{"Date":"2026-11-09","Time":"","Title":"Picnic"},
            {"Date":"2026-11-08","Time":"10:00","Title":"Over"},
            {"Date":"2026-11-08","Time":"15:00","Title":"Open Paint"}]""");
        assert (Assistant.next_event (events, now) == "Next in Calendar, today at 15:00, Open Paint.");
        assert (Assistant.next_event (events, now.add_hours (2)) == "Next in Calendar, tomorrow all day, Picnic.");
        assert (Assistant.next_event (events, now.add_hours (2), true) == "No more events in Calendar today.");
        FileUtils.set_contents (events, """[{"Date":"2026-11-08","Time":"","Title":"Solstice"},
            {"Date":"2026-11-08","Time":"16:00","Title":"Council"},{"Date":"2026-11-08","Time":"15:00","Title":"Dentist"},
            {"Date":"2026-11-09","Time":"09:00","Title":"Later"}]""");
        assert (Assistant.next_event (events, now) == "Next in Calendar, today at 15:00, Dentist.");
        assert (Assistant.next_event (events, now, true)
            == "Still on your calendar today: Solstice (all day), Dentist at 15:00, Council at 16:00.");
        FileUtils.remove (settings);
        FileUtils.remove (events);
        FileUtils.remove (cache);
        DirUtils.remove (dir);
    } catch (Error e) { assert_not_reached (); }
}

void test_alerts () {
    try {
        var dir = DirUtils.make_tmp ("alerts-XXXXXX");
        var settings = Path.build_filename (dir, "settings.json");
        var cache = Path.build_filename (dir, "forecast-1.json");
        int64 now = new DateTime.utc (2026, 11, 8, 13, 52, 0).to_unix ();
        int64 day = new DateTime.utc (2026, 11, 8, 0, 0, 0).to_unix ();
        const string FORECAST = """{"Fetched":%lld,"Place":{"Name":"Leeds"},"Forecast":{"latitude":10,"longitude":20,
            "daily":{"time":[%lld,%lld,%lld],"temperature_2m_max":[20,36,null],"temperature_2m_min":[5,12,-30],
            "weather_code":[%d,1,99],"wind_speed_10m_max":[%d,null,10],"precipitation_sum":[null,2,0]}}}""";
        assert (Assistant.alerts_reply (settings, dir, now).has_prefix ("Open Weather"));
        FileUtils.set_contents (settings, """{"Temperature":"celsius","Wind":"mph"}""");
        FileUtils.set_contents (cache, FORECAST.printf (now - 120, day, day + 86400, day + 172800, 95, 100));
        var reply = Assistant.alerts_reply (settings, dir, now);
        assert (reply.contains ("Leeds") && reply.contains ("today, thunderstorm and wind up to 62 mph"));
        assert (reply.contains ("tomorrow, heat up to 36°") && !reply.contains ("hail") && !reply.contains ("cold"));
        assert (reply.has_suffix ("Weather has no recent official alerts saved, so open it to check, or ask your weather service."));
        assert (Assistant.alerts_reply (settings, dir, now + 86400).has_prefix ("Open Weather"));
        FileUtils.set_contents (cache, FORECAST.printf (now - 120, day - 86400, day, day + 604800, 95, 100).replace ("36", "20"));
        reply = Assistant.alerts_reply (settings, dir, now);
        // only today is in this one, so nothing is said of tomorrow
        assert (reply.has_prefix ("Nothing severe for today in ") && reply.contains ("no recent official alerts"));
        FileUtils.set_contents (cache, "broken");
        assert (Assistant.alerts_reply (settings, dir, now).has_prefix ("Open Weather"));
        FileUtils.remove (settings);
        FileUtils.remove (cache);
        DirUtils.remove (dir);
    } catch (Error e) { assert_not_reached (); }
}

void test_official_alerts () {
    try {
        var dir = DirUtils.make_tmp ("official-XXXXXX");
        var settings = Path.build_filename (dir, "settings.json");
        var forecast = Path.build_filename (dir, "forecast-1.00_2.00.json");
        var file = Path.build_filename (dir, "alerts-1.00_2.00.json");
        int64 now = new DateTime.utc (2026, 11, 8, 13, 52, 0).to_unix ();
        int64 day = new DateTime.utc (2026, 11, 8, 0, 0, 0).to_unix ();
        const string KEPT = """{"Fetched":%lld,"Covered":true,"Alerts":{"features":[%s]}}""";
        const string ONE = """{"properties":{"id":"%s","status":"Actual","event":"%s","severity":"%s","ends":"2026-11-0%dT18:00:00+00:00"}}""";
        FileUtils.set_contents (settings, """{"Temperature":"celsius","Shown":"1.00_2.00"}""");
        var both = ONE.printf ("a", "Wind\\n Advisory.", "Moderate", 8) + "," + ONE.printf ("b", "Flood Warning", "Severe", 9)
            + "," + ONE.printf ("c", "Flood Warning", "Severe", 9) + "," + ONE.printf ("d", "Old Warning", "Extreme", 7);
        FileUtils.set_contents (file, KEPT.printf (now - 60, both));
        // with no forecast kept, still the alerts: the gravest first, the same words once, none that are over
        var reply = Assistant.alerts_reply (settings, dir, now);
        assert (reply.has_prefix ("Take care. Official alerts from the National Weather Service, checked "));
        assert (reply.has_suffix (": Flood Warning until tomorrow 18:00; Wind Advisory until 18:00. Open Weather for what to do."));
        reply = Assistant.alerts_reply (settings, dir, now + 7200);
        assert (reply.has_suffix ("Open Weather for what to do and to check for any since."));

        FileUtils.set_contents (forecast, """{"Fetched":%lld,"Place":{"Name":"Leeds"},"Forecast":{"latitude":1,"longitude":2,
            "daily":{"time":[%lld],"temperature_2m_max":[36],"temperature_2m_min":[5],"weather_code":[1]}}}""".printf (now - 60, day));
        reply = Assistant.alerts_reply (settings, dir, now);
        assert (reply.contains ("Flood Warning") && reply.has_suffix (" shows: today, heat up to 36°."));
        FileUtils.set_contents (file, KEPT.printf (now - 60, ""));
        reply = Assistant.alerts_reply (settings, dir, now);
        assert (reply.has_prefix ("No official alerts in force from the National Weather Service, checked ") && reply.contains ("36°"));
        // an old answer never says that there are none, and after a day it isn't used
        reply = Assistant.alerts_reply (settings, dir, now + 7200);
        assert (reply.has_prefix ("Weather last checked for official alerts ") && !reply.contains ("No official"));
        FileUtils.set_contents (file, KEPT.printf (now - 86400, both));
        reply = Assistant.alerts_reply (settings, dir, now);
        assert (!reply.contains ("Flood") && reply.contains ("no recent official alerts"));
        FileUtils.set_contents (file, """{"Fetched":%lld,"Covered":false,"Alerts":null}""".printf (now - 60));
        assert (Assistant.alerts_reply (settings, dir, now).contains ("no official alerts for this place"));
        foreach (var bad in new string[] { "broken", "[]", """{"Fetched":%lld}""".printf (now), KEPT.printf (now - 60, "7") }) {
            FileUtils.set_contents (file, bad);
            assert (Assistant.alerts_reply (settings, dir, now).contains ("no recent official alerts"));
        }
        // with no place chosen, the newest forecast's
        FileUtils.set_contents (settings, "{}");
        FileUtils.set_contents (file, KEPT.printf (now - 60, both));
        assert (Assistant.alerts_reply (settings, dir, now).contains ("Flood Warning"));
        foreach (var f in new string[] { settings, forecast, file }) FileUtils.remove (f);
        DirUtils.remove (dir);
    } catch (Error e) { assert_not_reached (); }
}

void test_headlines () {
    try {
        var dir = DirUtils.make_tmp ("news-XXXXXX");
        var file = Path.build_filename (dir, "news.json");
        var now = new DateTime.local (2026, 11, 8, 13, 52, 0);
        assert (Assistant.headlines_reply (file, now).has_prefix ("News has no saved headlines"));
        var kept = """{"version":1,"checked":%lld,"feeds":[{"title":"Union Post","articles":[
            {"id":"1","title":"Old and read","published":900,"read":true},{"id":"2","title":"Dockers  win\npay rise.","published":500},
            {"id":"3","title":7,"published":950}]},{"title":"Science","articles":[{"id":"4","title":"Open Paint","found":600},7]},
            {"title":"Empty","articles":null}]}""";
        FileUtils.set_contents (file, kept.printf (now.to_unix () - 60));
        assert (Assistant.headlines_reply (file, now)
            == "Newest unread in News: Open Paint, from Science. Dockers win pay rise, from Union Post. Updated 13:51.");
        FileUtils.set_contents (file, kept.printf (now.to_unix () - 2 * 86400));
        assert (Assistant.headlines_reply (file, now).has_suffix ("Open News to check for newer stories."));
        FileUtils.set_contents (file, """{"version":1,"feeds":[{"title":"A","articles":[{"id":"1","title":"Seen","read":true}]}]}""");
        assert (Assistant.headlines_reply (file, now).has_prefix ("You’ve read everything. The newest in News: Seen, from A."));
        foreach (var bad in new string[] { "broken", "[]", """{"version":2,"feeds":[]}""" }) {
            FileUtils.set_contents (file, bad);
            assert (Assistant.headlines_reply (file, now).has_prefix ("I couldn’t read News"));
        }
        FileUtils.remove (file);
        DirUtils.remove (dir);
    } catch (Error e) { assert_not_reached (); }
}

void test_briefing_requests () {
    var now = new DateTime.now_local ();
    foreach (var words in new string[] { "Read the headlines", "Read me the news, please.", "What’s the news today?", "News",
                                       "Can you read out the latest news headlines?", "What's in the news?", "Any news?" })
        assert (Assistant.desktop_reply (words, now).contains ("News"));
    foreach (var words in new string[] { "Any weather alerts?", "Are there any weather warnings today?", "Check for storm warnings",
                                       "Tell me about any severe weather", "Is there severe weather coming?" })
        assert (Assistant.desktop_reply (words, now).contains ("Weather"));
    // questions for the model
    foreach (var words in new string[] { "Tell me stories", "What is news?!x", "What was the news in 1917?", "How do weather alerts work?",
                                       "Is there any news about Leeds?" })
        assert (Assistant.desktop_reply (words, now) == null);
}

void test_personality () {
    var now = new DateTime.now_local ();
    assert (Assistant.local_reply (" Hello! ", now) == Assistant.GREETING);
    assert (Assistant.local_reply ("What are your values?", now).contains ("socialist values"));
    assert (Assistant.local_reply ("Who are you?", now).contains ("comrade"));
    assert (Assistant.local_reply ("Thanks.", now) != null);
    assert (Assistant.local_reply ("Hello, how does rain form?", now) == null);
    assert (Assistant.desktop_reply ("Hello, open Paint", now) == null);
    var req = Assistant.question ("chosen", "How does rain form?");
    assert (req.get_string_member ("task") == "ask" && req.get_string_member ("model") == "chosen");
    assert (req.get_boolean_member ("assistant"));
    assert (req.get_string_member ("prompt") == "How does rain form?");
    assert (req.get_int_member ("max_tokens") == 256);
}

void test_open_questions () {
    // Not app names: these go on to the model.
    var now = new DateTime.now_local ();
    foreach (var words in new string[] { "Open source software: what is it?", "Start with the basics of surplus value",
                                       "Can you start a list of ways to share chores?", "Open questions in our governance policy?" })
        assert (Assistant.desktop_reply (words, now) == null);
    assert (Assistant.desktop_reply ("Open Pait", now) != null);
    assert (Assistant.desktop_reply ("Open the drawing tool", now) != null);
}

void test_reply_voice () {
    assert (Speech.VOICES[Speech.voice_index ("")] == "Echo");
    assert (Speech.VOICES[Speech.voice_index ("unknown")] == "Echo");
    assert (Speech.VOICES[Speech.voice_index ("Michael")] == "Michael");
    assert (Speech.VOICES[Speech.voice_index ("Heart")] == "Heart");
}

void test_wake_word () {
    assert (!Speech.valid_wake_word (""));
    assert (!Speech.valid_wake_word ("..."));
    assert (!Speech.valid_wake_word ("Hey  Crimson"));
    assert (!Speech.valid_wake_word (string.nfill (41, 'a')));
    assert (Speech.valid_wake_word ("Hey Crimson"));
    assert (Speech.wake_command ("Hey, CRIMSON! Open Paint.", "Hey Crimson") == "Open Paint.");
    assert (Speech.wake_command ("Étoile?", "étoile") == "");
    assert (Speech.wake_command ("Crimsonite open Paint", "Crimson") == null);
    assert (Speech.wake_command ("Say Crimson, open Paint", "Crimson") == null);
    assert (Speech.wake_command ("Open Paint", "") == null);
    assert (Speech.wake_command ("", "Crimson") == null);
    foreach (var heard in new string[] { "Hey-Crimson, open Paint", "\"Hey Crimson, open Paint\"", "- Hey Crimson… open Paint",
                                       "Um, hey Crimson — open Paint" })
        assert (Speech.wake_command (heard, "Hey Crimson") == "open Paint");
    assert (Speech.wake_command ("Crimson's logo", "Crimson") == null);
    assert (Speech.wake_command ("Oh Crimson, open Paint", "Oh Crimson") == "open Paint");
    foreach (var command in new string[] { "Open", "What", "Turn it", "Start Crimson" }) assert (!Speech.valid_wake_word (command));
    try {
        assert (Speech.wake_word () == "");
        Speech.remember_wake_word ("Hey Crimson");
        assert (Speech.wake_word () == "Hey Crimson");
        assert (Speech.manual_command ("Hey Crimson, open Paint") == "open Paint");
        assert (Speech.manual_command ("Open Paint") == "Open Paint");
        Speech.remember_wake_word ("");
        assert (Speech.wake_word () == "");
        var dir = Path.build_filename (Environment.get_user_config_dir (), "crimson-models");
        FileUtils.remove (Path.build_filename (dir, "wake-word"));
        DirUtils.remove (dir);
    } catch (FileError e) { assert_not_reached (); }
}

void test_spoken_words () {
    foreach (var noise in new string[] { "[Music]", "(wind blowing)", "[BLANK_AUDIO] [BLANK_AUDIO]", "[ Silence ]", "♪ ♪", "...", "" })
        assert (Speech.spoken_words (noise) == "");
    assert (Speech.spoken_words ("[Music] Open Paint. (laughs)") == "Open Paint.");
    assert (Speech.spoken_words ("What is praxis?") == "What is praxis?");
    assert (Speech.plain_text ("## **Today**\n- Visit [Models](https://example.org/test).\n- Click `Ask`.") == "Today\nVisit Models.\nClick Ask.");
    assert (Speech.plain_text ("It was -5 degrees.\n-5 again") == "It was -5 degrees.\n-5 again");
}

// Tenths of a second of a tone at one level, in uneven pieces as a pipe delivers them.
private void hear (Utterances u, int tenths, int16 level) {
    var pcm = new ByteArray ();
    for (int i = 0; i < tenths * 1600; i++) {
        int16 sample = i % 2 == 0 ? level : -level;
        pcm.append ({ (uint8) (sample & 0xff), (uint8) ((sample >> 8) & 0xff) });
    }
    for (uint at = 0; at < pcm.len; at += 1234) u.push (pcm.data[at:uint.min (at + 1234, pcm.len)]);
}

private double seconds (Bytes? pcm) {
    return pcm == null ? 0 : pcm.get_size () / 32000.0;
}

void test_utterances () {
    foreach (int16 room in new int16[] { 0, 40, 300 }) {
        var u = new Utterances ();
        hear (u, 30, room);
        assert (!u.speaking && u.next () == null);
        // longer than the old five-second window, with a breath in it
        hear (u, 30, 4000);
        assert (u.speaking);
        hear (u, 4, room);
        hear (u, 30, 4000);
        hear (u, 10, room);
        double length = seconds (u.next ());
        assert (length > 6.4 && length < 8);
        assert (!u.speaking && u.next () == null);
        // the next one is kept apart
        hear (u, 10, 4000);
        hear (u, 10, room);
        length = seconds (u.next ());
        assert (length > 1 && length < 3);
    }
    // a noise that never stops can't grow without bound
    var u = new Utterances ();
    hear (u, 5, 0);
    hear (u, 1200, 4000);
    int waiting = 0;
    Bytes? piece;
    while ((piece = u.next ()) != null) { waiting++; assert (seconds (piece) <= 12); }
    assert (waiting <= 4);
}

// The real recorder and recogniser are stood in for, so this needs no microphone.
void test_listening () {
    try {
        var dir = DirUtils.make_tmp ("listening-XXXXXX");
        var tool = Path.build_filename (dir, "ffmpeg");
        FileUtils.set_contents (tool, """#!/usr/bin/env python3
import os, struct, sys, time
def say(tenths, level):
    sys.stdout.buffer.write(struct.pack("<2h", level, -level) * 800 * tenths)
    sys.stdout.buffer.flush()
say(10, 0); say(30, 4000); say(10, 0)
if os.environ.get("LISTEN_TEST") != "ends":
    time.sleep(20)
""");
        FileUtils.chmod (tool, 0700);
        var path = Environment.get_variable ("PATH");
        Environment.set_variable ("PATH", dir + ":" + path, true);
        var loop = new MainLoop ();
        listening.begin ((o, res) => { listening.end (res); loop.quit (); });
        loop.run ();
        Environment.set_variable ("PATH", path, true);
        FileUtils.remove (tool);
        DirUtils.remove (dir);
    } catch (Error e) { error ("%s", e.message); }
}

private async void listening () {
    try {
        var session = new Speech ();
        session.start_listening ();
        assert ((yield session.next_utterance ()).get_size () > 32000 * 3);
        assert ((yield session.next_utterance (1)) == null);      // nobody spoke in time
        Timeout.add (100, () => { session.cancel (); return Source.REMOVE; });
        assert ((yield session.next_utterance ()) == null);       // Stop, while waiting
        Environment.set_variable ("LISTEN_TEST", "ends", true);
        session = new Speech ();
        session.start_listening ();
        assert ((yield session.next_utterance ()) != null);
        bool failed = false;
        try { yield session.next_utterance (); } catch (Error e) { failed = "microphone" in e.message; }
        assert (failed);                                           // the recorder stopped by itself
        session.cancel ();
    } catch (Error e) { error ("%s", e.message); }
}

void test_audio () {
    uint8[] pcm = { 0x34, 0x12, 0x78, 0x56 };
    try {
        var wav = Speech.wav (new Bytes (pcm));
        unowned uint8[] data = wav.get_data ();
        assert (data.length == 48 && data[4] == 40 && data[40] == 4);
        assert (data[20] == 1 && data[22] == 1 && data[24] == 0x80 && data[25] == 0x3e && data[34] == 16);
        for (int i = 0; i < pcm.length; i++) assert (data[i + 44] == pcm[i]);
    } catch (Error e) { assert_not_reached (); }
}

int main (string[] args) {
    string config;
    try { config = DirUtils.make_tmp ("crimson-models-config-XXXXXX"); }
    catch (FileError e) { assert_not_reached (); }
    Environment.set_variable ("XDG_CONFIG_HOME", config, true);
    Test.init (ref args);
    Test.add_func ("/models/discover", test_discover);
    Test.add_func ("/models/words", test_words);
    Test.add_func ("/models/answer", test_answer);
    Test.add_func ("/models/answers-kept", test_answers_kept);
    Test.add_func ("/models/assistant/commands", test_commands);
    Test.add_func ("/models/assistant/personality", test_personality);
    Test.add_func ("/models/assistant/open-questions", test_open_questions);
    Test.add_func ("/models/assistant/app-data", test_app_data);
    Test.add_func ("/models/assistant/alerts", test_alerts);
    Test.add_func ("/models/assistant/official-alerts", test_official_alerts);
    Test.add_func ("/models/assistant/headlines", test_headlines);
    Test.add_func ("/models/assistant/briefing-requests", test_briefing_requests);
    Test.add_func ("/models/assistant/audio", test_audio);
    Test.add_func ("/models/assistant/reply-voice", test_reply_voice);
    Test.add_func ("/models/assistant/wake-word", test_wake_word);
    Test.add_func ("/models/assistant/spoken-words", test_spoken_words);
    Test.add_func ("/models/assistant/utterances", test_utterances);
    Test.add_func ("/models/assistant/listening", test_listening);
    Test.add_func ("/models/assistant/system", test_system);
    int result = Test.run ();
    DirUtils.remove (config);
    return result;
}

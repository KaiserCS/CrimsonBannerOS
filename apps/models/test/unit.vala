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
            {"name":"no id"}, 5]}""";

void test_discover () {
    var lib = Library.from_event (parse (DISCOVER));
    assert (lib != null);
    assert (lib.runtime);
    assert (lib.free == 62700000000 && lib.memory == 15600000000 && lib.cores == 8);
    assert (lib.models.length == 2);
    assert (lib.catalog.length == 3);
    assert (lib.entry ("Qwen3-4B-Q4_K_M").size == 0);
    var m = lib.model ("Local - mistral");
    assert (m.original == "mistral.gguf" && m.added == "2026-12-16");
    // each model once: the installed one isn't offered again
    var offered = lib.to_download ();
    assert (offered.length == 2);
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
}

void test_commands () {
    var instant = new DateTime.local (2026, 11, 8, 13, 52, 0);
    assert (Assistant.local_reply ("What time is it?", instant) == "It's 13:52.");
    assert (Assistant.local_reply ("What’s today's date?", instant).contains ("2026"));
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
        FileUtils.remove (settings);
        FileUtils.remove (events);
        FileUtils.remove (cache);
        DirUtils.remove (dir);
    } catch (Error e) { assert_not_reached (); }
}

void test_personality () {
    var now = new DateTime.now_local ();
    assert (Assistant.local_reply (" Hello! ", now) == Assistant.GREETING);
    assert (Assistant.local_reply ("What are your values?", now).contains ("socialist values"));
    assert (Assistant.local_reply ("Thanks.", now) != null);
    assert (Assistant.local_reply ("Hello, how does rain form?", now) == null);
    assert (Assistant.desktop_reply ("Hello, open Paint", now) == null);
    var req = Assistant.question ("chosen", "How does rain form?");
    assert (req.get_string_member ("task") == "ask" && req.get_string_member ("model") == "chosen");
    assert (req.get_boolean_member ("assistant"));
    assert (req.get_string_member ("prompt") == "How does rain form?");
    assert (req.get_int_member ("max_tokens") == 256);
}

void test_project_guide () {
    assert (Assistant.guide_question ("PROJECT GUIDE, Who decides?") == "Who decides?");
    assert (Assistant.guide_question ("Project guide: privacy") == "privacy");
    assert (Assistant.guide_question ("Project guide.") == "");
    assert (Assistant.guide_question ("Project guides and Paint") == null);
    assert (Assistant.guide_question ("Open Paint") == null);
    foreach (var phrase in new string[] { "What is surplus value?", "Project Guide, What is surplus value?" }) {
        var req = Assistant.question ("chosen", phrase);
        assert (req.get_string_member ("task") == "ask" && req.get_boolean_member ("assistant"));
        assert (req.get_string_member ("prompt") == "What is surplus value?");
    }
    var now = new DateTime.now_local ();
    assert (Assistant.desktop_reply ("Project Guide, open Paint", now) == null);
    assert (Assistant.desktop_reply ("Project Guide.", now) == Assistant.GUIDE_HELP);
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
    Test.add_func ("/models/assistant/project-guide", test_project_guide);
    Test.add_func ("/models/assistant/app-data", test_app_data);
    Test.add_func ("/models/assistant/audio", test_audio);
    Test.add_func ("/models/assistant/reply-voice", test_reply_voice);
    Test.add_func ("/models/assistant/wake-word", test_wake_word);
    Test.add_func ("/models/assistant/system", test_system);
    int result = Test.run ();
    DirUtils.remove (config);
    return result;
}

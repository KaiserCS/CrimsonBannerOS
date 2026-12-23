// SPDX-License-Identifier: GPL-3.0-or-later
// Only the user's words enter the command matcher. Generated answers are always plain text.
namespace Models.Assistant {
    public const int LIMIT = 1500;
    public const string GREETING = "Hello, comrade. What can we work on together?";

    public string last_model () {
        string id;
        try {
            if (FileUtils.get_contents (Path.build_filename (Environment.get_user_config_dir (), "crimson-models", "last-model"), out id))
                return id.strip ();
        } catch (Error e) { }
        return "";
    }

    public string normalise (string words) {
        var text = words.strip ().down ().replace ("’", "'");
        while (text.has_suffix (".") || text.has_suffix ("?") || text.has_suffix ("!"))
            text = text.substring (0, text.length - 1).strip ();
        return text;
    }

    public string? local_reply (string words, DateTime now) {
        var text = normalise (words);
        foreach (var suffix in new string[] { " right now", " now" })
            if (text.has_suffix (suffix)) { text = text.substring (0, text.length - suffix.length); break; }
        switch (text) {
        case "hello": case "hi": case "hey":
            return GREETING;
        case "who are you": case "what are your values": case "what do you stand for":
            return "I’m the Voice Assistant for Crimson Banner OS, a loyal and helpful comrade guided by socialist values. "
                + "I stand with workers. I can advise on economic matters, read your news headlines, check the forecast "
                + "for severe weather and help with everyday tasks.";
        case "thanks": case "thank you":
            return "You’re welcome. Glad to lend a hand.";
        case "time": case "what time is it": case "what's the time": case "what is the time":
            return now.format ("It's %H:%M.");
        case "date": case "what day is it": case "what's the date": case "what is the date":
        case "what's today's date": case "what is today's date":
            return now.format ("Today is %A, %e %B %Y.").replace ("  ", " ");
        default: return null;
        }
    }

    public Json.Object question (string id, string text, Json.Array? history = null) {
        var req = Helper.request ("ask");
        req.set_string_member ("model", id);
        req.set_boolean_member ("assistant", true);
        req.set_string_member ("prompt", text);
        if (history != null) req.set_array_member ("history", history);
        req.set_int_member ("max_tokens", 256);
        req.set_int_member ("threads", int.min (2, (int) get_num_processors ()));
        return req;
    }
}

// SPDX-License-Identifier: GPL-3.0-or-later
// Only the user's words enter the command matcher. Generated answers are always plain text.
namespace Models.Assistant {
    public const string GUIDE_HELP = "Ask about project policy or readings by Marx, Engels and Lenin. Try “What is surplus value?”";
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
        if (guide_question (words) == "") return GUIDE_HELP;
        switch (normalise (words)) {
        case "hello": case "hi": case "hey":
            return GREETING;
        case "who are you": case "what are your values": case "what do you stand for":
            return "I’m the Voice Assistant for Crimson Banner OS. I’m guided by socialist values. "
                + "That means standing with workers, sharing knowledge freely and helping every proletarian have a say.";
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

    // Accept the old prefix for compatibility. Strip it only when forming the
    // model request, never before matching local desktop commands.
    public string? guide_question (string words) {
        var text = words.strip ();
        const string prefix = "project guide";
        if (!text.down ().has_prefix (prefix)) return null;
        var rest = text.substring (prefix.length);
        if (rest == "") return "";
        if (!(rest.has_prefix (" ") || rest.has_prefix (":") || rest.has_prefix (",")
              || rest.has_prefix (".") || rest.has_prefix ("?") || rest.has_prefix ("!"))) return null;
        rest = rest.strip ();
        while (rest.has_prefix (":") || rest.has_prefix (",") || rest.has_prefix (".")
               || rest.has_prefix ("?") || rest.has_prefix ("!")) rest = rest.substring (1).strip ();
        return rest;
    }

    public Json.Object question (string id, string text) {
        var req = Helper.request ("ask");
        req.set_string_member ("model", id);
        req.set_boolean_member ("assistant", true);
        req.set_string_member ("prompt", guide_question (text) ?? text);
        req.set_int_member ("max_tokens", 256);
        req.set_int_member ("threads", int.min (2, (int) get_num_processors ()));
        return req;
    }
}

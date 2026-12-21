// SPDX-License-Identifier: GPL-3.0-or-later
// Only the user's words enter the command matcher. Generated answers are always plain text.
namespace Models.Assistant {
    public const int LIMIT = 1500;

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

    public string? clock_reply (string words, DateTime now) {
        switch (normalise (words)) {
        case "time": case "what time is it": case "what's the time": case "what is the time":
            return now.format ("It's %H:%M.");
        case "date": case "what day is it": case "what's the date": case "what is the date":
        case "what's today's date": case "what is today's date":
            return now.format ("Today is %A, %e %B %Y.").replace ("  ", " ");
        default: return null;
        }
    }

    // These are executable names from utilities/meson.build. No arguments, paths or shell.
    public string? application (string words) {
        var text = normalise (words);
        foreach (string verb in new string[] { "open ", "launch ", "start " }) {
            if (!text.has_prefix (verb)) continue;
            var name = text.substring (verb.length).strip ();
            switch (name) {
            case "paint": case "notes": case "calculator": case "files": case "clock":
            case "calendar": case "settings": case "studio": case "music":
                return "crimson-" + name;
            }
        }
        return null;
    }

    public string app_name (string program) {
        var name = program.substring ("crimson-".length);
        return name.substring (0, 1).up () + name.substring (1);
    }

    public Json.Object question (string id, string text) {
        var req = Helper.request ("ask");
        req.set_string_member ("model", id);
        req.set_string_member ("prompt", "Answer briefly in plain language for speech. You cannot take actions or see the desktop. "
            + "Do not claim to have done anything on the computer.\n\n" + text);
        req.set_int_member ("max_tokens", 256);
        req.set_int_member ("threads", int.min (2, (int) get_num_processors ()));
        return req;
    }
}

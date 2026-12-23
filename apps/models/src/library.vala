// SPDX-License-Identifier: GPL-3.0-or-later
// Models' library and its words (PLAN.md, "Design"): what discover says, each model once, and the sentences the
// window shows for them; the answers kept until the window closes. No GTK, so the unit tests run anywhere.
namespace Models {

/// A model the catalogue offers, with what's already here of it.
public class CatalogEntry : Object {
    public string id = "";
    public string name = "";
    public string quant = "";
    public string about = "";
    public string licence = "";
    public int64 size;
    public string sha256 = "";
    public string url = "";
    public string revision = "";
    /// Who trained the model: Qwen or Google.
    public string maker = "Qwen";
    /// Who published the file: its maker, or whoever converted the model.
    public string publisher = "Qwen";
    /// Who changed the model so that it seldom refuses; "" when nobody did.
    public string abliterated_by = "";
    /// Bytes of a paused or running download already on this computer.
    public int64 partial;
    public bool installed;
    /// No longer offered, but still known for the copies people have.
    public bool retired;
}

/// Everything discover says, for the window.
public class Library : Object {
    public Discovery discovery;
    public GenericArray<CatalogEntry> catalog = new GenericArray<CatalogEntry> ();
    public int64 free;
    public int64 memory;
    public int cores = 1;

    public GenericArray<ModelInfo> models { get { return discovery.models; } }
    public bool runtime { get { return discovery.runtime; } }

    public Library () { discovery = new Discovery (); }

    /// From discover's done event; null when it isn't one this client understands.
    public static Library? from_event (Json.Object ev) {
        var d = Discovery.from_event (ev);
        if (d == null) return null;
        var lib = new Library ();
        lib.discovery = d;
        lib.free = number (ev, "free");
        lib.memory = number (ev, "memory");
        lib.cores = (int) int64.max (1, number (ev, "cores"));
        if (ev.has_member ("catalog") && ev.get_member ("catalog").get_node_type () == Json.NodeType.ARRAY) {
            ev.get_array_member ("catalog").foreach_element ((a, i, n) => {
                if (n.get_node_type () != Json.NodeType.OBJECT) return;
                var o = n.get_object ();
                var e = new CatalogEntry ();
                e.id = Discovery.text_of (o, "id");
                e.name = Discovery.text_of (o, "name");
                if (e.name == "") e.name = e.id;
                e.quant = Discovery.text_of (o, "quant");
                e.about = Discovery.text_of (o, "about");
                e.licence = Discovery.text_of (o, "licence");
                e.sha256 = Discovery.text_of (o, "sha256");
                e.url = Discovery.text_of (o, "url");
                e.revision = Discovery.text_of (o, "revision");
                var maker = Discovery.text_of (o, "maker");
                if (maker != "") e.maker = maker;
                var publisher = Discovery.text_of (o, "publisher");
                if (publisher != "") e.publisher = publisher;
                e.abliterated_by = Discovery.text_of (o, "abliterated_by");
                e.size = number (o, "size");
                e.partial = number (o, "partial");
                e.installed = o.has_member ("installed") && o.get_member ("installed").get_value_type () == typeof (bool)
                              && o.get_boolean_member ("installed");
                e.retired = o.has_member ("retired") && o.get_member ("retired").get_value_type () == typeof (bool)
                            && o.get_boolean_member ("retired");
                if (e.id != "") lib.catalog.add (e);
            });
        }
        return lib;
    }

    private static int64 number (Json.Object o, string key) {
        if (!o.has_member (key) || o.get_member (key).get_value_type () != typeof (int64)) return 0;
        return o.get_int_member (key);
    }

    public CatalogEntry? entry (string id) {
        foreach (var e in catalog) if (e.id == id) return e;
        return null;
    }

    public ModelInfo? model (string id) {
        foreach (var m in models) if (m.id == id) return m;
        return null;
    }

    /// The catalogue's models that aren't on this computer yet, without the retired ones unless a download of one is
    /// waiting to be finished: each model is listed once, here or with the models.
    public GenericArray<CatalogEntry> to_download () {
        var list = new GenericArray<CatalogEntry> ();
        foreach (var e in catalog) if (!e.installed && model (e.id) == null && (!e.retired || e.partial > 0)) list.add (e);
        return list;
    }
}

/// The window's sentences, kept here so they're tested and the same everywhere.
namespace Words {
    /// 639 MB, 1.8 GB: decimal units, as the drive's own figures are.
    public string size (int64 bytes) {
        if (bytes >= 1000000000) return "%.1f GB".printf (bytes / 1e9);
        if (bytes >= 1000000) return "%.0f MB".printf (bytes / 1e6);
        if (bytes >= 1000) return "%.0f kB".printf (bytes / 1e3);
        return "%lld bytes".printf (bytes);
    }

    /// "Apache-2.0" → "Apache 2.0 licence"; an unknown licence is said as it's written.
    public string licence (string spdx) {
        if (spdx == "") return "";
        if (spdx.has_prefix ("Apache-")) return "Apache " + spdx.substring (7) + " licence";
        if (spdx == "MIT") return "MIT licence";
        return spdx + " licence";
    }

    /// "16 December 2026" from "2026-12-16"; "" when it isn't a date.
    public string date (string iso) {
        var parts = iso.split ("-");
        if (parts.length != 3) return "";
        int y = int.parse (parts[0]), m = int.parse (parts[1]), d = int.parse (parts[2]);
        string[] months = { "January", "February", "March", "April", "May", "June", "July", "August", "September",
                            "October", "November", "December" };
        if (y < 1 || m < 1 || m > 12 || d < 1 || d > 31) return "";
        return "%d %s %d".printf (d, months[m - 1], y);
    }

    /// The badge beside an installed model's name.
    public string badge (ModelInfo m) {
        if (m.source == "qwen") return m.verified ? "Verified" : "Doesn't match";
        return "Your file";
    }

    /// Where an installed model came from, in a sentence (PLAN.md: "a row says what it is in a sentence").
    public string provenance (ModelInfo m, CatalogEntry? e) {
        if (m.source == "qwen") {
            string tail = "";
            if (e != null) {
                var parts = new GenericArray<string> ();
                if (e.licence != "") parts.add (licence (e.licence));
                if (e.quant != "") parts.add (e.quant);
                if (parts.length > 0) tail = " " + string.joinv (", ", parts.data) + ".";
            }
            // the file can be someone else's conversion of its maker's model
            string maker = e != null ? e.maker : "Qwen";
            string from = "From " + maker;
            if (e != null && e.abliterated_by != "")
                from = "%s's model, changed by %s to seldom refuse%s".printf (maker, e.abliterated_by,
                    e.publisher != e.abliterated_by ? " and converted by " + e.publisher : "");
            else if (e != null && e.publisher.down () != maker.down ()) from = "%s's model, converted by %s".printf (maker, e.publisher);
            if (m.verified) return from + ", and matches the SHA-256 they published." + tail;
            return from + ", but it no longer matches the SHA-256 they published. Remove it and download it again.";
        }
        string when = date (m.added);
        string from = m.original != "" ? "Added from your own file, %s,".printf (m.original) : "Added from your own file";
        if (when != "") from += " on " + when;
        return from + ". No publisher's digest to check it against, so only use it if you trust where it came from.";
    }

    /// A model to download, in a sentence, with how much of it is here already.
    public string offer (CatalogEntry e, bool downloading) {
        string s = e.about;
        if (e.partial > 0 && !downloading)
            s += (s == "" ? "" : " ") + "%s of %s downloaded so far.".printf (size (e.partial), size (e.size));
        return s;
    }

    /// "about 6 minutes left", from seconds; "" when there's no rate to go on.
    public string time_left (int64 bytes_left, int64 rate) {
        if (rate <= 0 || bytes_left <= 0) return "";
        int64 s = bytes_left / rate;
        if (s < 60) return "less than a minute left";
        int64 m = (s + 30) / 60;
        if (m < 60) return m == 1 ? "about a minute left" : "about %lld minutes left".printf (m);
        int64 h = m / 60;
        m = m % 60;
        string hours = h == 1 ? "1 hour" : "%lld hours".printf (h);
        return m == 0 ? "about %s left".printf (hours) : "about %s %lld minutes left".printf (hours, m);
    }

    /// Under a download's bar: "1.1 GB of 2.5 GB · 4.2 MB a second · about 6 minutes left".
    public string progress (string stage, int64 done, int64 total, int64 rate) {
        if (stage == "checking")
            return "Checking it against the published SHA-256… %d%%".printf (total > 0 ? (int) (done * 100 / total) : 0);
        var parts = new GenericArray<string> ();
        parts.add ("%s of %s".printf (size (done), size (total)));
        if (rate > 0) parts.add ("%s a second".printf (rate >= 1000000 && rate < 10000000 ? "%.1f MB".printf (rate / 1e6) : size (rate)));
        var left = time_left (total - done, rate);
        if (left != "") parts.add (left);
        return string.joinv (" · ", parts.data);
    }

    /// The number of words in a text, as a person counts them.
    public int count_words (string text) {
        int n = 0;
        bool in_word = false;
        unichar c;
        int i = 0;
        while (text.get_next_char (ref i, out c)) {
            bool space = c.isspace ();
            if (!space && !in_word) n++;
            in_word = !space;
        }
        return n;
    }

    public string words (int n) { return n == 1 ? "1 word" : "%d words".printf (n); }

    public string seconds (double s) {
        int n = (int) Math.round (s);
        if (n < 1) return "less than a second";
        if (n < 60) return n == 1 ? "1 second" : "%d seconds".printf (n);
        int m = n / 60;
        return m == 1 ? "a minute" : "%d minutes".printf (m);
    }

    /// Under a finished answer: "64 words in 14 seconds · 6.1 tokens a second".
    public string answer_caption (int word_count, double secs, int tokens) {
        string s = "%s in %s".printf (words (word_count), seconds (secs));
        if (secs >= 1 && tokens > 0) s += " · %.1f tokens a second".printf (tokens / secs);
        return s;
    }

    /// The time an answer was written, as the clock says it: 4:52 AM.
    public string clock (DateTime t) {
        return t.format ("%-l:%M %p");
    }
}

public enum AnswerState { LOADING, WRITING, DONE, STOPPED, FAILED }

/// One question and its answer, kept in memory only.
public class Answer : Object {
    public string model_id = "";
    public string model_name = "";
    public string question = "";
    public string text = "";
    public DateTime started = new DateTime.now_local ();
    public AnswerState state = AnswerState.LOADING;
    public int64 first_word_at;
    public int64 ended_at;
    public int tokens;
    public string failure = "";
    /// The desktop's own reply, not a model's: shown like the others, and never given to a model.
    public bool desktop;

    public Answer (string model_id, string model_name, string question) {
        this.model_id = model_id;
        this.model_name = model_name;
        this.question = question;
    }

    public void add (string piece) {
        if (state == AnswerState.LOADING) { state = AnswerState.WRITING; first_word_at = get_monotonic_time (); }
        text += piece;
        tokens++;
    }

    public int word_count { get { return Words.count_words (text); } }

    /// Seconds from the first word to the last (loading the model isn't counted).
    public double writing_seconds {
        get { return first_word_at == 0 || ended_at == 0 ? 0 : (ended_at - first_word_at) / 1e6; }
    }

    public void finish (AnswerState how, string failure = "") {
        state = how;
        this.failure = failure;
        ended_at = get_monotonic_time ();
    }

    /// The line above the answer: who wrote it, or what's happening now.
    public string who () {
        switch (state) {
        case AnswerState.LOADING:
            return "Loading %s… The first answer takes longest.".printf (model_name);
        case AnswerState.WRITING:
            return "%s is writing on this computer… %s".printf (model_name, Words.words (word_count));
        default:
            return "Written by %s on this computer at %s. Check what matters before you rely on it.".printf (
                model_name, Words.clock (started));
        }
    }

    /// The model's words as shown: a stopped answer ends in "…", so it can't pass for a finished one.
    public string shown () {
        if ((state == AnswerState.STOPPED || state == AnswerState.FAILED) && text != "")
            return text.chomp () + "…";
        return text;
    }

    /// The caption under it.
    public string note () {
        switch (state) {
        case AnswerState.DONE:
            return Words.answer_caption (word_count, writing_seconds, tokens);
        case AnswerState.STOPPED:
            return text == "" ? "You stopped this before the model wrote anything."
                : "You stopped this answer after %s. What's there is unfinished.".printf (Words.words (word_count));
        case AnswerState.FAILED:
            return text == "" ? failure : "It stopped after %s: %s What's there is unfinished.".printf (
                Words.words (word_count), failure);
        default:
            return "";
        }
    }

    /// The badge beside who wrote it, or null.
    public string? badge () {
        if (state == AnswerState.STOPPED && text != "") return "Incomplete";
        if (state == AnswerState.FAILED) return text != "" ? "Incomplete" : "Not answered";
        return null;
    }

    /// What a screen reader hears when it's finished.
    public string announcement () {
        if (state == AnswerState.DONE) return "Answer from %s, %s".printf (model_name, Words.words (word_count));
        if (state == AnswerState.STOPPED) return "Stopped. Incomplete answer from %s".printf (model_name);
        return "%s didn't finish. %s".printf (model_name, failure);
    }
}

/// One conversation's answers, kept until its tab or the window closes: never written anywhere. At most LIMIT; the
/// oldest go first.
public class Answers : Object {
    public const int LIMIT = 50;
    /// Bytes of earlier questions and answers sent with the next one (../helper.py, HISTORY_ROOM).
    public const int ROOM = 12000;
    public GenericArray<Answer> list = new GenericArray<Answer> ();
    /// How many have dropped off the top since the last Forget.
    public int dropped;

    public signal void removed (Answer a);

    public Answer add (Answer a) {
        list.add (a);
        while (list.length > LIMIT) {
            var old = list[0];
            list.remove_index (0);
            dropped++;
            removed (old);
        }
        return a;
    }

    /// The conversation so far, for the next question: the model's finished answers with their questions, oldest
    /// first, and only the newest that fit.
    public Json.Array history () {
        int room = ROOM, first = list.length;
        while (first > 0) {
            var a = list[first - 1];
            if (counts (a)) room -= a.question.length + a.text.length;
            if (room < 0) break;
            first--;
        }
        var turns = new Json.Array ();
        for (int i = first; i < list.length; i++) {
            if (!counts (list[i])) continue;
            var turn = new Json.Object ();
            turn.set_string_member ("question", list[i].question);
            turn.set_string_member ("answer", list[i].text);
            turns.add_object_element (turn);
        }
        return turns;
    }

    private static bool counts (Answer a) {
        return !a.desktop && a.state == AnswerState.DONE && a.text.strip () != "";
    }

    public void forget () {
        while (list.length > 0) {
            var old = list[0];
            list.remove_index (0);
            removed (old);
        }
        dropped = 0;
    }
}

}

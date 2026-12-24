// SPDX-License-Identifier: GPL-3.0-or-later
// A page's paragraphs as a model on this computer is given them (LOCAL-AI-PLAN.md, "Crimson Online"): numbered S1, S2 and on to be
// explained, a part at a time to be translated. What comes back is checked, and shown as text with links to the page's paragraphs. No GTK.
namespace Online {

public class Piece : Object {
    public string[] texts;
    /// Each one's paragraph on the page, from 0.
    public int[] of;
    public Piece (string[] texts, int[] of) { this.texts = texts; this.of = of; }
}

public class PageText : Object {
    /// The helper's own limits (apps/models/helper.py).
    public const int MAX_EXPLAINED = 12000;
    public const int MAX_PARAGRAPHS = 60;
    /// Its limit is 3000. Shorter parts are shown sooner.
    public const int PIECE = 2400;

    public string[] paragraphs = {};
    public bool[] heads = {};
    /// The person had selected these words.
    public bool chosen;

    public PageText.from_json (string json) throws Error {
        var p = new Json.Parser ();
        p.load_from_data (json);
        var o = p.get_root ().get_object ();
        var given = o.get_array_member ("paragraphs");
        var headed = o.get_array_member ("heads");
        string[] words = {};
        bool[] over = {};
        for (uint i = 0; i < given.get_length (); i++) {
            words += given.get_string_element (i);
            over += headed.get_boolean_element (i);
        }
        paragraphs = words;
        heads = over;
        chosen = o.get_boolean_member ("chosen");
    }

    /// The paragraphs from the start that fit in one question. A first one that's longer than that by itself is cut.
    public string[] to_explain () {
        string[] all = {};
        int room = MAX_EXPLAINED;
        foreach (var p in paragraphs) {
            int n = p.char_count ();
            if (all.length == 0 && n > room) return { p.substring (0, p.index_of_nth_char (room)) };
            if (n > room || all.length == MAX_PARAGRAPHS) break;
            all += p;
            room -= n;
        }
        return all;
    }

    /// The whole of it in parts to translate one after another. A paragraph longer than a part is divided after a sentence.
    public GenericArray<Piece> pieces () {
        var all = new GenericArray<Piece> ();
        string[] texts = {};
        int[] of = {};
        int room = PIECE;
        for (int i = 0; i < paragraphs.length; i++) {
            var rest = paragraphs[i];
            while (rest != "") {
                var part = rest;
                if (rest.char_count () > PIECE) part = rest.substring (0, sentence_end (rest));
                rest = rest.substring (part.length).strip ();
                part = part.strip ();
                int n = part.char_count ();
                if (texts.length > 0 && (n > room || texts.length == MAX_PARAGRAPHS)) {
                    all.add (new Piece (texts, of));
                    texts = {};
                    of = {};
                    room = PIECE;
                }
                texts += part;
                of += i;
                room -= n;
            }
        }
        if (texts.length > 0) all.add (new Piece (texts, of));
        return all;
    }

    /// Where to divide a long paragraph, in bytes.
    private static int sentence_end (string text) {
        int end = text.index_of_nth_char (PIECE), at = 0, sentence = 0, space = 0;
        unichar c = 0, before = 0;
        while (at < end && text.get_next_char (ref at, out c)) {
            if (c == ' ') { space = at; if (before == '.' || before == '!' || before == '?' || before == 0x61F || before == 0x964) sentence = at; }
            if (c == 0x3002 || c == 0xFF01 || c == 0xFF1F) sentence = at;       // 。！？ have no space after them
            before = c;
        }
        return sentence > end / 3 ? sentence : space > end / 3 ? space : end;
    }

    private static string place (int i) { return "<a href=\"paragraph:%d\">¶%d</a>".printf (i, i + 1); }

    /// An explanation as Pango markup, each {S2} a link to its paragraph. `known` counts those, and `unknown` the references to paragraphs
    /// that weren't given, which are taken out.
    public static string explained (string answer, int given, out int known, out int unknown) {
        known = unknown = 0;
        var s = new StringBuilder ();
        int at = 0;
        try {
            MatchInfo m;
            // as models write it: {S2}, {S1, S3}, {S1-S3}
            new Regex ("\\s*\\{\\s*(S\\d+(?:\\s*[,–-]\\s*S\\d+)*)\\s*\\}").match (answer, 0, out m);
            while (m.matches ()) {
                int from, to;
                m.fetch_pos (0, out from, out to);
                s.append (Markup.escape_text (answer.substring (at, from - at)));
                foreach (var r in m.fetch (1).replace ("–", ",").replace ("-", ",").split (",")) {
                    int n = int.parse (r.strip ().substring (1));
                    if (n < 1 || n > given) { unknown++; continue; }
                    known++;
                    s.append (" " + place (n - 1));
                }
                at = to;
                m.next ();
            }
        } catch (RegexError e) { }
        s.append (Markup.escape_text (answer.substring (at)));
        return s.str.strip ();
    }

    /// The paragraphs in a translation's JSON, as far as it has come. The last may be part of one. The model's answer is held to
    /// {"paragraphs": ["…"]}, so what's missing is the end of a string, or of the list.
    public static string[] translated (string raw, bool whole) {
        string[] ends = { "" };
        if (!whole) ends = { "\"]}", "]}", "}", "" };
        foreach (var end in ends) {
            var p = new Json.Parser ();
            try {
                p.load_from_data (raw + end);
                var root = p.get_root ();
                if (root == null || root.get_node_type () != Json.NodeType.OBJECT || !root.get_object ().has_member ("paragraphs")) continue;
                var list = root.get_object ().get_member ("paragraphs");
                if (list.get_node_type () != Json.NodeType.ARRAY) continue;
                string[] all = {};
                foreach (var n in list.get_array ().get_elements ()) {
                    if (n.get_value_type () != typeof (string)) return {};
                    all += n.get_string ();
                }
                return all;
            } catch (Error e) { }
        }
        return {};
    }

    /// Translated paragraphs as Pango markup, each with a link to its own. Parts of one paragraph are joined again.
    public string markup (string[] texts, int[] of) {
        var s = new StringBuilder ();
        for (int i = 0; i < texts.length && i < of.length; i++) {
            bool on = i > 0 && of[i] == of[i - 1];
            if (i > 0) s.append (on ? " " : "\n\n");
            var text = Markup.escape_text (texts[i].strip ());
            s.append (heads[of[i]] ? "<b>" + text + "</b>" : text);
            if (i + 1 >= texts.length || i + 1 >= of.length || of[i + 1] != of[i]) s.append (" " + place (of[i]));
        }
        return s.str;
    }
}

/// The languages the helper writes in (its LANGUAGES), by their own names.
public class Languages {
    public const string[] CODES = { "id", "cs", "de", "en", "es", "fr", "it", "nl", "pl", "pt", "ro", "sw", "sv", "vi", "tr", "el", "ru", "uk",
        "he", "ur", "ar", "fa", "hi", "bn", "th", "zh", "zh-Hant", "ja", "ko" };
    public const string[] NAMES = { "Bahasa Indonesia", "Čeština", "Deutsch", "English", "Español", "Français", "Italiano", "Nederlands", "Polski",
        "Português", "Română", "Kiswahili", "Svenska", "Tiếng Việt", "Türkçe", "Ελληνικά", "Русский", "Українська", "עברית", "اردو", "العربية",
        "فارسی", "हिन्दी", "বাংলা", "ไทย", "简体中文", "繁體中文", "日本語", "한국어" };

    /// The first the desktop asks for that's in the list ("pt_BR.UTF-8", "zh_TW"), else English.
    public static int preferred (string[] asked) {
        foreach (var locale in asked) {
            var l = locale.split (".")[0].split ("@")[0];
            var code = l.split ("_")[0];
            if (code == "zh" && (l.contains ("TW") || l.contains ("HK") || l.contains ("MO") || l.contains ("Hant"))) code = "zh-Hant";
            for (int i = 0; i < CODES.length; i++) if (CODES[i] == code) return i;
        }
        for (int i = 0; i < CODES.length; i++) if (CODES[i] == "en") return i;
        return 0;
    }
}

}

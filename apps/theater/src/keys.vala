// SPDX-License-Identifier: GPL-3.0-or-later
// The on-screen keyboard without its looks: which keys are where, the line being typed, and the titles and sites it may
// be the beginning of. No GTK.
namespace Theater {

/// What a box is for, which decides the keys nearest to hand.
public enum Kind { WORDS, ADDRESS, EMAIL, NUMBER }
public enum Face { LETTERS, SYMBOLS, ACCENTS }

/// How many keys wide the block of letters is, and the pad of numbers.
public const int KEYS_ACROSS = 10;
public const int PAD_ACROSS = 6;

/// The keys to the right of the others, a row each. "done" is one key, two rows tall.
public const string[] EDIT_ROWS = { "delete", "left right", "clear", "done", "done" };

private const string DIGITS = "1 2 3 4 5 6 7 8 9 0";

/// The rows of keys, a word each; one longer than a letter does something. "space" is as wide as what's left of its row.
public string[] keyboard_rows (Kind kind, Face face, bool capitals = false, bool secret = false, bool many = false) {
    string[] rows;
    switch (face) {
    case Face.SYMBOLS:
        return { DIGITS, "@ # $ % & * ( ) - _", "! ? : ; \" ' / \\ + =", "[ ] { } < > | ~ ^ `", secret ? "abc accents space show" : "abc accents space , ." };
    case Face.ACCENTS:
        rows = { "á à â ä ã å æ ç ñ ß", "é è ê ë í ì î ï ł ś", "ó ò ô ö õ ø œ ú ù û", "shift ü ý ÿ ž š č ¿ ¡", "abc symbols space € £" };
        break;
    default:
        if (kind == Kind.NUMBER) return { "1 2 3", "4 5 6", "7 8 9", "- 0 .", "abc + :" };
        bool plain = kind == Kind.WORDS;
        string foot = "symbols accents space , ?";
        if (kind == Kind.ADDRESS) foot = "symbols / space .org .com";
        else if (kind == Kind.EMAIL) foot = "symbols @ _ + .org .com";
        else if (secret) foot = "symbols accents space show";
        else if (many) foot = "symbols accents space , line";
        rows = { DIGITS, "q w e r t y u i o p", plain ? "a s d f g h j k l '" : "a s d f g h j k l -", "shift z x c v b n m .", foot };
        break;
    }
    if (!capitals) return rows;
    string[] large = {};
    foreach (var r in rows) {
        string[] words = {};
        foreach (var w in r.split (" ")) words += w.char_count () == 1 ? w.get_char ().toupper ().to_string () : w;
        large += string.joinv (" ", words);
    }
    return large;
}

/// How many keys wide a key is; 0 for the space, which takes what's left.
public int key_span (string word, Kind kind, Face face) {
    if (word == "space") return 0;
    if (kind == Kind.NUMBER && face == Face.LETTERS) return 2;
    if (word == "@" && kind == Kind.EMAIL && face == Face.LETTERS) return 2;
    return word.char_count () > 1 && word != "accents" && word != "left" && word != "right" ? 2 : 1;
}

/// The line being typed, and the place in it where the next letter goes.
public class Typing : Object {
    public string before = "";
    public string after = "";
    public string text { owned get { return before + after; } }

    public Typing (string start = "") { before = start; }
    public void type (string s) { before += s; }
    public void rub_out () { if (before != "") before = before.substring (0, before.index_of_nth_char (before.char_count () - 1)); }
    public void rub_out_after () { if (after != "") after = after.substring (after.index_of_nth_char (1)); }
    public void clear () { before = after = ""; }
    public void left () {
        if (before == "") return;
        int at = before.index_of_nth_char (before.char_count () - 1);
        after = before.substring (at) + after;
        before = before.substring (0, at);
    }
    public void right () {
        if (after == "") return;
        int at = after.index_of_nth_char (1);
        before += after.substring (0, at);
        after = after.substring (at);
    }
    public void to_start () { after = text; before = ""; }
    public void to_end () { before = text; after = ""; }
}

/// One whole answer, offered as a key: what it's called and what choosing it types.
public class Guess : Object {
    public string label;
    public string text;
    internal string[] begins = {};      // what someone may begin typing to mean it
    public Guess (string label, string text) { this.label = label; this.text = text; }
}

/// What a box may be meant for, from what's on this computer. Those added first are offered first.
public class Guesses : Object {
    private GenericArray<Guess> all = new GenericArray<Guess> ();
    private GenericSet<string> known = new GenericSet<string> (str_hash, str_equal);
    /// Offered before anything is typed.
    public bool at_once;

    public void add (string label, string text, string also = "") {
        if (label == "" || known.contains (text)) return;
        known.add (text);
        var g = new Guess (label, text);
        foreach (var s in new string[] { label, also }) if (s != "") g.begins += plain (s);
        all.add (g);
    }

    /// The best of them: what begins with the letters typed, then what has a word that does.
    public GenericArray<Guess> best (string so_far, int most) {
        var found = new GenericArray<Guess> ();
        var t = plain (so_far).strip ();
        if (t == "" && !at_once) return found;
        for (int pass = 0; pass < 2; pass++) foreach (var g in all) {
            if (found.length >= most) return found;
            bool begins = false, word = false;
            foreach (var b in g.begins) {
                if (b.has_prefix (t)) begins = true;
                else if ((" " + t) in b) word = true;
            }
            if (pass == 0 ? begins : !begins && word) found.add (g);
        }
        return found;
    }
}

}

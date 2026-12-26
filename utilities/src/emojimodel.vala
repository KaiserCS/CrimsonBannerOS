// SPDX-License-Identifier: GPL-3.0-or-later
// The emoji panel's list (Super+.), without GTK: reading data/emoji.tsv, finding emoji by their words, skin tones, and
// the ones used lately, which are kept with the chosen tone in ~/.config/redstaros/emoji.
namespace Emoji {

public class Item : Object {
    public string group { get; construct; }
    public string text { get; construct; }
    public string name { get; construct; }
    public bool toned { get; construct; }      // comes in skin tones
    public bool ours { get; construct; }       // one of our own drawings
    public string[] words;

    public Item (string group, string text, string flags, string name, string[] words) {
        Object (group: group, text: text, name: name, toned: "t" in flags, ours: "o" in flags);
        this.words = words;
    }
}

/// The groups the panel shows, their names and GTK's own pictures of them. "recent" is what was used lately, and "ours"
/// the ones drawn by us.
public const string[] GROUPS = { "recent", "ours", "smileys", "people", "nature", "food", "travel", "activities", "objects", "symbols", "flags" };
public const string[] GROUP_NAMES = { "Used lately", "Crimson Banner", "Smileys", "People", "Animals and nature", "Food and drink",
                                      "Travel and places", "Activities", "Objects", "Symbols", "Flags" };
public const string[] GROUP_ICONS = { "emoji-recent-symbolic", "starred-symbolic", "emoji-people-symbolic", "emoji-body-symbolic",
                                      "emoji-nature-symbolic", "emoji-food-symbolic", "emoji-travel-symbolic", "emoji-activities-symbolic",
                                      "emoji-objects-symbolic", "emoji-symbols-symbolic", "emoji-flags-symbolic" };

/// The skin tones: none (the yellow everyone starts with), then Unicode's five, light to dark.
public const string[] TONES = { "", "\xF0\x9F\x8F\xBB", "\xF0\x9F\x8F\xBC", "\xF0\x9F\x8F\xBD", "\xF0\x9F\x8F\xBE", "\xF0\x9F\x8F\xBF" };
public const string[] TONE_NAMES = { "No skin tone", "Light skin tone", "Medium-light skin tone", "Medium skin tone",
                                     "Medium-dark skin tone", "Dark skin tone" };

public Item[] parse (string tsv) {
    Item[] list = {};
    foreach (var line in tsv.split ("\n")) {
        if (line == "" || line[0] == '#') continue;
        var f = line.split ("\t");
        if (f.length < 4) continue;
        list += new Item (f[0], f[1], f[2], f[3], f.length > 4 ? f[4].split ("|") : new string[0]);
    }
    return list;
}

/// The emoji in a skin tone (0 to 5): the tone goes after its first character, in place of a variation selector.
public string toned (Item e, int tone) {
    if (!e.toned || tone <= 0 || tone >= TONES.length) return e.text;
    int first = e.text.index_of_nth_char (1);
    var rest = e.text.substring (first);
    if (rest.has_prefix ("\xEF\xB8\x8F")) rest = rest.substring (3);
    return e.text.substring (0, first) + TONES[tone] + rest;
}

/// How well an emoji answers what was typed, 0 for not at all: each word typed must begin a word of its name or of the
/// words it's found by. The name counts for more, and a whole word for more than its beginning.
public int score (Item e, string[] typed) {
    int sum = 0;
    foreach (var t in typed) {
        int best = 0;
        foreach (var w in e.name.down ().split_set (" -:,.()“”’"))
            if (w == t) best = int.max (best, 8);
            else if (w.has_prefix (t)) best = int.max (best, 5);
        foreach (var k in e.words)
            foreach (var w in k.down ().split_set (" -"))
                if (w == t) best = int.max (best, 4);
                else if (w.has_prefix (t)) best = int.max (best, 2);
        if (best == 0) return 0;
        sum += best;
    }
    // "heart" is the heart before it's a face with hearts for eyes
    if (e.name.down () == string.joinv (" ", typed)) sum += 20;
    else if (e.name.down ().has_suffix (" " + string.joinv (" ", typed)) && !e.name.contains (" with ")) sum += 2;
    // and of two alike, the everyday ones, which are the ones we drew
    return e.ours ? sum + 1 : sum;
}

/// The emoji found for what was typed, best first and otherwise in Unicode's order. An emoji typed or pasted finds itself.
public Item[] search (Item[] all, string query) {
    string[] typed = {};
    foreach (var t in query.down ().split_set (" -:,.()")) if (t != "") typed += t;
    var found = new GenericArray<Item> ();
    var scores = new HashTable<Item, int> (direct_hash, direct_equal);
    foreach (var e in all) {
        int s = query.strip () == e.text ? 100 : typed.length > 0 ? score (e, typed) : 0;
        if (s > 0) { found.add (e); scores[e] = s; }
    }
    found.sort_with_data ((a, b) => scores[b] - scores[a]);      // stable
    return found.data;
}

/// The emoji used lately, newest first, and the skin tone, in a small file only this computer has.
public class Recent : Object {
    public const int MAX = 45;
    private string path;
    public string[] texts = {};
    public int tone;

    public Recent (string? path = null) {
        this.path = path ?? Path.build_filename (Utility.config_dir (), "emoji");
        string body;
        try { FileUtils.get_contents (this.path, out body); } catch (Error e) { return; }
        if (!body.validate ()) return;
        string[] list = {};
        foreach (var line in body.split ("\n")) {
            if (line.has_prefix ("tone ")) tone = int.parse (line.substring (5)).clamp (0, TONES.length - 1);
            else if (line != "" && list.length < MAX) list += line;
        }
        texts = list;
    }

    public void used (string text) {
        string[] list = { text };
        foreach (var t in texts) if (t != text && list.length < MAX) list += t;
        texts = list;
        save ();
    }

    public void choose_tone (int n) { tone = n; save (); }

    public void clear () { texts = {}; save (); }

    private void save () {
        var body = "tone %d\n".printf (tone);
        foreach (var t in texts) body += t + "\n";
        try {
            DirUtils.create_with_parents (Path.get_dirname (path), 0700);
            FileUtils.set_contents_full (path, body, body.length, FileSetContentsFlags.CONSISTENT, 0600);
        } catch (Error e) { warning ("%s: %s", path, e.message); }
    }
}

}

// SPDX-License-Identifier: GPL-3.0-or-later
// Files that other browsers and password managers write, read for what can come in (import.vala): bookmarks as HTML, which they all
// write alike, and passwords as CSV, whose columns each names its own way. No GTK, so it's tested by itself.
namespace Online.Import {

public errordomain Trouble { UNKNOWN }

public class Mark : Object {
    public string url { get; construct; }
    public string title { get; construct; }
    public Mark (string url, string title) { Object (url: url, title: title); }
}

/// What a file has in it: bookmarks or passwords.
public class Haul : Object {
    public bool passwords;
    public GenericArray<Mark> marks = new GenericArray<Mark> ();
    public GenericArray<Passwords.Login> logins = new GenericArray<Passwords.Login> ();
    /// Those that aren't for a web site, or have nothing in them.
    public int left_out;
    public int count { get { return passwords ? logins.length : marks.length; } }
}

public Haul read (string given) throws Error {
    var text = given.has_prefix ("\xef\xbb\xbf") ? given.substring (3) : given;
    var start = text.substring (0, long.min (text.length, 4096)).make_valid ().down ();
    if (start.contains ("netscape-bookmark-file") || start.contains ("<dl>") || start.contains ("<dt>")) return bookmarks (text);
    return passwords (text);
}

// ── bookmarks ──

private string plain (string html) throws Error {
    var s = new Regex ("<[^>]*>").replace_literal (html, -1, 0, "");
    s = new Regex ("&(#x[0-9a-f]{1,6}|#[0-9]{1,7}|amp|lt|gt|quot|apos|nbsp);", RegexCompileFlags.CASELESS).replace_eval (s, -1, 0, 0, (m, to) => {
        var name = m.fetch (1).down ();
        unichar c = ' ';
        if (name[0] == '#') {
            uint64 n = 0;
            if (name[1] == 'x') uint64.try_parse (name.substring (2), out n, null, 16); else uint64.try_parse (name.substring (1), out n);
            c = n > 0 && ((unichar) n).validate () ? (unichar) n : 0xFFFD;
        }
        else if (name == "amp") c = '&';
        else if (name == "lt") c = '<';
        else if (name == "gt") c = '>';
        else if (name == "quot") c = '"';
        else if (name == "apos") c = '\'';
        to.append_unichar (c);
        return false;
    });
    return new Regex ("\\s+").replace_literal (s, -1, 0, " ").strip ();
}

private Haul bookmarks (string text) throws Error {
    var all = new Haul ();
    var seen = new GenericSet<string> (str_hash, str_equal);
    var whole = text.make_valid ();     // (the finds point into it)
    MatchInfo m;
    new Regex ("<a\\s[^>]*?href\\s*=\\s*\"([^\"]*)\"[^>]*>([^<]*(?:<(?!/a>|dt|dl|/dl)[^<]*)*)", RegexCompileFlags.CASELESS).match (whole, 0, out m);
    while (m.matches ()) {
        var url = plain (m.fetch (1));
        var title = plain (m.fetch (2));
        var low = url.down ();
        if (!low.has_prefix ("https://") && !low.has_prefix ("http://")) all.left_out++;        // a script, or a page of the browser's own
        else if (!seen.contains (url)) { seen.add (url); all.marks.add (new Mark (url, title)); }
        m.next ();
    }
    return all;
}

// ── passwords ──

/// The rows of a CSV file: fields in quotes can have commas, line ends and doubled quotes in them.
public GenericArray<GenericArray<string>> rows (string text) {
    var all = new GenericArray<GenericArray<string>> ();
    var row = new GenericArray<string> ();
    var field = new StringBuilder ();
    bool quoted = false, any = false;
    for (int i = 0; i < text.length; i++) {
        char c = text[i];
        if (quoted) {
            if (c != '"') field.append_c (c);
            else if (text[i + 1] == '"') { field.append_c ('"'); i++; }
            else quoted = false;
        }
        else if (c == '"' && field.len == 0) quoted = any = true;
        else if (c == ',') { row.add (field.str); field.truncate (); any = true; }
        else if (c == '\n' || c == '\r') {
            if (any || field.len > 0) { row.add (field.str); all.add (row); row = new GenericArray<string> (); }
            field.truncate ();
            any = false;
        }
        else field.append_c (c);
    }
    if (any || field.len > 0) { row.add (field.str); all.add (row); }
    return all;
}

/// The site a password is for. One saved without encryption goes to the same name's encrypted address: it's never put in anywhere else.
public string site_of (string given) {
    var url = given.strip ();
    if (url != "" && !url.contains (":") && url.contains (".") && !url.contains (" ")) url = "https://" + url;
    // only its beginning matters, and what comes after it isn't always written as an address should be
    try {
        MatchInfo m;
        if (!new Regex ("^(https?)://(?:[^/?#@]*@)?([^/?#@\\s]+)", RegexCompileFlags.CASELESS).match (url, 0, out m)) return "";
        url = m.fetch (1).down () + "://" + m.fetch (2);
    } catch (RegexError e) { return ""; }
    string host, site = Keys.origin_of (url, out host);
    if (site == "" || Keys.may_ask (site, host)) return site;
    return site.substring (7).contains (":") ? "" : "https://" + site.substring (7);
}

private int column (GenericArray<string> head, string[] names) {
    foreach (var name in names) for (int i = 0; i < head.length; i++) if (head[i].strip ().down () == name) return i;
    return -1;
}

private Haul passwords (string text) throws Error {
    if (!text.validate ()) throw new Trouble.UNKNOWN ("It isn't a file of bookmarks or passwords.");
    var table = rows (text);
    int url = -1, user = -1, word = -1;
    if (table.length > 0) {
        url = column (table[0], { "url", "login_uri", "website", "web site", "login uri", "origin" });
        user = column (table[0], { "username", "login_username", "user name", "login", "user", "email" });
        word = column (table[0], { "password", "login_password" });
    }
    if (url < 0 || user < 0 || word < 0) throw new Trouble.UNKNOWN ("It isn't a file of bookmarks or passwords that Crimson Online can read.");
    var all = new Haul ();
    all.passwords = true;
    var seen = new GenericSet<string> (str_hash, str_equal);
    for (int i = 1; i < table.length; i++) {
        var r = table[i];
        if (r.length <= int.max (url, int.max (user, word)) || r[word] == "") { all.left_out++; continue; }
        // (Bitwarden puts several addresses in one field)
        var site = r[url] == "" ? "" : site_of (r[url].split (",", 2)[0]);
        if (site == "") { all.left_out++; continue; }
        var name = r[user].strip ();
        var key = site + "\n" + name;
        if (seen.contains (key)) continue;          // the same one again, for another page of the site
        seen.add (key);
        all.logins.add (new Passwords.Login (site, name, r[word]));
    }
    return all;
}

}

// SPDX-License-Identifier: GPL-3.0-or-later
// Whether a program's licence is a free software licence, from its SPDX expression (AppStream's project_license,
// AppImageHub's license, our catalogue's license). Software lists free software first and marks the rest (the owner's
// decision, 3 Dec 2026: a rule of thumb, not a gate); our own catalogue takes only free software. An expression is free when
// every licence it requires is: "A AND B" needs both, "A OR B" either one. A licence not on the list counts as not
// free, so an unknown one is never presented as free.
namespace Software {

public enum Verdict { FREE, NOT_FREE, UNSTATED }

// licences the FSF lists as free software licences (gnu.org/licenses/license-list), by SPDX id; also the
// public-domain dedications and the documentation and content licences free programs ship their data under
private const string[] FREE = {
    "GPL-1.0", "GPL-2.0", "GPL-3.0", "LGPL-2.0", "LGPL-2.1", "LGPL-3.0", "AGPL-3.0",
    "GPL-1.0+", "GPL-2.0+", "GPL-3.0+", "LGPL-2.0+", "LGPL-2.1+", "LGPL-3.0+", "AGPL-3.0+",
    "GPL-1.0-only", "GPL-1.0-or-later", "GPL-2.0-only", "GPL-2.0-or-later", "GPL-3.0-only", "GPL-3.0-or-later",
    "LGPL-2.0-only", "LGPL-2.0-or-later", "LGPL-2.1-only", "LGPL-2.1-or-later", "LGPL-3.0-only", "LGPL-3.0-or-later",
    "AGPL-3.0-only", "AGPL-3.0-or-later", "GFDL-1.1", "GFDL-1.2", "GFDL-1.3", "GFDL-1.1-or-later", "GFDL-1.2-or-later",
    "GFDL-1.3-or-later", "GFDL-1.1-only", "GFDL-1.2-only", "GFDL-1.3-only",
    "MPL-1.1", "MPL-2.0", "MPL-2.0-no-copyleft-exception", "EPL-1.0", "EPL-2.0", "EUPL-1.1", "EUPL-1.2", "CDDL-1.0",
    "CPL-1.0", "IPL-1.0", "OSL-1.0", "OSL-2.0", "OSL-2.1", "OSL-3.0", "AFL-1.1", "AFL-1.2", "AFL-2.0", "AFL-2.1", "AFL-3.0",
    "Apache-1.0", "Apache-1.1", "Apache-2.0", "Artistic-2.0", "ClArtistic", "MIT", "MIT-0", "X11", "Expat", "ISC", "0BSD",
    "BSD-2-Clause", "BSD-2-Clause-FreeBSD", "BSD-2-Clause-Patent", "BSD-3-Clause", "BSD-3-Clause-Clear", "Zlib",
    "zlib-acknowledgement", "BSL-1.0", "NCSA", "PHP-3.01", "Python-2.0", "PSF-2.0", "Ruby", "Unicode-DFS-2016",
    "Unicode-3.0", "Unlicense", "CC0-1.0", "WTFPL", "Vim", "OpenSSL", "SSLeay-standalone", "IJG", "libpng", "FTL",
    "OFL-1.0", "OFL-1.1", "OFL-1.1-RFN", "OFL-1.1-no-RFN", "CC-BY-3.0", "CC-BY-4.0", "CC-BY-SA-3.0", "CC-BY-SA-4.0",
    "ECL-2.0", "UPL-1.0", "Sleepycat", "Zend-2.0", "W3C", "Xnet", "HPND", "LPPL-1.3a", "LPPL-1.3c", "NTP", "QPL-1.0",
    "SGI-B-2.0", "Intel", "Imlib2", "MirOS", "Fair", "ZPL-2.0", "ZPL-2.1", "LicenseRef-public-domain"
};

private bool known_free (string id) {
    var lower = id.down ();
    foreach (var f in FREE) if (f.down () == lower) return true;
    return false;
}

/// The expression's words: brackets, AND, OR, WITH, and licence ids.
private string[] licence_tokens (string text) {
    string[] t = {};
    var word = new StringBuilder ();
    for (int i = 0; i < text.length; i++) {
        char c = text[i];
        if (c.isalnum () || c == '.' || c == '+' || c == '-') { word.append_c (c); continue; }
        if (word.len > 0) { t += word.str; word.truncate (0); }
        if (c == '(' || c == ')') t += c.to_string ();
        else if (!c.isspace ()) { string[] unreadable = { "(" }; return unreadable; }   // an = in LicenseRef-x=url…: not free
    }
    if (word.len > 0) t += word.str;
    return t;
}

private class LicenceParser {
    private string[] t;
    public int i;
    public bool bad;

    public LicenceParser (string[] tokens) { t = tokens; }

    private bool word_at (int at, string word) { return at < t.length && t[at].down () == word.down (); }
    private bool op_at (int at) { return word_at (at, "AND") || word_at (at, "OR") || word_at (at, "WITH"); }
    public bool at_end { get { return i == t.length; } }

    // OR binds looser than AND (SPDX); WITH adds an exception, which only ever adds permissions
    public bool or_expr () {
        bool v = and_expr ();
        while (!bad && word_at (i, "OR")) { i++; bool w = and_expr (); v = v || w; }
        return v;
    }

    private bool and_expr () {
        bool v = term ();
        while (!bad && word_at (i, "AND")) { i++; bool w = term (); v = v && w; }
        return v;
    }

    private bool term () {
        if (i >= t.length) { bad = true; return false; }
        bool v;
        if (t[i] == "(") {
            i++;
            v = or_expr ();
            if (i >= t.length || t[i] != ")") { bad = true; return false; }
            i++;
        } else if (t[i] == ")" || op_at (i)) { bad = true; return false; }
        else v = known_free (t[i++]);
        if (word_at (i, "WITH")) {
            i++;
            if (i >= t.length || t[i] == "(" || t[i] == ")" || op_at (i)) { bad = true; return false; }
            i++;
        }
        return v;
    }
}

public Verdict judge_licence (string? spdx) {
    if (spdx == null || spdx.strip ().length == 0) return Verdict.UNSTATED;
    var p = new LicenceParser (licence_tokens (spdx.strip ()));
    bool v = p.or_expr ();
    return !p.bad && p.at_end && v ? Verdict.FREE : Verdict.NOT_FREE;
}

public bool is_free (string? spdx) { return judge_licence (spdx) == Verdict.FREE; }

}

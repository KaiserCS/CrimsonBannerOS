// SPDX-License-Identifier: GPL-3.0-or-later
// Bookmarks and passwords from other browsers' files (src/import-model.vala).
using Online;

int failed = 0;
void check (bool ok, string what) { print ("%s %s\n", ok ? "PASS" : "FAIL", what); if (!ok) failed++; }

const string MARKS = """<!DOCTYPE NETSCAPE-Bookmark-file-1>
<META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
<TITLE>Bookmarks</TITLE>
<H1>Bookmarks Menu</H1>
<DL><p>
    <DT><H3 ADD_DATE="1" PERSONAL_TOOLBAR_FOLDER="true">Bar</H3>
    <DL><p>
        <DT><A HREF="https://a.example/?x=1&amp;y=2" ADD_DATE="1700000000" ICON="data:image/png;base64,AA==">Bread &amp; &#8220;rye&#x201D;</A>
        <DT><A ADD_DATE="1" HREF="http://b.example/">
            Two
            lines</A>
        <DT><A HREF="javascript:alert(1)">A script</A>
        <DT><A HREF="place:sort=8">Most visited</A>
        <DT><A HREF="https://a.example/?x=1&amp;y=2">Again</A>
        <DT><A HREF="https://c.example/"></A>
    </DL><p>
</DL>
""";

string shown (Import.Haul h) {
    var s = new StringBuilder ();
    foreach (var m in h.marks) s.append ("%s=%s|".printf (m.url, m.title));
    foreach (var l in h.logins) s.append ("%s,%s,%s|".printf (l.site, l.user, l.password));
    s.append (h.left_out.to_string ());
    return s.str;
}
void reads (string text, string wanted, string what) {
    string got;
    try { got = shown (Import.read (text)); } catch (Error e) { got = "error"; }
    check (got == wanted, what);
    if (got != wanted) print ("  got %s\n", got);
}

int main () {
    reads (MARKS, "https://a.example/?x=1&y=2=Bread & “rye”|http://b.example/=Two lines|https://c.example/=|2", "bookmarks, without scripts, the browser's own, and the same one twice");
    reads ("name,url,username,password,note\r\nA,https://www.a.example/login?next=/x,ana,\"p,\"\"q\"\"\nr\",\r\nB,https://a.example:8443/,,two,\r\nApp,android://hash@com.app/,ana,x,\r\n",
        "https://www.a.example,ana,p,\"q\"\nr|https://a.example:8443,,two|1", "Chrome's passwords, with commas, quotes and line ends in them");
    reads ("\"url\",\"username\",\"password\",\"httpRealm\",\"formActionOrigin\",\"guid\"\n\"https://a.example\",\"ana\",\"  spaced \",,\"https://a.example\",\"{1}\"\n\"chrome://FirefoxAccounts\",\"x\",\"y\",\"r\",,\"{2}\"\n",
        "https://a.example,ana,  spaced |1", "Firefox's, a password's own spaces kept");
    reads ("\xef\xbb\xbfTitle,URL,Username,Password,Notes,OTPAuth\na.example (ana),https://a.example/,ana,wörd,,\n", "https://a.example,ana,wörd|0", "Safari's");
    reads ("folder,favorite,type,name,notes,fields,reprompt,login_uri,login_username,login_password,login_totp\n,,login,A,,,0,\"https://a.example,https://b.example\",ana,one,\n,,note,N,hello,,0,,,,\n",
        "https://a.example,ana,one|1", "Bitwarden's");
    reads ("\"Group\",\"Title\",\"Username\",\"Password\",\"URL\",\"Notes\"\n\"Root\",\"A\",\"ana\",\"one\",\"a.example/in\",\"\"\n\"Root\",\"B\",\"ana\",\"two\",\"\",\"\"\n", "https://a.example,ana,one|1", "KeePassXC's, whose addresses can lack a beginning");
    reads ("url,username,password\nhttps://a.example/1,ana,new\nhttps://a.example/2,ana,old\n", "https://a.example,ana,new|0", "one for each name on a site");
    reads ("name,price\nbread,2\n", "error", "another table is refused");
    reads ("", "error", "and an empty file");
    reads ("\x89PNG\r\n\x1a\n\xff\xfe", "error", "and one that isn't text");
    reads ("url,username,password\n", "0", "one with nobody in it is empty");
    check (Import.site_of ("http://old.example/login") == "https://old.example", "one saved without encryption goes to the encrypted address");
    check (Import.site_of ("http://old.example:8080/") == "" && Import.site_of ("http://localhost:3000/x") == "http://localhost:3000", "but not to another port");
    check (Import.site_of ("https://real.example@evil.example/") == "https://evil.example" && Import.site_of ("https://A.Example/") == "https://a.example", "the site is the one the address really names");
    check (Import.site_of ("https://bücher.example/") == "https://xn--bcher-kva.example", "written as the browser writes it");
    check (Import.site_of ("ftp://a.example/") == "" && Import.site_of ("a b.c") == "" && Import.site_of ("") == "", "and nothing else is one");
    print ("%d failed\n", failed);
    return failed > 0 ? 1 : 0;
}

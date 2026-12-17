// SPDX-License-Identifier: GPL-3.0-or-later
// Three made-up feeds, one in each format News reads (RSS 2.0, Atom, RSS 1.0), from organisations of the made-up
// town of Ashford that the planning apps' examples use. The screenshots show them, and the tests read them; nothing
// here is real news, and every address is on example.org, which is kept for examples.
namespace News {

namespace Samples {

string rfc822_at (int64 t) { return new DateTime.from_unix_utc (t).format ("%a, %d %b %Y %H:%M:%S +0000"); }
string iso_at (int64 t) { return new DateTime.from_unix_utc (t).format ("%Y-%m-%dT%H:%M:%SZ"); }

/// The tenants' union's feed: RSS 2.0, whole articles in content:encoded.
public string tenants (int64 now) {
    return """<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:content="http://purl.org/rss/1.0/modules/content/" xmlns:dc="http://purl.org/dc/elements/1.1/">
<channel>
  <title>Ashford Tenants' Union</title>
  <link>https://tenants.ashford.example.org/</link>
  <description>News from the tenants of Ashford&apos;s estates.</description>
  <item>
    <title>Members vote on Millbrook Court repairs plan</title>
    <link>https://tenants.ashford.example.org/news/millbrook-vote</link>
    <guid isPermaLink="false">atu-2026-118</guid>
    <dc:creator>Repairs committee</dc:creator>
    <pubDate>%s</pubDate>
    <description>The meeting on Thursday decides whether to take the 42 open repair requests to the landlord together.</description>
    <content:encoded><![CDATA[<p>Tenants of Millbrook Court meet on <strong>Thursday at 7:00 PM</strong> in the community room to vote on the repairs plan the committee drew up over the autumn.</p>
<p>The plan gathers the 42 repair requests still open on the estate into one list, with the dates each was first reported, and asks the landlord to answer them together within eight weeks.</p>
<h3>What's in the plan</h3>
<ul><li>Heating in blocks B and C, reported 19 times since September</li><li>Damp in the ground-floor flats of block A</li><li>The lift in block C, out of order for three weeks</li></ul>
<blockquote><p>One list is harder to ignore than forty-two letters.</p></blockquote>
<p>Every member has a vote. If you can't come, you can <a href="/news/proxy-votes">give your vote to a neighbour</a>.</p>
<p><img src="https://tenants.ashford.example.org/img/millbrook.jpg" alt="The entrance to block C, Millbrook Court"/><img src="https://track.example.org/p.gif" width="1" height="1"/></p>]]></content:encoded>
  </item>
  <item>
    <title>Winter heating: what to do when it fails</title>
    <link>https://tenants.ashford.example.org/news/heating-guide</link>
    <guid isPermaLink="false">atu-2026-117</guid>
    <dc:creator>Advice team</dc:creator>
    <pubDate>%s</pubDate>
    <description>Report it in writing, keep a copy, and tell the union: the steps that get heating fixed fastest.</description>
    <content:encoded><![CDATA[<p>When the heating fails, report it to the landlord in writing the same day, and keep a copy. Note the date, the time and the temperature indoors.</p><ol><li>Report it in writing.</li><li>Tell the union's advice team.</li><li>Keep a record until it's fixed.</li></ol>]]></content:encoded>
  </item>
  <item>
    <title>Advice sessions move to the library on Saturdays</title>
    <link>https://tenants.ashford.example.org/news/advice-library</link>
    <guid isPermaLink="false">atu-2026-116</guid>
    <pubDate>%s</pubDate>
    <description>From January, Saturday advice sessions are held in the Commons Library's meeting room, 10:00 AM to 1:00 PM.</description>
  </item>
</channel>
</rss>
""".printf (rfc822_at (now - 2 * 3600), rfc822_at (now - 27 * 3600), rfc822_at (now - 5 * 86400));
}

/// The bakery cooperative's feed: Atom.
public string cooperative (int64 now) {
    return """<?xml version="1.0" encoding="utf-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <title>Riverside Bakery Cooperative</title>
  <subtitle>Bread, and how a cooperative bakes it</subtitle>
  <link rel="alternate" type="text/html" href="https://riverside-bakery.example.org/"/>
  <link rel="self" href="https://riverside-bakery.example.org/atom.xml"/>
  <id>urn:uuid:5d0d6c3e-riverside-bakery</id>
  <updated>%s</updated>
  <author><name>Riverside Bakery Cooperative</name></author>
  <entry>
    <title>A second oven, and six more members</title>
    <link rel="alternate" href="https://riverside-bakery.example.org/2026/second-oven"/>
    <id>urn:uuid:riverside-2026-41</id>
    <published>%s</published>
    <author><name>Members' council</name></author>
    <summary>The members' meeting agreed to buy a second deck oven, so the bakery can supply the school kitchens.</summary>
    <content type="html">&lt;p&gt;The members&amp;rsquo; meeting agreed on Monday to buy a second deck oven. With it the bakery can supply the three school kitchens in the ward from February.&lt;/p&gt;&lt;p&gt;Six new members join in January, after their trial months.&lt;/p&gt;</content>
  </entry>
  <entry>
    <title>Members' meeting: the 2027 budget</title>
    <link rel="alternate" href="https://riverside-bakery.example.org/2026/budget-meeting"/>
    <id>urn:uuid:riverside-2026-40</id>
    <updated>%s</updated>
    <summary type="text">The draft budget is in the shop for members to read before the meeting on the 9th of January.</summary>
  </entry>
</feed>
""".printf (iso_at (now - 4 * 3600), iso_at (now - 4 * 3600), iso_at (now - 3 * 86400));
}

/// The library's notes: RSS 1.0 (RDF).
public string library (int64 now) {
    return """<?xml version="1.0" encoding="utf-8"?>
<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#" xmlns="http://purl.org/rss/1.0/" xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel rdf:about="https://library.ashford.example.org/notes.rdf">
    <title>Commons Library Notes</title>
    <link>https://library.ashford.example.org/</link>
    <description>What's on at the Commons Library</description>
  </channel>
  <item rdf:about="https://library.ashford.example.org/notes/reading-circle">
    <title>The winter reading circle starts on Tuesday</title>
    <link>https://library.ashford.example.org/notes/reading-circle</link>
    <description>Eight weeks of labour history, one book a fortnight; copies to borrow at the desk.</description>
    <dc:date>%s</dc:date>
    <dc:creator>Commons Library</dc:creator>
  </item>
  <item rdf:about="https://library.ashford.example.org/notes/opening-hours">
    <title>Opening hours over the holidays</title>
    <link>https://library.ashford.example.org/notes/opening-hours</link>
    <description>Closed on the 25th and 26th of December and the 1st of January; open as usual on other days.</description>
    <dc:date>%s</dc:date>
  </item>
</rdf:RDF>
""".printf (iso_at (now - 30 * 3600), iso_at (now - 9 * 86400));
}

/// A store with the three feeds in it, some articles read and one saved; nothing written.
public Store store (int64 now) {
    var s = new Store (null);
    string[] urls = { "https://tenants.ashford.example.org/feed.xml", "https://riverside-bakery.example.org/atom.xml", "https://library.ashford.example.org/notes.rdf" };
    string[] texts = { tenants (now), cooperative (now), library (now) };
    for (int i = 0; i < urls.length; i++) {
        try { s.add (Feeds.parse (texts[i].data, urls[i]), now - 6 * 3600); }
        catch (FeedError e) { critical ("the sample %s: %s", urls[i], e.message); }
    }
    s.checked = now - 6 * 60;
    foreach (var f in s.feeds) {
        f.checked = s.checked;
        foreach (var a in f.articles) a.read = a.published < now - 2 * 86400;
    }
    var heating = s.feeds[0].find ("atu-2026-117");
    if (heating != null) { heating.saved = true; heating.read = true; }
    return s;
}

}
}

// SPDX-License-Identifier: GPL-3.0-or-later
// The parts a page can be made of, and what's asked for each. The forms, the page and the file are all made from this list.
namespace SiteBuilder {

public enum Ask { LINE, TEXT, DATE, CHECK, LINK, PICTURE, SOUND, VIDEO, CAPTIONS, HIDDEN }

public class Field : Object {
    public string key;
    public string label;
    public Ask ask;
    /// What the page shows in its place while it's empty, or a line under it in the form.
    public string hint;
    public Field (string key, string label, Ask ask, string hint = "") { this.key = key; this.label = label; this.ask = ask; this.hint = hint; }
}

public class Kind : Object {
    public string id;
    public string name;
    public string about;
    /// What one of its entries is called; "" when it has none.
    public string entry;
    public Field[] fields;
    public Field[] entry_fields;
    /// The heading a new one starts with.
    public string heading;

    private Kind (string id, string name, string about, string heading, Field[] fields, string entry = "", Field[] entry_fields = {}) {
        this.id = id; this.name = name; this.about = about; this.heading = heading;
        this.fields = fields; this.entry = entry; this.entry_fields = entry_fields;
    }

    public Field? field (string key, bool in_entry) {
        foreach (var f in in_entry ? entry_fields : fields) if (f.key == key) return f;
        return null;
    }

    private static Kind[]? list = null;

    public static Kind? find (string id) {
        foreach (var k in all ()) if (k.id == id) return k;
        return null;
    }

    public static unowned Kind[] all () {
        if (list != null) return list;
        list = {
            new Kind ("words", "Words", "A heading and some paragraphs", "", {
                new Field ("title", "Heading", Ask.LINE, "Heading"),
                new Field ("words", "Words", Ask.TEXT, "Write here. Leave an empty line between paragraphs.") }),
            new Kind ("event", "Next meeting", "A day on a calendar leaf, and what happens then", "", {
                new Field ("title", "What it is", Ask.LINE, "What the meeting is"),
                new Field ("date", "Day", Ask.DATE),
                new Field ("where", "Time and place", Ask.LINE, "Time and place"),
                new Field ("words", "More about it", Ask.TEXT, "What will be decided, and who can come"),
                new Field ("key", "Words on the button", Ask.LINE, "Read the agenda"),
                new Field ("link", "Where the button goes", Ask.LINK) }),
            new Kind ("notices", "Notices", "News that opens to show the rest, newest first", "Notices", { new Field ("title", "Heading", Ask.LINE, "Heading") },
                "Notice", {
                new Field ("title", "Headline", Ask.LINE, "Headline"),
                new Field ("date", "Day", Ask.DATE),
                new Field ("words", "Words", Ask.TEXT, "The notice itself"),
                new Field ("open", "Show all of it at once", Ask.CHECK) }),
            new Kind ("dates", "Dates", "A short calendar", "Dates", { new Field ("title", "Heading", Ask.LINE, "Heading") },
                "Date", {
                new Field ("date", "Day", Ask.DATE),
                new Field ("words", "What, when and where", Ask.LINE, "What, when and where") }),
            new Kind ("decisions", "Decisions", "What was decided, and what comes of it", "Decisions", { new Field ("title", "Heading", Ask.LINE, "Heading") },
                "Decision", {
                new Field ("title", "What was decided", Ask.LINE, "What was decided"),
                new Field ("words", "By whom, when, and what's next", Ask.TEXT, "Which meeting decided it, and what comes of it") }),
            new Kind ("papers", "Papers", "Documents to save, or pages to read", "Papers", { new Field ("title", "Heading", Ask.LINE, "Heading") },
                "Paper", {
                new Field ("title", "Name", Ask.LINE, "Name of the paper"),
                new Field ("note", "A few words about it", Ask.LINE, "A few words about it"),
                new Field ("link", "What it opens", Ask.LINK) }),
            new Kind ("steps", "Numbered list", "An agenda, or how to do something", "", { new Field ("title", "Heading", Ask.LINE, "Heading") },
                "Step", {
                new Field ("title", "In a few words", Ask.LINE, "In a few words"),
                new Field ("words", "The rest", Ask.TEXT, "The rest of it") }),
            new Kind ("ask", "Who to ask", "Which post to go to about what", "Who to ask", {
                new Field ("title", "Heading", Ask.LINE, "Heading"),
                new Field ("words", "How to find them", Ask.TEXT, "How to find them") },
                "Matter", {
                new Field ("title", "About what", Ask.LINE, "About what"),
                new Field ("who", "Who", Ask.LINE, "The post, such as branch secretary") }),
            new Kind ("sites", "Other sites", "Signed sites or web pages worth knowing", "Other sites", { new Field ("title", "Heading", Ask.LINE, "Heading") },
                "Site", {
                new Field ("title", "Name", Ask.LINE, "Name of the site"),
                new Field ("note", "A few words about it", Ask.LINE, "A few words about it"),
                new Field ("link", "Its address", Ask.LINK) }),
            new Kind ("picture", "Picture", "A photo or drawing, with words for people who can't see it", "", {
                new Field ("picture", "Picture", Ask.PICTURE),
                new Field ("size", "", Ask.HIDDEN),
                new Field ("alt", "What it shows, for people who can't see it", Ask.LINE),
                new Field ("plain", "It's only decoration", Ask.CHECK),
                new Field ("words", "Words under it", Ask.LINE, "Words under the picture") }),
            new Kind ("sound", "Sound", "A recording to listen to, with its words for people who can't hear it", "", {
                new Field ("title", "Heading", Ask.LINE, "Heading"),
                new Field ("file", "Recording", Ask.SOUND),
                new Field ("length", "", Ask.HIDDEN),
                new Field ("words", "What's said, for people who can't hear it", Ask.TEXT, "Everything that's said, and who says it"),
                new Field ("plain", "There are no words in it", Ask.CHECK) }),
            new Kind ("video", "Video", "A film, with its words for people who can't hear or see it", "", {
                new Field ("title", "Heading", Ask.LINE, "Heading"),
                new Field ("file", "Film", Ask.VIDEO),
                new Field ("size", "", Ask.HIDDEN),
                new Field ("length", "", Ask.HIDDEN),
                new Field ("alt", "What it shows, for people who can't see it", Ask.LINE),
                new Field ("captions", "Captions, shown over the film", Ask.CAPTIONS),
                new Field ("words", "What's said, for people who can't hear it", Ask.TEXT, "Everything that's said, and who says it"),
                new Field ("plain", "There are no words in it", Ask.CHECK) })
        };
        return list;
    }
}

}

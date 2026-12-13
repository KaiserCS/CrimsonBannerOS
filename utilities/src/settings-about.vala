// SPDX-License-Identifier: GPL-3.0-or-later
// About: what this system is, its licence and source, and "Tell the committee" (ROADMAP, 4; PRINCIPLES.md, 9):
// a suggestion the person writes and sends themselves. Nothing leaves the computer unless they send it.
namespace Utility {
internal partial class SettingsWindow {
    private const string SOURCE_URL = "https://github.com/KaiserCS/CrimsonBannerOS";

    private void about_page () {
        section ("This system");
        string version = values.lookup ("InstalledVersion") ?? "";
        if (version == "") version = Environment.get_os_info ("PRETTY_NAME") ?? "Crimson Banner OS";
        group.append (about_row ("Version", version));
        string kind = values.lookup ("InstallKind") ?? "";
        if (kind != "") group.append (about_row ("Installed", kind));
        group.append (about_row ("Licence", "GPL-3.0-or-later: free to use, study, change and share"));
        group.append (about_row ("Kept by", "The Workers Party of America's Digital Infrastructure Committee"));
        var links = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var source = new Gtk.Button.with_label ("Source code");
        source.clicked.connect (() => open_page (SOURCE_URL));
        links.append (source);
        var principles = new Gtk.Button.with_label ("Principles");
        principles.clicked.connect (() => open_page (SOURCE_URL + "/blob/main/PRINCIPLES.md"));
        links.append (principles);
        var plan = new Gtk.Button.with_label ("Roadmap");
        plan.clicked.connect (() => open_page (SOURCE_URL + "/blob/main/ROADMAP.md"));
        links.append (plan);
        group.append (links);

        preferences.append (new SystemSnapshot ());

        section ("Tell the committee");
        var intro = Crimson.muted ("A suggestion, a fault or something you need: every one gets an answer, taken up, put "
                                   + "aside with the reason, or declined with the reason. Nothing is sent from here unless "
                                   + "you send it.");
        intro.xalign = 0;
        intro.wrap = true;
        group.append (intro);
        var subject = new Gtk.Entry ();
        subject.placeholder_text = "In a few words";
        subject.update_property (Gtk.AccessibleProperty.LABEL, "Suggestion title", -1);
        group.append (subject);
        var body = new Gtk.TextView ();
        body.wrap_mode = Gtk.WrapMode.WORD_CHAR;
        body.top_margin = 8;
        body.bottom_margin = 8;
        body.left_margin = 8;
        body.right_margin = 8;
        body.update_property (Gtk.AccessibleProperty.LABEL, "Suggestion", -1);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.min_content_height = 110;
        scroll.child = body;
        scroll.add_css_class ("settings-suggestion");
        group.append (scroll);
        var include = new Gtk.CheckButton.with_label ("Add this system's version and kernel");
        include.active = true;
        group.append (include);
        var actions = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var copy = new Gtk.Button.with_label ("Copy");
        copy.tooltip_text = "Copy it, to send by Messenger or any other way";
        copy.clicked.connect (() => {
            string text = suggestion_text (subject.text, body.buffer.text, include.active);
            if (text.strip () == "") { status.label = "Write the suggestion first."; return; }
            get_clipboard ().set_text (text);
            status.label = "Copied. Paste it into Messenger, an email or anywhere you like.";
        });
        actions.append (copy);
        var issue = new Gtk.Button.with_label ("Open as an issue…");
        issue.add_css_class ("suggested-action");
        issue.tooltip_text = "Opens the project's issue page in the browser, filled in; you send it there";
        issue.clicked.connect (() => {
            if (subject.text.strip () == "" && body.buffer.text.strip () == "") { status.label = "Write the suggestion first."; return; }
            string details = suggestion_text ("", body.buffer.text, include.active);
            string url = SOURCE_URL + "/issues/new?title=" + Uri.escape_string (subject.text.strip (), null, false)
                         + "&body=" + Uri.escape_string (details, null, false);
            open_page (url);
            if (!sample) status.label = "Opened in your browser, filled in: sign in to GitHub there and press Create to send it.";
        });
        actions.append (issue);
        group.append (actions);
    }

    private Gtk.Widget about_row (string name, string value) {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        var key = Crimson.muted (name);
        key.xalign = 0;
        key.width_chars = 10;
        row.append (key);
        var text = new Gtk.Label (value);
        text.xalign = 0;
        text.hexpand = true;
        text.wrap = true;
        text.selectable = true;
        row.append (text);
        return row;
    }

    private static string suggestion_text (string subject, string body, bool details) {
        var text = new StringBuilder ();
        if (subject.strip () != "") text.append (subject.strip () + "\n\n");
        text.append (body.strip ());
        if (details && text.len > 0) {
            string kernel = "";
            try { FileUtils.get_contents ("/proc/sys/kernel/osrelease", out kernel); } catch (FileError e) { }
            text.append_printf ("\n\n---\n%s\nKernel %s\n", Environment.get_os_info ("PRETTY_NAME") ?? "Linux", kernel.strip ());
        }
        return text.str;
    }

    // through the shell, so it opens in the browser chosen in Default apps (Crimson Online unless another was chosen)
    private void open_page (string url) {
        if (sample) return;
        Utility.open_link (this, url, (e) => { status.label = "Couldn’t open the browser. " + e.message; });
    }
}
}

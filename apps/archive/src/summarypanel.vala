// SPDX-License-Identifier: GPL-3.0-or-later
// The summary beside the page (LOCAL-AI-PLAN.md, "People's Archive"): a model on this computer summarises the passage
// a reader selected, never more of the book, and each reference opens its paragraph. Nothing of it is kept: closing
// the panel or the book forgets it. Without Models, a model or its sandbox, it says what's missing.
namespace PeoplesArchive {

public class SummaryPanel : Gtk.Box {
    /// A reference was followed: the chapter, and the paragraph's line in it.
    public signal void follow (int chapter, int line);
    /// Ask as soon as a model is found (the pictures).
    public bool ask_at_once = false;

    private Gtk.Label about;
    private Gtk.Box picker_place = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Models.ModelPicker? picker = null;
    private Gtk.Button go;
    private Models.AnswerSheet sheet = new Models.AnswerSheet ();
    private Models.Request? asking = null;
    private StringBuilder raw = new StringBuilder ();
    private string writer = "";

    // what's offered to the model next, and what the summary shown is of
    private Passage? offered = null;
    private int offered_chapter;
    private string offered_title = "";
    private Passage? summarised = null;
    private int summarised_chapter;

    public SummaryPanel () {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 12);
        width_request = 320;
        margin_start = 14; margin_end = 14; margin_top = 14; margin_bottom = 14;
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var title = Crimson.kicker ("Summary", true);
        title.hexpand = true;
        head.append (title);
        var close = new Gtk.Button.from_icon_name ("window-close-symbolic");
        close.add_css_class ("flat");
        close.tooltip_text = "Close the summary (Esc)";
        close.update_property (Gtk.AccessibleProperty.LABEL, "Close the summary", -1);
        close.clicked.connect (shut);
        head.append (close);
        append (head);
        about = new Gtk.Label ("");
        about.xalign = 0;
        about.wrap = true;
        about.max_width_chars = 38;
        about.add_css_class ("caption");
        append (about);
        append (picker_place);
        go = Crimson.pill ("Summarise", true);
        go.halign = Gtk.Align.START;
        go.clicked.connect (() => { if (asking != null) asking.cancel (); else ask (); });
        append (go);
        sheet.visible = false;
        sheet.valign = Gtk.Align.START;
        sheet.link.connect ((uri) => { if (uri.has_prefix ("line:")) follow (summarised_chapter, int.parse (uri.substring (5))); });
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.child = sheet;
        append (scroll);
    }

    /// Opens the panel for a passage; null when nothing is selected.
    public void offer (Passage? passage, string title, int chapter) {
        visible = true;
        if (asking != null) return;
        offered = passage != null && passage.problem () == "" ? passage : null;
        offered_title = title;
        offered_chapter = chapter;
        if (offered == null) about.label = (passage ?? new Passage ("", 0)).problem ();
        else about.label = ("The model is given the %s you selected and nothing else. It runs on this computer and sends nothing anywhere.").printf (
            offered.paragraphs.length == 1 ? "paragraph" : "%d paragraphs".printf (offered.paragraphs.length));
        // looked for each time it's opened: a model may have been added since
        if (picker == null) {
            picker = new Models.ModelPicker ("summarise_passage");
            picker.looked.connect (() => { update (); if (ask_at_once && go.sensitive) ask (); });
            picker_place.append (picker);
        }
        update ();
        if (go.sensitive) go.grab_focus ();
    }

    /// Closes the panel, stopping the model and forgetting the summary.
    public void shut () {
        if (picker != null) {
            picker.stop ();
            picker_place.remove (picker);
            picker = null;
        }
        if (asking != null) asking.cancel ();
        summarised = null;
        sheet.text = "";
        sheet.visible = false;
        visible = false;
    }

    private void update () {
        go.visible = picker != null && picker.ready;
        go.sensitive = asking != null || (picker != null && picker.ready && offered != null);
        go.label = (asking != null ? "Stop" : "Summarise").up ();
        if (picker != null) picker.sensitive = asking == null;
    }

    private void ask () {
        var m = picker.chosen ();
        if (m == null || offered == null) return;
        writer = m.name;
        summarised = offered;
        summarised_chapter = offered_chapter;
        raw.truncate ();
        var req = Models.Helper.request ("summarise_passage");
        req.set_string_member ("model", m.id);
        var given = new Json.Array ();
        foreach (var p in summarised.paragraphs) given.add_string_element (p);
        req.set_array_member ("paragraphs", given);
        sheet.visible = true;
        sheet.mark (null);
        sheet.question = offered_title;
        sheet.text = "";
        sheet.note = "";
        sheet.who_line = "Loading %s… The first summary takes longest.".printf (writer);
        var r = new Models.Request (picker.program, req, 900);
        asking = r;
        r.status.connect ((t) => {
            if (asking == r && t.has_prefix ("Generating")) sheet.who_line = "%s is reading and writing on this computer…".printf (writer);
        });
        r.delta.connect ((t) => {
            if (asking != r || summarised == null) return;
            raw.append (t);
            int known, unknown;
            sheet.markup = summarised.markup (raw.str, out known, out unknown);
        });
        r.done.connect ((ev) => {
            asking = null;
            update ();
            if (summarised != null) finished (ev.has_member ("cut"));
        });
        r.failed.connect ((code, message) => {
            asking = null;
            update ();
            if (summarised == null) return;     // closed meanwhile
            sheet.who_line = code == "cancelled" ? "You stopped %s.".printf (writer) : Models.ModelPicker.failure (writer, code, message);
            if (raw.len > 0) {
                sheet.mark ("Incomplete");
                sheet.note = "What's there is unfinished.";
            }
        });
        update ();
    }

    private void finished (bool cut) {
        int known, unknown;
        sheet.markup = summarised.markup (raw.str, out known, out unknown);
        sheet.who_line = "Written by %s on this computer at %s. Check it against the book: it can be wrong.".printf (
            writer, new DateTime.now_local ().format ("%-l:%M %p"));
        string[] notes = {};
        if (cut) { sheet.mark ("Incomplete"); notes += "It ran out of room before it finished."; }
        if (known > 0) notes += "¶ is a paragraph of the chapter. Choose one to see it.";
        else notes += "It doesn't say which paragraphs it's drawn from, so check it with more care.";
        if (unknown > 0) notes += "It also referred to paragraphs that aren't in the passage; those references were taken out.";
        sheet.note = string.joinv (" ", notes);
        sheet.announce ("Summary from %s ready".printf (writer), Gtk.AccessibleAnnouncementPriority.MEDIUM);
    }
}

}

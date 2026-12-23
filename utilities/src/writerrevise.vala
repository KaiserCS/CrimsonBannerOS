// SPDX-License-Identifier: GPL-3.0-or-later
// Writer's "Revise with a local model" (LOCAL-AI-PLAN.md, "Writer"): a model on this computer drafts a revision of the
// words selected, and nothing else of the document. The draft shows what would change; the document changes only when
// a person replaces the words, in one step to undo. Without Models, a model or its sandbox, it says what's missing.
using Utility;

public class ReviseWindow : Gtk.Window {
    private const string[] HOW = { "proofread", "plainer", "shorter", "instruction" };
    private const int MAX_CHARS = 6000;         // Models' helper's own limits (apps/models/helper.py)
    private const int MAX_PARAGRAPHS = 60;

    private WriterView view;
    private GenericArray<WPiece> pieces;
    private string[]? draft = null;
    private Models.ModelPicker picker;
    private Models.Request? asking = null;
    private StringBuilder raw = new StringBuilder ();
    private string writer = "";
    private bool at_once;
    private ulong watching;

    private Gtk.DropDown how;
    private Gtk.Entry instruction = new Gtk.Entry ();
    private Gtk.Button go;
    private Gtk.CheckButton changes = new Gtk.CheckButton.with_label ("Show what changes");
    private Gtk.Button copy;
    private Gtk.Button replace;
    private Models.AnswerSheet sheet = new Models.AnswerSheet ();
    private Gtk.Label status;

    /// at_once: ask as soon as a model is found (the pictures).
    public ReviseWindow (WriterView view, bool at_once) {
        Object (title: "Revise with a local model");
        this.view = view;
        this.at_once = at_once;
        pieces = view.selected_pieces ();
        set_default_size (680, 620);

        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        box.margin_start = 22; box.margin_end = 22; box.margin_top = 18; box.margin_bottom = 16;
        int chars = 0;
        foreach (var p in pieces) chars += p.text.char_count ();
        string problem = "";
        if (pieces.length == 0) problem = "Select the words to revise in the document, then open this again.";
        else if (chars > MAX_CHARS || pieces.length > MAX_PARAGRAPHS)
            problem = "That's too much at once. Select up to %d characters in up to %d paragraphs, a page or two, then open this again.".printf (MAX_CHARS, MAX_PARAGRAPHS);
        status = wrapped (problem != "" ? problem : ("The model is given the %s you selected and nothing else of the document. It runs on this " +
            "computer and sends nothing anywhere.").printf (pieces.length == 1 ? "words" : "%d paragraphs".printf (pieces.length)), "caption");
        box.append (status);

        how = new Gtk.DropDown.from_strings ({ "Correct mistakes", "Make it plainer", "Make it shorter", "Something else…" });
        how.update_property (Gtk.AccessibleProperty.LABEL, "What to do", -1);
        instruction.placeholder_text = "What to change, such as: make it friendlier";
        instruction.max_length = 300;
        instruction.update_property (Gtk.AccessibleProperty.LABEL, "What to change", -1);
        instruction.visible = false;
        how.notify["selected"].connect (() => {
            instruction.visible = how.selected == 3;
            if (instruction.visible) instruction.grab_focus ();
            update ();
        });
        instruction.changed.connect (update);
        instruction.activate.connect (() => { if (go.sensitive && asking == null) ask (); });
        go = Crimson.pill ("Draft a revision", true);
        go.clicked.connect (() => { if (asking != null) asking.cancel (); else ask (); });
        picker = new Models.ModelPicker ("revise_text");
        picker.hexpand = true;
        picker.looked.connect (() => { update (); if (at_once && go.sensitive) ask (); });
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        row.append (how);
        row.append (picker);
        go.valign = Gtk.Align.CENTER;
        row.append (go);
        row.visible = problem == "";
        box.append (row);
        box.append (instruction);

        sheet.visible = false;
        sheet.valign = Gtk.Align.START;
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.child = sheet;
        box.append (scroll);

        changes.active = true;
        changes.toggled.connect (show_draft);
        copy = Crimson.pill ("Copy");
        copy.clicked.connect (() => { if (draft != null) { get_clipboard ().set_text (string.joinv ("\n", draft)); status.label = "Copied."; } });
        replace = Crimson.pill ("Replace the selection", true);
        replace.clicked.connect (() => {
            if (draft != null && view.revise_pieces (pieces, draft)) close ();
            else moved_on ();
        });
        var foot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        changes.hexpand = true;
        foot.append (changes);
        foot.append (copy);
        foot.append (replace);
        box.append (foot);
        child = Crimson.glass_page (this, box, null, foot);
        update ();

        // the document can be worked on meanwhile; a draft of words that have changed can't be put in their place
        watching = view.changed.connect (() => { if (!view.pieces_current (pieces)) moved_on (); });
        close_request.connect (() => {
            if (watching != 0) { view.disconnect (watching); watching = 0; }
            picker.stop ();
            if (asking != null) asking.cancel ();
            return false;
        });
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, code, mods) => {
            if (k != Gdk.Key.Escape) return false;
            if (asking != null) asking.cancel (); else close ();
            return true;
        });
        ((Gtk.Widget) this).add_controller (keys);
    }

    private static Gtk.Label wrapped (string t, string css) {
        var l = new Gtk.Label (t);
        l.xalign = 0;
        l.wrap = true;
        l.add_css_class (css);
        return l;
    }

    private void update () {
        bool asks = how.selected != 3 || instruction.text.strip () != "";
        go.sensitive = asking != null || (picker.ready && asks && pieces.length > 0 && view.pieces_current (pieces));
        go.visible = picker.ready;
        go.label = (asking != null ? "Stop" : draft != null ? "Draft again" : "Draft a revision").up ();
        // one filled button at a time: asking, until there's a draft to use
        if (draft != null && asking == null && !unchanged ()) go.remove_css_class ("accent"); else go.add_css_class ("accent");
        how.sensitive = instruction.sensitive = picker.sensitive = asking == null;
        changes.visible = copy.visible = draft != null;
        replace.visible = draft != null && view.pieces_current (pieces) && !unchanged ();
    }

    private bool unchanged () {
        for (int i = 0; i < pieces.length; i++) if (draft[i] != pieces[i].text) return false;
        return true;
    }

    private void moved_on () {
        status.label = "The words you selected have changed in the document since. Copy the draft if you need it, or select the words and open this again.";
        if (asking != null) asking.cancel ();
        update ();
    }

    private void ask () {
        var m = picker.chosen ();
        if (m == null || pieces.length == 0) return;
        writer = m.name;
        draft = null;
        raw.truncate ();
        var req = Models.Helper.request ("revise_text");
        req.set_string_member ("model", m.id);
        req.set_string_member ("how", HOW[how.selected]);
        if (how.selected == 3) req.set_string_member ("instruction", instruction.text.strip ());
        var given = new Json.Array ();
        foreach (var p in pieces) given.add_string_element (p.text);
        req.set_array_member ("paragraphs", given);
        sheet.visible = true;
        sheet.mark (null);
        sheet.text = "";
        sheet.note = "";
        sheet.who_line = "Loading %s… The first draft takes longest.".printf (writer);
        asking = new Models.Request (picker.program, req, 900);
        asking.delta.connect ((t) => {
            raw.append (t);
            // the draft comes as data that means nothing until it's whole
            sheet.who_line = "%s is writing on this computer… %d characters".printf (writer, raw.str.char_count ());
        });
        asking.done.connect ((ev) => {
            asking = null;
            string[] texts = {};
            foreach (var p in pieces) texts += p.text;
            draft = revision_parse (raw.str, pieces.length);
            if (draft == null) {
                bool cut = ev.has_member ("cut");
                failed (cut ? "%s ran out of room before it finished. Select fewer words, then try again.".printf (writer)
                            : "%s's draft didn't match the paragraphs you selected, so it was set aside. Try again, or try another model.".printf (writer));
                return;
            }
            sheet.who_line = "Drafted by %s on this computer at %s. Read it before you use it: it can change what you meant.".printf (
                writer, new DateTime.now_local ().format ("%-l:%M %p"));
            sheet.note = unchanged () ? "It suggests no changes. That doesn't mean there's nothing to correct: small models miss mistakes."
                                      : revision_figures_note (string.joinv ("\n", texts), string.joinv ("\n", draft));
            if (revision_figures_note (string.joinv ("\n", texts), string.joinv ("\n", draft)) != "") sheet.mark ("Check figures");
            show_draft ();
            update ();
            sheet.announce ("Draft from %s ready".printf (writer), Gtk.AccessibleAnnouncementPriority.MEDIUM);
        });
        asking.failed.connect ((code, message) => {
            asking = null;
            failed (code == "cancelled" ? "Stopped. Nothing was changed." : Models.ModelPicker.failure (writer, code, message));
        });
        update ();
    }

    private void failed (string message) {
        sheet.who_line = message;
        sheet.text = "";
        sheet.note = "";
        update ();
        sheet.announce (message, Gtk.AccessibleAnnouncementPriority.MEDIUM);
    }

    private void show_draft () {
        if (draft == null) return;
        string[] parts = {};
        for (int i = 0; i < draft.length; i++)
            parts += changes.active ? revision_markup (pieces[i].text, revision_edits (pieces[i].text, draft[i])) : Markup.escape_text (draft[i]);
        sheet.markup = string.joinv ("\n\n", parts);
    }
}

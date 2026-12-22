// SPDX-License-Identifier: GPL-3.0-or-later
// Notes: plain text notes that save as you type, with search, pinning, and delete with undo. Every note is a .txt
// file in ~/.config/redstaros/notes, so other programs can edit them too. The notes lie on the desk as paper cards, and
// the open one is a ruled notepad under a stitched binding in the accent, with a ribbon when it's pinned (notepaper.vala).
using Utility;

int main (string[] args) {
    return Utility.run ("org.redstaros.Notes", args, (app, sample) => new NotesWindow (app, sample));
}

class NotesWindow : Gtk.ApplicationWindow {
    private NoteStore store;
    private Note? current;
    private Note? pending_delete;
    private bool loading;
    private bool refreshing;
    private bool dirty;
    private uint save_timer;
    private uint undo_timer;

    private Gtk.SearchEntry search = new Gtk.SearchEntry ();
    private Gtk.Label count = Crimson.kicker ("");
    private Gtk.ListBox list = new Gtk.ListBox ();
    private Gtk.Stack list_stack = new Gtk.Stack ();
    private Gtk.Label empty_title = new Gtk.Label ("");
    private Gtk.Label empty_text = new Gtk.Label ("");
    private RuledPage editor = new RuledPage ();
    private NoteRibbon ribbon = new NoteRibbon ();
    private Gtk.Button pin;
    private Gtk.Label status = new Gtk.Label ("");
    private Gtk.Label words = new Gtk.Label ("");
    private Gtk.Revealer undo = new Gtk.Revealer ();
    private GenericArray<Note> shown = new GenericArray<Note> ();

    public NotesWindow (Gtk.Application app, bool sample) {
        Object (application: app, title: "Notes");
        set_default_size (780, 540);
        if (sample) {
            string dir;
            try { dir = DirUtils.make_tmp ("notes-sample-XXXXXX"); } catch (Error e) { dir = Environment.get_tmp_dir (); }
            store = new NoteStore (dir);
            try {
                var b = store.create (); store.save (b, "Shopping\nBread, rice, onions, tea");
                var c = store.create (); store.save (c, "Ideas for the reading room\nA serif that reads well at night; bookmarks by chapter.");
                // the newest, so it's the one open: pinned, with lines enough to wrap
                var a = store.create (); store.save (a, "Meeting with the committee\nAgenda: the next release, the hardware checklist, and Atlas's layers.\n\n1. Release: the installer's recovery step is tested on two laptops.\n2. Hardware: the checklist goes to the branches on Friday.");
                a.pinned = true;
            } catch (Error e) { }
        } else {
            store = new NoteStore ();
            store.load ();
        }

        var b = body ();
        Gtk.Box actions;
        b.append (header ("notes", "Notes", out actions));
        var add = Crimson.pill ("New note", true);
        add.tooltip_text = "New note (Ctrl+N)";
        add.clicked.connect (new_note);
        actions.append (add);

        // the list
        var left = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        left.width_request = 260;
        left.margin_end = 10;
        search.placeholder_text = "Search notes";
        search.search_changed.connect (() => refresh ());
        left.append (search);
        count.margin_top = 12; count.margin_bottom = 6; count.margin_start = 4;
        left.append (count);
        list.selection_mode = Gtk.SelectionMode.SINGLE;
        list.add_css_class ("note-cards");
        list.row_selected.connect ((row) => {
            if (refreshing || row == null) return;
            flush ();
            current = shown[row.get_index ()];
            load_editor ();
        });
        var scroll = new Gtk.ScrolledWindow ();
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        scroll.vexpand = true;
        scroll.child = list;
        var empty = new Gtk.Box (Gtk.Orientation.VERTICAL, 4);
        empty.valign = Gtk.Align.CENTER;
        empty.margin_start = 12; empty.margin_end = 12;
        empty_title.add_css_class ("heading");
        empty_text.add_css_class ("caption");
        empty_text.add_css_class ("muted");
        empty_text.wrap = true;
        empty_text.justify = Gtk.Justification.CENTER;
        empty.append (empty_title);
        empty.append (empty_text);
        list_stack.add_named (scroll, "list");
        list_stack.add_named (empty, "empty");
        list_stack.vexpand = true;
        left.append (list_stack);

        // the note: a notepad, its binding holding the note's actions, the ruled page below, the counts at its foot
        var right = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        right.hexpand = true;
        right.margin_start = 10;
        var pad = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
        pad.add_css_class ("notepad");
        pad.vexpand = true;
        pad.overflow = Gtk.Overflow.HIDDEN;
        var binding = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        binding.add_css_class ("notepad-binding");
        var bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
        bar.add_css_class ("notepad-stitch");
        bar.hexpand = true;
        pin = new Gtk.Button.with_label ("Pin");
        pin.add_css_class ("flat");
        pin.clicked.connect (() => {
            if (current == null) return;
            current.pinned = !current.pinned;
            store.save_pins ();
            refresh ();
        });
        var del = new Gtk.Button.with_label ("Delete");
        del.add_css_class ("flat");
        del.clicked.connect (delete_note);
        status.hexpand = true;
        status.xalign = 1;
        status.margin_end = 6;
        bar.append (pin); bar.append (del); bar.append (status);
        binding.append (bar);
        pad.append (binding);
        editor.add_css_class ("notes-editor");
        editor.update_property (Gtk.AccessibleProperty.LABEL, "Note", -1);
        editor.buffer.changed.connect (() => {
            if (loading || current == null) return;
            dirty = true;
            status.label = "Saving…";
            update_words ();
            if (save_timer != 0) GLib.Source.remove (save_timer);
            save_timer = Timeout.add (800, () => { save_timer = 0; flush (); refresh (); return GLib.Source.REMOVE; });
        });
        var es = new Gtk.ScrolledWindow ();
        es.vexpand = true;
        es.hscrollbar_policy = Gtk.PolicyType.NEVER;
        es.child = editor;
        es.add_css_class ("notepad-page");
        var page = new Gtk.Overlay ();
        page.child = es;
        ribbon.margin_end = 26;
        ribbon.tooltip_text = "Pinned";
        page.add_overlay (ribbon);
        pad.append (page);
        words.add_css_class ("notepad-foot");
        words.xalign = 1;
        pad.append (words);
        right.append (pad);
        var undo_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        undo_row.add_css_class ("undo-bar");
        var gone = new Gtk.Label ("Note deleted.");
        gone.hexpand = true;
        gone.xalign = 0;
        var undo_b = new Gtk.Button.with_label ("Undo");
        undo_b.add_css_class ("flat");
        undo_b.clicked.connect (undo_delete);
        undo_row.append (gone); undo_row.append (undo_b);
        undo.child = undo_row;
        undo.reveal_child = false;
        right.append (undo);

        var cols = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        cols.vexpand = true;
        cols.append (left);
        cols.append (right);
        b.append (cols);
        child = glass_page (this, b);

        var keys = new Gtk.ShortcutController ();
        keys.scope = Gtk.ShortcutScope.GLOBAL;
        keys.add_shortcut (new Gtk.Shortcut (Gtk.ShortcutTrigger.parse_string ("<Control>n"), new Gtk.CallbackAction (() => { new_note (); return true; })));
        keys.add_shortcut (new Gtk.Shortcut (Gtk.ShortcutTrigger.parse_string ("<Control>f"), new Gtk.CallbackAction (() => { search.grab_focus (); return true; })));
        ((Gtk.Widget) this).add_controller (keys);
        close_request.connect (() => { flush (); commit_delete (); return false; });

        if (store.notes.length == 0) { try { store.create (); } catch (Error e) { } }
        current = store.latest ();
        refresh ();
        load_editor ();
    }

    private void refresh () {
        refreshing = true;
        var q = search.text.strip ();
        shown = store.list (q);
        Gtk.Widget? c;
        while ((c = list.get_first_child ()) != null) list.remove (c);
        Gtk.ListBoxRow? select = null;
        for (int i = 0; i < shown.length; i++) {
            var n = shown[i];
            var grid = new Gtk.Grid ();
            grid.column_spacing = 8;
            grid.margin_top = 4; grid.margin_bottom = 4; grid.margin_start = 2; grid.margin_end = 2;
            var t = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 5);
            t.hexpand = true;
            if (n.pinned) {
                var mark = new Gtk.Image.from_icon_name ("view-pin-symbolic");
                mark.pixel_size = 13;
                mark.tooltip_text = "Pinned";
                t.append (mark);
            }
            var tl = new Gtk.Label (n.title);
            tl.add_css_class ("heading");
            tl.xalign = 0;
            tl.hexpand = true;
            tl.ellipsize = Pango.EllipsizeMode.END;
            tl.max_width_chars = 1;
            t.append (tl);
            var d = new Gtk.Label (n.date_text);
            d.add_css_class ("caption");
            d.add_css_class ("muted");
            var p = new Gtk.Label (n.preview);
            p.add_css_class ("caption");
            p.add_css_class ("muted");
            p.xalign = 0;
            p.ellipsize = Pango.EllipsizeMode.END;
            p.max_width_chars = 1;
            grid.attach (t, 0, 0); grid.attach (d, 1, 0); grid.attach (p, 0, 1, 2, 1);
            list.append (grid);
            if (n == current) select = list.get_row_at_index (i);
        }
        list.select_row (select);
        refreshing = false;
        list_stack.visible_child_name = shown.length == 0 ? "empty" : "list";
        empty_title.label = q.length > 0 ? "No matching notes" : "No notes yet";
        empty_text.label = q.length > 0 ? "Try other words, or clear the search." : "Press New note (Ctrl+N) and start typing; notes save as you go.";
        count.label = q.length > 0 ? "%d MATCHING".printf (shown.length) : "%d NOTE%s".printf (store.notes.length, store.notes.length == 1 ? "" : "S");
        show_pinned ();
    }

    private void show_pinned () {
        bool on = current != null && current.pinned;
        pin.label = on ? "Unpin" : "Pin";
        ribbon.visible = on;
    }

    private void load_editor () {
        loading = true;
        editor.buffer.text = current != null ? current.text : "";
        loading = false;
        editor.sensitive = current != null;
        show_pinned ();
        status.label = "";
        update_words ();
    }

    private void update_words () { words.label = word_count (editor.buffer.text); }

    private void flush () {
        if (!dirty || current == null) return;
        try {
            store.save (current, editor.buffer.text);
            dirty = false;
            status.label = "Saved";
        } catch (Error e) { status.label = "Couldn't save: " + e.message; }
    }

    private void new_note () {
        flush ();
        search.text = "";
        try { current = store.create (); } catch (Error e) { status.label = "Couldn't make a note: " + e.message; return; }
        refresh ();
        load_editor ();
        editor.grab_focus ();
    }

    private void delete_note () {
        if (current == null) return;
        flush ();
        commit_delete ();                                 // an earlier delete becomes final
        pending_delete = current;
        store.take (current);
        if (store.notes.length == 0) { try { store.create (); } catch (Error e) { } }
        current = store.latest ();
        refresh ();
        load_editor ();
        undo.reveal_child = true;
        if (undo_timer != 0) GLib.Source.remove (undo_timer);
        undo_timer = Timeout.add_seconds (8, () => { undo_timer = 0; commit_delete (); return GLib.Source.REMOVE; });
    }

    private void undo_delete () {
        if (pending_delete == null) return;
        if (undo_timer != 0) { GLib.Source.remove (undo_timer); undo_timer = 0; }
        var back = pending_delete;
        pending_delete = null;
        store.give_back (back);
        undo.reveal_child = false;
        current = back;
        refresh ();
        load_editor ();
    }

    /// The note's file goes only once the undo bar has.
    private void commit_delete () {
        if (undo_timer != 0) { GLib.Source.remove (undo_timer); undo_timer = 0; }
        undo.reveal_child = false;
        if (pending_delete == null) return;
        store.forget (pending_delete);
        pending_delete = null;
    }
}

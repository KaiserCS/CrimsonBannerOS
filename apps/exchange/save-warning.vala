// SPDX-License-Identifier: GPL-3.0-or-later
// A save failure stays visible across page changes until the working record is saved or replaced.
internal class Exchange.SaveWarning : Gtk.Box {
    private Gtk.Label reason = new Gtk.Label ("");
    public signal void retry ();

    public SaveWarning () {
        Object (orientation: Gtk.Orientation.VERTICAL, spacing: 6);
        visible = false;
        reason.wrap = true;
        reason.wrap_mode = Pango.WrapMode.WORD_CHAR;
        reason.max_width_chars = 24;
        reason.xalign = 0;
        append (reason);
        var button = Crimson.pill ("Retry save");
        button.clicked.connect (() => retry ());
        append (button);
    }

    public void failed (Error e) {
        reason.label = "Changes not saved. " + e.message;
        visible = true;
    }
}

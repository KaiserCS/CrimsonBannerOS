// SPDX-License-Identifier: GPL-3.0-or-later
// Security keys and passkeys for sites (WebAuthn). WebKitGTK has none of it, so the pieces are ours: data/passkeys.js is what a page
// sees, passkey-model.vala reads what's asked, seckey.c talks to a key, and passkey-safe.vala has those kept on this computer.
//
// A key's answer is only safe if the site it's for is the one that's really asking. So:
//   • The site is the browser's own word (the page that's there, its origin and its connection), never the page's.
//   • Requests come from the page itself, not from frames in it, over an encrypted connection.
//   • The person sees the site's name in a window of ours, and nothing is told to the site until they touch the key,
//     or choose a passkey here and show that it's them.
//   • The site learns nothing about the keys someone has, or why it didn't work.
namespace Online.Keys {

private const string WORLD = "crimson-keys";

public class Desk : Object {
    /// The request being dealt with: one at a time, as there's one person.
    public Prompt? prompt { get; private set; }
    /// Where passkeys are kept here, and what makes certain who's asking for one.
    public Safe safe { get; private set; }
    public Doorkeeper door { get; private set; }
    private unowned App app;
    private unowned Tab? asking;
    private string page = "";               // its mark
    private bool busy;
    private string page_script;
    private string door_script;

    public Desk (App app) {
        this.app = app;
        if (app.self_test) {
            var pretend = new PretendSafe ();
            safe = pretend;
            door = pretend;
        } else {
            safe = new KeyringSafe ();
            door = new Polkit ();
        }
        try {
            page_script = (string) resources_lookup_data ("/org/redstaros/Online/passkeys.js", ResourceLookupFlags.NONE).get_data ();
            door_script = (string) resources_lookup_data ("/org/redstaros/Online/passkeys-door.js", ResourceLookupFlags.NONE).get_data ();
        } catch (Error e) { error ("%s", e.message); }
    }

    /// A new tab: its pages can ask. Before the runner settles its scripts (extensions.vala).
    public void follow (Tab t) {
        new Line (this, t, t.seat.ucm);
        // a name nothing else in the page would stumble on
        var channel = "('k" + Uuid.string_random () + "');";
        t.seat.scripts.add (new WebKit.UserScript.for_world (door_script + channel, WebKit.UserContentInjectedFrames.TOP_FRAME, WebKit.UserScriptInjectionTime.START, WORLD, null, null));
        t.seat.scripts.add (new WebKit.UserScript (page_script + channel, WebKit.UserContentInjectedFrames.TOP_FRAME, WebKit.UserScriptInjectionTime.START, null, null));
    }

    /// The tab went to another page, or is gone: what the last one asked is over.
    public void left (Tab t) { if (asking == t) { page = ""; if (prompt != null) prompt.end (); } }

    /// Who's really there: the page's mark and its origin, asked of the page now in the tab in a world pages can't reach.
    private async string there (Tab t) {
        try { return (yield t.view.evaluate_javascript ("crimsonPage + ' ' + self.origin", -1, WORLD, null)).to_string (); }
        catch (Error e) { return ""; }
    }

    internal async string hear (Tab t, string message) {
        try {
            if (message.length > 512 * 1024) throw new Refusal.TYPE ("Too much was asked at once");
            var p = new Json.Parser ();
            p.load_from_data (message);
            var root = p.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) throw new Refusal.TYPE ("Unknown request");
            var o = root.get_object ();
            var mark = o.get_string_member_with_default ("page", "");
            if (o.get_string_member_with_default ("op", "") == "cancel") {
                if (asking == t && page == mark && which == o.get_int_member_with_default ("which", -1) && prompt != null) prompt.end ();
                return "{}";
            }
            if (o.get_string_member_with_default ("op", "") == "here") return told ({}, {}, 0, false, yield can_keep ());
            if (busy || t.gone || !t.in_front || t.reader || t.key_refusals >= 3) throw new Refusal.NOT_ALLOWED (NOT_ALLOWED);
            busy = true;
            try { return yield deal (t, o, mark); }
            finally {
                busy = false;
                asking = null;
                page = "";
                if (prompt != null) prompt.forget ();
                prompt = null;
            }
        } catch (Error e) { return refusal (e); }
    }
    private int64 which;

    /// A site may ask whether a passkey can be kept on this computer. Not whether there is one.
    private async bool can_keep () {
        if (!door.can) return false;
        try { yield safe.find ("", false); return true; } catch (Error e) { return false; }
    }

    private async string deal (Tab t, Json.Object o, string mark) throws Error {
        asking = t;
        page = mark;
        which = o.get_int_member_with_default ("n", 0);
        string host, origin = origin_of (t.shown_uri, out host);
        // (`page` is emptied if the tab goes elsewhere meanwhile)
        if ((yield there (t)) != mark + " " + origin || mark == "" || page != mark || t.gone) throw new Refusal.NOT_ALLOWED (NOT_ALLOWED);
        if (!may_ask (origin, host) || !t.encrypted && origin.has_prefix ("https:")) throw new Refusal.SECURITY ("Security keys need an encrypted connection");
        var ask = new Ask (o, host);

        // what's here for this site; null when there's nowhere to keep any, or it couldn't do what the site needs
        GenericArray<Held>? mine = null;
        bool known = false;
        if (ask.here && (!ask.create || -7 in ask.algorithms) && (ask.verify != Wish.MUST || door.can)) try {
            var all = yield safe.find (ask.rp, false);
            mine = new GenericArray<Held> ();
            foreach (var h in all) if (ask.create || ask.list.length == 0 || listed (ask, h)) mine.add (h);
            if (ask.create) foreach (var h in all) if (listed (ask, h)) known = true;
        } catch (Error e) { mine = null; }
        if (page != mark || t.gone || ask.create && mine == null && !ask.away) throw new Refusal.NOT_ALLOWED (NOT_ALLOWED);

        var client = ask.client_data (origin);
        prompt = new Prompt (this, t.window, ask, host, t.in_private, client, mine, known);
        app.happened ("key-prompt");
        var r = yield prompt.run ();
        if (page != mark || t.gone) throw new Refusal.NOT_ALLOWED (NOT_ALLOWED);
        if (r == null) {
            t.key_refusals++;
            var why = prompt.trouble;
            if (why == "InvalidStateError") throw new Refusal.INVALID_STATE ("The key is already registered");
            if (why == "ConstraintError") throw new Refusal.CONSTRAINT ("The key can't do what the site needs");
            if (why == "NotSupportedError") throw new Refusal.NOT_SUPPORTED ("The key can't make any of the site's kinds of signature");
            throw new Refusal.NOT_ALLOWED (NOT_ALLOWED);
        }
        t.key_refusals = 0;
        if (ask.create) {
            app.passwords.changed ();
            return told ({ "id", "client", "auth", "attestation", "key" }, { r.id, to_text (client.data), to_text (r.auth), to_text (attestation (r.auth)), to_text (r.key) }, r.algorithm, r.kept, r.here);
        }
        return told ({ "id", "client", "auth", "signature", "user" }, { r.id, to_text (client.data), to_text (r.auth), to_text (r.signature), to_text (r.user) }, 0, false, r.here);
    }

    private static bool listed (Ask ask, Held h) {
        foreach (var id in ask.list) if (to_text (id.get_data ()) == h.id) return true;
        return false;
    }
}

/// A tab's way to the desk. It says which tab a message came from, whatever the message says.
private class Line : Object {
    private weak Desk desk;
    private weak Tab tab;

    public Line (Desk desk, Tab tab, WebKit.UserContentManager ucm) {
        this.desk = desk;
        this.tab = tab;
        Signal.connect_object (ucm, "script-message-with-reply-received::crimson_key", (Callback) got, this, 0);
        ucm.register_script_message_handler_with_reply ("crimson_key", WORLD);
        ucm.set_data ("crimson-key", this);         // it lasts as long as the tab's pages do
    }

    private static bool got (WebKit.UserContentManager ucm, JSC.Value value, WebKit.ScriptMessageReply reply, Line self) {
        self.pass.begin (value.is_string () ? value.to_string () : "", reply, value.get_context ());
        return true;
    }

    private async void pass (string message, WebKit.ScriptMessageReply reply, JSC.Context context) {
        var t = tab;
        reply.return_value (new JSC.Value.string (context, t != null ? yield desk.hear (t, message) : refusal (new Refusal.NOT_ALLOWED (NOT_ALLOWED))));
    }
}

/// Our window over the browser's: who's asking, what to do now, and Cancel.
public class Prompt : Gtk.Window {
    private Ask ask;
    private weak Desk desk;
    private GenericArray<Held>? mine;       // the passkeys here that would do; null: none can be
    private bool known;                     // the site says that one of them is registered already
    private Held? using;                    // the one chosen; or, with `making`, a new one
    private bool making;
    private Cancellable stop = new Cancellable ();
    private int64 offered_at;
    private Job? job;
    private uint8[] hash;
    private SourceFunc? resume;
    private bool over;
    private bool failed;
    private uint timer = 0;
    private int64 asked_at;                 // when the PIN was asked for
    private int least = 0;                  // a new PIN's fewest characters; 0: it isn't a new one

    private Gtk.Box lamp = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
    private Gtk.Label words = new Gtk.Label ("");
    private Gtk.Box pins = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
    private Gtk.PasswordEntry pin = new Gtk.PasswordEntry ();
    private Gtk.PasswordEntry again = new Gtk.PasswordEntry ();
    private Gtk.Box accounts = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    private Gtk.Button cancel = Crimson.pill ("Cancel");
    private Gtk.Button go = Crimson.pill ("Continue", true);

    public string shown_words { get { return words.label; } }
    public string shown_site { get; private set; }
    public bool wants_pin { get { return pins.visible; } }
    public bool has_failed { get { return failed; } }
    /// The web's name for what went wrong, once it's over; else null.
    public string? trouble { get; private set; default = null; }

    public Prompt (Desk desk, Gtk.Window parent, Ask ask, string host, bool in_private, string client, GenericArray<Held>? mine, bool known) {
        Object (transient_for: parent, modal: true, resizable: false, title: mine != null ? "Passkey" : "Security key", default_width: 460);
        this.desk = desk;
        this.ask = ask;
        this.mine = mine;
        this.known = known;
        var sum = new Checksum (ChecksumType.SHA256);
        sum.update (client.data, client.length);
        hash = new uint8[32];
        size_t n = 32;
        sum.get_digest (hash, ref n);

        add_css_class ("crimson-ask");
        add_css_class ("key-prompt");
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        box.margin_start = box.margin_end = 24;
        box.margin_top = 22;
        box.margin_bottom = 20;
        shown_site = host;
        bool either = asks_where ();
        string title = ask.create ? (either ? "Make a passkey for %s?" : "Register a security key with %s?") : either ? "Sign in to %s?" : "Sign in to %s with your security key?";
        var heading = new Gtk.Label (title.printf (host));
        heading.add_css_class ("ask-heading");
        wrapped (heading, 44);
        box.append (heading);
        if (ask.create) {
            var who = Keys.shown (ask.name != "" ? ask.name : ask.display);
            if (who != "") box.append (note ("Account: " + who));
            if (in_private && (ask.keep != Wish.NO || either)) box.append (note ("The key keeps this account's name. Closing the private window doesn't remove it."));
        }

        var state = Crimson.panel (Gtk.Orientation.HORIZONTAL, 14);
        lamp.add_css_class ("key-lamp");
        lamp.valign = Gtk.Align.CENTER;
        state.append (lamp);
        wrapped (words, 40);
        words.hexpand = true;
        state.append (words);
        box.append (state);

        field (pin, "The key's PIN");
        field (again, "The same PIN again");
        pins.append (pin);
        pins.append (again);
        box.append (pins);
        box.append (accounts);

        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        row.halign = Gtk.Align.END;
        row.append (cancel);
        row.append (go);
        cancel.clicked.connect (() => end (failed));
        go.clicked.connect (carry_on);
        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => {
            if (k != Gdk.Key.Escape) return false;
            end (failed);
            return true;
        });
        box.add_controller (keys);
        close_request.connect (() => { if (!over) end (failed); return false; });
        child = Crimson.glass_page (this, box, null, row);
    }

    private static void wrapped (Gtk.Label l, int wide) {
        l.xalign = 0;
        l.wrap = true;
        l.wrap_mode = Pango.WrapMode.WORD_CHAR;
        l.max_width_chars = wide;
    }

    private static Gtk.Label note (string s) {
        var l = Crimson.muted (s);
        wrapped (l, 56);
        return l;
    }

    private void field (Gtk.PasswordEntry e, string name) {
        e.show_peek_icon = true;
        e.placeholder_text = name;
        e.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        e.activate.connect (carry_on);
    }

    /// Until the person, the key or the clock ends it. Null: called off, or it failed (`trouble`).
    public async Said? run () {
        resume = run.callback;
        timer = Timeout.add_seconds (ask.seconds, () => { timer = 0; end (false); return Source.REMOVE; });
        begin_again ();
        present ();
        cancel.grab_focus ();
        yield;
        return answer;
    }
    private Said? answer = null;

    /// Closes it. The site hears that it was called off, or, when it `went_wrong`, what the standard lets it know of that.
    public void end (bool went_wrong = false) {
        if (over) return;
        if (went_wrong && trouble == null && job != null) trouble = job.error ();
        finish ();
    }
    private void finish () {
        over = true;
        stop.cancel ();
        pin.text = again.text = "";
        if (timer != 0) { Source.remove (timer); timer = 0; }
        job = null;                                 // the key stops blinking
        close ();
        if (resume != null) Idle.add ((owned) resume);
    }

    /// The key did it.
    private void done () {
        if (over) return;
        var r = new Said ();
        r.id = to_text (job.credential_id ().get_data ());
        r.auth = job.auth_data ().get_data ();
        if (ask.create) {
            r.key = job.public_key ().get_data ();
            r.algorithm = job.algorithm ();
            r.kept = job.kept ();
        } else {
            r.signature = job.signature ().get_data ();
            var user = job.user_id ();
            if (user != null) r.user = user.get_data ();
        }
        answer = r;
        finish ();
    }

    /// Done with. The job and this window know each other, so one has to let go.
    public void forget () {
        job = null;
        using = null;
        mine = null;
        Gtk.Widget? old;
        while ((old = accounts.get_first_child ()) != null) accounts.remove (old);
    }

    // ── on this computer, or on a key ──

    private bool asks_where () { return mine != null && (ask.create || mine.length > 0); }

    private void begin_again () {
        failed = false;
        trouble = null;
        using = null;
        making = false;
        if (!asks_where ()) { start (); return; }
        show_step (Step.ACCOUNT, ask.create ? "Where should it be kept?" : "Which one?");
        if (ask.create) choice ("On This Computer", () => { making = true; use_here.begin (); });
        else foreach (var h in mine) {
            var one = h;
            choice ("%s, on this computer".printf (h.title), () => { using = one; use_here.begin (); });
        }
        if (ask.away) choice ("On a Security Key", start);
        offered_at = get_monotonic_time ();
        cancel.grab_focus ();
    }

    private delegate void Act ();
    private void choice (string name, owned Act act) {
        var b = Crimson.pill (name);
        // a click or a key that was meant for the page mustn't land here
        b.clicked.connect (() => { if (!over && get_monotonic_time () - offered_at > 500000) act (); });
        accounts.append (b);
    }

    /// Makes one here, or signs in with one.
    private async void use_here () {
        if (making && known) { go_wrong ("This computer already has a passkey for this account.", "InvalidStateError"); return; }
        bool checked = false;
        if (ask.verify != Wish.NO && desk.door.can) {
            show_step (Step.WORKING, "Checking that it's you…");
            checked = yield desk.door.is_them (stop);
            if (over) return;
            if (!checked) { go_wrong ("It wasn't confirmed that it's you."); return; }
        }
        show_step (Step.WORKING, making ? "Making the passkey…" : "Signing in…");
        try {
            Said? r = null;
            if (making) {
                Held? made;
                r = Held.make (ask, checked, out made);
                if (r != null) {
                    // beside an earlier one for the same account: the site may yet turn this one down
                    yield desk.safe.save (made);
                    if (over) { yield desk.safe.remove (made); return; }
                }
            } else {
                if (using.key == null) {
                    foreach (var h in yield desk.safe.find (ask.rp, true)) if (h.id == using.id) using.key = h.key;
                }
                if (!over && using.key == null) { go_wrong ("The keyring is still locked."); return; }
                r = using.sign (checked, hash);
            }
            if (over) return;
            if (r == null) { go_wrong ("The passkey couldn't be used."); return; }
            answer = r;
            finish ();
        } catch (Error e) {
            printerr ("online: passkeys: %s\n", e.message);
            if (!over) go_wrong ("The keyring didn't open.");
        }
    }

    private void go_wrong (string why, string? told = null) {
        failed = true;
        trouble = told;
        show_step (Step.FAILED, why);
    }

    private void start () {
        failed = false;
        job = new Job (ask.create, ask.rp, hash);
        if (ask.create) {
            job.set_user (ask.user, ask.name, ask.display, ask.rp_name);
            foreach (var a in ask.algorithms) job.add_algorithm (a);
        }
        for (int i = 0; i < ask.list.length; i++) job.add_credential (ask.list[i].get_data ());
        job.set_wishes (ask.verify, ask.keep);
        show_step (Step.WORKING, "Looking for your key…");
        job.start (told);
    }

    private void told (Step step, int number) {
        if (over) return;
        switch (step) {
        case Step.INSERT: show_step (step, "Plug in your security key."); break;
        case Step.CHOOSE: show_step (step, "Touch the key you want to use."); break;
        case Step.WORKING: show_step (step, "Talking to your key…"); break;
        case Step.TOUCH: show_step (step, "Touch your key."); break;
        case Step.PIN:
            least = 0;
            if (number < 0) show_step (step, "Type the key's PIN. The site doesn't see it.");
            else if (number == 1) show_step (step, "That PIN is wrong. One try is left. After that the key locks for good, and only erasing it opens it again.");
            else show_step (step, "That PIN is wrong. %d tries are left.".printf (number));
            break;
        case Step.NEW_PIN:
            least = number;
            show_step (step, "This key has no PIN yet, and the site needs one. Choose one of at least %d characters. You'll need it wherever you use this key.".printf (number));
            break;
        case Step.ACCOUNT:
            show_step (step, "Which account?");
            for (int i = 0; i < number; i++) accounts.append (account (i));
            accounts.get_first_child ().grab_focus ();
            break;
        case Step.DONE: done (); break;
        case Step.FAILED:
            failed = true;
            show_step (step, job.why ());
            break;
        }
    }

    private Gtk.Button account (int i) {
        var b = Crimson.pill (Keys.shown (job.account (i)));
        b.clicked.connect (() => job.pick (i));
        return b;
    }

    private void show_step (Step step, string say) {
        words.label = say;
        words.update_property (Gtk.AccessibleProperty.LABEL, say, -1);
        if (step == Step.TOUCH || step == Step.CHOOSE) lamp.add_css_class ("on"); else lamp.remove_css_class ("on");
        bool typing = step == Step.PIN || step == Step.NEW_PIN;
        pin.text = again.text = "";
        pins.visible = typing;
        again.visible = step == Step.NEW_PIN;
        accounts.visible = step == Step.ACCOUNT;
        Gtk.Widget? old;
        while ((old = accounts.get_first_child ()) != null) accounts.remove (old);
        go.visible = typing || step == Step.FAILED;
        Crimson.reword_key (go, step == Step.FAILED ? "Try Again" : "Continue");
        Crimson.reword_key (cancel, step == Step.FAILED ? "Close" : "Cancel");
        if (typing) { pin.grab_focus (); asked_at = get_monotonic_time (); }
        else if (step == Step.FAILED) go.grab_focus ();
        else cancel.grab_focus ();
    }

    private void carry_on () {
        if (over) return;
        if (failed) { begin_again (); return; }
        // someone still typing into the page when this came up mustn't spend one of the key's tries
        if (job == null || !pins.visible || pin.text == "" || get_monotonic_time () - asked_at < 500000) return;
        if (least > 0) {
            if (pin.text.char_count () < least || pin.text.length > 63) { words.label = "Choose a PIN of at least %d characters, and no more than 63.".printf (least); return; }
            if (pin.text != again.text) { words.label = "The two aren't the same."; again.text = ""; again.grab_focus (); return; }
        }
        var typed = pin.text;
        show_step (Step.WORKING, "Talking to your key…");
        job.answer (typed);
    }

    /// For the self-test.
    public void type (string text) { pin.text = again.text = text; asked_at = 0; go.clicked (); }
    public void press_go () { go.clicked (); }
    public void press_cancel () { cancel.clicked (); }
    public void press_account (int i) {
        offered_at = 0;
        var b = accounts.get_first_child ();
        while (i-- > 0 && b != null) b = b.get_next_sibling ();
        if (b != null) ((Gtk.Button) b).clicked ();
    }
}

}

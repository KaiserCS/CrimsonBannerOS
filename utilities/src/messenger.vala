// SPDX-License-Identifier: GPL-3.0-or-later
// Messenger: Crimson Banner's own private network, computer to computer (messengermodel.vala says how). It keeps
// running in the background from sign-in (crimson-messenger --background, /etc/xdg/autostart), so messages arrive and
// notify when its window is closed, and it holds messages for contacts who are away.
//   crimson-messenger [--background] [--share TEXT] [--sample [chats|directory|network|add|first]] [--screenshot FILE] [--light]
using Utility;

delegate void Act ();

int main (string[] args) {
    bool sample = false, light = false;
    string? shot = null, page = null;
    for (int i = 1; i < args.length; i++) {
        switch (args[i]) {
        case "--sample": sample = true; if (i + 1 < args.length && !args[i + 1].has_prefix ("-")) page = args[++i]; break;
        case "--screenshot": if (i + 1 < args.length) shot = args[++i]; break;
        case "--light": light = true; break;
        }
    }
    var flags = ApplicationFlags.HANDLES_COMMAND_LINE;
    if (sample || shot != null) flags |= ApplicationFlags.NON_UNIQUE;
    var app = new Gtk.Application ("org.redstaros.Messenger", flags);
    Network? net = null;
    MessengerWindow? win = null;
    bool held = false;
    // the network, once; the window when asked for (not for --background)
    Act start_net = () => {
        if (net != null) return;
        prepare_look (light);
        net = new Network (sample ? sample_store () : new MessengerStore (MessengerStore.default_dir ()), sample);
        net.app = app;
        if (!sample) net.start ();
        if (!held && !sample) { app.hold (); held = true; }      // keeps running for the network, window or not
    };
    Act show = () => {
        start_net ();
        if (win == null) {
            win = new MessengerWindow (app, net, sample ? (page ?? "chats") : null);
            win.close_request.connect (() => { win = null; if (sample) app.quit (); return false; });
            if (shot != null) {
                var w = win;
                Timeout.add (2000, () => { Crimson.save_screenshot (w, shot); app.quit (); return GLib.Source.REMOVE; });
            }
        }
        win.present ();
    };
    app.activate.connect (() => show ());          // a notification clicked
    app.command_line.connect ((cl) => {
        // a second "crimson-messenger" (or --share) reaches the one already running
        var argv = cl.get_arguments ();
        bool bg = false;
        string? text = null;
        for (int i = 1; i < argv.length; i++) {
            if (argv[i] == "--background") bg = true;
            else if (argv[i] == "--share" && i + 1 < argv.length) text = argv[++i];
        }
        if (bg && text == null) { start_net (); return 0; }
        show ();
        if (text != null) win.share (text);
        return 0;
    });
    return app.run (args);
}

/// A sample network for the screenshots: Ana, her contacts and conversations, in a folder of its own.
MessengerStore sample_store () {
    var dir = Path.build_filename (Environment.get_tmp_dir (), "crimson-messenger-sample-%d".printf ((int) Posix.getpid ()));
    var s = new MessengerStore (dir);
    s.me = Identity.create ("Ana Morales");
    var none = new GenericArray<Holder> ();
    int64 now = new DateTime.now_utc ().to_unix ();
    string[] names = { "Ben Okafor", "Clara Weiss", "Dmitri Volkov", "Esther Hall" };
    string[] addrs = { "200:4f2a:91c::17", "203:8811:2c0::4", "201:77ab:10::9", "202:aa3:ff1::2" };
    string[] notes = { "invite", "directory", "directory", "invite" };
    for (int i = 0; i < names.length; i++) {
        var them = Identity.create (names[i]);
        var k = s.add_card (Card.make (them, addrs[i], 7730, none), notes[i]);
        k.seen = i == 0 ? now - 60 : now - 86400 * (i + 1);
    }
    var ben = s.contacts[0];
    string[,] talk = {
        { "t", "Are we still on for the tenants' meeting on Thursday?" },
        { "m", "Yes: seven o'clock at the library. I'll bring the leaflets." },
        { "t", "Good. Clara says the landlord answered the letter." },
        { "m", "Finally. Can you send me what he wrote? We should read it before we decide anything." },
        { "t", "Sending it tonight. And the hall is booked for the 14th." }
    };
    for (int i = 0; i < talk.length[0]; i++) {
        var l = new ChatLine ();
        l.id = new_id ();
        l.mine = talk[i, 0] == "m";
        l.time = now - 3600 + i * 420;
        l.text = talk[i, 1];
        l.state = l.mine ? "delivered" : "";
        l.unread = i == talk.length[0] - 1;
        ben.lines.add (l);
    }
    var clara = s.contacts[1];
    var c1 = new ChatLine ();
    c1.id = new_id (); c1.mine = true; c1.time = now - 7200; c1.text = "The minutes from Sunday are in the shared folder."; c1.state = "held";
    clara.lines.add (c1);
    var d1 = new ChatLine ();
    d1.id = new_id (); d1.mine = false; d1.time = now - 86400 * 3; d1.text = "Welcome to the network, comrade.";
    s.contacts[2].lines.add (d1);
    s.me.my_holders = { ben.sign };
    return s;
}

// ── the network ──

/// One connection: lines of JSON each way.
class Link : Object {
    private SocketConnection conn;
    private DataInputStream input;
    private OutputStream output;

    public Link (SocketConnection conn) {
        this.conn = conn;
        conn.socket.timeout = 20;
        input = new DataInputStream (conn.input_stream);
        output = conn.output_stream;
    }

    public static async Link? open (string addr, int port) {
        if (!network_address (addr)) return null;
        var client = new SocketClient ();
        client.timeout = 12;
        try {
            var c = yield client.connect_async (new InetSocketAddress (new InetAddress.from_string (addr), (uint16) port), null);
            return new Link (c);
        } catch (Error e) { return null; }
    }

    public async bool send (string text) {
        try {
            size_t w;
            yield output.write_all_async (text.data, Priority.DEFAULT, null, out w);
            return true;
        } catch (Error e) { return false; }
    }

    public async Json.Object? receive () {
        try {
            size_t len;
            var line = yield input.read_line_utf8_async (Priority.DEFAULT, null, out len);
            if (line == null) return null;
            return frame (line);
        } catch (Error e) { return null; }
    }

    public void close () { try { conn.close (); } catch (Error e) { } }
}

/// A frame with string fields.
string out_frame (string t, string[] keys = {}, string[] values = {}) {
    var b = new Json.Builder ();
    b.begin_object ();
    for (int i = 0; i < keys.length && i < values.length; i++) { b.set_member_name (keys[i]); b.add_string_value (values[i]); }
    return frame_text (t, b);
}

/// Messenger's side of the network: listening on this computer's address, delivering what's written (straight to
/// the contact, else to whoever holds their messages, else later), collecting what was held for me, holding for my
/// contacts, and passing the committee's directory on to its members.
class Network : Object {
    public MessengerStore store;
    public bool sample;
    public weak Gtk.Application? app;
    public string? addr;
    public int port;
    public bool listening;
    public string? problem;
    public Directory? directory;
    public string? directory_note;
    private SocketService? service;
    private bool delivering;
    public string? showing;                    // the contact whose conversation is in front: no notification

    public signal void changed ();             // contacts, lines or states
    public signal void status_changed ();

    public Network (MessengerStore store, bool sample) {
        this.store = store;
        this.sample = sample;
        if (!sample) store.load ();
        port = own_port ();
        addr = sample ? "200:61c7:3e5::a" : own_network_address ();
        if (sample) listening = true;
        if (store.directory_json != null) directory = Directory.parse (store.directory_json);
        if (sample) sample_directory ();
    }

    private void sample_directory () {
        var d = new Directory ();
        d.issued = new DateTime.now_utc ().to_unix () - 86400 * 4;
        d.title = "Workers' Party of America";
        string[] names = { "Ben Okafor", "Clara Weiss", "Dmitri Volkov", "Farah Nasser", "Gus Lindqvist", "Hana Sato" };
        string[] groups = { "Digital Infrastructure", "Digital Infrastructure", "Organising", "Organising", "Education", "Education" };
        var none = new GenericArray<Holder> ();
        for (int i = 0; i < names.length; i++) {
            var m = new Member ();
            m.card = i < 3 ? store.contacts[i].card : Card.make (Identity.create (names[i]), "201:9%d::%d".printf (i, i + 1), 7730, none);
            m.group = groups[i];
            d.members.add (m);
        }
        directory = d;
    }

    public void start () {
        if (store.me != null) store.expire_held (now ());
        listen ();
        Timeout.add_seconds (120, () => { refresh_address (); deliver_all.begin (); return GLib.Source.CONTINUE; });
        Timeout.add_seconds (300, () => { collect.begin (); return GLib.Source.CONTINUE; });
        Timeout.add_seconds (6 * 3600, () => { if (store.me != null) store.expire_held (now ()); return GLib.Source.CONTINUE; });
        Timeout.add_seconds (5, () => { deliver_all.begin (); collect.begin (); return GLib.Source.REMOVE; });
    }

    public static int64 now () { return new DateTime.now_utc ().to_unix (); }

    private void listen () {
        if (service != null) return;
        service = new SocketService ();
        try {
            service.add_inet_port ((uint16) port, null);
            service.incoming.connect ((conn, src) => { serve.begin (conn); return true; });
            service.start ();
            listening = true;
        } catch (Error e) {
            listening = false;
            problem = "Another program is using port %d: %s".printf (port, e.message);
            service = null;
        }
        status_changed ();
    }

    /// Yggdrasil may start after sign-in, or the address change: my card follows.
    public void refresh_address () {
        if (sample) return;
        var a = own_network_address ();
        if (a != addr) {
            addr = a;
            if (store.me != null) { store.me.card_time = now (); store.save_identity (); }
            status_changed ();
        }
    }

    public Card? my_card () {
        if (store.me == null || addr == null) return null;
        return Card.make (store.me, addr, port, store.my_holders ());
    }

    /// My card changed (name, holders): a new time, so contacts take it.
    public void card_changed () {
        if (store.me == null) return;
        store.me.card_time = now ();
        store.save_identity ();
        status_changed ();
    }

    private string hello () {
        var c = my_card ();
        return out_frame ("hello", { "card", "dir" }, { c != null ? c.code () : "", directory != null ? directory.issued.to_string () : "0" });
    }

    // ── what others ask of me ──

    private async void serve (SocketConnection conn) {
        var remote = conn.get_remote_address () as InetSocketAddress;
        if (remote == null || !from_network (remote.address) || store.me == null) { try { conn.close (); } catch (Error e) { } return; }
        var link = new Link (conn);
        string? fetching = null;
        for (int n = 0; n < 64; n++) {
            var f = yield link.receive ();
            if (f == null) break;
            var t = jtext (f, "t");
            string reply;
            if (t == "hello") {
                var card = Card.from_code (jtext (f, "card") ?? "");
                if (card != null) {
                    var k = store.find (card.sign);
                    if (k != null) {
                        store.add_card (card, null);
                        k.seen = now ();
                        store.save_contacts ();
                        changed ();
                        deliver_to.begin (k);       // they're here: anything waiting for them
                    }
                }
                reply = hello ();
            } else if (t == "env") {
                var eo = f.has_member ("env") && f.get_member ("env").get_node_type () == Json.NodeType.OBJECT ? f.get_object_member ("env") : null;
                var e = eo != null ? Envelope.from_object (eo) : null;
                if (e == null) reply = out_frame ("no", { "why" }, { "not an envelope" });
                else if (e.to == store.me.sign_b64) {
                    var l = open_envelope (store.me, e);
                    reply = l != null && accept (l) ? out_frame ("got", { "id" }, { e.id }) : out_frame ("no", { "id", "why" }, { e.id, "it doesn't open" });
                } else {
                    var why = store.hold (e, now ());
                    reply = why == null ? out_frame ("held", { "id" }, { e.id }) : out_frame ("no", { "id", "why" }, { e.id, why });
                }
            } else if (t == "fetch") {
                var who = jtext (f, "for") ?? "";
                int64 time = int64.parse (jtext (f, "time") ?? "0");
                var sig = unb64 (jtext (f, "sig"), 64);
                var skew = now () - time;
                if (skew < 0) skew = -skew;
                if (skew < 600 && verify_text (unb64 (who, 32), fetch_text (who, store.me.sign_b64, time), sig)) {
                    fetching = who;
                    var b = new Json.Builder ();
                    b.begin_object ();
                    b.set_member_name ("list");
                    b.begin_array ();
                    foreach (var e in store.held_for (who)) {
                        var node = e.to_node ();
                        node.get_object ().remove_member ("held_at");      // when it was taken is the holder's business
                        b.add_value (node);
                    }
                    b.end_array ();
                    reply = frame_text ("envs", b);
                } else reply = out_frame ("no", { "why" }, { "not signed by them" });
            } else if (t == "done" && fetching != null) {
                store.release (fetching, jstrings (f, "ids"));
                reply = out_frame ("ok");
            } else if (t == "dir?") {
                reply = directory != null && store.directory_sig != null && store.may_have_directory (directory, remote.address)
                    ? out_frame ("dir", { "json", "sig" }, { b64 (store.directory_json.data), b64 (store.directory_sig.data) })
                    : out_frame ("no", { "why" }, { "no directory for you" });
            } else reply = out_frame ("no", { "why" }, { "unknown" });
            var sent = yield link.send (reply);
            if (!sent) break;
        }
        link.close ();
    }

    /// A letter for me: kept (once), its writer's newer card taken, and shown or notified.
    private bool accept (Letter l) {
        var k = store.find (l.from);
        Card? card = l.card != null ? Card.from_code (l.card) : null;
        if (card != null && card.sign != l.from) card = null;
        if (k == null) {
            if (card == null) return false;                 // a stranger who didn't say how to answer
            k = store.add_card (card, "wrote first");
        } else if (card != null) store.add_card (card, null);
        foreach (var existing in k.lines) if (existing.id == l.id) return true;
        var line = new ChatLine ();
        line.id = l.id;
        line.time = l.time;
        line.text = l.text;
        line.unread = showing != k.sign;
        k.lines.add (line);
        k.seen = now ();
        store.save_lines (k);
        store.save_contacts ();
        changed ();
        if (line.unread && app != null) {
            var n = new Notification (k.card.name);
            n.set_body (l.text.char_count () > 140 ? l.text.substring (0, l.text.index_of_nth_char (140)) + "…" : l.text);
            app.send_notification ("msg-" + key_id (k.sign), n);
        }
        return true;
    }

    // ── what I send ──

    /// Writes to a contact: sealed now, and on its way.
    public void write (Contact k, string text) {
        if (store.me == null) return;
        var id = new_id ();
        var line = new ChatLine ();
        line.id = id;
        line.mine = true;
        line.time = now ();
        line.text = text;
        line.state = "waiting";
        k.lines.add (line);
        store.save_lines (k);
        if (!sample) {
            var c = my_card ();
            store.outbox.add (seal (store.me, k.card, id, text, line.time, c != null ? c.code () : null));
            store.save_outbox ();
            deliver_to.begin (k);
        } else line.state = "delivered";
        changed ();
    }

    public async void deliver_all () {
        if (sample || store.me == null || delivering) return;
        delivering = true;
        foreach (var k in store.contacts) yield deliver_to (k, true);
        delivering = false;
    }

    private async void deliver_to (Contact k, bool from_all = false) {
        if (sample || store.me == null || (delivering && !from_all)) return;
        var waiting = new GenericArray<Envelope> ();
        foreach (var e in store.outbox) if (e.to == k.sign) waiting.add (e);
        if (waiting.length == 0) return;
        // straight to them
        var sent = yield push (k.card.addr, k.card.port, waiting, "got");
        foreach (var id in sent) mark (k, id, "delivered");
        if (sent.length > 0) k.seen = now ();
        // else to who holds theirs
        foreach (var h in k.card.holders) {
            var rest = new GenericArray<Envelope> ();
            foreach (var e in waiting) if (!(e.id in sent)) rest.add (e);
            if (rest.length == 0) break;
            var kept = yield push (h.addr, h.port, rest, "held");
            foreach (var id in kept) { mark (k, id, "held"); sent += id; }
        }
        for (int i = (int) store.outbox.length - 1; i >= 0; i--) if (store.outbox[i].id in sent) store.outbox.remove_index (i);
        store.save_outbox ();
        store.save_lines (k);
        store.save_contacts ();
        changed ();
    }

    /// Sends envelopes to one computer; the ids it answered `want` to.
    private async string[] push (string to_addr, int to_port, GenericArray<Envelope> list, string want) {
        string[] ok = {};
        var link = yield Link.open (to_addr, to_port);
        if (link == null) return ok;
        var greeted = yield link.send (hello ());
        if (greeted) {
            var h = yield link.receive ();
            if (h != null) yield took_hello (h, link);
            foreach (var e in list) {
                var b = new Json.Builder ();
                b.begin_object ();
                b.set_member_name ("env");
                b.add_value (e.to_node ());
                var went = yield link.send (frame_text ("env", b));
                if (!went) break;
                var r = yield link.receive ();
                if (r == null) break;
                if (jtext (r, "t") == want && jtext (r, "id") == e.id) ok += e.id;
            }
        }
        link.close ();
        return ok;
    }

    private void mark (Contact k, string id, string state) {
        foreach (var l in k.lines) if (l.id == id && l.mine) l.state = state;
    }

    /// Their hello, on a connection I made: a newer directory is fetched.
    private async void took_hello (Json.Object h, Link link) {
        int64 theirs = int64.parse (jtext (h, "dir") ?? "0");
        if (theirs <= (directory != null ? directory.issued : 0)) return;
        var asked = yield link.send (out_frame ("dir?"));
        if (!asked) return;
        var d = yield link.receive ();
        if (d == null || jtext (d, "t") != "dir") return;
        var json = unb64 (jtext (d, "json"));
        var sig = unb64 (jtext (d, "sig"));
        if (json == null || sig == null || json.length > MAX_FRAME) return;
        yield take_directory (bytes_to_text (json), bytes_to_text (sig), "passed on by a member");
    }

    /// Collects what my holders kept for me while I was away.
    public async void collect () {
        if (sample || store.me == null) return;
        foreach (var s in store.me.my_holders) {
            var k = store.find (s);
            if (k == null) continue;
            var link = yield Link.open (k.card.addr, k.card.port);
            if (link == null) continue;
            int64 t = now ();
            var sig = sign_text (store.me.sign_public, store.me.sign_secret, fetch_text (store.me.sign_b64, s, t));
            bool ready = yield link.send (hello ());
            if (ready) { var their = yield link.receive (); ready = their != null; }
            if (ready) ready = yield link.send (out_frame ("fetch", { "for", "time", "sig" }, { store.me.sign_b64, t.to_string (), b64 (sig) }));
            if (ready) {
                var r = yield link.receive ();
                string[] done = {};
                if (r != null && jtext (r, "t") == "envs" && r.has_member ("list") && r.get_member ("list").get_node_type () == Json.NodeType.ARRAY) {
                    foreach (var n in r.get_array_member ("list").get_elements ()) {
                        if (n.get_node_type () != Json.NodeType.OBJECT) continue;
                        var e = Envelope.from_object (n.get_object ());
                        if (e == null) continue;
                        var l = open_envelope (store.me, e);
                        if (l != null) accept (l);
                        done += e.id;            // opened, or never will: either way it can go
                    }
                    var b = new Json.Builder ();
                    b.begin_object ();
                    b.set_member_name ("ids");
                    b.begin_array ();
                    foreach (var id in done) b.add_string_value (id);
                    b.end_array ();
                    var told = yield link.send (frame_text ("done", b));
                    if (told) yield link.receive ();
                }
            }
            link.close ();
        }
    }

    // ── the directory ──

    public static string bytes_to_text (uint8[] b) {
        var s = new StringBuilder.sized (b.length + 1);
        s.append_len ((string) b, b.length);
        return s.str;
    }

    public static string? keyring () {
        foreach (var dir in Environment.get_system_data_dirs ()) {
            var k = Path.build_filename (dir, "crimson-banner", "software", "crimson-banner.gpg");
            if (FileUtils.test (k, FileTest.IS_REGULAR)) return k;
        }
        return null;
    }

    /// Takes a directory when the project's key signed it and it's newer than mine. Null when taken, else why not.
    public async string? take_directory (string json, string sig, string note) {
        var d = Directory.parse (json);
        if (d == null) return "it isn't a members' directory";
        if (directory != null && d.issued <= directory.issued) return "this computer already has that one, or a newer one";
        var why = yield verify (json, sig);
        if (why != null) return why;
        store.save_directory (json, sig);
        directory = d;
        directory_note = note;
        status_changed ();
        return null;
    }

    /// gpgv (GnuPG's verifier) checks the committee's signature against the project's key, as Software does.
    private static async string? verify (string json, string sig) {
        var ring = keyring ();
        if (ring == null) return "this computer has no project key to check it with";
        var gpgv = Environment.find_program_in_path ("gpgv");
        if (gpgv == null) return "gpgv (GnuPG) isn't installed, so it can't be checked";
        string dir;
        try { dir = DirUtils.make_tmp ("crimson-directory-XXXXXX"); } catch (Error e) { return e.message; }
        var d = Path.build_filename (dir, "members.json");
        var s = Path.build_filename (dir, "members.json.sig");
        var home = Path.build_filename (dir, "home");
        string? result = null;
        try {
            FileUtils.set_contents (d, json);
            FileUtils.set_data (s, sig.data);
            DirUtils.create (home, 0700);
            string[] argv = { gpgv, "--homedir", home, "--keyring", ring, s, d };
            var p = new Subprocess.newv (argv, SubprocessFlags.STDOUT_SILENCE | SubprocessFlags.STDERR_SILENCE);
            yield p.wait_async (null);
            if (!p.get_if_exited () || p.get_exit_status () != 0) result = "it isn't signed with the project's key";
        } catch (Error e) { result = e.message; }
        FileUtils.remove (d);
        FileUtils.remove (s);
        DirUtils.remove (home);
        DirUtils.remove (dir);
        return result;
    }
}

// ── the window ──

class MessengerWindow : Gtk.ApplicationWindow {
    private Network net;
    private MessengerStore store;
    private Gtk.Stack pages = new Gtk.Stack ();
    private Gtk.Box seg;
    private Gtk.ListBox people = new Gtk.ListBox ();
    private Gtk.Box chat = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
    private Gtk.Label chat_name = new Gtk.Label ("");
    private Gtk.Label chat_state = new Gtk.Label ("");
    private Gtk.Box lines_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
    private Gtk.ScrolledWindow lines_scroll = new Gtk.ScrolledWindow ();
    private Gtk.TextView compose = new Gtk.TextView ();
    private Gtk.Stack chat_or_empty = new Gtk.Stack ();
    private Contact? current;
    private Gtk.Box directory_page = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
    private Gtk.Box network_page = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
    private string? pending_share;
    private Gtk.Button add_button;

    private static bool css_added;

    public MessengerWindow (Gtk.Application app, Network net, string? sample_page) {
        Object (application: app, title: "Messenger");
        this.net = net;
        this.store = net.store;
        set_default_size (980, 660);
        add_css_class ("deck-look");
        messenger_css ();
        var b = body ();
        Gtk.Box actions;
        b.append (header ("messenger", "Messenger", out actions));
        seg = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 2);
        seg.add_css_class ("msg-seg");
        seg.add_css_class ("deck-seg");
        seg.valign = Gtk.Align.CENTER;
        foreach (var p in new string[] { "Chats", "Directory", "Network" }) {
            var btn = new Gtk.Button.with_label (p);
            var name = p.down ();
            btn.clicked.connect (() => show_page (name));
            btn.set_data<string> ("page", name);
            seg.append (btn);
        }
        actions.append (seg);
        add_button = Crimson.pill ("Add a contact", true);
        add_button.clicked.connect (() => add_contact (null));
        actions.append (add_button);

        pages.add_named (setup_page (), "first");
        pages.add_named (chats_page (), "chats");
        pages.add_named (directory_page, "directory");
        pages.add_named (network_page, "network");
        pages.vexpand = true;
        b.append (pages);
        child = glass_page (this, b);

        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect ((k, c, m) => { if (k == Gdk.Key.Escape) { close (); return true; } return false; });
        ((Gtk.Widget) b).add_controller (keys);
        // the network keeps running when the window closes: let go of it then
        var h1 = net.changed.connect (() => { fill_people (); if (current != null) show_lines (); });
        var h2 = net.status_changed.connect (() => { if (pages.visible_child_name == "network") fill_network (); if (pages.visible_child_name == "directory") fill_directory (); });
        close_request.connect (() => { net.disconnect (h1); net.disconnect (h2); net.showing = null; return false; });
        notify["is-active"].connect (() => { if (is_active && current != null) read_all (current); net.showing = is_active && current != null ? current.sign : null; });
        Timeout.add_seconds (30, () => { if (current != null) chat_state.label = state_of (current); return GLib.Source.CONTINUE; });

        fill_people ();
        if (store.me == null) show_page ("first");
        else if (sample_page == "add") { show_page ("chats"); Idle.add (() => { add_contact (null, true); return GLib.Source.REMOVE; }); }
        else show_page (sample_page ?? "chats");
        if (store.me != null && store.contacts.length > 0) pick (store.contacts[0]);
    }

    private static void messenger_css () {
        if (css_added) return;
        css_added = true;
        var css = new StringBuilder ();
        for (int i = 0; i < AVATAR_COLOURS.length; i++) css.append (".av-%d { background-color: %s; }\n".printf (i, AVATAR_COLOURS[i]));
        var p = new Gtk.CssProvider ();
        p.load_from_string (css.str + """
            /* Messenger on the deck (DESIGN.md, "Deck keys"): the pages as keys in a sunk tray, the people in a sunk well with
               the chosen one pressed in, the conversation on a raised panel with its messages as glossy raised bubbles (yours
               in the accent), avatars, the unread count and the network lamp as glossy domes, the box to write in sunk */
            .msg-seg { margin-right: 8px; }
            .msg-seg button { padding: 4px 14px; min-height: 0; font-weight: 600; }
            .msg-people { border: none; border-radius: 14px; background-color: alpha(@fg, 0.035); box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.30), inset 0 0 0 1px rgba(0, 0, 0, 0.22), 0 1px alpha(@fg, 0.07); }
            .msg-people row { padding: 8px 10px; border-radius: 10px; margin: 3px 5px; }
            .msg-people row:selected { color: @fg; background-color: mix(@backdrop_top, @fg, 0.04);
                background-image: linear-gradient(to bottom, rgba(0, 0, 0, 0.18), rgba(0, 0, 0, 0.05));
                box-shadow: inset 0 2px 4px rgba(0, 0, 0, 0.40), inset 0 0 0 1px alpha(@accent, 0.70), 0 0 8px alpha(@accent, 0.25); }
            .msg-avatar { border-radius: 999px; min-width: 36px; min-height: 36px; color: #FFFFFF; font-weight: 700; font-size: 13px;
                text-shadow: 0 1px 1px rgba(0, 0, 0, 0.45); }
            .msg-unread { background-color: @accent; color: #FFFFFF; border-radius: 999px; padding: 0 7px; font-size: 11px; font-weight: 700;
                text-shadow: 0 -1px rgba(0, 0, 0, 0.35); }
            .msg-chat { border: none; border-radius: 14px; background-color: mix(@backdrop_top, @fg, 0.035);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.07), rgba(255, 255, 255, 0.0) 40%, rgba(0, 0, 0, 0.05));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.12), 0 0 0 1px rgba(0, 0, 0, 0.35), 0 2px 3px rgba(0, 0, 0, 0.25), 0 6px 14px rgba(0, 0, 0, 0.18); }
            .msg-chat-head { padding: 12px 16px; border-bottom: none; box-shadow: 0 1px rgba(0, 0, 0, 0.30), 0 2px alpha(@fg, 0.05); }
            .msg-bubble { padding: 8px 12px; border-radius: 16px; background-color: mix(@backdrop_top, @fg, 0.07);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.14), rgba(255, 255, 255, 0.02) 50%, rgba(0, 0, 0, 0.06));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.18), 0 0 0 1px rgba(0, 0, 0, 0.30), 0 2px 3px rgba(0, 0, 0, 0.25); }
            .msg-bubble.mine { background-color: @accent; color: #FFFFFF;
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.30), rgba(255, 255, 255, 0.04) 50%, rgba(0, 0, 0, 0.18));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.40), 0 0 0 1px shade(@accent, 0.50), 0 2px 4px alpha(@accent, 0.35); }
            .msg-bubble.mine .msg-meta { color: rgba(255, 255, 255, 0.80); }
            .msg-meta { font-size: 11px; color: @muted; }
            .msg-compose { padding: 12px 12px; border-top: none; box-shadow: inset 0 1px rgba(0, 0, 0, 0.30), inset 0 2px alpha(@fg, 0.05); }
            .msg-compose textview, .msg-compose textview text { background-color: transparent; font-size: 14px; }
            .msg-compose-box { border: none; border-radius: 14px; padding: 8px 10px; background-color: alpha(@fg, 0.035); box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.30), inset 0 0 0 1px rgba(0, 0, 0, 0.22), 0 1px alpha(@fg, 0.07); }
            .msg-code { font-family: monospace; font-size: 12px; border: none; border-radius: 10px; padding: 10px; background-color: alpha(@fg, 0.035); box-shadow: inset 0 2px 5px rgba(0, 0, 0, 0.30), inset 0 0 0 1px rgba(0, 0, 0, 0.22), 0 1px alpha(@fg, 0.07); }
            .msg-words { font-family: monospace; font-size: 16px; font-weight: 700; letter-spacing: 1px; }
            .msg-dot { min-width: 10px; min-height: 10px; border-radius: 999px; background-color: #6B6B6B; }
            .msg-dot.on { background-color: #2EA043; box-shadow: 0 0 6px rgba(46, 160, 67, 0.8), 0 0 0 1px rgba(0, 0, 0, 0.35); }
            .msg-dot.off { background-color: #E81123; box-shadow: 0 0 6px rgba(232, 17, 35, 0.8), 0 0 0 1px rgba(0, 0, 0, 0.35); }
            .msg-card { border: none; border-radius: 14px; padding: 14px 16px; background-color: mix(@backdrop_top, @fg, 0.035);
                background-image: linear-gradient(to bottom, rgba(255, 255, 255, 0.07), rgba(255, 255, 255, 0.0) 40%, rgba(0, 0, 0, 0.05));
                box-shadow: inset 0 1px rgba(255, 255, 255, 0.12), 0 0 0 1px rgba(0, 0, 0, 0.35), 0 2px 3px rgba(0, 0, 0, 0.25), 0 6px 14px rgba(0, 0, 0, 0.18); }
            .msg-group { font-weight: 700; color: @muted; margin-top: 8px; }
            .high-contrast .msg-people, .high-contrast .msg-chat, .high-contrast .msg-bubble, .high-contrast .msg-compose-box,
            .high-contrast .msg-code, .high-contrast .msg-card, .high-contrast .msg-people row:selected {
                background-image: none; box-shadow: none; text-shadow: none; border: 1px solid white; }
            .high-contrast .msg-people row:selected { border: 2px solid #FFD700; }
        """);
        Gtk.StyleContext.add_provider_for_display (Gdk.Display.get_default (), p, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 2);
    }

    private void show_page (string name) {
        if (store.me == null && name != "first") name = "first";
        pages.visible_child_name = name;
        seg.visible = name != "first";
        add_button.visible = name != "first";
        var c = seg.get_first_child ();
        while (c != null) {
            if (c.get_data<string> ("page") == name) c.add_css_class ("on"); else c.remove_css_class ("on");
            c = c.get_next_sibling ();
        }
        if (name == "directory") fill_directory ();
        if (name == "network") fill_network ();
    }

    // ── first run ──

    private Gtk.Widget setup_page () {
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        box.halign = Gtk.Align.CENTER;
        box.valign = Gtk.Align.CENTER;
        box.width_request = 460;
        var t = new Gtk.Label ("Join the Crimson Banner network");
        t.add_css_class ("title-2");
        t.xalign = 0;
        box.append (t);
        var d = Crimson.muted ("Messages go from this computer straight to your contacts' computers: no server, no account, no phone number. Your keys are made here and never leave it.");
        d.wrap = true;
        d.xalign = 0;
        box.append (d);
        var name = new Gtk.Entry ();
        name.placeholder_text = "Your name, as your contacts will see it";
        var real = Environment.get_real_name ();
        name.text = real != null && real != "Unknown" ? real : Environment.get_user_name ();
        box.append (name);
        var go = Crimson.pill ("Make my keys", true);
        go.halign = Gtk.Align.START;
        Act make = () => {
            var n = name.text.strip ();
            if (n == "") { name.grab_focus (); return; }
            store.me = Identity.create (n.length > 80 ? n.substring (0, n.index_of_nth_char (80)) : n);
            if (!net.sample) store.save_identity ();
            show_page ("network");
        };
        go.clicked.connect (() => make ());
        name.activate.connect (() => make ());
        box.append (go);
        return box;
    }

    // ── chats ──

    private Gtk.Widget chats_page () {
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12);
        people.add_css_class ("msg-people");
        people.selection_mode = Gtk.SelectionMode.SINGLE;
        people.row_selected.connect ((r) => {
            if (r == null) return;
            var k = r.get_data<Contact> ("contact");
            if (k != null && k != current) pick (k);
        });
        var ps = new Gtk.ScrolledWindow ();
        ps.child = people;
        ps.width_request = 290;
        ps.hscrollbar_policy = Gtk.PolicyType.NEVER;
        people.add_css_class ("msg-people");
        row.append (ps);

        chat.add_css_class ("msg-chat");
        chat.hexpand = true;
        var head = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
        head.add_css_class ("msg-chat-head");
        var names = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
        names.hexpand = true;
        chat_name.add_css_class ("heading");
        chat_name.xalign = 0;
        chat_state.add_css_class ("caption");
        chat_state.xalign = 0;
        names.append (chat_name);
        names.append (chat_state);
        head.append (names);
        var info = Crimson.pill ("Details");
        info.valign = Gtk.Align.CENTER;
        info.tooltip_text = "Who they are, to check, and removing them";
        info.clicked.connect (() => { if (current != null) about_contact.begin (current); });
        head.append (info);
        chat.append (head);
        lines_box.margin_start = 16; lines_box.margin_end = 16; lines_box.margin_top = 12; lines_box.margin_bottom = 12;
        lines_box.valign = Gtk.Align.END;
        lines_scroll.child = lines_box;
        lines_scroll.vexpand = true;
        lines_scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        chat.append (lines_scroll);
        var bottom = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        bottom.add_css_class ("msg-compose");
        var cb = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        cb.add_css_class ("msg-compose-box");
        cb.hexpand = true;
        compose.wrap_mode = Gtk.WrapMode.WORD_CHAR;
        compose.hexpand = true;
        compose.accepts_tab = false;
        var cs = new Gtk.ScrolledWindow ();
        cs.child = compose;
        cs.propagate_natural_height = true;
        cs.max_content_height = 140;
        cs.hexpand = true;
        cb.append (cs);
        bottom.append (cb);
        var send = Crimson.pill ("Send", true);
        send.valign = Gtk.Align.END;
        send.clicked.connect (send_now);
        bottom.append (send);
        var enter = new Gtk.EventControllerKey ();
        enter.key_pressed.connect ((k, c, m) => {
            if ((k == Gdk.Key.Return || k == Gdk.Key.KP_Enter) && (m & Gdk.ModifierType.SHIFT_MASK) == 0) { send_now (); return true; }
            return false;
        });
        compose.add_controller (enter);
        chat.append (bottom);

        chat_or_empty.add_named (chat, "chat");
        chat_or_empty.add_named (Crimson.empty_state ("avatar-default-symbolic", "No contacts yet",
            "Add a contact with their invite code, or from the members' directory. Share your own code (Network) with the people you want to hear from."), "empty");
        chat_or_empty.hexpand = true;
        row.append (chat_or_empty);
        return row;
    }

    private static string initials (string name) {
        var s = new StringBuilder ();
        foreach (var w in name.strip ().split (" ")) {
            if (w == "" || s.len >= 2) continue;
            s.append_unichar (w.get_char (0).toupper ());
        }
        return s.str;
    }

    private const string[] AVATAR_COLOURS = { "#C8102E", "#2B6CB0", "#2F855A", "#B7791F", "#6B46C1", "#2C7A7B", "#C05621", "#B83280" };

    private static int colour_for (string key) { return (int) (str_hash (key) % 8); }

    private static Gtk.Widget avatar (Contact k, int size = 36) {
        var l = new Gtk.Label (initials (k.card.name));
        l.add_css_class ("msg-avatar");
        l.add_css_class ("deck-dome");
        l.add_css_class ("av-%d".printf (colour_for (k.sign)));
        l.set_size_request (size, size);
        l.valign = Gtk.Align.CENTER;
        return l;
    }

    private void fill_people () {
        var c = people.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); people.remove (c); c = n; }
        var list = new GenericArray<Contact> ();
        foreach (var k in store.contacts) list.add (k);
        list.sort ((a, b) => {
            int64 ta = a.last () != null ? a.last ().time : 0, tb = b.last () != null ? b.last ().time : 0;
            return tb > ta ? 1 : tb < ta ? -1 : a.card.name.collate (b.card.name);
        });
        int64 now = Network.now ();
        Gtk.ListBoxRow? selected = null;
        foreach (var k in list) {
            var r = new Gtk.ListBoxRow ();
            var h = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
            h.append (avatar (k));
            var v = new Gtk.Box (Gtk.Orientation.VERTICAL, 2);
            v.hexpand = true;
            var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            var n = new Gtk.Label (k.card.name);
            n.xalign = 0;
            n.hexpand = true;
            n.ellipsize = Pango.EllipsizeMode.END;
            n.add_css_class ("heading");
            top.append (n);
            var last = k.last ();
            if (last != null) { var t = Crimson.muted (chat_time (last.time, now)); t.add_css_class ("caption"); top.append (t); }
            v.append (top);
            var bot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            var prev = Crimson.muted (last != null ? (last.mine ? "You: " : "") + last.text.replace ("\n", " ") : (k.note == "directory" ? "From the directory" : "Say hello"));
            prev.xalign = 0;
            prev.hexpand = true;
            prev.ellipsize = Pango.EllipsizeMode.END;
            prev.add_css_class ("caption");
            bot.append (prev);
            int u = k.unread_count ();
            if (u > 0) { var badge = new Gtk.Label (u.to_string ()); badge.add_css_class ("msg-unread"); badge.add_css_class ("deck-dome"); bot.append (badge); }
            v.append (bot);
            h.append (v);
            r.child = h;
            r.set_data<Contact> ("contact", k);
            people.append (r);
            if (k == current) selected = r;
        }
        if (selected != null) people.select_row (selected);
        chat_or_empty.visible_child_name = store.contacts.length > 0 ? "chat" : "empty";
    }

    private string state_of (Contact k) {
        int64 now = Network.now ();
        if (net.sample && k.seen > now - 300) return "On the network now";
        if (k.seen > now - 300) return "On the network now";
        if (k.seen == 0) return k.note == "directory" ? "From the members' directory" : "Not heard from yet";
        return "Last heard from " + chat_time (k.seen, now);
    }

    private void pick (Contact k) {
        current = k;
        chat_name.label = k.card.name;
        chat_state.label = state_of (k);
        if (is_active) read_all (k);
        net.showing = is_active ? k.sign : null;
        show_lines ();
        var c = people.get_first_child ();
        while (c != null) {
            if (c is Gtk.ListBoxRow && c.get_data<Contact> ("contact") == k) { people.select_row ((Gtk.ListBoxRow) c); break; }
            c = c.get_next_sibling ();
        }
        if (pending_share != null) { compose.buffer.text = pending_share; pending_share = null; }
        compose.grab_focus ();
    }

    private void read_all (Contact k) {
        bool any = false;
        foreach (var l in k.lines) if (l.unread) { l.unread = false; any = true; }
        if (any) {
            if (!net.sample) store.save_lines (k);
            if (net.app != null) net.app.withdraw_notification ("msg-" + key_id (k.sign));
            fill_people ();
        }
    }

    private static string state_word (string s) {
        switch (s) {
        case "delivered": return "✓ Delivered";
        case "held": return "Held for them by a contact";
        case "waiting": return "Waiting for them to come online";
        default: return "";
        }
    }

    private void show_lines () {
        var c = lines_box.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); lines_box.remove (c); c = n; }
        if (current == null) return;
        int64 now = Network.now ();
        if (current.lines.length == 0) {
            var e = Crimson.muted ("No messages yet. What you write is sealed for %s alone.".printf (current.card.name));
            e.wrap = true;
            lines_box.append (e);
        }
        foreach (var l in current.lines) {
            var bubble = new Gtk.Box (Gtk.Orientation.VERTICAL, 3);
            bubble.add_css_class ("msg-bubble");
            if (l.mine) bubble.add_css_class ("mine");
            bubble.halign = l.mine ? Gtk.Align.END : Gtk.Align.START;
            var t = new Gtk.Label (l.text);
            t.wrap = true;
            t.wrap_mode = Pango.WrapMode.WORD_CHAR;
            t.max_width_chars = 52;
            t.xalign = 0;
            t.selectable = true;
            t.can_focus = false;
            bubble.append (t);
            var meta = new Gtk.Label (chat_time (l.time, now) + (l.mine && l.state != "" ? "  ·  " + state_word (l.state) : ""));
            meta.add_css_class ("msg-meta");
            meta.xalign = l.mine ? 1 : 0;
            bubble.append (meta);
            lines_box.append (bubble);
        }
        Idle.add (() => {
            var adj = lines_scroll.vadjustment;
            adj.value = adj.upper;
            return GLib.Source.REMOVE;
        });
    }

    private void send_now () {
        if (current == null) return;
        var text = compose.buffer.text.strip ();
        if (text == "") return;
        if (text.char_count () > MAX_TEXT) { Crimson.tell.begin (this, "That message is too long", "Messages can be up to %d characters.".printf (MAX_TEXT)); return; }
        compose.buffer.text = "";
        net.write (current, text);
        fill_people ();
    }

    /// From the Share menu: the text, ready to send to whoever's chosen.
    public void share (string text) {
        show_page ("chats");
        if (current != null) { compose.buffer.text = text; compose.grab_focus (); }
        else pending_share = text;
    }

    private async void about_contact (Contact k) {
        var detail = "Compare these with %s in person or on a call, to be sure this is really them:\n\n%s\n\nAddress %s, port %d.%s".printf (
            k.card.name, key_words (k.sign), k.card.addr, k.card.port,
            k.card.holders.length > 0 ? "\n%d of their contacts hold their messages while they're away.".printf (k.card.holders.length) : "");
        var a = yield Crimson.ask (this, k.card.name, detail, { "Close", "Remove contact" }, 0, -1);
        if (a != 1) return;
        var sure = yield Crimson.ask (this, "Remove %s?".printf (k.card.name), "Your conversation with them is deleted from this computer, and messages still waiting for them won't be sent.", { "Cancel", "Remove" }, 0, 1, true);
        if (sure != 1) return;
        if (!net.sample) store.remove_contact (k); else store.contacts.remove (k);
        current = null;
        fill_people ();
        if (store.contacts.length > 0) pick (store.contacts[0]);
    }

    // ── adding a contact ──

    private void add_contact (string? prefill, bool sample_open = false) {
        var d = new Gtk.Window ();
        d.transient_for = this;
        d.modal = true;
        d.title = "Add a contact";
        d.set_default_size (520, -1);
        d.resizable = false;
        var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 10);
        box.margin_start = 20; box.margin_end = 20; box.margin_top = 18; box.margin_bottom = 18;
        var t = new Gtk.Label ("Add a contact");
        t.add_css_class ("title-3");
        t.xalign = 0;
        box.append (t);
        var hint = Crimson.muted ("Paste the invite code they gave you. It starts with CB1:");
        hint.xalign = 0;
        hint.wrap = true;
        box.append (hint);
        var code = new Gtk.TextView ();
        code.wrap_mode = Gtk.WrapMode.CHAR;
        code.add_css_class ("msg-code");
        code.height_request = 96;
        box.append (code);
        var found = new Gtk.Label ("");
        found.xalign = 0;
        found.wrap = true;
        box.append (found);
        var words = new Gtk.Label ("");
        words.add_css_class ("msg-words");
        words.xalign = 0;
        words.visible = false;
        box.append (words);
        var buttons = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        buttons.halign = Gtk.Align.END;
        var cancel = Crimson.pill ("Cancel");
        var ok = Crimson.pill ("Add", true);
        ok.sensitive = false;
        buttons.append (cancel);
        buttons.append (ok);
        box.append (buttons);
        d.child = Crimson.glass_page (d, box, null, buttons);
        Card? card = null;
        code.buffer.changed.connect (() => {
            card = Card.from_code (code.buffer.text);
            var text = code.buffer.text.strip ();
            if (card != null && store.me != null && card.sign == store.me.sign_b64) { card = null; found.label = "That's your own code."; }
            else if (card != null) {
                var known = store.find (card.sign) != null;
                found.label = known ? "%s is already a contact: their card will be updated.".printf (card.name)
                                    : "This is %s. To be sure, compare these with them:".printf (card.name);
            } else found.label = text == "" ? "" : "That isn't an invite code, or it was changed on the way.";
            words.visible = card != null;
            if (card != null) words.label = key_words (card.sign);
            ok.sensitive = card != null;
        });
        cancel.clicked.connect (() => d.close ());
        ok.clicked.connect (() => {
            if (card == null) return;
            var k = store.add_card (card, "invite");
            d.close ();
            fill_people ();
            pick (k);
            net.deliver_all.begin ();
        });
        if (sample_open && store.contacts.length > 0) code.buffer.text = Card.make (Identity.create ("Ruth Ellis"), "202:5e1:83::3", 7730, new GenericArray<Holder> ()).code ();
        else if (prefill != null) code.buffer.text = prefill;
        d.present ();
    }

    // ── the directory ──

    private void fill_directory () {
        var c = directory_page.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); directory_page.remove (c); c = n; }
        var top = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var d = net.directory;
        var title = new Gtk.Label (d != null ? d.title : "Members' directory");
        title.add_css_class ("title-3");
        title.xalign = 0;
        title.hexpand = true;
        top.append (title);
        var open = Crimson.pill ("Open a directory file…");
        open.clicked.connect (() => open_directory.begin ());
        top.append (open);
        directory_page.append (top);
        if (d == null) {
            var e = Crimson.empty_state ("system-users-symbolic", "No directory yet",
                "The committee publishes a signed list of members. If you're on it, it reaches this computer from any member you're in touch with. Otherwise, open the file you were given (members.json, with its .sig beside it).");
            e.vexpand = true;
            directory_page.append (e);
            return;
        }
        var when = new DateTime.from_unix_local (d.issued).format ("%-d %B %Y");
        var sub = Crimson.muted ("%d members · signed by the committee, issued %s%s".printf (d.members.length, when, net.directory_note != null ? " · " + net.directory_note : ""));
        sub.xalign = 0;
        directory_page.append (sub);
        var dir_search = new Gtk.SearchEntry ();
        dir_search.placeholder_text = "Find a member or a group";
        directory_page.append (dir_search);
        var list = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        var scroll = new Gtk.ScrolledWindow ();
        scroll.child = list;
        scroll.vexpand = true;
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        directory_page.append (scroll);
        Act fill = () => {
            var x = list.get_first_child ();
            while (x != null) { var n = x.get_next_sibling (); list.remove (x); x = n; }
            var q = dir_search.text.strip ().down ();
            string? group = null;
            var members = new GenericArray<Member> ();
            foreach (var m in d.members) members.add (m);
            members.sort ((a, b) => { int g = a.group.collate (b.group); return g != 0 ? g : a.card.name.collate (b.card.name); });
            foreach (var m in members) {
                if (q != "" && !m.card.name.down ().contains (q) && !m.group.down ().contains (q)) continue;
                if (m.group != group) {
                    group = m.group;
                    var g = new Gtk.Label (group == "" ? "Members" : group);
                    g.add_css_class ("msg-group");
                    g.xalign = 0;
                    list.append (g);
                }
                var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10);
                row.add_css_class ("msg-card");
                var k = new Contact ();
                k.card = m.card;
                row.append (avatar (k, 30));
                var name = new Gtk.Label (m.card.name);
                name.xalign = 0;
                name.hexpand = true;
                row.append (name);
                bool mine = store.me != null && m.card.sign == store.me.sign_b64;
                var known = store.find (m.card.sign);
                if (mine) row.append (Crimson.muted ("You"));
                else if (known != null) {
                    var open_chat = Crimson.pill ("Message");
                    open_chat.clicked.connect (() => { show_page ("chats"); pick (known); });
                    row.append (open_chat);
                } else {
                    var add = Crimson.pill ("Add", true);
                    var card = m.card;
                    add.clicked.connect (() => {
                        var nk = store.add_card (card, "directory");
                        fill_people ();
                        show_page ("chats");
                        pick (nk);
                    });
                    row.append (add);
                }
                list.append (row);
            }
        };
        dir_search.search_changed.connect (() => fill ());
        fill ();
    }

    private async void open_directory () {
        var f = new Gtk.FileDialog ();
        f.title = "Open the members' directory";
        var filter = new Gtk.FileFilter ();
        filter.name = "Members' directory (members.json)";
        filter.add_pattern ("*.json");
        var filters = new ListStore (typeof (Gtk.FileFilter));
        filters.append (filter);
        f.filters = filters;
        try {
            var file = yield f.open (this, null);
            if (file == null || file.get_path () == null) return;
            string json, sig;
            FileUtils.get_contents (file.get_path (), out json);
            if (!FileUtils.test (file.get_path () + ".sig", FileTest.EXISTS)) { yield Crimson.tell (this, "Its signature is missing", "Put %s.sig, the committee's signature, beside it and open it again.".printf (file.get_basename ())); return; }
            FileUtils.get_contents (file.get_path () + ".sig", out sig);
            var why = yield net.take_directory (json, sig, "opened from a file");
            if (why != null) yield Crimson.tell (this, "That directory wasn't taken", "Because " + why + ".");
            fill_directory ();
        } catch (Error e) { }
    }

    // ── the network ──

    private void fill_network () {
        var c = network_page.get_first_child ();
        while (c != null) { var n = c.get_next_sibling (); network_page.remove (c); c = n; }
        if (store.me == null) return;
        var scroll = new Gtk.ScrolledWindow ();
        scroll.vexpand = true;
        scroll.hscrollbar_policy = Gtk.PolicyType.NEVER;
        var col = new Gtk.Box (Gtk.Orientation.VERTICAL, 12);
        col.margin_end = 6;
        scroll.child = col;
        network_page.append (scroll);

        // the connection
        var status = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);
        status.add_css_class ("msg-card");
        var line = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var dot = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0);
        dot.add_css_class ("msg-dot");
        dot.add_css_class ("deck-dome");
        dot.valign = Gtk.Align.CENTER;
        bool up = net.addr != null && net.listening;
        dot.add_css_class (up ? "on" : "off");
        line.append (dot);
        var st = new Gtk.Label (up ? "On the Crimson Banner network" : net.addr == null ? "Not on the network" : "Can't receive messages");
        st.add_css_class ("heading");
        line.append (st);
        status.append (line);
        var detail = Crimson.muted (up ? "This computer is %s. Members reach it from anywhere: on the same local network directly, across the internet through public peers that pass the traffic on but can't read it. Messages for you arrive on port %d, sealed for you alone.".printf (net.addr, net.port)
            : net.addr == null ? "The network service (Yggdrasil) isn't running on this computer. It starts with the system; your system administrator can start it with: sudo systemctl enable --now yggdrasil"
            : net.problem ?? "");
        detail.wrap = true;
        detail.xalign = 0;
        detail.selectable = false;
        status.append (detail);
        col.append (status);

        // me
        var me = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        me.add_css_class ("msg-card");
        var mt = new Gtk.Label ("Your invite code");
        mt.add_css_class ("heading");
        mt.xalign = 0;
        me.append (mt);
        var mh = Crimson.muted ("Give it to the people you want to hear from: in person, on paper, or through someone you both trust. Anyone with it can write to you.");
        mh.wrap = true;
        mh.xalign = 0;
        me.append (mh);
        var card = net.my_card ();
        var code = new Gtk.Label (card != null ? card.code () : "Your code is ready once this computer is on the network.");
        code.add_css_class ("msg-code");
        code.wrap = true;
        code.wrap_mode = Pango.WrapMode.CHAR;
        code.xalign = 0;
        code.lines = 3;
        code.ellipsize = Pango.EllipsizeMode.END;
        me.append (code);
        var row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var copy = Crimson.pill ("Copy my code", true);
        copy.sensitive = card != null;
        copy.clicked.connect (() => {
            var cc = net.my_card ();
            if (cc != null) { get_clipboard ().set_text (cc.code ()); copy.label = "Copied"; }
        });
        row.append (copy);
        var w = new Gtk.Label (key_words (store.me.sign_b64));
        w.add_css_class ("msg-words");
        w.tooltip_text = "The words your contacts can compare with you, to be sure the code is yours";
        w.margin_start = 8;
        row.append (w);
        me.append (row);
        var nr = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
        var nl = new Gtk.Label ("Your name");
        nl.width_request = 110;
        nl.xalign = 0;
        nr.append (nl);
        var name = new Gtk.Entry ();
        name.text = store.me.name;
        name.hexpand = true;
        name.activate.connect (() => {
            var n = name.text.strip ();
            if (n == "" || n == store.me.name) return;
            store.me.name = n.length > 80 ? n.substring (0, n.index_of_nth_char (80)) : n;
            net.card_changed ();
        });
        nr.append (name);
        me.append (nr);
        col.append (me);

        // holding
        var hold = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
        hold.add_css_class ("msg-card");
        var ht = new Gtk.Label ("While someone is away");
        ht.add_css_class ("heading");
        ht.xalign = 0;
        hold.append (ht);
        var keep = new Gtk.CheckButton.with_label ("Hold messages for my contacts while they're away (sealed: this computer can't read them; kept up to %d days)".printf (HOLD_DAYS));
        keep.active = store.me.hold_for_contacts;
        keep.toggled.connect (() => { store.me.hold_for_contacts = keep.active; if (!net.sample) store.save_identity (); });
        hold.append (keep);
        var ask = Crimson.muted ("Ask these contacts to hold yours (pick ones whose computers are usually on):");
        ask.xalign = 0;
        ask.wrap = true;
        ask.margin_top = 6;
        hold.append (ask);
        if (store.contacts.length == 0) { var none = Crimson.muted ("Add contacts first."); none.xalign = 0; hold.append (none); }
        foreach (var k in store.contacts) {
            var cb = new Gtk.CheckButton.with_label (k.card.name);
            cb.active = k.sign in store.me.my_holders;
            var sign = k.sign;
            cb.toggled.connect (() => {
                string[] list = {};
                foreach (var s in store.me.my_holders) if (s != sign) list += s;
                if (cb.active && list.length < 8) list += sign;
                store.me.my_holders = list;
                net.card_changed ();
            });
            hold.append (cb);
        }
        var why = Crimson.muted ("They're named in your invite code, so people who write to you know where to leave messages. Tell them: their computer keeps them only if they hold messages for contacts.");
        why.wrap = true;
        why.xalign = 0;
        why.add_css_class ("caption");
        hold.append (why);
        col.append (hold);
    }
}

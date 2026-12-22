// SPDX-License-Identifier: GPL-3.0-or-later
// What's playing, on the session bus (MPRIS, org.mpris.MediaPlayer2): for the desktop's player, the media keys and
// others. Music's, and Theater Mode's (apps/theater).
using Utility;

/// What the window gives MPRIS.
public interface Deck : Object {
    public abstract bool deck_playing ();
    public abstract bool deck_loaded ();
    public abstract Track? deck_track ();
    public abstract string? deck_art ();
    public abstract int64 deck_position ();
    public abstract int64 deck_length ();
    public abstract int deck_volume ();
    public abstract void deck_set_volume (int pct);
    public abstract void deck_play_pause ();
    public abstract void deck_play ();
    public abstract void deck_pause ();
    public abstract void deck_stop ();
    public abstract void deck_next ();
    public abstract void deck_previous ();
    public abstract void deck_seek (int64 ms);
    public abstract void deck_open (string path);
    public abstract void deck_raise ();
    public abstract void deck_quit ();
}

[DBus (name = "org.mpris.MediaPlayer2")]
class MprisRoot : Object {
    private weak Deck deck;
    private string name;
    private string program;
    public MprisRoot (Deck deck, string name, string program) { this.deck = deck; this.name = name; this.program = program; }
    public bool can_quit { get { return true; } }
    public bool can_raise { get { return true; } }
    public bool has_track_list { get { return false; } }
    public string identity { owned get { return name; } }
    public string desktop_entry { owned get { return program; } }
    public string[] supported_uri_schemes { owned get { return { "file", "cdda", "https", "http" }; } }
    public string[] supported_mime_types { owned get { return { "audio/mpeg", "audio/flac", "audio/ogg", "audio/x-wav", "audio/mp4", "audio/opus" }; } }
    public void raise () throws DBusError, IOError { deck.deck_raise (); }
    public void quit () throws DBusError, IOError { deck.deck_quit (); }
}

[DBus (name = "org.mpris.MediaPlayer2.Player")]
class MprisPlayer : Object {
    private weak Deck deck;
    public MprisPlayer (Deck deck) { this.deck = deck; }

    public string playback_status {
        owned get { return deck.deck_playing () ? "Playing" : deck.deck_loaded () ? "Paused" : "Stopped"; }
    }
    public string loop_status { owned get { return "None"; } set { } }
    public double rate { get { return 1.0; } set { } }
    public bool shuffle { get { return false; } set { } }
    public HashTable<string, Variant> metadata {
        owned get {
            var m = new HashTable<string, Variant> (str_hash, str_equal);
            var t = deck.deck_track ();
            if (t == null) return m;
            m.insert ("mpris:trackid", new Variant.object_path ("/org/redstaros/Music/Track/%u".printf (str_hash (t.path))));
            m.insert ("xesam:title", t.title);
            m.insert ("xesam:artist", new Variant.strv ({ t.artist }));
            m.insert ("xesam:album", t.album);
            if (t.number > 0) m.insert ("xesam:trackNumber", t.number);
            var len = deck.deck_length ();
            if (len > 0) m.insert ("mpris:length", new Variant.int64 (len * 1000));
            var art = deck.deck_art ();
            if (art != null) m.insert ("mpris:artUrl", File.new_for_path (art).get_uri ());
            if (t.path.has_prefix ("/")) m.insert ("xesam:url", File.new_for_path (t.path).get_uri ());
            return m;
        }
    }
    public double volume { get { return deck.deck_volume () / 100.0; } set { deck.deck_set_volume ((int) (value * 100)); } }
    public int64 position { get { return deck.deck_position () * 1000; } }
    public double minimum_rate { get { return 1.0; } }
    public double maximum_rate { get { return 1.0; } }
    public bool can_go_next { get { return true; } }
    public bool can_go_previous { get { return true; } }
    public bool can_play { get { return true; } }
    public bool can_pause { get { return true; } }
    public bool can_seek { get { return deck.deck_length () > 0; } }
    public bool can_control { get { return true; } }

    public signal void seeked (int64 position);

    public void next () throws DBusError, IOError { deck.deck_next (); }
    public void previous () throws DBusError, IOError { deck.deck_previous (); }
    public void pause () throws DBusError, IOError { deck.deck_pause (); }
    public void play_pause () throws DBusError, IOError { deck.deck_play_pause (); }
    public void stop () throws DBusError, IOError { deck.deck_stop (); }
    public void play () throws DBusError, IOError { deck.deck_play (); }
    public void seek (int64 offset) throws DBusError, IOError { deck.deck_seek (deck.deck_position () + offset / 1000); }
    public void set_position (ObjectPath track, int64 pos) throws DBusError, IOError { deck.deck_seek (pos / 1000); }
    public void open_uri (string uri) throws DBusError, IOError {
        var p = File.new_for_uri (uri).get_path ();
        if (p != null) deck.deck_open (p);
    }
}

/// Puts a program on the session bus as an MPRIS player, by its name on screen and its program's; `changed` tells
/// listeners what moved.
class Mpris : Object {
    private DBusConnection? conn;
    private MprisPlayer player;
    private MprisRoot root;

    public Mpris (Deck deck, string name, string program) {
        root = new MprisRoot (deck, name, program);
        player = new MprisPlayer (deck);
        Bus.own_name (BusType.SESSION, "org.mpris.MediaPlayer2." + program.replace ("-", "_"), BusNameOwnerFlags.NONE, (c, bus_name) => {
            try {
                c.register_object ("/org/mpris/MediaPlayer2", root);
                c.register_object ("/org/mpris/MediaPlayer2", player);
                conn = c;
            } catch (IOError e) { warning ("MPRIS: %s", e.message); }
        }, (c, bus_name) => { }, (c, bus_name) => { });
    }

    private string? last_sent;

    /// Tells listeners (PropertiesChanged) what changed: playing, the track, the volume. The same again isn't sent.
    public void changed () {
        if (conn == null) return;
        Variant md = player.metadata;
        var status = player.playback_status;
        var vol = new Variant.double (player.volume);
        var seek = new Variant.boolean (player.can_seek);
        var now = "%s %s %s %s".printf (status, md.print (false), vol.print (false), seek.print (false));
        if (now == last_sent) return;
        last_sent = now;
        var b = new VariantBuilder (new VariantType ("a{sv}"));
        b.add ("{sv}", "PlaybackStatus", new Variant.string (status));
        b.add ("{sv}", "Metadata", md);
        b.add ("{sv}", "Volume", vol);
        b.add ("{sv}", "CanSeek", seek);
        try {
            conn.emit_signal (null, "/org/mpris/MediaPlayer2", "org.freedesktop.DBus.Properties", "PropertiesChanged",
                new Variant ("(sa{sv}as)", "org.mpris.MediaPlayer2.Player", b, new VariantBuilder (new VariantType ("as"))));
        } catch (Error e) { }
    }

    public void seeked (int64 ms) { player.seeked (ms * 1000); }
}

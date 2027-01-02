// SPDX-License-Identifier: GPL-3.0-or-later
namespace Crimson.Core {

/// Why no answer came. An answer with any HTTP status, a refusal included, is a NetworkReply.
public errordomain NetworkError {
    /// Not an http or https address.
    BAD_ADDRESS,
    /// This computer has no network.
    OFFLINE,
    /// The server is down, unknown or not listening.
    UNREACHABLE,
    /// The server's certificate or encryption wasn't accepted.
    INSECURE,
    /// Too long without data, or too long altogether.
    TIMED_OUT,
    /// The connection ended before the whole answer came.
    INTERRUPTED,
    /// More than the caller takes.
    TOO_LARGE;

    /// A failure while asking. ONLINE is what the system says about its network.
    public static NetworkError from (Error e, bool online) {
        if (e is TlsError) return new NetworkError.INSECURE ("No secure connection.");
        // something answered, so this isn't the computer's own network
        if (e is IOError.CONNECTION_REFUSED) return new NetworkError.UNREACHABLE ("No server is listening.");
        if (!online || e is IOError.NETWORK_UNREACHABLE) return new NetworkError.OFFLINE ("No network.");
        if (e is IOError.TIMED_OUT) return new NetworkError.TIMED_OUT ("The server did not answer in time.");
        return new NetworkError.UNREACHABLE ("The server could not be reached.");
    }
}

/// The same advice in every app. SUBJECT starts the sentence: a host, or what the server is ("The forecast server").
public string explain_network_error (NetworkError e, string subject) {
    if (e is NetworkError.BAD_ADDRESS) return "%s has an address that can't be used.".printf (subject);
    if (e is NetworkError.OFFLINE) return "%s couldn't be reached because this computer is offline. Connect, then try again.".printf (subject);
    if (e is NetworkError.INSECURE) return "%s couldn't be reached securely. Check this computer's date and time, then try again.".printf (subject);
    if (e is NetworkError.TIMED_OUT) return "%s took too long to answer. Try again in a while.".printf (subject);
    if (e is NetworkError.INTERRUPTED) return "%s stopped partway through its answer. Try again in a while.".printf (subject);
    if (e is NetworkError.TOO_LARGE) return "%s sent more than expected, so the download was stopped.".printf (subject);
    return "%s couldn't be reached. Check the connection, then try again in a while.".printf (subject);
}

/// What a server answered.
public class NetworkReply : Object {
    public uint status { get; internal set; }
    /// Where it came from, after any redirects.
    public string url { get; internal set; default = ""; }
    /// The whole body of a success. Of anything else, its first 64 KiB.
    public uint8[] body = {};
    internal HashTable<string, string> headers = new HashTable<string, string> (str_hash, str_equal);

    public bool success { get { return status >= 200 && status < 300; } }

    /// A header's value, or nothing.
    public string header (string name) { return headers.lookup (name.down ()) ?? ""; }

    /// The body as text, with a mark in place of what isn't UTF-8.
    public string text () {
        var text = new StringBuilder ();
        text.append_len ((string) body, body.length);
        return text.str.make_valid (text.len);
    }
}

/// Small downloads over http and https. Requests carry the program's name, the headers the caller gives and nothing
/// kept from earlier ones: no cookies, sign-ins, referring page or language. Nothing is logged or stored.
public class NetworkClient : Object {
    private const int REFUSAL = 64 * 1024;
    private const uint SILENCE = 30;       // seconds without any data
    private Soup.Session session = new Soup.Session ();
    private int64 limit;
    private uint deadline_ms;

    /// AGENT names the program. An answer may be LIMIT bytes, unpacked, and take DEADLINE_MS altogether.
    public NetworkClient (string agent, int64 limit, uint deadline_ms) requires (limit > 0 && deadline_ms > 0) {
        session.user_agent = agent;
        session.timeout = SILENCE;
        this.limit = limit;
        this.deadline_ms = deadline_ms;
    }

    /// Straight to the server, whatever proxy the system names. For tests' stand-in servers.
    public void skip_proxy () { session.proxy_resolver = null; }

    /// An address's answer. IOError.CANCELLED when the caller cancels, NetworkError when no whole answer came.
    public async NetworkReply get (string url, HashTable<string, string>? headers = null,
                                   Cancellable? cancellable = null) throws NetworkError, IOError {
        if (cancellable != null) cancellable.set_error_if_cancelled ();
        var message = new Soup.Message ("GET", url);
        if (message == null || (message.uri.get_scheme () != "http" && message.uri.get_scheme () != "https"))
            throw new NetworkError.BAD_ADDRESS ("Not a web address.");
        if (headers != null) headers.foreach ((name, value) => message.request_headers.replace (name, value));

        // libsoup's own time limit starts again with each piece of data, so a slow trickle would never end
        var stop = new Cancellable ();
        bool expired = false;
        var deadline = new TimeoutSource (deadline_ms);
        deadline.set_callback (() => { expired = true; stop.cancel (); return Source.REMOVE; });
        deadline.attach (MainContext.get_thread_default ());
        CancellableSource? request = null;
        if (cancellable != null) {
            request = new CancellableSource (cancellable);
            request.set_callback (() => { stop.cancel (); return Source.REMOVE; });
            request.attach (MainContext.get_thread_default ());
        }
        InputStream? input = null;
        try {
            try { input = yield session.send_async (message, Priority.DEFAULT, stop); }
            catch (Error e) {
                check_stopped (cancellable, expired);
                throw NetworkError.from (e, NetworkMonitor.get_default ().network_available);
            }
            var reply = new NetworkReply ();
            reply.status = message.status_code;
            reply.url = message.uri.to_string ();
            message.response_headers.foreach ((name, value) => reply.headers.insert (name.down (), value));
            if (reply.success && message.response_headers.get_encoding () == Soup.Encoding.CONTENT_LENGTH
                && message.response_headers.get_content_length () > limit) throw too_large ();
            var got = new ByteArray ();
            var buffer = new uint8[65536];
            try {
                ssize_t n;
                while ((n = yield input.read_async (buffer, Priority.DEFAULT, stop)) > 0) {
                    got.append (buffer[0:n]);
                    if (reply.success && got.len > limit) throw too_large ();
                    if (!reply.success && got.len >= REFUSAL) { got.set_size (REFUSAL); break; }
                }
            } catch (Error e) {
                if (e is NetworkError.TOO_LARGE) throw (NetworkError) e;
                // the status is enough to explain a refusal, except when the caller has gone
                if (cancellable != null) cancellable.set_error_if_cancelled ();
                if (reply.success) {
                    check_stopped (cancellable, expired);
                    if (e is IOError.TIMED_OUT) throw new NetworkError.TIMED_OUT ("The server stopped answering.");
                    throw new NetworkError.INTERRUPTED ("The answer was cut short.");
                }
            }
            reply.body = got.steal ();
            return reply;
        } finally {
            deadline.destroy ();
            if (request != null) request.destroy ();
            // ends what's left of an answer that isn't wanted
            stop.cancel ();
            if (input != null) input.close_async.begin ();
        }
    }

    private static NetworkError too_large () { return new NetworkError.TOO_LARGE ("The answer is too large."); }

    private static void check_stopped (Cancellable? cancellable, bool expired) throws NetworkError, IOError {
        if (cancellable != null) cancellable.set_error_if_cancelled ();
        if (expired) throw new NetworkError.TIMED_OUT ("The answer took too long.");
    }
}

}

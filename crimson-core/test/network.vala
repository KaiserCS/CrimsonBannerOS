// SPDX-License-Identifier: GPL-3.0-or-later
// Servers on this computer only. No test goes online.
using Crimson.Core;

private string base_url;
private string raw_url;
private int cookies;
private string agent;
private string extra;
private string uninvited;

private void answer (Soup.Server server, Soup.ServerMessage msg, string path, HashTable<string, string>? query) {
    var asked = msg.get_request_headers ();
    agent = asked.get_one ("User-Agent") ?? "";
    extra = asked.get_one ("If-None-Match") ?? "";
    if (asked.get_one ("Cookie") != null) cookies++;
    foreach (var name in new string[] { "Referer", "Accept-Language", "Authorization", "From" })
        if (asked.get_one (name) != null) uninvited += name + " ";
    var headers = msg.get_response_headers ();
    switch (path) {
    case "/plain":
        headers.replace ("Set-Cookie", "tracker=1; Path=/");
        headers.replace ("ETag", "\"v1\"");
        msg.set_status (200, null);
        msg.set_response ("text/plain", Soup.MemoryUse.COPY, "héllo".data);
        break;
    case "/moved": msg.set_redirect (302, "/plain"); break;
    case "/same": msg.set_status (304, null); break;
    case "/gone":
        msg.set_status (404, null);
        msg.set_response ("text/plain", Soup.MemoryUse.COPY, "no such page".data);
        break;
    case "/long-refusal":
        msg.set_status (500, null);
        msg.set_response ("text/plain", Soup.MemoryUse.COPY, string.nfill (200000, 'x').data);
        break;
    case "/limit": case "/over":
        msg.set_status (200, null);
        msg.set_response ("text/plain", Soup.MemoryUse.COPY, string.nfill (path == "/limit" ? 100000 : 100001, 'x').data);
        break;
    case "/over-unannounced":
        msg.set_status (200, null);
        headers.set_encoding (Soup.Encoding.CHUNKED);
        for (int i = 0; i < 20; i++) msg.get_response_body ().append_take (string.nfill (10000, 'x').data);
        msg.get_response_body ().complete ();
        break;
    case "/odd":
        msg.set_status (200, null);
        msg.set_response ("text/plain", Soup.MemoryUse.COPY, { 'a', 0xff, 0, 'b' });
        break;
    default: assert_not_reached ();
    }
}

// What a web server library won't do: fall silent, trickle, or hang up early.
private async void misbehave (SocketConnection connection) {
    try {
        var request = new DataInputStream (connection.input_stream);
        request.newline_type = DataStreamNewlineType.CR_LF;
        var line = yield request.read_line_async ();
        string? rest = line;
        while (rest != null && rest != "") rest = yield request.read_line_async ();
        var status = "/refusal" in line ? "404 Not Found" : "200 OK";
        var output = connection.output_stream;
        if (!("/silent" in line)) yield output.write_all_async ("HTTP/1.1 %s\r\nContent-Length: 1000\r\n\r\npart".printf (status).data, Priority.DEFAULT, null, null);
        if ("/trickle" in line || "/silent" in line) {
            for (int i = 0; i < 200; i++) {
                Timeout.add (20, misbehave.callback);
                yield;
                if ("/trickle" in line) yield output.write_all_async (".".data, Priority.DEFAULT, null, null);
            }
        }
        yield connection.close_async ();
    } catch (Error e) { }
}

private async void fails (NetworkClient client, string url, int code) {
    try {
        yield client.get (url);
        error ("%s was taken as an answer", url);
    } catch (NetworkError e) {
        if (e.code != code) error ("%s: %s", url, e.message);
        // addresses can say who or where a person is
        assert (!e.message.contains ("127.0.0.1") && !e.message.contains (url));
    } catch (IOError e) { error ("%s: %s", url, e.message); }
}

private async void scenarios () throws Error {
    var client = new NetworkClient ("CrimsonTest/1", 100000, 10000);
    client.skip_proxy ();

    var reply = yield client.get (base_url + "/plain");
    assert (reply.success && reply.status == 200 && reply.text () == "héllo" && reply.header ("etag") == "\"v1\"");
    assert (reply.header ("X-None") == "" && agent == "CrimsonTest/1" && extra == "");
    var headers = new HashTable<string, string> (str_hash, str_equal);
    headers.insert ("If-None-Match", "\"v1\"");
    reply = yield client.get (base_url + "/same", headers);
    assert (reply.status == 304 && !reply.success && reply.body.length == 0 && extra == "\"v1\"");
    reply = yield client.get (base_url + "/moved");
    assert (reply.success && reply.url == base_url + "/plain" && extra == "");
    assert (cookies == 0 && uninvited == "");

    reply = yield client.get (base_url + "/gone");
    assert (reply.status == 404 && reply.text () == "no such page");
    reply = yield client.get (base_url + "/long-refusal");
    assert (reply.status == 500 && reply.body.length == 65536);
    reply = yield client.get (base_url + "/odd");
    assert (reply.text ().validate () && reply.text ().has_prefix ("a") && reply.text ().has_suffix ("b"));

    reply = yield client.get (base_url + "/limit");
    assert (reply.body.length == 100000);
    yield fails (client, base_url + "/over", NetworkError.TOO_LARGE);
    yield fails (client, base_url + "/over-unannounced", NetworkError.TOO_LARGE);
    yield fails (client, raw_url + "/cut", NetworkError.INTERRUPTED);
    reply = yield client.get (raw_url + "/refusal");
    assert (reply.status == 404);
    yield fails (client, "ftp://example.org/x", NetworkError.BAD_ADDRESS);
    yield fails (client, "file:///etc/hostname", NetworkError.BAD_ADDRESS);
    yield fails (client, "not an address", NetworkError.BAD_ADDRESS);
    yield fails (client, "http://127.0.0.1:1/", NetworkError.UNREACHABLE);

    // data keeps coming, and still it ends
    var hurried = new NetworkClient ("CrimsonTest/1", 100000, 300);
    hurried.skip_proxy ();
    var began = get_monotonic_time ();
    yield fails (hurried, raw_url + "/trickle", NetworkError.TIMED_OUT);
    yield fails (hurried, raw_url + "/silent", NetworkError.TIMED_OUT);
    assert (get_monotonic_time () - began < 3 * TimeSpan.SECOND);

    // cancelled before, and while waiting for the answer or the rest of it
    foreach (var path in new string[] { "", "/silent", "/trickle" }) {
        var cancel = new Cancellable ();
        if (path == "") cancel.cancel ();
        else Timeout.add (100, () => { cancel.cancel (); return Source.REMOVE; });
        try { yield client.get (raw_url + path, null, cancel); assert_not_reached (); }
        catch (IOError e) { assert (e is IOError.CANCELLED); }
    }
    // the client still works
    assert ((yield client.get (base_url + "/plain")).success);
}

private void reasons () {
    assert (NetworkError.from (new TlsError.BAD_CERTIFICATE (""), true) is NetworkError.INSECURE);
    assert (NetworkError.from (new ResolverError.NOT_FOUND (""), false) is NetworkError.OFFLINE);
    assert (NetworkError.from (new ResolverError.NOT_FOUND (""), true) is NetworkError.UNREACHABLE);
    assert (NetworkError.from (new IOError.NETWORK_UNREACHABLE (""), true) is NetworkError.OFFLINE);
    assert (NetworkError.from (new IOError.CONNECTION_REFUSED (""), false) is NetworkError.UNREACHABLE);
    assert (NetworkError.from (new IOError.TIMED_OUT (""), true) is NetworkError.TIMED_OUT);
    var seen = new GenericSet<string> (str_hash, str_equal);
    NetworkError[] all = { new NetworkError.BAD_ADDRESS (""), new NetworkError.OFFLINE (""), new NetworkError.UNREACHABLE (""),
        new NetworkError.INSECURE (""), new NetworkError.TIMED_OUT (""), new NetworkError.INTERRUPTED (""), new NetworkError.TOO_LARGE ("") };
    foreach (var e in all) {
        var words = explain_network_error (e, "example.org");
        assert (words.has_prefix ("example.org ") && words.has_suffix (".") && seen.add (words));
    }
}

int main () {
    agent = extra = uninvited = "";
    reasons ();
    var loop = new MainLoop ();
    try {
        var server = (Soup.Server) Object.new (typeof (Soup.Server));
        server.add_handler (null, answer);
        server.listen_local (0, Soup.ServerListenOptions.IPV4_ONLY);
        base_url = "http://127.0.0.1:%d".printf (server.get_uris ().data.get_port ());
        var raw = new SocketService ();
        SocketAddress address;
        raw.add_address (new InetSocketAddress (new InetAddress.loopback (SocketFamily.IPV4), 0), SocketType.STREAM,
            SocketProtocol.TCP, null, out address);
        raw_url = "http://127.0.0.1:%u".printf (((InetSocketAddress) address).port);
        raw.incoming.connect ((connection) => { misbehave.begin (connection); return true; });
        scenarios.begin ((o, r) => {
            try { scenarios.end (r); } catch (Error e) { error ("%s", e.message); }
            loop.quit ();
        });
        loop.run ();
    } catch (Error e) { error ("%s", e.message); }
    return 0;
}

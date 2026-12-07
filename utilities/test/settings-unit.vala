// SPDX-License-Identifier: GPL-3.0-or-later
using SettingsCore;

class FaultTransport : Transport {
    public bool fail_read;
    public bool reject;
    public int writes;
    private string theme = "Dark";
    public override async HashTable<string, string> read () throws Error {
        if (fail_read) throw new IOError.FAILED ("disconnected");
        var data = new HashTable<string, string> (str_hash, str_equal);
        data.insert ("Theme", theme);
        return data;
    }
    public override async void write (string key, string value) throws Error {
        writes++;
        if (!reject) theme = value;
    }
}

async void exercise () throws Error {
    var transport = new FaultTransport ();
    var backend = new Backend (transport);
    assert (!backend.known);
    try { yield backend.change ("Theme", "Light"); assert_not_reached (); }
    catch (BackendError.UNAVAILABLE e) {}
    assert (transport.writes == 0);
    yield backend.refresh ();
    assert (backend.known && backend.get_value ("Theme") == "Dark");
    try { yield backend.change ("Theme", "bogus"); assert_not_reached (); }
    catch (BackendError.INVALID e) {}
    assert (transport.writes == 0);
    try { yield backend.change ("Sounds", "true"); assert_not_reached (); }
    catch (BackendError.UNAVAILABLE e) {}
    yield backend.change ("Theme", "Light");
    assert (backend.get_value ("Theme") == "Light");
    transport.reject = true;
    try { yield backend.change ("Theme", "Dark"); assert_not_reached (); }
    catch (BackendError.REJECTED e) {}
    assert (backend.known && backend.get_value ("Theme") == "Light");
    transport.fail_read = true;
    try { yield backend.change ("Theme", "Dark"); assert_not_reached (); }
    catch (IOError.FAILED e) {}
    assert (!backend.known && !backend.busy && backend.get_value ("Theme") == null);
    transport.fail_read = false;
    yield backend.refresh ();
    assert (backend.known);
    var sample = new Backend (new MemoryTransport ());
    yield sample.refresh ();
    yield sample.change ("UiScale", "1.5");
    assert (sample.get_value ("UiScale") == "1.5");
    var separate = new Backend (new MemoryTransport ());
    yield separate.refresh ();
    assert (separate.get_value ("UiScale") == "1");
}

int main (string[] args) {
    var loop = new MainLoop ();
    int result = 0;
    Idle.add (() => {
        exercise.begin ((obj, res) => {
            try { exercise.end (res); }
            catch (Error e) { stderr.printf ("%s\n", e.message); result = 1; }
            loop.quit ();
        });
        return Source.REMOVE;
    });
    loop.run ();
    return result;
}

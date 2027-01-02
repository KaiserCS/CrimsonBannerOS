// SPDX-License-Identifier: GPL-3.0-or-later
// Run through sound.sh, whose pactl this speaks to.
using Crimson.Core;

private string dir;

private void put (string name, string text = "") {
    try { FileUtils.set_contents (Path.build_filename (dir, name), text); } catch (Error e) { error ("%s", e.message); }
}

private string asked () {
    string text = "";
    try { FileUtils.get_contents (Path.build_filename (dir, "asked"), out text); } catch (Error e) { }
    FileUtils.remove (Path.build_filename (dir, "asked"));
    return text;
}

private async void linger (uint ms) {
    Timeout.add (ms, linger.callback);
    yield;
}

private async void scenarios () throws Error {
    var sound = new Sound (Path.build_filename (dir, "pactl"));
    assert (sound.available && !new Sound ("/nowhere/pactl").available);

    var now = yield sound.level ();
    assert (now.percent == 65 && !now.muted);
    now = yield sound.level (SoundKind.INPUT, "mic");
    assert (now.percent == 80 && now.muted);
    yield sound.set_muted (true);
    assert ((yield sound.level ()).muted);
    yield sound.toggle_muted ();
    assert (!(yield sound.level ()).muted);
    yield sound.set_level (900);
    assert ((yield sound.level ()).percent == Sound.LOUDEST);
    yield sound.set_level (-5);
    assert ((yield sound.level ()).percent == 0);
    yield sound.set_level (30, SoundKind.INPUT, "mic");

    // the volume keys: every quick press counts, and a limit holds
    put ("level", "40");
    int done = 0;
    for (int i = 0; i < 6; i++) sound.step.begin (5, 100, (o, r) => { try { sound.step.end (r); done++; } catch (Error e) { error ("%s", e.message); } });
    while (done < 6) yield linger (10);
    assert ((yield sound.level ()).percent == 70);
    put ("level", "98");
    yield sound.step (5, 100);
    assert ((yield sound.level ()).percent == 100);
    asked ();
    yield sound.step (5, 100);
    assert (!asked ().contains ("set-sink-volume"));
    put ("level", "150");
    yield sound.step (5, 100);              // louder already: left as it is
    assert ((yield sound.level ()).percent == 150);
    yield sound.step (-5, 100);             // and down a step at a time
    assert ((yield sound.level ()).percent == 145);

    string current;
    var outputs = yield sound.devices (SoundKind.OUTPUT, null, out current);
    assert (outputs.length == 2 && current == "speakers");
    var first = outputs[0];
    assert (first.id == "speakers" && first.label == "Lautsprecher é" && first.level == 65 && !first.muted);
    assert (first.form == "internal" && first.bus == "pci" && first.active_port == "speaker" && first.ports.length == 3);
    assert (first.ports[1].id == "headphones" && first.ports[1].form == "Headphones" && !first.ports[1].unplugged && first.ports[2].unplugged);
    assert (outputs[1].id == "odd" && outputs[1].label == "odd" && outputs[1].level == -1 && !outputs[1].muted && outputs[1].ports.length == 0);
    var inputs = yield sound.devices (SoundKind.INPUT, null, out current);
    assert (inputs.length == 1 && inputs[0].id == "mic" && inputs[0].muted && inputs[0].level == 80 && current == "mic");

    asked ();
    yield sound.choose (SoundKind.OUTPUT, "speakers", "headphones");
    assert (asked () == "set-sink-port speakers headphones\nset-default-sink speakers\n");
    try { yield sound.choose (SoundKind.OUTPUT, "gone"); assert_not_reached (); }
    catch (SoundError e) { assert (e is SoundError.FAILED && e.message == "Failure: No such entity"); }
    try { yield sound.choose (SoundKind.OUTPUT, "--help"); assert_not_reached (); }
    catch (SoundError e) { assert (e is SoundError.FAILED && asked () == "set-default-sink gone\n"); }

    // what goes wrong
    put ("garbled");
    try { yield sound.level (); assert_not_reached (); } catch (SoundError e) { assert (e is SoundError.UNREADABLE); }
    FileUtils.remove (Path.build_filename (dir, "garbled"));
    foreach (var bad in new string[] { "", "{}", "[{", "nonsense" }) {
        try { SoundDevice.parse (bad, SoundKind.OUTPUT); assert_not_reached (); }
        catch (SoundError e) { assert (e is SoundError.UNREADABLE); }
    }
    assert (SoundDevice.parse ("[]", SoundKind.OUTPUT).length == 0);
    try { yield new Sound ("/nowhere/pactl").level (); assert_not_reached (); }
    catch (SoundError e) { assert (e is SoundError.UNAVAILABLE); }
    put ("down");
    try { yield sound.step (5); assert_not_reached (); } catch (SoundError e) { assert (e is SoundError.FAILED); }
    FileUtils.remove (Path.build_filename (dir, "down"));
    put ("level", "50");
    yield sound.step (5);                   // a failure doesn't stop the keys after it
    assert ((yield sound.level ()).percent == 55);
    var cancel = new Cancellable ();
    cancel.cancel ();
    try { yield sound.level (SoundKind.OUTPUT, "", cancel); assert_not_reached (); }
    catch (IOError e) { assert (e is IOError.CANCELLED); }

    // told of changes: one for a burst, none for other programs, and again after the server came back
    int changes = 0;
    var watch = sound.watch (SoundKind.OUTPUT);
    watch.changed.connect (() => { changes++; });
    watch.start ();
    watch.start ();
    yield linger (300);
    assert (changes == 1);
    put ("event");
    yield linger (400);
    assert (changes == 2);
    watch.stop ();
    yield linger (300);
    assert (changes == 2);
    watch.start ();
    yield linger (200);
    assert (changes == 3);
    put ("hangup");
    yield linger (300);
    assert (changes == 4);
    for (int i = 0; changes == 4 && i < 60; i++) yield linger (100);
    yield linger (100);
    assert (changes == 5);
    put ("event");
    yield linger (400);
    assert (changes == 6);
    watch.stop ();
    yield linger (100);

    assert (SoundWatch.concerns ("Event 'change' on sink #45", SoundKind.OUTPUT) && !SoundWatch.concerns ("Event 'change' on sink #45", SoundKind.INPUT));
    assert (SoundWatch.concerns ("Event 'change' on source #4", SoundKind.INPUT) && !SoundWatch.concerns ("Event 'new' on source-output #4", SoundKind.INPUT));
    assert (SoundWatch.concerns ("Event 'change' on server #4294967295", SoundKind.INPUT));
}

int main (string[] args) {
    dir = args[1];
    var loop = new MainLoop ();
    scenarios.begin ((o, r) => {
        try { scenarios.end (r); } catch (Error e) { error ("%s", e.message); }
        loop.quit ();
    });
    loop.run ();
    return 0;
}

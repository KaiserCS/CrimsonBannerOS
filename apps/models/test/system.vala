// SPDX-License-Identifier: GPL-3.0-or-later
// Keep requests (including locking and sound) inside a disposable desktop.
using Models;

[DBus (name = "org.redstaros.Shell")]
class TestShell : Object {
    public string last = "";
    public string battery = "72";

    public HashTable<string,string> panel_state () throws DBusError, IOError {
        var state = new HashTable<string,string> (str_hash, str_equal);
        state.insert ("battery", battery);
        state.insert ("charging", "true");
        state.insert ("unread", "1");
        state.insert ("network", "Wi-Fi");
        state.insert ("dnd", "false");
        return state;
    }

    public void set_setting (string key, string value) throws DBusError, IOError {
        last = key + "=" + value;
        if (key == "NightLight") throw new DBusError.FAILED ("test failure");
    }

    public void lock_screen () throws DBusError, IOError { last = "lock"; }
    public void show_task_view () throws DBusError, IOError { last = "tasks"; }
}

private string? ask_desktop (string words) {
    var loop = new MainLoop ();
    string? answer = null;
    bool done = false;
    Assistant.system_reply.begin (words, new Cancellable (), (o, result) => {
        answer = Assistant.system_reply.end (result);
        done = true;
        loop.quit ();
    });
    if (!done) loop.run ();
    return answer;
}

private void check_desktop (string root) throws Error {
    var shell = new TestShell ();
    var bus = Bus.get_sync (BusType.SESSION);
    uint registration = bus.register_object ("/org/redstaros/Shell", shell);
    bus.call_sync ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
        "RequestName", new Variant ("(su)", "org.redstaros.Shell", 0u), null, DBusCallFlags.NONE, 2000);
    assert (ask_desktop ("What's my battery level?").contains ("72%"));
    shell.battery = "";
    assert (ask_desktop ("Battery status").contains ("No battery"));
    assert (ask_desktop ("Network status").contains ("Wi-Fi"));
    assert (ask_desktop ("Unread notifications") == "One unread notification.");
    assert (ask_desktop ("Is Do Not Disturb on?").contains ("off"));
    ask_desktop ("Could you turn on Do Not Disturb, please?");
    assert (shell.last == "DoNotDisturb=true");
    shell.last = "";
    ask_desktop ("Turn Do Not Disturb on");
    assert (shell.last == "DoNotDisturb=true");
    ask_desktop ("Switch to light mode");
    assert (shell.last == "Theme=Light");
    assert (ask_desktop ("Turn on the Night Light").contains ("Couldn’t"));
    assert (shell.last == "NightLight=true");
    assert (ask_desktop ("Enable Night Light").contains ("Couldn’t"));
    assert (shell.last == "NightLight=true");
    ask_desktop ("Show Task View");
    assert (shell.last == "tasks");
    foreach (var phrase in new string[] { "Don't lock my screen", "Lock screen and restart", "Shut down",
                                        "Please explain how to lock screen", "Open Paint", "How does rain form?" })
        assert (ask_desktop (phrase) == null);
    assert (shell.last == "tasks");
    ask_desktop ("Lock the computer");
    assert (shell.last == "lock");
    shell.last = "";
    ask_desktop ("Lock my screen.");
    assert (shell.last == "lock");
    bus.unregister_object (registration);
    assert (ask_desktop ("Switch to dark mode").contains ("Couldn’t"));

    var log = Path.build_filename (root, "args");
    foreach (var level in new string[] { "101", "-1", "20% && exit", "1000", "4.5" })
        assert (ask_desktop ("Set volume to " + level).contains ("0 to 100"));
    assert (!FileUtils.test (log, FileTest.EXISTS));
    string args;
    assert (ask_desktop ("Set the volume to 42 percent") == "Volume set to 42%.");
    FileUtils.get_contents (log, out args);
    assert (args == "set-sink-volume @DEFAULT_SINK@ 42%");
    ask_desktop ("Mute sound");
    FileUtils.get_contents (log, out args);
    assert (args == "set-sink-mute @DEFAULT_SINK@ 1");
    assert (ask_desktop ("What’s the volume?") == "Volume is 98%.");
    assert (ask_desktop ("Turn up the volume") == "Volume set to 100%.");
    FileUtils.get_contents (log, out args);
    assert (args == "set-sink-volume @DEFAULT_SINK@ 100%");
    assert (ask_desktop ("Turn the volume down") == "Volume set to 93%.");
    assert (ask_desktop ("Set volume at 40%") == "Volume set to 40%.");
    Environment.set_variable ("TEST_VOLUME", "130", true);
    assert (ask_desktop ("Volume down") == "Volume set to 125%.");
    assert (ask_desktop ("Volume up") == "Volume is already at or above 100%.");
    Environment.unset_variable ("TEST_VOLUME");
    FileUtils.remove (log);
}

void test_system () {
    if (!Test.subprocess ()) {
        if (Environment.find_program_in_path ("dbus-daemon") == null) {
            Test.skip ("The private desktop needs dbus-daemon.");
            return;
        }
        Test.trap_subprocess (null, 15 * TimeSpan.SECOND, 0);
        Test.trap_assert_passed ();
        return;
    }
    try {
        var root = Environment.get_user_config_dir ();
        var pactl = Path.build_filename (root, "pactl");
        FileUtils.set_contents (pactl, """#!/bin/sh
if [ "$1" = get-sink-volume ]; then
    echo "Volume: front-left: 64225 / ${TEST_VOLUME:-98}% / -0.53 dB"
elif [ "$1" = get-sink-mute ]; then
    echo "Mute: no"
else
    printf %s "$*" > "$XDG_CONFIG_HOME/args"
fi
""");
        FileUtils.chmod (pactl, 0700);
        Environment.set_variable ("PATH", root + ":" + Environment.get_variable ("PATH"), true);
        assert (Environment.find_program_in_path ("pactl") == pactl);
        var desktop = new TestDBus (TestDBusFlags.NONE);
        desktop.up ();
        check_desktop (root);
        desktop.down ();
        FileUtils.remove (pactl);
    } catch (Error e) { error ("%s", e.message); }
}

// SPDX-License-Identifier: GPL-3.0-or-later
// Choosing a model for one task, as other apps offer it (Writer, People's Archive): it asks Models' helper what's
// here, and gives a drop-down of the models, or says in a sentence what's missing. A person's own text goes to a
// model only where the helper keeps the model away from the network and their files. It needs GTK 4 and crimson-gtk.
namespace Models {

public class ModelPicker : Gtk.Box {
    /// The models are known, or what's missing is.
    public signal void looked ();
    /// Another model was chosen.
    public signal void switched ();

    public string? program { get; private set; }
    /// There's a model to ask, and it can be asked.
    public bool ready { get; private set; default = false; }

    private string task;
    private Discovery? found = null;
    private Request? looking = null;
    private Gtk.DropDown? drop = null;
    /// The model chosen last, for as long as the app is open.
    private static string last = "";

    public ModelPicker (string task) {
        Object (orientation: Gtk.Orientation.HORIZONTAL, spacing: 10);
        this.task = task;
        program = Helper.find ();
        if (program == null) {
            // after the caller has connected
            Idle.add (() => { say ("This needs a model on this computer. Install Models from Software to get one."); looked (); return Source.REMOVE; });
            return;
        }
        say ("Looking for models on this computer…");
        looking = new Request (program, Helper.request ("discover"), 15);
        looking.done.connect ((ev) => {
            looking = null;
            found = Discovery.from_event (ev);
            show_found ();
            looked ();
        });
        looking.failed.connect ((code, message) => {
            looking = null;
            say ("Models didn't answer: %s".printf (message));
            looked ();
        });
    }

    private void clear () {
        for (var c = get_first_child (); c != null; c = get_first_child ()) remove (c);
    }

    private void say (string text) {
        clear ();
        var l = Crimson.muted (text);
        l.wrap = true;
        l.xalign = 0;
        l.hexpand = true;
        append (l);
    }

    private void show_found () {
        if (found == null || !found.can (task)) { say ("This version of Models can't do this yet. Update Models from Software."); return; }
        if (found.isolation != "bubblewrap") {
            say ("Your text is only given to a model that can't reach the network or your files, and Models can't make " +
                 "sure of that here. It needs the bubblewrap package, on a system that allows it.");
            return;
        }
        if (!found.runtime) { say ("llama.cpp isn't installed, which runs the models. Install llama-cpp from Software."); return; }
        if (found.models.length == 0) { say ("There's no model on this computer yet. Download one in Models first."); return; }
        clear ();
        string[] names = {};
        foreach (var m in found.models) names += m.name;
        drop = new Gtk.DropDown (new Gtk.StringList (names), null);
        for (int i = 0; i < found.models.length; i++) if (found.models[i].id == last) drop.selected = i;
        drop.tooltip_text = "The model that writes it, on this computer";
        drop.update_property (Gtk.AccessibleProperty.LABEL, "Model", -1);
        drop.notify["selected"].connect (() => switched ());
        append (drop);
        ready = true;
    }

    public ModelInfo? chosen () {
        if (!ready || drop.selected >= found.models.length) return null;
        last = found.models[(int) drop.selected].id;
        return found.models[(int) drop.selected];
    }

    /// Closing what it's in stops the looking.
    public void stop () {
        if (looking != null) looking.cancel ();
    }

    /// A request's failure in a sentence.
    public static string failure (string name, string code, string message) {
        if (code == "busy") return "Another answer is being written on this computer. Wait for it to finish, or stop it, then try again.";
        return "%s didn't finish: %s".printf (name, message);
    }
}

}

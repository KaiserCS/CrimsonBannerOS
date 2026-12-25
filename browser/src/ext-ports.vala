// SPDX-License-Identifier: GPL-3.0-or-later
// Lines held open between an extension's scripts (runtime.connect and tabs.connect). Each end keeps asking for what's next,
// and is answered when there's something: that way it reaches frames in a page, which the browser can't call into.
namespace Online.Ext {

private class End : Object {
    public string id = Uuid.string_random ();       // known to this end only: nobody else can speak or listen as it
    public unowned WebKit.WebView view;
    public bool first;                              // the one that opened it
    public bool shut;
    public FrameEnd? frame;                         // it's in this frame of the page there
    public Queue<string> waiting = new Queue<string> ();
    public SourceFunc? resume;
    public End (WebKit.WebView view, bool first) { this.view = view; this.first = first; }
    public void wake () { if (resume != null) Idle.add ((owned) resume); }
    public void close () { shut = true; wake (); }
}

private class Line : Object {
    public Extension ext;
    public string id = Uuid.string_random ();
    public GenericArray<End> ends = new GenericArray<End> ();
    /// It's still being held out to them, and what was said meanwhile, for those who come to it later.
    public bool offered = true;
    public GenericArray<string> early = new GenericArray<string> ();
    /// It leads to a program, not to other scripts.
    public Program? program;
    public bool heard { get { for (int i = 0; i < ends.length; i++) if (!ends[i].first) return true; return false; } }
    public End? find (string? id) {
        for (int i = 0; i < ends.length; i++) if (ends[i].id == id) return ends[i];
        return null;
    }
}

private class Ports : Object {
    private const int MOST_WAITING = 10000;
    private HashTable<string, Line> lines = new HashTable<string, Line> (str_hash, str_equal);

    /// A line from `here` to whoever in `to` listens. Gives [line, end] for the one who opened it.
    public string open (Extension x, WebKit.WebView here, GenericArray<WebKit.WebView> to, GenericArray<FrameEnd> inside, Frames frames, string? world, string name, string from) {
        var line = new Line ();
        line.ext = x;
        var mine = new End (here, true);
        line.ends.add (mine);
        lines[line.id] = line;
        offer.begin (line, to, inside, frames, world, name, from);
        return "[\"%s\",\"%s\"]".printf (line.id, mine.id);
    }

    /// A line from `here` to a program. What it says is passed on as text.
    public string open_program (Extension x, WebKit.WebView here, Program program) {
        var line = new Line ();
        line.ext = x;
        line.program = program;
        line.offered = false;
        var mine = new End (here, true);
        line.ends.add (mine);
        lines[line.id] = line;
        program.said.connect ((text) => {
            if (mine.shut) return;
            if (mine.waiting.length >= MOST_WAITING) { shut (line, mine); return; }
            mine.waiting.push_tail (quoted (text));
            mine.wake ();
        });
        // what it said last is still taken; then the line goes
        program.ended.connect (() => mine.close ());
        return "[\"%s\",\"%s\"]".printf (line.id, mine.id);
    }

    private async void offer (Line line, GenericArray<WebKit.WebView> to, GenericArray<FrameEnd> inside, Frames frames, string? world, string name, string from) {
        // a frame that doesn't listen closes its end
        for (int i = 0; i < inside.length; i++) {
            if (inside[i].gone) continue;
            var end = new End (inside[i].view, false);
            end.frame = inside[i];
            for (int k = 0; k < line.early.length; k++) end.waiting.push_tail (line.early[k]);
            line.ends.add (end);
            var o = new Json.Object ();
            o.set_string_member ("what", "knock");
            o.set_string_member ("line", line.id);
            o.set_string_member ("end", end.id);
            o.set_string_member ("name", name);
            o.set_string_member ("from", from);
            frames.send (inside[i], o);
        }
        for (int i = 0; i < to.length; i++) {
            var view = to[i];
            if (world == null && view.is_loading) yield loaded (view);
            if (!lines.contains (line.id)) return;             // it was closed meanwhile
            var end = new End (view, false);
            for (int k = 0; k < line.early.length; k++) end.waiting.push_tail (line.early[k]);
            line.ends.add (end);
            var v = new VariantDict ();
            v.insert ("line", "s", line.id);
            v.insert ("end", "s", end.id);
            v.insert ("name", "s", name);
            v.insert ("from", "s", from);
            int heard = 0;
            try {
                heard = (yield view.call_async_javascript_function ("return typeof __crimson === 'object' ? __crimson.knock(line, end, name, from) : 0", -1, v.end (), world, null)).to_int32 ();
            } catch (Error e) { }
            if (heard == 0) line.ends.remove (end);
        }
        line.offered = false;
        line.early.length = 0;
        if (!line.heard) drop (line);
    }

    /// Once `view` has its page, or after a while in any case.
    private static async void loaded (WebKit.WebView view) {
        ulong h = 0;
        uint late = 0;
        SourceFunc go = loaded.callback;
        h = view.notify["is-loading"].connect (() => { if (go != null) Idle.add ((owned) go); });
        late = Timeout.add_seconds (10, () => { late = 0; if (go != null) Idle.add ((owned) go); return Source.REMOVE; });
        yield;
        view.disconnect (h);
        if (late != 0) Source.remove (late);
    }

    /// port.post, port.next and port.close, from an extension's end in `here`.
    public async string? act (Extension x, WebKit.WebView here, string name, string? id, string? end, string message) throws Error {
        var line = lines[id ?? ""];
        var me = line != null && line.ext == x ? line.find (end) : null;
        if (me == null || me.view != here) return "null";
        if (name == "port.close") { shut (line, me); return null; }
        if (name == "port.post") {
            if (me.shut) return null;
            if (line.program != null) { line.program.tell (message); return null; }
            if (me.first && line.offered && line.early.length < MOST_WAITING) line.early.add (message);
            for (int i = 0; i < line.ends.length; i++) {
                var to = line.ends[i];
                if (to.first == me.first || to.shut) continue;
                if (to.waiting.length >= MOST_WAITING) { shut (line, to); return null; }        // nobody's taking them
                to.waiting.push_tail (message);
                to.wake ();
            }
            return null;
        }
        if (me.resume != null) throw new IOError.BUSY ("Already waiting");
        if (me.waiting.length == 0 && !me.shut) {
            me.resume = act.callback;
            yield;
        }
        if (me.waiting.length == 0) {
            if (line.program != null) drop (line);
            return "null";
        }
        var list = new StringBuilder ("[");
        while (me.waiting.length > 0) list.append (list.len > 1 ? "," : "").append (me.waiting.pop_head ());
        return list.append ("]").str;
    }

    /// The first end's going closes it for all; another's only when it was the last.
    private void shut (Line line, End me) {
        me.close ();
        line.ends.remove (me);
        if (me.first || !line.heard && !line.offered) drop (line);
    }

    private void drop (Line line) {
        lines.remove (line.id);
        if (line.program != null) line.program.stop ();
        line.program = null;            // which knows the line too
        for (int i = 0; i < line.ends.length; i++) line.ends[i].close ();
        line.ends.length = 0;
    }

    /// `view` is closed, or at another page; or only `frame` in it.
    public void forget (WebKit.WebView view, FrameEnd? frame = null) {
        foreach (var line in lines.get_values ())
            for (int i = line.ends.length - 1; i >= 0; i--) if (i < line.ends.length && line.ends[i].view == view && (frame == null || line.ends[i].frame == frame)) shut (line, line.ends[i]);
    }
}

}

// SPDX-License-Identifier: GPL-3.0-or-later
// An extension's scripts in the frames of a page. WebKit lets the browser call into a page, but not into the frames in it. So
// ours in each frame (data/ext-shim.js) says it's there, and keeps asking for what's next: a message, a script to run or a
// style, a line held out to it.
namespace Online.Ext {

/// One extension's scripts in one frame.
private class FrameEnd : Object {
    public string key = Uuid.string_random ();      // known to that extension's scripts there only
    public Extension ext;
    public unowned WebKit.WebView view;
    /// Where it says it is, and that place's number in the tab.
    public string url;
    public int number;
    public Queue<string> waiting = new Queue<string> ();
    public SourceFunc? resume;
    public bool gone;
    public uint late;
}

private class Frames : Object {
    /// A page can make frames for ever.
    private const int MOST = 300;
    private const int MOST_WAITING = 1000;
    /// One that's there asks again at once after it was told something. One that doesn't went with its frame: WebKit doesn't say.
    private const int PATIENCE = 2500;
    private GenericArray<FrameEnd> all = new GenericArray<FrameEnd> ();
    /// It won't answer any more.
    public signal void left (FrameEnd end);

    public FrameEnd open (Extension x, WebKit.WebView view, string url, int number) {
        int here = 0;
        for (int i = all.length - 1; i >= 0; i--) if (all[i].view == view && all[i].ext == x && ++here >= MOST) drop (all[i]);
        var end = new FrameEnd ();
        end.ext = x;
        end.view = view;
        end.url = url;
        end.number = number;
        all.add (end);
        return end;
    }

    public FrameEnd? find (Extension x, WebKit.WebView view, string? key) {
        for (int i = 0; i < all.length; i++) if (all[i].key == key && all[i].ext == x && all[i].view == view) return all[i];
        return null;
    }

    /// Those in a page: all, or the ones at one place.
    public GenericArray<FrameEnd> at (Extension x, WebKit.WebView view, int number = -1) {
        var list = new GenericArray<FrameEnd> ();
        for (int i = 0; i < all.length; i++) if (all[i].ext == x && all[i].view == view && (number < 0 || all[i].number == number)) list.add (all[i]);
        return list;
    }

    /// What's there for it, once there is something. "null" when it's to come in afresh.
    public async string next (Extension x, WebKit.WebView view, string? key) throws Error {
        var end = find (x, view, key);
        if (end == null) return "null";
        if (end.resume != null) throw new IOError.BUSY ("Already waiting");
        if (end.late != 0) { Source.remove (end.late); end.late = 0; }
        if (end.waiting.length == 0) {
            end.resume = next.callback;
            yield;
        }
        if (end.gone) return "null";
        var list = new StringBuilder ("[");
        while (end.waiting.length > 0) list.append (list.len > 1 ? "," : "").append (end.waiting.pop_head ());
        end.late = Timeout.add (PATIENCE, () => { end.late = 0; drop (end); return Source.REMOVE; });
        return list.append ("]").str;
    }

    public void send (FrameEnd end, Json.Object what) {
        if (end.gone) return;
        if (end.waiting.length >= MOST_WAITING) { drop (end); return; }
        end.waiting.push_tail (object_text (what));
        wake (end);
    }

    private static void wake (FrameEnd end) { if (end.resume != null) Idle.add ((owned) end.resume); }

    private void drop (FrameEnd end) {
        if (end.gone) return;
        end.gone = true;
        if (end.late != 0) { Source.remove (end.late); end.late = 0; }
        all.remove (end);
        wake (end);
        left (end);
    }

    /// `view` is closed, or at another page; or only one extension's part in it is over.
    public void forget (WebKit.WebView view, Extension? only = null) {
        for (int i = all.length - 1; i >= 0; i--) if (i < all.length && all[i].view == view && (only == null || all[i].ext == only)) drop (all[i]);
    }
}

}

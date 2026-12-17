// SPDX-License-Identifier: GPL-3.0-or-later
// Which edge of the screen the taskbar runs along (Settings → Desktop & Taskbar → Taskbar position, the
// TaskbarPosition key): the bottom, as it always was, or the top, the left or the right. Kept free of GTK so the
// sums the shell and redstar-comp share (the room it keeps, where its menus open) are tested on their own.
namespace Session {

/// The setting's values, in the order Settings shows them (and TaskbarEdge's).
public const string[] TASKBAR_EDGES = { "bottom", "top", "left", "right" };

public enum TaskbarEdge {
    BOTTOM, TOP, LEFT, RIGHT;

    /// A TaskbarPosition value; anything else is the bottom.
    public static TaskbarEdge parse (string? name) {
        switch ((name ?? "").down ()) {
            case "top": return TOP;
            case "left": return LEFT;
            case "right": return RIGHT;
            default: return BOTTOM;
        }
    }

    public string to_name () { return TASKBAR_EDGES[(int) this]; }

    /// Down the side of the screen: the buttons in a column.
    public bool vertical () { return this == LEFT || this == RIGHT; }

    /// The room it keeps free of windows, `thickness` deep on its own edge, in the order redstar-comp's role
    /// line takes them (left, right, top, bottom).
    public void struts (int thickness, out int left, out int right, out int top, out int bottom) {
        left = this == LEFT ? thickness : 0;
        right = this == RIGHT ? thickness : 0;
        top = this == TOP ? thickness : 0;
        bottom = this == BOTTOM ? thickness : 0;
    }

    /// Start's free edges, which it is resized by: those facing away from the taskbar. A taskbar at the bottom
    /// leaves Start's top and right; at the top, its bottom and right; at the left, its bottom and right; at the
    /// right, its bottom and left.
    public bool start_grows_up () { return this == BOTTOM; }
    public bool start_grows_left () { return this == RIGHT; }
}

}

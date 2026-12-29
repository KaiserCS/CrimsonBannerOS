# Rooms in Crimson Online

A room is a window with sign-ins of its own. A work account, a personal account and a shop can each have one, and never meet. You can be
two people on the same site at once.

## Using them

- **Menu → Rooms → Make a Room…** asks for a name and a colour. The room's window has glass in that colour and its name on the bar.
- Pick a room from **Menu → Rooms** to open it. It comes back with the tabs it had, unless **Reopen Tabs at Start** is off.
  In rooms and ordinary windows, the first saved tab opens immediately. Other saved web pages load when you select
  them or choose **Reload** from their tab menu. Switching away from a page you've opened leaves it running.
- Right-click a link, or an empty part of a page, and choose **Open Link in a Room** or **Open Page in a Room**.
- **Change This Room…** and **Remove This Room…** are in the same menu, in the room's window. Removing one signs you out of everything in it.

Violet stays the private windows' colour. With high contrast the glass has no colour, and the name tells the rooms apart.

## What's kept apart, and what isn't

| Each room's own | The same everywhere |
|---|---|
| cookies and sign-ins | bookmarks, pins, history and the Library |
| what sites store, and their offline copies | saved passwords, passkeys and addresses |
| the cache | extensions and Cordon, with their settings |
| its open tabs | what sites may use (camera, place), and zoom |

- **It isn't a disguise.** A site sees the same computer and the same network address from every room, and can guess from that.
- Pages opened in a room are in the history. For no trace at all, use a private window.
- Links from other apps open in an ordinary window. So does the [dial](DIAL.md), which doesn't note the rooms' tabs.
- An extension that may read cookies gets only the ordinary windows'.
- A [download](DOWNLOADS.md) that's resumed goes on with the cookies of the room it was started in. If the room is gone, it goes without any.
- Clearing cookies or the cache in Settings clears the rooms' too.

## The code

| File | What |
|---|---|
| `src/room-model.vala` | the list of rooms, in `~/.local/share/redstaros/online-rooms.json` |
| `src/rooms.vala` | a WebKit session for each, its window, the menus, and making and removing them |

A room's folder is `~/.local/share/redstaros/online-rooms/<id>/`, with another for its cache, and only the person can open them. When a
room is removed WebKit clears what's in it at once, and the folders are deleted at the next start. They can't go sooner: deleting them while
WebKit is still closing its files can crash its network process, which every window shares.

`test/room-test.vala` checks the list. `test/run-selftest.sh` signs in twice on one site and checks that neither side sees the other.

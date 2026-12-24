# Saved passwords in Crimson Online

Crimson Online can save the passwords people sign in with, and put them in again. They're kept in the desktop's keyring,
[GNOME Keyring](https://gitlab.gnome.org/GNOME/gnome-keyring) on Crimson Banner OS, at the owner's decision of 23 December 2026.
Nothing is sent anywhere, and nothing is in a file of the browser's own.

**It still needs an independent security review.**

## Using them

- After signing in, a line over the page offers to save the password: **Save**, **Not Now** or **Never for This Site**. A different
  password for the same name is offered as a change.
- Next time, choosing the name or password box brings up a list of who's saved. Click one, or press **Down** and **Enter**. Nothing is
  put in before that.
- **Menu → Passwords** lists them all, to show, copy or remove, with the sites that aren't asked about. A copied password is
  marked so that the desktop's clipboard history leaves it out. It stays on the clipboard until something else is copied.
- **Menu → Settings → Offer to Save Passwords** turns the offers off. What's saved stays.
- A private window can use saved passwords, and never offers to save one.

## Opening the keyring

The keyring is encrypted with a password. With Crimson Banner OS's login screen that's the one a person signs in with, so it opens by
itself (`crimson-greeter-setup enable` adds two optional lines to `/etc/pam.d/greetd`, and `disable` takes them out).
On a computer set up before this, run `sudo crimson-greeter-setup enable` once more.

It asks for a password of its own when:

- the computer signs someone in by itself, as no password was typed;
- the sign-in password was changed: the keyring still has the old one;
- another login screen is used that doesn't open it.

## What it does and doesn't protect against

- A password goes back only to the very address it was saved for: the same name, port and encryption. `www.example.org` and
  `example.org` are two sites.
- The browser decides which site is there, not the page. The list is drawn by the browser, so a page can't cover it.
- The connection must be encrypted, with a good certificate. `localhost` is let off, for people writing sites. A form that would send
  the password without encryption isn't filled in.
- Boxes in a frame inside a page are left alone.
- Once put in, a password can be read by the page, and by an extension allowed on that site.
- While the keyring is open, **any program the person runs can ask it for passwords**. That's how the desktop's keyring works. It
  protects against someone who takes the disk or reads the files, not against a bad program in the person's own session.

## From another browser

**Bring In from Another Browser…**, in the menu, reads the files that other browsers write: bookmarks as HTML, and passwords as CSV
from Firefox, Chrome and those made from it, Safari, Bitwarden, KeePassXC and others with a column each for the address, the name and
the password. It never looks in another browser's own folders.
The Settings app's Crimson Online page can do that for bookmarks and history (`shell/session/browserimport.vala`), when the other
browser is on the same computer.

- It says how many there are, and brings in nothing until **Bring In** is pressed.
- One already saved for the same site and name stays as it is.
- One saved for a site without encryption is kept for the same name's encrypted address. Those for phone apps are left out.
- The file has every password in it for anyone to read, so it offers to delete it afterwards. It's really deleted, and doesn't go to the wastebasket.
- Bookmarks come in after the ones that were there. Their folders are left behind, because Crimson Online has none.

## Not there yet

| Missing | What it means |
|---|---|
| Taking passwords out, for another browser | the keyring's own app (Passwords and Keys, KeePassXC) can show them |
| Making up a strong password | a site's "new password" box is left alone |
| Sign-in boxes in a frame from another site | they have to be typed in |
| Sharing one between a site's several addresses | each saves its own |
| Sharing them between computers | they stay on this one |

The sign-in box a server itself puts up (HTTP authentication) is WebKitGTK's own. It isn't in this list.

## The code

| File | What |
|---|---|
| `data/passwords.js` | finds the boxes, in a script world the page can't reach |
| `src/password-model.vala` | what to offer, and the keyring, through [libsecret](https://gitlab.gnome.org/GNOME/libsecret) |
| `src/import-model.vala`, `src/import.vala` | read other browsers' files, and the window for them |
| `src/passwords.vala` | checks which site it is, and shows the offer, the list and the Passwords window |

## Testing

`test/password-test.vala` checks what's offered, and `test/import-test.vala` how files are read. `test/keyring.sh` runs it against a real GNOME Keyring, in a home and on a bus of its
own. `test/run-selftest.sh` signs in on pages of its own with a pretend keyring, so none of them touches the person's.

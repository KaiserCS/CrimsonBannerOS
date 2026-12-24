# Security keys and passkeys in Crimson Online

Crimson Online can register and sign in with a security key on USB (FIDO2), on sites that use the web's own standard for
it, [WebAuthn](https://www.w3.org/TR/webauthn-3/). WebKitGTK has none of this, so the browser does it itself, with
[libfido2](https://github.com/Yubico/libfido2) talking to the key.

The automatic tests use a pretend key. The owner tried a YubiKey with Google on 23 December 2026, and it worked. **Other makes still need
trying, and it needs an independent security review.**

## Using one

When a site asks, a window names the site and says what to do: plug the key in, type its PIN, touch it. Nothing is sent
until the key is touched. With several keys plugged in, touch the one to use. If a site needs a PIN and the key has none,
one can be set there. Cancel, or leaving the page, stops it.

The PIN goes to the key only. A key counts wrong tries, and locks for good after the last (usually eight).

## Passkeys on this computer

A site that asks for a new passkey can have it **On This Computer** instead of on a security key. Signing in, the window lists the
ones here that would do. They're in the desktop's keyring, as [saved passwords](PASSWORDS.md) are, and **Menu → Passwords** removes them.

- Before one is made or used, polkit asks for the person's own sign-in password, unless the site says that it needn't. Only then is the
  site told that the person was checked.
- They stay on this computer, and there's no copy anywhere else. Keep another way to sign in: a second passkey on a security key, say.
- What protects them is the keyring, so **any program the person runs can read them while it's open**. A security key gives its secret to
  nobody, and is the better choice for what matters most.
- Without a keyring, only security keys are offered.

This has been tried with pages of our own and a real keyring, and **still needs trying with real sites on an installed system**.

## What a site can and can't do

- The browser decides which site is asking, from the page that's really in the tab. A page can ask only for keys of its
  own name, or of a wider one it's part of (`login.example.org` for `example.org`, never for `org`).
- The connection must be encrypted, with a good certificate. `localhost` is let off, for people writing sites.
- Only the page in front can ask, once at a time. Turned down three times in a row, it can't ask again until it's reloaded.
- It isn't told which model of key it is, or why it failed. The exceptions are the standard's own: the key is
  registered already, or can't do what the site needs. Those are told only once the person closes the window.
- For a security key, the browser keeps nothing. A site may ask the key to keep the account's name. A key does so even from a private
  window, which the prompt says there.

## Not there yet

| Missing | What it means |
|---|---|
| Passkeys on a phone | those can't be used here |
| Offering passkeys in a sign-in box (conditional mediation) | the site's own button for them has to be pressed |
| Moving passkeys to another computer | each has its own |
| Requests from a frame inside a page | a sign-in box embedded from another site can't use a key |
| Proof of the key's maker (attestation) | a workplace that accepts only certain models will refuse |
| Several sites sharing one name's keys (related origins) | each has to register the key itself |
| Keys registered by the older U2F method | they have to be registered again |
| Changing the PIN, or listing what a key holds | `fido2-token`, which comes with libfido2, does both |

## The code

| File | What |
|---|---|
| `data/passkeys.js` | `navigator.credentials` as a page sees it. It runs in the page, so it's trusted with nothing |
| `data/passkeys-door.js` | carries requests to the browser from a script world the page can't reach |
| `src/passkey-model.vala` | reads a request, and decides which site may ask for what |
| `src/passkeys.vala` | checks who's asking, and shows the prompt |
| `src/passkey-safe.vala`, `src/softkey.c` | passkeys on this computer: the keyring, polkit, and the signing, through OpenSSL |
| `src/seckey.c` | talks to the key on a thread of its own |

## Testing

`test/fake-key.c` is a pretend key that speaks a real one's language and makes real signatures. It's linked into the
tests and into `build/redstar-online-fake-key`, which is the same browser and is never installed. `redstar-online` has
nothing in it to switch on. `test/run-selftest.sh` runs the first, with a page that checks signatures as a site's server would.

To see the prompts without a key (it's touched for you after four seconds):

```sh
REDSTAR_FAKE_KEY=2580 build/redstar-online-fake-key http://localhost:8000/    # its PIN; leave it empty for none
```

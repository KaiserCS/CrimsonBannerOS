# Messenger security and privacy

**Protect the computer and its backups.** Messenger encrypts messages for their
recipient. Anyone with access to your account can read local conversations and
copy your identity keys. Use disk encryption, lock the session when away and
keep backups encrypted. Unread messages can show the sender's name and up to
140 characters in a desktop notification. Closing the window leaves Messenger
running in the background.

## Before trusting a contact

Compare all four groups of the displayed key fingerprint with the person in
person or over a separate trusted channel. It shows the first 64 bits of the
SHA-256 digest of their signing public key. Repeat the check for a replacement
identity. A signed invite shows that the key holder signed the card. Anyone
can choose a display name, and a first message carrying a valid card can add a
new contact. Network membership alone does not establish identity.

Invites contain public keys, the network address, port and designated offline
holders. Share them deliberately. The committee's directory circulates between
its members. Messenger sends it only to a computer at the address of somebody
it lists, or at the address in a newer card of theirs. That address belongs to
the computer, so other accounts on a member's computer can ask for it too.
Anyone who isn't listed needs the file from a member. Messenger checks incoming directory signatures using gpgv and the project
keyring and compares issue dates with the local copy. The signature protects
integrity. Anyone who obtains the file can read it.

## What travels over the network

- Messenger uses Yggdrasil for connectivity. Traffic may cross volunteer peers.
  Network observers can learn timing and traffic volume. Messenger makes no
  anonymity guarantee.
- The sender signs the message ID, sender, recipient, time, kind and text with
  Ed25519. Each message uses a fresh X25519 sender key and the recipient's
  long-lived encryption key. A domain-separated SHA-256 digest derives the
  ChaCha20-Poly1305 key. The envelope authenticates its ID and recipient.
  The reader checks the authentication tag, recipient, ID and signature.
- A holder sees the recipient's public signing key, message ID, ephemeral
  public key, nonce, encrypted payload length and arrival time. The holder
  can delay, discard or retain a copy. A later compromise of the recipient's
  private encryption key can expose recorded messages. There is **no forward
  secrecy** against that compromise.
- With holding enabled, a device queues messages for its contacts, up to 500
  per contact. It drops the oldest when full and periodically removes messages
  over 30 days old. Collection requests are signed for a particular holder
  with a clock tolerance under ten minutes. Keep the system clock accurate.
  The time check alone does not guarantee single use.
- Delivery states reflect peer responses. They cannot prove durable storage or
  that a person read the message. Duplicate detection relies on message IDs in
  retained conversation history. Deleting history can remove that protection.

## Local storage and lost devices

Messenger stores data in `$XDG_DATA_HOME/redstaros/messenger`, normally
`~/.local/share/redstaros/messenger`. It requests mode 0700 on the directory
and 0600 on saved files. Identity keys in `identity.json` are encoded, and
chat text is stored in plaintext. Contacts, directory information and delivery
state are also local. Outbox and held envelopes remain encrypted.

If a device or backup is compromised, warn contacts over another trusted
channel, replace the identity on a trusted device, verify the new fingerprint
and ask the committee to update its directory. Replacing a key cannot erase
old copies. Never attach the Messenger data folder to a bug report.

## Evidence and independent review

The [model](utilities/src/messengermodel.vala) covers cards, envelopes and
storage. The [client](utilities/src/messenger.vala) handles peer exchanges,
directory verification, notifications and acknowledgements. Run the
[tests](utilities/test/unit.vala) with a disposable local build from the
repository root.

```sh
meson setup build-messenger utilities -Dapp=false
meson compile -C build-messenger utilities-unit
build-messenger/utilities-unit -p /messenger
```

These local tests exercise signature and envelope checks, storage permissions,
holding and expiry. They do not establish the security of a live deployment.
No independent review is recorded here.

An independent reviewer should record the commit, scope, date and limitations.
Review identity changes and directory trust, cryptographic encoding and key
lifetime, replay handling, holder acknowledgements, metadata disclosure and
local storage. Use disposable identities and synthetic messages. Follow the
[private reporting policy](SECURITY.md) for findings. Publish only a
non-sensitive summary and the status of follow-up work.

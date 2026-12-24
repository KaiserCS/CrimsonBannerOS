# Signing key recovery and rotation

The signing custodian performs these operations locally. The current primary
fingerprint is `8BCEA98FE6BB214480D13B7B566DCBDB8C5187D4`. Compare it with
an independently recorded copy before proceeding. The lost primary ending
in `98BEECA0` remains retired. A backup made today cannot revoke that key.

## Make and verify two offline copies

Use a trusted offline Linux machine with the complete primary and a reviewed
checkout. Use encrypted swap or disable swap for the drill. Use private
removable media with owner-only permissions. Confirm the mount before writing
so a disconnected drive cannot leave the backup on the system disk.

```bash
key=8BCEA98FE6BB214480D13B7B566DCBDB8C5187D4
gpg --list-secret-keys --with-subkey-fingerprint "$key"
mountpoint /media/offline
```

Stop if the mount check fails or the primary is a stub (`sec#`). GnuPG normally
creates `openpgp-revocs.d/FINGERPRINT.rev` in its home. If missing and the
primary is accessible, create the certificate offline before backing up.

```bash
umask 077
revdir="$(gpgconf --list-dirs homedir)/openpgp-revocs.d"
mkdir -p "$revdir"
gpg --armor --output "$revdir/$key.rev" --gen-revoke "$key"
```

Generating the certificate does not revoke the primary. Importing it does.
Anyone holding the certificate can cause a revocation. Protect it accordingly.

```bash
dir="/media/offline/crimson-$(date -u +%Y%m%d-%H%M%S)"
tools/signing-key.sh backup "$dir"
tools/signing-key.sh verify "$dir"
```

The helper refuses existing directories and backups in the checkout. It
encrypts the secret export and revocation certificate separately with AES256.
Use strong passphrases through pinentry. Keep those and the key passphrase
recoverable separately from the drives. Never put them in a command, log,
repository or CI secret. If either step fails, keep the last verified copy.

Verification decrypts into an isolated RAM keyring, checks the primary, signs
and verifies a probe, and tests revocation **only in that disposable keyring**.
Repeat on a second drive. Record the date, fingerprint, media IDs and result
offline. Disconnect and store separately. Repeat after every key change and
rehearse recovery quarterly.

## Restore after loss of a machine

If theft or compromise is possible, follow the incident procedure below.
Otherwise, verify the backup first, then restore on an offline replacement
with a fresh GnuPG home. Import only the secret export.

```bash
set -o pipefail
gpg --decrypt "$dir/secret.asc.gpg" | gpg --import
gpg --list-secret-keys --with-subkey-fingerprint "$key"
```

Check the primary and subkeys against the offline record. To retain the
unused revocation certificate, decrypt the second file to the protected
`$revdir/$key.rev` path on this machine. Keep it out of the active keyring.

## Rotate a signing subkey

1. Verify the existing backups. On the offline primary machine create an
   expiring signing subkey. Record its complete fingerprint and schedule
   replacement before expiry.

   ```bash
   gpg --quick-add-key "$key" ed25519 sign 1y
   gpg --list-secret-keys --with-subkey-fingerprint "$key"
   gpg --output /media/offline/crimson-public.gpg --export "$key"
   ```

2. Make new verified backups. Set `sub` to the new subkey fingerprint.
   Use separate encrypted transfer media to move only that signing subkey
   to a fresh release keyring. Never attach the primary backup to the online
   signing machine.

   ```bash
   set -o pipefail
   gpg --export-secret-subkeys "${sub}!" | gpg --symmetric --cipher-algo AES256 -o /media/transfer/signer.gpg
   ```

   On the release machine import the public certificate and then decrypt
   `signer.gpg` into `gpg --import`. Verify that the primary shows `sec#`
   and the intended signing subkey is usable. If a full primary was previously
   online, retire the old signing environment after validating the new setup.
   Moving keys offline cannot undo a past compromise.

3. **Distribute trust before switching signers.** Ship the refresh hook first.
   Commit only the full updated public certificate as `software/crimson-banner.gpg`.
   Import that public certificate on the old signer as well. Use the still
   trusted signer for a transition release, including the package databases.
   Check that publishing preserves the full certificate. On an older installed
   machine apply this release and verify the new subkey with
   `sudo pacman-key --finger "$key"` and
   `sudo gpg --homedir /etc/pacman.d/gnupg --list-keys --with-subkey-fingerprint "$key"`.
   Verify a test signature with the updated certificate before switching.
4. Use the new isolated release keyring with `REDSTAR_REPO_KEY="$key"`.
   Confirm the actual signing subkey in GnuPG's `VALIDSIG` output. Test the
   testing channel before stable. Re-sign the app catalogue, app repository
   and Messenger directory too. A new primary needs a separate trust decision.
5. Machines that missed the transition may fail to sync. Obtain the full
   certificate from independently verified media. Inspect it with
   `gpg --show-keys --with-subkey-fingerprint crimson-public.gpg`. Require
   exactly the expected primary and the new subkey. For an already trusted
   primary run `sudo pacman-key --add crimson-public.gpg`, then
   `sudo pacman -Syu`. Never disable signature checks.

## Suspected compromise

Stop publishing, isolate the affected machine and preserve incident records.
Use a trusted offline copy. For a compromised **subkey**, use
`gpg --edit-key "$key"`, select only the affected subkey with `key N`,
verify the selection, run `revkey`, then `save`. Export the revised public
certificate, distribute it independently, and rotate the signer. Rebuild
affected packages from verified sources. Do not use the suspect signer for
the transition.

For a compromised **primary**, retire it permanently. Only after deciding
to revoke, decrypt the verified revocation file offline, remove the protective
colon before the BEGIN line if present, and import the certificate into an
isolated copy of the old public keyring. Verify revoked status. Publish the
revoked public key and an independently authenticated replacement fingerprint
and recovery advisory. Remove old trust across pacman, Software and Messenger.
Re-establish the new primary manually using trusted media. Audit installed
systems before resuming updates. A new signature cannot repair a compromised
installation.

## Release tags

Use a trusted checkout of main with an up-to-date public certificate. Run
`tools/release.sh` with the signing key available locally. The helper first
signs a probe. It checks both that signature and the completed tag against
the pinned project primary in an isolated keyring. The signing subkey must
already be in the public certificate. An unrelated `REDSTAR_REPO_KEY` fails.

To verify a release yourself, run `tools/verify-release.sh vYY.MM.N` from
a trusted checkout with the tags fetched. It prints the signed commit ID.
Add `HEAD` as the second argument to require that exact checkout. If final
signing fails after the release commit, inspect the commit, fix the signing
environment, and sign the intended commit before pushing anything.

For tag builds the ISO workflow reads its verifier and certificate from
main, builds the verified commit and checks the remote tag object again
before publishing. Manual branch builds can publish only to iso-testing.
Stable OS package publication requires the same verified tag on origin.

Protect main and restrict creation, modification and deletion of v* tags to
release custodians in GitHub rulesets. GitHub selects workflow definitions
from the triggering ref, so the checks in this checkout cannot enforce those
server-side permissions or change workflows on historical tags. Tag
verification authenticates the source commit. ISO signatures are separate.

## Installer ISO signatures

**Not part of a release.** On 23 Dec 2026 the owner decided that signing the ISO on top of the signed
release tag, the signed packages and the published checksum is redundant. No published image has had a
signature. The checksum shares a host with the image, so it can't reveal a replaced one. The procedure
below still works, if images are to be signed later.

Use a trusted checkout with the signed tag and current public certificate
on both machines. Wait for the tag build and installer tests to pass.
Confirm the workflow commit matches `tools/verify-release.sh "$tag"` and
compare the image digest with the digest in that run’s job summary before authorizing it.
A signed source tag and a checksum downloaded alongside the image cannot
prove which source produced a binary. Never sign a testing build.

Transfer the reviewed ISO and its matching `.iso.sha256` to the offline
signing machine. Reassemble split images first using trusted tools. Replace
the example version with the new signed release number on both machines.

```bash
tag=vYY.MM.N
iso="out/crimson-banner-${tag#v}-x86_64.iso"
tools/iso-signature.sh sign "$tag" "$iso"
```

The helper checks the signed tag, filename and local SHA-256, then makes
and verifies a binary detached signature. To select a particular signing
subkey, set `REDSTAR_REPO_KEY` to its full fingerprint followed by `!`.
The public certificate must already include it. Repeat for each edition.

Return only the new `.iso.sig` to the online machine alongside its original
ISO. With GitHub CLI authenticated and the same variables set, run

```bash
tools/iso-signature.sh publish "$tag" "$iso"
```

This checks the signature, remote tag object and published checksum before
uploading the signature without overwriting an existing asset. Download the
published files into a clean directory and run
`tools/iso-signature.sh verify` on the image. Record the tag, workflow run,
digest and verification result. Use a new version for a replacement image.
Keep the private key offline and out of GitHub Actions.

## Stable package publication

Before uploading stable packages, tools/publish-os.sh checks the signed
remote tag and runs tools/release-gate.py with the repository, tag and commit.
Use an authenticated GitHub CLI with Actions read access. The latest Check
and Installer ISOs runs for that tag and commit must succeed, including the
signed upgrade and both recovery steps. Missing or skipped steps block
publication. Inspect the failed run and rerun the relevant checks on the
same tag if needed. A main-branch rehearsal cannot qualify a release tag.

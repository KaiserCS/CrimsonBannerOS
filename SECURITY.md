# Crimson Banner OS security policy

## Report a vulnerability privately

**Keep security details out of public issues, pull requests and discussions.**
Sign in to GitHub and open [Report a vulnerability](https://github.com/KaiserCS/CrimsonBannerOS/security/advisories/new).
Check that GitHub offers a private report for `KaiserCS/CrimsonBannerOS`
before entering any details.

If the form is unavailable, open a [blank issue](https://github.com/KaiserCS/CrimsonBannerOS/issues/new)
with only the title **Please enable private vulnerability reporting**.
Leave the body empty. Wait for a private channel before sharing details,
including the affected component. A public issue is visible to everyone.

In the private report, include what you know.

- Describe the impact, who could be affected and any access required.
  Flag suspected active exploitation, signing key exposure or tampered
  downloads at the top.
- Identify the affected package and version, ISO filename or commit.
  On an installed system, use `pacman -Q crimson-banner` and
  `crimson-repo channel`. Include the relevant package version if different.
- Describe what you observed, what you expected and how to reproduce it
  safely on a system you control. A working exploit is unnecessary.
- For a suspected release problem, include the download URL, date,
  observed SHA-256 and verification error. Stop using the suspect file.
- Remove passwords, tokens, private keys, personal information and
  unrelated logs. Never upload a signing key backup.

Reports about the installer, desktop, login, compositor, apps, packaging,
updates and release infrastructure are welcome. For an issue confined to
an upstream dependency, use that project's private reporting process.
If unsure where the problem originates, report it here privately.

## Security updates

Crimson Banner OS follows Arch's rolling updates. Security fixes target
the current packages on the **releases** channel. Older release snapshots
have no separate backport stream. Testing builds and `main` are development
versions. Reports about them are welcome.

- On an ISO installation, use **Settings → Software Updates** or run
  `sudo pacman -Syu` for a full upgrade. Keep signature checks enabled.
  Restart affected services or reboot as directed by the advisory.
- For local builds, follow the [update instructions](README.md#updates)
  to rebuild from updated sources. Run `crimson-repo status` to identify
  your setup. Changing channels can leave a newer testing package installed.
- For fresh installs, use a current image and [verify its signature](README.md#verify-an-installer-iso)
  before writing it to USB. For a suspected signing key compromise,
  pause updates from the affected source and independently confirm the
  replacement fingerprint before trusting it.

Review [published security advisories](https://github.com/KaiserCS/CrimsonBannerOS/security/advisories)
for affected versions, mitigations and fixed versions.

## Coordinated disclosure

Keep the report private while maintainers assess the impact and agree on
a disclosure date with the reporter and any affected upstream projects.
Response and release times depend on severity and maintainer availability.

Maintainers should use this checklist for each security release.

- [ ] Acknowledge the report privately, establish affected versions and
      prioritize active exploitation and risks to the update chain.
- [ ] Agree on credit and a disclosure plan. Keep sensitive patches, logs
      and regression tests out of public branches and CI until disclosure.
- [ ] Test the fix and upgrade path. For a suspected key compromise, follow
      the [signing recovery instructions](SIGNING.md) before publishing.
- [ ] Coordinate the signed release and advisory. Identify affected and
      fixed package versions, mitigations, restart steps and any installer
      images that users should discard. If a fix is delayed and users
      need immediate protection, publish safe mitigation guidance early.
- [ ] Verify published downloads and signatures, confirm the fix reaches
      the releases channel and notify the reporter privately.

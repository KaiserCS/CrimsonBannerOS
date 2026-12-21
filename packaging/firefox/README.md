# Firefox theme

Crimson Banner OS's look for Firefox, as a Firefox static theme (`theme/`), and the
policies that make it Firefox's theme on the system. Firefox isn't on the ISO: people
get it from Software (Arch's package or Flathub's), and the theme is waiting for it.

| File | What it is |
|---|---|
| `theme/manifest.json` | the theme: `theme` for a light system, `dark_theme` for a dark one |
| `theme/sheen-*.svg` | the smoked-glass sheen along the top of the tab strip, as on the taskbar |
| `build-xpi.py` | makes the add-on file (`crimson-banner-theme-VERSION.xpi`) |
| `from-pack.py` | makes an unsigned theme from a [theme pack](../../crimson-gtk/THEME-PACKS.md#firefox), its tab strip in the pack's glass tint |
| `policies.json` | installed as `/usr/lib/firefox/distribution/policies.json`, read by Arch's Firefox |
| `policies-flatpak.json` | installed in the `org.mozilla.firefox.systemconfig` Flatpak extension folder, read by Flathub's Firefox as `/app/etc/firefox` |
| `test.sh` | the checks, run by `./check.sh` (packaging) |
| `signed/` | the signed add-on, when the custodian has made one (see [Signing](#signing)) |

`crimson-banner-shell` installs the add-on in `/usr/share/crimson-banner/firefox/`
and a copy in the Flatpak folder, which the sandbox can read.

## How it looks

The colours are DESIGN.md's tokens (`crimson-gtk/data/dark.css` and `light.css`):

- **Dark:** the tab strip is the key's graphite `#0C0C0E` with the taskbar's sheen and white 22% top edge;
  the selected tab and toolbar are the backdrop's `#1C1C1F`; the address field is sunk (black 30%); menus
  are `#1C1C20` with a white 15% edge.
- **Light:** the tab strip is `#E8E8EC` with a white sheen; tab and toolbar `#F6F6F8`; the address field and
  menus white with the light theme's hairlines.

Firefox chooses between the two by the system's colour scheme, which Settings → Appearance sets
(`shell/session/lookandfeel.vala` writes GTK's settings and the `color-scheme` key the portal reads).

**The accent is the system's.** With a theme installed, Firefox stops using the system's accent for its own
pieces and draws them in its own blue (`browser-colors.css` forces blue focus and link colours for themes). So the
theme names the accent keys (the selected tab's line, the loading dots, attention icons, the address field's focus
edge, the highlighted row in the address bar's list, selected text and the sidebar's highlight) as the CSS system
colours `AccentColor` and `AccentColorText`. Firefox resolves them to the system's accent when it applies the theme,
and that is the accent chosen in Settings (GTK's selection colour, which `crimson-gtk` sets, and GNOME's
`accent-color`, which `lookandfeel.vala` sets). Someone who picks Blue still gets blue, and the theme never writes
"crimson" over their choice. `test.sh` fails if one of those keys is missing or names a fixed colour. A new accent
reaches Firefox when it next applies the theme (at its next start).

Text meets WCAG AA on what it sits on, in both schemes; `test.sh` measures every pair, in this theme and in the
themes `from-pack.py` makes from each shipped theme pack.

**Theme packs** set the accent, which reaches Firefox as above. The shipped theme can't take a pack's glass tint,
because release Firefox installs only signed add-ons. `from-pack.py PACK OUT.xpi` makes an unsigned copy with the
tab strip tinted for the pack's author to sign or for Firefox ESR, Developer Edition and Nightly
([THEME-PACKS.md](../../crimson-gtk/THEME-PACKS.md#firefox)).

## How it is installed

The policy uses `ExtensionSettings` with `normal_installed`: Firefox installs the theme on its next start
and makes it the active theme. People can switch to another theme in Firefox's Add-ons and Themes page,
and it stays switched; they can't remove the add-on itself while the policy is there.

Because a policy is set, Firefox says "Your browser is being managed by your organization" in its menu and
settings. `about:policies` shows that the only policy is this theme.

Ours sits in Firefox's distribution folder, not in `/etc`, so it never collides with an administrator's
own: Firefox reads `/etc/firefox/policies/policies.json` in its place when there is one (whole files,
not merged), and an administrator who wants the theme too adds its `ExtensionSettings` entry there.
Deleting ours is undone by the next update; to turn the theme off for everyone, put an
`/etc/firefox/policies/policies.json` (`{"policies": {}}` is enough).

Firefox installs the add-on again only when the file name in the policy changes, so a new version of the
theme gets a new name: raise `version` in `manifest.json`, the file names in both policies and
`_fxtheme` in `packaging/arch/PKGBUILD` together (`test.sh` checks they agree).

## Signing

Release Firefox installs only add-ons signed by Mozilla, themes included
([Mozilla's page](https://support.mozilla.org/kb/add-on-signing-in-firefox)). Version 1.1 is signed
and the package carries it. When `theme/` changes after signing, the package falls back to an unsigned
build until the new version is signed: release Firefox refuses it (the Browser Console says why) and keeps
its own theme, which already follows the system's GTK colours through `crimson-gtk/data/base-gtk3.css`.
Firefox ESR, Developer Edition and Nightly install it unsigned when
`xpinstall.signatures.required` is `false`.

Signing is the custodian's to do ([SIGNING.md](../../SIGNING.md)). It uses the project's account on
addons.mozilla.org, as an unlisted add-on, so nothing is published in Mozilla's catalogue:

```bash
cd packaging/firefox/theme
web-ext sign --channel=unlisted --api-key="$AMO_JWT_ISSUER" --api-secret="$AMO_JWT_SECRET"
cp web-ext-artifacts/*.xpi ../signed/crimson-banner-theme.xpi
```

Keep the API key out of the repository and logs. Commit the signed file. `build-xpi.py` uses it only
while it holds exactly the files in `theme/` (Mozilla adds its signature under `META-INF/`), so a theme
changed since signing falls back to the unsigned build with a warning, rather than shipping stale colours.
Each signing needs a version Mozilla hasn't signed before. The add-on's id,
`firefox-theme@crimson-banner-os`, is fixed once it is first signed.

## Checking it

```bash
packaging/firefox/test.sh
npx web-ext lint -s packaging/firefox/theme     # Mozilla's own validator; needs Node and the network once
```

Version 1.0 was signed on 18 Dec 2026 (`signed/crimson-banner-theme.xpi`, by Mozilla's AMO Production
Signing Service for `firefox-theme@crimson-banner-os`) and seen applied in release Firefox. Version 1.0 named no accent keys and so
showed Firefox's blue (the address bar's highlighted row). Version 1.1 names them as `AccentColor` and was
signed on 19 Dec 2026 (`signed/crimson-banner-theme.xpi`). Not yet checked in release Firefox: the accent keys
with the default and a non-default accent.

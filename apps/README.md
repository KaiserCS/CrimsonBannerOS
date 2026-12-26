# Crimson Banner OS apps

Programs published to the Crimson Banner tab of Software. So far: [Planner](planner/README.md), [People's Archive](archive/README.md), [Atlas](atlas/README.md), [News](news/README.md), [Council](council/README.md), [Resources](resources/README.md), [Models](models/README.md), [Weather](weather/README.md), [Quizzes](quizzes/README.md), [Lessons](lessons/README.md), [Whiteboard](whiteboard/README.md), [Folio](folio/README.md), [Site Builder](sitebuilder/README.md), [Encyclopedia](encyclopedia/README.md), [Daily Quotes](quotes/README.md) and [Theater Mode](theater/README.md). They don't belong in every install (large or specialised
tools), so they're installed on demand. Each app is a folder here; `tools/publish-app.sh` builds it, signs it and
publishes it, without an OS release.

Models' model weights are separate, optional downloads, made from the app, never
part of its package.

```
apps/planner/
  app.json        what Software shows (below)
  checks.sh       how it's checked (below)
  PKGBUILD        builds the pacman package (optional: or an AppImage)
  icon.png        its icon (PNG, 128×128 or larger)
  screenshot-1.png …
```

`app.json`:

```json
{
  "id": "planner",
  "name": "Planner",
  "summary": "Economic computation for central planning",
  "description": "Several paragraphs. Blank lines separate them.",
  "license": "GPL-3.0-or-later",
  "developer": "Crimson Banner OS",
  "homepage": "https://github.com/KaiserCS/CrimsonBannerOS",
  "categories": ["Science", "Office"],
  "icon": "icon.png",
  "screenshots": ["screenshot-1.png"],
  "package": "crimson-planner",
  "appimage": "build/Planner-x86_64.AppImage"
}
```

- `id`: lower case letters, digits and `-`; it names the app's files on the release page.
- The app's `.desktop` file is named after its package, `crimson-NAME.desktop` (or carries `X-CrimsonBanner-App=true`):
  the Start menu then lists it with the shell's own apps, in the category its `Categories` suggest, rather than under
  Linux Apps. `Economy` or `Finance` puts it in Economics; `Maps` in Online; `Education`, `Science` or
  `Literature` in Education. These come before `Office`, so `Office;Economy;` is listed under Economics.
- A change to an app's files needs a new `pkgver`, or installed systems
  won't get it.
- `license`: an SPDX licence; it must be free software, or Software won't show the app.
- `package`: the pacman package the PKGBUILD makes (default: the id). On Arch, Software installs it from the
  `[crimson-banner-apps]` repository, so it updates with the system.
- `appimage`: an AppImage to offer as well, or instead (a path in the app's folder). It's how people on other
  systems get it.
- The version is the PKGBUILD's `pkgver` (or `"version"` in app.json for an AppImage-only app).

## Its checks

`app.json` and `checks.sh` are an app's record. `./check.sh`, `tools/ci-part.sh` and GitHub's checks find the app by them,
so it isn't named in those scripts. `checks.sh` is Bash that they read:

| In it | What it says |
| --- | --- |
| `CHECKS` | the kinds of check `check_app` has, of `unit`, `ui` and `screenshot` |
| `ALSO` | what the app is built from beside its own folder and `crimson-gtk/`, as a regular expression. A change there checks the app too |
| `PACMAN` | the Arch packages that only this app needs in CI |
| `check_app` | the local checks, with `requires`, `build_and_test`, `with_comp`, `check` and `shot` from [check.sh](../check.sh) |
| `ci_part` | what CI builds, tests and draws, with `model` and `draw` from [tools/ci-part.sh](../tools/ci-part.sh) |
| `check_package` | what the installed package has to show, beyond its program, menu entry and icon, which [every app's](../.github/scripts/apps-install.sh) is checked for |
| `check_removed` | what has to be left once the package is removed |

`CHECKS`, `check_app` and `ci_part` are needed. [Daily Quotes'](quotes/checks.sh) is a short one to start from.

`tools/test-apps.py` checks that `app.json` agrees with the `PKGBUILD`, the menu entry and the pictures, and that the app is
in the lists that people read. A new app's first run says what is missing
([the whole list](../DEVELOPMENT.md#adding-an-optional-app)).

## Publishing

On the machine with the project's signing key (`./install-arch.sh` or `tools/repo.sh key` made it), signed in to
GitHub (`gh auth login`):

```bash
tools/publish-app.sh apps/planner     # one app (all of them: no argument)
tools/publish-app.sh --local          # everything, into /srv/crimson-banner-apps only (nothing uploaded)
```

On CachyOS, install `devtools` first ([why](../DEVELOPMENT.md#versions)).

It builds the package, signs it and adds it to the `[crimson-banner-apps]` repository. It writes the catalogue
(`catalog.json`, with every app's details and each download's checksum) and signs that too. Then it uploads the lot
to two GitHub releases that are kept up to date in place:

- `apps`: the catalogue, its signature, icons, screenshots and AppImages;
- `apps-x86_64`: the pacman repository.

Neither is ever marked as the latest OS release. Software checks the catalogue's signature against the project's
key, which is shipped with the shell (`software/crimson-banner.gpg`), before it shows anything. Your private key
stays on your computer.

The first time, the script writes `software/crimson-banner.gpg`, the public half of your key: commit it, so the
next shell build checks the catalogue.

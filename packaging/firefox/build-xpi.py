#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Makes the Firefox theme's add-on file (an .xpi, a zip) from packaging/firefox/theme.

Usage: build-xpi.py OUT.xpi

Release Firefox installs only add-ons Mozilla has signed (packaging/firefox/README.md, "Signing"). When
signed/crimson-banner-theme.xpi is there and holds exactly the files in theme/, that signed file is copied;
otherwise the theme is zipped unsigned, the same bytes every time (sorted names, a fixed date), and a note says so.
"""
import io
import json
import pathlib
import sys
import zipfile

HERE = pathlib.Path(__file__).resolve().parent
THEME = HERE / "theme"
SIGNED = HERE / "signed" / "crimson-banner-theme.xpi"
DATE = (2026, 1, 1, 0, 0, 0)


def theme_files():
    return {p.relative_to(THEME).as_posix(): p.read_bytes() for p in sorted(THEME.rglob("*")) if p.is_file()}


def unsigned(files):
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for name in sorted(files):
            info = zipfile.ZipInfo(name, DATE)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o644 << 16
            z.writestr(info, files[name])
    return out.getvalue()


def signed_matches(files):
    """Whether the signed file is this theme: the same files, apart from the signature Mozilla adds (META-INF/)."""
    with zipfile.ZipFile(SIGNED) as z:
        inside = {n: z.read(n) for n in z.namelist() if not n.startswith("META-INF/") and not n.endswith("/")}
    if set(inside) != set(files):
        return False
    for name, data in files.items():
        if name == "manifest.json":
            # the signing service may rewrite the manifest's spacing, never its meaning
            if json.loads(inside[name]) != json.loads(data):
                return False
        elif inside[name] != data:
            return False
    return True


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    files = theme_files()
    if SIGNED.is_file() and signed_matches(files):
        data = SIGNED.read_bytes()
    else:
        if SIGNED.is_file():
            print("firefox theme: signed/crimson-banner-theme.xpi is for another version of theme/; ignoring it", file=sys.stderr)
        print("firefox theme: building it unsigned; release Firefox won't install it until it is signed (README.md, \"Signing\")", file=sys.stderr)
        data = unsigned(files)
    pathlib.Path(sys.argv[1]).write_bytes(data)


if __name__ == "__main__":
    main()

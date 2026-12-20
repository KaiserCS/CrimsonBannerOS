# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise the installer with an isolated home and real Xcursor data."""
import os
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile
import zipfile

root = Path(__file__).resolve().parents[2]
pointer = root / "icons/AeroGlass/cursors/default"


def run(archive, success):
    result = subprocess.run([sys.executable, "-I", root / "utilities/crimson-install-cursor", archive],
                            env=env, capture_output=True, text=True, timeout=10)
    assert (result.returncode == 0) == success, result.stderr


with tempfile.TemporaryDirectory() as tmp:
    home = Path(tmp)
    env = dict(os.environ, HOME=tmp, XDG_DATA_HOME=tmp, XDG_DATA_DIRS=tmp)
    icons = home / ".icons"
    archive = home / "test.tar.xz"
    with tarfile.open(archive, "w:xz") as tar:
        tar.add(pointer, "Example/cursors/default")
        tar.add(pointer.parent / "left_ptr", "Example/cursors/left_ptr")
    run(archive, True)
    run(archive, False)
    assert (icons / "Example/cursors/left_ptr").read_bytes() == pointer.read_bytes()
    archive = home / "test.zip"
    with zipfile.ZipFile(archive, "w") as z:
        z.write(pointer, "Other/cursors/left_ptr")
        z.writestr("Other/install.sh", "ignored")
    run(archive, True)
    assert (icons / "Other/cursors/default").read_bytes() == pointer.read_bytes()
    assert not (icons / "Other/install.sh").exists()
    for name, data in [("../cursors/default", pointer.read_bytes()),
                       ("Bad/cursors/default", b"Xcur"),
                       ("AeroGlass/cursors/default", pointer.read_bytes())]:
        with zipfile.ZipFile(archive, "w") as z:
            z.writestr(name, data)
        run(archive, False)
    with tarfile.open(archive, "w") as tar:
        tar.add(pointer, "Bad/cursors/default")
        link = tarfile.TarInfo("Bad/cursors/hand")
        link.type = tarfile.SYMTYPE
        link.linkname = "../../outside"
        tar.addfile(link)
    run(archive, False)
    assert sorted(p.name for p in icons.iterdir()) == ["Example", "Other"]

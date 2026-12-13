#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
import io
import runpy
import sys
import unittest
from types import SimpleNamespace
from unittest.mock import patch

space = runpy.run_path('packaging/crimson-update-space')
MIB = space['MIB']


def repo(**sizes):
    return SimpleNamespace(get_pkg={name: SimpleNamespace(isize=size)
                                   for name, size in sizes.items()}.get)


class Space(unittest.TestCase):
    def test_metadata(self):
        # First sync repo wins, unknown local targets fall back to pacman's own checks.
        count = space['installed_bytes'](['a', 'a', 'b', 'c', 'unknown'],
                                        [repo(a=90), repo(a=800, b=5)], repo(c=12))
        self.assertEqual(count, 107)

    def test_rounding_and_boundary(self):
        space['check']('/', MIB, MIB)
        with self.assertRaisesRegex(ValueError, 'Free at least 1 MiB on /usr'):
            space['check']('/usr', MIB - 1, MIB)

    def test_unprotected(self):
        with patch('pathlib.Path.exists', return_value=False), patch('pathlib.Path.is_file', return_value=False):
            space['main']()

    def test_snapshot_changes_free_space(self):
        handle = SimpleNamespace(register_syncdb=lambda name, flags: repo(kernel=100*MIB),
                                 get_localdb=lambda: repo())
        with patch.dict(sys.modules, pyalpm=SimpleNamespace(Handle=lambda *args: handle)), \
                patch('pathlib.Path.exists', return_value=True), \
                patch('subprocess.check_output', return_value='fixture\n'), \
                patch('os.statvfs') as stat:
            for available, expected in [([800, 800], None), ([500], '12 MiB on / '),
                                        ([800, 600], '12 MiB on /usr')]:
                stat.side_effect = [SimpleNamespace(f_bavail=n, f_frsize=MIB) for n in available]
                with patch('sys.stdin', io.StringIO('kernel\n')):
                    if expected:
                        with self.assertRaisesRegex(ValueError, expected):
                            space['main']()
                    else:
                        space['main']()


if __name__ == '__main__':
    unittest.main()

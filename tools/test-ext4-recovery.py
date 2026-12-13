#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check recovery decisions without mounting or writing any real system drive."""
import json
from pathlib import Path
import runpy
import subprocess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch


class Recovery(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.enabled = Path(tmp.name) / 'enabled'
        self.config = Path(tmp.name) / 'settings'
        self.settings = dict(backup_device_uuid='fixture', btrfs_mode='false',
                             exclude=['/var/lib/pacman/db.lck'])
        self.config.write_text(json.dumps(self.settings))
        self.snapshot = runpy.run_path('packaging/crimson-ext4-recovery')['snapshot']
        self.snapshot.__globals__.update(ENABLED=self.enabled, CONFIG=self.config)
        self.fs = self.enterContext(patch('subprocess.check_output', side_effect=lambda cmd, **kw: 'ext4' if cmd[0] == 'findmnt' else '/dev/test'))
        self.run = self.enterContext(patch('subprocess.run'))

    def test_disabled(self):
        self.snapshot('before-upgrade')
        self.fs.assert_not_called()
        self.run.assert_not_called()

    def test_success(self):
        self.snapshot('enable')
        self.assertEqual(self.enabled.read_text().strip(), 'fixture')
        self.snapshot('before-upgrade')
        self.assertEqual(self.run.call_count, 2)
        self.assertEqual(self.run.call_args.args[0], ['timeshift', '--scripted', '--create',
                         '--rsync', '--snapshot-device', '/dev/test', '--tags', 'O', '--comments', 'Before pacman upgrade'])
        self.assertTrue(self.run.call_args.kwargs['check'])

    def test_incompatible(self):
        for changes in [dict(btrfs_mode='true'), dict(exclude=[]), dict(backup_device_uuid='')]:
            self.config.write_text(json.dumps(self.settings | changes))
            with self.assertRaises(ValueError):
                self.snapshot('enable')
        self.fs.side_effect = ['btrfs']
        self.config.write_text(json.dumps(self.settings))
        with self.assertRaises(ValueError):
            self.snapshot('enable')
        self.run.assert_not_called()

    def test_changed_drive(self):
        self.enabled.write_text('original')
        with self.assertRaises(ValueError):
            self.snapshot('before-upgrade')
        self.run.assert_not_called()

    def test_missing_drive_or_failed_snapshot(self):
        for step in ('findfs', 'timeshift'):
            error = subprocess.CalledProcessError(1, step)
            self.fs.side_effect = ['ext4', error if step == 'findfs' else '/dev/test']
            self.run.side_effect = error
            with self.assertRaises(subprocess.CalledProcessError):
                self.snapshot('enable')
            self.assertFalse(self.enabled.exists())


if __name__ == '__main__':
    unittest.main()

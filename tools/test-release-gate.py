#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
import runpy
from pathlib import Path
import unittest

gate = runpy.run_path('tools/release-gate.py')
repo, ref, sha = 'owner/repo', 'v26.12.6', 'a' * 40


class Gate(unittest.TestCase):
    def setUp(self):
        self.responses = {}
        for i, (workflow, (job, steps)) in enumerate(gate['REQUIRED'].items()):
            run = dict(id=i, status='completed', conclusion='success', html_url='test', head_sha=sha,
                       head_branch=ref, event='push', head_repository={'full_name': repo})
            self.responses[f'workflows/{workflow}/runs'] = {'workflow_runs': [run]}
            self.responses[f'runs/{i}/jobs'] = {'jobs': [dict(name=job, conclusion='success',
                steps=[dict(name=name, conclusion='success') for name in steps])]}

    def verify(self):
        gate['check'](repo, ref, sha, lambda p: self.responses[p.split('/actions/')[1].split('?')[0]])

    def test_complete(self):
        self.verify()
        for workflow, (_, steps) in gate['REQUIRED'].items():
            text = Path('.github/workflows', workflow).read_text()
            for name in steps:
                self.assertIn('name: ' + name, text)

    def test_reject_unrelated_and_incomplete(self):
        for key, value in [('head_sha', 'b' * 40), ('head_branch', 'main'), ('event', 'pull_request'),
                           ('status', 'in_progress'), ('conclusion', 'failure')]:
            self.setUp()
            self.responses['workflows/check.yml/runs']['workflow_runs'][0][key] = value
            with self.assertRaises(ValueError):
                self.verify()

    def test_parallel_iso_requires_both_verified_jobs(self):
        jobs = self.responses['runs/1/jobs']['jobs']
        steps = jobs.pop()['steps']
        for step in steps:
            jobs.append(dict(name='Linux ISO / ' + step['name'].split()[1].lower(),
                             conclusion='success', steps=[
                                 dict(name='Verify the built image', conclusion='success'), step]))
        self.verify()
        for job in jobs:
            for step in job['steps']:
                step['conclusion'] = 'skipped'
                with self.assertRaises(ValueError):
                    self.verify()
                step['conclusion'] = 'success'
        jobs.pop()
        with self.assertRaises(ValueError):
            self.verify()

    def test_newer_failure_and_skipped_steps(self):
        runs = self.responses['workflows/iso.yml/runs']['workflow_runs']
        runs.append(dict(runs[0], id=22, conclusion='cancelled'))
        with self.assertRaises(ValueError):
            self.verify()
        runs.pop()
        self.responses['runs/1/jobs']['jobs'][0]['steps'][0]['conclusion'] = 'skipped'
        with self.assertRaises(ValueError):
            self.verify()


if __name__ == '__main__':
    unittest.main()

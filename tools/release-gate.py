#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Require completed Check and ISO evidence for the release being published."""
import json
import re
import subprocess
import sys

# Job identifiers are independent of punctuation in the human-readable steps.
ISO_RECOVERY = {
    'Linux ISO / btrfs': 'Install Btrfs by default, break login, boot a snapshot and restore the full root',
    'Linux ISO / ext4': 'Install ext4, upgrade the previous release, reboot, break login and restore with Timeshift',
}

REQUIRED = {
    'check.yml': ('Arch packages and our pacman repository', {
        'Upgrade the previous tagged release through the signed testing channel',
    }),
    'iso.yml': ('ISO (linux)', set(ISO_RECOVERY.values())),
}


def api(path):
    return json.loads(subprocess.check_output(['gh', 'api', path], text=True))


def check(repo, ref, commit, fetch=api):
    if not (re.fullmatch(r'[\w.-]+/[\w.-]+', repo) and
            re.fullmatch(r'v\d+\.\d+\.\d+|main', ref) and re.fullmatch('[a-f0-9]{40}', commit)):
        raise ValueError('invalid repository, release or commit')
    base = f'repos/{repo}/actions'
    for workflow, (job, steps) in REQUIRED.items():
        runs = fetch(f'{base}/workflows/{workflow}/runs?head_sha={commit}&per_page=100')['workflow_runs']
        runs = [r for r in runs if r['head_sha'] == commit and r['head_branch'] == ref
                and r['event'] in ('push', 'workflow_dispatch') and r['head_repository']['full_name'] == repo]
        if not runs:
            raise ValueError(f'no {workflow} run for {ref} at {commit}')
        run = max(runs, key=lambda r: r['id'])
        if run['status'] != 'completed' or run['conclusion'] != 'success':
            raise ValueError(f"{workflow} has not passed: {run['html_url']}")
        jobs = fetch(f"{base}/runs/{run['id']}/jobs?filter=latest&per_page=100")['jobs']
        def passed(name, required):
            return any(j['name'] == name and j['conclusion'] == 'success' and
                       required <= {s['name'] for s in j['steps'] if s['conclusion'] == 'success'}
                       for j in jobs)

        # Keep evidence for previous single-job ISOs valid. Matrix jobs list
        # all steps, but only the designated recovery step runs in each job.
        if workflow == 'iso.yml' and any(j['name'].startswith('Linux ISO / ') for j in jobs):
            for name, step in ISO_RECOVERY.items():
                if not passed(name, {'Verify the built image', step}):
                    raise ValueError(f"missing or failed {name} image or recovery evidence: {run['html_url']}")
        elif not passed(job, steps):
            raise ValueError(f"missing or skipped {job} evidence: {run['html_url']}")
        print(f"Passed {workflow} for {ref} at {commit}: {run['html_url']}")


if __name__ == '__main__':
    if len(sys.argv) != 4:
        sys.exit('usage: release-gate.py OWNER/REPO REF COMMIT')
    try:
        check(*sys.argv[1:])
    except (KeyError, OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f'Release blocked: {error}')

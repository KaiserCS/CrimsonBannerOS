#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The store's list (../data/catalogue.json) against addons.mozilla.org. For maintainers: nothing runs it by itself.

  catalogue.py             says which extensions have a newer version than the one listed
  catalogue.py ID...       puts the newest version of these in the list, with its size and checksum

Try a new version in the browser first (EXTENSIONS.md, "The store"). The name, the maker, the kind, the words and the
licence stay as they are in the list: a licence that has changed is only reported."""
import json, pathlib, sys, urllib.request

LIST = pathlib.Path(__file__).resolve().parent.parent / 'data' / 'catalogue.json'
API = 'https://addons.mozilla.org/api/v5/addons/addon/%s/'


def newest(name):
    with urllib.request.urlopen(API % name, timeout=60) as answer:
        return json.load(answer)['current_version']


def main(wanted):
    whole = json.loads(LIST.read_text(encoding='utf-8'))
    known = {x['id'] for x in whole['extensions']}
    if set(wanted) - known:
        sys.exit('not in the list: ' + ', '.join(sorted(set(wanted) - known)))
    for x in whole['extensions']:
        if wanted and x['id'] not in wanted:
            continue
        now = newest(x['id'])
        file = now['file']
        licence = ((now.get('license') or {}).get('slug') or '').replace('-only', '')
        if x['licence'] and licence != x['licence']:
            print(f"{x['id']}: its licence is now {licence or 'one of its own'}, not {x['licence']}")
        if now['version'] == x['version']:
            continue
        print(f"{x['id']}: {x['version']} -> {now['version']}")
        if wanted:
            if not file['url'].startswith(whole['from']) or not file['hash'].startswith('sha256:'):
                sys.exit(f"{x['id']}: its file is somewhere else now: {file['url']}")
            x.update(version=now['version'], size=file['size'], sha256=file['hash'][7:], file=file['url'][len(whole['from']):])
    if wanted:
        head = ''.join(f'"{k}": {json.dumps(v)},\n' for k, v in whole.items() if k != 'extensions')
        rows = ',\n'.join(json.dumps(x, ensure_ascii=False) for x in whole['extensions'])
        LIST.write_text('{\n' + head + '"extensions": [\n' + rows + '\n]\n}\n', encoding='utf-8')


main(sys.argv[1:])

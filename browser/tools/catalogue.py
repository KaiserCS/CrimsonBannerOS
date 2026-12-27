#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The store's list (../data/catalogue.json) against addons.mozilla.org. For maintainers: nothing runs it by itself.

  catalogue.py             says which extensions have a newer version than the one listed
  catalogue.py ID...       puts the newest version of these in the list, with its size, checksum and icon, and the
                           ratings and numbers of users of them all as they are today

The browser itself fetches newer versions from Mozilla for those who have one (src/ext-shop.vala). This list is what's
added first. Try a new version in the browser first (EXTENSIONS.md, "The store"). The name, the maker, the kind, the words and the
licence stay as they are in the list: a licence that has changed is only reported. So do the two colours, which were
picked from the icon. A new icon's file has to be named in data/online.gresource.xml too."""
import datetime, hashlib, io, json, pathlib, re, sys, urllib.request, zipfile

LIST = pathlib.Path(__file__).resolve().parent.parent / 'data' / 'catalogue.json'
API = 'https://addons.mozilla.org/api/v5/addons/addon/%s/'


def newest(name):
    with urllib.request.urlopen(API % name, timeout=60) as answer:
        return json.load(answer)


def icon(x, address):
    """Its icon from its own package, for free software only: the rest may not be passed on."""
    with urllib.request.urlopen(address, timeout=300) as answer:
        file = answer.read()
    if hashlib.sha256(file).hexdigest() != x['sha256']:
        sys.exit(f"{x['id']}: its file isn't the one its page names")
    with zipfile.ZipFile(io.BytesIO(file)) as package:
        words = package.read('manifest.json').decode('utf-8-sig')
        sizes = json.loads(re.sub(r'^\s*//.*$', '', words, flags=re.M)).get('icons') or {}
        order = sorted(sizes, key=lambda s: (int(s) < 96, int(s) if int(s) >= 96 else -int(s)))
        if not order:
            return x['icon']
        name = x['id'] + pathlib.PurePosixPath(sizes[order[0]]).suffix
        (LIST.parent / 'icons' / name).write_bytes(package.read(sizes[order[0]].lstrip('/')))
        return name


def main(wanted):
    whole = json.loads(LIST.read_text(encoding='utf-8'))
    known = {x['id'] for x in whole['extensions']}
    if set(wanted) - known:
        sys.exit('not in the list: ' + ', '.join(sorted(set(wanted) - known)))
    for x in whole['extensions']:
        there = newest(x['id'])
        now = there['current_version']
        if wanted:
            x.update(rating=round(there['ratings']['average'], 1), users=there['average_daily_users'])
            if x['id'] not in wanted:
                continue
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
            x.update(guid=there['guid'], version=now['version'], size=file['size'], sha256=file['hash'][7:], file=file['url'][len(whole['from']):])
            if x['licence']:
                x['icon'] = icon(x, file['url'])
    if wanted:
        whole['figures'] = datetime.date.today().isoformat()
        head = ''.join(f'"{k}": {json.dumps(v)},\n' for k, v in whole.items() if k != 'extensions')
        rows = ',\n'.join(json.dumps(x, ensure_ascii=False) for x in whole['extensions'])
        LIST.write_text('{\n' + head + '"extensions": [\n' + rows + '\n]\n}\n', encoding='utf-8')


main(sys.argv[1:])

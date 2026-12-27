#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Puts our name, icon and pages on a copy of uBlock Origin as its own tools built it (build.sh).

    make.py UPSTREAM BUILT

UPSTREAM is its source and BUILT the folder to change. Each change names what it expects to find: when a new version
of uBlock Origin has something else there, this stops and says so, rather than let the old name or address through.
"""
import json
import re
import subprocess
import sys
from pathlib import Path

NAME = 'Cordon'
ABOUT = 'Stops ads, trackers and malicious sites, from lists you choose. Made from uBlock Origin.'
HERE = Path(__file__).resolve().parent

# its name as people write it, but not in an address, a file's name or a longer word
THEIRS = re.compile(r'(?<![\w/.-])[uUµ]Block(?:₀| ?Origin)?(?![\w/.-]*[/_])(?!-static|-dynamic|-trusted|-backup)(?![A-Za-z0-9])', re.ASCII)
SHORT = re.compile(r'(?<![\w/.-])uBO(?![A-Za-z0-9])', re.ASCII)
# about uBlock Origin itself: its wiki, its lists
KEEP = {'loggerInfoTip', 'aboutCDNs', 'aboutCDNsInfo'}


def swap(path, old, new, times=1):
    text = path.read_text(encoding='utf-8')
    found = text.count(old)
    if found != times:
        sys.exit(f'{path.name}: expected {times} of {old!r} and found {found}. Has uBlock Origin changed it? See README.md')
    path.write_text(text.replace(old, new), encoding='utf-8')


def after(path, mark):
    """The end of one of its pages, from `mark` on: its scripts, and in About who made what."""
    text = path.read_text(encoding='utf-8')
    if text.count(mark) != 1:
        sys.exit(f'{path.name}: no longer has {mark!r}. See README.md')
    return text[text.index(mark):]


def manifest(out):
    path = out / 'manifest.json'
    m = json.loads(path.read_text(encoding='utf-8'))
    m['name'] = m['short_name'] = m['browser_action']['default_title'] = NAME
    m['description'] = ABOUT
    m['author'] = 'Raymond Hill & contributors; changed for Crimson Banner OS'
    m['homepage_url'] = 'https://github.com/KaiserCS/CrimsonBannerOS/tree/main/browser/blocker'
    # Mozilla's name for it isn't ours to use, and Crimson Online has none of the rest
    for key in ('browser_specific_settings', 'commands', 'sidebar_action'):
        m.pop(key, None)
    m['permissions'] = [p for p in m['permissions'] if p not in ('dns', 'privacy', 'publicSuffix')]
    path.write_text(json.dumps(m, indent=2, ensure_ascii=False) + '\n', encoding='utf-8')
    return m['version']


def words(out):
    for path in sorted(out.glob('_locales/*/messages.json')):
        all_words = json.loads(path.read_text(encoding='utf-8'))
        for key, entry in all_words.items():
            if key == 'extName':
                entry['message'] = NAME
            elif key not in KEEP and not key.startswith('supportS'):
                entry['message'] = SHORT.sub(NAME, THEIRS.sub(NAME, entry['message']))
        path.write_text(json.dumps(all_words, indent=2, ensure_ascii=False) + '\n', encoding='utf-8')
    for path in [*out.glob('*.html'), *out.glob('web_accessible_resources/*.html')]:
        text = path.read_text(encoding='utf-8')
        path.write_text(re.sub(r'(<title>)(uBlock Origin|uBlock|uBO)\b', r'\1' + NAME, text), encoding='utf-8')
    swap(out / 'dashboard.html', 'alt="uBlock Origin"', f'alt="{NAME}"')


def pages(out, version):
    for name, mark in (('about.html', '    <div class="li"><a href="https://github.com/gorhill/uBlock/wiki/Privacy-policy"'),
                       ('support.html', '<script src="lib/codemirror/lib/codemirror.js">')):
        page = (HERE / name).read_text(encoding='utf-8')
        page = page.replace('@VERSION@', version).replace('@KEEP@', re.sub(r'\s*</body>\s*</html>\s*$', '', after(out / name, mark)) if name == 'about.html' else after(out / name, mark))
        (out / name).write_text(page, encoding='utf-8')
    # Crimson Online's own settings aren't an extension's to change (layer.js)
    for name in ('prefetchingDisabled', 'hyperlinkAuditingDisabled'):
        text = (out / 'settings.html').read_text(encoding='utf-8')
        text, n = re.subn(rf'<div class="li">(?=<label><span class="input checkbox"><input type="checkbox" data-setting-name="{name}")', '<div class="li" style="display:none">', text)
        if n != 1:
            sys.exit(f'settings.html: no {name}. See README.md')
        (out / 'settings.html').write_text(text, encoding='utf-8')
    # nothing sends our people's reports to its makers
    swap(out / 'js/support.js', "    addDetailsToReportURL('filterReport', true);\n    addDetailsToReportURL('bugReport', true);\n", '')
    text = (out / 'popup-fenix.html').read_text(encoding='utf-8')
    less, n = re.subn(r'\s*<span id="gotoReport".*', '', text)
    if n != 1:
        sys.exit('popup-fenix.html: no button for reports. See README.md')
    (out / 'popup-fenix.html').write_text(less, encoding='utf-8')


def layer(out):
    """What differs from Firefox, after its own files for that."""
    asked = {
        'layer.js': ('js/vapi-background-ext.js', ['vAPI.net = new vAPI.Net();\nvAPI.net.start();']),
        'early.js': ('js/vapi-scripting.js', ['let getContentScripts;', 'function prepareContentScript(url, tabId = -1, frameId = 0) {', 'function registerContentScript(entry) {',
                                              'entry.isolatedHandle = browser.contentScripts.register({', 'entry.mainHandle = browser.contentScripts.register({',
                                              'if ( entry.registered !== true ) {\n        manuallyInject(']),
    }
    for ours, (name, parts) in asked.items():
        path = out / name
        text = path.read_text(encoding='utf-8')
        for part in parts:
            if part not in text:
                sys.exit(f'{name}: no longer has {part!r}, which {ours} needs. See README.md')
        path.write_text(text + (HERE / ours).read_text(encoding='utf-8'), encoding='utf-8')


def panel(out):
    """What the browser's own panel for it (src/cordon-panel.vala) asks for, by name."""
    asked = {
        'js/vapi-background.js': ['async onDispatch(request, sender)', 'isPrivilegedContext(sender)'],
        'js/messaging.js': ["name: 'popupPanel'", *(f"case '{w}'" for w in ('getPopupData', 'toggleTrustedStatus', 'toggleHostnameSwitch', 'dismissUnprocessedRequest', 'launchElementPicker')),
                            'hostnameDict', 'r.pageCounts', 'isTrustedSite', 'globalBlockedRequestCount', 'r.hasUnprocessedRequest', 'userFiltersAreEnabled',
                            'r.noCosmeticFiltering', 'r.noPopups', 'r.noLargeMedia', 'r.noRemoteFonts', 'r.noScripting'],
        'js/ublock.js': ['details.persist', 'µb.toggleTrustedStatus = function(url, scope, state)', 'µb.isTrustedSite = '],
        'js/start.js': ['µb.isReadyPromise = '],
        # and the sites a page reached (src/cordon-sites.vala)
        'js/background.js': ['export default µBlock', 'µBlock.filteringContext = '],
        'js/storage.js': [f'µb.{w} = ' for w in ('appendUserFilters', 'saveUserFilters', 'loadUserFilters', 'loadFilterLists')],
        'js/filtering-context.js': ['setURL(', 'setDocOriginFromURL(', 'setType(', 'duplicate('],
        'js/static-net-filtering.js': ['matchRequest(fctxt', 'toLogData('],
        'js/reverselookup.js': ['export const staticFilteringReverseLookup', 'fromNetFilter,', 'resetLists,'],
    }
    for name, parts in asked.items():
        text = (out / name).read_text(encoding='utf-8')
        for part in parts:
            if part not in text:
                sys.exit(f'{name}: no longer has {part!r}, which src/cordon.vala and src/cordon-panel.vala need')


def icons(out):
    sign = (HERE / 'icon.svg').read_text(encoding='utf-8')
    (out / 'img/ublock.svg').write_text(sign, encoding='utf-8')
    # off is grey, and while it's starting it's pale
    kinds = {'': sign, '-off': sign.replace('#c4152f', '#6d6d6d'),
             '-loading': sign.replace('viewBox="0 0 128 128">', 'viewBox="0 0 128 128" opacity="0.5">')}
    for kind, picture in kinds.items():
        for size in (16, 32, 64):
            subprocess.run(['rsvg-convert', '-w', str(size), '-h', str(size), '-o', out / f'img/icon_{size}{kind}.png'],
                           input=picture.encode(), check=True)
    path = out / 'img/ublock-defs.svg'
    text, n = re.subn(r'(<symbol id="ubo-solid" viewBox="0 0 128 128">).*?(</symbol>)',
                      r'\1<path d="M22 16h14v12h14L30 76H14A10 10 0 0 1 4 66V38a10 10 0 0 1 10-10h8zM72 28h22L74 76H52zM116 28a10 10 0 0 1 8 10v28a10 10 0 0 1-10 10H96zM22 82h14v34H22zM92 82h14v34H92z"/>\2', path.read_text(encoding='utf-8'), flags=re.S)
    if n != 1:
        sys.exit('ublock-defs.svg: no longer one picture. See README.md')
    path.write_text(text, encoding='utf-8')


def main():
    upstream, out = Path(sys.argv[1]), Path(sys.argv[2])
    version = (upstream / 'dist/version').read_text().strip()
    if manifest(out) != version:
        sys.exit('the version in the manifest is not the one in dist/version')
    words(out)
    pages(out, version)
    layer(out)
    panel(out)
    icons(out)


if __name__ == '__main__':
    main()

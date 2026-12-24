#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Checks every quotation in data/quotes.json, word for word, against the page it names.

    apps/quotes/check-sources.py              every quotation (under a minute, three pages at a time)
    apps/quotes/check-sources.py luxemburg    only those by one person (the key in "people")

Run it by hand after changing data/quotes.json. It goes online, so ./check.sh and CI leave it out. Case, spaces,
punctuation and footnote marks are ignored; any other difference is a failure. Pages are kept for the run only.
"""
import html
import json
import pathlib
import re
import sys
import unicodedata
import urllib.request
from concurrent.futures import ThreadPoolExecutor


def letters(text):
    """Only the letters and digits, in lower case: how both sides are compared."""
    return "".join(c for c in unicodedata.normalize("NFC", text).lower() if c.isalnum())


def page_text(url):
    request = urllib.request.Request(url, headers={"User-Agent": "quotes-source-check/1.0"})
    with urllib.request.urlopen(request, timeout=60) as answer:
        raw = answer.read()
    try:
        page = raw.decode("utf-8")
    except UnicodeDecodeError:
        page = raw.decode("cp1252", "replace")
    page = re.sub(r"(?is)<(script|style|title|sup)\b.*?</\1>", "", page)
    page = html.unescape(re.sub(r"(?s)<[^>]+>", "", page))
    return re.sub(r"\[\d+\]", "", page)


def check(work):
    """What's wrong with one page's quotations, in words."""
    try:
        source = letters(page_text(work["url"]))
    except OSError as error:
        return [f"{work['url']}: {error}"]
    return [f"{work['url']}\n     {quote}" for quote in work["quotes"] if letters(quote) not in source]


def main():
    data = json.loads((pathlib.Path(__file__).parent / "data/quotes.json").read_text(encoding="utf-8"))
    works = [w for w in data["works"] if len(sys.argv) < 2 or w["by"] == sys.argv[1]]
    if not works:
        print("no quotations to check")
        return 1
    with ThreadPoolExecutor(3) as pool:
        wrong = [fault for faults in pool.map(check, works) for fault in faults]
    for fault in wrong:
        print("FAIL", fault)
    print(f"{sum(len(w['quotes']) for w in works)} quotations on {len(works)} pages, {len(wrong)} not found")
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())

// SPDX-License-Identifier: GPL-3.0-or-later
// What the page has that another app could take (offers.vala). Runs in a world of its own, as the body of a function, with `read` before it:
// reader.js, which finds the article. The page is only read.
//
// step 'feeds': the feeds it names. 'look': those, whether it has a video, and how long its article is. 'article': the article, as XHTML
//   with crimson-copy:N: for the Nth address in `urls`.
'use strict';
const clean = s => (s || '').replace(/\s+/g, ' ').trim();
const meta = (...names) => {
  for (const n of names) {
    const m = document.querySelector(`meta[property="${n}"],meta[name="${n}"],meta[itemprop="${n}"]`);
    if (m && clean(m.content)) return clean(m.content);
  }
  return '';
};
const web = u => /^https?:\/\//i.test(u);

const feeds = () => {
  const found = [], seen = new Set();
  const add = (url, title) => { if (web(url) && url.length < 2000 && !seen.has(url) && found.length < 5) { seen.add(url); found.push({ url, title: clean(title).slice(0, 120) }); } };
  const root = document.documentElement;
  // the page is a feed itself
  if (root && /^(rss|feed|RDF)$/.test(root.localName) && !root.namespaceURI?.includes('xhtml')) add(location.href, document.querySelector('title')?.textContent);
  for (const l of document.querySelectorAll('link[rel~="alternate" i][href]')) {
    if (/^application\/(rss|atom|rdf)\+xml/i.test(l.type) && !/comments?\s+feed$/i.test(l.title)) add(l.href, l.title);
  }
  return found;
};
if (step === 'feeds') return JSON.stringify({ feeds: feeds() });

const video = () => {
  for (const v of document.querySelectorAll('video')) {
    const r = v.getBoundingClientRect();
    if (r.width >= 300 && r.height >= 160 && (v.currentSrc || v.srcObject || v.querySelector('source'))) return true;
  }
  return /^video/.test(meta('og:type'));
};
if (step === 'look') {
  const text = clean(new DOMParser().parseFromString(read().html, 'text/html').body.textContent);
  return JSON.stringify({ feeds: feeds(), video: video(), article: text.length, said: /^article/.test(meta('og:type')) });
}

// ── the article ──
const got = read();
const KEPT = new Set(('p h1 h2 h3 h4 h5 h6 ul ol li dl dt dd blockquote pre code em strong i b u s sub sup a figure figcaption table caption thead tbody tfoot tr td th br hr span '
  + 'small cite q abbr kbd samp var del ins').split(' '));
const NS = 'http://www.w3.org/1999/xhtml';
const from = new DOMParser().parseFromString(got.html, 'text/html');
const to = document.implementation.createDocument(NS, 'html', null);
const urls = [], known = new Map();
// what XML can't hold
const plain = s => s.replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\ufffe\uffff]/g, '').replace(/[\ud800-\udbff](?![\udc00-\udfff])|(?<![\ud800-\udbff])[\udc00-\udfff]/g, '');
const copy = (e, into) => {
  for (const n of e.childNodes) {
    if (n.nodeType === 3) { into.append(to.createTextNode(plain(n.data))); continue; }
    if (n.nodeType !== 1) continue;
    const name = n.localName;
    if (name === 'img') {
      const src = n.src || n.getAttribute('src') || '';
      if (!web(src) && !/^data:image\//i.test(src)) continue;
      // a dot that only counts who reads it
      if (n.getAttribute('width') === '1' || n.getAttribute('height') === '1') continue;
      if (!known.has(src)) { known.set(src, urls.length); urls.push(src); }
      const i = to.createElementNS(NS, 'img');
      i.setAttribute('src', `crimson-copy:${known.get(src)}:`);
      i.setAttribute('alt', plain(clean(n.alt)));
      into.append(i);
      continue;
    }
    // a block that isn't kept is a paragraph's worth of its own when it holds words and no blocks
    const lone = !KEPT.has(name) && /^(div|section|article|main|address|details|summary|center)$/.test(name) && ![...n.children].some(c => /^(div|section|article|main|p|h[1-6]|ul|ol|dl|table|blockquote|pre|figure|hr|address|details)$/.test(c.localName)) && clean(n.textContent);
    if (!KEPT.has(name) && !lone) { copy(n, into); continue; }
    const made = to.createElementNS(NS, lone ? 'p' : name);
    if (name === 'a' && web(n.href)) made.setAttribute('href', n.href);
    for (const k of ['colspan', 'rowspan']) if (/^t[dh]$/.test(name) && /^\d{1,3}$/.test(n.getAttribute(k) || '')) made.setAttribute(k, n.getAttribute(k));
    copy(n, made);
    into.append(made);
  }
};
const body = to.createElementNS(NS, 'div');
copy(from.body, body);
// the title is over it already
const first = body.querySelector('h1,h2');
if (first && clean(first.textContent) === clean(got.title)) first.remove();
let author = meta('author', 'article:author', 'parsely-author', 'dc.creator');
if (web(author) || author.length > 120) author = '';
const day = (meta('article:published_time', 'datePublished', 'date', 'dc.date').match(/^\d{4}-\d{2}-\d{2}/) || [''])[0];
return JSON.stringify({
  title: clean(got.title).slice(0, 300), author, date: day,
  language: /^[a-z]{2,3}(-[a-z0-9]{2,8})*$/i.test(document.documentElement.lang || '') ? document.documentElement.lang : '',
  site: meta('og:site_name').slice(0, 80), body: new XMLSerializer().serializeToString(body), urls,
});

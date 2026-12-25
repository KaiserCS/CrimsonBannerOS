// SPDX-License-Identifier: GPL-3.0-or-later
// A page as it is now, as one file that needs nothing else, for the Library (library.vala). Runs in a world of its own, as the body of a
// function. The page itself is only read, and a copy built beside it with no scripts, frames of other sites or fields' contents.
//
// step 'wait': pictures that load when they're scrolled to are asked for, and given a few seconds.
// step 'copy': `texts` has the style sheets fetched so far, by address (JSON, null for one that couldn't be). Gives back JSON: `need`, the
//   sheets still to fetch, or else `html` with crimson-copy:N: in place of the Nth address in `urls`, `words`, for the search, and `films`:
//   for each video marked data-kept-film, where its file is, or "" when only the site's player knows.
'use strict';
const every = function* (root) {
  for (const e of root.querySelectorAll('*')) { yield e; if (e.shadowRoot) yield* every(e.shadowRoot); }
};
if (step === 'wait') {
  const late = [...every(document)].filter(e => e.localName === 'img' && (e.loading === 'lazy' || !e.complete));
  for (const i of late) i.loading = 'eager';
  const done = Promise.all(late.map(i => i.complete ? 0 : new Promise(yes => { i.addEventListener('load', yes); i.addEventListener('error', yes); })));
  await Promise.race([done, new Promise(yes => setTimeout(yes, 4000))]);
  return '';
}

const given = JSON.parse(texts), need = new Set(), urls = [], known = new Map();
const LEFT_OUT = new Set(['script', 'noscript', 'object', 'embed', 'applet', 'base', 'template', 'audio', 'track', 'source', 'portal']);
const DROP = /^(on.*|srcset|sizes|imagesrcset|ping|nonce|integrity|crossorigin|loading|autofocus|autoplay|action|formaction|srcdoc|background|http-equiv)$/i;
const web = u => /^https?:/.test(u);
const whole = (u, base) => { try { return new URL(u, base).href; } catch (e) { return ''; } };
const put = (u, base) => {
  if (/^data:/i.test(u)) return u;
  const [at, part] = whole(u, base).split('#');
  if (!web(at)) return 'data:,';
  if (!known.has(at)) { known.set(at, urls.length); urls.push(at); }
  return `crimson-copy:${known.get(at)}:` + (part ? '#' + part : '');
};

// ── styles ──
const within = (text, how) => {
  how = how.trim();
  if (!how) return text;
  const layer = how.match(/^layer(?:\(([^)]*)\))?\s*/i);
  if (layer) return `@layer ${layer[1] || ''} {${within(text, how.slice(layer[0].length))}}`;
  return /^supports/i.test(how) ? text : `@media ${how} {${text}}`;
};
const css = (text, base, deep = 0) => text
  .replace(/\/\*[^]*?\*\//g, '')
  .replace(/@import\s+(?:url\(\s*)?(?:"([^"]*)"|'([^']*)'|([^\s"');]+))\s*\)?([^;]*);/gi, (_, a, b, c, how) => within(deep < 6 ? fetched(whole(a || b || c, base), null, deep + 1) : '', how))
  .replace(/url\(\s*(?:"((?:[^"\\]|\\.)*)"|'((?:[^'\\]|\\.)*)'|([^)"']*?))\s*\)/gi, (all, a, b, c) => {
    const u = (a ?? b ?? c).replace(/\\(.)/g, '$1');
    return u === '' || u[0] === '#' ? all : `url("${put(u, base).replace(/["\\\n]/g, x => encodeURIComponent(x))}")`;
  })
  // a player hides the pointer when it's left alone, and only its script brings it back
  .replace(/\bcursor\s*:\s*none\b/gi, 'cursor:auto')
  // nothing is defined without its script
  .replace(/:not\(\s*:defined\s*\)/gi, ':not(*)').replace(/:defined\b/gi, ':is(*)');
const rules = (sheet, base) => {
  try { return [...sheet.cssRules].map(r => r.styleSheet ? within(rules(r.styleSheet, base), r.media.mediaText) : css(r.cssText, sheet.href || base)).join('\n'); }
  catch (e) { return ''; }                          // another site's
};
const fetched = (at, sheet, deep) => {
  if (!web(at)) return sheet ? rules(sheet, document.baseURI) : '';
  if (!(at in given)) { need.add(at); return ''; }
  return given[at] === null ? (sheet ? rules(sheet, at) : '') : css(given[at], at, deep);
};

// ── what a file can't hold ──
// A script can put a button in a button, or a div in a p. Read back from a file, the first would be ended there and the rest of the page
// would land in the wrong place. So one of the two gets a name of its own (kept-button), looks as it did by default, and is styled as before.
const LIKE = {
  a: 'color:LinkText;text-decoration:underline;cursor:pointer', p: 'display:block;margin:1em 0', form: 'display:block', nobr: 'white-space:nowrap',
  button: 'display:inline-block;box-sizing:border-box;margin:0;padding:1px 6px;border:2px outset ButtonBorder;background:ButtonFace;color:ButtonText;font:13.333px system-ui,sans-serif;text-align:center;align-content:center;cursor:default',
  li: 'display:list-item', dt: 'display:block', dd: 'display:block;margin-left:40px',
  h1: 'display:block;font-size:2em;font-weight:bold;margin:.67em 0', h2: 'display:block;font-size:1.5em;font-weight:bold;margin:.83em 0', h3: 'display:block;font-size:1.17em;font-weight:bold;margin:1em 0',
  h4: 'display:block;font-weight:bold;margin:1.33em 0', h5: 'display:block;font-size:.83em;font-weight:bold;margin:1.67em 0', h6: 'display:block;font-size:.67em;font-weight:bold;margin:2.33em 0',
  table: 'display:table;border-spacing:2px;box-sizing:border-box;text-indent:0', caption: 'display:table-caption;text-align:center', colgroup: 'display:table-column-group', col: 'display:table-column',
  thead: 'display:table-header-group;vertical-align:middle', tbody: 'display:table-row-group;vertical-align:middle', tfoot: 'display:table-footer-group;vertical-align:middle', tr: 'display:table-row;vertical-align:inherit',
  td: 'display:table-cell;padding:1px;vertical-align:inherit', th: 'display:table-cell;padding:1px;vertical-align:inherit;font-weight:bold;text-align:center', body: 'display:block', html: 'display:block', head: 'display:none',
};
const list = text => new Set(text.split(' '));
const ENDS_P = list('address article aside blockquote center details dialog dir div dl dd dt fieldset figcaption figure footer form h1 h2 h3 h4 h5 h6 header hgroup hr li listing main menu nav ol p plaintext pre search section summary table ul xmp');
const WALL = list('applet caption html table td th marquee object template');            // what's outside one of these isn't ended by what's inside
const BESIDE = list('address div p');                                                   // an li looks past these for the one it ends
const PLAIN = list('a abbr b bdi bdo big cite code data dfn em font i ins del kbd label mark nobr q s samp small span strike strong sub sup time tt u var');
const PARTS = { table: list('caption colgroup thead tbody tfoot tr'), thead: list('tr'), tbody: list('tr'), tfoot: list('tr'), tr: list('td th'), colgroup: list('col') };
const PART = list('caption colgroup col thead tbody tfoot tr td th');
const HTML = 'http://www.w3.org/1999/xhtml';
const settle = (root, doc) => {
  const renamed = new Set();
  const rename = e => {
    const to = doc.createElement('kept-' + e.localName);
    for (const a of e.attributes) to.setAttributeNode(a.cloneNode());
    to.append(...e.childNodes);
    e.replaceWith(to);
    renamed.add(e.localName);
    return to;
  };
  const up = [];                                  // the elements we're in, outermost first
  const open = (name, stop) => { for (let i = up.length; i--;) { if (up[i].localName === name) return i; if (stop(up[i].localName)) break; } return -1; };
  const walled = n => WALL.has(n);
  const misfit = (e, n) => n.nodeType === 3 ? n.data.trim() !== '' : n.nodeType === 1 && !PARTS[e.localName].has(n.localName) && !/^(style|template)$/.test(n.localName) && !(n.localName === 'form' && !n.firstChild) && !(n.localName === 'input' && n.type === 'hidden');
  const walk = e => {
    if (e.namespaceURI !== HTML) {
      // nothing of HTML's is drawn right in a drawing, and read back it would end it
      const holds = /^(foreignObject|desc|title|annotation-xml|m[ions]|mtext)$/.test(e.localName);
      if (!holds) { for (const c of [...e.children]) if (c.namespaceURI === HTML) c.remove(); else walk(c); return; }
      const outer = up.splice(0);
      for (const c of [...e.children]) walk(c);
      up.push(...outer);
      return;
    }
    const name = e.localName, over = e.parentNode && e.parentNode.localName;
    if (name === 'template') { const outer = up.splice(0); scope(e.content); up.push(...outer); return; }
    if (name === 'button' && open(name, walled) >= 0 || name === 'nobr' && open(name, walled) >= 0 || (name === 'a' || name === 'form') && open(name, n => name === 'a' && walled(n) && n !== 'table') >= 0
      || name === 'li' && open(name, n => !BESIDE.has(n) && !PLAIN.has(n) && !n.includes('-')) >= 0
      || (name === 'dd' || name === 'dt') && ['dd', 'dt'].some(k => open(k, n => !BESIDE.has(n) && !PLAIN.has(n) && !n.includes('-')) >= 0)
      || /^h[1-6]$/.test(name) && /^h[1-6]$/.test(over) || PART.has(name) && !(PARTS[over] && PARTS[over].has(name))
      || /^(html|head|body)$/.test(name) && up.length > 1 || PARTS[name] && [...e.childNodes].some(n => misfit(e, n))) e = rename(e);
    if (ENDS_P.has(e.localName)) for (let p; (p = open('p', n => walled(n) || n === 'button')) >= 0;) up[p] = rename(up[p]);
    if (/^(area|br|col|embed|hr|img|input|link|meta|wbr)$/.test(e.localName)) { e.replaceChildren(); return; }
    if (/^(pre|listing|textarea)$/.test(e.localName) && e.firstChild && e.firstChild.nodeType === 3 && e.firstChild.data[0] === '\n') e.prepend('\n');
    up.push(e);
    for (const c of [...e.children]) walk(c);
    up.pop();
  };
  // each shadow tree has its own styles
  const scope = top => {
    const before = new Set(renamed);
    renamed.clear();
    for (const c of [...top.children]) walk(c);
    if (renamed.size) {
      const names = [...renamed].join('|'), own = doc.createElement('style');
      const kinds = new RegExp(`("(?:[^"\\\\]|\\\\.)*"|'(?:[^'\\\\]|\\\\.)*'|\\[[^\\]]*\\])|(^|[\\s>+~,(])(${names})(?![\\w\\\\-])`, 'gi');
      for (const s of top.querySelectorAll('style')) s.textContent = both(s.textContent, kinds);
      own.textContent = '@layer kept-copy{' + [...renamed].map(n => `kept-${n}{${LIKE[n]}}`).join('') + '}';
      (top.querySelector('head') || top).prepend(own);
    }
    const reels = [...top.querySelectorAll('[data-kept-in]')];
    if (reels.length || top.querySelector('[data-kept-over]')) {      // (once the video is there, and has its keys: LibraryShelf.film)
      const gone = doc.createElement('style');
      gone.textContent = '[data-kept-off]{display:none!important}video[data-kept-in][controls]{visibility:visible!important;opacity:1!important;pointer-events:auto!important}'
        + [...new Set(reels.map(e => e.getAttribute('data-kept-in')))].filter(t => t).map(t => `video[data-kept-in="${t}"][controls]{transform:${t}!important}`).join('');
      (top.querySelector('head') || top).append(gone);
    }
    renamed.clear();
    for (const n of before) renamed.add(n);
  };
  scope(root);
};
// `button` in a rule's selector is also kept-button, and weighs the same
const both = (text, kinds) => {
  let out = '', last = 0;
  for (const m of text.matchAll(/"(?:[^"\\]|\\[^])*"|'(?:[^'\\]|\\[^])*'|url\(\s*[^"'\s)][^)]*\)|[{};]/gi)) {
    if (!/^[{};]$/.test(m[0])) continue;
    const part = text.slice(last, m.index);
    out += (m[0] === '{' && !/^\s*@/.test(part) ? part.replace(kinds, (all, quoted, before, name) => quoted ? all : `${before}:is(${name},kept-${name})`) : part) + m[0];
    last = m.index + 1;
  }
  return out + text.slice(last);
};

// ── its videos ──
const films = [], reel = new Map();
{
  const seen = e => { const r = e.getBoundingClientRect(); return r.width >= 160 && r.height >= 90 && getComputedStyle(e).visibility !== 'hidden' ? r.width * r.height : 0; };
  let main = null, most = 0;
  for (const v of every(document)) {
    if (v.localName !== 'video' || !seen(v) || v.mediaKeys || v.srcObject) continue;     // (one that's locked, or live from a camera or a call, stays out)
    const at = v.currentSrc || v.src;
    if (web(at) && !/\.(m3u8|mpd)([?#]|$)/i.test(at)) { if (films.length < 12) { reel.set(v, films.length); films.push(at.split('#')[0]); } }
    else if (seen(v) > most) { main = v; most = seen(v); }
  }
  if (main) { reel.set(main, films.length); films.push(''); }
}
// What a player draws over its video (keys, a picture to begin with) would keep the copy's own keys from being reached.
const covers = new Map(), moved = new Map();
const on_top = (a, b) => Math.max(0, Math.min(a.right, b.right) - Math.max(a.left, b.left)) * Math.max(0, Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top));
const above = e => e.parentElement || e.getRootNode().host;
for (const [v, at] of reel) {
  let its = v.getBoundingClientRect(), box = null;
  const size = its.width * its.height;
  // YouTube has the video wait out of sight, a player's height above its place, until it's played. In the copy it's put there.
  for (let up = above(v); up; up = above(up)) {
    const r = up.getBoundingClientRect(), room = r.width * r.height;
    if (room < size * .8) continue;
    if (room <= size * 4 && on_top(its, r) < size / 2) {
      const x = r.left + (r.width - its.width) / 2 - its.left, y = r.top + (r.height - its.height) / 2 - its.top;
      moved.set(v, `translate(${Math.round(x)}px,${Math.round(y)}px)`);
      its = new DOMRect(its.x + x, its.y + y, its.width, its.height);
      box = up;
    }
    break;
  }
  // What's laid over it goes, and what's in the page's own flow only when most of it is there. What stays put while the page scrolls is the site's.
  const over = (e, laid) => {
    if (e.localName === 'style' || e.contains(v)) return;
    const r = e.getBoundingClientRect(), part = on_top(r, its), how = getComputedStyle(e).position;
    if (how === 'fixed' || how === 'sticky') return;
    laid = laid || how === 'absolute';
    if (part > 0 && part >= r.width * r.height * (laid ? .1 : .5)) covers.set(e, at);
    else for (const c of [...e.children, ...(e.shadowRoot ? e.shadowRoot.children : [])]) over(c, laid);
  };
  // The player is the box it was put in, and what's as wide or as high as the video, or not much larger.
  const like = (a, b) => Math.abs(a - b) <= b * .05;
  for (let e = v, up; (up = above(e)); e = up) {
    const r = up.getBoundingClientRect(), room = r.width * r.height;
    if (!box && room > size * 1.6 && !(room <= size * 4 && (like(r.width, its.width) || like(r.height, its.height)))) break;
    for (const c of [...up.children, ...(up.shadowRoot ? up.shadowRoot.children : [])]) if (c !== e) over(c, false);
    if (up === box) box = null;
  }
}

// ── the copy: in a document of its own, where nothing loads or runs ──
const page = (from, deep) => {
  const doc = document.implementation.createHTMLDocument(''), base = from.baseURI, here = from.URL.split('#')[0];
  const style = (text, media) => {
    const s = doc.createElement('style');
    s.textContent = text.replace(/<\//g, '<\\/');
    if (media) s.setAttribute('media', media);
    return s;
  };
  const picture = (src, e) => {
    const i = doc.createElement('img'), size = e.getBoundingClientRect();
    for (const a of ['id', 'class', 'style', 'aria-label']) if (e.hasAttribute(a)) i.setAttribute(a, a === 'style' ? css(e.getAttribute(a), base) : e.getAttribute(a));
    i.setAttribute('alt', e.getAttribute('aria-label') || '');
    i.setAttribute('width', Math.round(size.width));
    i.setAttribute('height', Math.round(size.height));
    i.setAttribute('src', src);
    return i;
  };
  const drawn = e => {
    try {
      let c = e;
      if (e.localName === 'video') {
        if (!e.videoWidth) return '';
        c = document.createElement('canvas');
        c.width = Math.min(1280, e.videoWidth);
        c.height = Math.round(c.width * e.videoHeight / e.videoWidth);
        c.getContext('2d').drawImage(e, 0, 0, c.width, c.height);
      }
      if (e.localName === 'img') {
        c = document.createElement('canvas');
        c.width = e.naturalWidth;
        c.height = e.naturalHeight;
        c.getContext('2d').drawImage(e, 0, 0);
      }
      return c.width && c.height ? c.toDataURL(e.localName === 'video' ? 'image/jpeg' : 'image/png') : '';
    } catch (err) { return ''; }                    // it has another site's pictures in it
  };
  const missing = (what, e) => {
    const size = e.getBoundingClientRect();
    if (size.width < 60 || size.height < 40) return null;
    // (one that lies over the page, as a question about cookies does, is better gone)
    for (let up = e; up; up = up.parentElement || up.getRootNode().host) if (getComputedStyle(up).position === 'fixed') return null;
    const d = doc.createElement('div');
    d.setAttribute('style', `box-sizing:border-box;width:${Math.round(size.width)}px;max-width:100%;height:${Math.round(size.height)}px;display:flex;align-items:center;justify-content:center;border:1px solid #8888;font:14px system-ui,sans-serif;color:#777`);
    d.textContent = what;
    return d;
  };
  const inside = (to, list) => { for (const n of list) { const c = copy(n); if (c) to.append(c); } return to; };

  // rules a script added are only in the sheet, not in its text
  const as_written = s => {
    const text = s.textContent;
    if (!text.trim()) return false;
    if (/@import/i.test(text)) return true;
    try { const again = new CSSStyleSheet(); again.replaceSync(text); return again.cssRules.length === s.sheet.cssRules.length; } catch (e) { return true; }
  };
  // Only some things can be in a head. The first other one would end it, and start the page with what was never to be seen. Drawings used
  // from the page are put after it.
  let aside = null;
  const head_of = n => {
    const to = doc.createElement('head');
    for (const c of n.children) {
      const its = copy(c);
      if (!its) continue;
      if (/^(style|meta|title|link)$/.test(its.localName)) { to.append(its); continue; }
      to.append(...its.querySelectorAll('style'));
      if (its.querySelector('svg [id]')) { if (!aside) { aside = doc.createElement('div'); aside.setAttribute('style', 'display:none'); } aside.append(its); }
    }
    return to;
  };

  const copy = n => {
    if (n.nodeType === 3 || n.nodeType === 4) return doc.createTextNode(n.data);
    if (n.nodeType !== 1) return null;
    const html = n.namespaceURI === 'http://www.w3.org/1999/xhtml', name = n.localName;
    if (html && LEFT_OUT.has(name)) return null;
    if (html && name === 'link') {
      if (!n.sheet || n.sheet.disabled) return null;
      return style(fetched(n.sheet.href || n.href, n.sheet, 0), n.media);
    }
    if (html && name === 'style') return n.sheet && !n.sheet.disabled ? style(as_written(n) ? css(n.textContent, base) : rules(n.sheet, base), n.media) : null;
    if (html && name === 'head' && n === from.head) return head_of(n);
    if (html && name === 'meta' && !/^(viewport|description|author|color-scheme)$/i.test(n.name)) return null;
    if (html && name === 'canvas') { const d = drawn(n); return d ? picture(d, n) : null; }
    if (html && name === 'video') {
      const d = drawn(n) || n.poster && put(n.poster, base), size = n.getBoundingClientRect(), v = doc.createElement('video');
      if (!d && !reel.has(n)) return missing('A video, not kept', n);
      for (const a of n.attributes) if (!/^(src|poster|controls|preload|muted|loop)$/.test(a.localName) && !DROP.test(a.name)) v.setAttribute(a.name, a.name === 'style' ? css(a.value, base) : a.value);
      if (!n.hasAttribute('width') && size.width) v.setAttribute('width', Math.round(size.width));
      if (!n.hasAttribute('height') && size.height) v.setAttribute('height', Math.round(size.height));
      if (d) v.setAttribute('poster', d);
      if (reel.has(n)) { v.setAttribute('data-kept-film', reel.get(n)); v.setAttribute('data-kept-in', moved.get(n) || ''); }
      return v;
    }
    if (html && (name === 'iframe' || name === 'frame')) {
      let its = null;
      try { its = n.contentDocument; } catch (e) { }
      if (!its || !its.documentElement || deep > 2) return missing(`From ${n.src ? new URL(n.src, base).host : 'another page'}, not kept`, n);
      const f = doc.createElement('iframe');
      for (const a of ['id', 'class', 'width', 'height', 'title']) if (n.hasAttribute(a)) f.setAttribute(a, n.getAttribute(a));
      if (n.hasAttribute('style')) f.setAttribute('style', css(n.getAttribute('style'), base));
      f.setAttribute('srcdoc', page(its, deep + 1));
      return f;
    }
    const to = doc.createElementNS(n.namespaceURI, n.nodeName === n.nodeName.toUpperCase() ? name : n.nodeName);
    for (const a of n.attributes) {
      if (DROP.test(a.name)) continue;
      let v = a.value;
      if (a.localName === 'href' || a.localName === 'src' || a.localName === 'poster' || a.localName === 'data') {
        if (html && (name === 'a' || name === 'area')) {
          const u = whole(v, base);
          if (u.split('#')[0] === here && u.includes('#')) v = u.slice(u.indexOf('#'));
          else if (/^(https?|mailto|tel):/.test(u)) v = u; else continue;
        } else if (!html && name === 'a') { v = whole(v, base); if (!web(v)) continue; }
        else if (v[0] !== '#') { if (!html && name === 'use') continue; v = put(html && name === 'img' ? n.currentSrc || v : v, base); }
      } else if (a.name === 'style') v = css(v, base);
      else if (a.name === 'value' && html && name === 'input' && /^(password|hidden)$/.test(n.type)) continue;
      else if (a.name === 'popover' && n.matches(':popover-open')) continue;
      const c = a.cloneNode();
      c.value = v;
      try { to.setAttributeNode(doc.importNode(c)); } catch (e) { }
    }
    if (covers.has(n)) to.setAttribute('data-kept-over', covers.get(n));
    if (html && name === 'img') {
      if (/^blob:/.test(n.currentSrc)) to.setAttribute('src', drawn(n) || 'data:,');
      if (!n.hasAttribute('src') && n.currentSrc) to.setAttribute('src', put(n.currentSrc, base));
      // the picture chosen for this screen can be larger than the page counts it
      if (n.hasAttribute('srcset') && !n.hasAttribute('width') && !n.hasAttribute('height') && n.naturalWidth) to.setAttribute('width', n.naturalWidth);
    }
    if (n.shadowRoot) {
      const t = doc.createElement('template');
      t.setAttribute('shadowrootmode', 'open');
      inside(t.content, n.shadowRoot.childNodes);
      for (const s of n.shadowRoot.adoptedStyleSheets) t.content.append(style(rules(s, base), s.media.mediaText));
      to.append(t);
    }
    return inside(to, n.childNodes);
  };

  const root = copy(from.documentElement);
  if (aside) (root.querySelector('body') || root).append(aside);
  let head = root.querySelector('head');
  if (!head) { head = doc.createElement('head'); root.prepend(head); }
  for (const s of from.adoptedStyleSheets) head.append(style(rules(s, base), s.media.mediaText));
  const say = (name, what) => { const m = doc.createElement('meta'); m.setAttribute(name, what[0]); m.setAttribute('content', what[1]); return m; };
  const charset = doc.createElement('meta');
  charset.setAttribute('charset', 'utf-8');
  const first = [charset, say('http-equiv', ['Content-Security-Policy', "default-src 'none'; img-src data:; media-src file:; style-src 'unsafe-inline'; font-src data:; form-action 'none'; base-uri 'none'"]), say('name', ['referrer', 'no-referrer'])];
  if (!deep) first.push(say('name', ['kept-from', from.URL]));
  const holder = doc.createDocumentFragment();
  holder.append(root);
  settle(holder, doc);
  head.prepend(...first);
  return (from.compatMode === 'CSS1Compat' ? '<!DOCTYPE html>' : '') + root.outerHTML;
};

const html = page(document, 0);
if (need.size) return JSON.stringify({ need: [...need] });
const said = [document.body ? document.body.innerText : ''];
for (const e of every(document)) if (e.shadowRoot) for (const c of e.shadowRoot.children) if (c.innerText && !/^(style|script|template)$/.test(c.localName)) said.push(c.innerText);
return JSON.stringify({ html, urls, films, title: document.title, about: (document.querySelector('meta[name="description" i], meta[property="og:description"]')?.content || '').replace(/\s+/g, ' ').trim().slice(0, 200), words: said.join('\n').replace(/[ \t\u00a0]+/g, ' ').replace(/\s*\n\s*/g, '\n').trim().slice(0, 400000) });

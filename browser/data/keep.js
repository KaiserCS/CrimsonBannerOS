// SPDX-License-Identifier: GPL-3.0-or-later
// A page as it is now, as one file that needs nothing else, for the Library (library.vala). Runs in a world of its own, as the body of a
// function. The page itself is only read, and a copy built beside it with no scripts, frames of other sites or fields' contents.
//
// step 'wait': pictures that load when they're scrolled to are asked for, and given a few seconds.
// step 'copy': `texts` has the style sheets fetched so far, by address (JSON, null for one that couldn't be). Gives back JSON: `need`, the
//   sheets still to fetch, or else `html` with crimson-copy:N: in place of the Nth address in `urls`, and `words`, for the search.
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

  const copy = n => {
    if (n.nodeType === 3 || n.nodeType === 4) return doc.createTextNode(n.data);
    if (n.nodeType !== 1) return null;
    const html = n.namespaceURI === 'http://www.w3.org/1999/xhtml', name = n.localName;
    if (html && LEFT_OUT.has(name)) return null;
    if (html && name === 'link') {
      if (!n.sheet || n.sheet.disabled) return null;
      return style(fetched(n.sheet.href || n.href, n.sheet, 0), n.media);
    }
    if (html && name === 'style') return n.sheet && !n.sheet.disabled ? style(n.textContent.trim() ? css(n.textContent, base) : rules(n.sheet, base), n.media) : null;
    if (html && name === 'meta' && !/^(viewport|description|author|color-scheme)$/i.test(n.name)) return null;
    if (html && name === 'canvas') { const d = drawn(n); return d ? picture(d, n) : null; }
    if (html && name === 'video') { const d = drawn(n) || n.poster && put(n.poster, base); return d ? picture(d, n) : missing('A video, not kept', n); }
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
    if (html && name === 'img') {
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
  let head = root.querySelector('head');
  if (!head) { head = doc.createElement('head'); root.prepend(head); }
  for (const s of from.adoptedStyleSheets) head.append(style(rules(s, base), s.media.mediaText));
  const say = (name, what) => { const m = doc.createElement('meta'); m.setAttribute(name, what[0]); m.setAttribute('content', what[1]); return m; };
  const charset = doc.createElement('meta');
  charset.setAttribute('charset', 'utf-8');
  const first = [charset, say('http-equiv', ['Content-Security-Policy', "default-src 'none'; img-src data:; style-src 'unsafe-inline'; font-src data:; form-action 'none'; base-uri 'none'"]), say('name', ['referrer', 'no-referrer'])];
  if (!deep) first.push(say('name', ['kept-from', from.URL]));
  head.prepend(...first);
  return (from.compatMode === 'CSS1Compat' ? '<!DOCTYPE html>' : '') + root.outerHTML;
};

const html = page(document, 0);
if (need.size) return JSON.stringify({ need: [...need] });
const said = [document.body ? document.body.innerText : ''];
for (const e of every(document)) if (e.shadowRoot) for (const c of e.shadowRoot.children) if (c.innerText && !/^(style|script|template)$/.test(c.localName)) said.push(c.innerText);
return JSON.stringify({ html, urls, title: document.title, about: (document.querySelector('meta[name="description" i], meta[property="og:description"]')?.content || '').replace(/\s+/g, ' ').trim().slice(0, 200), words: said.join('\n').replace(/[ \t\u00a0]+/g, ' ').replace(/\s*\n\s*/g, '\n').trim().slice(0, 400000) });

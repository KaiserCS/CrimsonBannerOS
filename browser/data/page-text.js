// SPDX-License-Identifier: GPL-3.0-or-later
// The page's words for a model on this computer (explain.vala). Runs in a world of its own, as the body of a function, with `read` before
// it: reader.js, which finds the article and tells `crimsonFound` where. The page is only read, and doesn't learn of it.
//
// step 'read': the paragraphs a person can see, of what's selected or else of the article. 'show': brings the paragraph with
// `words` into view (nothing is remembered between the two: WebKit forgets this world).
'use strict';
const clean = s => (s || '').replace(/\s+/g, ' ').trim();

let pick = document.body, skip = '';
const crimsonFound = (at, not) => { pick = at; skip = not; };
const BLOCKS = 'address,article,blockquote,caption,center,dd,details,div,dl,dt,figcaption,figure,h1,h2,h3,h4,h5,h6,hr,li,main,ol,p,pre,section,summary,table,tbody,tfoot,thead,tr,ul';
// what isn't shown isn't given: words hidden in a page are meant for machines
const seen = e => e.checkVisibility({ checkOpacity: true, checkVisibilityCSS: true, opacityProperty: true, visibilityProperty: true });
const found = [];
const add = (e, text) => { text = clean(text); if (/[\p{L}\p{N}]/u.test(text)) found.push({ e, text, head: /^h[1-6]$/.test(e.localName) }); };
const left = e => e.matches('script,style,textarea,select' + (skip && ',' + skip)) || !seen(e);
const words_in = e => [...e.childNodes].map(c => c.nodeType === 3 ? c.data : c.nodeType !== 1 ? '' : c.localName === 'br' ? ' ' : left(c) ? '' : words_in(c)).join('');
const walk = e => {
  if (left(e)) return;
  if (!e.querySelector(BLOCKS)) { add(e, words_in(e)); return; }
  let run = '';
  const end = () => { add(e, run); run = ''; };
  for (const c of e.childNodes) {
    if (c.nodeType === 3) run += c.data;
    else if (c.nodeType !== 1) continue;
    else if (c.localName === 'br') run += ' ';
    else if (c.matches(BLOCKS) || c.querySelector(BLOCKS)) { end(); walk(c); }
    else if (!left(c)) run += words_in(c);
  }
  end();
};
read();
if (step === 'show') {
  const h = document.querySelector('h1');
  if (h) add(h, words_in(h));
  walk(pick);
  let at = found.find(p => p.text === words) || found.find(p => p.text.includes(words));
  // one that was selected can be outside the article
  if (!at) { skip = ''; walk(document.body); at = found.find(p => p.text.includes(words)); }
  if (!at) return false;
  const still = matchMedia('(prefers-reduced-motion: reduce)').matches;
  at.e.scrollIntoView({ block: 'center', behavior: still ? 'auto' : 'smooth' });
  at.e.animate({ outline: ['3px solid #D32F2F', '3px solid #D32F2F', '3px solid transparent'], outlineOffset: ['4px', '4px', '4px'] }, 2400);
  return true;
}
const chosen = getSelection();
const some = chosen && !chosen.isCollapsed && clean(chosen.toString()) !== '';
if (some) {
  // as they're shown. A heading is told by where the words are
  const headings = [...document.querySelectorAll('h1,h2,h3,h4,h5,h6')].filter(h => chosen.containsNode(h, true));
  for (const line of chosen.toString().split('\n')) {
    const text = clean(line);
    if (text) add(headings.find(h => clean(h.innerText).includes(text)) || document.body, text);
  }
} else {
  walk(pick);
  const h = document.querySelector('h1');
  if (h && !pick.contains(h) && seen(h)) { add(h, words_in(h)); if (found.length > 1 && found[found.length - 1].e === h) found.unshift(found.pop()); }
}
return JSON.stringify({ paragraphs: found.map(p => p.text), heads: found.map(p => p.head), chosen: !!some });

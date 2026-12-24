// SPDX-License-Identifier: GPL-3.0-or-later
// Finds the boxes on a page that ask for a name and an address (forms.vala). It runs in a script world of its own, which the page
// can't reach, and only in the page itself, not in frames. It's told an address only once the person has chosen it.
(function () {
  'use strict';
  const door = webkit.messageHandlers.crimson_form, origin = location.origin;
  const tell = (op, more) => door.postMessage(JSON.stringify({ op, site: origin, ...more }));
  const KNOWN = ['name', 'given-name', 'family-name', 'organization', 'street-address', 'address-line1', 'address-line2', 'address-line3',
    'address-level2', 'address-level1', 'postal-code', 'country', 'country-name', 'tel', 'tel-national', 'email'];
  // by what it's called, where the site doesn't say
  const NOT = /\b(card|cc|cvc|cvv|csc|expir\w*|coupon|promo\w*|voucher|gift|search|query|user ?name|user|login|pass ?word|captcha|fax|iban|account|url|web ?site|web|ip|subject|message|comments?|birth\w*|age|code pays|country code|dial code|nick\w*|file|product|event|host)\b/;
  const GUESS = [
    ['email', /\be ?mail\b|\bcourriel\b|\bcorreo\b/], ['tel', /phone|\bmobile\b|\btel\b|\btelefono?\b|\bhandy\b/],
    ['postal-code', /\bzip\b|zip ?code|\bpost(al)? ?code\b|\bplz\b|postleitzahl|\bcodigo postal\b|\bcode postal\b/],
    ['country', /\bcountry\b|\bland\b|\bpays\b|\bpais\b/],
    ['address-line2', /\b(address|addr|street|line)( line)? ?(2|two)\b|\bapt\b|\bapartment\b|\bsuite\b|\badresszusatz\b|\bcomplement\b/],
    ['address-line3', /\b(address|addr|street|line)( line)? ?(3|three)\b/],
    ['address-line1', /\baddress|\baddr\b|\bstreet|\bstrasse\b|\badresse\b|\bcalle\b|\bdireccion\b|\brue\b/],
    ['address-level2', /\b(city|town|locality|suburb|ort|stadt|ville|ciudad)\b/],
    ['address-level1', /\b(state|province|region|county|bundesland|provincia)\b/],
    ['organization', /\bcompany\b|\borgani[sz]ation\b|\bfirma\b|\bentreprise\b|\bempresa\b/],
    ['given-name', /\bf(irst)? ?name\b|\bgiven\b|\bforename\b|\bvorname\b|\bprenom\b/],
    ['family-name', /\bl(ast)? ?name\b|\bsurname\b|\bfamily ?name\b|\bnachname\b|\bapellidos?\b/],
    ['name', /\bname\b|\bnom\b|\bnombre\b|\brecipient\b/]];
  let last = null, told = [], filling = false;

  const isText = e => e instanceof HTMLTextAreaElement || e instanceof HTMLInputElement && /^(text|email|tel|number)$/.test(e.type);
  const isList = e => e instanceof HTMLSelectElement;
  const flat = s => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/ß/g, 'ss').replace(/([a-z])([A-Z0-9])/g, '$1 $2').toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim();
  /** One the person can see: what a page hides is never filled in. */
  function seen(e) {
    if (!e.isConnected || !e.checkVisibility({ opacityProperty: true, visibilityProperty: true })) return false;
    const r = e.getBoundingClientRect();
    return r.width >= 10 && r.height >= 8 && r.right + scrollX > 0 && r.bottom + scrollY > 0;
  }

  /** What a box is for, and whether the site says so itself: [kind, part of the form, said]. */
  function kind(e) {
    const said = (e.getAttribute('autocomplete') || '').toLowerCase().split(/\s+/).filter(w => w && w !== 'webauthn');
    const word = said.pop();
    if (word && word !== 'on' && word !== 'off')
      return KNOWN.includes(word) ? [word, said.filter(w => /^(section-|shipping$|billing$)/.test(w)).join(' '), true] : null;
    for (const s of [e.name, e.id, [...(e.labels || [])].map(l => l.textContent.slice(0, 80)).join(' '), e.getAttribute('aria-label'), e.placeholder]) {
      if (!s) continue;
      const words = flat(s);
      if (NOT.test(words)) return null;
      for (const [k, what] of GUESS) if (what.test(words)) return [k === 'address-line1' && e instanceof HTMLTextAreaElement ? 'street-address' : k, '', false];
    }
    return e.type === 'email' ? ['email', '', true] : null;
  }

  /** The boxes that go with this one, by what they're for: a form can ask for an address to send to and one to bill. */
  function group(e) {
    const all = [...(e.form ? e.form.elements : e.getRootNode().querySelectorAll('input, select, textarea'))]
      .filter(b => (isText(b) || isList(b)) && !b.disabled && !b.readOnly && (e.form || !b.form) && seen(b));
    let run = new Map(), said = false, mine = kind(e);
    if (!mine) return null;
    for (const b of all) {
      const k = kind(b);
      if (!k || k[1] !== mine[1]) continue;
      if (run.has(k[0])) {
        if ([...run.values()].includes(e)) break;
        run = new Map();
        said = false;
      }
      run.set(k[0], b);
      said = said || k[2];
    }
    if (![...run.values()].includes(e)) return null;
    // one box that only looks like it, a search for a city say, isn't a form
    return said || run.size >= 3 ? run : null;
  }

  /** The name someone signs in with is for passwords.js. */
  function signs_in(e) {
    const doors = [...(e.form || e.getRootNode()).querySelectorAll('input[type=password]')].filter(seen);
    return doors.length === 1 && !/new-password/.test(doors[0].getAttribute('autocomplete') || '');
  }

  function at(e) {
    if (!isText(e) || e.disabled || e.readOnly || e.value || filling) return;
    const boxes = group(e);
    if (!boxes || boxes.size < 3 && signs_in(e)) return;
    last = e;
    told = [...boxes.keys()];
    const r = e.getBoundingClientRect(), v = visualViewport;
    tell('at', { boxes: told, x: (r.x - v.offsetLeft) * v.scale, y: (r.y - v.offsetTop) * v.scale, wide: r.width * v.scale, high: r.height * v.scale });
  }

  const target = e => e.composedPath()[0];
  addEventListener('focusin', e => at(target(e)), true);
  addEventListener('pointerup', e => { if (e.isTrusted && target(e) === last) at(last); }, true);
  addEventListener('focusout', e => { if (target(e) === last) tell('away'); }, true);
  addEventListener('scroll', () => { if (last) tell('away'); }, { capture: true, passive: true });
  addEventListener('input', e => { if (e.isTrusted && target(e) === last) tell('away'); }, true);

  // ── what was typed, to offer to keep it ──

  function sent(where) {
    const tried = new Set();
    for (const b of where.elements || where.querySelectorAll('input, textarea')) {
      if (tried.has(b) || !isText(b) || !b.value) continue;
      const boxes = group(b), typed = {};
      if (!boxes) continue;
      for (const [k, box] of boxes) {
        tried.add(box);
        const value = isList(box) ? box.value && box.selectedOptions[0] ? box.selectedOptions[0].text : '' : box.value;
        if (value) typed[k === 'country' ? 'country-name' : k] = value.slice(0, 300);
      }
      if ((typed['street-address'] || typed['address-line1']) && (typed['address-level2'] || typed['postal-code'])) { tell('sent', { typed }); return; }
    }
  }
  addEventListener('submit', e => sent(e.target), true);
  addEventListener('click', e => {
    const key = e.isTrusted && target(e) instanceof Element && target(e).closest('button, input[type=submit], input[type=button], input[type=image], [role=button]');
    if (key && !key.form && key.type !== 'reset') sent(key.getRootNode());
  }, true);

  // ── putting one in ──

  /** A country by its two letters, however it's written. */
  let codes = null;
  function code(name) {
    if (!codes) {
      codes = new Map([['usa', 'US'], ['u s a', 'US'], ['united states of america', 'US'], ['america', 'US'], ['uk', 'GB'], ['great britain', 'GB'], ['england', 'GB'], ['scotland', 'GB'], ['wales', 'GB'], ['northern ireland', 'GB']]);
      for (const tongue of new Set(['en', document.documentElement.lang || 'en', navigator.language])) {
        let names;
        try { names = new Intl.DisplayNames([tongue], { type: 'region', fallback: 'none' }); } catch { continue; }
        for (let i = 0; i < 676; i++) {
          const two = String.fromCharCode(65 + (i / 26 | 0), 65 + i % 26), n = names.of(two);
          if (!n) continue;
          if (!codes.has(two.toLowerCase())) codes.set(two.toLowerCase(), two);
          if (!codes.has(flat(n))) codes.set(flat(n), two);
        }
      }
    }
    return codes.get(flat(name)) || '';
  }

  function set(box, value) {
    const kind = isList(box) ? HTMLSelectElement : box instanceof HTMLTextAreaElement ? HTMLTextAreaElement : HTMLInputElement;
    if (box.value === value) return true;
    Object.getOwnPropertyDescriptor(kind.prototype, 'value').set.call(box, value);
    for (const what of ['input', 'change']) box.dispatchEvent(new Event(what, { bubbles: true, composed: true }));
    return true;
  }

  function put(k, box, v) {
    const country = k === 'country' || k === 'country-name';
    const ways = country ? [v['country-name'], code(v['country-name'] || '')] : k === 'address-level1' ? [v[k], v.also] : [v[k]];
    if (k === 'street-address' && box instanceof HTMLInputElement && ways[0]) ways[0] = ways[0].replace(/\n/g, ', ');
    const some = ways.filter(Boolean);
    if (!some.length) return false;
    if (isList(box)) {
      const flats = some.map(flat), fits = [...box.options].find(o => !o.disabled && (flats.includes(flat(o.value)) || flats.includes(flat(o.text))
        || country && ways[1] && code(o.text) === ways[1]));
      return !!fits && set(box, fits.value);
    }
    if (box.value) return false;                            // what's typed already stays
    const fits = some.find(s => box.maxLength < 0 || s.length <= box.maxLength);
    return !!fits && set(box, k === 'country' && ways[1] && box.maxLength === 2 ? ways[1] : fits);
  }

  /** Puts in what the person chose, only where the list said it would go. Answers how many boxes. */
  globalThis.crimsonFillForm = async (site, address) => {
    const boxes = site === origin && last && last.isConnected && group(last), to = last && last.form && last.form.action;
    if (!boxes) return 'no box';
    if (origin.startsWith('https:') && typeof to === 'string' && to.startsWith('http:')) return 'not encrypted';
    const v = JSON.parse(address), done = new Set(), key = last;
    // no box for the second line: it goes with the first
    if (!boxes.has('address-line2') && v['address-line1']) v['address-line1'] = v['street-address'].replace(/\n/g, ', ');
    const go = () => {
      const now = key.isConnected && group(key);
      // the country first: a site can change its list of states by it
      if (now) for (const [k, box] of [...now].sort((a, b) => /^country/.test(b[0]) - /^country/.test(a[0])))
        if (told.includes(k) && !done.has(k) && put(k, box, v)) done.add(k);
    };
    filling = true;
    go();
    if (told.includes('address-level1') && v['address-level1'] && !done.has('address-level1'))
      for (let i = 0; i < 8 && !done.has('address-level1'); i++) { await new Promise(r => setTimeout(r, 150)); go(); }
    filling = false;
    return String(done.size);
  };
})();

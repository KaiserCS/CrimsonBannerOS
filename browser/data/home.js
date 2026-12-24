// SPDX-License-Identifier: GPL-3.0-or-later
// The sites pinned to the home page: a key under the covers pins the one in front, and the browser sends the pane again.
(function () {
  'use strict';
  const pane = document.querySelector('.pins'), flow = document.querySelector('.flow');
  if (!pane) return;
  const key = document.createElement('a');
  let front = null;
  key.className = 'pin';
  key.setAttribute('role', 'button');
  const show = () => {
    if (!front) return;
    const to = front.getAttribute('href');
    const on = [...pane.querySelectorAll('.cover')].some(c => c.getAttribute('href') === to);
    key.textContent = on ? 'Unpin' : 'Pin';
    key.setAttribute('aria-label', key.textContent + ' ' + front.title);
    key.href = 'redstar:pin?' + encodeURIComponent(to);
  };
  window.pins = html => { pane.innerHTML = html; plates(); show(); };
  if (!flow) return;
  document.querySelector('.now').append(key);
  flow.addEventListener('front', e => { front = e.detail; show(); });
})();
// A site's icon that's nearly white is put on a dark plate, not a white one.
(function () {
  'use strict';
  const look = i => {
    const c = document.createElement('canvas'), pen = c.getContext('2d', { willReadFrequently: true });
    c.width = c.height = 16;
    pen.drawImage(i, 0, 0, 16, 16);
    const p = pen.getImageData(0, 0, 16, 16).data;
    let light = 0, all = 0;
    for (let k = 0; k < p.length; k += 4) if (p[k + 3] > 60) { all++; if (Math.min(p[k], p[k + 1], p[k + 2]) > 215) light++; }
    // (a white square with a sign on it is all there, and shows its sign on white as well)
    if (light > all * .8) i.classList.add('light');
  };
  window.plates = () => { for (const i of document.querySelectorAll('.icon.plate')) if (i.complete) look(i); else i.addEventListener('load', () => look(i)); };
  plates();
})();
// Flipping through the home page's covers (pages.vala): arrow keys, the wheel, a drag, the dial, or a click on one. They
// are ordinary links in a list, so Tab and a screen reader go through them too, and the one with the focus comes forward.
(function () {
  'use strict';
  const flow = document.querySelector('.flow');
  if (!flow) return;
  const all = [...flow.children].map(i => i.firstElementChild);
  let covers = all, items = [...flow.children], last = items.length - 1;
  const dial = document.querySelector('.dial input'), [back, on] = document.querySelectorAll('.dial button');
  const name = document.querySelector('.now a'), site = document.querySelector('.now span');
  // no depth without a graphics driver, and none wanted in high contrast: they overlap instead
  const deep = matchMedia('(-webkit-transform-3d)').matches && !document.body.classList.contains('contrast');
  let front = -1, moved = false;

  const place = at => items.forEach((item, i) => {
    const d = i - at, side = Math.max(-1, Math.min(1, d)), away = Math.abs(d);
    item.style.transform = deep
      ? `translateX(${side * 52 + d * 24}%) translateZ(${Math.min(away, 1) * -90}px) rotateY(${side * -62}deg)`
      : `translateX(${side * 34 + d * 26}%) scale(${1 - Math.min(away, 1) * .28})`;
    item.style.zIndex = 1000 - Math.round(away * 10);
    item.classList.toggle('far', away > 7);
  });
  const show = (n, focus) => {
    n = Math.max(0, Math.min(last, n));
    place(n);
    if (n !== front) {
      front = n;
      items.forEach((item, i) => item.classList.toggle('front', i === n));
      const c = covers[n];
      name.textContent = c.title;
      name.href = c.href;
      site.textContent = c.dataset.site;
      dial.value = n;
      dial.setAttribute('aria-valuetext', c.title);
      flow.dispatchEvent(new CustomEvent('front', { detail: c }));
      back.disabled = n === 0;
      on.disabled = n === last;
    }
    // the keyboard's place goes along when it was on a cover
    if (focus && covers.includes(document.activeElement)) covers[n].focus({ preventScroll: true });
  };

  all.forEach(c => {
    c.addEventListener('focus', () => { if (c.matches(':focus-visible')) show(covers.indexOf(c)); });
    c.addEventListener('click', e => { const i = covers.indexOf(c); if (moved || i !== front && e.detail) { e.preventDefault(); if (!moved) show(i); } });
  });
  dial.addEventListener('input', () => show(+dial.value));
  back.addEventListener('click', () => show(front - 1));
  on.addEventListener('click', () => show(front + 1));
  addEventListener('keydown', e => {
    if (e.ctrlKey || e.altKey || e.metaKey || front < 0 || e.target instanceof Element && e.target.matches('select, input:not([type=range])')) return;
    const to = { ArrowLeft: front - 1, ArrowRight: front + 1, Home: 0, End: last }[e.key];
    if (to !== undefined && e.target !== dial) { e.preventDefault(); show(to, true); }
    else if (e.key === 'Enter' && e.target === document.body) covers[front].click();
    else if (/^[1-9]$/.test(e.key)) { const c = flow.querySelector(`[data-key="${e.key}"]`); if (c) { show(covers.indexOf(c)); c.click(); } }
  });
  let turned = 0;
  flow.addEventListener('wheel', e => {
    if (front < 0) return;
    const by = Math.abs(e.deltaX) > Math.abs(e.deltaY) ? e.deltaX : e.deltaY;
    // at either end the page scrolls instead
    if (by < 0 && front === 0 || by > 0 && front === last) { turned = 0; return; }
    e.preventDefault();
    turned += e.deltaMode ? by * 40 : by;
    if (Math.abs(turned) >= 40) { show(front + Math.sign(turned)); turned = 0; }
  }, { passive: false });
  let from = null, at = 0;
  flow.addEventListener('pointerdown', e => { if (e.button === 0 && front >= 0) { from = e.clientX; at = front; moved = false; } });
  addEventListener('pointermove', e => {
    if (from === null) return;
    const by = e.clientX - from;
    if (!moved && Math.abs(by) < 8) return;
    moved = true;
    flow.classList.add('dragging');
    at = Math.max(0, Math.min(last, front - by / (covers[0].offsetWidth * .4)));
    place(at);
  });
  const drop = () => {
    if (from === null) return;
    from = null;
    flow.classList.remove('dragging');
    if (moved) { show(Math.round(at)); setTimeout(() => { moved = false; }); }
  };
  addEventListener('pointerup', drop);
  addEventListener('pointercancel', drop);
  // only some of them (shop.js): the one in front stays there if it's among them
  window.showOnly = fits => {
    const was = covers[front];
    covers = all.filter(fits);
    items = covers.map(c => c.parentNode);
    all.forEach(c => { c.parentNode.hidden = !covers.includes(c); });
    last = covers.length - 1;
    dial.max = Math.max(0, last);
    dial.disabled = last < 1;
    front = -1;
    if (last >= 0) show(Math.max(0, covers.indexOf(was)));
    else { name.textContent = site.textContent = ''; back.disabled = on.disabled = true; flow.dispatchEvent(new CustomEvent('front', { detail: null })); }
  };
  // some on either side to begin with
  flow.classList.add('dragging');
  show('first' in flow.dataset ? 0 : Math.min(3, last >> 1));
  requestAnimationFrame(() => flow.classList.remove('dragging'));
})();

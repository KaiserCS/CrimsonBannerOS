// SPDX-License-Identifier: GPL-3.0-or-later
// Flipping through the home page's covers (pages.vala): arrow keys, the wheel, a drag, the dial, or a click on one. They
// are ordinary links in a list, so Tab and a screen reader go through them too, and the one with the focus comes forward.
(function () {
  'use strict';
  const flow = document.querySelector('.flow');
  if (!flow) return;
  const items = [...flow.children], covers = items.map(i => i.firstElementChild), last = items.length - 1;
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
      back.disabled = n === 0;
      on.disabled = n === last;
    }
    // the keyboard's place goes along when it was on a cover
    if (focus && covers.includes(document.activeElement)) covers[n].focus({ preventScroll: true });
  };

  covers.forEach((c, i) => {
    c.addEventListener('focus', () => { if (c.matches(':focus-visible')) show(i); });
    c.addEventListener('click', e => { if (moved || i !== front && e.detail) { e.preventDefault(); if (!moved) show(i); } });
  });
  dial.addEventListener('input', () => show(+dial.value));
  back.addEventListener('click', () => show(front - 1));
  on.addEventListener('click', () => show(front + 1));
  addEventListener('keydown', e => {
    if (e.ctrlKey || e.altKey || e.metaKey) return;
    const to = { ArrowLeft: front - 1, ArrowRight: front + 1, Home: 0, End: last }[e.key];
    if (to !== undefined && e.target !== dial) { e.preventDefault(); show(to, true); }
    else if (e.key === 'Enter' && e.target === document.body) covers[front].click();
    else if (/^[1-9]$/.test(e.key)) { const c = flow.querySelector(`[data-key="${e.key}"]`); if (c) { show(covers.indexOf(c)); c.click(); } }
  });
  let turned = 0;
  flow.addEventListener('wheel', e => {
    const by = Math.abs(e.deltaX) > Math.abs(e.deltaY) ? e.deltaX : e.deltaY;
    // at either end the page scrolls instead
    if (by < 0 && front === 0 || by > 0 && front === last) { turned = 0; return; }
    e.preventDefault();
    turned += e.deltaMode ? by * 40 : by;
    if (Math.abs(turned) >= 40) { show(front + Math.sign(turned)); turned = 0; }
  }, { passive: false });
  let from = null, at = 0;
  flow.addEventListener('pointerdown', e => { if (e.button === 0) { from = e.clientX; at = front; moved = false; } });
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
  // some on either side to begin with
  flow.classList.add('dragging');
  show(Math.min(3, last >> 1));
  requestAnimationFrame(() => flow.classList.remove('dragging'));
})();

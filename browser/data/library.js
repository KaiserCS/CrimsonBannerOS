// SPDX-License-Identifier: GPL-3.0-or-later
// The Library's page (pages.vala), over the covers home.js flips: what the one in front is, opening or removing it, and finding
// others. The words inside the pages stay with the browser: it's asked, and answers with `found`.
(function () {
  'use strict';
  const flow = document.querySelector('.flow');
  if (!flow) return;
  document.body.classList.add('shop', 'library');
  const facts = document.querySelector('.about dl'), [open, live, drop] = document.querySelectorAll('.about .key');
  const words = document.querySelector('.find input'), count = document.querySelector('.count'), title = document.querySelector('.now a');
  const rows = [...document.querySelectorAll('.more .row')], more = document.querySelector('.more');
  const say = n => { count.textContent = n === 1 ? '1 page' : n + ' pages'; };
  flow.addEventListener('front', e => {
    const c = e.detail;
    facts.parentNode.style.visibility = c ? '' : 'hidden';
    if (!c) { title.textContent = rows.some(r => !r.hidden) ? 'Only in the list below' : 'Nothing like that here'; title.removeAttribute('href'); return; }
    const d = c.dataset;
    facts.replaceChildren(...[['From', d.from], ['Kept', d.kept], ['Size', d.size]].map(([k, v]) => {
      const row = document.createElement('div'), t = document.createElement('dt'), w = document.createElement('dd');
      t.textContent = k;
      w.textContent = v;
      row.append(t, w);
      return row;
    }));
    open.href = c.href;
    live.href = d.url;
    drop.href = 'redstar:drop?' + d.id;
    for (const k of [open, live, drop]) k.setAttribute('aria-label', k.textContent + ': ' + c.title);
  });
  const all = document.querySelectorAll('.flow .cover').length + rows.length;
  const only = fits => {
    let n = 0;
    for (const r of rows) { r.hidden = !fits(r); if (!r.hidden) n++; }
    if (more) more.hidden = !n;
    showOnly(c => { const f = fits(c); if (f) n++; return f; });
    say(n);
  };
  window.found = (what, ids) => { if (what === words.value.trim()) only(c => ids.includes(c.dataset.id)); };
  words.addEventListener('input', () => {
    const w = words.value.trim();
    if (w) location.href = 'redstar:find?' + encodeURIComponent(w); else only(() => true);
  });
  say(all);
  only(() => true);
})();

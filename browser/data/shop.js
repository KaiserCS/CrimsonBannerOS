// SPDX-License-Identifier: GPL-3.0-or-later
// The store's page (pages.vala), over the covers home.js flips: what the one in front is, adding it, and finding another.
// `states` comes from the browser, now and whenever it changes: which are here, on the way, or have a newer version.
(function () {
  'use strict';
  document.body.classList.add('shop');
  const flow = document.querySelector('.flow'), facts = document.querySelector('.about dl'), [main, more] = document.querySelectorAll('.about .key');
  const words = document.querySelector('.find [type=search]'), kind = document.querySelector('.find select'), free = document.querySelector('.find [type=checkbox]'), trial = document.querySelector('.find .trial');
  const count = document.querySelector('.count'), title = document.querySelector('.now a');
  let front = null, now = {};

  const keys = () => {
    if (!front) return;
    const id = front.dataset.id, state = now[id] || '';
    main.textContent = { '': 'Add', getting: 'Getting it…', added: 'Added', update: 'Update', waiting: 'Review' }[state];
    main.setAttribute('aria-label', main.textContent + ': ' + front.title);
    main.classList.toggle('done', state === 'added');
    if (state === 'getting') { main.setAttribute('aria-disabled', 'true'); main.removeAttribute('href'); }
    else { main.removeAttribute('aria-disabled'); main.href = state === 'added' ? 'redstar:manage?' + id : 'redstar:get?' + id; }
  };
  const about = () => {
    facts.parentNode.style.visibility = front ? '' : 'hidden';
    if (!front) { title.textContent = 'Nothing like that here'; return; }
    title.removeAttribute('href');
    const d = front.dataset;
    facts.replaceChildren(...[['From', d.by], ['Kind', d.kind], ['Licence', d.licence ? d.licence + ', free software' : 'Not free software'], ['Version', d.version], ['Size', d.size], ['Known faults', d.fault]].filter(([, v]) => v).map(([k, v]) => {
      const row = document.createElement('div'), t = document.createElement('dt'), w = document.createElement('dd');
      t.textContent = k;
      w.textContent = v;
      if (k === 'Known faults') row.className = 'fault';
      row.append(t, w);
      return row;
    }));
    more.href = d.page;
    keys();
  };
  flow.addEventListener('front', e => { front = e.detail; about(); });
  // a press on the one in front goes to its keys
  flow.addEventListener('click', e => { if (!e.defaultPrevented) { e.preventDefault(); main.focus(); } });

  const find = () => {
    const w = words.value.trim().toLowerCase();
    let n = 0;
    showOnly(c => {
      const d = c.dataset, fits = (!kind.value || d.kind === kind.value) && (!free.checked || d.licence) && (!trial || !trial.checked || d.fault) && (c.title + ' ' + d.site + ' ' + d.by + ' ' + d.kind).toLowerCase().includes(w);
      if (fits) n++;
      return fits;
    });
    count.textContent = n === 1 ? '1 extension' : n + ' extensions';
  };
  for (const x of [words, kind, free, trial]) if (x) x.addEventListener('input', find);

  window.states = s => {
    now = s;
    for (const c of flow.querySelectorAll('.cover')) {
      const state = s[c.dataset.id];
      if (state) c.parentNode.dataset.state = state; else delete c.parentNode.dataset.state;
    }
    keys();
  };
  find();
})();

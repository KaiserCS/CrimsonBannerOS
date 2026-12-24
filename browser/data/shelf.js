// SPDX-License-Identifier: GPL-3.0-or-later
// A shelf's page (pages.vala), over the covers home.js flips: the note on the one in front, and opening it.
(function () {
  'use strict';
  const flow = document.querySelector('.flow');
  if (!flow) return;
  document.body.classList.add('shop', 'library');
  const note = document.querySelector('.about .words'), open = document.querySelector('.about .main');
  flow.addEventListener('front', e => {
    const c = e.detail;
    note.textContent = c.dataset.note;
    open.href = c.href;
    open.setAttribute('aria-label', 'Open: ' + c.title);
  });
  showOnly(() => true);
})();

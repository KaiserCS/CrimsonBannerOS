// SPDX-License-Identifier: GPL-3.0-or-later
// Typing on the page itself. It runs in a world of its own beside the page being made, never in the site: every change is told to
// Site Builder (canvas.vala), which keeps it and draws the page again. A word is known by its part, its entry and its field, and `round`
// says which drawing of the page it was typed on, so nothing typed on an old one lands in the wrong place.
(() => {
  let round = 0, picked = -1, typing = null;
  const tell = (what, more = {}) => window.webkit.messageHandlers.builder.postMessage(JSON.stringify({ what, round, ...more }));
  const partOf = (e) => e.closest?.('[data-part]');
  const place = (e) => ({ part: +(partOf(e)?.dataset.part ?? -1), entry: +(e.dataset.entry ?? e.closest('[data-in]')?.dataset.in ?? -1), key: e.dataset.key ?? '' });
  const long = (e) => 'raw' in e.dataset;
  const words = (e) => {
    // (a line's end is a <br> or a new line, as WebKit has it; the one it keeps at the very end isn't a line)
    const t = e.innerText.replace(/\u00a0/g, ' ').replace(/\r/g, '');
    return long(e) ? t.replace(/\n$/, '') : t.replace(/\n/g, ' ');
  };
  const mark = (e) => e.classList.toggle('empty', e.textContent.trim() === '');

  const tools = document.createElement('div');
  tools.className = 'tools';
  tools.setAttribute('role', 'toolbar');
  const keys = {};
  for (const [act, name] of [['up', 'Move up'], ['down', 'Move down'], ['add', 'Add below'], ['remove', 'Remove']]) {
    const b = keys[act] = document.createElement('button');
    b.textContent = name;
    b.addEventListener('click', (ev) => { ev.stopPropagation(); tell(act, { part: picked }); });
    tools.append(b);
  }

  // where the picked part's keys are: over its top right corner, inside the window
  const put = () => {
    const e = document.querySelector('[data-part].picked');
    if (!e) { tools.remove(); return; }
    document.body.append(tools);
    tools.setAttribute('aria-label', 'This part: ' + e.dataset.name);
    keys.up.disabled = +e.dataset.part === 0;
    keys.down.disabled = +e.dataset.part === document.querySelectorAll('[data-part]').length - 1;
    const r = e.getBoundingClientRect(), b = document.body.getBoundingClientRect();
    tools.style.top = Math.max(4 - b.top, r.top - b.top - tools.offsetHeight - 14) + 'px';
    tools.style.left = Math.max(4, r.right - b.left - tools.offsetWidth) + 'px';
  };
  const pick = (n) => {
    picked = n;
    for (const e of document.querySelectorAll('[data-part]')) e.classList.toggle('picked', +e.dataset.part === n);
    put();
  };

  window.builder = {
    /// The page, drawn again.
    show(html, now, part, to) {
      const at = scrollY;
      typing = null;
      // a player whose file is the same stays, where it was in it, and its file needn't be brought in again (browser/data/site-media.js)
      const players = new Map([...document.querySelectorAll('[data-file]')].map((e) => [e.dataset.file, e]));
      document.body.innerHTML = html;
      for (const e of document.querySelectorAll('[data-file]')) {
        const old = players.get(e.dataset.file);
        if (!old || old.localName !== e.localName) continue;
        players.delete(e.dataset.file);
        old.setAttribute('aria-label', e.getAttribute('aria-label'));
        e.replaceWith(old);
      }
      round = now;
      for (const e of document.querySelectorAll('[data-key]')) {
        e.contentEditable = 'plaintext-only';
        e.setAttribute('role', 'textbox');
        e.setAttribute('aria-label', e.dataset.label);
        if (long(e)) e.setAttribute('aria-multiline', 'true');
        mark(e);
      }
      const main = document.querySelector('main');
      if (main && !main.querySelector('[data-part]')) main.insertAdjacentHTML('beforeend', '<p class="nothing">This page is empty. Choose Add a part to begin.</p>');
      pick(part);
      scrollTo(0, at);
      if (to) this.go(part);
    },
    pick(part, to) { pick(part); if (to) this.go(part); },
    go(part) { document.querySelector(`[data-part="${part}"]`)?.scrollIntoView({ block: 'nearest' }); put(); },
    /// Puts the writer in a field, for the tests and after a part is added.
    write(part, entry, key) { document.querySelector(`[data-part="${part}"] [data-entry="${entry}"][data-key="${key}"]`)?.focus(); }
  };

  document.addEventListener('mousedown', (ev) => {
    const e = ev.target.closest?.('[data-key]');
    if (!e || e === typing || !long(e) || ev.button !== 0) return;
    // its plain words take the place of the page's before the pointer finds its letter among them
    ev.preventDefault();
    e.focus();
    const r = document.caretRangeFromPoint(ev.clientX, ev.clientY);
    if (r && e.contains(r.startContainer)) getSelection().setBaseAndExtent(r.startContainer, r.startOffset, r.startContainer, r.startOffset);
  });
  document.addEventListener('focusin', (ev) => {
    const e = ev.target;
    if (!e.dataset?.key || e === typing) return;
    typing = e;
    if (long(e)) { e.classList.add('typing'); e.textContent = e.dataset.raw; }
    const p = place(e);
    pick(p.part);
    tell('pick', p);
  });
  document.addEventListener('focusout', (ev) => {
    if (ev.target !== typing) return;
    const e = typing;
    typing = null;
    // back to how readers see it
    if (e.isConnected) tell('left');
  });
  document.addEventListener('input', (ev) => {
    const e = ev.target;
    if (!e.dataset?.key) return;
    const text = words(e);
    if (long(e)) e.dataset.raw = text;
    mark(e);
    put();
    tell('type', { ...place(e), text });
  });
  document.addEventListener('keydown', (ev) => {
    const e = ev.target;
    if (e.dataset?.key && ((ev.key === 'Enter' && !long(e)) || ev.key === 'Escape')) { ev.preventDefault(); e.blur(); }
    else if (e.dataset?.key && ev.ctrlKey && (ev.key === 'z' || ev.key === 'Z' || ev.key === 'y')) {
      // one undo for the page and the forms
      ev.preventDefault();
      tell(ev.key === 'y' || ev.shiftKey ? 'redo' : 'undo');
    }
  });
  document.addEventListener('click', (ev) => {
    // a link or a notice's headline is to be changed here, not followed
    if (ev.target.closest?.('a, summary')) ev.preventDefault();
    if (tools.contains(ev.target)) return;
    const p = partOf(ev.target);
    if (ev.target.closest?.('[data-key]')) return;          // (focusin says so)
    if (p) { pick(+p.dataset.part); tell('pick', { part: picked, entry: +(ev.target.closest('[data-in]')?.dataset.in ?? -1), key: '' }); }
    else if (ev.target.closest?.('.banner')) { pick(-1); tell('banner'); }
  });
  document.addEventListener('dragstart', (ev) => ev.preventDefault());
  document.addEventListener('drop', (ev) => ev.preventDefault());
  addEventListener('resize', put);
  tell('ready');
})();

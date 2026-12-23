// SPDX-License-Identifier: GPL-3.0-or-later
// Finds the boxes on a page where someone signs in, for saved passwords (passwords.vala). It runs in a script world of its own,
// which the page can't reach, and only in the page itself, not in frames. It's told a password only once the person has chosen it.
(function () {
  'use strict';
  const door = webkit.messageHandlers.crimson_password, origin = location.origin;
  const tell = (op, more) => door.postMessage(JSON.stringify({ op, site: origin, ...more }));
  const was = new WeakSet();                    // boxes that were for a password, before a "show" button made them plain
  let last = null, watching = 0, filling = false;

  const seen = e => e.isConnected && e.getClientRects().length > 0 && getComputedStyle(e).visibility !== 'hidden';
  const hint = e => ' ' + (e.getAttribute('autocomplete') || '').toLowerCase() + ' ';
  const secret = e => e instanceof HTMLInputElement && (e.type === 'password' || was.has(e));
  const plain = e => e instanceof HTMLInputElement && !was.has(e) && /^(text|email|tel|number)$/.test(e.type);
  const around = e => e.form || e.getRootNode();
  const inputs = where => [...where.querySelectorAll('input')].filter(e => !e.form || e.form === where || where.nodeType !== 1);
  const secrets = where => inputs(where).filter(e => secret(e) && seen(e));

  /** Which of the password boxes there holds the one to keep: the new one, where someone is changing it. */
  function kept(where) {
    const all = secrets(where), fresh = all.filter(e => hint(e).includes(' new-password '));
    if (fresh.length) return fresh[0];
    return all.length > 1 ? all[1] : all[0];
  }
  /** One for a password that doesn't exist yet: nothing saved belongs there. */
  function fresh(e) {
    if (hint(e).includes(' new-password ')) return true;
    const all = secrets(around(e));
    return !hint(e).includes(' current-password ') && all.length > 1 && all.indexOf(e) > 0;
  }
  function name(where, before) {
    const all = inputs(where), told = all.filter(e => plain(e) && hint(e).includes(' username '));
    if (told.length) return told.find(seen) || told[0];
    const at = before ? all.indexOf(before) : all.length;
    return all.slice(0, at).filter(e => plain(e) && seen(e) && !hint(e).includes(' one-time-code ')).pop() || null;
  }
  /** A box for the name on its own, where a site asks for the password on the next page. */
  function alone(e) {
    return plain(e) && (/ (username|webauthn) /.test(hint(e)) || !secrets(around(e)).length
      && /user|log-?in|sign-?in|account|identif/i.test([e.name, e.id, e.form && e.form.id, e.form && e.form.getAttribute('action')].join(' ')));
  }
  function signs_in(e) {
    if (secret(e)) return !fresh(e);
    const first = plain(e) && secrets(around(e))[0];
    return first ? !fresh(first) && name(around(e), first) === e : alone(e);
  }

  function at(e) {
    if (!(e instanceof HTMLInputElement)) return;
    if (e.type === 'password') was.add(e);
    if (e.disabled || e.readOnly || !signs_in(e)) return;
    last = e;
    if (filling) return;
    const r = e.getBoundingClientRect(), v = visualViewport;
    tell('at', { x: (r.x - v.offsetLeft) * v.scale, y: (r.y - v.offsetTop) * v.scale, wide: r.width * v.scale, high: r.height * v.scale });
  }

  /** What was typed is on its way to the site. */
  function sent(where) {
    const box = kept(where);
    if (!box) {
      const who = inputs(where).find(e => e.value && alone(e));
      if (who) tell('named', { user: who.value });
      return;
    }
    if (!box.value) return;
    const who = name(where, secrets(where)[0]);
    tell('sent', { user: who ? who.value : '', password: box.value });
    // a page that signs in without leaving takes the box away when it worked
    clearInterval(watching);
    let left = 40;
    watching = setInterval(() => {
      if (seen(box) && --left > 0) return;
      clearInterval(watching);
      if (left > 0) tell('gone');
    }, 400);
  }

  const target = e => e.composedPath()[0];
  addEventListener('focusin', e => at(target(e)), true);
  addEventListener('pointerup', e => { if (e.isTrusted && target(e) === last) at(last); }, true);
  addEventListener('focusout', e => { if (target(e) === last) tell('away'); }, true);
  addEventListener('scroll', () => { if (last) tell('away'); }, { capture: true, passive: true });
  addEventListener('input', e => { if (e.isTrusted && target(e) === last) tell('away'); }, true);
  addEventListener('submit', e => sent(e.target), true);
  addEventListener('keydown', e => {
    const box = target(e);
    if (e.isTrusted && e.key === 'Enter' && box instanceof HTMLInputElement && (secret(box) || alone(box))) sent(around(box));
  }, true);
  addEventListener('click', e => {
    const key = e.isTrusted && target(e) instanceof Element && target(e).closest('button, input[type=submit], input[type=button], input[type=image], [role=button]');
    if (key && key.type !== 'reset') sent(key.form || key.getRootNode());
  }, true);
  addEventListener('load', () => setTimeout(() => tell('here', { asks: secrets(document).length > 0 }), 700));

  function put(box, value) {
    if (!box || box.disabled || box.readOnly) return;
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(box, value);
    for (const kind of ['input', 'change']) box.dispatchEvent(new Event(kind, { bubbles: true, composed: true }));
  }

  /** Puts in what the person chose. `site` is what it was saved for: any other page gets nothing. */
  globalThis.crimsonFill = (site, user, password) => {
    if (site !== origin || !last || !last.isConnected || !signs_in(last)) return 'no box';
    const where = around(last), to = last.form && last.form.action;
    if (origin.startsWith('https:') && typeof to === 'string' && to.startsWith('http:')) return 'not encrypted';
    const box = secret(last) ? last : secrets(where)[0], who = secret(last) ? name(where, last) : last;
    if (user && who && seen(who)) put(who, user);
    if (box) { was.add(box); put(box, password); filling = true; box.focus(); filling = false; }
    return box ? 'password' : 'name';
  };
})();

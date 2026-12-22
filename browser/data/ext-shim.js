// SPDX-License-Identifier: GPL-3.0-or-later
// The part of the standard extension API (`browser`, and `chrome` with callbacks) that Crimson Online offers. It runs
// before an extension's own scripts, in the extension's own world, and holds no authority: every answer comes from the
// browser through `door`, which checks what's asked (extensions.vala). WebKit's own runner replaces it when there is one.
(function (door, info) {
  'use strict';
  const handler = webkit.messageHandlers[door], content = info.kind === 'content';
  let lastError;
  const ask = async (api, ...args) => {
    const text = await handler.postMessage(JSON.stringify({ api, args }));
    return text === '' ? undefined : JSON.parse(text);
  };
  // promises, or a callback last as Chrome has it
  const both = fn => (...args) => {
    const cb = typeof args[args.length - 1] === 'function' ? args.pop() : null;
    const p = (async () => fn(...args))();
    if (!cb) return p;
    p.then(v => cb(v), e => { lastError = { message: String(e && e.message || e) }; try { cb(); } finally { lastError = undefined; } });
  };
  const events = {};
  const event = name => {
    const list = events[name] = [];
    return {
      addListener(f) { if (typeof f === 'function' && !list.includes(f)) list.push(f); },
      removeListener(f) { const i = list.indexOf(f); if (i >= 0) list.splice(i, 1); },
      hasListener: f => list.includes(f), hasListeners: () => list.length > 0,
    };
  };
  const run = (name, args) => { for (const f of [...events[name] || []]) try { f(...args); } catch (e) { console.error(e); } };

  // a message for this context. 0 when nobody listens; else the answer goes back by its token, once: a value, what went
  // wrong, or that nobody has anything to say
  const hear = (text, sender, token) => {
    const list = [...events.message];
    if (!list.length) return 0;
    let settled = false, waiting = 0;
    const answer = (value, failed) => {
      if (settled) return;
      settled = true;
      ask('answer', token, failed ? String(value && value.message || value) : value, !!failed).catch(() => {});
    };
    for (const f of list) {
      let held = false;
      try {
        const r = f(JSON.parse(text), sender, v => answer(v));
        if (r === true) held = true;
        else if (r && typeof r.then === 'function') { held = true; r.then(v => answer(v), e => answer(e, true)); }
      } catch (e) { console.error(e); }
      if (held) waiting++;
    }
    if (!waiting && !settled) { settled = true; ask('answer', token, null, false, true).catch(() => {}); }
    return list.length;
  };
  Object.defineProperty(globalThis, '__crimson', { value: Object.freeze({
    hear: (text, sender, token) => hear(text, JSON.parse(sender), token),
    tell: (name, text) => { run(name, JSON.parse(text)); return true; },
  }) });

  const area = name => {
    const changed = event('storage.' + name);
    return {
      get: both(async keys => {
        if (keys === undefined || keys === null) return ask('storage.get', name, null);
        const fallback = typeof keys === 'object' && !Array.isArray(keys) ? keys : {};
        const found = await ask('storage.get', name, typeof keys === 'string' ? [keys] : Array.isArray(keys) ? keys : Object.keys(keys));
        return { ...fallback, ...found };
      }),
      set: both(items => ask('storage.set', name, items)),
      remove: both(keys => ask('storage.remove', name, [].concat(keys))),
      clear: both(() => ask('storage.clear', name)),
      onChanged: changed,
    };
  };

  const url = path => info.base + String(path).replace(/^\/+/, '');
  const message = (name, subs) => {
    const own = { '@@extension_id': info.id, '@@ui_locale': info.language.replace('-', '_'), '@@bidi_dir': 'ltr' };
    if (name in own) return own[name];
    const m = info.messages && info.messages[String(name).toLowerCase()];
    if (!m) return '';
    const given = subs === undefined ? [] : [].concat(subs);
    const fill = s => s.replace(/\$(\$|[1-9])/g, (all, n) => n === '$' ? '$' : given[n - 1] === undefined ? '' : String(given[n - 1]));
    const named = {};
    for (const k in m.placeholders || {}) named[k.toLowerCase()] = m.placeholders[k].content || '';
    return fill(String(m.message).replace(/\$([a-z0-9_@]+)\$/gi, (all, k) => k.toLowerCase() in named ? named[k.toLowerCase()] : all));
  };

  const runtime = {
    id: info.id,
    get lastError() { return lastError; },
    getManifest: () => JSON.parse(JSON.stringify(info.manifest)),
    getURL: url,
    getPlatformInfo: both(async () => ({ os: 'linux' })),
    // (id, message) as well as (message): only to itself
    sendMessage: both((...a) => {
      if (a.length > 1 && typeof a[0] === 'string') { if (a[0] !== info.id) throw new Error('Extensions can\'t message each other'); a.shift(); }
      return ask('runtime.send', a[0]);
    }),
    onMessage: event('message'), onInstalled: event('installed'), onStartup: event('startup'),
    openOptionsPage: both(() => ask('runtime.options')),
  };
  const storage = { local: area('local'), sync: area('sync'), onChanged: event('storage') };
  const api = { runtime, storage, i18n: { getMessage: message, getUILanguage: () => info.language, getAcceptLanguages: both(async () => [info.language]) } };

  if (!content) {
    const may = new Set(info.manifest.permissions || []);
    storage.session = area('session');
    api.tabs = {
      TAB_ID_NONE: -1,
      query: both((q = {}) => ask('tabs.query', q)),
      get: both(id => ask('tabs.get', id)),
      create: both((o = {}) => ask('tabs.create', { ...o, url: o.url && new URL(o.url, info.base).href })),
      update: both((id, o) => ask('tabs.update', o === undefined ? null : id, o === undefined ? id : o)),
      reload: both(id => ask('tabs.reload', id === undefined ? null : id)),
      remove: both(ids => ask('tabs.remove', [].concat(ids))),
      sendMessage: both((id, m) => ask('tabs.send', id, m)),
      onUpdated: event('tabs.updated'), onActivated: event('tabs.activated'), onRemoved: event('tabs.removed'),
    };
    api.permissions = {
      contains: both((p = {}) => ask('permissions.contains', p)),
      getAll: both(() => ask('permissions.all')),
    };
    if (info.manifest.action) api.action = {
      setBadgeText: both(o => ask('action.badge', String(o && o.text || ''))),
      setTitle: both(o => ask('action.title', String(o && o.title || ''))),
      onClicked: event('clicked'),
    };
    if (may.has('scripting')) {
      const inject = (o, css) => {
        const t = o.target || {};
        if (t.allFrames || t.frameIds) throw new Error('Only the page itself, not its frames');
        if (o.world === 'MAIN') throw new Error('Scripts run in the extension\'s own world only');
        const text = css ? o.css : o.func ? '(' + o.func + ')' : undefined;
        return ask(css ? 'scripting.css' : 'scripting.run', t.tabId, text === undefined ? null : text, o.files || [], JSON.stringify(o.args || []));
      };
      api.scripting = { executeScript: both(o => inject(o, false)), insertCSS: both(o => inject(o, true)) };
    }
    if (may.has('alarms') && info.kind === 'background') {
      const set = new Map(), ring = event('alarm');
      const wait = a => { a.timer = setTimeout(() => {
        const seen = { name: a.name, scheduledTime: a.scheduledTime, ...a.periodInMinutes && { periodInMinutes: a.periodInMinutes } };
        if (a.periodInMinutes) { a.scheduledTime += a.periodInMinutes * 60000; wait(a); } else set.delete(a.name);
        run('alarm', [seen]);
      }, Math.min(2 ** 31 - 1, Math.max(0, a.scheduledTime - Date.now()))); };
      const clear = name => { const a = set.get(name); if (a) clearTimeout(a.timer); return set.delete(name); };
      const plain = a => a && { name: a.name, scheduledTime: a.scheduledTime, periodInMinutes: a.periodInMinutes };
      api.alarms = {
        create: both((name, o) => {
          if (typeof name !== 'string') { o = name; name = ''; }
          const first = o.delayInMinutes === undefined ? o.periodInMinutes : o.delayInMinutes;
          clear(name);
          const a = { name, periodInMinutes: o.periodInMinutes && Math.max(0.5, o.periodInMinutes), scheduledTime: o.when || Date.now() + Math.max(0.5, first || 0) * 60000 };
          set.set(name, a);
          wait(a);
        }),
        clear: both((name = '') => clear(name)), clearAll: both(() => { const n = set.size; for (const k of [...set.keys()]) clear(k); return n > 0; }),
        get: both((name = '') => plain(set.get(name))), getAll: both(() => [...set.values()].map(plain)), onAlarm: ring,
      };
    }
  }
  globalThis.browser = globalThis.chrome = api;
})

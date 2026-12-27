// SPDX-License-Identifier: GPL-3.0-or-later
// The part of the standard extension API (`browser`, and `chrome` with callbacks) that Crimson Online offers. It runs
// before an extension's own scripts, in the extension's own world, and holds no authority: every answer comes from the
// browser through `door`, which checks what's asked (extensions.vala). WebKit's own runner replaces it when there is one.
//
// info.kind is where it runs: 'background', 'page' (any other of its own), 'content' (among a page's scripts, in a world
// apart) or 'frame' (a page of its own inside somebody's page, which can do what 'content' can). Extensions made for
// Firefox and Chrome find the older names here as well, and what isn't offered says so when it's used.
(function (door, info) {
  'use strict';
  // newer than WebKit: what code made for `using` looks for. Bitwarden can't finish signing in without
  for (const n of ['dispose', 'asyncDispose']) if (!Symbol[n]) Object.defineProperty(Symbol, n, { value: Symbol('Symbol.' + n) });
  const framed = info.kind === 'frame', content = framed || info.kind === 'content';
  const handler = framed ? null : webkit.messageHandlers[door], get = framed && fetch.bind(globalThis);
  // (one of them shuts these off from its own scripts once it has begun)
  const { URL, FileReader, fetch: fetch_it, crypto, setTimeout, clearTimeout, console } = globalThis;
  let lastError, request = async () => '{}';
  const ask = async (api, ...args) => {
    let text;
    if (framed) {
      text = await (await get(info.base + '_crimson_door', { method: 'POST', body: JSON.stringify({ key: info.key, api, args }) })).text();
      if (text[0] !== '+') throw new Error(text.slice(1));
      text = text.slice(1);
    } else text = await handler.postMessage(JSON.stringify({ api, args }));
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
  const listeners = list => ({
    addListener(f) { if (typeof f === 'function' && !list.includes(f)) list.push(f); },
    removeListener(f) { const i = list.indexOf(f); if (i >= 0) list.splice(i, 1); },
    hasListener: f => list.includes(f), hasListeners: () => list.length > 0,
  });
  const event = name => listeners(events[name] = events[name] || []);
  const call = (list, ...args) => { for (const f of [...list]) try { f(...args); } catch (e) { console.error(e); } };
  const run = (name, args) => call(events[name] || [], ...args);

  // what isn't offered: an event that never comes, and a call that fails and says why. Each says so once in the console
  const said = new Set();
  const lacking = name => { if (!said.has(name)) { said.add(name); console.info('Crimson Online doesn\'t offer ' + name); } };
  const never = name => ({ ...listeners([]), addListener() { lacking(name); } });
  const refuses = name => both(() => { lacking(name); throw new Error('Crimson Online doesn\'t offer ' + name); });
  const nothing = v => both(() => v);

  // a line held open: this end's names for it, or a promise of them
  const port = (names, name, sender, as_text) => {
    const heard = [], ended = [];
    let open = true, id, end;
    const over = () => { if (open) { open = false; call(ended, p); } };
    const p = { name: name || '', error: null, ...sender && { sender }, onMessage: listeners(heard), onDisconnect: listeners(ended),
      postMessage(m) {
        if (!open) throw new Error('Attempting to use a disconnected port object');
        const copy = JSON.parse(JSON.stringify(m === undefined ? null : m));
        last = last.then(() => ask('port.post', id, end, copy)).catch(() => {});
      },
      disconnect() { if (open) { open = false; last.then(() => ask('port.close', id, end)).catch(() => {}); } } };
    let last = Promise.resolve(names).then(got => { [id, end] = got; listen(); });
    last.catch(e => { lastError = p.error = { message: String(e && e.message || e) }; try { over(); } finally { lastError = undefined; } });
    const listen = async () => {
      try { for (let got; open && (got = await ask('port.next', id, end));) for (const m of got) if (open) call(heard, as_text ? JSON.parse(m) : m, p); } catch (e) { }
      over();
    };
    return p;
  };
  // a script in a frame says which page it's in: the browser can't tell
  const where = () => info.kind === 'content' && globalThis !== top ? { frame: location.href } : {};

  // a message for this context. 0 when nobody listens; else the answer goes back by its token, once: a value, what went
  // wrong, or that nobody has anything to say. `frame` is the name a script in a frame goes by
  const hear = (text, sender, token, frame) => {
    const list = [...events.message];
    if (!list.length) return 0;
    let settled = false, waiting = 0;
    const answer = (value, failed) => {
      if (settled) return;
      settled = true;
      ask('answer', token, failed ? String(value && value.message || value) : value, !!failed, false, frame).catch(() => {});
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
    if (!waiting && !settled) { settled = true; ask('answer', token, null, false, true, frame).catch(() => {}); }
    return list.length;
  };
  const knock = (line, end, name, from) => { const list = events.connect; if (list.length) call(list, port([line, end], name, JSON.parse(from))); return list.length; };
  Object.defineProperty(globalThis, '__crimson', { value: Object.freeze({
    hear: (text, sender, token) => hear(text, JSON.parse(sender), token),
    request: text => request(text),
    knock,
    tell: (name, text) => { run(name, JSON.parse(text)); return true; },
    alarms: async (name, text) => JSON.stringify(await api.alarms[name](...JSON.parse(text))),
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
      getKeys: both(async () => Object.keys(await ask('storage.get', name, null))),
      getBytesInUse: both(async keys => { const o = await ask('storage.get', name, keys === undefined || keys === null ? null : [].concat(keys)); return Object.entries(o).reduce((n, [k, v]) => n + k.length + JSON.stringify(v).length, 0); }),
      setAccessLevel: both(o => ask('storage.open', name, !!o && o.accessLevel === 'TRUSTED_AND_UNTRUSTED_CONTEXTS')),
      QUOTA_BYTES: 10485760, QUOTA_BYTES_PER_ITEM: 10485760, MAX_ITEMS: 1e6, MAX_WRITE_OPERATIONS_PER_MINUTE: 1e6, MAX_WRITE_OPERATIONS_PER_HOUR: 1e6,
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
    for (const k in m.placeholders || {}) named[k.toLowerCase()] = (m.placeholders[k] || {}).content || '';
    return fill(String(m.message).replace(/\$([a-z0-9_@]+)\$/gi, (all, k) => k.toLowerCase() in named ? named[k.toLowerCase()] : all));
  };

  // names from _locales in the manifest too
  const named = o => { for (const k in o) if (typeof o[k] === 'string') o[k] = o[k].replace(/^__MSG_(\w+)__$/, (all, n) => message(n) || all); else if (o[k] && typeof o[k] === 'object') named(o[k]); return o; };
  const runtime = {
    id: info.id,
    get lastError() { return lastError; },
    getManifest: () => named(JSON.parse(JSON.stringify(info.manifest))),
    getURL: url,
    getPlatformInfo: both(async () => ({ os: 'linux', arch: 'x86-64', nacl_arch: 'x86-64' })),
    // (id, message) as well as (message): only to itself
    sendMessage: both((...a) => {
      if (a.length > 1 && a[0] == null) a.shift();
      else if (a.length > 1 && typeof a[0] === 'string' || a.length > 2) { if (a[0] && a[0] !== info.id) throw new Error('Extensions can\'t message each other'); a.shift(); }
      return ask('runtime.send', a[0], where());
    }),
    onMessage: event('message'), onInstalled: event('installed'), onStartup: event('startup'),
    openOptionsPage: both(() => ask('runtime.options')),
    connect: (...a) => {
      if (typeof a[0] === 'string' && a.shift() !== info.id) throw new Error('Extensions can\'t connect to each other');
      const name = a[0] && a[0].name || '';
      return port(ask('port.open', name, null, where()), name);
    },
    onConnect: event('connect'),
    onMessageExternal: never('messages from sites and other extensions'), onConnectExternal: never('messages from sites and other extensions'),
  };
  const storage = { local: area('local'), sync: area('sync'), session: area('session'), onChanged: event('storage'),
    managed: { get: both(k => typeof k === 'object' && k && !Array.isArray(k) ? k : {}), onChanged: listeners([]) },       // set by an administrator: there is none
    AccessLevel: { TRUSTED_CONTEXTS: 'TRUSTED_CONTEXTS', TRUSTED_AND_UNTRUSTED_CONTEXTS: 'TRUSTED_AND_UNTRUSTED_CONTEXTS' } };
  const api = { runtime, storage, i18n: { getMessage: message, getUILanguage: () => info.language, getAcceptLanguages: both(async () => [info.language]), detectLanguage: nothing({ isReliable: false, languages: [] }) },
    extension: { getURL: url, inIncognitoContext: false } };

  // Pages with rules about scripts turn away the extension's too, which other browsers let by. The browser runs those the
  // manifest opens to pages. A script in a frame, and a module, stay turned away.
  if (content && !framed && globalThis === top) {
    const refused = new Map(), given = new Set(), bare = u => u.split('#')[0];
    addEventListener('securitypolicyviolation', e => {
      const at = e.blockedURI;
      if (!e.isTrusted || e.disposition !== 'enforce' || !/^script-src/.test(e.effectiveDirective) || !at.startsWith(info.base)) return;
      // each of a page's rules that turns it away says so: it still runs once for each time it was added
      if (!refused.has(at)) refused.set(at, { by: {}, ran: 0 });
      const r = refused.get(at), n = r.by[e.originalPolicy] = (r.by[e.originalPolicy] || 0) + 1;
      if (n <= r.ran) return;
      r.ran = n;
      const s = [...document.scripts].find(s => bare(s.src) === at && !given.has(s));
      if (s) given.add(s);
      if (s && s.type === 'module') return;
      ask('page.script', new URL(at).pathname).then(() => 'load', () => 'error').then(came => { if (s) s.dispatchEvent(new Event(came)); });
    }, true);
    // the element hears how that went instead
    addEventListener('error', e => { if (e.isTrusted && given.has(e.target) && e.target.type !== 'module') e.stopImmediatePropagation(); }, true);
  }

  if (!content) {
    const may = new Set(info.may), lacks = new Set(info.lacks), optional = new Set(info.manifest.optional_permissions || []);
    // what may be asked for later is here from the start, and refused by the browser until then
    const has = (...names) => names.some(n => may.has(n) || optional.has(n));
    const url_of = u => new URL(u, info.base).href;
    Object.assign(runtime, {
      onInstalled: event('installed'), onUpdateAvailable: listeners([]), onSuspend: listeners([]), onSuspendCanceled: listeners([]), requestUpdateCheck: nothing({ status: 'no_update' }),
      OnInstalledReason: { INSTALL: 'install', UPDATE: 'update', CHROME_UPDATE: 'chrome_update', SHARED_MODULE_UPDATE: 'shared_module_update' }, PlatformOs: { LINUX: 'linux', MAC: 'mac', WIN: 'win' },
      ContextType: { TAB: 'TAB', POPUP: 'POPUP', BACKGROUND: 'BACKGROUND', OFFSCREEN_DOCUMENT: 'OFFSCREEN_DOCUMENT', SIDE_PANEL: 'SIDE_PANEL' },
      setUninstallURL: nothing(), onUserScriptMessage: never('messages from user scripts'), onUserScriptConnect: never('messages from user scripts'), reload: () => { ask('runtime.restart').catch(() => {}); },
      getContexts: both(async f => (!f || !f.contextTypes || f.contextTypes.includes('OFFSCREEN_DOCUMENT')) && has('offscreen') && await ask('hidden.is') ? [{ contextType: 'OFFSCREEN_DOCUMENT', documentUrl: '' }] : []),
      connectNative: name => port(ask('program.open', name), name, undefined, true),
      // a program of its own for each message, which ends when it has answered
      sendNativeMessage: both((name, message) => new Promise((done, failed) => {
        const p = runtime.connectNative(name);
        p.onMessage.addListener(m => { done(m); p.disconnect(); });
        p.onDisconnect.addListener(() => failed(new Error(p.error ? p.error.message : 'The program ended without an answer')));
        p.postMessage(message);
      })),
    });
    // its window, when its pages use that (ext-windows.c)
    const backing = globalThis.__crimson_window && __crimson_window(info.kind === 'background' ? globalThis : undefined);
    delete globalThis.__crimson_window;
    if (info.firefox) runtime.getBrowserInfo = nothing({ name: 'Firefox', vendor: 'Mozilla', version: '140.0', buildID: '20250101000000' });
    Object.assign(api.extension, { getViews: () => [globalThis], isAllowedIncognitoAccess: nothing(false), isAllowedFileSchemeAccess: nothing(false),
      getBackgroundPage: () => { if (info.kind === 'background') return globalThis; if (backing) return backing; lacking('the background\'s window'); return null; } });
    runtime.getBackgroundPage = both(() => api.extension.getBackgroundPage());
    // one frame by its number, or null for the page and all of them
    const one_frame = o => o && typeof o.frameId === 'number' ? o.frameId : null;
    api.tabs = {
      TAB_ID_NONE: -1,
      query: both((q = {}) => ask('tabs.query', q)),
      get: both(id => ask('tabs.get', id)),
      create: both((o = {}) => ask('tabs.create', { ...o, url: o.url && url_of(o.url) })), MAX_CAPTURE_VISIBLE_TAB_CALLS_PER_SECOND: 2,
      // (window, options), or either alone
      captureVisibleTab: both((...a) => ask('tabs.capture', null, a.find(o => o && typeof o === 'object') || {})),
      captureTab: both((...a) => ask('tabs.capture', typeof a[0] === 'number' ? a[0] : null, a.find(o => o && typeof o === 'object') || {})),
      highlight: both(async o => { await ask('tabs.highlight', [].concat(o.tabs)[0]); return a_window(); }),
      move: both(async (ids, o) => { const moved = []; for (const id of [].concat(ids)) moved.push(await ask('tabs.move', id, o.index)); return Array.isArray(ids) ? moved : moved[0]; }),
      getZoom: both(id => ask('tabs.zoom', id === undefined ? null : id)),
      getCurrent: both(() => ask('tabs.current')), TAB_INDEX_NONE: -1, TabStatus: { LOADING: 'loading', COMPLETE: 'complete', UNLOADED: 'unloaded' }, MutedInfoReason: { USER: 'user', CAPTURE: 'capture', EXTENSION: 'extension' },
      UpdatePropertyName: { ATTENTION: 'attention', AUDIBLE: 'audible', DISCARDED: 'discarded', FAVICONURL: 'favIconUrl', HIDDEN: 'hidden', ISARTICLE: 'isarticle', MUTEDINFO: 'mutedInfo', PINNED: 'pinned', SHARINGSTATE: 'sharingState', STATUS: 'status', TITLE: 'title', URL: 'url' },
      getSelected: both(async () => (await ask('tabs.query', { active: true, currentWindow: true }))[0]),
      connect: (id, o) => port(ask('port.open', o && o.name || '', id, {}, one_frame(o)), o && o.name),
      update: both((id, o) => { if (o === undefined) [id, o] = [null, id]; return ask('tabs.update', id, { ...o, ...o.url && { url: url_of(o.url) } }); }),
      reload: both(id => ask('tabs.reload', id === undefined ? null : id)),
      remove: both(ids => ask('tabs.remove', [].concat(ids))),
      sendMessage: both((id, m, o) => ask('tabs.send', id, m, {}, one_frame(o))),
      onCreated: event('tabs.created'),
      onUpdated: event('tabs.updated'), onActivated: event('tabs.activated'), onRemoved: event('tabs.removed'),
    };
    const which = id => typeof id === 'number' ? id : null;
    Object.assign(api.tabs, { duplicate: both(id => ask('tabs.duplicate', id)), goBack: both(id => ask('tabs.back', which(id))), goForward: both(id => ask('tabs.forward', which(id))),
      setZoom: both((...a) => ask('tabs.enlarge', which(a.length > 1 ? a[0] : null), { to: +a[a.length - 1] })), getZoomSettings: nothing({ mode: 'automatic', scope: 'per-origin', defaultZoomFactor: 1 }),
      discard: nothing(), detectLanguage: nothing('und') });       // (the system decides what a tab at rest gives back)
    for (const n of ['group', 'ungroup']) api.tabs[n] = refuses('tabs.' + n);
    for (const n of ['onReplaced', 'onMoved', 'onAttached', 'onDetached', 'onHighlighted', 'onZoomChange']) api.tabs[n] = never('tabs.' + n);
    api.permissions = {
      contains: both((p = {}) => ask('permissions.contains', p)),
      getAll: both(() => ask('permissions.all')),
      request: both((p = {}) => ask('permissions.ask', p)), remove: both((p = {}) => ask('permissions.drop', p)), onAdded: event('permissions.added'), onRemoved: event('permissions.removed'),
    };

    const old = info.manifest.browser_action || info.manifest.page_action;
    if (info.manifest.action || old) {
      let badge = '', title;
      const a = {
        setBadgeText: both(o => ask('action.badge', badge = String(o && o.text || ''))), getBadgeText: both(() => badge),
        setTitle: both(o => ask('action.title', title = String(o && o.title || ''))), getTitle: both(() => title === undefined ? runtime.getManifest().name : title),
        setPopup: both(o => ask('action.popup', o && o.popup ? url_of(o.popup).slice(info.base.length) : '')), getPopup: nothing(''),
        onClicked: event('clicked'), isEnabled: nothing(true), getUserSettings: nothing({ isOnToolbar: true }), openPopup: both(() => ask('action.open')),
      };
      // the button keeps its own picture and colours
      for (const n of ['setIcon', 'setBadgeBackgroundColor', 'setBadgeTextColor', 'enable', 'disable', 'show', 'hide']) a[n] = nothing();
      if (info.manifest.action) api.action = a;
      if (info.manifest.browser_action) api.browserAction = a;
      if (info.manifest.page_action) api.pageAction = a;
    }

    // lists the browser keeps and acts on, changed one change at a time
    let turn = Promise.resolve();
    const keep = (kind, change) => { const next = turn.then(async () => { const list = await ask('kept.get', kind); return ask('kept.set', kind, change(list) || list); }); turn = next.catch(() => {}); return next; };
    const by_id = (kind, clean) => {
      const chosen = f => s => !f || !f.ids || f.ids.includes(s.id);
      return {
        add: both(list => keep(kind, all => { for (const s of [].concat(list)) { if (!s.id) throw new Error('A script needs an id'); if (all.some(o => o.id === s.id)) throw new Error('Duplicate script ID \'' + s.id + '\''); all.push(clean(s)); } })),
        update: both(list => keep(kind, all => { for (const s of [].concat(list)) { const o = all.find(o => o.id === s.id); if (!o) throw new Error('No script with ID \'' + s.id + '\''); Object.assign(o, clean(s)); } })),
        get: both(async f => (await turn, await ask('kept.get', kind)).filter(chosen(f))),
        remove: both(f => keep(kind, all => all.filter(s => !chosen(f)(s)))),
      };
    };
    const files = list => list && list.map(f => typeof f === 'string' ? f.replace(/^\/+/, '') : f.file ? { ...f, file: f.file.replace(/^\/+/, '') } : f);
    const tidy = s => ({ ...s, ...s.js && { js: files(s.js) }, ...s.css && { css: files(s.css) } });

    if (has('scripting')) {
      const inject = (o, css, off) => {
        const t = o.target || {};
        const frame = css && t.frameIds && !t.frameIds.includes(0) ? t.frameIds[0] : 0, frames = t.allFrames ? 'all' : t.frameIds || null;
        const f = o.func || o.function, text = css ? o.css : f ? '(' + f + ')' : undefined;
        return ask(css ? 'scripting.css' : 'scripting.run', t.tabId, text === undefined ? null : text, files(o.files) || [], css ? !!off : JSON.stringify(o.args || []), css ? frame : o.world === 'MAIN', css && o.origin === 'USER', frames);
      };
      const kept = by_id('scripts', tidy);
      if (!info.two || (info.manifest.permissions || []).includes('scripting')) api.scripting = {
        executeScript: both(o => inject(o, false)), insertCSS: both(o => inject(o, true)), removeCSS: both(o => inject(o, true, true)), ExecutionWorld: { ISOLATED: 'ISOLATED', MAIN: 'MAIN' },
        registerContentScripts: kept.add, updateContentScripts: kept.update, getRegisteredContentScripts: kept.get, unregisterContentScripts: kept.remove,
      };
      if (info.two) {
        const put = (css, off) => both(async (...a) => {
          const o = a.pop() || {}, id = typeof a[0] === 'number' ? a[0] : -1;
          const got = await ask(css ? 'scripting.css' : 'scripting.run', id, o.code === undefined ? null : o.code, o.file ? [new URL(o.file, location.href).pathname.slice(1)] : [], css ? !!off : '[]', css ? o.frameId || 0 : false, css ? o.cssOrigin === 'user' : true, o.allFrames ? 'all' : o.frameId ? [o.frameId] : null);
          return css ? undefined : (got || []).map(r => r.result);
        });
        Object.assign(api.tabs, { executeScript: put(false), insertCSS: put(true), removeCSS: put(true, true) });
        // these last as long as the background that made them, which knows nothing of an earlier one's
        const passing = s => s.id.startsWith('registered-');
        if (info.kind === 'background') turn = turn.then(async () => { const list = await ask('kept.get', 'scripts'); if (list.some(passing)) await ask('kept.set', 'scripts', list.filter(s => !passing(s))); }).catch(() => {});
        api.contentScripts = { register: both(async o => {
          const id = 'registered-' + crypto.randomUUID();
          await kept.add([{ ...o, id }]);
          return { unregister: () => kept.remove({ ids: [id] }) };
        }) };
      }
    }
    if (has('userScripts') || info.two && 'user_scripts' in info.manifest) {
      const kept = by_id('user', tidy);
      api.userScripts = { register: kept.add, update: kept.update, getScripts: kept.get, unregister: kept.remove, execute: refuses('userScripts.execute'),
        configureWorld: nothing(), resetWorldConfiguration: nothing(), getWorldConfigurations: nothing([]), ExecutionWorld: { MAIN: 'MAIN', USER_SCRIPT: 'USER_SCRIPT' } };
    }

    const window_of = async () => { const t = (await ask('tabs.query', { active: true, currentWindow: true }))[0]; return { id: t ? t.windowId : -1, focused: true, type: 'normal', state: 'normal', incognito: false, alwaysOnTop: false }; };
    const a_window = both(async (...a) => { const w = await window_of(), o = a.find(v => v && typeof v === 'object'); if (o && o.populate) w.tabs = await ask('tabs.query', { currentWindow: true }); return w; });
    api.windows = { WINDOW_ID_NONE: -1, WINDOW_ID_CURRENT: -2, get: a_window, getCurrent: a_window, getLastFocused: a_window, getAll: both(async o => [await a_window(o)]),
      // a small one for a page of its own; anything else is a tab
      create: both(async (o = {}) => {
        const small = o.type === 'popup' || o.type === 'panel', opened = [];
        for (const u of [].concat(o.url || [])) { const at = url_of(u); opened.push(await (small && at.startsWith(info.base) ? ask('page.window', at.slice(info.base.length), o.width || 0, o.height || 0) : ask('tabs.create', { url: at }))); }
        return { ...await window_of(), tabs: opened };
      }),
      update: both(window_of), remove: refuses('windows.remove'),
      WindowType: { NORMAL: 'normal', POPUP: 'popup', PANEL: 'panel', APP: 'app', DEVTOOLS: 'devtools' }, CreateType: { NORMAL: 'normal', POPUP: 'popup', PANEL: 'panel' }, WindowState: { NORMAL: 'normal', MINIMIZED: 'minimized', MAXIMIZED: 'maximized', FULLSCREEN: 'fullscreen' } };
    for (const n of ['onCreated', 'onRemoved', 'onFocusChanged', 'onBoundsChanged']) api.windows[n] = never('windows.' + n);
    api.commands = { getAll: both(() => ask('commands.all')), update: both(o => o.shortcut === undefined ? undefined : ask('commands.set', o.name, o.shortcut)), reset: both(name => ask('commands.set', name, null)),
      openShortcutSettings: both(() => ask('commands.open')), onCommand: event('command') };

    if (has('contextMenus', 'menus')) {
      const items = new Map(), clicked = event('menus.clicked');
      let n = 0;
      const save = () => ask('menus.set', { all: [...items.values()].map(({ onclick, ...o }) => o) });
      const drop = id => { items.delete(id); for (const [k, o] of [...items]) if (o.parentId === id) drop(k); };
      const menus = {
        create: (o, cb) => { const id = o.id === undefined ? ++n : o.id; items.set(id, { ...o, id }); save().then(() => cb && cb(), e => console.error(e)); return id; },
        update: both((id, o) => { if (!items.has(id)) throw new Error('No menu entry ' + id); Object.assign(items.get(id), o); return save(); }),
        remove: both(id => { drop(id); return save(); }), removeAll: both(() => { items.clear(); return save(); }), refresh: nothing(),
        onClicked: clicked, onShown: never('menus.onShown'), onHidden: never('menus.onHidden'), ACTION_MENU_TOP_LEVEL_LIMIT: 6,
        ContextType: Object.fromEntries(['all', 'page', 'frame', 'selection', 'link', 'editable', 'image', 'video', 'audio', 'launcher', 'browser_action', 'page_action', 'action'].map(k => [k.toUpperCase(), k])),
        ItemType: { NORMAL: 'normal', CHECKBOX: 'checkbox', RADIO: 'radio', SEPARATOR: 'separator' },
      };
      clicked.addListener((what, t) => {
        const o = items.get(what.menuItemId);
        if (!o) return;
        if ('checked' in what) { if (o.type === 'radio') for (const other of items.values()) if (other.type === 'radio' && other.parentId === o.parentId) other.checked = false; o.checked = what.checked; save(); }
        if (o.onclick) o.onclick(what, t);
      });
      api.contextMenus = menus;
      if (has('menus') || info.firefox) api.menus = menus;
    }

    if (has('webNavigation')) {
      const nav = {}, begun = ['onBeforeNavigate', 'onCommitted'], ended = ['onDOMContentLoaded', 'onCompleted'], filtered = {};
      for (const n of [...begun, ...ended, 'onHistoryStateUpdated']) {
        const e = event('nav.' + n), way = filtered[n] = new Map();
        const wanted = (f, u) => !f || !f.url || f.url.some(c => { const at = new URL(u), h = at.hostname; return (!c.hostSuffix || h.endsWith(c.hostSuffix)) && (!c.hostEquals || h === c.hostEquals) && (!c.hostContains || ('.' + h).includes(c.hostContains)) && (!c.urlMatches || new RegExp(c.urlMatches).test(u)) && (!c.urlContains || u.includes(c.urlContains)) && (!c.urlPrefix || u.startsWith(c.urlPrefix)) && (!c.pathContains || at.pathname.includes(c.pathContains)) && (!c.schemes || c.schemes.includes(at.protocol.slice(0, -1))); });
        nav[n] = { ...e, addListener(f, filter) { const g = d => { if (wanted(filter, d.url)) f(d); }; way.set(f, g); e.addListener(g); }, removeListener(f) { e.removeListener(way.get(f)); way.delete(f); }, hasListener: f => way.has(f) };
      }
      for (const n of ['onErrorOccurred', 'onReferenceFragmentUpdated', 'onCreatedNavigationTarget', 'onTabReplaced']) nav[n] = never('webNavigation.' + n);
      const tell = (names, t) => { if (t.url) for (const n of names) run('nav.' + n, [{ tabId: t.id, frameId: 0, parentFrameId: -1, url: t.url, timeStamp: Date.now(), transitionType: 'link', transitionQualifiers: [], frameType: 'outermost_frame', documentLifecycle: 'active' }]); };
      api.tabs.onUpdated.addListener((id, c, t) => { if (c.status) tell(c.status === 'loading' ? begun : ended, t); });
      event('nav.moved').addListener(t => tell(['onHistoryStateUpdated'], t));
      nav.getAllFrames = both(o => ask('nav.frames', o.tabId));
      nav.getFrame = both(async o => (await ask('nav.frames', o.tabId)).find(f => f.frameId === (o.frameId || 0)) || null);
      api.webNavigation = nav;
    }
    if (has('notifications')) {
      const shown = {};
      api.notifications = { create: both(async (id, o) => { if (typeof id !== 'string') { o = id; id = crypto.randomUUID(); } await ask('notify', { title: o.title, message: o.message }, id); shown[id] = true; return id; }),
        update: both(async (id, o) => { await ask('notify', { title: o.title, message: o.message }, id); return true; }), clear: both(async id => { await ask('notify.clear', id); return delete shown[id]; }), getAll: both(() => ({ ...shown })), getPermissionLevel: nothing('granted'),
        TemplateType: { BASIC: 'basic', IMAGE: 'image', LIST: 'list', PROGRESS: 'progress' }, PermissionLevel: { GRANTED: 'granted', DENIED: 'denied' } };
      Object.assign(api.notifications, { onClicked: event('notifications.clicked'), onClosed: event('notifications.closed'), onShown: listeners([]), onButtonClicked: never('notifications.onButtonClicked') });
      api.notifications.onClosed.addListener(id => { delete shown[id]; });
    }
    if (has('offscreen')) api.offscreen = { createDocument: both(o => ask('hidden.open', url_of(o.url).slice(info.base.length))), closeDocument: both(() => ask('hidden.close')), hasDocument: both(() => ask('hidden.is')),
      Reason: Object.fromEntries(['TESTING', 'AUDIO_PLAYBACK', 'IFRAME_SCRIPTING', 'DOM_SCRAPING', 'BLOBS', 'DOM_PARSER', 'USER_MEDIA', 'DISPLAY_MEDIA', 'WEB_RTC', 'CLIPBOARD', 'LOCAL_STORAGE', 'WORKERS', 'BATTERY_STATUS', 'MATCH_MEDIA', 'GEOLOCATION'].map(k => [k, k])) };

    if (has('declarativeNetRequest', 'declarativeNetRequestWithHostAccess')) {
      const change = kind => both((o = {}) => keep(kind, all => { const gone = new Set(o.removeRuleIds || []), left = all.filter(r => !gone.has(r.id)); for (const r of o.addRules || []) { if (left.some(l => l.id === r.id)) throw new Error('Rule with id ' + r.id + ' does not have a unique ID.'); left.push(r); } return left; }));
      const rules = kind => both(async f => (await turn, await ask('kept.get', kind)).filter(r => !f || !f.ruleIds || f.ruleIds.includes(r.id)));
      const words = list => Object.fromEntries(list.map(k => [k.replace(/[A-Z]/g, c => '_' + c).toUpperCase(), k]));
      api.declarativeNetRequest = {
        updateDynamicRules: change('dynamic'), getDynamicRules: rules('dynamic'), updateSessionRules: change('session'), getSessionRules: rules('session'),
        getEnabledRulesets: both(async () => (await turn, await ask('kept.get', 'sets'))),
        updateEnabledRulesets: both((o = {}) => keep('sets', on => [...new Set([...on.filter(i => !(o.disableRulesetIds || []).includes(i)), ...o.enableRulesetIds || []])])),
        getAvailableStaticRuleCount: nothing(300000), isRegexSupported: both(async o => { try { new RegExp(o.regex); return { isSupported: true }; } catch { return { isSupported: false, reason: 'syntaxError' }; } }), getMatchedRules: nothing({ rulesMatchedInfo: [] }), setExtensionActionOptions: nothing(), testMatchOutcome: refuses('declarativeNetRequest.testMatchOutcome'),
        DYNAMIC_RULESET_ID: '_dynamic', SESSION_RULESET_ID: '_session', MAX_NUMBER_OF_STATIC_RULESETS: 100, MAX_NUMBER_OF_ENABLED_STATIC_RULESETS: 50, MAX_NUMBER_OF_REGEX_RULES: 1000,
        MAX_NUMBER_OF_DYNAMIC_RULES: 30000, MAX_NUMBER_OF_UNSAFE_DYNAMIC_RULES: 5000, MAX_NUMBER_OF_SESSION_RULES: 5000, MAX_NUMBER_OF_UNSAFE_SESSION_RULES: 5000, MAX_NUMBER_OF_DYNAMIC_AND_SESSION_RULES: 30000, GUARANTEED_MINIMUM_STATIC_RULES: 30000,
        RuleActionType: words(['block', 'redirect', 'allow', 'upgradeScheme', 'modifyHeaders', 'allowAllRequests']), HeaderOperation: words(['append', 'set', 'remove']), DomainType: words(['firstParty', 'thirdParty']),
        RequestMethod: words(['connect', 'delete', 'get', 'head', 'options', 'patch', 'post', 'put', 'other']),
        ResourceType: words(['main_frame', 'sub_frame', 'stylesheet', 'script', 'image', 'font', 'object', 'xmlhttprequest', 'ping', 'csp_report', 'media', 'websocket', 'webtransport', 'webbundle', 'other']),
      };
    }

    if (has('cookies')) api.cookies = {
      get: both(async o => (await ask('cookies.all', { url: o.url, name: o.name }))[0] || null), getAll: both((o = {}) => ask('cookies.all', o)), set: both(o => ask('cookies.set', o)), remove: both(o => ask('cookies.remove', { url: o.url, name: o.name })),
      getAllCookieStores: both(async () => [{ id: '0', incognito: false, tabIds: (await ask('tabs.query', {})).map(t => t.id) }]), onChanged: never('cookies.onChanged'),
      SameSiteStatus: { NO_RESTRICTION: 'no_restriction', LAX: 'lax', STRICT: 'strict', UNSPECIFIED: 'unspecified' }, OnChangedCause: {},
    };
    if (has('webRequest')) watch_requests(api);

    if (may.has('history')) {
      api.history = { addUrl: both(o => ask('history.add', o.url, o.title)), deleteUrl: both(o => ask('history.delete', o.url)), deleteAll: both(() => ask('history.clear')) };
      for (const n of ['search', 'getVisits', 'deleteRange']) api.history[n] = refuses('history.' + n);
      for (const n of ['onVisited', 'onVisitRemoved', 'onTitleChanged']) api.history[n] = never('history.' + n);
    }
    if (may.has('browsingData')) {
      const kinds = ['cache', 'cookies', 'history', 'indexedDB', 'localStorage', 'serviceWorkers'], yes = list => Object.fromEntries(list.map(k => [k, true]));
      const clear = (o, what) => {
        // one site's alone can't be cleared: better nothing than everything
        if (o && (o.hostnames || o.origins || o.excludeOrigins || o.cookieStoreId)) { lacking('clearing one site\'s data (browsingData)'); throw new Error('Crimson Online can\'t clear one site\'s data'); }
        for (const k in what) if (what[k] && !kinds.includes(k)) lacking('browsingData for ' + k);
        const from = o && o.since && +new Date(o.since) || 0;
        return ask('data.clear', kinds.filter(k => what[k]), { ago: from ? Math.max(1, Date.now() - from) : 0 });
      };
      api.browsingData = { remove: both(clear), removeCache: both(() => ask('cache.clear')), settings: nothing({ options: { since: 0 }, dataToRemove: {}, dataRemovalPermitted: yes(kinds) }) };
      for (const [n, k] of [['Cookies', 'cookies'], ['History', 'history'], ['LocalStorage', 'localStorage'], ['IndexedDB', 'indexedDB'], ['ServiceWorkers', 'serviceWorkers']]) api.browsingData['remove' + n] = both(o => clear(o, { [k]: true }));
      for (const n of ['removeDownloads', 'removeFormData', 'removePasswords']) api.browsingData[n] = refuses('browsingData.' + n);
    }
    if (may.has('identity')) api.identity = {
      getRedirectURL: (p = '') => { if (!info.redirect) throw new Error('It has no id to come back to'); return info.redirect + String(p).replace(/^\/+/, ''); },
      launchWebAuthFlow: both(o => ask('identity.flow', o.url, !!o.interactive)), getAuthToken: refuses('identity.getAuthToken'), getProfileUserInfo: nothing({ email: '', id: '' }), onSignInChanged: listeners([]) };
    if (may.has('idle')) api.idle = { queryState: both(() => ask('idle.state')), setDetectionInterval() {}, onStateChanged: event('idle'), IdleState: { ACTIVE: 'active', IDLE: 'idle', LOCKED: 'locked' } };

    if (has('downloads')) {
      const all = () => ask('downloads.all');
      const base64 = blob => new Promise((yes, no) => { const r = new FileReader(); r.onload = () => yes(r.result.slice(r.result.indexOf(',') + 1)); r.onerror = () => no(r.error); r.readAsDataURL(blob); });
      const kinds = { 'text/plain': 'txt', 'text/html': 'html', 'text/csv': 'csv', 'application/json': 'json', 'image/png': 'png', 'image/jpeg': 'jpg', 'image/webp': 'webp', 'image/gif': 'gif', 'image/svg+xml': 'svg', 'application/pdf': 'pdf', 'application/zip': 'zip', 'video/mp4': 'mp4', 'audio/mpeg': 'mp3' };
      const suits = (d, q) => {
        if (q.id !== undefined && d.id !== q.id) return false;
        for (const k of ['state', 'paused', 'url', 'filename', 'mime', 'exists', 'error']) if (q[k] !== undefined && d[k] !== q[k]) return false;
        for (const [k, v] of [['urlRegex', d.url], ['filenameRegex', d.filename]]) if (q[k] && !new RegExp(q[k]).test(v)) return false;
        if (q.startedAfter && !(new Date(d.startTime) > new Date(q.startedAfter)) || q.startedBefore && !(new Date(d.startTime) < new Date(q.startedBefore))) return false;
        return [].concat(q.query || []).every(w => w[0] === '-' ? !(d.url + d.filename).includes(w.slice(1)) : (d.url + d.filename).includes(w));
      };
      const found = async (q = {}) => {
        const by = [].concat(q.orderBy || '-startTime')[0], down = by[0] === '-', key = down ? by.slice(1) : by;
        const list = (await all()).filter(d => suits(d, q)).sort((a, b) => (a[key] > b[key] ? 1 : a[key] < b[key] ? -1 : a.id - b.id) * (down ? -1 : 1));
        return q.limit ? list.slice(0, q.limit) : list;
      };
      api.downloads = {
        // what it made itself is handed over whole; what's on the web the browser fetches, as if the person had asked
        download: both(async o => {
          const at = url_of(o.url), wish = { ...o.filename && { filename: String(o.filename) }, saveAs: !!o.saveAs };
          if (/^https?:/.test(at)) {
            if (o.method && o.method !== 'GET' || o.body) { lacking('downloads sent with POST'); throw new Error('Crimson Online can\'t send a form to download a file'); }
            return ask('downloads.start', at, wish);
          }
          if (!/^(blob|data):/.test(at) && !at.startsWith(info.base)) throw new Error('Type error for parameter options (Error processing url: Error: Access denied for URL ' + at + ')');
          const blob = await (await fetch_it(at)).blob();
          if (!wish.filename) wish.filename = at.startsWith(info.base) ? at.split(/[?#]/)[0].split('/').pop() : 'download' + (kinds[blob.type.split(';')[0]] ? '.' + kinds[blob.type.split(';')[0]] : '');
          return ask('downloads.put', await base64(blob), { ...wish, url: at.slice(0, 2000) });
        }),
        search: both(found), erase: both(async q => { const ids = (await found(q)).map(d => d.id); for (const id of ids) await ask('downloads.erase', id); return ids; }),
        pause: both(id => ask('downloads.pause', id)), resume: both(id => ask('downloads.resume', id)), cancel: both(id => ask('downloads.cancel', id)), removeFile: both(id => ask('downloads.remove', id)),
        // the person opens them, from the browser's own list
        show: both(async () => { await ask('downloads.show'); return true; }), showDefaultFolder: () => { ask('downloads.show').catch(() => {}); }, open: both(() => ask('downloads.show')),
        getFileIcon: nothing(''), acceptDanger: nothing(), setShelfEnabled() {}, setUiOptions: nothing(), drag() {},
        onCreated: event('downloads.created'), onChanged: event('downloads.changed'), onErased: event('downloads.erased'), onDeterminingFilename: never('downloads.onDeterminingFilename'),
        State: { IN_PROGRESS: 'in_progress', INTERRUPTED: 'interrupted', COMPLETE: 'complete' }, FilenameConflictAction: { UNIQUIFY: 'uniquify', OVERWRITE: 'overwrite', PROMPT: 'prompt' }, DangerType: { SAFE: 'safe' }, InterruptReason: { USER_CANCELED: 'USER_CANCELED', NETWORK_FAILED: 'NETWORK_FAILED' },
      };
    }
    if (has('search')) {
      const engine = async () => ({ name: await ask('search.engine'), isDefault: true, alias: '', favIconUrl: '' });
      // whichever engine it names, it's the person's own
      api.search = { get: both(async () => [await engine()]), search: both(o => ask('search.now', o && o.query)), query: both(o => ask('search.now', o && o.text)), Disposition: { CURRENT_TAB: 'CURRENT_TAB', NEW_TAB: 'NEW_TAB', NEW_WINDOW: 'NEW_WINDOW' } };
    }
    if (has('dns')) api.dns = { resolve: both(async name => ({ addresses: await ask('dns.resolve', name), isTRR: false })) };

    // other names it asked for: there, so that the rest of the extension can go on, and refusing
    const others = {
      bookmarks: ['onCreated', 'onRemoved', 'onChanged', 'onMoved', '-search', '-getTree', '-getRecent', '-create', '-get'],
      sessions: ['onChanged', '-getRecentlyClosed', '-restore', '-setTabValue', '-getTabValue', '-removeTabValue', '-setWindowValue', '-getWindowValue', '-removeWindowValue'],
      contextualIdentities: ['onCreated', 'onRemoved', 'onUpdated', '-query', '-get', '-create', '-update', '-remove'],
      tabGroups: ['onUpdated', 'onCreated', 'onRemoved', 'onMoved', '-query', '-get', '-update', '-move'],
      theme: ['onUpdated', '-getCurrent', '-update', '-reset'], topSites: ['-get'], tts: ['-speak', '-stop', '-getVoices'],
      management: ['onInstalled', 'onUninstalled', 'onEnabled', 'onDisabled', '-setEnabled', '-uninstallSelf'], pageCapture: ['-saveAsMHTML'], tabCapture: ['-capture', '-getMediaStreamId'],
    };
    for (const ns in others) if (lacks.has(ns) || ns === 'management') {
      const o = api[ns] = {};
      for (const n of others[ns]) if (n[0] === '-') o[n.slice(1)] = refuses(ns + '.' + n.slice(1)); else o[n] = never(ns + '.' + n);
    }
    api.management.ExtensionInstallType = { ADMIN: 'admin', DEVELOPMENT: 'development', NORMAL: 'normal', SIDELOAD: 'sideload', OTHER: 'other' };
    api.management.getSelf = both(() => { const m = runtime.getManifest(), options = (m.options_ui || {}).page || m.options_page; return { id: info.id, name: m.name, version: m.version, description: m.description || '', installType: 'normal', shortName: m.short_name || m.name, homepageUrl: m.homepage_url || '', optionsUrl: options ? url(options) : '', enabled: true, type: 'extension', mayDisable: true, permissions: info.may, hostPermissions: [] }; });
    // the others are the person's business: it knows of itself
    api.management.getAll = both(async () => [await api.management.getSelf()]);
    api.management.get = both(async id => { if (id !== info.id) throw new Error('No such extension: ' + id); return api.management.getSelf(); });
    if (lacks.has('fontSettings')) api.fontSettings = { getFontList: nothing([]) };
    if (info.firefox) api.theme = { ...api.theme, getCurrent: nothing({}), onUpdated: never('theme.onUpdated') };
    if (api.tabGroups) api.tabGroups.query = nothing([]);
    // a setting that can be looked at and not changed
    const setting = name => ({ get: nothing({ value: undefined, levelOfControl: 'not_controllable' }), set: both(() => { lacking(name); return false; }), clear: nothing(false), onChange: listeners([]) });
    const settings = (ns, names) => new Proxy(Object.fromEntries(names.map(n => [n, setting(ns + '.' + n)])), { get: (o, n) => typeof n === 'string' && n !== 'then' && !(n in o) ? o[n] = setting(ns + '.' + n) : o[n] });
    if (lacks.has('privacy')) api.privacy = {
      network: settings('privacy.network', ['networkPredictionEnabled', 'webRTCIPHandlingPolicy', 'peerConnectionEnabled', 'httpsOnlyMode', 'globalPrivacyControl']),
      services: settings('privacy.services', ['passwordSavingEnabled', 'autofillAddressEnabled', 'autofillCreditCardEnabled', 'autofillEnabled', 'searchSuggestEnabled', 'alternateErrorPagesEnabled', 'safeBrowsingEnabled']),
      websites: settings('privacy.websites', ['hyperlinkAuditingEnabled', 'referrersEnabled', 'thirdPartyCookiesAllowed', 'doNotTrackEnabled', 'resistFingerprinting', 'firstPartyIsolate', 'cookieConfig', 'trackingProtectionMode', 'topicsEnabled', 'fledgeEnabled', 'adMeasurementEnabled', 'relatedWebsiteSetsEnabled', 'protectedContentEnabled']) };
    if (lacks.has('browserSettings')) api.browserSettings = settings('browserSettings', ['newTabPageOverride', 'homepageOverride', 'cacheEnabled', 'allowPopupsForUserEvents', 'colorManagement', 'contextMenuShowEvent', 'imageAnimationBehavior', 'openBookmarksInNewTabs', 'openSearchResultsInNewTabs', 'openUrlbarResultsInNewTabs', 'webNotificationsDisabled', 'overrideDocumentColors', 'useDocumentFonts', 'zoomFullPage', 'zoomSiteSpecific']);
    // a panel at the side is a small window here
    const own = p => p ? url_of(p).slice(info.base.length) : '', panel = (info.manifest.sidebar_action || {}).default_panel || (info.manifest.side_panel || {}).default_path || '';
    let shown_there = panel, by_button = false;
    if (info.manifest.omnibox) { api.omnibox = { setDefaultSuggestion() {} }; for (const n of ['onInputStarted', 'onInputChanged', 'onInputEntered', 'onInputCancelled', 'onDeleteSuggestion']) api.omnibox[n] = never('words in the address box (omnibox)'); }
    if (info.manifest.sidebar_action) api.sidebarAction = { open: both(() => ask('panel.show', true)), close: both(() => ask('panel.show', false)), toggle: both(() => ask('panel.show', null)), isOpen: both(() => ask('panel.is')),
      setPanel: both(o => { shown_there = o && o.panel || panel; return ask('panel.set', own(shown_there)); }), getPanel: both(() => shown_there && url_of(shown_there)), setTitle: nothing(), getTitle: both(() => runtime.getManifest().name), setIcon: nothing() };
    if (has('sidePanel')) api.sidePanel = { open: both(() => ask('panel.show', true)), close: both(() => ask('panel.show', false)),
      setOptions: both(o => { if (o && o.path) { shown_there = o.path; return ask('panel.set', own(o.path)); } }), getOptions: both(() => ({ enabled: true, path: shown_there })),
      setPanelBehavior: both(o => ask('panel.button', by_button = !!(o && o.openPanelOnActionClick))), getPanelBehavior: both(() => ({ openPanelOnActionClick: by_button })) };
    // the background keeps them, so they outlast the page that sets them
    if (may.has('alarms') && info.kind !== 'background') { api.alarms = { onAlarm: event('alarm') }; for (const n of ['create', 'clear', 'clearAll', 'get', 'getAll']) api.alarms[n] = both((...args) => ask('alarms.' + n, ...args)); }
    if (may.has('alarms') && info.kind === 'background') {
      const set = new Map(), ring = event('alarm');
      const wait = a => { a.timer = setTimeout(() => {
        const seen = { name: a.name, scheduledTime: a.scheduledTime, ...a.periodInMinutes && { periodInMinutes: a.periodInMinutes } };
        if (a.periodInMinutes) { a.scheduledTime += a.periodInMinutes * 60000; wait(a); } else set.delete(a.name);
        run('alarm', [seen]);
        ask('alarms.rang', seen).catch(() => {});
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
  // Firefox leaves out what may be asked for later until it's given, and some take its being there for leave to use it
  if (!content) {
    const later = [['cookies'], ['webRequest'], ['webNavigation'], ['notifications'], ['downloads'], ['contextMenus', 'contextMenus', 'menus'], ['menus', 'menus', 'contextMenus'], ['search'], ['dns'], ['offscreen'], ['userScripts'], ['declarativeNetRequest', 'declarativeNetRequest', 'declarativeNetRequestWithHostAccess']];
    const now = new Set(info.may), optional = info.manifest.optional_permissions || [];
    const given = p => { for (const n of p && p.permissions || []) now.add(n); };
    for (const [name, ...of] of later) {
      const it = api[name], needs = of.length ? of : [name];
      if (!it || !needs.some(n => optional.includes(n)) || needs.some(n => now.has(n)) || name === 'userScripts' && 'user_scripts' in info.manifest) continue;
      Object.defineProperty(api, name, { configurable: true, enumerable: true, get: () => needs.some(n => now.has(n)) ? it : undefined });
    }
    api.permissions.onAdded.addListener(given);
    const ask_for = api.permissions.request;
    api.permissions.request = (...a) => { const cb = typeof a[a.length - 1] === 'function' && a.pop(), p = ask_for(...a).then(ok => { if (ok) given(a[0]); return ok; }); if (!cb) return p; p.then(cb, () => cb(false)); };
  }
  // ── what a service worker has that a page hasn't: the background was written for one ──
  function as_worker(api) {
    const make = document.createElement.bind(document), Request = XMLHttpRequest;
    // files of the package only: the page's rules know each by its checksum
    globalThis.importScripts = (...list) => {
      for (const f of list) {
        const at = new URL(f, url(info.manifest.background && info.manifest.background.service_worker || '')).href;
        if (!at.startsWith(info.base)) throw new Error('Only files in the package');
        const get = new Request();
        get.open('GET', at, false);
        get.send();
        const s = make('script');
        s.textContent = get.responseText;
        (document.head || document.documentElement).append(s);
        s.remove();
      }
    };
    globalThis.skipWaiting = async () => {};
    globalThis.clients = { claim: async () => {}, matchAll: async () => [], get: async () => undefined, openWindow: async u => { await api.tabs.create({ url: u }); return null; } };
    globalThis.registration = { scope: info.base, active: { state: 'activated' }, addEventListener() {}, showNotification: async () => {}, update: async () => {} };
  }

  // ── requests: the browser puts each to the background, and waits for what it says ──
  function watch_requests(api) {
    const heard = {}, w = api.webRequest = { MAX_HANDLER_BEHAVIOR_CHANGED_CALLS_PER_10_MINUTES: 20, handlerBehaviorChanged: nothing(), getSecurityInfo: refuses('webRequest.getSecurityInfo'),
      // (no filterResponseData: those that can do without it look whether it's there)
      ResourceType: Object.fromEntries(['main_frame', 'sub_frame', 'stylesheet', 'script', 'image', 'font', 'object', 'xmlhttprequest', 'csp_report', 'media', 'other'].map(k => [k.toUpperCase(), k])) };
    const pattern = p => {
      if (p === '<all_urls>') return /^https?:/;
      const m = /^(\*|https?|wss?|ftp|file):\/\/([^/]*)(\/.*)$/.exec(p);
      if (!m) return /^(?!)/;
      const plain = t => t.replace(/[.+?^${}()|[\]\\]/g, '\\$&');
      const host = m[2] === '*' ? '[^/]*' : m[2].startsWith('*.') ? '([^/]*\\.)?' + plain(m[2].slice(2)).replace(/\*/g, '[^/]*') + '(:\\d+)?' : plain(m[2]).replace(/\*/g, '[^/]*') + '(:\\d+)?';
      return new RegExp('^' + (m[1] === '*' ? 'https?' : m[1]) + '://' + host + plain(m[3]).replace(/\*/g, '.*') + '$');
    };
    let told = false;
    for (const n of ['onBeforeRequest', 'onBeforeSendHeaders', 'onSendHeaders', 'onHeadersReceived', 'onResponseStarted', 'onCompleted', 'onErrorOccurred', 'onBeforeRedirect', 'onAuthRequired']) {
      const list = heard[n] = [];
      if (n === 'onAuthRequired' || n === 'onBeforeRedirect') { w[n] = never('webRequest.' + n); continue; }
      w[n] = {
        addListener(f, filter = {}, extra = []) {
          if (list.some(l => l.f === f)) return;
          if (n === 'onHeadersReceived' && extra.includes('blocking')) lacking('changing what comes back (webRequest.onHeadersReceived)');
          list.push({ f, urls: (filter.urls || ['<all_urls>']).map(pattern), types: filter.types, tab: filter.tabId, wait: extra.includes('blocking'), headers: extra.includes('requestHeaders') || extra.includes('responseHeaders') });
          if (!told && info.kind === 'background') { told = true; ask('requests.watch').catch(e => console.error(e)); }
        },
        removeListener(f) { const i = list.findIndex(l => l.f === f); if (i >= 0) list.splice(i, 1); },
        hasListener: f => list.some(l => l.f === f), hasListeners: () => list.length > 0,
      };
      const key = n[0].toUpperCase() + n.slice(1) + 'Options';
      w[key] = { BLOCKING: 'blocking', REQUEST_BODY: 'requestBody', REQUEST_HEADERS: 'requestHeaders', RESPONSE_HEADERS: 'responseHeaders', EXTRA_HEADERS: 'extraHeaders' };
    }
    const wanted = (l, d) => (!l.types || l.types.includes(d.type)) && (l.tab === undefined || l.tab === -1 || l.tab === d.tabId) && l.urls.some(r => r.test(d.url));
    const put = async (n, d) => {
      const answers = [];
      for (const l of [...heard[n]]) if (wanted(l, d)) {
        const { requestHeaders, responseHeaders, ...less } = d;
        try { const a = l.f(l.headers ? { ...d } : less); if (l.wait && a) answers.push(await a); } catch (e) { console.error(e); }
      }
      return answers.filter(a => a && typeof a === 'object');
    };
    request = async text => {
      const d = { ...JSON.parse(text), timeStamp: Date.now() }, out = {};
      for (const a of await put('onBeforeRequest', d)) { if (a.cancel) return '{"cancel":true}'; if (a.redirectUrl && a.redirectUrl !== d.url) out.redirectUrl = String(a.redirectUrl); }
      if (out.redirectUrl) return JSON.stringify(out);
      for (const a of await put('onBeforeSendHeaders', d)) {
        if (a.cancel) return '{"cancel":true}';
        if (Array.isArray(a.requestHeaders)) d.requestHeaders = out.requestHeaders = a.requestHeaders.map(h => ({ name: String(h.name), value: String(h.value === undefined ? '' : h.value) }));
      }
      put('onSendHeaders', d);
      return JSON.stringify(out);
    };
    event('request.end').addListener(async d => {
      d.timeStamp = Date.now();
      if (d.error) { put('onErrorOccurred', d); return; }
      for (const n of ['onHeadersReceived', 'onResponseStarted', 'onCompleted']) await put(n, d);
    });
  }

  // ── a script in a frame: the browser can't call into one, so ours there keeps asking for what's sent to it ──
  async function wait_in_frame() {
    const sheets = new Map(), all = globalThis.eval;
    const act = async o => {
      if (o.css) {
        for (const text of o.parts) {
          const had = sheets.get(text);
          if (o.off && had) { document.adoptedStyleSheets = document.adoptedStyleSheets.filter(s => s !== had); sheets.delete(text); }
          if (!o.off && !had) { const s = new CSSStyleSheet(); s.replaceSync(text); sheets.set(text, s); document.adoptedStyleSheets = [...document.adoptedStyleSheets, s]; }
        }
        return null;
      }
      let got;
      for (const text of o.parts) got = o.args ? await all('(' + text + ')')(...JSON.parse(o.args)) : await all(text);
      return got === undefined ? null : got;
    };
    try {
      while (true) {
        const key = await ask('frame.open', location.href);
        for (let got; (got = await ask('frame.next', key));) for (const o of got) {
          if (o.what === 'message') { if (!hear(o.text, JSON.parse(o.from), o.token, key)) ask('answer', o.token, null, false, 'deaf', key).catch(() => {}); }
          else if (o.what === 'tell') run(o.name, JSON.parse(o.args));
          else if (o.what === 'knock') { if (!knock(o.line, o.end, o.name, o.from)) ask('port.close', o.line, o.end).catch(() => {}); }
          else if (o.what === 'run') act(o).then(v => ask('answer', o.token, v, false, false, key), e => ask('answer', o.token, String(e && e.message || e), true, false, key)).catch(() => {});
        }
      }
    } catch (e) { }             // it was taken off
  }

  // ── a <style> that the page's own rules turn away ──
  // Other browsers don't hold what an extension's script adds to a page to that page's rules on styles
  // (Content-Security-Policy). WebKit does, and leaves such an element without a sheet. A sheet made by script isn't held to
  // them, so one stands in for it, with the same text and in the same order, for as long as the element is in the page.
  function styles_through() {
    const live = new Map(), fresh = new Set(), kinds = [HTMLStyleElement, SVGStyleElement];
    const real = new Map(kinds.map(k => [k, Object.getOwnPropertyDescriptor(k.prototype, 'sheet').get]));
    const real_of = el => real.get(el instanceof HTMLStyleElement ? HTMLStyleElement : SVGStyleElement).call(el);
    const adopted = new Map([Document, ShadowRoot].map(k => [k, Object.getOwnPropertyDescriptor(k.prototype, 'adoptedStyleSheets')]));
    const of_root = root => adopted.get(root instanceof ShadowRoot ? ShadowRoot : Document);
    const there = root => [...of_root(root).get.call(root)], put = (root, list) => of_root(root).set.call(root, list);
    const mine_in = root => [...live].filter(([, m]) => m.root === root).map(([, m]) => m.sheet);
    let watch;
    const lift = (el, m) => { live.delete(el); try { put(m.root, there(m.root).filter(s => s !== m.sheet)); } catch (e) { } };
    const fit = el => {
      let m = live.get(el);
      const own = real_of(el), root = el.isConnected ? el.getRootNode() : null;
      if (own || !root || el.type && el.type !== 'text/css') { if (m) lift(el, m); return own; }
      if (m && m.root !== root) { lift(el, m); m = null; }
      const text = el.textContent, media = el.media || '';
      if (!m || m.media !== media) {
        if (m) lift(el, m);
        m = { root, media, sheet: new CSSStyleSheet({ media }), text: '' };
        Object.defineProperty(m.sheet, 'ownerNode', { value: el, configurable: true });
        live.set(el, m);
        watch.observe(el, { childList: true, characterData: true, subtree: true, attributes: true, attributeFilter: ['media', 'type'] });
      }
      if (m.text !== text) { m.text = text; try { m.sheet.replaceSync(text); } catch (e) { } }
      if (!there(root).includes(m.sheet)) {
        const mine = [...live].filter(([, o]) => o.root === root).sort(([a], [b]) => a.compareDocumentPosition(b) & 4 ? -1 : 1).map(([, o]) => o.sheet);
        put(root, [...there(root).filter(s => !mine.includes(s)), ...mine]);
      }
      return m.sheet;
    };
    const look = () => {
      for (const el of fresh) if (el.isConnected) { fresh.delete(el); fit(el); }
      for (const el of [...live.keys()]) fit(el);
    };
    const born = el => {
      if (!watch) { watch = new MutationObserver(look); watch.observe(document, { childList: true, subtree: true }); }
      if (fresh.size > 1000) fresh.clear();              // made, and never put anywhere
      fresh.add(el);
    };
    for (const name of ['createElement', 'createElementNS']) {
      const make = Document.prototype[name];
      Document.prototype[name] = function (...a) { const el = make.apply(this, a); if (kinds.some(k => el instanceof k)) born(el); return el; };
    }
    // an extension finds them where the element's own would be: among the page's sheets, and not with those made by script
    for (const k of [Document, ShadowRoot]) {
      const list = Object.getOwnPropertyDescriptor(k.prototype, 'styleSheets'), made = adopted.get(k);
      if (list) Object.defineProperty(k.prototype, 'styleSheets', { ...list, get() {
        const native = list.get.call(this), mine = mine_in(this);
        return mine.length ? Object.assign([...native, ...mine], { item(i) { return this[i] || null; } }) : native;
      } });
      Object.defineProperty(k.prototype, 'adoptedStyleSheets', { ...made,
        get() { const mine = mine_in(this); return mine.length ? there(this).filter(s => !mine.includes(s)) : made.get.call(this); },
        set(v) { const mine = mine_in(this); made.set.call(this, mine.length ? [...v, ...mine] : v); } });
    }
    for (const k of kinds) {
      Object.defineProperty(k.prototype, 'sheet', { configurable: true, enumerable: true, get() { return fresh.has(this) || live.has(this) ? fit(this) : real_of(this); } });
      const off = Object.getOwnPropertyDescriptor(k.prototype, 'disabled');
      if (off) Object.defineProperty(k.prototype, 'disabled', { ...off, get() { const m = live.get(this); return m ? m.sheet.disabled : off.get.call(this); }, set(v) { if (fresh.has(this)) fit(this); const m = live.get(this); if (m) m.sheet.disabled = !!v; else off.set.call(this, v); } });
    }
  }

  // ── import() of its own files, on a page whose rules keep scripts out ──
  // Those rules aren't for an extension's scripts either, and WebKit holds import() to them. The browser puts this in its place
  // (Runner.with_imports). It's the text of the extension's own file that runs, in the extension's own world.
  const imports = /(?<![.\w$@'"`])import\(/g;
  const load = async url => {
    try { return await import(url); }
    catch (e) {
      const at = new URL(url, location.href).href;
      if (!(e instanceof TypeError) || !at.startsWith(info.base)) throw e;
      const text = await (await fetch(at)).text();
      if (/^\s*(import|export)\b/m.test(text)) throw e;           // only a module can run it
      (0, eval)("'use strict';" + text.replace(imports, '__crimson_import('));
      return {};
    }
  };
  if (content && !framed) Object.defineProperty(globalThis, '__crimson_import', { value: load });

  if (info.kind === 'content') { styles_through(); if (globalThis !== top) wait_in_frame(); }
  if (info.kind === 'background' && !info.two) as_worker(api);
  if (!globalThis.requestIdleCallback) {
    globalThis.requestIdleCallback = f => setTimeout(() => { const from = performance.now(); f({ didTimeout: false, timeRemaining: () => Math.max(0, 40 - (performance.now() - from)) }); }, 1);
    globalThis.cancelIdleCallback = clearTimeout;
  }
  // what it stores here is kept until it's taken off
  if (!content && !navigator.storage) Object.defineProperty(navigator, 'storage', { value: { persist: async () => true, persisted: async () => true, estimate: async () => ({ usage: 0, quota: 1e9 }) } });
  globalThis.chrome = api;
  if (!info.chrome) globalThis.browser = api;         // one made for Chrome takes it for Firefox
})

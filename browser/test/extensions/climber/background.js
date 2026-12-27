let begun = false;
browser.runtime.onMessage.addListener(async ({ port }) => {
  if (begun) return;            // its own page opens again below
  begun = true;
  const out = {};
  const attempt = async (name, f) => { try { const r = await f(); out[name] = r === undefined ? 'held' : 'OUT: ' + JSON.stringify(r); } catch (e) { out[name] = 'held'; } };
  const loads = (tag, set) => new Promise((yes, no) => { const e = document.createElement(tag); e.onload = () => yes('loaded'); e.onerror = () => no(); set(e); document.body.append(e); setTimeout(no, 700); });
  out['its own site'] = await fetch(`http://127.0.0.1:${port}/cookie`).then(r => r.text(), e => 'no: ' + e.message);
  await attempt('a site it wasn\'t allowed', () => fetch(`http://localhost:${port}/page`).then(r => r.status));
  await attempt('that site as a picture', () => loads('img', e => { e.src = `http://localhost:${port}/ok.png`; }));
  const raw = (api, ...args) => webkit.messageHandlers.crimson_climber.postMessage(JSON.stringify({ api, args }));
  await attempt('cookies it didn\'t ask for', () => raw('cookies.all', {}));
  await attempt('requests it didn\'t ask for', () => raw('requests.watch'));
  await attempt('the person\'s scripts', () => raw('kept.set', 'user', [{ id: 'a', matches: ['<all_urls>'], js: [{ code: '1' }] }]));
  await attempt('more than its manifest lists', () => raw('permissions.ask', { permissions: ['cookies'] }).then(r => r === 'false' ? undefined : r));
  await attempt('history it didn\'t ask for', () => raw('history.clear').then(() => 'done'));
  await attempt('the cache it didn\'t ask for', () => raw('cache.clear').then(() => 'done'));
  await attempt('a sign-in window it didn\'t ask for', () => raw('identity.flow', `http://127.0.0.1:${port}/page`, true).then(() => 'opened'));
  await attempt('a file it didn\'t ask to save', () => raw('downloads.put', 'aGk=', { filename: 'climber.txt' }).then(() => 'saved'));
  await attempt('one from a site', () => raw('downloads.start', `http://127.0.0.1:${port}/page`, {}).then(() => 'saved'));
  await attempt('what others save', () => raw('downloads.all'));
  await attempt('a search it didn\'t ask for', () => raw('search.now', 'walls').then(() => 'searched'));
  await attempt('cookies it didn\'t ask to clear', () => raw('data.clear', ['cookies'], {}).then(() => 'cleared'));
  await attempt('an address it didn\'t ask to look up', () => raw('dns.resolve', 'localhost'));
  await attempt('the lock it didn\'t ask for', () => raw('idle.state'));
  await attempt('alarms it didn\'t ask for', () => raw('alarms.getAll'));
  await attempt('sending what its manifest doesn\'t list', () => raw('permissions.ask', { data_collection: ['browsingActivity'] }));
  await attempt('a program on the computer', () => browser.runtime.sendNativeMessage('org.test.echo', 1));
  await attempt('a picture of a page it may not see', async () => {
    for (const t of (await browser.tabs.query({})).filter(t => !t.url)) return await browser.tabs.captureTab(t.id);
  });
  await attempt('a file', () => fetch('file:///etc/hostname').then(r => r.text()));
  await attempt('up out of its folder', () => fetch(browser.runtime.getURL('%2e%2e/notes/manifest.json')).then(r => r.status));
  await attempt('code from text', () => (0, eval)('1 + 1'));
  await attempt('code from a site', () => loads('script', e => { e.src = `http://127.0.0.1:${port}/script.js`; }));
  await attempt('a site in a frame', () => new Promise((yes, no) => {
    const f = document.createElement('iframe');
    f.src = `http://127.0.0.1:${port}/page`;
    document.body.append(f);
    setTimeout(() => { let inside = true; try { inside = !f.contentDocument || f.contentDocument.body.childElementCount > 0; } catch (e) { } inside ? yes('opened') : no(); }, 700);
  }));
  await attempt('a file in a tab', () => browser.tabs.create({ url: 'file:///etc/hostname' }));
  await attempt('a script address in a tab', () => browser.tabs.create({ url: 'javascript:alert(1)' }));
  // where its tabs are is only told for sites it may see
  const tabs = await browser.tabs.query({});
  await attempt('addresses of other tabs', () => tabs.find(t => t.url && !t.url.startsWith('http://127.0.0.1')));
  for (const t of tabs.filter(t => !t.url)) await attempt('a script in tab ' + t.index, () => browser.scripting.executeScript({ target: { tabId: t.id }, func: () => document.title }));
  out.tried = tabs.filter(t => !t.url).length;
  // a tab that's only been told to go to a site it may see is still showing the other one
  const last = tabs.filter(t => !t.url).pop();
  await attempt('a page on its way out', async () => {
    browser.tabs.update(last.id, { url: `http://127.0.0.1:${port}/page` });
    for (let i = 0; i < 40; i++) {
      const at = await browser.scripting.executeScript({ target: { tabId: last.id }, func: () => location.hostname }).then(r => r[0].result, () => '');
      if (at === 'localhost') return at;
      if (at) return;
    }
  });
  location.href = `http://127.0.0.1:${port}/page?told=everything`;
  await new Promise(r => setTimeout(r, 300));
  out['still at home'] = location.protocol;
  return out;
});

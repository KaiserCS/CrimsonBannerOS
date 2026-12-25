let waved = 0, rang = '';
browser.alarms.onAlarm.addListener(a => { rang += a.name; });
browser.commands.onCommand.addListener(name => { if (name === 'wave') waved++; });
browser.contentScripts.register({ matches: ['http://127.0.0.1/trip*'], js: [{ code: 'document.documentElement.dataset.registered = typeof browser + [...document.documentElement.classList]' }], css: [{ code: 'p { color: rgb(9, 8, 7) }' }], runAt: 'document_end' });
const own = browser.runtime.getURL('own.html');
browser.runtime.onMessage.addListener((m, from) => {
  if (m.own) return Promise.resolve({ from: from.tab && from.tab.id });
  if (m.waved) return Promise.resolve(waved);
  if (m.go) return trip(m.go, from.tab.id);
});
async function trip(here, tab) {
  const out = {}, attempt = async (name, f) => { try { out[name] = await f(); } catch (e) { out[name] = 'refused: ' + e.message; } };
  const frames = (await browser.webNavigation.getAllFrames({ tabId: tab })).filter(f => f.frameId), frameId = frames.length ? frames[0].frameId : -1;
  out.frames = frames.map(f => new URL(f.url).pathname + ' ' + f.parentFrameId).join();
  await attempt('to the page', () => browser.tabs.sendMessage(tab, 'where', { frameId: 0 }));
  await attempt('to a frame', () => browser.tabs.sendMessage(tab, 'where', { frameId }));
  await attempt('to nobody', () => browser.tabs.sendMessage(tab, 'where', { frameId: 77 }));
  await attempt('everywhere', async () => (await browser.tabs.executeScript(tab, { allFrames: true, code: 'location.pathname' })).sort().join());
  await attempt('style', async () => {
    await browser.tabs.insertCSS(tab, { allFrames: true, cssOrigin: 'author', code: 'h1 { border-top: 3px solid }' });
    return (await browser.tabs.executeScript(tab, { allFrames: true, code: 'getComputedStyle(document.querySelector("h1")).borderTopWidth' })).join();
  });
  await attempt('line', () => new Promise(yes => { const p = browser.tabs.connect(tab, { frameId }); p.onMessage.addListener(m => { yes(m); p.disconnect(); }); p.postMessage('hello'); }));
  await attempt('picture', async () => { const i = await createImageBitmap(await (await fetch(await browser.tabs.captureVisibleTab())).blob()); return i.width > 100; });
  await attempt('own page', async () => {
    const t = await browser.tabs.create({ url: own + '?tab', active: false });
    for (let i = 0; i < 50 && !(await browser.tabs.get(t.id)).title; i++) await new Promise(r => setTimeout(r, 100));
    const said = await browser.tabs.sendMessage(t.id, 'who');
    const found = (await browser.tabs.query({ url: own + '*' })).map(o => o.id === t.id).join();
    await browser.tabs.remove([t.id]);
    out.alarm = said.alarm + ',' + rang;
    out.using = said.using + ',' + typeof Symbol.dispose;
    return [said.me === t.id, said.from === t.id, found].join();
  });
  await attempt('keys', async () => (await browser.commands.getAll()).map(c => c.shortcut).join('|'));
  await attempt('another key', async () => {
    await browser.commands.update({ name: 'tab', shortcut: 'Alt+Shift+Q' });
    const now = (await browser.commands.getAll())[1].shortcut;
    await browser.commands.reset('tab');
    return now + '|' + (await browser.commands.getAll())[1].shortcut;
  });
  await attempt('no key', () => browser.commands.update({ name: 'tab', shortcut: 'Q' }));
  await attempt('history', async () => { await browser.history.addUrl({ url: here + '/added' }); await browser.history.addUrl({ url: here + '/gone' }); await browser.history.deleteUrl({ url: here + '/gone' }); return 'ok'; });
  await attempt('reading history', () => browser.history.search({ text: '' }));
  await attempt('cache', async () => { await browser.browsingData.removeCache({}); return 'ok'; });
  await attempt('idle', () => browser.idle.queryState(60));
  await attempt('program', () => new Promise(yes => {
    const p = browser.runtime.connectNative('org.test.echo'), got = [];
    p.onMessage.addListener(m => { got.push(m); if (got.length === 2) { p.disconnect(); yes(got.join() + p.name); } });
    p.postMessage('one'); p.postMessage('é');
  }));
  await attempt('one message', async () => (await browser.runtime.sendNativeMessage('org.test.echo', { a: [1, 'b'] })).a.join());
  await attempt('no program', () => browser.runtime.sendNativeMessage('org.test.none', 1));
  await attempt('its end', () => new Promise(yes => { const p = browser.runtime.connectNative('org.test.ends'), got = []; p.onMessage.addListener(m => got.push(m)); p.onDisconnect.addListener(q => yes([got, q === p, q.error].join())); }));
  const back = browser.identity.getRedirectURL();
  await attempt('sign in', async () => (await browser.identity.launchWebAuthFlow({ url: here + '/authorize?redirect_uri=' + encodeURIComponent(back), interactive: true })).replace(back, 'back '));
  await attempt('sign in for another', () => browser.identity.launchWebAuthFlow({ url: here + '/authorize?redirect_uri=' + encodeURIComponent('https://example.org/'), interactive: true }));
  return out;
}

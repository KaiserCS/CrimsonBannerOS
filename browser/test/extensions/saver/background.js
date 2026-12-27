let told = '', pressed = '', mark = 'its background', done;
localStorage.before = localStorage.now || 'nothing';
browser.runtime.onInstalled.addListener(d => { told = d.reason; });
browser.notifications.onClicked.addListener(id => { pressed += id; });
async function trip(here) {
  const out = {}, attempt = async (name, f) => { try { out[name] = await f(); } catch (e) { out[name] = 'refused: ' + e.message; } };
  const made = [], changed = [];
  browser.downloads.onCreated.addListener(d => made.push(d.id));
  browser.downloads.onChanged.addListener(c => { if (c.state) changed.push(c.id + ' ' + c.state.current); });
  const end = async id => { for (let i = 0; i < 100; i++) { const [d] = await browser.downloads.search({ id }); if (d.state !== 'in_progress') return d; await new Promise(r => setTimeout(r, 50)); } };
  const words = URL.createObjectURL(new Blob(['hello'], { type: 'text/plain' }));
  const place = d => d.filename.split('/').slice(-2).join('/') + ' ' + d.state + ' ' + d.bytesReceived;
  let first;
  await attempt('words', async () => { first = await browser.downloads.download({ url: words, filename: 'set/notes.txt' }); return place(await end(first)); });
  await attempt('words again', async () => place(await end(await browser.downloads.download({ url: words, filename: 'set/notes.txt', conflictAction: 'overwrite' }))));
  await attempt('a hidden name', async () => (await end(await browser.downloads.download({ url: 'data:text/plain,x', filename: '.profile' }))).filename.split('/').pop());
  await attempt('from a site', async () => place(await end(await browser.downloads.download({ url: here + '/headers', filename: 'set/site.txt' }))));
  await attempt('out of the folder', () => browser.downloads.download({ url: words, filename: '../out.txt' }));
  await attempt('a whole path', () => browser.downloads.download({ url: words, filename: '/tmp/out.txt' }));
  await attempt('a file here', () => browser.downloads.download({ url: 'file:///etc/hostname' }));
  await attempt('taken away', async () => { await browser.downloads.removeFile(first); return (await browser.downloads.search({ id: first }))[0].exists; });
  await attempt('forgotten', async () => (await browser.downloads.erase({ id: first })).length + ' ' + (await browser.downloads.search({})).length);
  out.told = made.length + ' ' + changed.filter(c => c.endsWith(' complete')).length;
  await attempt('engine', async () => (await browser.search.get())[0].name);
  await attempt('localhost', async () => (await browser.dns.resolve('localhost')).addresses.some(a => a === '127.0.0.1' || a === '::1'));
  await attempt('one site', () => browser.browsingData.remove({ hostnames: ['127.0.0.1'] }, { cookies: true }));
  await attempt('tabs', async () => {
    const t = await browser.tabs.create({ url: here + '/page', active: false });
    const two = await browser.tabs.duplicate(t.id);
    await browser.tabs.setZoom(two.id, 1.5);
    const zoom = await browser.tabs.getZoom(two.id);
    await browser.tabs.setZoom(two.id, 1);
    await browser.tabs.remove([t.id, two.id]);
    return [two.index - t.index, zoom].join();
  });
  await attempt('rules', async () => {
    const rule = (id, action, path) => ({ id, action, condition: { urlFilter: here + path + '|', resourceTypes: ['main_frame'] } });
    await browser.declarativeNetRequest.updateSessionRules({ addRules: [rule(1, { type: 'redirect', redirect: { transform: { path: '/page' } } }, '/left'),
      rule(2, { type: 'modifyHeaders', requestHeaders: [{ header: 'X-Visitor', operation: 'set', value: 'by a rule' }] }, '/headers?ruled')] });
    const seen = [];
    for (const path of ['/left', '/headers?ruled']) {
      const t = await browser.tabs.create({ url: here + path, active: false });
      let now;
      for (let i = 0; i < 60 && (now = await browser.tabs.get(t.id)).status !== 'complete'; i++) await new Promise(r => setTimeout(r, 50));
      seen.push(new URL(now.url).pathname, path !== '/left' ? (await browser.tabs.executeScript(t.id, { code: 'document.body.textContent' }))[0] : '');
      await browser.tabs.remove(t.id);
    }
    await browser.declarativeNetRequest.updateSessionRules({ removeRuleIds: [1, 2] });
    return seen.join();
  });
  await attempt('panel', async () => {
    const was = await browser.sidebarAction.isOpen({});
    await browser.sidebarAction.open();
    let seen;
    for (let i = 0; i < 60 && !(seen = globalThis.from_panel); i++) await new Promise(r => setTimeout(r, 50));
    const now = await browser.sidebarAction.isOpen({});
    await browser.sidebarAction.close();
    return [was, now, seen, await browser.sidebarAction.isOpen({})].join();
  });
  done = JSON.stringify(out);
}

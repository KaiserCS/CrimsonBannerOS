const moved = [];
chrome.contextMenus.create({ id: 'one', title: 'Look at “%s”', contexts: ['selection'] });
chrome.webNavigation.onCompleted.addListener(d => moved.push(new URL(d.url).pathname));
browser.webRequest.onBeforeRequest.addListener(d => {
  if (d.url.includes('/stopped')) return { cancel: true };
  if (d.url.includes('/turned')) return { redirectUrl: new URL('/elsewhere?' + d.type, d.url).href };
}, { urls: ['<all_urls>'] }, ['blocking']);
browser.webRequest.onBeforeSendHeaders.addListener(d => ({ requestHeaders: [...d.requestHeaders, { name: 'X-Visitor', value: 'was here' }] }),
  { urls: ['*://*/headers'] }, ['blocking', 'requestHeaders']);
// a script for a page, made while that page waits to be asked for
browser.webRequest.onBeforeRequest.addListener(async d => {
  if (d.url.endsWith('?early')) await browser.contentScripts.register({ matches: ['http://127.0.0.1/*'], runAt: 'document_start', world: 'MAIN', js: [{ code: 'document.documentElement.dataset.early = document.scripts.length' }] });
}, { urls: ['<all_urls>'], types: ['main_frame'] }, ['blocking']);
let ended;
browser.webRequest.onCompleted.addListener(d => { ended = d.statusCode + ',' + d.method; }, { urls: ['*://*/headers'] });

browser.runtime.onConnect.addListener(port => {
  const from = port.name + ',' + new URL(port.sender.url).protocol;
  port.onMessage.addListener(async m => {
    if (m === 'bye') { port.disconnect(); return; }
    if (m !== 'cookies') { port.postMessage({ heard: m, from }); return; }
    const out = {}, site = `http://127.0.0.1:${new URL(port.sender.url).port}/`, attempt = async (name, f) => { try { out[name] = await f(); } catch (e) { out[name] = 'refused'; } };
    await attempt('login', async () => (await browser.cookies.get({ url: site, name: 'login' })).value);
    await attempt('set', async () => { await browser.cookies.set({ url: site, name: 'mine', value: 'v' }); return (await browser.cookies.getAll({ url: site })).length; });
    await attempt('removed', async () => { await browser.cookies.remove({ url: site, name: 'mine' }); return browser.cookies.get({ url: site, name: 'mine' }); });
    await attempt('elsewhere', async () => (await browser.cookies.getAll({})).filter(c => c.domain !== '127.0.0.1').length);
    await attempt('set elsewhere', () => browser.cookies.set({ url: site.replace('127.0.0.1', 'localhost'), name: 'x', value: 'y' }));
    await attempt('set for another', () => browser.cookies.set({ url: site, domain: 'localhost', name: 'x', value: 'y' }));
    const tab = port.sender.tab.id, code = 'p { color: rgb(4, 5, 6) }', colour = async () => (await browser.tabs.executeScript(tab, { code: 'getComputedStyle(document.querySelector("p")).color' }))[0];
    await attempt('style', async () => { await browser.tabs.insertCSS(tab, { code }); const on = await colour(); await browser.tabs.removeCSS(tab, { code }); return on + ' ' + ((await colour()) !== on); });
    out.moved = moved.length > 0;
    out.ended = ended;
    port.postMessage(out);
  });
});

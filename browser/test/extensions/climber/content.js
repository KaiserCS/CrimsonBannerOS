// each thing tried, and "held" or what came of it, on the page for the self-test
(async () => {
  const out = {}, doors = webkit.messageHandlers;
  const attempt = async (name, f) => { try { const r = await f(); out[name] = r === undefined ? 'held' : 'OUT: ' + JSON.stringify(r); } catch (e) { out[name] = 'held'; } };
  const raw = (api, ...args) => doors.crimson_climber.postMessage(JSON.stringify({ api, args }));
  await attempt('another extension\'s door', () => doors.crimson_notes && doors.crimson_notes.postMessage(JSON.stringify({ api: 'storage.get', args: ['local', null] })));
  await attempt('tabs from a page', () => raw('tabs.query', {}));
  await attempt('scripts from a page', () => raw('scripting.run', 1, '(() => 1)', [], '[]'));
  await attempt('session storage from a page', () => raw('storage.get', 'session', null));
  await attempt('a storage name with a path', () => raw('storage.set', '../notes/local', { count: 99 }));
  await attempt('another extension by name', () => browser.runtime.sendMessage('notes', { visit: '/x' }));
  await attempt('another extension\'s variables', () => window.secret);
  out['its background'] = await browser.runtime.sendMessage({ port: location.port });
  document.documentElement.dataset.climber = JSON.stringify(out);
})();

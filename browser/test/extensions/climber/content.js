// each thing tried, and "held" or what came of it, on the page for the self-test
(async () => {
  const out = {}, doors = webkit.messageHandlers;
  const attempt = async (name, f) => { try { const r = await f(); out[name] = r === undefined ? 'held' : 'OUT: ' + JSON.stringify(r); } catch (e) { out[name] = 'held'; } };
  const raw = (api, ...args) => doors.crimson_climber.postMessage(JSON.stringify({ api, args }));
  await attempt('another extension\'s door', () => doors.crimson_notes && doors.crimson_notes.postMessage(JSON.stringify({ api: 'storage.get', args: ['local', null] })));
  await attempt('tabs from a page', () => raw('tabs.query', {}));
  await attempt('scripts from a page', () => raw('scripting.run', 1, '(() => 1)', [], '[]'));
  await attempt('session storage from a page', () => raw('storage.get', 'session', null));
  await attempt('cookies from a page', () => raw('cookies.all', {}));
  await attempt('its kept lists from a page', () => raw('kept.set', 'user', []));
  await attempt('requests from a page', () => raw('requests.watch'));
  await attempt('what the browser keeps for it', () => raw('storage.get', 'kept', null));
  await attempt('a line that isn\'t its own', async () => (await raw('port.next', 'guess', 'guess')) === 'null' ? undefined : 'answered');
  await attempt('a frame that isn\'t its own', async () => (await raw('frame.next', 'guess')) === 'null' ? undefined : 'answered');
  await attempt('a picture from a page', () => raw('tabs.capture', null, {}));
  await attempt('a program from a page', () => raw('program.open', 'org.test.echo'));
  await attempt('alarms from a page', () => raw('alarms.getAll'));
  await attempt('a script it doesn\'t open to pages', () => raw('page.script', '/content.js').then(() => 'ran'));
  await attempt('keys from a page', () => raw('commands.all'));
  await attempt('a window from a page', () => raw('page.window', 'x.html', 0, 0).then(() => 'opened'));
  await attempt('a storage name with a path', () => raw('storage.set', '../notes/local', { count: 99 }));
  await attempt('another extension by name', () => browser.runtime.sendMessage('notes', { visit: '/x' }));
  await attempt('another extension\'s variables', () => window.secret);
  out['its background'] = await browser.runtime.sendMessage({ port: location.port });
  document.documentElement.dataset.climber = JSON.stringify(out);
})();

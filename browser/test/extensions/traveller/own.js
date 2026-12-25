browser.runtime.onMessage.addListener(async m => {
  if (m !== 'who') return;
  const me = await browser.tabs.getCurrent(), told = await browser.runtime.sendMessage({ own: true });
  // the background keeps what's set here, and both hear it
  const rang = new Promise(yes => browser.alarms.onAlarm.addListener(a => yes(a.name)));
  await browser.alarms.create('from a page', { when: Date.now() + 50 });
  const kept = (await browser.alarms.getAll()).map(a => a.name).join(), name = await rang;
  return { me: me && me.id, from: told.from, alarm: [kept, name, await browser.alarms.clear('from a page')].join(), using: [typeof Symbol.dispose, typeof Symbol.asyncDispose].join() };
});

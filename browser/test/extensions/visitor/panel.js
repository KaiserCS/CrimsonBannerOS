(async () => {
  const port = browser.runtime.connect({ name: 'frame' });
  const said = await new Promise(d => { port.onMessage.addListener(m => d(m.heard + '|' + m.from)); port.postMessage('from the frame'); });
  await browser.storage.local.set({ frame: 1 });
  const kept = (await browser.storage.local.get('frame')).frame;
  // it can do what a script in the page can, and no more
  const more = await fetch('/_crimson_door', { method: 'POST', body: '{"key":"guess","api":"cookies.all","args":[{}]}' }).then(r => r.text());
  parent.postMessage([said, kept, typeof browser.tabs, typeof browser.cookies, more[0]].join('|'), '*');
})();

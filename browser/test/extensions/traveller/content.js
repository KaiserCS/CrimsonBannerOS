const root = document.documentElement;
browser.runtime.onMessage.addListener(async m => m === 'where' ? location.pathname : undefined);
browser.runtime.onConnect.addListener(port => port.onMessage.addListener(m => port.postMessage(m + ' ' + location.pathname)));
// the page's rules turn away any style that isn't a file of its own
const style = document.createElement('style');
style.textContent = 'h1 { color: rgb(1, 2, 3) }';
document.head.append(style);
if (top === self) {
  root.dataset.style = style.sheet.cssRules.length + '|' + getComputedStyle(document.querySelector('h1')).color + '|' + [...document.styleSheets].some(s => s.ownerNode === style) + '|' + document.adoptedStyleSheets.length;
  style.textContent = 'h1 { color: rgb(4, 5, 6) }';
  setTimeout(() => {
    root.dataset.changed = getComputedStyle(document.querySelector('h1')).color;
    style.remove();
    setTimeout(() => { root.dataset.taken = String(getComputedStyle(document.querySelector('h1')).color !== 'rgb(4, 5, 6)'); }, 50);
  }, 50);
  addEventListener('load', () => browser.runtime.sendMessage({ go: location.origin }).then(o => { root.dataset.trip = JSON.stringify(o); }));
}

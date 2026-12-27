const back = browser.extension.getBackgroundPage();
back && (back.from_panel = 'found ' + (back.browser.runtime.id === browser.runtime.id));

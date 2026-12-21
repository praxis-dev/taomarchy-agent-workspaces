// Keep this filename versioned: Chromium caches the service worker of an
// extension loaded with --load-extension, and a new name makes it take new
// code.
//
// A web app (WhatsApp, any site started as an app) is a browser window
// without tabs. A link clicked in it is given by the browser to its tabbed
// window used last, on whatever workspace that is. This asks
// agent-workspace-link, which knows the workspaces, where the tab belongs,
// and moves it: to the browser window on the web app's workspace, which the
// helper has put in use, or to a new window there.

const HOST = 'dev.taomarchy.agent_workspaces';
const ANY = { windowTypes: ['normal', 'popup', 'panel', 'app', 'devtools'] };

const pause = (ms) => new Promise((done) => setTimeout(done, ms));

// The tabbed window the helper put in use, once the browser has heard of it.
async function windowInUse(except) {
  for (let tries = 0; tries < 30; tries++) {
    const current = await chrome.windows.getLastFocused({ windowTypes: ['normal'] });
    if (current && current.type === 'normal' && current.id !== except) return current.id;
    await pause(50);
  }
  return null;
}

chrome.webNavigation.onCreatedNavigationTarget.addListener(async (details) => {
  try {
    if (!/^https?:\/\//i.test(details.url || '')) return;
    const [source, target] = await Promise.all([
      chrome.tabs.get(details.sourceTabId),
      chrome.tabs.get(details.tabId),
    ]);
    if (source.windowId === target.windowId) return;
    const [from, to] = await Promise.all([
      chrome.windows.get(source.windowId, ANY),
      chrome.windows.get(target.windowId, ANY),
    ]);
    if (from.type === 'normal' || to.type !== 'normal') return;
    const reply = await chrome.runtime.sendNativeMessage(HOST, {
      url: details.url,
      title: source.title || '',
    });
    const where = reply && reply.to;
    if (where !== 'here' && where !== 'new') return;
    const windowId = where === 'here' ? await windowInUse(target.windowId) : null;
    if (windowId === null) {
      await chrome.windows.create({ tabId: details.tabId, focused: true });
    } else {
      await chrome.tabs.move(details.tabId, { windowId, index: -1 });
      await chrome.tabs.update(details.tabId, { active: true });
    }
  } catch (error) {
    // Without the helper the link stays where the browser put it.
  }
});

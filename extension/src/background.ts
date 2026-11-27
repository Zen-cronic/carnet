// The service worker only wires the right-click menu: "Check with Carnet" opens the side panel and hands it
// the selected text. The model never runs here; the side panel runs it.
import { PENDING_KEY, pendingFrom } from "./selection.ts";

const MENU_ID = "carnet-check";

chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.removeAll(() => {
    chrome.contextMenus.create({ id: MENU_ID, title: "Check with Carnet", contexts: ["selection"] });
  });
});

chrome.contextMenus.onClicked.addListener((info, tab) => {
  if (info.menuItemId !== MENU_ID || !tab) return;
  // Open first, inside the click: Chrome only lets a user gesture open the side panel.
  void chrome.sidePanel.open({ windowId: tab.windowId });
  const pending = pendingFrom(info.selectionText, info.pageUrl ?? tab.url);
  if (pending) void chrome.storage.session.set({ [PENDING_KEY]: pending });
});

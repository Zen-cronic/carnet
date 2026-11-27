// The service worker only wires Chrome's entry points; the model never runs here.
// - "Check with Carnet" on selected text opens the side panel and hands it the selection to check.
// - "Talk about this page with Carnet" (right-click, or the keyboard shortcut) opens the side panel, reads
//   the tab (allowed by that click, activeTab) and hands the page to the side panel's chat.
import { PENDING_KEY, pendingFrom } from "./selection.ts";
import { readAndHandOff } from "./page/read.ts";

const CHECK_ID = "carnet-check";
const TALK_ID = "carnet-talk";
const TALK_COMMAND = "talk-about-page";

chrome.runtime.onInstalled.addListener(() => {
  chrome.contextMenus.removeAll(() => {
    chrome.contextMenus.create({ id: CHECK_ID, title: "Check with Carnet", contexts: ["selection"] });
    chrome.contextMenus.create({ id: TALK_ID, title: "Talk about this page with Carnet", contexts: ["page", "selection"] });
  });
});

chrome.contextMenus.onClicked.addListener((info, tab) => {
  if (!tab) return;
  if (info.menuItemId === CHECK_ID) {
    // Open first, inside the click: Chrome only lets a user gesture open the side panel.
    void chrome.sidePanel.open({ windowId: tab.windowId });
    const pending = pendingFrom(info.selectionText, info.pageUrl ?? tab.url);
    if (pending) void chrome.storage.session.set({ [PENDING_KEY]: pending });
  } else if (info.menuItemId === TALK_ID && tab.id !== undefined) {
    void chrome.sidePanel.open({ windowId: tab.windowId });
    void readAndHandOff(tab.id, tab.windowId);
  }
});

chrome.commands.onCommand.addListener((command, tab) => {
  if (command !== TALK_COMMAND || !tab || tab.id === undefined) return;
  void chrome.sidePanel.open({ windowId: tab.windowId });
  void readAndHandOff(tab.id, tab.windowId);
});

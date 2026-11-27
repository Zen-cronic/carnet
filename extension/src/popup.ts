import "./ui/style.css";
import { grab, mount } from "./app.ts";
import { readAndHandOff } from "./page/read.ts";

const page = grab();
void mount(page);
page.input.focus();

async function openPanel() {
  const win = await chrome.windows.getCurrent();
  if (win.id !== undefined) await chrome.sidePanel.open({ windowId: win.id });
}

// The side panel stays open while you read a page; right-click a sentence there to check it.
document.getElementById("open-panel")?.addEventListener("click", async () => {
  await openPanel();
  window.close();
});

// Clicking the toolbar icon lets Carnet read this tab (activeTab). The side panel opens first, inside the
// click, then the page is read and handed to the panel's chat.
document.getElementById("talk-page")?.addEventListener("click", async () => {
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  const opening = openPanel();
  if (tab?.id !== undefined) await readAndHandOff(tab.id, tab.windowId);
  await opening;
  window.close();
});

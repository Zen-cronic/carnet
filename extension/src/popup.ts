import "./ui/style.css";
import { grab, mount } from "./app.ts";

const page = grab();
void mount(page);
page.input.focus();

// The side panel stays open while you read a page; right-click a sentence there to check it.
document.getElementById("open-panel")?.addEventListener("click", async () => {
  const win = await chrome.windows.getCurrent();
  if (win.id !== undefined) await chrome.sidePanel.open({ windowId: win.id });
  window.close();
});

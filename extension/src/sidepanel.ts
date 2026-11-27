import "./ui/style.css";
import { grab, mount } from "./app.ts";
import { mountChat } from "./chat-panel.ts";
import { PENDING_KEY, isPending, type PendingCheck } from "./selection.ts";

// Two panes: the sentence check and the page chat.
const tabs = { check: document.getElementById("tab-check")!, chat: document.getElementById("tab-chat")! };
const panes = { check: document.getElementById("check-pane")!, chat: document.getElementById("chat-pane")! };
function show(which: "check" | "chat") {
  for (const k of ["check", "chat"] as const) {
    panes[k].hidden = k !== which;
    tabs[k].classList.toggle("is-active", k === which);
    tabs[k].setAttribute("aria-selected", String(k === which));
  }
}
tabs.check.addEventListener("click", () => show("check"));
tabs.chat.addEventListener("click", () => show("chat"));

mountChat(() => show("chat"));

const page = grab();
const app = await mount(page);

async function take(p: PendingCheck) {
  await chrome.storage.session.remove(PENDING_KEY);
  show("check");
  page.input.value = p.text;
  await app.check(p.text, p.from ?? "the page");
}

// A right-click made before this panel finished loading is waiting in session storage.
const waiting = (await chrome.storage.session.get(PENDING_KEY))[PENDING_KEY];
if (isPending(waiting)) await take(waiting);

chrome.storage.onChanged.addListener((changes, area) => {
  const next = changes[PENDING_KEY]?.newValue;
  if (area === "session" && isPending(next)) void take(next);
});

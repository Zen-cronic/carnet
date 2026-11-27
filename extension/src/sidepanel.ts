import "./ui/style.css";
import { grab, mount } from "./app.ts";
import { PENDING_KEY, isPending, type PendingCheck } from "./selection.ts";

const page = grab();
const app = await mount(page);

async function take(p: PendingCheck) {
  await chrome.storage.session.remove(PENDING_KEY);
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

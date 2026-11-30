// Reads the learner's current tab for the page chat. Chrome lets Carnet read a tab only after the learner
// invokes the extension on it (activeTab): a click on the toolbar icon, the right-click menu or the keyboard
// shortcut. Clicks inside the side panel don't count, so every first read starts from one of those, and the
// side panel can read the same tab again until it navigates. The page text and the optional screenshot stay
// in session storage (memory, this browser session) and go only to the model on this computer.
import { collectPage } from "./collect.ts";
import { pageContext, type PageContext } from "./extract.ts";

export const PAGE_KEY = "pageChat";
export const SCREEN_SETTING = "includeScreen";

export interface PageHandoff {
  tabId: number;
  at: number;
  context: PageContext | null;
  /** The visible part of the tab as a JPEG, only when the learner turned "Include what's on screen" on. */
  image: { mimeType: "image/jpeg"; data: string } | null;
  error: string | null;
}

export function isHandoff(x: unknown): x is PageHandoff {
  return !!x && typeof (x as PageHandoff).tabId === "number" && typeof (x as PageHandoff).at === "number";
}

/** The plain words for a page Carnet can't read. */
export function readError(message: string): string {
  if (/Cannot access|must request permission|activeTab|chrome:\/\/|extensions gallery|cannot be scripted/i.test(message)) {
    return "Chrome only lets Carnet read a page after you click the Carnet icon in the toolbar, or right-click the page and choose Talk about this page with Carnet. Chrome's own pages and the Web Store can't be read.";
  }
  return "Carnet couldn't read this page. Try again, or select the French you want to talk about.";
}

export async function readTab(tabId: number, windowId: number | null, withScreen: boolean): Promise<PageHandoff> {
  const at = Date.now();
  try {
    const [res] = await chrome.scripting.executeScript({ target: { tabId }, func: collectPage });
    const context = pageContext(res.result);
    let image: PageHandoff["image"] = null;
    if (withScreen && windowId !== null) {
      // The picture is optional: if Chrome won't capture the tab (its rate limit, a capture error), the text read stays.
      try {
        const url = await chrome.tabs.captureVisibleTab(windowId, { format: "jpeg", quality: 70 });
        image = { mimeType: "image/jpeg", data: url.slice(url.indexOf(",") + 1) };
      } catch {
        image = null;
      }
    }
    return { tabId, at, context, image, error: context ? null : "This page has no text Carnet can read. Select the French you want to talk about." };
  } catch (e) {
    return { tabId, at, context: null, image: null, error: readError(e instanceof Error ? e.message : String(e)) };
  }
}

export async function wantsScreen(): Promise<boolean> {
  return (await chrome.storage.local.get(SCREEN_SETTING))[SCREEN_SETTING] === true;
}

/** Reads the tab and leaves the result for the side panel. */
export async function readAndHandOff(tabId: number, windowId: number | null): Promise<PageHandoff> {
  const handoff = await readTab(tabId, windowId, await wantsScreen());
  await chrome.storage.session.set({ [PAGE_KEY]: handoff });
  return handoff;
}

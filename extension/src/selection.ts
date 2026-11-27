// The text a right-click hands to the side panel, through chrome.storage.session (memory only, this
// browser session, never synced).
export const PENDING_KEY = "pendingCheck";

export interface PendingCheck { text: string; from: string | null; at: number }

/** The page's host name, for the "From …" line; null for pages without one. */
export function hostOf(url: string | undefined): string | null {
  if (!url) return null;
  try {
    const u = new URL(url);
    return u.protocol === "http:" || u.protocol === "https:" ? u.hostname : null;
  } catch {
    return null;
  }
}

export function pendingFrom(selectionText: string | undefined, pageUrl: string | undefined, now = Date.now()): PendingCheck | null {
  const text = (selectionText ?? "").replace(/\s+/g, " ").trim();
  return text ? { text, from: hostOf(pageUrl), at: now } : null;
}

export function isPending(x: unknown): x is PendingCheck {
  return !!x && typeof (x as PendingCheck).text === "string" && typeof (x as PendingCheck).at === "number";
}

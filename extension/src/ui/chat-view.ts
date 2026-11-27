// The page chat's markup, kept apart from its logic (chat/*.ts) so the look can change on its own. Every
// text is escaped. Class names start with "chat-" and reuse the check's "card" style.
import type { PageContext } from "../page/extract.ts";
import { MODES, REPLY_LABEL, CHECK_LABEL, type ChatMode } from "../chat/route.ts";
import { esc } from "./render.ts";

export type ChatMessage =
  | { kind: "user"; text: string; spoken: boolean }
  | { kind: "reply"; text: string; seconds: number; withImage: boolean }
  | { kind: "check"; html: string }
  | { kind: "thinking"; text: string }
  | { kind: "note"; text: string };

export function renderPageHeader(page: PageContext | null, error: string | null, withImage: boolean): string {
  if (!page) {
    return `<div class="chat-page card"><p class="chat-page-title">${esc(error ?? "No page yet.")}</p>`
      + `<p class="muted">Click the Carnet icon in the toolbar and choose Talk about this page, or right-click a page and choose Talk about this page with Carnet (shortcut Alt+Shift+C).</p></div>`;
  }
  const what = page.source === "selection" ? "The text you selected" : "The main text of the page";
  const left = page.dropped > 0 ? ` The model reads the first ${page.text.length.toLocaleString("en")} characters. ${page.dropped.toLocaleString("en")} more are left out.` : "";
  const screen = withImage ? " It also sees a picture of what's on screen." : "";
  const notFrench = page.french ? "" : `<p class="muted">This page doesn't look French. Carnet is for French, but you can still ask about it.</p>`;
  return `<div class="chat-page card">`
    + `<p class="small-label">Talking about${page.host ? ` ${esc(page.host)}` : ""}</p>`
    + `<p class="chat-page-title">${esc(page.title || page.host || "This page")}</p>`
    + `<p class="muted">${esc(`${what}, read on this computer.${left}${screen}`)}</p>${notFrench}`
    + `</div>`;
}

export function renderModes(active: ChatMode): string {
  return MODES.map((m) => `<button type="button" class="secondary chat-mode${m.id === active ? " is-active" : ""}" data-mode="${m.id}" aria-pressed="${m.id === active}">${esc(m.label)}</button>`).join("");
}

/**
 * French puts a space before ? ! ; : » and after «. Turns an ordinary space there into a no-break one, so a
 * "?" never wraps onto a line of its own: a narrow no-break space (U+202F) before ? ! ;, a no-break space
 * (U+00A0) before : and » and after «. For display only: the text sent to the check and the gate is unchanged.
 */
export function frenchSpacing(text: string): string {
  return text
    .replace(/ +(?=[?!;])/g, "\u202F")
    .replace(/ +(?=[:»])/g, "\u00A0")
    .replace(/« +/g, "«\u00A0");
}

export function renderMessage(m: ChatMessage, index: number): string {
  switch (m.kind) {
    case "user":
      return `<div class="chat-msg chat-user"><p>${esc(frenchSpacing(m.text))}</p>${m.spoken ? `<p class="chat-meta">Said aloud, written down on this computer and checked by you</p>` : ""}</div>`;
    case "reply":
      return `<div class="chat-msg chat-reply card"><p class="chat-reply-text">${esc(frenchSpacing(m.text))}</p>`
        + `<p class="chat-meta">${esc(REPLY_LABEL)}${m.withImage ? ", with the screen picture" : ""}</p>`
        + `<button type="button" class="secondary chat-read" data-read="${index}">Read aloud</button></div>`;
    case "check":
      return `<div class="chat-msg chat-check"><p class="chat-meta">${esc(CHECK_LABEL)}</p>${m.html}</div>`;
    case "thinking":
      return `<div class="chat-msg chat-thinking"><p class="checking">${esc(m.text)}</p></div>`;
    case "note":
      return `<div class="chat-msg chat-note"><p class="muted">${esc(m.text)}</p></div>`;
  }
}

export function renderMessages(list: ChatMessage[]): string {
  return list.map(renderMessage).join("");
}

/** How many messages at the top of the log are already shown as they are now; only the rest is redrawn. */
export function unchangedCount(shown: readonly string[], next: readonly string[]): number {
  let n = 0;
  while (n < shown.length && n < next.length && shown[n] === next[n]) n++;
  return n;
}

const shownHtml = new WeakMap<Element, string>();

/**
 * Brings the log up to date without redrawing it: messages already shown stay as they are, and only new or
 * changed ones are added. A new message carries "is-new" until its fade ends, so a message fades in once and
 * the log is never blank or faded while the next turn arrives.
 */
export function patchLog(log: HTMLElement, list: ChatMessage[]): void {
  const next = list.map(renderMessage);
  const nodes = [...log.children];
  const keep = unchangedCount(nodes.map((n) => shownHtml.get(n) ?? ""), next);
  for (const n of nodes.slice(keep)) n.remove();
  for (const html of next.slice(keep)) {
    const t = document.createElement("template");
    t.innerHTML = html;
    const node = t.content.firstElementChild;
    if (!node) continue;
    node.classList.add("is-new");
    node.addEventListener("animationend", (e) => { if (e.target === node) node.classList.remove("is-new"); });
    shownHtml.set(node, html);
    log.append(node);
  }
}

export type MicState = "idle" | "recording" | "transcribing" | "off" | "get" | "getting";

export function micLabel(state: MicState): string {
  return { idle: "Speak", recording: "Stop", transcribing: "Writing it down…", off: "Voice off", get: "Download French speech", getting: "Downloading…" }[state];
}

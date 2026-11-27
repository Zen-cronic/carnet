// Runs inside the learner's tab, injected by chrome.scripting.executeScript only when they ask about the
// page (activeTab: no host permissions). It must be self-contained: Chrome serializes the function, so it
// can't use anything from the module around it. It reads text only and changes nothing on the page.
import type { RawPage } from "./extract.ts";

export function collectPage(): RawPage {
  const SKIP = "nav, header, footer, aside, form, menu, [role=navigation], [role=banner], [role=contentinfo], [role=complementary], [aria-hidden=true], .navbox, .infobox, .reference, .references, .mw-editsection, .toc, #toc, .sidebar, .noprint";
  const BLOCKS = "h1, h2, h3, p, li, blockquote, figcaption, dd, td";
  const visible = (el: Element) => {
    const s = getComputedStyle(el);
    return s.display !== "none" && s.visibility !== "hidden" && (el as HTMLElement).offsetParent !== null;
  };
  const textOf = (el: Element) => ((el as HTMLElement).innerText ?? el.textContent ?? "").replace(/\s+/g, " ").trim();
  // The main container: an explicit one if the page marks it, otherwise the element holding the most
  // paragraph text.
  let main: Element | null = document.querySelector("article, main, [role=main], #mw-content-text, #content");
  if (!main) {
    const counts = new Map<Element, number>();
    for (const p of Array.from(document.querySelectorAll("p"))) {
      const parent = p.parentElement;
      if (parent) counts.set(parent, (counts.get(parent) ?? 0) + textOf(p).length);
    }
    let best = 0;
    for (const [el, n] of counts) if (n > best) { best = n; main = el; }
  }
  const blocks = [];
  for (const el of Array.from(document.querySelectorAll(BLOCKS))) {
    // A block inside another block (a p inside an li) is read once, through its outer block.
    if (el.parentElement?.closest(BLOCKS)) continue;
    if (!visible(el)) continue;
    const text = textOf(el);
    if (!text) continue;
    const linkChars = Array.from(el.querySelectorAll("a")).reduce((n, a) => n + textOf(a).length, 0);
    blocks.push({
      tag: el.tagName.toLowerCase(),
      text: text.slice(0, 2000),
      linkDensity: text.length ? Math.min(1, linkChars / text.length) : 0,
      boilerplate: !!el.closest(SKIP),
      main: !!main && main.contains(el),
    });
    if (blocks.length >= 400) break;
  }
  return {
    title: document.title,
    url: location.href,
    lang: document.documentElement.lang || "",
    selection: String(getSelection() ?? "").slice(0, 4000),
    blocks,
  };
}

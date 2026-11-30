// What the page chat reads from the current tab, decided in code. The tab's DOM is walked by
// `collectPage` (injected with chrome.scripting, only when the learner acts); everything after that is
// plain data, so it is unit-tested here: the selection wins, otherwise the main readable text, trimmed
// to fit Chrome's on-device model.

export interface Block {
  /** The element's tag, lower case: p, h1, h2, h3, li, blockquote, td, figcaption, dd. */
  tag: string;
  text: string;
  /** Share of the block's characters inside links (0 to 1). */
  linkDensity: number;
  /** Inside nav, header, footer, aside, form, menus or a hidden element. */
  boilerplate: boolean;
  /** Inside the page's main content (article, main, [role=main], or the densest container). */
  main: boolean;
}

export interface RawPage {
  title: string;
  url: string;
  lang: string;
  selection: string;
  blocks: Block[];
}

export interface PageContext {
  source: "selection" | "page";
  title: string;
  host: string | null;
  lang: string;
  text: string;
  /** Characters dropped to fit the budget. */
  dropped: number;
  /** The text holds French, by the page's lang attribute or by its words. */
  french: boolean;
}

/** Room for the page in the chat's prompt. Chrome 158's built-in model takes 9,216 tokens per
 * session; the chat also needs room for its instructions and several turns. */
export const PAGE_BUDGET = 5000;
export const SELECTION_MIN = 2;

const clean = (s: string) => s.replace(/\s+/g, " ").trim();

const FRENCH_WORDS = new Set([
  "le", "la", "les", "un", "une", "des", "du", "de", "et", "est", "sont", "dans", "pour", "avec", "sur", "pas",
  "que", "qui", "il", "elle", "nous", "vous", "ils", "elles", "je", "tu", "au", "aux", "ce", "cette", "mon", "ma",
  "mes", "son", "sa", "ses", "leur", "très", "mais", "ou", "où", "à", "été", "être", "avoir", "fait", "plus", "on",
  "y", "en", "ne", "se", "par", "comme", "aussi", "bien", "chez", "quand", "c'est", "j'ai", "était", "oui", "non",
  "merci", "bonjour", "salut", "moi", "toi", "lui", "parce", "pourquoi", "comment", "beaucoup", "peu", "aime", "suis",
  "te", "ton", "ta", "tes", "nos", "vos", "notre", "votre",
]);

/** Whether a text reads as French: its share of common French words, accents and elisions. Short texts
 * need a clearer signal. Used to decide which chat turns go through the dictionary check. */
export function looksFrench(text: string): boolean {
  const t = text.toLowerCase();
  const words = t.match(/[a-zàâäçéèêëîïôöûùüÿœæ]+(?:'[a-zàâäçéèêëîïôöûùüÿœæ]+)?/g) ?? [];
  if (words.length === 0) return false;
  let score = 0;
  for (const w of words) {
    // "me" is a French pronoun too ("il me parle"); here it counts for French, not against it.
    if (FRENCH_WORDS.has(w) || w === "me") score += 1;
    else if (/^(?:[cdjlmnst]|qu)'/.test(w)) score += 1;
    else if (/[àâçéèêëîïôûùœ]/.test(w)) score += 0.7;
  }
  const english = (t.match(/\b(the|is|are|what|does|why|how|this|that|mean|means|word|of|to|and|in|it|you|can|please)\b/g) ?? []).length;
  const share = (score - english) / words.length;
  return words.length < 4 ? share >= 0.5 : share >= 0.3;
}

const ENGLISH = /\b(the|is|are|was|what|does|do|why|how|this|that|mean|means|word|of|to|and|in|it|you|can|please|me|i|my|yes|no)\b/g;

/** Whether a text reads as English (more English words than French ones): used in practice turns. */
export function looksEnglish(text: string): boolean {
  const t = text.toLowerCase();
  const english = (t.match(ENGLISH) ?? []).length;
  const words = t.match(/[a-zàâäçéèêëîïôöûùüÿœæ']+/g) ?? [];
  const french = words.filter((w) => FRENCH_WORDS.has(w) || /[àâçéèêëîïôûùœ]/.test(w)).length;
  return english > french;
}

/** Keeps whole sentences up to the budget, from the start; says how much was dropped. */
export function trimToBudget(text: string, budget = PAGE_BUDGET): { text: string; dropped: number } {
  const t = clean(text);
  if (t.length <= budget) return { text: t, dropped: 0 };
  const cut = t.slice(0, budget);
  const end = Math.max(cut.lastIndexOf(". "), cut.lastIndexOf("! "), cut.lastIndexOf("? "), cut.lastIndexOf("» "));
  const kept = end > budget * 0.6 ? cut.slice(0, end + 1) : cut.slice(0, cut.lastIndexOf(" ") > 0 ? cut.lastIndexOf(" ") : budget) + " …";
  return { text: kept, dropped: t.length - kept.replace(/ …$/, "").length };
}

/** The readable text of a page from its blocks: main content first, boilerplate and link lists out,
 * repeated lines once, headings kept as their own lines. */
export function mainText(blocks: Block[]): string {
  const useful = (b: Block) => !b.boilerplate && b.linkDensity < 0.5 && clean(b.text).length > 0;
  const heading = (b: Block) => /^h[1-6]$/.test(b.tag);
  const body = (b: Block) => heading(b) || clean(b.text).length >= 25 || (b.tag === "li" && clean(b.text).length >= 12);
  const inMain = blocks.filter((b) => b.main && useful(b) && body(b));
  const chosen = inMain.filter((b) => !heading(b)).length >= 2 ? inMain : blocks.filter((b) => useful(b) && body(b));
  const seen = new Set<string>();
  const lines: string[] = [];
  for (const b of chosen) {
    const t = clean(b.text);
    if (seen.has(t)) continue;
    seen.add(t);
    lines.push(heading(b) ? `## ${t}` : t);
  }
  // A trailing heading with nothing under it adds nothing.
  while (lines.length && lines.at(-1)!.startsWith("## ")) lines.pop();
  return lines.join("\n");
}

export function hostOf(url: string): string | null {
  try {
    const u = new URL(url);
    return u.protocol === "http:" || u.protocol === "https:" ? u.hostname : null;
  } catch {
    return null;
  }
}

/** The page context the chat reads: the selection if the learner made one, otherwise the main text. */
export function pageContext(raw: RawPage, budget = PAGE_BUDGET): PageContext | null {
  const selection = clean(raw.selection);
  const useSelection = selection.split(" ").length >= SELECTION_MIN;
  const full = useSelection ? selection : mainText(raw.blocks);
  if (!full) return null;
  // Line breaks between blocks are kept; trimming works on the joined text.
  const lines = full.split("\n");
  let used = 0;
  const kept: string[] = [];
  for (const line of lines) {
    if (used + line.length + 1 > budget) {
      if (kept.length === 0) kept.push(trimToBudget(line, budget).text);
      break;
    }
    kept.push(line);
    used += line.length + 1;
  }
  const text = kept.join("\n");
  const lang = (raw.lang || "").toLowerCase();
  return {
    source: useSelection ? "selection" : "page",
    title: clean(raw.title),
    host: hostOf(raw.url),
    lang,
    text,
    dropped: Math.max(0, full.length - text.length),
    french: lang.startsWith("fr") || looksFrench(text.slice(0, 600)),
  };
}

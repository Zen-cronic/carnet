// Words in a French transcript, for comparing two versions of the same sentence: what was said and what
// was written down, or two transcripts of the same recording. Case, punctuation, curly apostrophes and
// hyphens don't count; small numbers written as digits count as the words.

const UNITS = ["zéro", "un", "deux", "trois", "quatre", "cinq", "six", "sept", "huit", "neuf", "dix", "onze", "douze", "treize", "quatorze", "quinze", "seize", "dix-sept", "dix-huit", "dix-neuf", "vingt"];
const TENS: Record<number, string> = { 20: "vingt", 30: "trente", 40: "quarante", 50: "cinquante" };

/** 0 to 59 in words, the range of clock times and small counts; other numbers stay as digits. */
export function frenchNumber(n: number): string | null {
  if (!Number.isInteger(n) || n < 0 || n > 59) return null;
  if (n <= 20) return UNITS[n];
  const ten = Math.floor(n / 10) * 10;
  const unit = n % 10;
  if (unit === 0) return TENS[ten];
  return unit === 1 ? `${TENS[ten]} et un` : `${TENS[ten]}-${UNITS[unit]}`;
}

/** The words of a transcript, lower case, without punctuation. */
export function normaliseWords(text: string): string[] {
  let t = text.normalize("NFC").toLowerCase();
  t = t.replace(/[’‘`´]/g, "'");
  // Clock times: "8h", "8 h", "8h30", "8:30" are said "huit heures (trente)".
  t = t.replace(/\b(\d{1,2})\s*(?:h|:)\s*(\d{2})?\b/g, (_m, h: string, m?: string) => {
    const hw = frenchNumber(Number(h)) ?? h;
    const hours = `${hw} ${Number(h) === 1 ? "heure" : "heures"}`;
    return m ? `${hours} ${frenchNumber(Number(m)) ?? m}` : hours;
  });
  t = t.replace(/\b\d+\b/g, (d) => frenchNumber(Number(d)) ?? d);
  // Hyphens join words ("est-ce", "dix-huit"); count the parts as words.
  t = t.replace(/[-‐‑–—]/g, " ");
  // Keep letters, digits and the apostrophe inside a word ("j'ai" is one word as written).
  t = t.replace(/[^\p{L}\p{N}']+/gu, " ").replace(/(^|\s)'+|'+(?=\s|$)/g, " ");
  return t.split(/\s+/).filter(Boolean);
}

/** Word-level edit distance (substitutions, insertions, deletions) between two word lists. */
export function wordEdits(ref: string[], hyp: string[]): number {
  let prev = Array.from({ length: hyp.length + 1 }, (_, j) => j);
  for (let i = 1; i <= ref.length; i++) {
    const row = [i];
    for (let j = 1; j <= hyp.length; j++) {
      row[j] = Math.min(prev[j] + 1, row[j - 1] + 1, prev[j - 1] + (ref[i - 1] === hyp[j - 1] ? 0 : 1));
    }
    prev = row;
  }
  return prev[hyp.length];
}

export interface WordScore {
  /** Words in what was said. */
  words: number;
  /** Words wrong: substituted, missing or added. */
  errors: number;
  /** errors / words (can pass 1 when words were added). */
  wer: number;
  /** The same words, after case and punctuation are set aside. */
  exact: boolean;
  /** At most one word wrong: quick to fix in the message box. */
  usable: boolean;
}

/** How close a transcript is to what was said. */
export function scoreTranscript(said: string, heard: string): WordScore {
  const ref = normaliseWords(said);
  const hyp = normaliseWords(heard);
  const errors = wordEdits(ref, hyp);
  const words = ref.length;
  return { words, errors, wer: words ? errors / words : hyp.length ? 1 : 0, exact: errors === 0, usable: errors <= 1 };
}

/** How much two transcripts of one recording agree, from 0 (nothing alike) to 1 (the same words). */
export function agreement(a: string, b: string): number {
  const x = normaliseWords(a);
  const y = normaliseWords(b);
  const longest = Math.max(x.length, y.length);
  if (!longest) return 1;
  return 1 - wordEdits(x, y) / longest;
}

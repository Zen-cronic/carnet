// TypeScript port of carnet ios/Carnet/Check/CheckPresentation.swift (carnet main 8242bfd):
// CheckPresentation (cards, upheld changes, the corrected sentence the screen shows), Tokenizer, WordDiff,
// RewriteGuard, DiffExplainer and ChangeRefutation. ChangeSite is left out: only the Challenge flow uses it.
// String.Index ranges become [lo, hi) UTF-16 offsets.

import { Lexicon, normalize, fold, formKey, closedClass, isClosedClass, stripReflexive, agreementKey, type Agreement, type NounFact, type Tense } from "./lexicon.ts";
import { FactVerifier, type CheckResult, type CheckReport, type FactCheckRecord, type GrammarFact, type Chip } from "./answer-checker.ts";

export interface Range { lo: number; hi: number }
const rng = (lo: number, hi: number): Range => ({ lo, hi });
const isEmpty = (r: Range) => r.lo >= r.hi;
/** Swift Range.overlaps: empty ranges never overlap. */
const overlaps = (a: Range, b: Range) => !(b.hi <= a.lo || a.hi <= b.lo || isEmpty(a) || isEmpty(b));
const contains = (r: Range, x: number) => r.lo <= x && x < r.hi;
const isApostrophe = (c: string | undefined) => c === "'" || c === "’";
const lastChar = (s: string): string | undefined => (s.length ? [...s].at(-1) : undefined);
const isWhitespace = (c: string | undefined) => c !== undefined && /^\s$/u.test(c);
const charCount = (s: string) => [...s].length;
const disjoint = <T>(a: Iterable<T>, b: Set<T>) => { for (const x of a) if (b.has(x)) return false; return true; };
const arraysEqual = (a: string[], b: string[]) => a.length === b.length && a.every((x, i) => x === b[i]);
const isLetterChar = (c: string | undefined) => c !== undefined && /^\p{L}$/u.test(c);
const isNumberChar = (c: string | undefined) => c !== undefined && /^\p{N}$/u.test(c);
const isLowerChar = (c: string | undefined) => c !== undefined && /^\p{Ll}$/u.test(c);
const isUpperChar = (c: string | undefined) => c !== undefined && /^\p{Lu}$/u.test(c);
const firstChar = (s: string): string | undefined => [...s][0];

export type FactLineStatus =
  | { kind: "checked" }
  | { kind: "corrected"; modelSaid: string }
  | { kind: "removed" }
  | { kind: "unchecked" }
  | { kind: "fromDictionary" };
export interface FactLine {
  text: string;
  status: FactLineStatus;
  /** Not in the Swift type: the fact behind the line, kept for reports on card facts. */
  fact?: GrammarFact;
}
const isCorrection = (s: FactLineStatus) => s.kind === "corrected";

export type Run = { kind: "text"; text: string } | { kind: "change"; wrong: string; right: string } | { kind: "kept"; text: string };

export interface Card {
  id: number;
  wrong: string;
  right: string;
  explanation: string | null;
  facts: FactLine[];
  source: "model" | "diff";
  at: number | null;
  /** Not in the Swift type: the edit this card marks in the learner's text. */
  mark?: { range: Range; right: string };
}

export interface Upheld { id: number; words: string; rejected: string; fact: FactLine; at: number | null }
export function upheldSentence(u: Upheld): string {
  if (u.fact.status.kind === "corrected") return `Your words were right: ${u.fact.text}. The model said ${u.fact.status.modelSaid}.`;
  return `Your words were right: ${u.fact.text}.`;
}

// Tokenizer

export interface Token { text: string; key: string; range: Range }

function codePointAt(text: string, i: number): [string, number] {
  const cp = text.codePointAt(i)!;
  const ch = String.fromCodePoint(cp);
  return [ch, i + ch.length];
}
function charBefore(text: string, e: number): [string, number] {
  let s = e - 1;
  const c = text.charCodeAt(s);
  if (c >= 0xdc00 && c <= 0xdfff && s > 0) {
    const h = text.charCodeAt(s - 1);
    if (h >= 0xd800 && h <= 0xdbff) s -= 1;
  }
  return [text.slice(s, e), s];
}
function isEdgePunctuation(c: string): boolean {
  if (c === "'" || c === "’" || c === "-") return false;
  return /^[\p{P}\p{S}]+$/u.test(c);
}

export const Tokenizer = {
  tokens(text: string): Token[] {
    const out: Token[] = [];
    let start: number | null = null;
    const close = (end: number) => {
      if (start === null) return;
      let s = start;
      start = null;
      let e = end;
      while (s < e) {
        const [c, n] = codePointAt(text, s);
        if (!isEdgePunctuation(c)) break;
        s = n;
      }
      while (s < e) {
        const [c, p] = charBefore(text, e);
        if (!isEdgePunctuation(c)) break;
        e = p;
      }
      if (!(s < e)) return;
      const piece = text.slice(s, e);
      const key = normalize(piece).replaceAll("œ", "oe").replaceAll("æ", "ae");
      if (key.length > 0) out.push({ text: piece, key, range: rng(s, e) });
    };
    let i = 0;
    while (i < text.length) {
      const [c, next] = codePointAt(text, i);
      if (isWhitespace(c)) close(i);
      else {
        if (start === null) start = i;
        if (c === "'" || c === "’") close(next);
      }
      i = next;
    }
    close(text.length);
    return out.filter((t) => /[\p{L}\p{N}]/u.test(t.key));
  },

  text(tokens: Token[], source: string): string {
    if (tokens.length === 0) return "";
    return source.slice(tokens[0].range.lo, tokens[tokens.length - 1].range.hi);
  },

  find(phrase: string, text: string): Range | null {
    const needle = Tokenizer.tokens(phrase).map((t) => t.key);
    if (needle.length === 0) return null;
    const hay = Tokenizer.tokens(text);
    if (hay.length < needle.length) return null;
    for (let s = 0; s <= hay.length - needle.length; s++) {
      if (arraysEqual(hay.slice(s, s + needle.length).map((t) => t.key), needle)) return rng(hay[s].range.lo, hay[s + needle.length - 1].range.hi);
    }
    return null;
  },
};
const keys = (text: string) => Tokenizer.tokens(text).map((t) => t.key);

// WordDiff

export interface Hunk { old: Range; new: Range }
export const WordDiff = {
  hunks(a: string[], b: string[]): Hunk[] {
    const n = a.length, m = b.length;
    const lcs: number[][] = Array.from({ length: n + 1 }, () => new Array(m + 1).fill(0));
    for (let i = n - 1; i >= 0; i--) for (let j = m - 1; j >= 0; j--) lcs[i][j] = a[i] === b[j] ? lcs[i + 1][j + 1] + 1 : Math.max(lcs[i + 1][j], lcs[i][j + 1]);
    const out: Hunk[] = [];
    let i = 0, j = 0;
    let oldStart: number | null = null, newStart: number | null = null;
    const flush = () => {
      if (oldStart !== null && newStart !== null) out.push({ old: rng(oldStart, i), new: rng(newStart, j) });
      oldStart = null;
      newStart = null;
    };
    while (i < n || j < m) {
      if (i < n && j < m && a[i] === b[j]) {
        flush();
        i++;
        j++;
      } else {
        if (oldStart === null) { oldStart = i; newStart = j; }
        if (j < m && (i === n || lcs[i][j + 1] >= lcs[i + 1][j])) j++;
        else i++;
      }
    }
    flush();
    return out;
  },
};

const slice = <T>(xs: T[], r: Range) => xs.slice(r.lo, r.hi);
const prefix3 = (tokens: Token[], from: number) => tokens.slice(from, from + 3).map((t) => t.key);

// RewriteGuard

const personalPronouns = new Set(["je", "tu", "il", "elle", "on", "nous", "vous"]);
const subjectWords = new Set(["je", "j'", "tu", "il", "elle", "on", "nous", "vous", "ils", "elles", "c'", "ce", "qui"]);
const negations = new Set(["pas", "jamais", "plus", "rien", "personne", "aucun", "aucune", "ni"]);
const negationMarkers = new Set(["ne", "n'"]);
const opposites: [string, string][] = [
  ["toujours", "jamais"], ["souvent", "jamais"], ["souvent", "rarement"], ["tôt", "tard"], ["hier", "demain"],
  ["avant", "après"], ["plus", "moins"], ["beaucoup", "peu"], ["bien", "mal"], ["oui", "non"],
  ["devant", "derrière"], ["avec", "sans"], ["sur", "sous"], ["ici", "là-bas"], ["près", "loin"],
];
const articles = new Set(["le", "la", "l'", "les", "un", "une", "des"]);
const timeNouns: Record<string, string> = {
  lundi: "m", mardi: "m", mercredi: "m", jeudi: "m", vendredi: "m", samedi: "m", dimanche: "m",
  matin: "m", midi: "m", "après-midi": "m", soir: "m", "week-end": "m", weekend: "m",
  nuit: "f", "matinée": "f", "soirée": "f", "journée": "f", semaine: "f",
};
const weekdays = new Set(["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]);
const numberWords = new Set([
  "deux", "trois", "quatre", "cinq", "six", "sept", "huit", "neuf", "dix", "onze", "douze", "treize",
  "quatorze", "quinze", "seize", "vingt", "trente", "quarante", "cinquante", "soixante", "cent", "mille",
]);
const months = new Set([
  "janvier", "février", "fevrier", "mars", "avril", "mai", "juin", "juillet", "août", "aout", "septembre", "octobre",
  "novembre", "décembre", "decembre",
]);
const streetWords = new Set(["rue", "avenue", "boulevard", "chemin", "place", "route", "allée", "impasse", "quai", "bis", "ter"]);
const presentTimeWords = new Set(["maintenant", "actuellement", "aujourd'"]);
const timeWords = new Set([...weekdays,
  "an", "année", "mois", "semaine", "week-end", "weekend", "été", "hiver", "printemps", "automne", "soir", "nuit",
  "matin", "fois", "jour", "siècle",
]);
const spanWords = new Set([
  "an", "ans", "année", "années", "mois", "semaine", "semaines", "jour", "jours", "heure", "heures", "minute", "minutes",
  "siècle", "siècles", "longtemps",
]);
const contractedArticles = new Set(["du", "au", "aux"]);
const possessives = new Set(["mon", "ma", "mes", "ton", "ta", "tes", "son", "sa", "ses", "notre", "nos", "votre", "vos", "leur", "leurs"]);
const nounPhraseOpeners = new Set([...articles, "du", ...possessives, "ce", "cet", "cette", "ces"]);
const placeWords = new Set(["à", "au", "aux", "en", "chez", "dans", "y"]);
const ridden = new Set(["vélo", "pied", "cheval", "moto", "scooter", "trottinette"]);
const adverbs = new Set(["très", "trop", "assez", "si", "plus", "moins", "aussi", "bien", "vraiment", "toujours", "encore", "déjà", "pas", "jamais", "tellement", "souvent", "parfois", "un", "peu"]);
const linkingVerbs = new Set(["être", "sembler", "devenir", "rester", "paraître"]);
const clauseWords = new Set(["que", "qu'", "qui", "et", "mais", "ou", "car", "quand", "si", "comme", "parce", "puisque", "puisqu'", "lorsque", "lorsqu'", "où", "dont", "donc"]);
const subjectPronouns: Record<string, Agreement> = {
  il: { gender: "m", plural: false }, elle: { gender: "f", plural: false },
  ils: { gender: "m", plural: true }, elles: { gender: "f", plural: true },
};
const determiners: Record<string, { gender: string | null; plural: boolean }> = {
  le: { gender: "m", plural: false }, la: { gender: "f", plural: false }, "l'": { gender: null, plural: false }, les: { gender: null, plural: true },
  un: { gender: "m", plural: false }, une: { gender: "f", plural: false }, des: { gender: null, plural: true }, du: { gender: "m", plural: false }, au: { gender: "m", plural: false }, aux: { gender: null, plural: true },
  mon: { gender: "m", plural: false }, ma: { gender: "f", plural: false }, mes: { gender: null, plural: true }, ton: { gender: "m", plural: false }, ta: { gender: "f", plural: false }, tes: { gender: null, plural: true },
  son: { gender: "m", plural: false }, sa: { gender: "f", plural: false }, ses: { gender: null, plural: true }, ce: { gender: "m", plural: false }, cet: { gender: "m", plural: false }, cette: { gender: "f", plural: false },
  ces: { gender: null, plural: true }, notre: { gender: null, plural: false }, votre: { gender: null, plural: false }, nos: { gender: null, plural: true }, vos: { gender: null, plural: true },
  leur: { gender: null, plural: false }, leurs: { gender: null, plural: true }, chaque: { gender: null, plural: false }, quelques: { gender: null, plural: true }, plusieurs: { gender: null, plural: true },
};
const det = (k: string) => (Object.hasOwn(determiners, k) ? determiners[k] : undefined);

export interface Piece { old: Range; new: Range }

export const RewriteGuard = {
  pieces(old: Range, nw: Range, inputTokens: Token[], correctedTokens: Token[], lexicon: Lexicon): Piece[] {
    const oc = old.hi - old.lo, nc = nw.hi - nw.lo;
    if (oc === nc) return Array.from({ length: oc }, (_, k) => ({ old: rng(old.lo + k, old.lo + k + 1), new: rng(nw.lo + k, nw.lo + k + 1) }));
    const a = Array.from({ length: oc }, (_, k) => RewriteGuard.lemmaKeys(inputTokens[old.lo + k].key, lexicon));
    const b = Array.from({ length: nc }, (_, k) => RewriteGuard.lemmaKeys(correctedTokens[nw.lo + k].key, lexicon));
    const n = a.length, m = b.length;
    const lcs: number[][] = Array.from({ length: n + 1 }, () => new Array(m + 1).fill(0));
    for (let i = n - 1; i >= 0; i--) for (let j = m - 1; j >= 0; j--) lcs[i][j] = !disjoint(a[i], b[j]) ? lcs[i + 1][j + 1] + 1 : Math.max(lcs[i + 1][j], lcs[i][j + 1]);
    const out: Piece[] = [];
    let i = 0, j = 0, gapI = 0, gapJ = 0;
    const flush = () => {
      if (gapI < i || gapJ < j) out.push({ old: rng(old.lo + gapI, old.lo + i), new: rng(nw.lo + gapJ, nw.lo + j) });
    };
    while (i < n || j < m) {
      if (i < n && j < m && !disjoint(a[i], b[j]) && lcs[i][j] === lcs[i + 1][j + 1] + 1) {
        flush();
        out.push({ old: rng(old.lo + i, old.lo + i + 1), new: rng(nw.lo + j, nw.lo + j + 1) });
        i++;
        j++;
        gapI = i;
        gapJ = j;
      } else if (j < m && (i === n || lcs[i][j + 1] >= lcs[i + 1][j])) j++;
      else i++;
    }
    flush();
    return out;
  },

  changesMeaning(piece: Piece, inputTokens: Token[], correctedTokens: Token[], corrected: string, lexicon: Lexicon): boolean {
    const w = slice(inputTokens, piece.old).map((t) => t.key);
    const r = slice(correctedTokens, piece.new).map((t) => t.key);
    if (w.length === 0) {
      if (RewriteGuard.addsUnitAfterNumber(piece, inputTokens, correctedTokens, lexicon)) return false;
      if (RewriteGuard.addsMissingInfinitive(piece, inputTokens, correctedTokens, lexicon)) return false;
      return r.some((x) => !lexicon.knows(x) || !RewriteGuard.isGrammarWord(x, lexicon));
    }
    if (r.length === 0) {
      for (let i = piece.old.lo; i < piece.old.hi; i++) if (RewriteGuard.dropsTimeArticle(i, inputTokens)) return true;
      for (let i = piece.old.lo; i < piece.old.hi; i++) {
        const k = inputTokens[i].key;
        const repeated = (i > 0 && inputTokens[i - 1].key === k) || (i + 1 < inputTokens.length && inputTokens[i + 1].key === k);
        if (!repeated && (!RewriteGuard.isGrammarWord(k, lexicon) || negations.has(k) || negationMarkers.has(k))) return true;
      }
      return false;
    }
    const oneToOne = w.length === 1 && r.length === 1;
    if (RewriteGuard.addsPossessive(piece, inputTokens, correctedTokens, lexicon)) return true;
    if (RewriteGuard.addsArticleBeforeNumber(piece, inputTokens, correctedTokens)) return true;
    if (RewriteGuard.rewritesEn(piece, inputTokens, correctedTokens)) return true;
    if (oneToOne) {
      if (RewriteGuard.takesOutNegation(piece, inputTokens, correctedTokens, lexicon)) return true;
      if (opposites.some(([x, y]) => (x === w[0] && y === r[0]) || (x === r[0] && y === w[0]))) return true;
      if (RewriteGuard.dropsParticipleAccent(piece, inputTokens, correctedTokens, lexicon)) return true;
      if (RewriteGuard.changesTense(piece, inputTokens, correctedTokens, corrected, lexicon)) return true;
    }
    const wl = w.map((x) => RewriteGuard.lemmaKeys(x, lexicon));
    const rl = r.map((x) => RewriteGuard.lemmaKeys(x, lexicon));
    if (oneToOne && !disjoint(wl[0], rl[0])) return false;
    if (oneToOne && RewriteGuard.isClipped(w[0], r[0], lexicon)) return true;
    if (oneToOne) {
      const a = closedClass.get(w[0]), b = closedClass.get(r[0]);
      if (a !== undefined && b !== undefined && a !== b && personalPronouns.has(a) && personalPronouns.has(b)) return true;
    }
    if (oneToOne && isClosedClass(w[0]) && !isClosedClass(r[0]) && RewriteGuard.isAuxiliaryForm(r[0], lexicon)) {
      const at = piece.new.lo;
      const afterSubject = at > 0 && subjectWords.has(correctedTokens[at - 1].key);
      const beforeParticiple = at + 1 < correctedTokens.length && RewriteGuard.isParticiple(correctedTokens[at + 1].key, lexicon);
      if (!afterSubject && !beforeParticiple) return true;
    }
    const allW = new Set<string>(); for (const s of wl) for (const x of s) allW.add(x);
    const allR = new Set<string>(); for (const s of rl) for (const x of s) allR.add(x);
    const unknown = w.filter((x) => !lexicon.knows(x));
    const first = [...inputTokens[piece.old.lo].text][0];
    const fixesANonWord = oneToOne && unknown.length === 1 && lexicon.knows(r[0]) && first !== undefined && !/\p{Lu}/u.test(first);
    const drops = w.some((word, k) => {
      if (RewriteGuard.isGrammarWord(word, lexicon) || !disjoint(wl[k], allR)) return false;
      return lexicon.knows(word) || !(fixesANonWord || r.some((x) => RewriteGuard.isRespelling(word, x)));
    });
    const brings = r.some((word, k) => {
      if (RewriteGuard.isGrammarWord(word, lexicon) || !disjoint(rl[k], allW)) return false;
      return !(fixesANonWord || unknown.some((u) => RewriteGuard.isRespelling(u, word)));
    });
    return drops || brings;
  },

  addsUnitAfterNumber(piece: Piece, inputTokens: Token[], correctedTokens: Token[], lexicon: Lexicon): boolean {
    const r = slice(correctedTokens, piece.new).map((t) => t.key);
    const p = piece.old.lo;
    if (!(isEmpty(piece.old) && r.length === 1 && ["an", "ans", "heure", "heures"].includes(r[0]) && p > 0 && RewriteGuard.isNumber(inputTokens[p - 1].key))) return false;
    if (!(p < inputTokens.length)) return true;
    const next = inputTokens[p].key;
    return isClosedClass(next) || lexicon.lookupNoun(next) === null;
  },

  addsMissingInfinitive(piece: Piece, inputTokens: Token[], correctedTokens: Token[], lexicon: Lexicon): boolean {
    const r = slice(correctedTokens, piece.new).map((t) => t.key);
    const p = piece.old.lo;
    if (!(isEmpty(piece.old) && r.length === 1 && lexicon.verb(r[0]) !== undefined && piece.new.lo > 0 && p < inputTokens.length)) return false;
    const after = inputTokens.slice(p).map((t) => t.key);
    if (after.some((x) => lexicon.verb(x) !== undefined)) return false;
    const verb = correctedTokens[piece.new.lo - 1].key;
    const isFinite = (inf: string) => lexicon.lemmas(verb).has(inf) && lexicon.tenses(verb, inf).size > 0;
    if (isFinite("aller") || isFinite("pouvoir")) return nounPhraseOpeners.has(after[0]) && !after.some((x) => placeWords.has(x));
    if (isFinite("falloir")) return isLowerChar(firstChar(inputTokens[p].text)) && !isClosedClass(after[0]) && lexicon.lookupNoun(after[0]) !== null;
    return false;
  },

  addsArticleBeforeNumber(piece: Piece, inputTokens: Token[], correctedTokens: Token[]): boolean {
    const w = slice(inputTokens, piece.old).map((t) => t.key), r = slice(correctedTokens, piece.new).map((t) => t.key);
    if (!(w.length === 1 && ["à", "de", "d'"].includes(w[0]))) return false;
    const addsThe = (r.length === 1 && ["au", "aux", "du", "des"].includes(r[0])) || (r.length === 2 && r[0] === w[0] && ["le", "la", "l'", "les"].includes(r[1]));
    const after = correctedTokens.slice(piece.new.hi).map((t) => t.key);
    const number = after[0];
    if (!addsThe || number === undefined || !RewriteGuard.isNumber(number)) return false;
    if (RewriteGuard.isOrdinal(number)) return false;
    if (after.length > 1 && streetWords.has(after[1])) return false;
    const word = after.slice(1).find((x) => !RewriteGuard.isNumber(x) && !["au", "à", "et", "ou"].includes(x));
    return !(word !== undefined && months.has(word));
  },

  isOrdinal(word: string): boolean {
    const chars = [...word];
    let n = 0;
    while (n < chars.length && isNumberChar(chars[n])) n++;
    if (n === 0) return word.endsWith("ième") || word.endsWith("ieme");
    const end = chars.slice(n);
    if (end.length > 1 && end[end.length - 1] === "s") end.pop();
    return ["e", "er", "re", "ère", "ème", "eme", "nd", "nde", "ᵉ", "ᵉʳ"].includes(end.join(""));
  },

  isNumber(word: string): boolean {
    if ([...word].some(isNumberChar)) return true;
    const first = word.split("-").filter((x) => x.length > 0)[0];
    return first !== undefined && numberWords.has(first);
  },

  rewritesEn(piece: Piece, inputTokens: Token[], correctedTokens: Token[]): boolean {
    const w = slice(inputTokens, piece.old).map((t) => t.key), r = slice(correctedTokens, piece.new).map((t) => t.key);
    if (!(arraysEqual(w, ["en"]) && r.length >= 2 && ["dans", "sur"].includes(r[0]) && r.slice(1).some((x) => articles.has(x)))) return false;
    const next = piece.old.hi < inputTokens.length ? inputTokens[piece.old.hi].key : "";
    return !articles.has(next) && !contractedArticles.has(next);
  },

  changesTense(piece: Piece, inputTokens: Token[], correctedTokens: Token[], corrected: string, lexicon: Lexicon): boolean {
    if (piece.old.hi - piece.old.lo !== 1 || piece.new.hi - piece.new.lo !== 1) return false;
    const w = inputTokens[piece.old.lo].key, r = correctedTokens[piece.new.lo].key;
    if (w === r) return false;
    const at = piece.new.lo;
    const rl = lexicon.lemmas(r);
    const common = [...lexicon.lemmas(w)].filter((x) => rl.has(x)).sort();
    for (const verb of common) {
      if (lexicon.verb(verb) === undefined) continue;
      const had = lexicon.tenses(w, verb), now = lexicon.tenses(r, verb);
      if (had.size === 0 || now.size === 0 || !disjoint(had, now)) continue;
      const fc = new Set<string>(["futur", "conditionnel"]);
      if ((w + "s" === r || r + "s" === w) && !disjoint(had, fc) && !disjoint(now, fc)) return false;
      const auxiliary = RewriteGuard.isAuxiliary(verb, at, correctedTokens, lexicon);
      return !RewriteGuard.tenseCalledFor(now, had, at, correctedTokens, corrected, inputTokens.map((t) => t.key), piece.old.lo, auxiliary, lexicon);
    }
    return false;
  },

  isAuxiliary(verb: string, at: number, tokens: Token[], lexicon: Lexicon): boolean {
    const ks = tokens.map((t) => t.key);
    if (!["être", "avoir"].includes(verb)) return false;
    const p = RewriteGuard.participleAfter(at, ks, lexicon);
    if (p === null) return false;
    if (verb !== "être") return true;
    if (at > 0 && ["me", "m'", "te", "t'", "se", "s'", "nous", "vous"].includes(ks[at - 1])) return true;
    const participleOf = lexicon.verbForParticiple(ks[p]);
    const aux = participleOf ? lexicon.auxiliaryOf(participleOf) : null;
    if (!participleOf || !aux) return true;
    return aux !== "avoir";
  },

  tenseCalledFor(now: Set<string>, had: Set<string>, at: number, tokens: Token[], text: string, learner: string[], learnerAt: number, auxiliary: boolean, lexicon: Lexicon): boolean {
    const ks = tokens.map((t) => t.key);
    const que = ks.slice(0, at).some((x) => x === "que" || x === "qu'");
    if (que && now.has("subjonctif") && !now.has("present")) return true;
    if (que && now.has("present") && !disjoint(had, new Set(["present", "subjonctif"]))) return true;
    if (ks.some((_, i) => RewriteGuard.isSi(i, ks))) {
      if ((now.has("conditionnel") && had.has("futur")) || (now.has("futur") && had.has("conditionnel"))) return true;
      if (now.has("conditionnel") && RewriteGuard.hasOtherVerb("imparfait", learner, learnerAt, lexicon)) return true;
    }
    const opener = RewriteGuard.clauseOpener(at, tokens, text);
    if (opener !== null && RewriteGuard.isSi(opener, ks) && (now.has("imparfait") || now.has("present"))) return true;
    if (opener !== null && RewriteGuard.opensTimeClause(opener, ks) && now.has("futur") && had.has("present")
      && RewriteGuard.hasOtherVerb("futur", learner, learnerAt, lexicon)) return true;
    if (!auxiliary && now.has("imparfait") && had.has("present") && !learner.some((x) => presentTimeWords.has(x))) {
      return RewriteGuard.hasOtherVerb("imparfait", learner, learnerAt, lexicon) || RewriteGuard.hasPastTimeWord(learner);
    }
    return false;
  },

  isSi(i: number, ks: string[]): boolean {
    if (ks[i] === "si") return true;
    if (!(ks[i] === "s'" && i + 1 < ks.length && ["il", "ils"].includes(ks[i + 1]))) return false;
    return !(i + 3 < ks.length && ["vous", "te"].includes(ks[i + 2]) && ["plaît", "plait"].includes(ks[i + 3]));
  },

  clauseOpener(index: number, tokens: Token[], text: string): number | null {
    const ks = tokens.map((t) => t.key);
    for (let j = index - 1; j >= 0; j--) {
      if (RewriteGuard.breaks(tokens[j], tokens[j + 1], text)) return null;
      if (clauseWords.has(ks[j]) || RewriteGuard.isSi(j, ks)) return j;
    }
    return null;
  },

  opensTimeClause(i: number, ks: string[]): boolean {
    if (["quand", "lorsque", "lorsqu'"].includes(ks[i])) return true;
    return ["que", "qu'"].includes(ks[i]) && i > 0 && ["dès", "aussitôt"].includes(ks[i - 1]);
  },

  hasOtherVerb(tense: string, words: string[], except: number, lexicon: Lexicon): boolean {
    return words.some((word, i) => {
      if (i === except) return false;
      if (i > 0 && det(words[i - 1]) !== undefined && lexicon.lookupNoun(word) !== null) return false;
      for (const l of lexicon.lemmas(word)) if (lexicon.tenses(word, l).has(tense as Tense)) return true;
      return false;
    });
  },

  hasPastTimeWord(words: string[]): boolean {
    return words.some((w, i) => {
      if (["hier", "avant-hier", "autrefois"].includes(w)) return true;
      if (["dernier", "dernière", "derniers", "dernières"].includes(w)) {
        return (i > 0 && timeWords.has(words[i - 1])) || (i + 1 < words.length && timeWords.has(words[i + 1]));
      }
      if (!(w === "il" && i + 3 < words.length && words[i + 1] === "y" && words[i + 2] === "a")) return false;
      let span: number | null = null;
      for (let k = i + 3; k <= Math.min(i + 4, words.length - 1); k++) if (spanWords.has(words[k])) { span = k; break; }
      if (span === null) return false;
      return !(span + 1 < words.length && ["que", "qu'"].includes(words[span + 1]));
    });
  },

  participleAfter(index: number, words: string[], lexicon: Lexicon): number | null {
    let j = index + 1;
    while (j < words.length && (adverbs.has(words[j]) || negationMarkers.has(words[j]))) j++;
    return j < words.length && RewriteGuard.isParticiple(words[j], lexicon) ? j : null;
  },

  isParticiple(word: string, lexicon: Lexicon): boolean {
    return !isClosedClass(word) && lexicon.isPastParticiple(word);
  },

  // Whether a part puts a possessive where the learner wrote an article, with no gender fix behind it,
  // whatever the number of words on either side: "un ami" → "mon ami", "du bureau" → "de mon bureau".
  addsPossessive(piece: Piece, inputTokens: Token[], correctedTokens: Token[], lexicon: Lexicon): boolean {
    const w = slice(inputTokens, piece.old).map((t) => t.key), r = slice(correctedTokens, piece.new).map((t) => t.key);
    if (w.length === 0 || disjoint(r, possessives) || !disjoint(w, possessives)) return false;
    if (disjoint(w, new Set([...articles, ...contractedArticles]))) return false;
    const following = prefix3(correctedTokens, piece.new.hi);
    return DiffExplainer.explain(w, r, following, lexicon) === null;
  },

  // Whether the word at i is an article right before a day or time of day, in the form that noun takes
  // ("le jeudi": every Thursday). Deleting it changes the meaning. Not for a doubled article ("le le
  // jeudi") or a weekday with "dernier"/"prochain".
  dropsTimeArticle(i: number, inputTokens: Token[]): boolean {
    if (i + 1 >= inputTokens.length) return false;
    const article = inputTokens[i].key, noun = inputTokens[i + 1].key;
    if (i > 0 && inputTokens[i - 1].key === article) return false;
    if (weekdays.has(noun) && i + 2 < inputTokens.length && ["dernier", "prochain"].includes(inputTokens[i + 2].key)) return false;
    const g = (n: string) => (Object.hasOwn(timeNouns, n) ? timeNouns[n] : undefined);
    switch (article) {
      case "le": return g(noun) === "m";
      case "la": return g(noun) === "f";
      case "l'": return g(noun) !== undefined && noun.length > 0 && "aeiouéèêh".includes([...noun][0]);
      case "les": return noun.endsWith("s") && g(noun.slice(0, -1)) !== undefined;
      default: return false;
    }
  },

  takesOutNegation(piece: Piece, inputTokens: Token[], correctedTokens: Token[], lexicon: Lexicon): boolean {
    if (piece.old.hi - piece.old.lo !== 1 || piece.new.hi - piece.new.lo !== 1) return false;
    const i = piece.old.lo;
    const w = inputTokens[i].key, r = correctedTokens[piece.new.lo].key;
    if (w === r || !negations.has(w)) return false;
    if (!disjoint(RewriteGuard.lemmaKeys(w, lexicon), RewriteGuard.lemmaKeys(r, lexicon))) return false;
    return inputTokens.slice(Math.max(0, i - 4), i).some((t) => negationMarkers.has(t.key));
  },

  dropsParticipleAccent(piece: Piece, inputTokens: Token[], correctedTokens: Token[], lexicon: Lexicon): boolean {
    if (piece.old.hi - piece.old.lo !== 1 || piece.new.hi - piece.new.lo !== 1) return false;
    const i = piece.old.lo;
    const w = inputTokens[i].key, r = correctedTokens[piece.new.lo].key;
    if (!(CheckPresentation.isAccentOnly(w, r) && !isClosedClass(w) && lexicon.isPastParticiple(w) && !lexicon.isPastParticiple(r) && lexicon.knows(r))) return false;
    let j = i - 1;
    while (j >= 0 && (adverbs.has(inputTokens[j].key) || negationMarkers.has(inputTokens[j].key))) j--;
    if (j < 0) return false;
    const before = inputTokens[j].key;
    return !isClosedClass(before) && RewriteGuard.isAuxiliaryForm(before, lexicon);
  },

  replacesStandardPreposition(piece: Piece, inputTokens: Token[], correctedTokens: Token[]): boolean {
    if (piece.old.hi - piece.old.lo !== 1 || piece.new.hi - piece.new.lo !== 1) return false;
    const i = piece.old.lo, j = piece.new.lo;
    if (!(inputTokens[i].key === "à" && correctedTokens[j].key === "en" && i + 1 < inputTokens.length && j + 1 < correctedTokens.length)) return false;
    const next = inputTokens[i + 1].key;
    return next === correctedTokens[j + 1].key && ridden.has(next);
  },

  breaksAgreement(piece: Piece, inputTokens: Token[], correctedTokens: Token[], corrected: string, lexicon: Lexicon): boolean {
    if (piece.old.hi - piece.old.lo !== 1 || piece.new.hi - piece.new.lo !== 1) return false;
    const w = inputTokens[piece.old.lo].key;
    const r = correctedTokens[piece.new.lo].key;
    if (w === r || disjoint(lexicon.lemmas(w), lexicon.lemmas(r))) return false;
    const had = lexicon.agreements(w), now = lexicon.agreements(r);
    if (had.size === 0 || now.size === 0) return false;
    const head = RewriteGuard.head(piece.new.lo, correctedTokens, corrected, lexicon);
    if (!head) return false;
    const k = agreementKey(head);
    return had.has(k) && !now.has(k);
  },

  head(index: number, tokens: Token[], text: string, lexicon: Lexicon): Agreement | null {
    if (index <= 0) return null;
    const joined = (a: number) => !RewriteGuard.breaks(tokens[a], tokens[a + 1], text);
    if (joined(index - 1)) {
      const np = RewriteGuard.nounPhrase(index - 1, tokens, text, lexicon);
      if (np) return np;
    }
    let j = index - 1;
    while (j >= 0 && joined(j) && adverbs.has(tokens[j].key)) j--;
    if (!(j >= 0 && joined(j) && !disjoint(lexicon.lemmas(tokens[j].key), linkingVerbs))) return null;
    let s = j - 1;
    while (s >= 0 && joined(s) && skippedBeforeVerb(tokens[s].key, lexicon)) s--;
    if (!(s >= 0 && joined(s))) return null;
    const pronoun = Object.hasOwn(subjectPronouns, tokens[s].key) ? subjectPronouns[tokens[s].key] : undefined;
    if (pronoun) return pronoun;
    if (!RewriteGuard.nounPhrase(s, tokens, text, lexicon)) return null;
    let start = s;
    while (start > 0 && joined(start - 1) && !clauseWords.has(tokens[start - 1].key)) start--;
    const found = new Map<string, Agreement>();
    for (let k = start; k <= s; k++) {
      const np = RewriteGuard.nounPhrase(k, tokens, text, lexicon);
      if (np) found.set(agreementKey(np), np);
    }
    return found.size === 1 ? [...found.values()][0] : null;
  },

  nounPhrase(k: number, tokens: Token[], text: string, lexicon: Lexicon): Agreement | null {
    if (!(k > 0) || RewriteGuard.isGrammarWord(tokens[k].key, lexicon)) return null;
    const noun = lexicon.lookupNoun(tokens[k].key);
    if (!noun) return null;
    let d = k - 1;
    if (det(tokens[d].key) === undefined && lexicon.agreements(tokens[d].key).size > 0 && d > 0 && !RewriteGuard.breaks(tokens[d], tokens[d + 1], text)) d -= 1;
    const dt = det(tokens[d].key);
    if (RewriteGuard.breaks(tokens[d], tokens[d + 1], text) || !dt) return null;
    let gender: string;
    if (noun.gender === "mf") {
      if (dt.gender === null) return null;
      gender = dt.gender;
    } else if (dt.gender === null) gender = noun.gender;
    else {
      if (noun.gender !== dt.gender) return null;
      gender = noun.gender;
    }
    return { gender, plural: dt.plural };
  },

  breaks(a: Token, b: Token, text: string): boolean {
    if (!(a.range.hi <= b.range.lo)) return true;
    return [...text.slice(a.range.hi, b.range.lo)].some((c) => ",;:.!?()«»\"".includes(c));
  },

  isGrammarWord(word: string, lexicon: Lexicon): boolean {
    return isClosedClass(word) || RewriteGuard.isAuxiliaryForm(word, lexicon);
  },

  isAuxiliaryForm(word: string, lexicon: Lexicon): boolean {
    const l = lexicon.lemmas(word);
    return l.has("être") || l.has("avoir");
  },

  lemmaKeys(word: string, lexicon: Lexicon): Set<string> {
    const s = new Set(lexicon.lemmas(word));
    s.add(word);
    return s;
  },

  isClipped(short: string, long: string, lexicon: Lexicon): boolean {
    const s = fold(short), l = fold(long);
    return charCount(s) >= 2 && charCount(l) >= charCount(s) + 2 && l.startsWith(s) && !RewriteGuard.isGrammarWord(short, lexicon) && !RewriteGuard.isGrammarWord(long, lexicon);
  },

  isRespelling(a: string, b: string): boolean {
    const x = [...fold(a)], y = [...fold(b)];
    if (arraysEqual(x, y)) return true;
    if (x.length === 0 || y.length === 0) return false;
    let row = Array.from({ length: y.length + 1 }, (_, k) => k);
    for (let i = 1; i <= x.length; i++) {
      const next = [i, ...new Array(y.length).fill(0)];
      for (let j = 1; j <= y.length; j++) next[j] = Math.min(row[j] + 1, next[j - 1] + 1, row[j - 1] + (x[i - 1] === y[j - 1] ? 0 : 1));
      row = next;
    }
    const distance = row[y.length];
    return distance <= 2 && distance < Math.min(x.length, y.length);
  },
};

function skippedBeforeVerb(word: string, lexicon: Lexicon): boolean {
  return ["ne", "n'"].includes(word) || adverbs.has(word) || (RewriteGuard.isAuxiliaryForm(word, lexicon) && !isClosedClass(word));
}

// DiffExplainer

export const DiffExplainer = {
  masculine: new Set(["le", "un", "mon", "ton", "son", "ce", "cet", "du", "au"]),
  feminine: new Set(["la", "une", "ma", "ta", "sa", "cette"]),
  avoirForms: new Set(["ai", "as", "a", "avons", "avez", "ont"]),
  etreForms: new Set(["suis", "es", "est", "sommes", "êtes", "sont"]),

  explain(wrong: string[], right: string[], following: string[], lexicon: Lexicon): string | null {
    const w = new Set(wrong), r = new Set(right);
    const gendered = new Set([...DiffExplainer.masculine, ...DiffExplainer.feminine]);
    if (!disjoint(w, gendered) || !disjoint(r, gendered)) {
      const noun = DiffExplainer.firstNoun(following, lexicon);
      if (noun) {
        const usesRightGender = noun.gender === "m" ? !disjoint(r, DiffExplainer.masculine) : !disjoint(r, DiffExplainer.feminine);
        const hadOtherGender = wrong.length === 0 || (noun.gender === "m" ? !disjoint(w, DiffExplainer.feminine) : !disjoint(w, DiffExplainer.masculine));
        if (usesRightGender && hadOtherGender) return `${noun.lemma} is ${noun.gender === "m" ? "masculine" : "feminine"}`;
      }
    }
    const toEtre = !disjoint(w, DiffExplainer.avoirForms) && !disjoint(r, DiffExplainer.etreForms);
    const toAvoir = !disjoint(w, DiffExplainer.etreForms) && !disjoint(r, DiffExplainer.avoirForms);
    if (toEtre || toAvoir) {
      const words = [...right, ...following];
      const target = toEtre ? DiffExplainer.etreForms : DiffExplainer.avoirForms;
      for (let k = 0; k < right.length; k++) {
        if (!target.has(right[k])) continue;
        const p = RewriteGuard.participleAfter(k, words, lexicon);
        if (p === null) continue;
        const verb = lexicon.verbForParticiple(words[p]);
        const aux = verb ? lexicon.auxiliaryOf(verb) : null;
        if (!verb || !aux) continue;
        if ((toEtre && aux === "être") || (toAvoir && aux === "avoir")) return `${verb} takes ${aux} in the passé composé`;
      }
    }
    return null;
  },

  firstNoun(words: string[], lexicon: Lexicon): NounFact | null {
    for (let i = 0; i < words.length; i++) {
      const word = words[i];
      const noun = lexicon.lookupNoun(word);
      if (!noun) continue;
      if (lexicon.isModifier(word)) {
        const next = i + 1 < words.length ? words[i + 1] : null;
        if (next !== null && (lexicon.lookupNoun(next) !== null || lexicon.adjectiveForms(next) !== null) && (!DiffExplainer.isVerbForm(next, lexicon) || DiffExplainer.agrees(word, next, lexicon))) continue;
        return null;
      }
      if (noun.gender !== "mf") return noun;
      if (lexicon.adjectiveForms(word) === null) return null;
    }
    return null;
  },

  isVerbForm(word: string, lexicon: Lexicon): boolean {
    for (const l of lexicon.lemmas(word)) if (lexicon.verb(l)) return true;
    return false;
  },

  agrees(modifier: string, word: string, lexicon: Lexicon): boolean {
    const noun = lexicon.lookupNoun(word);
    if (!noun || RewriteGuard.isAuxiliaryForm(word, lexicon)) return false;
    const singular = formKey(word) === formKey(noun.lemma);
    const plural = !singular || (noun.plural !== null && formKey(noun.plural) === formKey(noun.lemma));
    return lexicon.agreementsList(modifier).some((a) => (noun.gender === "mf" || a.gender === noun.gender) && (a.plural ? plural : singular));
  },
};

// ChangeRefutation

export const ChangeRefutation = {
  refutes(kind: string, word: string, dictionary: string, wrong: string[], right: string[], following: string[], lexicon: Lexicon): boolean {
    void kind;
    const hunks = WordDiff.hunks(wrong, right).filter((h) => !isEmpty(h.old) && !isEmpty(h.new));
    const gender = FactVerifier.statedGender(dictionary);
    if (gender) {
      const noun = lexicon.lookupNoun(word);
      if (!noun || noun.gender !== gender) return false;
      const [fits, other] = gender === "m" ? [DiffExplainer.masculine, DiffExplainer.feminine] : [DiffExplainer.feminine, DiffExplainer.masculine];
      return hunks.some((h) => {
        const after = [...right.slice(h.new.hi), ...following];
        if (DiffExplainer.firstNoun(after, lexicon)?.lemma !== noun.lemma) return false;
        return !disjoint(slice(wrong, h.old), fits) && !disjoint(slice(right, h.new), other);
      });
    }
    const aux = FactVerifier.statedAuxiliary(dictionary);
    const verb = aux ? FactVerifier.resolveVerb(word, lexicon) : null;
    if (aux && verb) {
      const base = stripReflexive(verb).verb;
      const [fits, other] = aux === "être" ? [DiffExplainer.etreForms, DiffExplainer.avoirForms] : [DiffExplainer.avoirForms, DiffExplainer.etreForms];
      return hunks.some((h) => {
        if (disjoint(slice(wrong, h.old), fits) || disjoint(slice(right, h.new), other)) return false;
        const near = [...right.slice(h.new.lo), ...following, ...wrong.slice(h.old.hi)];
        return near.some((x) => {
          const v = lexicon.verbForParticiple(x);
          return v !== null && stripReflexive(v).verb === base;
        });
      });
    }
    return false;
  },

  subject(word: string, gender: boolean, lexicon: Lexicon): string {
    if (gender) {
      const noun = lexicon.lookupNoun(word);
      if (noun) return noun.lemma;
    }
    if (!gender) {
      const verb = FactVerifier.resolveVerb(word, lexicon);
      if (verb) return stripReflexive(verb).verb;
    }
    return normalize(word);
  },
};

// CheckPresentation

interface ListedFact { line: FactLine; noun: string | null }
interface Listed { span: string; correction: string; explanation: string; facts: ListedFact[]; range: Range | null; consistent: boolean }
interface Built { cards: { position: number; card: Card }[]; marks: { range: Range; right: string }[]; unbacked: Hunk[] }
interface TurnedDown { words: string; rejected: string; fact: FactLine; at: number; range: Range | null }
type Edit = { range: Range; with: string };

const gendered = new Set([...DiffExplainer.masculine, ...DiffExplainer.feminine]);

export class CheckPresentation {
  readonly runs: Run[];
  readonly cards: Card[];
  readonly upheld: Upheld[];
  readonly corrected: string;
  readonly chip: Chip;
  get isClean(): boolean { return this.cards.length === 0; }

  constructor(input: string, checked: CheckResult, report: CheckReport, lexicon: Lexicon) {
    const inputTokens = Tokenizer.tokens(input);
    const turnedDown = CheckPresentation.turnedDown(input, inputTokens, checked, report, lexicon);
    // A phrase the model only moved goes back to where the learner put it.
    const ordered = CheckPresentation.keepingWordOrder(input, inputTokens, turnedDown.corrected, lexicon);
    const known = CheckPresentation.keepingKnownWords(input, inputTokens, ordered, lexicon);
    const meaning = CheckPresentation.keepingLearnersMeaning(input, inputTokens, known, lexicon);
    // A change that leaves "ma", "ta" or "sa" before a vowel or an h goes back.
    const possessiveFixed = CheckPresentation.keepingVowelPossessives(input, inputTokens, meaning);
    // A colour or nationality the model put after its noun stays there.
    let repaired = CheckPresentation.keepingAdjectiveAfterNoun(input, inputTokens, turnedDown.corrected, possessiveFixed, lexicon);
    let built = CheckPresentation.build(input, inputTokens, repaired, checked, report, turnedDown.mistakes, lexicon);
    // An article change backed only by a gender fact about another noun goes back; repeat until none is left.
    let rounds = 0;
    while (built.unbacked.length > 0 && rounds < 8) {
      const restored = CheckPresentation.restoring(built.unbacked, input, inputTokens, repaired);
      if (restored === repaired) break;
      repaired = restored;
      built = CheckPresentation.build(input, inputTokens, repaired, checked, report, turnedDown.mistakes, lexicon);
      rounds++;
    }
    const cards = built.cards;
    const marks = built.marks;

    const kept = turnedDown.items.map((x) => x.range).filter((k): k is Range => k !== null && !marks.some((m) => overlaps(m.range, k)));
    const allMarks: { range: Range; right: string | null }[] = [...marks.map((m) => ({ range: m.range, right: m.right as string | null })), ...kept.map((k) => ({ range: k, right: null }))];

    const runs: Run[] = [];
    let cursor = 0;
    for (const edit of [...allMarks].sort((a, b) => a.range.lo - b.range.lo)) {
      if (edit.range.lo < cursor) continue;
      if (cursor < edit.range.lo) runs.push({ kind: "text", text: input.slice(cursor, edit.range.lo) });
      const wrong = input.slice(edit.range.lo, edit.range.hi);
      if (edit.right === null) {
        runs.push({ kind: "kept", text: wrong });
        cursor = edit.range.hi;
        continue;
      }
      const right = edit.right;
      const elided = isApostrophe(lastChar(wrong));
      const rightElided = isApostrophe(lastChar(right));
      const needsSpace = elided && !rightElided && edit.range.hi < input.length && !isWhitespace(codePointAt(input, edit.range.hi)[0]);
      if (wrong.length === 0) {
        const at = edit.range.lo;
        const before = at > 0 ? charBefore(input, at)[0] : undefined;
        const afterWord = before !== undefined && (isLetterChar(before) || isNumberChar(before));
        const here = at < input.length ? codePointAt(input, at)[0] : undefined;
        const beforeWord = here !== undefined && (isLetterChar(here) || isNumberChar(here));
        runs.push({ kind: "change", wrong: "", right: (afterWord ? " " : "") + right + (beforeWord && !rightElided ? " " : "") });
      } else {
        runs.push({ kind: "change", wrong, right: needsSpace ? right + " " : right });
      }
      cursor = edit.range.hi;
    }
    if (cursor < input.length) runs.push({ kind: "text", text: input.slice(cursor) });

    this.runs = runs;
    this.cards = cards
      .map((c, offset) => ({ ...c, offset }))
      .sort((a, b) => a.position - b.position || a.offset - b.offset)
      .map((item, n) => ({ ...item.card, id: n }));
    this.corrected = repaired;
    this.upheld = [...turnedDown.items]
      .sort((a, b) => (a.at ?? 0) - (b.at ?? 0))
      .map((item, n) => ({ id: n, words: item.words, rejected: item.rejected, fact: item.fact, at: item.at }));
    const shown = this.cards.flatMap((c) => c.facts);
    if (shown.some((f) => isCorrection(f.status))) this.chip = "corrected_by_dictionary";
    else if (shown.some((f) => f.status.kind === "checked" || f.status.kind === "fromDictionary") || report.confirmed > 0 || this.upheld.length > 0) this.chip = "checked";
    else this.chip = "unchecked";
  }

  static listedMistakes(input: string, repaired: string, checked: CheckResult, report: CheckReport, excluded: Set<number>, lexicon: Lexicon): Listed[] {
    const listed: Listed[] = [];
    checked.mistakes.forEach((mistake, i) => {
      if (excluded.has(i)) return;
      if (arraysEqual(keys(mistake.span), keys(mistake.correction))) return;
      const range = Tokenizer.find(mistake.span, input);
      if (range) {
        const already = Tokenizer.find(mistake.correction, input);
        if (already && overlaps(already, range)) return;
      }
      const correctionWords = new Set(keys(mistake.correction));
      const spanWords = new Set(keys(mistake.span));
      let facts: ListedFact[] = [];
      checked.mistakes[i].facts.forEach((fact, j) => {
        const k = normalize(fact.kind);
        const last = Tokenizer.tokens(fact.value).at(-1)?.key;
        if ((k === "form" || k === "agreement") && last !== undefined && spanWords.has(last) && !correctionWords.has(last)) return;
        const line = CheckPresentation.factLine(fact, report.status(i, j));
        facts.push({ line, noun: CheckPresentation.genderNoun(fact.kind, fact.word, fact.value, lexicon) });
      });
      for (const record of report.records) {
        if (record.mistake !== i || record.source !== "explanation" || record.status !== "corrected") continue;
        const value = record.dictionary ?? record.stated;
        const line: FactLine = {
          text: CheckPresentation.claim(record.kind, record.word, value),
          status: { kind: "corrected", modelSaid: CheckPresentation.valueWord(record.kind, record.stated) },
          fact: { kind: record.kind, word: record.word, value, tense: "", person: 0 },
        };
        if (!facts.some((f) => f.line.text === line.text)) facts.push({ line, noun: CheckPresentation.genderNoun(record.kind, record.word, value, lexicon) });
      }
      facts = facts.filter((f) => f.line.status.kind === "checked" || isCorrection(f.line.status));
      const consistent = Tokenizer.find(mistake.correction, repaired) !== null;
      listed.push({ span: mistake.span, correction: mistake.correction, explanation: mistake.explanation, facts, range, consistent });
    });
    return listed;
  }

  /** The noun a gender claim is about, as the dictionary's singular; null for a claim not about a gender. */
  static genderNoun(kind: string, word: string, value: string, lexicon: Lexicon): string | null {
    if (normalize(kind) !== "gender" && FactVerifier.statedGender(value) === null) return null;
    return lexicon.lookupNoun(word)?.lemma ?? normalize(word);
  }

  /** The noun a change's article goes with: the first noun after the last gendered word it writes, or after the change. */
  static governedNoun(right: string[], following: string[], lexicon: Lexicon): string | null {
    let last = -1;
    right.forEach((x, i) => { if (gendered.has(x)) last = i; });
    const after = last >= 0 ? right.slice(last + 1) : [];
    return DiffExplainer.firstNoun([...after, ...following], lexicon)?.lemma ?? null;
  }

  static build(input: string, inputTokens: Token[], repaired: string, checked: CheckResult, report: CheckReport, excluded: Set<number>, lexicon: Lexicon): Built {
    const listed = CheckPresentation.listedMistakes(input, repaired, checked, report, excluded, lexicon);
    const correctedTokens = Tokenizer.tokens(repaired);
    const hunks = CheckPresentation.joiningAdjectiveSwaps(WordDiff.hunks(inputTokens.map((t) => t.key), correctedTokens.map((t) => t.key)),
      inputTokens.map((t) => t.key), correctedTokens.map((t) => t.key));
    const built: Built = { cards: [], marks: [], unbacked: [] };
    const used = new Set<number>();
    for (const hunk of hunks) {
      const wrongTokens = slice(inputTokens, hunk.old);
      const rightTokens = slice(correctedTokens, hunk.new);
      const wrong = Tokenizer.text(wrongTokens, input);
      const right = Tokenizer.text(rightTokens, repaired);
      let range: Range;
      if (wrongTokens.length > 0) range = rng(wrongTokens[0].range.lo, wrongTokens[wrongTokens.length - 1].range.hi);
      else {
        // Words added at the end go after the last word, before the final punctuation.
        const at = hunk.old.lo < inputTokens.length ? inputTokens[hunk.old.lo].range.lo : (inputTokens.at(-1)?.range.hi ?? input.length);
        range = rng(at, at);
      }
      const touching = listed.map((_, k) => k).filter((k) => {
        const r = listed[k].range;
        if (used.has(k) || !r) return false;
        return overlaps(r, range) || (isEmpty(range) && (contains(r, range.lo) || r.hi === range.lo));
      });
      const wrongKeys = wrongTokens.map((t) => t.key), rightKeys = rightTokens.map((t) => t.key);
      const context = prefix3(correctedTokens, hunk.new.hi);
      const swap = CheckPresentation.isAdjectiveSwap(wrongKeys, rightKeys);
      const explained = (): string | null => {
        if (swap && wrongKeys.length === 3) return DiffExplainer.explain([wrongKeys[0]], [rightKeys[0]], [...rightKeys.slice(1), ...context], lexicon);
        return DiffExplainer.explain(wrongKeys, rightKeys, context, lexicon);
      };
      if (touching.length === 0) {
        const fact = explained();
        built.marks.push({ range, right });
        built.cards.push({ position: range.lo, card: { id: 0, wrong, right, explanation: null, facts: fact !== null ? [{ text: fact, status: { kind: "fromDictionary" } }] : [], source: "diff", at: hunk.old.lo, mark: { range, right } } });
        continue;
      }
      for (const k of touching) used.add(k);
      const mistakes = touching.map((k) => listed[k]);
      let listedFacts = mistakes.flatMap((m) => m.facts);
      let namedAnotherNoun = false;
      if (!disjoint([...wrongKeys, ...rightKeys], gendered)) {
        const governed = CheckPresentation.governedNoun(rightKeys, context, lexicon);
        if (governed !== null) {
          const before = listedFacts.length;
          listedFacts = listedFacts.filter((f) => !(f.noun !== null && f.noun !== governed));
          namedAnotherNoun = listedFacts.length < before;
        }
      }
      const facts: FactLine[] = [];
      for (const f of listedFacts.map((x) => x.line)) if (!facts.some((x) => x.text.toLowerCase() === f.text.toLowerCase())) facts.push(f);
      if (facts.length === 0) {
        const fact = explained();
        if (fact !== null) facts.push({ text: fact, status: { kind: "fromDictionary" } });
      }
      if (namedAnotherNoun && facts.length === 0 && [...wrongKeys, ...rightKeys].every((x) => isClosedClass(x))) {
        built.unbacked.push(hunk);
        continue;
      }
      const quotable = mistakes.filter((m) => {
        if (!CheckPresentation.writes(m.span, hunk.old, inputTokens)) return false;
        if (swap) {
          const st = CheckPresentation.start(m.span, inputTokens, hunk.old);
          if (!(st <= hunk.old.lo && st + Tokenizer.tokens(m.span).length >= hunk.old.hi)) return false;
        }
        if (Tokenizer.tokens(m.correction).length === 0) return isEmpty(hunk.new) && arraysEqual(keys(m.span), wrongKeys);
        return m.consistent && CheckPresentation.writes(m.correction, hunk.new, correctedTokens);
      });
      let quote: Listed | undefined;
      for (const m of quotable) if (!quote || charCount(m.span) < charCount(quote.span)) quote = m;
      const explanation = quotable.map((m) => m.explanation).find((e) => e.replace(/[\p{Zs}\t]/gu, "").length > 0) ?? null;
      built.marks.push({ range, right });
      const at = quote ? CheckPresentation.start(quote.span, inputTokens, hunk.old) : hunk.old.lo;
      built.cards.push({ position: range.lo, card: { id: 0, wrong: quote?.span ?? wrong, right: quote?.correction ?? right, explanation, facts, source: "model", at, mark: { range, right } } });
    }
    return built;
  }

  /** Whether `phrase` is written in `tokens` at the change `change` covers. */
  static writes(phrase: string, change: Range, tokens: Token[]): boolean {
    const needle = keys(phrase);
    if (needle.length === 0) return false;
    const s = CheckPresentation.start(phrase, tokens, change);
    if (!(s >= 0 && s + needle.length <= tokens.length && arraysEqual(tokens.slice(s, s + needle.length).map((t) => t.key), needle))) return false;
    const r = rng(s, s + needle.length);
    return isEmpty(change) ? contains(r, change.lo) || r.hi === change.lo : overlaps(r, change);
  }

  /** `corrected` with the learner's own words back in place of each of `hunks`. */
  static restoring(hunks: Hunk[], input: string, inputTokens: Token[], corrected: string): string {
    const correctedTokens = Tokenizer.tokens(corrected);
    const edits: Edit[] = [];
    for (const h of hunks) {
      const text = Tokenizer.text(slice(inputTokens, h.old), input);
      if (!isEmpty(h.new) && text.length > 0) {
        edits.push({ range: rng(correctedTokens[h.new.lo].range.lo, correctedTokens[h.new.hi - 1].range.hi), with: text });
      } else if (!isEmpty(h.new)) {
        edits.push({ range: CheckPresentation.removal(h.new, correctedTokens, corrected), with: "" });
      } else if (text.length > 0) {
        const elided = text.endsWith("'") || text.endsWith("’");
        if (h.new.lo < correctedTokens.length) {
          const at = correctedTokens[h.new.lo].range.lo;
          edits.push({ range: rng(at, at), with: elided ? text : text + " " });
        } else if (correctedTokens.length > 0) {
          const at = correctedTokens[correctedTokens.length - 1].range.hi;
          edits.push({ range: rng(at, at), with: " " + text });
        } else {
          return input;
        }
      }
    }
    return CheckPresentation.replacing(edits, corrected);
  }

  /** The corrected sentence with the learner's word order back wherever the model only moved a phrase. */
  static keepingWordOrder(input: string, inputTokens: Token[], corrected: string, lexicon: Lexicon): string {
    const correctedTokens = Tokenizer.tokens(corrected);
    const hunks = WordDiff.hunks(inputTokens.map((t) => t.key), correctedTokens.map((t) => t.key));
    const edits: Edit[] = [];
    const touched = new Set<number>();
    for (let a = 0; a < hunks.length; a++) {
      if (isEmpty(hunks[a].old) || touched.has(a)) continue;
      const taken = slice(inputTokens, hunks[a].old).map((t) => t.key);
      for (let b = 0; b < hunks.length; b++) {
        if (b === a || isEmpty(hunks[b].new) || touched.has(b)) continue;
        const put = slice(correctedTokens, hunks[b].new).map((t) => t.key);
        const run = CheckPresentation.longestCommonRun(taken, put);
        if (run.length === 0 || !(arraysEqual(run, taken) || arraysEqual(run, put))) continue;
        if (!run.some((x) => !RewriteGuard.isGrammarWord(x, lexicon))) continue;
        const from = CheckPresentation.firstIndex(run, taken), to = CheckPresentation.firstIndex(run, put);
        if (from === null || to === null) continue;
        // A colour or nationality the model moved from before its noun to right after it is word order, not style.
        if (CheckPresentation.movesAdjectiveAfterItsNoun(run, hunks[a].old.lo + from, inputTokens, hunks[b].new.lo + to, correctedTokens, lexicon)) {
          touched.add(a); touched.add(b);
          break;
        }
        const copy = rng(hunks[b].new.lo + to, hunks[b].new.lo + to + run.length);
        edits.push({ range: CheckPresentation.removal(copy, correctedTokens, corrected), with: "" });
        const h = hunks[a];
        const words = Tokenizer.text(inputTokens.slice(h.old.lo + from, h.old.lo + from + run.length), input);
        if (!isEmpty(h.new)) {
          const first = correctedTokens[h.new.lo], last = correctedTokens[h.new.hi - 1];
          if (from === 0) edits.push({ range: rng(first.range.lo, first.range.lo), with: words + " " });
          else if (from + run.length === taken.length) edits.push({ range: rng(last.range.hi, last.range.hi), with: " " + words });
          else edits.push({ range: rng(first.range.lo, last.range.hi), with: Tokenizer.text(slice(inputTokens, h.old), input) });
        } else if (h.new.lo < correctedTokens.length) {
          const at = correctedTokens[h.new.lo].range.lo;
          edits.push({ range: rng(at, at), with: words + " " });
        } else if (correctedTokens.length > 0) {
          const at = correctedTokens[correctedTokens.length - 1].range.hi;
          edits.push({ range: rng(at, at), with: " " + words });
        }
        touched.add(a); touched.add(b);
        break;
      }
    }
    return CheckPresentation.replacing(edits, corrected);
  }

  static firstIndex(run: string[], words: string[]): number | null {
    if (run.length === 0 || words.length < run.length) return null;
    for (let i = 0; i <= words.length - run.length; i++) if (arraysEqual(words.slice(i, i + run.length), run)) return i;
    return null;
  }

  /** The text range that removes a run of tokens with the space before it (after it at the start). */
  static removal(run: Range, tokens: Token[], text: string): Range {
    let lower = tokens[run.lo].range.lo, upper = tokens[run.hi - 1].range.hi;
    while (lower > 0 && text[lower - 1] === " ") lower--;
    if (lower === 0) while (upper < text.length && text[upper] === " ") upper++;
    return rng(lower, upper);
  }

  static longestCommonRun(a: string[], b: string[]): string[] {
    let bestEnd = 0, bestLen = 0;
    let row = new Array(b.length + 1).fill(0);
    for (let i = 0; i < a.length; i++) {
      const next = new Array(b.length + 1).fill(0);
      for (let j = 0; j < b.length; j++) {
        if (a[i] !== b[j]) continue;
        next[j + 1] = row[j] + 1;
        if (next[j + 1] > bestLen) { bestEnd = i + 1; bestLen = next[j + 1]; }
      }
      row = next;
    }
    return a.slice(bestEnd - bestLen, bestEnd);
  }

  static occurrences(run: string[], words: string[]): number {
    if (run.length === 0 || words.length < run.length) return 0;
    let n = 0;
    for (let i = 0; i <= words.length - run.length; i++) if (arraysEqual(words.slice(i, i + run.length), run)) n++;
    return n;
  }

  static turnedDown(input: string, inputTokens: Token[], checked: CheckResult, report: CheckReport, lexicon: Lexicon): { corrected: string; mistakes: Set<number>; items: TurnedDown[] } {
    const corrected = checked.corrected;
    const correctedTokens = Tokenizer.tokens(corrected);
    const hunks = WordDiff.hunks(inputTokens.map((t) => t.key), correctedTokens.map((t) => t.key)).filter((h) => !isEmpty(h.old) && !isEmpty(h.new));
    const edits: Edit[] = [];
    const reverted = new Set<number>();
    const mistakes = new Set<number>();
    const items: TurnedDown[] = [];
    checked.mistakes.forEach((mistake, i) => {
      const wrong = keys(mistake.span);
      const right = keys(mistake.correction);
      const spanRange = Tokenizer.find(mistake.span, input);
      if (wrong.length === 0 || arraysEqual(wrong, right) || !spanRange) return;
      let following: string[];
      const r = Tokenizer.find(mistake.correction, corrected);
      if (r) following = Tokenizer.tokens(corrected.slice(r.hi)).slice(0, 3).map((t) => t.key);
      else following = Tokenizer.tokens(input.slice(spanRange.hi)).slice(0, 3).map((t) => t.key);
      const record = report.records.find((rec) => rec.mistake === i && rec.status === "corrected" && rec.dictionary !== null
        && ChangeRefutation.refutes(rec.kind, rec.word, rec.dictionary, wrong, right, following, lexicon));
      if (!record) return;
      const dictionary = record.dictionary!;
      const added = new Set(right.filter((x) => !wrong.includes(x)));
      const made = hunks.map((_, k) => k).filter((k) => {
        const h = hunks[k];
        const old = rng(inputTokens[h.old.lo].range.lo, inputTokens[h.old.hi - 1].range.hi);
        return overlaps(old, spanRange) && !disjoint(slice(correctedTokens, h.new).map((t) => t.key), added);
      });
      const refuted = made.filter((k) => {
        const h = hunks[k];
        const after = prefix3(correctedTokens, h.new.hi);
        return ChangeRefutation.refutes(record.kind, record.word, dictionary, slice(inputTokens, h.old).map((t) => t.key), slice(correctedTokens, h.new).map((t) => t.key), after, lexicon);
      });
      const reverting = refuted.length === 0 ? made : refuted;
      if (reverting.length === 0) return;
      const first = reverting[0];
      mistakes.add(i);
      for (const k of reverting) {
        if (reverted.has(k)) continue;
        reverted.add(k);
        const h = hunks[k];
        edits.push({ range: rng(correctedTokens[h.new.lo].range.lo, correctedTokens[h.new.hi - 1].range.hi), with: Tokenizer.text(slice(inputTokens, h.old), input) });
      }
      const h = hunks[first];
      let oldEnd = h.old.hi, newEnd = h.new.hi;
      while (oldEnd < inputTokens.length && newEnd < correctedTokens.length && inputTokens[oldEnd].key === correctedTokens[newEnd].key && contains(spanRange, inputTokens[oldEnd].range.lo)) {
        oldEnd++;
        newEnd++;
      }
      const words = Tokenizer.text(inputTokens.slice(h.old.lo, oldEnd), input);
      const rejected = Tokenizer.text(correctedTokens.slice(h.new.lo, newEnd), corrected);
      const isGender = FactVerifier.statedGender(dictionary) !== null;
      const fact: FactLine = {
        text: CheckPresentation.claim(record.kind, ChangeRefutation.subject(record.word, isGender, lexicon), dictionary),
        status: { kind: "corrected", modelSaid: CheckPresentation.valueWord(record.kind, record.stated) },
      };
      const range = rng(inputTokens[h.old.lo].range.lo, inputTokens[oldEnd - 1].range.hi);
      items.push({ words, rejected, fact, at: h.old.lo, range });
    });
    return { corrected: CheckPresentation.replacing(edits, corrected), mistakes, items };
  }

  static start(phrase: string, tokens: Token[], change: Range): number {
    const needle = keys(phrase);
    if (needle.length === 0 || tokens.length < needle.length) return change.lo;
    const starts: number[] = [];
    for (let s = 0; s <= tokens.length - needle.length; s++) if (arraysEqual(tokens.slice(s, s + needle.length).map((t) => t.key), needle)) starts.push(s);
    const touches = (s: number) => {
      const r = rng(s, s + needle.length);
      return isEmpty(change) ? contains(r, change.lo) || r.hi === change.lo : overlaps(r, change);
    };
    return starts.find(touches) ?? change.lo;
  }

  static keepingKnownWords(input: string, inputTokens: Token[], corrected: string, lexicon: Lexicon): string {
    const correctedTokens = Tokenizer.tokens(corrected);
    const edits: Edit[] = [];
    const respells = (w: Token, r: Token) => !lexicon.knows(w.key) && CheckPresentation.isSameUnlistedWord(w.key, r.key);
    for (const hunk of WordDiff.hunks(inputTokens.map((t) => t.key), correctedTokens.map((t) => t.key))) {
      if (isEmpty(hunk.old) || isEmpty(hunk.new)) continue;
      const wrong = slice(inputTokens, hunk.old);
      const right = slice(correctedTokens, hunk.new);
      if (wrong.length === right.length) {
        wrong.forEach((w, k) => {
          const r = right[k];
          if (w.key !== r.key && !lexicon.knows(r.key) && !respells(w, r)) edits.push({ range: r.range, with: w.text });
        });
      } else if (right.some((r) => !lexicon.knows(r.key) && !wrong.some((w) => w.key === r.key || respells(w, r)))) {
        edits.push({ range: rng(right[0].range.lo, right[right.length - 1].range.hi), with: Tokenizer.text(wrong, input) });
      }
    }
    return CheckPresentation.replacing(edits, corrected);
  }

  static isSameUnlistedWord(learner: string, model: string): boolean {
    if (CheckPresentation.isAccentOnly(learner, model)) {
      const a = [...learner], b = [...model];
      const n = Math.min(a.length, b.length);
      for (let i = 0; i < n; i++) if (!(a[i] === b[i] || a[i] === fold(b[i]))) return false;
      return true;
    }
    const accents = (x: string) => [...x].filter((c) => c !== fold(c)).length;
    if (accents(model) < accents(learner)) return false;
    if (CheckPresentation.stem(learner) === CheckPresentation.stem(model)) return true;
    return learner.endsWith("ment") && model.endsWith("ment") && RewriteGuard.isRespelling(learner, model);
  }

  static stem(word: string): string {
    let w = [...word];
    const ends = (e: string) => w.join("").endsWith(e);
    if (ends("amment")) w = [...w.slice(0, -6), ..."ant"];
    else if (ends("emment")) w = [...w.slice(0, -6), ..."ent"];
    else if (ends("ment") && w.length > 6) w = w.slice(0, -4);
    for (const ending of ["ées", "ent", "ons", "ez", "es", "ée", "és", "er", "e", "s", "é"]) {
      const el = [...ending].length;
      if (ends(ending) && w.length - el >= 3) return w.slice(0, -el).join("");
    }
    return w.join("");
  }

  static isAccentOnly(a: string, b: string): boolean {
    return a !== b && fold(a) === fold(b);
  }

  static keepingLearnersMeaning(input: string, inputTokens: Token[], corrected: string, lexicon: Lexicon): string {
    const correctedTokens = Tokenizer.tokens(corrected);
    const edits: Edit[] = [];
    for (const hunk of WordDiff.hunks(inputTokens.map((t) => t.key), correctedTokens.map((t) => t.key))) {
      const pieces = RewriteGuard.pieces(hunk.old, hunk.new, inputTokens, correctedTokens, lexicon);
      const meaning = pieces.map((p) => RewriteGuard.changesMeaning(p, inputTokens, correctedTokens, corrected, lexicon) || RewriteGuard.replacesStandardPreposition(p, inputTokens, correctedTokens));
      // A word only added after the other changes goes on its own; one added before another change makes the stretch mixed.
      const mixed = pieces.some((_, k) => meaning[k] && (!isEmpty(pieces[k].old) || pieces.slice(k + 1).some((x) => !isEmpty(x.old))));
      const keep = pieces.map((piece, k) => {
        if (meaning[k]) return false;
        if (mixed) {
          const following = prefix3(correctedTokens, piece.new.hi);
          const fact = DiffExplainer.explain(slice(inputTokens, piece.old).map((t) => t.key), slice(correctedTokens, piece.new).map((t) => t.key), following, lexicon);
          const wordForWord = hunk.old.hi - hunk.old.lo === hunk.new.hi - hunk.new.lo;
          const agreementOnly = piece.old.hi - piece.old.lo === 1 && piece.new.hi - piece.new.lo === 1
            && !disjoint(lexicon.lemmas(inputTokens[piece.old.lo].key), lexicon.lemmas(correctedTokens[piece.new.lo].key))
            && lexicon.agreements(inputTokens[piece.old.lo].key).size > 0
            && lexicon.agreements(correctedTokens[piece.new.lo].key).size > 0;
          if (fact === null && !(wordForWord && agreementOnly)) return false;
        }
        return !RewriteGuard.breaksAgreement(piece, inputTokens, correctedTokens, corrected, lexicon);
      });
      if (!keep.includes(false)) continue;

      let text = "";
      if (keep.includes(true)) {
        pieces.forEach((piece, k) => {
          const segment = keep[k] ? Tokenizer.text(slice(correctedTokens, piece.new), corrected) : Tokenizer.text(slice(inputTokens, piece.old), input);
          if (segment.length === 0) return;
          if (text.length > 0 && !(text.endsWith("'") || text.endsWith("’"))) text += " ";
          text += segment;
        });
      } else {
        text = Tokenizer.text(slice(inputTokens, hunk.old), input);
      }
      const right = slice(correctedTokens, hunk.new);
      if (right.length > 0 && text.length === 0) {
        // Words the model only added go, with the punctuation around them.
        edits.push(CheckPresentation.removingAdded(hunk.new, hunk.old.lo, correctedTokens, corrected, input, inputTokens));
      } else if (right.length > 0) {
        edits.push({ range: rng(right[0].range.lo, right[right.length - 1].range.hi), with: text });
      } else if (text.length > 0) {
        // Not when the model wrote those words elsewhere: putting them back would write them twice.
        const words = keys(text);
        if (CheckPresentation.occurrences(words, correctedTokens.map((t) => t.key)) + 1 > CheckPresentation.occurrences(words, inputTokens.map((t) => t.key))) continue;
        const elided = text.endsWith("'") || text.endsWith("’");
        if (hunk.new.lo < correctedTokens.length) {
          const at = correctedTokens[hunk.new.lo].range.lo;
          edits.push({ range: rng(at, at), with: elided ? text : text + " " });
        } else if (correctedTokens.length > 0) {
          const at = correctedTokens[correctedTokens.length - 1].range.hi;
          edits.push({ range: rng(at, at), with: " " + text });
        } else {
          return input;
        }
      }
    }
    return CheckPresentation.replacing(edits, corrected);
  }

  static removingAdded(run: Range, p: number, tokens: Token[], text: string, input: string, inputTokens: Token[]): Edit {
    const lower = run.lo > 0 ? tokens[run.lo - 1].range.hi : 0;
    if (!(run.hi < tokens.length && p < inputTokens.length)) return { range: rng(lower, tokens[run.hi - 1].range.hi), with: "" };
    const next = tokens[run.hi];
    let upper = next.range.lo;
    let w = input.slice(p > 0 ? inputTokens[p - 1].range.hi : 0, inputTokens[p].range.lo);
    const first = firstChar(next.text);
    if (run.lo === 0 && p === 0 && next.key === inputTokens[0].key && first !== undefined && isLowerChar(first) && isUpperChar(firstChar(inputTokens[0].text))) {
      upper += first.length;
      w += first.toUpperCase();
    }
    return { range: rng(lower, upper), with: w };
  }

  static keepingVowelPossessives(input: string, inputTokens: Token[], corrected: string): string {
    const clash = (i: number, ks: string[]) => i >= 0 && i + 1 < ks.length && ["ma", "ta", "sa"].includes(ks[i]) && CheckPresentation.startsWithVowelOrH(ks[i + 1]);
    const tokens = Tokenizer.tokens(corrected), ks = tokens.map((t) => t.key);
    const edits: Edit[] = [];
    for (const h of WordDiff.hunks(inputTokens.map((t) => t.key), ks)) {
      const idx: number[] = [];
      for (let i = h.new.lo; i < h.new.hi; i++) if (clash(i, ks)) idx.push(i);
      if (idx.length === 0) continue;
      const sameCount = h.old.hi - h.old.lo === h.new.hi - h.new.lo;
      const words = idx.map((i) => [i, sameCount ? inputTokens[h.old.lo + i - h.new.lo].text : CheckPresentation.possessive(tokens[i].text, ks[i + 1])] as const);
      if (words.some(([, x]) => ["ma", "ta", "sa"].includes(normalize(x)))) continue;
      for (const [i, x] of words) edits.push({ range: tokens[i].range, with: x });
    }
    const text = CheckPresentation.replacing(edits, corrected);
    const mended = Tokenizer.tokens(text).map((t) => t.key);
    const bad = WordDiff.hunks(inputTokens.map((t) => t.key), mended).filter((h) => {
      for (let i = h.new.lo; i < h.new.hi; i++) if (clash(i, mended)) return true;
      return clash(h.new.lo - 1, mended);
    });
    return bad.length === 0 ? text : CheckPresentation.restoring(bad, input, inputTokens, text);
  }

  static keepingAdjectiveAfterNoun(input: string, inputTokens: Token[], model: string, corrected: string, lexicon: Lexicon): string {
    void input;
    const modelTokens = Tokenizer.tokens(model), m = modelTokens.map((t) => t.key);
    const correctedTokens = Tokenizer.tokens(corrected), c = correctedTokens.map((t) => t.key);
    const k = inputTokens.map((t) => t.key);
    const edits: Edit[] = [];
    const usedInModel = new Set<number>(), usedInCorrected = new Set<number>();
    for (let i = 0; i < k.length - 1; i++) {
      if (!CheckPresentation.afterNounOnly.has(k[i])) continue;
      const noun = k[i + 1];
      if (lexicon.lookupNoun(noun) === null || lexicon.isModifier(noun)) continue;
      const before = i > 0 ? k[i - 1] : null;
      let j = -1;
      for (let x = 0; x < m.length - 1; x++) {
        if (usedInModel.has(x) || m[x] !== noun || m[x + 1] !== k[i]) continue;
        if (before === null ? x === 0 : x > 0 && CheckPresentation.isSameSmallWord(m[x - 1], before)) { j = x; break; }
      }
      if (j < 0) continue;
      const anchor = before === null ? null : j - 1;
      const anchored = (at: number) => {
        if (before === null || anchor === null) return at === 0;
        return at > 0 && (c[at - 1] === before || c[at - 1] === m[anchor]);
      };
      const first = anchor ?? j;
      let words = Tokenizer.text(modelTokens.slice(first, j + 2), model);
      if (anchor !== null) {
        const written = CheckPresentation.possessive(modelTokens[anchor].text, noun);
        words = written + words.slice(modelTokens[anchor].text.length);
      }
      let at = -1;
      for (let x = 0; x < c.length - 1; x++) if (!usedInCorrected.has(x) && c[x] === k[i] && c[x + 1] === noun && anchored(x)) { at = x; break; }
      if (at >= 0) {
        usedInModel.add(j);
        usedInCorrected.add(at);
        const from = anchor === null ? at : at - 1;
        edits.push({ range: rng(correctedTokens[from].range.lo, correctedTokens[at + 1].range.hi), with: words });
        continue;
      }
      if (anchor === null) continue;
      for (let x = 0; x < c.length - 1; x++) if (!usedInCorrected.has(x) && c[x] === noun && c[x + 1] === k[i] && anchored(x)) { at = x; break; }
      if (at >= 0) {
        usedInModel.add(j);
        usedInCorrected.add(at);
        const written = CheckPresentation.possessive(correctedTokens[at - 1].text, noun);
        if (written !== correctedTokens[at - 1].text && c[at - 1] === m[anchor]) edits.push({ range: correctedTokens[at - 1].range, with: written });
      }
    }
    return CheckPresentation.replacing(edits, corrected);
  }

  static isSameSmallWord(a: string, b: string): boolean {
    if (a === b) return true;
    const ca = closedClass.get(a);
    return ca !== undefined && ca === closedClass.get(b);
  }

  static possessive(word: string, next: string): string {
    const masculine: Record<string, string> = { ma: "mon", ta: "ton", sa: "son" };
    const form = Object.hasOwn(masculine, word.toLowerCase()) ? masculine[word.toLowerCase()] : undefined;
    if (form === undefined || !CheckPresentation.startsWithVowelOrH(next)) return word;
    return isUpperChar(firstChar(word)) ? form[0].toUpperCase() + form.slice(1) : form;
  }

  static isAdjectiveSwap(old: string[], nw: string[]): boolean {
    if (!(old.length === nw.length && (old.length === 2 || old.length === 3))) return false;
    const pair = old.slice(-2), moved = nw.slice(-2);
    if (!(CheckPresentation.afterNounOnly.has(pair[0]) && arraysEqual(moved, [pair[1], pair[0]]))) return false;
    return old.length === 2 || (CheckPresentation.isSameSmallWord(old[0], nw[0]) && isClosedClass(old[0]));
  }

  static joiningAdjectiveSwaps(hunks: Hunk[], input: string[], corrected: string[]): Hunk[] {
    const out: Hunk[] = [];
    let i = 0;
    while (i < hunks.length) {
      if (i + 1 < hunks.length) {
        const a = hunks[i], b = hunks[i + 1];
        const old = rng(a.old.lo, b.old.hi), nw = rng(a.new.lo, b.new.hi);
        if (CheckPresentation.isAdjectiveSwap(slice(input, old), slice(corrected, nw))) {
          out.push({ old, new: nw });
          i += 2;
          continue;
        }
      }
      out.push(hunks[i]);
      i += 1;
    }
    return out;
  }

  static startsWithVowelOrH(word: string): boolean {
    const first = firstChar(fold(word.toLowerCase()));
    return first !== undefined && [..."aeiouyhœæ"].includes(first);
  }

  static readonly afterNounOnly = new Set([
    "rouge", "rouges", "bleu", "bleue", "bleus", "bleues", "vert", "verte", "verts", "vertes", "jaune", "jaunes",
    "noir", "noire", "noirs", "noires", "blanc", "blanche", "blancs", "blanches", "gris", "grise", "grises",
    "rose", "roses", "orange", "oranges", "violet", "violette", "violets", "violettes", "marron", "brun", "brune",
    "bruns", "brunes", "beige", "beiges",
    "français", "française", "françaises", "anglais", "anglaise", "anglaises", "canadien", "canadienne",
    "canadiens", "canadiennes", "américain", "américaine", "américains", "américaines", "italien", "italienne",
    "italiens", "italiennes", "espagnol", "espagnole", "espagnols", "espagnoles", "allemand", "allemande",
    "allemands", "allemandes", "chinois", "chinoise", "chinoises", "japonais", "japonaise", "japonaises",
    "mexicain", "mexicaine", "mexicains", "mexicaines", "portugais", "portugaise", "portugaises",
    "québécois", "québécoise", "québécoises", "belge", "belges", "suisse", "suisses", "russe", "russes",
    "marocain", "marocaine", "marocains", "marocaines", "libanais", "libanaise", "libanaises",
    "sénégalais", "sénégalaise", "sénégalaises", "haïtien", "haïtienne", "haïtiens", "haïtiennes",
    "vietnamien", "vietnamienne", "vietnamiens", "vietnamiennes", "coréen", "coréenne", "coréens", "coréennes",
    "algérien", "algérienne", "algériens", "algériennes", "tunisien", "tunisienne", "tunisiens", "tunisiennes",
    "indien", "indienne", "indiens", "indiennes", "brésilien", "brésilienne", "brésiliens", "brésiliennes",
    "doré", "dorée", "dorés", "dorées", "argenté", "argentée", "argentés", "argentées", "turquoise", "turquoises",
  ]);

  static movesAdjectiveAfterItsNoun(run: string[], i: number, input: Token[], j: number, corrected: Token[], lexicon: Lexicon): boolean {
    if (!(run.length === 1 && CheckPresentation.afterNounOnly.has(run[0]) && i + 1 < input.length && j >= 1)) return false;
    const noun = input[i + 1].key;
    return corrected[j - 1].key === noun && lexicon.lookupNoun(noun) !== null && !lexicon.isModifier(noun);
  }

  static replacing(edits: Edit[], text: string): string {
    if (edits.length === 0) return text;
    let out = "";
    let cursor = 0;
    for (const edit of [...edits].sort((a, b) => a.range.lo - b.range.lo)) {
      if (edit.range.lo < cursor) continue;
      out += text.slice(cursor, edit.range.lo);
      out += edit.with;
      cursor = edit.range.hi;
      const wasElided = isApostrophe(lastChar(text.slice(edit.range.lo, edit.range.hi)));
      const isElided = isApostrophe(lastChar(edit.with));
      if (isElided && !wasElided) {
        while (cursor < text.length && text[cursor] === " ") cursor++;
      } else if (wasElided && !isElided && cursor < text.length && !isWhitespace(codePointAt(text, cursor)[0])) {
        out += " ";
      }
    }
    out += text.slice(cursor);
    return out;
  }

  static factLine(fact: GrammarFact, record: FactCheckRecord | undefined): FactLine {
    const text = CheckPresentation.claim(fact.kind, fact.word, fact.value, fact.tense);
    switch (record?.status) {
      case "confirmed": return { text, status: { kind: "checked" }, fact };
      case "corrected": return { text, status: { kind: "corrected", modelSaid: CheckPresentation.valueWord(fact.kind, record.stated ?? "") }, fact };
      case "dropped": return { text, status: { kind: "removed" }, fact };
      default: return { text, status: { kind: "unchecked" }, fact };
    }
  }

  static claim(kind: string, word: string, value: string, tense = ""): string {
    const k = normalize(kind);
    const v = CheckPresentation.valueWord(kind, value);
    if (k === "gender" || FactVerifier.statedGender(value) !== null) return `${word} is ${v}`;
    if (k === "auxiliary" || ["être", "etre", "avoir"].includes(normalize(value))) return `${word} takes ${v} in the passé composé`;
    const tenseText = tense.length === 0 ? "" : ` (${tense})`;
    return `${word}: ${v}${tenseText}`;
  }

  static valueWord(kind: string, value: string): string {
    void kind;
    switch (FactVerifier.statedGender(value)) {
      case "m": return "masculine";
      case "f": return "feminine";
      default: return FactVerifier.statedAuxiliary(value) ?? value;
    }
  }
}

// Export shapes (ExportOutput / ExportMistake in CheckResult.swift), shared with the eval scorer.

export interface ExportFact { kind: string; word: string; value: string; tense?: string; person?: number }
export interface ExportMistake { span: string; type: string; correction: string; explanation: string; facts: ExportFact[] }
export interface ExportOutput { errors: ExportMistake[]; corrected: string; upheld?: ExportMistake[] }

export function exportResult(r: CheckResult): ExportOutput {
  return {
    errors: r.mistakes.map((m) => ({
      span: m.span, type: m.type, correction: m.correction, explanation: m.explanation,
      facts: m.facts.map((f) => ({ kind: f.kind, word: f.word, value: f.value, ...(f.tense ? { tense: f.tense } : {}), ...(f.person ? { person: f.person } : {}) })),
    })),
    corrected: r.corrected,
  };
}

export function exportPresentation(p: CheckPresentation): ExportOutput {
  const out: ExportOutput = {
    errors: p.cards.map((c) => ({
      span: c.wrong,
      type: c.source === "model" ? "model" : "diff",
      correction: c.right,
      explanation: c.facts.some((f) => isCorrection(f.status)) ? "" : (c.explanation ?? ""),
      facts: [],
    })),
    corrected: p.corrected,
  };
  if (p.upheld.length) out.upheld = p.upheld.map((u) => ({ span: u.words, type: "upheld", correction: u.rejected, explanation: upheldSentence(u), facts: [] }));
  return out;
}

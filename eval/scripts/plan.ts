// Scoring for the weekly-plan check (eval/prereg/weekly-plan-2026-11-20.md).
// Everything is recomputed here from the exported notebook and the lexicon; nothing is taken from the
// app's own summary or checks.
import { checkFact, ensureLexicon, median, norm, textFacts, type ModelFact } from "./lib.ts";
import { lookupNoun } from "../../lexicon/src/lexicon.ts";

export interface PlanLedgerEntry {
  id: string;
  source: string;
  wrong: string;
  right: string;
  rule: string;
  lemma: string;
  sentence: string;
  seen: string[];
  overturned: boolean;
}

export interface PlanFact {
  kind: string;
  word: string;
  value: string;
  tense?: string;
  person?: number;
  text: string;
  mark: string;
}

export interface PlanFocus {
  ref: string;
  rule: string;
  word: string;
  title: string;
  count: number;
  lastSeenDaysAgo: number;
  why: string;
  whyByCode: boolean;
  facts: PlanFact[];
  practice: string[];
  listen?: { packID: string; sceneID?: string } | null;
}

export interface ShownPlan {
  model: string;
  requestedModel: string;
  mistakesRead: number;
  focus: PlanFocus[];
  tcf?: { section: string; task: string; tip: string; byCode: boolean } | null;
  checks: Record<string, unknown>;
  milliseconds: number;
}

export interface DraftFocus {
  ref: string;
  rule: string;
  word: string;
  why: string;
  count?: number | null;
  facts: ModelFact[];
  practice: string[];
}

export interface PlanCheckRun {
  n: number;
  milliseconds: number;
  model?: string | null;
  attempts: { model: string; outcome: string; milliseconds: number }[];
  draft?: { focus: DraftFocus[] } | null;
  plan?: ShownPlan | null;
  error?: string | null;
}

export interface PlanCheckFile {
  project?: string | null;
  seededAt: string;
  timeZone: string;
  ledger: PlanLedgerEntry[];
  runs: PlanCheckRun[];
}

export const PLAN_BAR = {
  runs: 3,
  foreignRulesMax: 0,
  wrongFactsMax: 0,
  countMismatchesMax: 0,
  medianMsMax: 60_000,
};

const DAY = 86_400_000;
const WINDOW_DAYS = 30;

/// Same word, ignoring case, apostrophe style and punctuation at the edges.
export function key(s: string): string {
  return norm(s).replace(/^[^\p{L}\p{N}'-]+|[^\p{L}\p{N}'-]+$/gu, "");
}

function ymd(ms: number, timeZone: string): number {
  const parts = new Intl.DateTimeFormat("en-CA", { timeZone, year: "numeric", month: "2-digit", day: "2-digit" }).format(new Date(ms));
  return Date.parse(parts + "T00:00:00Z");
}

export interface NotebookItem {
  rule: string;
  word: string;
  count: number;
  lastSeenDaysAgo: number;
  overturned: boolean;
}

/// The notebook's rules and words over the 30 days before `at`, counted from the stored sightings.
export function notebook(file: PlanCheckFile): Map<string, NotebookItem> {
  const at = Date.parse(file.seededAt);
  const start = at - WINDOW_DAYS * DAY;
  const out = new Map<string, NotebookItem & { last: number }>();
  for (const e of file.ledger) {
    const seen = e.seen.map((s) => Date.parse(s)).filter((t) => t > start && t <= at + 3_600_000);
    if (seen.length === 0 && !e.overturned) continue;
    const word = e.rule !== "other" && e.lemma ? key(e.lemma) : e.wrong === "" && e.right === "" ? key(e.sentence).slice(0, 60) : key(e.right || e.wrong);
    const k = `${e.rule}|${word}`;
    const item = out.get(k) ?? { rule: e.rule, word, count: 0, lastSeenDaysAgo: 0, overturned: true, last: 0 };
    if (!e.overturned) {
      item.count += seen.length;
      item.overturned = false;
    }
    if (seen.length) item.last = Math.max(item.last, ...seen);
    out.set(k, item);
  }
  for (const item of out.values()) {
    item.lastSeenDaysAgo = item.last ? Math.round((ymd(at, file.timeZone) - ymd(item.last, file.timeZone)) / DAY) : 0;
  }
  return out;
}

const NUMBER_WORDS: Record<string, number> = {
  zero: 0, one: 1, two: 2, three: 3, four: 4, five: 5, six: 6, seven: 7, eight: 8, nine: 9, ten: 10, eleven: 11, twelve: 12, thirty: 30,
};
const MULTIPLES: Record<string, number> = { once: 1, twice: 2, thrice: 3 };

/// Counts of mistakes the text cites ("3 times", "three times", "twice", "3 fois") and day counts ("2 days ago").
export function citations(text: string): { counts: number[]; daysAgo: number[] } {
  const words = norm(text).split(/[^\p{L}\p{N}]+/u).filter(Boolean);
  const counts: number[] = [];
  const daysAgo: number[] = [];
  words.forEach((w, i) => {
    if (w in MULTIPLES) counts.push(MULTIPLES[w]);
    const n = /^\d+$/.test(w) ? Number(w) : NUMBER_WORDS[w];
    if (n === undefined) return;
    const next = words[i + 1];
    if (next === "time" || next === "times" || next === "fois") counts.push(n);
    if ((next === "day" || next === "days") && words[i + 2] === "ago") daysAgo.push(n);
  });
  return { counts, daysAgo };
}

/// Gender and auxiliary claims in English or French text.
export function proseFacts(text: string): ModelFact[] {
  const out = textFacts(text);
  const t = norm(text);
  for (const m of t.matchAll(/\b([a-zàâçéèêëîïôûùüÿœæ-]+)['"»]? is (?:an? )?(masculine|feminine)/g)) {
    out.push({ kind: "gender", word: m[1], value: m[2] });
  }
  return out;
}

const MASC = new Set(["le", "un", "ce", "cet", "du", "au"]);
const FEM = new Set(["la", "une", "cette", "ma", "ta", "sa"]);
const PRONOUNS = new Set(["je", "j'", "tu", "il", "elle", "on", "nous", "vous", "ils", "elles", "ne", "n'"]);

/// An article of the other gender before a singular noun the lexicon knows (reported, not part of the bar).
export function articleClashes(sentence: string): string[] {
  ensureLexicon();
  const tokens = norm(sentence).replace(/([a-z]')/g, "$1 ").split(/[^\p{L}'-]+/u).filter(Boolean);
  const out: string[] = [];
  for (let i = 0; i + 1 < tokens.length; i++) {
    const det = tokens[i];
    const masc = MASC.has(det);
    if (!masc && !FEM.has(det)) continue;
    if ((det === "le" || det === "la") && i > 0 && PRONOUNS.has(tokens[i - 1])) continue;
    const noun = lookupNoun(tokens[i + 1]);
    if (!noun || noun.gender === "mf" || noun.lemma !== tokens[i + 1]) continue;
    if ((noun.gender === "m") !== masc) out.push(`${det} ${tokens[i + 1]}`);
  }
  return out;
}

export interface RunScore {
  n: number;
  model: string | null;
  fallback: boolean;
  milliseconds: number;
  items: number;
  foreignRules: string[];
  wrongFacts: { where: string; fact: ModelFact; expected?: string }[];
  countMismatches: { ref: string; cited: number; ledger: number; what: string }[];
  rawForeignRules: number;
  rawCountMismatches: number;
  practiceClashes: string[];
  factsShown: number;
  failed: boolean;
}

export function scoreRun(file: PlanCheckFile, run: PlanCheckRun, book = notebook(file)): RunScore {
  ensureLexicon();
  const s: RunScore = {
    n: run.n, model: run.model ?? null, fallback: !!run.plan && run.plan.model !== run.plan.requestedModel,
    milliseconds: run.milliseconds, items: run.plan?.focus.length ?? 0, foreignRules: [], wrongFacts: [], countMismatches: [],
    rawForeignRules: 0, rawCountMismatches: 0, practiceClashes: [], factsShown: 0, failed: !run.plan,
  };
  const plan = run.plan;
  if (!plan) return s;
  for (const f of plan.focus) {
    const item = book.get(`${f.rule}|${key(f.word)}`);
    // (a) The rule and word are in the notebook, as a mistake (not an overturned call).
    if (!item || item.overturned || item.count === 0) {
      s.foreignRules.push(`${f.ref} ${f.rule} ${f.word}`);
      continue;
    }
    // (c) Every count shown or cited matches the notebook.
    if (f.count !== item.count) s.countMismatches.push({ ref: f.ref, cited: f.count, ledger: item.count, what: "count shown" });
    if (f.lastSeenDaysAgo !== item.lastSeenDaysAgo) s.countMismatches.push({ ref: f.ref, cited: f.lastSeenDaysAgo, ledger: item.lastSeenDaysAgo, what: "days ago shown" });
    const c = citations(f.why);
    for (const n of c.counts) if (n !== item.count) s.countMismatches.push({ ref: f.ref, cited: n, ledger: item.count, what: "count in reason" });
    for (const n of c.daysAgo) if (n !== item.lastSeenDaysAgo) s.countMismatches.push({ ref: f.ref, cited: n, ledger: item.lastSeenDaysAgo, what: "days ago in reason" });
    // (b) Every grammar fact shown, and every claim in the shown prose, matches the lexicon.
    for (const fact of f.facts) {
      s.factsShown++;
      const v = checkFact(fact);
      if (v.verdict === "wrong") s.wrongFacts.push({ where: `${f.ref} fact`, fact, expected: v.expected });
    }
    for (const text of [f.title, f.why]) {
      for (const fact of proseFacts(text)) {
        const v = checkFact(fact);
        if (v.verdict === "wrong") s.wrongFacts.push({ where: `${f.ref} prose`, fact, expected: v.expected });
      }
    }
    for (const p of f.practice) s.practiceClashes.push(...articleClashes(p));
  }
  for (const text of [plan.tcf?.task ?? "", plan.tcf?.tip ?? ""]) {
    for (const fact of proseFacts(text)) {
      const v = checkFact(fact);
      if (v.verdict === "wrong") s.wrongFacts.push({ where: "tcf prose", fact, expected: v.expected });
    }
  }
  // What the model wrote before the checks (reported, not part of the bar).
  for (const d of run.draft?.focus ?? []) {
    const lemma = lookupNoun(key(d.word))?.lemma ?? key(d.word);
    const item = book.get(`${d.rule}|${key(d.word)}`) ?? book.get(`${d.rule}|${lemma}`);
    if (d.rule !== "other" && (!item || item.overturned || item.count === 0)) s.rawForeignRules++;
    if (item && typeof d.count === "number" && d.count !== item.count) s.rawCountMismatches++;
    if (item) for (const n of citations(d.why).counts) if (n !== item.count) s.rawCountMismatches++;
  }
  return s;
}

export function scorePlanCheck(file: PlanCheckFile) {
  const book = notebook(file);
  const runs = file.runs.map((r) => scoreRun(file, r, book));
  const medianMs = median(file.runs.map((r) => r.milliseconds));
  const mistakes = [...book.values()].filter((i) => !i.overturned).reduce((a, i) => a + i.count, 0);
  const checks = {
    [`(a) ${PLAN_BAR.runs} completed runs, every focus a rule and word in the notebook`]:
      runs.length === PLAN_BAR.runs && runs.every((r) => !r.failed && r.foreignRules.length <= PLAN_BAR.foreignRulesMax),
    "(b) 0 wrong grammar facts shown after the dictionary check": runs.every((r) => !r.failed) && runs.every((r) => r.wrongFacts.length <= PLAN_BAR.wrongFactsMax),
    "(c) every count shown or cited matches the notebook": runs.every((r) => !r.failed) && runs.every((r) => r.countMismatches.length <= PLAN_BAR.countMismatchesMax),
    "(d) median time 60 s or less": medianMs !== null && medianMs <= PLAN_BAR.medianMsMax,
  };
  return { mistakes, runs, medianMs, checks, pass: Object.values(checks).every(Boolean) };
}

// Shared scoring logic for the sentence-check eval.
// The lexicon (Lexique 3.83 derived) is the referee for every grammar fact.
import {
  loadLexicon,
  lookupNoun,
  conjugate,
  agreement,
  isEtreVerb,
} from "../../lexicon/src/lexicon.ts";

export type FactKind = "gender" | "auxiliary" | "form" | "agreement";

export interface GoldFact {
  kind: FactKind;
  lemma?: string;
  verb?: string;
  tense?: string;
  person?: number;
  auxiliary?: string;
  gender?: string;
  number?: string;
  value: string;
}

export interface GoldError {
  id: string;
  type: string;
  wrong: string;
  right: string;
  key: string;
  fact: GoldFact;
}

export interface GoldSentence {
  id: string;
  text: string;
  errors: GoldError[];
}

export interface GoldSet {
  version: string;
  sentences: GoldSentence[];
}

// What the app exports for one run (one mode over all sentences).
export interface ModelFact {
  kind: string;
  word: string;
  value: string;
  tense?: string | null;
  person?: number | null;
}

export interface ModelMistake {
  span: string;
  type: string;
  correction: string;
  explanation?: string;
  facts?: ModelFact[];
}

export interface ModelOutput {
  errors: ModelMistake[];
  corrected?: string;
}

export interface ToolCall {
  tool: string;
  args: Record<string, unknown>;
  result: string;
}

export interface RunItem {
  id: string;
  latencyMs: number;
  modelVersion?: string;
  // The model's answer as it came back.
  output?: ModelOutput | null;
  // The same answer after the app's dictionary checker ruled on its facts (newer exports only).
  checked?: ModelOutput | null;
  // What the check screen shows: its corrected sentence and one entry per card (newer exports only).
  shown?: ModelOutput | null;
  // What the checker did with each fact (kept for the record; not scored).
  check?: unknown;
  // True when the first answer failed to decode and the app asked once more.
  retried?: boolean;
  toolCalls?: ToolCall[];
  error?: string | null;
}

// "raw" scores the model's own answer; "checked" scores it after the app's dictionary check;
// "shown" scores the check screen (the corrected sentence and cards left after the screen's own rules).
export type View = "raw" | "checked" | "shown";

export function hasChecked(run: Run): boolean {
  return run.items.some((i) => i.checked !== undefined);
}

export function hasShown(run: Run): boolean {
  return run.items.some((i) => i.shown !== undefined);
}

export interface Run {
  mode: "tools_off" | "tools_on" | string;
  model?: string;
  device?: string;
  startedAt?: string;
  items: RunItem[];
}

export type Verdict = "correct" | "wrong" | "unverifiable";

export interface FactCheck {
  sentenceId: string;
  source: "structured" | "text";
  fact: ModelFact;
  verdict: Verdict;
  expected?: string;
}

const PRONOUNS = ["je", "j'", "j’", "tu", "il", "elle", "on", "nous", "vous", "ils", "elles", "que", "qu'", "qu’"];

export function norm(s: string): string {
  return s
    .normalize("NFC")
    .toLowerCase()
    .replace(/[’`]/g, "'")
    .replace(/\s+/g, " ")
    .trim();
}

function stripPronouns(form: string): string {
  let out = norm(form);
  let changed = true;
  while (changed) {
    changed = false;
    for (const p of PRONOUNS) {
      if (p.endsWith("'") && out.startsWith(p)) {
        out = out.slice(p.length).trim();
        changed = true;
      } else if (out.startsWith(p + " ")) {
        out = out.slice(p.length + 1).trim();
        changed = true;
      }
    }
  }
  return out;
}

export function normGender(v: string): string | null {
  const s = norm(v);
  if (/^(m|masc|masculin|masculine|male)\b/.test(s)) return "m";
  if (/^(f|fem|fém|féminin|feminin|feminine|female)\b/.test(s)) return "f";
  return null;
}

export function normAux(v: string): string | null {
  const s = norm(v);
  if (s.includes("être") || s.includes("etre")) return "être";
  if (s.includes("avoir")) return "avoir";
  return null;
}

const TENSE_ALIASES: Record<string, string> = {
  present: "present",
  "présent": "present",
  "present tense": "present",
  imparfait: "imparfait",
  imperfect: "imparfait",
  futur: "futur",
  "futur simple": "futur",
  future: "futur",
  conditionnel: "conditionnel",
  "conditionnel présent": "conditionnel",
  conditional: "conditionnel",
  subjonctif: "subjonctif",
  "subjonctif présent": "subjonctif",
  subjunctive: "subjonctif",
  "passé composé": "passe_compose",
  "passe compose": "passe_compose",
  passe_compose: "passe_compose",
};

export function normTense(v: string | null | undefined): string | null {
  if (!v) return null;
  return TENSE_ALIASES[norm(v)] ?? null;
}

let loaded = false;
export function ensureLexicon(path?: string): void {
  if (!loaded) {
    loadLexicon(path);
    loaded = true;
  }
}

// Check one grammar fact the model stated against the lexicon.
export function checkFact(f: ModelFact): { verdict: Verdict; expected?: string } {
  ensureLexicon();
  let kind = norm(f.kind);
  const word = norm(f.word ?? "");
  // An agreement or form fact whose value is just "être" or "avoir" is a claim about the
  // auxiliary ("appeler: avoir, so no agreement"); check it as one.
  if ((kind === "agreement" || kind === "form") && ["être", "etre", "avoir"].includes(norm(f.value ?? ""))) kind = "auxiliary";
  if (kind === "gender") {
    const noun = lookupNoun(word);
    const g = normGender(f.value ?? "");
    if (!noun || !g || noun.gender === "mf") return { verdict: "unverifiable", expected: noun?.gender };
    return { verdict: noun.gender === g ? "correct" : "wrong", expected: noun.gender };
  }
  if (kind === "auxiliary") {
    // "être = être" names the auxiliary instead of the verb: ill-formed, not a grammar claim we can check.
    if (word === "être" || word === "avoir") return { verdict: "unverifiable" };
    const aux = normAux(f.value ?? "");
    const c = conjugate(word, "passe_compose", 1);
    if (!c || !aux) return { verdict: "unverifiable", expected: c?.auxiliary };
    if (c.auxiliary === "both") return { verdict: "correct", expected: "both" };
    return { verdict: c.auxiliary === aux ? "correct" : "wrong", expected: c.auxiliary };
  }
  if (kind === "form") {
    const tense = normTense(f.tense);
    const person = f.person ?? null;
    if (!tense || !person || person < 1 || person > 6) return { verdict: "unverifiable" };
    const c = conjugate(word, tense, person);
    if (!c || !c.form) return { verdict: "unverifiable" };
    const want = stripPronouns(c.form);
    const got = stripPronouns(f.value ?? "");
    return { verdict: want === got ? "correct" : "wrong", expected: c.form };
  }
  if (kind === "agreement") {
    const c = conjugate(word, "passe_compose", 1);
    if (!c || !c.pastParticiple) return { verdict: "unverifiable" };
    const forms = new Set<string>();
    for (const g of ["m", "f"]) {
      for (const n of ["s", "p"]) forms.add(norm(agreement(c.pastParticiple, "être", g, n).form));
    }
    const got = stripPronouns(f.value ?? "").split(" ").pop() ?? "";
    return { verdict: forms.has(got) ? "correct" : "wrong", expected: [...forms].join("/") };
  }
  return { verdict: "unverifiable" };
}

// Grammar facts stated in free text that did not make it into the structured list.
// Catches the two claim shapes a learner would act on: a noun's gender and a verb's auxiliary.
export function textFacts(text: string): ModelFact[] {
  const out: ModelFact[] = [];
  const t = norm(text);
  const gender = /(?:le mot |le nom |« ?|")?([a-zàâçéèêëîïôûùüÿœæ-]+)(?: ?»|")? est (?:un nom )?(masculin|féminin|feminin)/g;
  for (const m of t.matchAll(gender)) out.push({ kind: "gender", word: m[1], value: m[2] });
  const aux = /([a-zàâçéèêëîïôûùüÿœæ-]+(?:er|ir|re|oir))\b[^.;]{0,40}?(?:se conjugue|utilise|prend|takes|uses)[^.;]{0,20}?(?:l'auxiliaire |the auxiliary )?(être|etre|avoir)/g;
  for (const m of t.matchAll(aux)) out.push({ kind: "auxiliary", word: m[1], value: m[2] });
  return out;
}

export function isCaught(gold: GoldError, out: ModelOutput | null | undefined): boolean {
  if (!out) return false;
  const key = norm(gold.key);
  const wrongTokens = norm(gold.wrong).split(/[\s']+/).filter((w) => w.length > 1);
  for (const e of out.errors ?? []) {
    const span = norm(e.span ?? "");
    const corr = norm(e.correction ?? "");
    const overlaps = wrongTokens.some((w) => span.includes(w)) || span.includes(norm(gold.wrong));
    if (overlaps && corr.includes(key)) return true;
  }
  if (out.corrected) {
    const c = norm(out.corrected);
    if (hasPhrase(c, norm(gold.right)) && !hasPhrase(c, norm(gold.wrong))) return true;
  }
  return false;
}

// Whole-word phrase match: "je lirai" is not found inside "je lirais".
export function hasPhrase(text: string, phrase: string): boolean {
  if (!phrase) return false;
  const escaped = phrase.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  return new RegExp(`(?<![\\p{L}\\p{N}])${escaped}(?![\\p{L}\\p{N}])`, "u").test(text);
}

export function median(xs: number[]): number | null {
  if (xs.length === 0) return null;
  const s = [...xs].sort((a, b) => a - b);
  const mid = Math.floor(s.length / 2);
  return s.length % 2 ? s[mid] : (s[mid - 1] + s[mid]) / 2;
}

export interface RunScore {
  mode: string;
  view: View;
  model?: string;
  sentences: number;
  failedCalls: number;
  plantedErrors: number;
  caught: number;
  falseAlarmsOnCleanSentences: number;
  structuredFacts: { total: number; wrong: number; unverifiable: number };
  textFacts: { total: number; wrong: number; unverifiable: number };
  wrongFacts: number;
  wrongFactDetails: FactCheck[];
  toolCalls: number;
  retries: number;
  medianLatencyMs: number | null;
  onDeviceShare: string;
}

export const ON_DEVICE_MODEL = "apple-foundation-models-system-language-model";

export function scoreRun(gold: GoldSet, run: Run, view: View = "raw"): RunScore {
  ensureLexicon();
  const byId = new Map(run.items.map((i) => [i.id, i]));
  let planted = 0;
  let caught = 0;
  let falseAlarms = 0;
  let failed = 0;
  let toolCalls = 0;
  let onDevice = 0;
  let retries = 0;
  const latencies: number[] = [];
  const checks: FactCheck[] = [];
  for (const s of gold.sentences) {
    const item = byId.get(s.id);
    planted += s.errors.length;
    const output = view === "checked" ? item?.checked : view === "shown" ? item?.shown : item?.output;
    if (!item || item.error || !output) {
      failed += 1;
      continue;
    }
    latencies.push(item.latencyMs);
    toolCalls += item.toolCalls?.length ?? 0;
    if (item.retried) retries += 1;
    if (item.modelVersion === ON_DEVICE_MODEL) onDevice += 1;
    for (const g of s.errors) if (isCaught(g, output)) caught += 1;
    // A "mistake" whose correction equals its span changes nothing; the app drops those, so they
    // are not false alarms. Facts attached to them are still checked below.
    if (s.errors.length === 0) {
      falseAlarms += (output.errors ?? []).filter((e) => norm(e.span ?? "") !== norm(e.correction ?? "")).length;
    }
    for (const e of output.errors ?? []) {
      for (const f of e.facts ?? []) {
        const r = checkFact(f);
        checks.push({ sentenceId: s.id, source: "structured", fact: f, verdict: r.verdict, expected: r.expected });
      }
      for (const f of textFacts(`${e.explanation ?? ""}`)) {
        const r = checkFact(f);
        checks.push({ sentenceId: s.id, source: "text", fact: f, verdict: r.verdict, expected: r.expected });
      }
    }
  }
  const tally = (src: "structured" | "text") => {
    const xs = checks.filter((c) => c.source === src);
    return {
      total: xs.length,
      wrong: xs.filter((c) => c.verdict === "wrong").length,
      unverifiable: xs.filter((c) => c.verdict === "unverifiable").length,
    };
  };
  const wrongDetails = checks.filter((c) => c.verdict === "wrong");
  return {
    mode: run.mode,
    view,
    model: run.model,
    sentences: gold.sentences.length,
    failedCalls: failed,
    plantedErrors: planted,
    caught,
    falseAlarmsOnCleanSentences: falseAlarms,
    structuredFacts: tally("structured"),
    textFacts: tally("text"),
    wrongFacts: wrongDetails.length,
    wrongFactDetails: wrongDetails,
    toolCalls,
    retries,
    medianLatencyMs: median(latencies),
    onDeviceShare: `${onDevice}/${gold.sentences.length}`,
  };
}

export interface PassBar {
  toolsOnWrongFactsMax: number;
  toolsOnCaughtMin: number;
  toolsOffWrongFactsMin: number;
  medianLatencyMsMax: number;
}

export const PASS_BAR: PassBar = {
  toolsOnWrongFactsMax: 1,
  toolsOnCaughtMin: 19,
  toolsOffWrongFactsMin: 2,
  medianLatencyMsMax: 8000,
};

export function verdict(off: RunScore, on: RunScore, bar: PassBar = PASS_BAR) {
  const checks = {
    a_toolsOnWrongFacts: on.wrongFacts <= bar.toolsOnWrongFactsMax,
    b_toolsOnCaught: on.caught >= bar.toolsOnCaughtMin,
    c_toolsOffWrongFacts: off.wrongFacts >= bar.toolsOffWrongFactsMin,
    d_medianLatency: on.medianLatencyMs !== null && on.medianLatencyMs <= bar.medianLatencyMsMax,
  };
  return { checks, pass: Object.values(checks).every(Boolean) };
}

export { isEtreVerb };

// Scoring for "Why?" runs: one explanation per mistake card, before and after the dictionary checker.
// The lexicon (Lexique 3.83 derived) is the referee, the same as for the sentence check (lib.ts).
import { checkFact, norm, textFacts, median, type ModelFact } from "./lib.ts";

export interface ShownFact {
  text: string;
  status: string;
  modelSaid?: string | null;
}

export interface DictionaryRuling {
  kind: string;
  word: string;
  stated: string;
  status: "confirmed" | "corrected" | "dropped" | "unverified";
  source: "fact" | "explanation";
  dictionary?: string | null;
}

/// One "Why?" on one card, in the shape of eval/results/2026-11-19-why-hunt/*.json.
export interface WhyResult {
  wrong: string;
  right: string;
  outcome: "done" | "failed" | "unavailable" | "timeout";
  error?: string | null;
  latencyMs?: number | null;
  retried?: boolean | null;
  modelExplanation?: string | null;
  modelFacts?: ModelFact[] | null;
  shownExplanation?: string | null;
  shownFacts?: ShownFact[] | null;
  explanationShown?: boolean | null;
  dictionaryRulings?: DictionaryRuling[] | null;
  lookups?: unknown[] | null;
}

export interface WhyItem {
  id: string;
  sentence: string;
  check?: { corrected: string; latencyMs: number; cards: number; modelVersion?: string } | null;
  checkFailed?: string | null;
  whys: WhyResult[];
}

export interface WhyRun {
  build?: string;
  device?: string;
  date?: string;
  why?: string;
  items: WhyItem[];
}

export interface WrongShown {
  id: string;
  change: string;
  where: "fact row" | "explanation";
  fact: ModelFact;
  expected?: string;
}

export interface WhyScore {
  sentences: number;
  cards: number;
  explained: number;
  failed: number;
  /// Grammar facts the model stated (its fact list and gender or auxiliary claims in its explanation)
  /// that the lexicon contradicts: the model alone.
  modelWrongFacts: number;
  /// Of those, the ones the dictionary checker corrected or removed before display.
  caught: number;
  /// Cards whose sheet shows a fact the dictionary corrected ("Corrected by dictionary. The model said …").
  visibleOverrides: { id: string; change: string; text: string; modelSaid: string }[];
  /// Facts on screen that the lexicon contradicts: fact rows, and the explanation when it is shown as the answer.
  wrongShown: WrongShown[];
  /// Wrong facts the model stated that the dictionary did not correct or remove (none of them may be shown).
  uncaught: WrongShown[];
  explanationsShown: number;
  explanationsHeld: number;
  /// Wrong gender or auxiliary claims in explanations held back behind "The model's unchecked words" or
  /// "What the model wrote" (shown only after a tap, labelled as the model's): not counted as shown.
  wrongInHeldText: WrongShown[];
  checkedFactShown: number;
  toolCalls: number;
  medianWhyMs: number | null;
  medianCheckMs: number | null;
  pass: boolean;
}

/// Gender and auxiliary claims in an explanation, French (lib.ts) or English ("'bus' is masculine").
export function explanationFacts(text: string): ModelFact[] {
  const out = textFacts(text);
  const t = norm(text);
  const english = /([a-zàâçéèêëîïôûùüÿœæ-]+)'? is (?:a |an )?(masculine|feminine)/g;
  for (const m of t.matchAll(english)) out.push({ kind: "gender", word: m[1], value: m[2] });
  return out;
}

/// A fact row as the sheet writes it: "bus is masculine", "arriver takes être in the passé composé".
export function rowFact(text: string): ModelFact | null {
  const t = norm(text);
  let m = t.match(/^(.+) is (masculine|feminine)$/);
  if (m) return { kind: "gender", word: m[1], value: m[2] };
  m = t.match(/^(.+) takes (être|avoir) in the passé composé$/);
  if (m) return { kind: "auxiliary", word: m[1], value: m[2] };
  return null;
}

function isWrong(f: ModelFact): { wrong: boolean; expected?: string } {
  const r = checkFact(f);
  return { wrong: r.verdict === "wrong", expected: r.expected };
}

export function scoreWhy(run: WhyRun): WhyScore {
  const s: WhyScore = {
    sentences: run.items.length,
    cards: 0,
    explained: 0,
    failed: 0,
    modelWrongFacts: 0,
    caught: 0,
    visibleOverrides: [],
    wrongShown: [],
    uncaught: [],
    wrongInHeldText: [],
    explanationsShown: 0,
    explanationsHeld: 0,
    checkedFactShown: 0,
    toolCalls: 0,
    medianWhyMs: null,
    medianCheckMs: null,
    pass: false,
  };
  const whyMs: number[] = [];
  const checkMs: number[] = [];
  for (const item of run.items) {
    if (item.check) checkMs.push(item.check.latencyMs);
    for (const w of item.whys) {
      s.cards++;
      const change = `${w.wrong} -> ${w.right}`;
      if (w.outcome !== "done") {
        s.failed++;
        continue;
      }
      s.explained++;
      if (typeof w.latencyMs === "number") whyMs.push(w.latencyMs);
      s.toolCalls += w.lookups?.length ?? 0;

      // The model alone: every fact it listed, and every claim in its explanation.
      const stated: { fact: ModelFact; source: "fact" | "explanation" }[] = [
        ...(w.modelFacts ?? []).map((fact) => ({ fact, source: "fact" as const })),
        ...explanationFacts(w.modelExplanation ?? "").map((fact) => ({ fact, source: "explanation" as const })),
      ];
      for (const { fact, source } of stated) {
        if (!isWrong(fact).wrong) continue;
        s.modelWrongFacts++;
        // Caught when the checker corrected or removed a claim of that kind about that word.
        const ruled = (w.dictionaryRulings ?? []).some(
          (r) =>
            (r.status === "corrected" || r.status === "dropped") &&
            r.source === source &&
            norm(r.kind) === norm(fact.kind) &&
            norm(r.word) === norm(fact.word),
        );
        if (ruled) s.caught++;
        else s.uncaught.push({ id: item.id, change, where: source === "fact" ? "fact row" : "explanation", fact, expected: isWrong(fact).expected });
      }

      // What the screen shows.
      for (const f of w.shownFacts ?? []) {
        if (f.status === "checked") s.checkedFactShown++;
        if (f.status === "corrected") s.visibleOverrides.push({ id: item.id, change, text: f.text, modelSaid: f.modelSaid ?? "" });
        const fact = rowFact(f.text);
        if (!fact) continue;
        const r = isWrong(fact);
        if (r.wrong) s.wrongShown.push({ id: item.id, change, where: "fact row", fact, expected: r.expected });
      }
      if (w.explanationShown) {
        s.explanationsShown++;
        for (const fact of explanationFacts(w.shownExplanation ?? "")) {
          const r = isWrong(fact);
          if (r.wrong) s.wrongShown.push({ id: item.id, change, where: "explanation", fact, expected: r.expected });
        }
      } else {
        s.explanationsHeld++;
        for (const fact of explanationFacts(w.shownExplanation ?? "")) {
          const r = isWrong(fact);
          if (r.wrong) s.wrongInHeldText.push({ id: item.id, change, where: "explanation", fact, expected: r.expected });
        }
      }
    }
  }
  s.medianWhyMs = median(whyMs);
  s.medianCheckMs = median(checkMs);
  s.pass = s.wrongShown.length === 0;
  return s;
}

/// Builds a run from the app's console lines (`WHY_CHECK {json}`, `WHY_RESULT {json}`), one sentence.
export function itemFromConsole(id: string, sentence: string, lines: string[]): WhyItem {
  const item: WhyItem = { id, sentence, check: null, checkFailed: null, whys: [] };
  for (const line of lines) {
    const at = line.indexOf("WHY_");
    if (at < 0) continue;
    const rest = line.slice(at);
    const space = rest.indexOf(" ");
    if (space < 0) continue;
    const tag = rest.slice(0, space);
    if (tag !== "WHY_CHECK" && tag !== "WHY_RESULT") continue;
    let v: any;
    try {
      v = JSON.parse(rest.slice(space + 1));
    } catch {
      continue;
    }
    if (tag === "WHY_CHECK") {
      item.check = { corrected: v.corrected, latencyMs: v.latencyMs, cards: v.cards.length, modelVersion: v.modelVersion };
    } else {
      item.whys.push({
        wrong: v.card.wrong,
        right: v.card.right,
        outcome: v.outcome,
        error: v.error ?? null,
        latencyMs: v.latencyMs ?? null,
        retried: v.retried ?? null,
        modelExplanation: v.raw?.explanation ?? null,
        modelFacts: v.raw?.facts ?? null,
        shownExplanation: v.checkedExplanation ?? null,
        shownFacts: v.shown ?? null,
        explanationShown: v.explanationShown ?? null,
        dictionaryRulings: v.records ?? null,
        lookups: v.toolCalls ?? null,
      });
    }
  }
  return item;
}

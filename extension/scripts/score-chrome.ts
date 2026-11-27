// Not in the typecheck (tsconfig "exclude"): it imports carnet's eval scorer, which is plain Node TypeScript
// with no type settings of its own. `npm test` runs it.
// Scores the recorded 2026-11-26 Chrome run (eval/runs/chrome-2026-11-26.jsonl): Chrome's built-in model
// through Firebase AI Logic, on device only, then the dictionary gate the extension ships. The kill test's 20
// sentences are scored by carnet's own scorer (eval/scripts/lib.ts) exactly as the iPhone runs are; the 80
// correct held-out sentences (eval/heldout-2026-11-26.json) count the cards a learner would have seen.
// Usage: npm run score:chrome
import { readFileSync } from "node:fs";
import { scoreRun, type GoldSet, type Run, type RunItem } from "../../eval/scripts/lib.ts";
import { Lexicon } from "../src/gate/lexicon.ts";
import { runGate, exportReport } from "../src/gate/gate.ts";
import type { CheckResult } from "../src/gate/answer-checker.ts";

const at = (p: string) => new URL(p, import.meta.url);
export const RUN_FILE = "extension/eval/runs/chrome-2026-11-26.jsonl";

function toResult(o: any): CheckResult {
  return {
    corrected: o.corrected ?? "",
    mistakes: (o.mistakes ?? []).map((m: any) => ({
      span: m.span ?? "", type: m.type ?? "", correction: m.correction ?? "", explanation: m.explanation ?? "",
      facts: (m.facts ?? []).map((f: any) => ({ kind: f.kind ?? "", word: f.word ?? "", value: f.value ?? "", tense: f.tense ?? "", person: f.person ?? 0 })),
    })),
  };
}

export interface ChromeScore {
  heldOut: number;
  heldOutWithCard: number;
  heldOutCards: { id: string; text: string; cards: string[] }[];
  wrongFactsShown: number;
  wrongFactsStatedByModel: number;
  planted: number;
  caughtShown: number;
  falseAlarmsShownOnClean: number;
  answered: number;
  onDevice: number;
  medianSeconds: number | null;
}

export function scoreChrome(): ChromeScore {
  const rows = readFileSync(at("../eval/runs/chrome-2026-11-26.jsonl"), "utf8").split("\n").filter(Boolean).map((l) => JSON.parse(l));
  const gold = JSON.parse(readFileSync(at("../../eval/killtest/sentences.json"), "utf8")) as GoldSet;
  const heldout = JSON.parse(readFileSync(at("../eval/heldout-2026-11-26.json"), "utf8")).sentences as { id: string; text: string }[];
  const lex = new Lexicon(JSON.parse(readFileSync(at("../../lexicon/data/lexicon-fr.json"), "utf8")));
  const kill = rows.filter((r) => r.set === "killtest");
  const held = rows.filter((r) => r.set === "heldout");
  if (kill.length !== gold.sentences.length || held.length !== heldout.length) throw new Error("the run is incomplete");

  const items: RunItem[] = kill.map((row) => {
    const base: RunItem = { id: row.id, latencyMs: row.latencyMs, modelVersion: String(row.inferenceSource), retried: row.retried, toolCalls: [], error: row.error };
    if (!row.output) return base;
    const g = runGate(row.text, toResult(row.output), lex);
    return { ...base, output: g.output, checked: g.checkedOutput, shown: g.shown, check: exportReport(g.report) };
  });
  const run: Run = { mode: "tools_off", model: "Chrome built-in model via Firebase AI Logic ONLY_ON_DEVICE", items };
  const raw = scoreRun(gold, run, "raw");
  const shown = scoreRun(gold, run, "shown");

  const heldOutCards = held.map((row) => {
    const cards = row.output ? runGate(row.text, toResult(row.output), lex).presentation.cards.map((c) => `${c.wrong} -> ${c.right}`) : [];
    return { id: row.id, text: row.text, cards };
  }).filter((r) => r.cards.length > 0);

  return {
    heldOut: held.length,
    heldOutWithCard: heldOutCards.length,
    heldOutCards,
    wrongFactsShown: shown.wrongFacts,
    wrongFactsStatedByModel: raw.wrongFacts,
    planted: gold.sentences.reduce((n, s) => n + s.errors.length, 0),
    caughtShown: shown.caught,
    falseAlarmsShownOnClean: shown.falseAlarmsOnCleanSentences,
    answered: rows.filter((r) => r.output).length,
    onDevice: rows.filter((r) => r.output && r.inferenceSource === "on_device").length,
    medianSeconds: shown.medianLatencyMs === null ? null : Math.round(shown.medianLatencyMs / 100) / 10,
  };
}

if (import.meta.main) {
  const s = scoreChrome();
  console.log([
    `Chrome run 2026-11-26 (${RUN_FILE}), Chrome's built-in model, Firebase AI Logic ONLY_ON_DEVICE, then the dictionary gate`,
    `Correct held-out sentences that got a card: ${s.heldOutWithCard} of ${s.heldOut}`,
    ...s.heldOutCards.map((r) => `  ${r.id} ${r.text} :: ${r.cards.join(" | ")}`),
    `Wrong grammar facts shown: ${s.wrongFactsShown} (the model stated ${s.wrongFactsStatedByModel} on its own)`,
    `Planted mistakes caught: ${s.caughtShown} of ${s.planted}`,
    `False alarms on the 3 correct kill-test sentences: ${s.falseAlarmsShownOnClean}`,
    `Answered on this computer: ${s.onDevice} of ${s.answered} answers (${s.heldOut + 20} sentences)`,
    `Median time per kill-test sentence: ${s.medianSeconds} s`,
  ].join("\n"));
}

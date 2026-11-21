import { test } from "node:test";
import assert from "node:assert/strict";
import { decide, median, scoreLevel, type LevelScore, type ThinkingCheckFile } from "../scripts/thinking.ts";
import type { PlanCheckFile } from "../scripts/plan.ts";

const H = "gemini-4-hydrogen";
const F = "gemini-3.5-flash-lite";
const at = "2026-11-21T17:00:00Z";

const score = (over: Partial<LevelScore>): LevelScore => ({
  level: "default", plans: 3, plansByHydrogen: 0, plansCompleted: 3, sceneAnswered: false, sceneKept: 0, sceneDrafted: 0, sceneMs: null,
  answered: 0, outOf: 4, hydrogenAttempts: 4, hydrogen429: 0, hydrogenTimeouts: 4, hydrogenOtherFailures: 0, hydrogenOkMedianMs: null,
  planMedianMs: 50_000, foreignRules: 0, wrongFacts: 0, countMismatches: 0, barsHold: true, ...over,
});

test("median", () => {
  assert.equal(median([]), null);
  assert.equal(median([3, 1, 2]), 2);
  assert.equal(median([4, 1, 2, 3]), 2.5);
});

test("a level that answers more often, with every bar holding, replaces the default", () => {
  const d = decide([
    score({ level: "default", answered: 1 }),
    score({ level: "LOW", answered: 3, hydrogenTimeouts: 1, hydrogenOkMedianMs: 12_000 }),
    score({ level: "MEDIUM", answered: 2, hydrogenTimeouts: 2, hydrogenOkMedianMs: 20_000 }),
  ]);
  assert.equal(d.inconclusive, false);
  assert.equal(d.level, "LOW");
  assert.deepEqual(d.candidates, ["LOW", "MEDIUM"]);
});

test("a tie in answers goes to the faster level, then to MEDIUM", () => {
  const d = decide([
    score({ level: "default", answered: 0 }),
    score({ level: "LOW", answered: 2, hydrogenOkMedianMs: 9_000 }),
    score({ level: "MEDIUM", answered: 2, hydrogenOkMedianMs: 9_000 }),
  ]);
  assert.equal(d.level, "MEDIUM");
});

test("a failed plan bar or a poor scene draft disqualifies a level", () => {
  const d = decide([
    score({ level: "default", answered: 0 }),
    score({ level: "LOW", answered: 3, barsHold: false, wrongFacts: 1 }),
    score({ level: "MEDIUM", answered: 2, sceneAnswered: true, sceneKept: 3, sceneDrafted: 6 }),
  ]);
  assert.equal(d.level, "default");
  assert.match(d.reason, /key stays ""/);
});

test("equal answers win only when clearly faster", () => {
  const base = score({ level: "default", answered: 2, hydrogenTimeouts: 2, hydrogenOkMedianMs: 20_000 });
  assert.equal(decide([base, score({ level: "LOW", answered: 2, hydrogenOkMedianMs: 16_000 }), score({ level: "MEDIUM", answered: 1 })]).level, "default");
  assert.equal(decide([base, score({ level: "LOW", answered: 2, hydrogenOkMedianMs: 15_000 }), score({ level: "MEDIUM", answered: 1 })]).level, "LOW");
});

test("mostly rate-limited runs are inconclusive and keep the default", () => {
  const d = decide([
    score({ level: "default", hydrogen429: 3, hydrogenTimeouts: 1 }),
    score({ level: "LOW", answered: 1, hydrogen429: 2, hydrogenTimeouts: 1 }),
    score({ level: "MEDIUM", hydrogen429: 2, hydrogenTimeouts: 2 }),
  ]);
  assert.equal(d.inconclusive, true);
  assert.equal(d.level, "default");
});

test("scoreLevel counts hydrogen answers from the plan rows and the scene draft", () => {
  const check: ThinkingCheckFile = {
    rounds: 2, startedAt: at, timeZone: "America/Toronto", planFiles: {}, calls: [],
    plans: [
      { round: 1, position: 2, level: "LOW", startedAt: at, milliseconds: 9_000, model: H, attempts: [{ model: H, outcome: "ok", milliseconds: 9_000 }] },
      { round: 2, position: 1, level: "LOW", startedAt: at, milliseconds: 50_000, model: F, attempts: [{ model: H, outcome: "timeout", milliseconds: 46_000 }, { model: F, outcome: "ok", milliseconds: 4_000 }] },
      { round: 1, position: 1, level: "default", startedAt: at, milliseconds: 5_000, model: F, attempts: [{ model: H, outcome: "http 429", milliseconds: 200 }, { model: F, outcome: "ok", milliseconds: 4_800 }] },
    ],
    scenes: [{ level: "LOW", position: 1, startedAt: at, milliseconds: 30_000, outcome: "ok", drafted: 6, kept: 6 }],
  };
  const plan: PlanCheckFile = { seededAt: at, timeZone: "America/Toronto", ledger: [], runs: [] };
  const s = scoreLevel("LOW", check, plan);
  assert.equal(s.answered, 2);
  assert.equal(s.outOf, 3);
  assert.equal(s.plansByHydrogen, 1);
  assert.equal(s.hydrogenAttempts, 3);
  assert.equal(s.hydrogenTimeouts, 1);
  assert.equal(s.hydrogenOkMedianMs, 19_500);
  assert.equal(s.planMedianMs, 29_500);
  assert.equal(s.barsHold, false, "the exported plan file has no runs, so the plan rows are not all completed");
});

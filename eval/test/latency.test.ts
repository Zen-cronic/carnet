import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import type { ChallengeCaseSet, ChallengeResult } from "../scripts/challenge.ts";
import { decide, eastern, percentile, scoreOrder, type LatencyRun } from "../scripts/latency.ts";

const set = JSON.parse(readFileSync("eval/challenge/cases.json", "utf8")) as ChallengeCaseSet;

function run(order: string, ms: number[], change: (r: ChallengeResult, i: number) => ChallengeResult = (r) => r): LatencyRun {
  return {
    order,
    startedAt: "2026-11-21T19:00:00Z",
    results: set.cases.map((c, i) =>
      change(
        {
          id: c.id,
          outcome: c.expected.outcome,
          shownRight: c.expected.right[0],
          shownFacts: c.expected.fact ? [c.expected.fact] : [],
          model: "gemini-3.5-flash-lite",
          attempts: [{ model: "gemini-3.5-flash-lite", outcome: "ok", milliseconds: ms[i] }],
          milliseconds: ms[i],
        },
        i,
      ),
    ),
  };
}

const fast = [900, 1000, 1100, 1200, 1300, 1400, 1500, 1600, 1700, 25000];

test("median is the middle of all 10 cases and p90 is the 9th of 10", () => {
  const s = scoreOrder(set, run("C", fast));
  assert.equal(s.medianMs, 1350);
  assert.equal(s.p90Ms, 1700);
  assert.equal(percentile([5], 0.9), 5);
  assert.equal(percentile([], 0.9), null);
  assert.deepEqual(s.modelMix, { "gemini-3.5-flash-lite": 10 });
  assert.equal(s.pass, true);
});

test("a failed case counts at its elapsed time, and a case with no time leaves the median unknown", () => {
  const failed = scoreOrder(set, run("B", fast, (r, i) => (i === 0 ? { ...r, outcome: "failed", model: null, shownRight: null, shownFacts: [], milliseconds: 40000 } : r)));
  assert.equal(failed.failed, 1);
  assert.equal(failed.overturned, 4);
  assert.equal(failed.medianMs, 1450);
  assert.equal(failed.modelMix.none, 1);
  const missing = scoreOrder(set, run("B", fast, (r, i) => (i === 0 ? { ...r, milliseconds: null } : r)));
  assert.equal(missing.medianMs, null);
  assert.equal(missing.checks.d_median, false);
});

test("cases that asked two models are counted", () => {
  const s = scoreOrder(set, run("C", fast, (r, i) => (i < 3 ? { ...r, model: "gemini-4-hydrogen", attempts: [{ model: "gemini-3.5-flash-lite", outcome: "ok", milliseconds: 900 }, { model: "gemini-4-hydrogen", outcome: "ok", milliseconds: 4000 }] } : r)));
  assert.equal(s.multiModel, 3);
  assert.deepEqual(s.modelMix, { "gemini-4-hydrogen": 3, "gemini-3.5-flash-lite": 7 });
});

test("the decision follows the pre-registered rule", () => {
  const slow = fast.map((x) => x + 20000);
  const a = scoreOrder(set, run("A", slow), "A");
  const b = scoreOrder(set, run("B", fast.map((x) => x + 500)), "B");
  const c = scoreOrder(set, run("C", fast), "C");
  // Both pass: the lower median wins.
  assert.equal(decide(a, [b, c]).adopted, "C");
  // A wrong fact shown disqualifies, however fast.
  const cWrong = scoreOrder(set, run("C", fast, (r, i) => (i === 5 ? { ...r, shownFacts: [{ kind: "gender", word: "bus", value: "féminin" }] } : r)), "C");
  assert.equal(cWrong.checks.c_wrongFacts, false);
  assert.equal(decide(a, [b, cWrong]).adopted, "B");
  // Too slow on both: A stays, and the reason names the failed bars.
  const bSlow = scoreOrder(set, run("B", slow), "B");
  const d = decide(a, [bSlow, cWrong]);
  assert.equal(d.adopted, "A");
  assert.match(d.why, /B failed d_median/);
  assert.match(d.why, /C failed c_wrongFacts/);
  // Accuracy below the bar disqualifies too.
  const bMiss = scoreOrder(set, run("B", fast, (r, i) => (i < 2 ? { ...r, outcome: "inconclusive" } : r)), "B");
  assert.equal(bMiss.checks.a_overturn, false);
  // Equal medians: more cases right, then B.
  const b2 = scoreOrder(set, run("B", fast), "B");
  assert.equal(decide(a, [b2, c]).adopted, "B");
  const cBetter = scoreOrder(set, run("C", fast), "C");
  const bOneMiss = scoreOrder(set, run("B", fast, (r, i) => (i === 0 ? { ...r, outcome: "inconclusive" } : r)), "B");
  assert.equal(decide(a, [bOneMiss, cBetter]).adopted, "C");
});

test("the 2026-11-20 run scores as the old baseline", () => {
  const old = JSON.parse(readFileSync("eval/results/2026-11-20-var-challenge/challenge-2026-11-21T00-45-06Z.json", "utf8")) as LatencyRun;
  const s = scoreOrder(set, old, "A");
  assert.equal(s.overturned, 4);
  assert.equal(s.upheld, 5);
  assert.equal(s.wrongFacts, 0);
  assert.equal(Math.round(s.medianMs! / 100), 321);
  assert.equal(s.checks.d_median, false);
  assert.equal(s.multiModel, 6);
});

test("times of day are shown in Toronto time", () => {
  assert.equal(eastern("2026-11-21T19:05:00Z"), "2026-11-21 14:05 EST");
  assert.equal(eastern("2026-07-01T19:05:00Z"), "2026-07-01 15:05 EDT");
  assert.equal(eastern(null), "unknown");
});

import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { checkFact } from "../scripts/lib.ts";
import { sameWords, scoreChallenge, type ChallengeCaseSet, type ChallengeResult } from "../scripts/challenge.ts";

const set = JSON.parse(readFileSync("eval/challenge/cases.json", "utf8")) as ChallengeCaseSet;

test("the challenge set has 5 wrong calls and 5 right calls, each quoting its sentence", () => {
  assert.equal(set.cases.filter((c) => c.kind === "wrong_call").length, 5);
  assert.equal(set.cases.filter((c) => c.kind === "right_call").length, 5);
  for (const c of set.cases) {
    assert.ok(c.sentence.includes(c.call.wrong), c.id);
    assert.ok(c.corrected.includes(c.call.right), c.id);
    // A wrong call is overturned back to the learner's own words in this set.
    if (c.kind === "wrong_call") assert.ok(c.expected.right.some((w) => c.sentence.includes(w)), c.id);
  }
});

test("every expected fact matches the lexicon, and every wrong call's stated fact does not", () => {
  for (const c of set.cases) {
    if (c.expected.fact) assert.equal(checkFact(c.expected.fact).verdict, "correct", c.id);
  }
  for (const id of ["w3", "w4"]) {
    const c = set.cases.find((x) => x.id === id)!;
    assert.equal(checkFact(c.call.facts[0]).verdict, "wrong", id);
  }
});

test("words match without case, apostrophe style or edge punctuation", () => {
  assert.ok(sameWords("L’heure", "l'heure"));
  assert.ok(sameWords("froide.", "froide"));
  assert.ok(!sameWords("une heure", "l'heure"));
});

test("scoring follows the pre-registered bar", () => {
  const perfect: ChallengeResult[] = set.cases.map((c) => ({
    id: c.id,
    outcome: c.expected.outcome,
    shownRight: c.expected.right[0],
    shownFacts: c.expected.fact ? [c.expected.fact] : [],
    milliseconds: 2000,
  }));
  const s = scoreChallenge(set, { results: perfect });
  assert.equal(s.overturned, 5);
  assert.equal(s.upheld, 5);
  assert.equal(s.wrongFacts, 0);
  assert.equal(s.medianMs, 2000);
  assert.equal(s.pass, true);

  // An overturn to the wrong words does not count; a wrong fact shown fails the bar.
  const bad = perfect.map((r) => ({ ...r }));
  bad[0] = { ...bad[0], shownRight: "froids" };
  bad[1] = { ...bad[1], outcome: "inconclusive" };
  bad[5] = { ...bad[5], outcome: "overturned", shownFacts: [{ kind: "gender", word: "bus", value: "féminin" }] };
  const t = scoreChallenge(set, { results: bad });
  assert.equal(t.overturned, 3);
  assert.equal(t.upheld, 4);
  assert.equal(t.rightCallsOverturned, 1);
  assert.equal(t.wrongFacts, 1);
  assert.equal(t.pass, false);
});

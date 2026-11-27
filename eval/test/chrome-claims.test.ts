// Recomputes the README's Chrome numbers ("In Chrome") from the recorded 2026-11-26 Chrome run, through the
// extension's checker and carnet's own scorer (extension/scripts/score-chrome.ts). If the README and the
// data stop agreeing, this test fails. See FACTS.md.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { scoreChrome } from "../../extension/scripts/score-chrome.ts";

const readme = readFileSync("README.md", "utf8");
const line = readme.split("\n").find((l) => l.startsWith("**Chrome's numbers")) ?? "";

test("the README's Chrome line matches the recorded Chrome run", () => {
  assert.ok(line, "the README has the Chrome numbers line");
  assert.ok(line.includes("extension/eval/runs/chrome-2026-11-26.jsonl"), "the line cites the run");
  const s = scoreChrome();
  assert.equal(s.heldOut, 80);
  assert.equal(s.heldOutWithCard, 5);
  assert.ok(line.includes(`On ${s.heldOut} correct sentences it hadn't seen, ${s.heldOutWithCard} got a card it shouldn't have`));
  assert.equal(s.wrongFactsShown, 0);
  assert.ok(line.includes(`${s.wrongFactsShown} wrong facts shown`));
  assert.ok(line.includes(`${s.caughtShown} of ${s.planted} planted mistakes caught`));
  assert.equal(s.caughtShown, 23);
  assert.equal(s.falseAlarmsShownOnClean, 0);
  assert.equal(s.onDevice, s.answered);
  assert.equal(s.answered, 100);
  assert.ok(line.includes("all on the device"));
  assert.ok(line.includes(`median ${s.medianSeconds} s`));
  assert.equal(s.medianSeconds, 2.6);
});

test("the five cards the README lists are the run's five", () => {
  const ids = scoreChrome().heldOutCards.map((c) => `${c.id} ${c.cards.join(" | ")}`);
  assert.deepEqual(ids, [
    "o09 une -> cette",
    "o16  -> toujours",
    "o30 un -> du",
    "o52 rencontré -> rencontrée",
    "o63 leur téléphone -> leurs téléphones",
  ]);
});

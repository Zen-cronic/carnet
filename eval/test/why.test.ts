import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { explanationFacts, itemFromConsole, rowFact, scoreWhy, type WhyRun } from "../scripts/why.ts";

const load = (p: string) => JSON.parse(readFileSync(p, "utf8")) as WhyRun;

test("the 2026-11-19 iPhone runs score as their README states", () => {
  const on = scoreWhy(load("eval/results/2026-11-19-why-hunt/iphone-tools-on.json"));
  const off = scoreWhy(load("eval/results/2026-11-19-why-hunt/iphone-tools-off.json"));
  assert.equal(on.cards, 27);
  assert.equal(off.cards, 27);
  assert.equal(on.visibleOverrides.length, 0);
  assert.deepEqual(off.visibleOverrides.map((o) => o.id), ["d06", "e04"]);
  assert.equal(on.wrongShown.length, 0);
  assert.equal(off.wrongShown.length, 0);
  assert.equal(on.medianWhyMs! < off.medianWhyMs! ? "on faster" : "off faster", "off faster");
  assert.equal(on.toolCalls > 0, true);
  assert.equal(off.toolCalls, 0);
});

test("fact rows are read as the sheet writes them", () => {
  assert.deepEqual(rowFact("arriver takes être in the passé composé"), { kind: "auxiliary", word: "arriver", value: "être" });
  assert.deepEqual(rowFact("bus is masculine"), { kind: "gender", word: "bus", value: "masculine" });
  assert.equal(rowFact("venir: veniez (subjonctif)"), null);
});

test("a wrong fact row on screen fails the run", () => {
  const run: WhyRun = {
    items: [
      {
        id: "x1",
        sentence: "Il a pris la bus.",
        whys: [{ wrong: "la", right: "le", outcome: "done", latencyMs: 1000, shownFacts: [{ text: "bus is feminine", status: "checked" }], explanationShown: false }],
      },
    ],
  };
  const s = scoreWhy(run);
  assert.equal(s.wrongShown.length, 1);
  assert.equal(s.pass, false);
});

test("English and French claims in an explanation are both read", () => {
  const facts = explanationFacts("The noun 'gare' is feminine. In French, the verb 'arriver' takes the auxiliary 'avoir'.");
  assert.ok(facts.some((f) => f.kind === "gender" && f.word === "gare"));
  assert.ok(facts.some((f) => f.kind === "auxiliary" && f.word === "arriver" && f.value === "avoir"));
});

test("console lines become one item", () => {
  const lines = [
    'noise WHY_CHECK {"cards":[{"id":0,"right":"est","source":"model","wrong":"a"}],"chip":"checked","corrected":"Le bus est arrivé.","latencyMs":3000,"modelVersion":"m","sentence":"Le bus a arrivé."}',
    'WHY_RESULT {"card":{"id":0,"right":"est","source":"model","wrong":"a"},"checkedExplanation":"x","explanationShown":false,"hidden":0,"latencyMs":1900,"outcome":"done","overruled":true,"raw":{"correction":"est","explanation":"y","facts":[],"span":"a","type":"other"},"records":[],"retried":false,"sentence":"Le bus a arrivé.","shown":[{"modelSaid":"avoir","status":"corrected","text":"arriver takes être in the passé composé"}],"toolCalls":[]}',
    "WHY_DONE 1",
  ];
  const item = itemFromConsole("e04", "Le bus a arrivé.", lines);
  assert.equal(item.check?.cards, 1);
  assert.equal(item.whys.length, 1);
  assert.equal(scoreWhy({ items: [item] }).visibleOverrides.length, 1);
});

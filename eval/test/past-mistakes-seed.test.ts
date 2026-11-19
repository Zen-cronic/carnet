import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { checkFact, hasPhrase, norm, type GoldFact, type GoldSet } from "../scripts/lib.ts";

interface SeedMistake {
  id: string;
  type: string;
  sentence: string;
  wrong: string;
  right: string;
  rule: string;
  fact: GoldFact;
}

const gold = JSON.parse(readFileSync("eval/killtest/sentences.json", "utf8")) as GoldSet;
const seed = JSON.parse(readFileSync("eval/history/past-mistakes-seed.json", "utf8")) as { mistakes: SeedMistake[] };
const decisive = (f: GoldFact) => norm((f.lemma ?? f.verb) as string);

test("the seed history holds 30 mistakes with unique ids", () => {
  assert.equal(seed.mistakes.length, 30);
  assert.equal(new Set(seed.mistakes.map((m) => m.id)).size, 30);
});

test("every seed fact is confirmed by the lexicon", () => {
  for (const m of seed.mistakes) {
    const f = m.fact;
    const r = checkFact({ kind: f.kind, word: decisive(f), value: f.value, tense: f.tense ?? null, person: f.person ?? null });
    assert.equal(r.verdict, "correct", `${m.id}: ${f.kind} ${decisive(f)}=${f.value} (lexicon: ${r.expected})`);
    assert.ok(m.sentence.includes(m.wrong), `${m.id}: wrong text not in its sentence`);
  }
});

test("the seed reuses no eval sentence and no word that decides a planted error", () => {
  const evalTexts = gold.sentences.map((s) => norm(s.text));
  const evalDecisive = new Set(gold.sentences.flatMap((s) => s.errors.map((e) => decisive(e.fact))));
  for (const m of seed.mistakes) {
    assert.ok(!evalTexts.includes(norm(m.sentence)), `${m.id} reuses an eval sentence`);
    assert.ok(!evalDecisive.has(decisive(m.fact)), `${m.id} is about ${decisive(m.fact)}, which decides a planted error`);
    for (const t of evalTexts) assert.ok(!hasPhrase(t, norm(m.wrong)), `${m.id}: "${m.wrong}" appears in an eval sentence`);
  }
});

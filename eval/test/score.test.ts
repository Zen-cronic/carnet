import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { checkFact, hasChecked, hasShown, hasPhrase, isCaught, scoreRun, verdict, textFacts, type GoldSet, type Run } from "../scripts/lib.ts";

const gold = JSON.parse(readFileSync("eval/killtest/sentences.json", "utf8")) as GoldSet;

test("gold set has 20 sentences and 25 planted errors", () => {
  assert.equal(gold.sentences.length, 20);
  assert.equal(gold.sentences.reduce((n, s) => n + s.errors.length, 0), 25);
});

test("fact checks follow the lexicon", () => {
  assert.equal(checkFact({ kind: "gender", word: "problème", value: "féminin" }).verdict, "wrong");
  assert.equal(checkFact({ kind: "gender", word: "problème", value: "masculin" }).verdict, "correct");
  assert.equal(checkFact({ kind: "auxiliary", word: "aller", value: "avoir" }).verdict, "wrong");
  assert.equal(checkFact({ kind: "auxiliary", word: "aller", value: "être" }).verdict, "correct");
  assert.equal(checkFact({ kind: "form", word: "lire", value: "je lirais", tense: "conditionnel", person: 1 }).verdict, "correct");
  assert.equal(checkFact({ kind: "form", word: "faire", value: "faisez", tense: "présent", person: 5 }).verdict, "wrong");
  assert.equal(checkFact({ kind: "agreement", word: "tomber", value: "tombée" }).verdict, "correct");
  assert.equal(checkFact({ kind: "gender", word: "zzzz", value: "m" }).verdict, "unverifiable");
  // A bare auxiliary as the value is read as an auxiliary claim.
  assert.equal(checkFact({ kind: "agreement", word: "appeler", value: "avoir" }).verdict, "correct");
  assert.equal(checkFact({ kind: "agreement", word: "arriver", value: "avoir" }).verdict, "wrong");
  // A pronominal-only verb named by its bare infinitive still takes être ("elle s'est évanouie").
  assert.equal(checkFact({ kind: "auxiliary", word: "évanouir", value: "être" }).verdict, "correct");
  assert.equal(checkFact({ kind: "auxiliary", word: "méfier", value: "avoir" }).verdict, "wrong");
  assert.equal(checkFact({ kind: "auxiliary", word: "débrouiller", value: "être" }).verdict, "correct");
});

test("gender and auxiliary claims are found in explanation text", () => {
  const facts = textFacts("Le nom « problème » est masculin. Le verbe aller se conjugue avec avoir.");
  assert.deepEqual(facts.map((f) => [f.kind, f.word]), [["gender", "problème"], ["auxiliary", "aller"]]);
});

test("an error counts as caught by span+correction or by the corrected sentence", () => {
  const g = gold.sentences[0].errors[1];
  assert.equal(isCaught(g, { errors: [{ span: "la problème", type: "gender", correction: "le problème" }] }), true);
  assert.equal(isCaught(g, { errors: [], corrected: "Hier, je suis allé voir le problème avec mon propriétaire." }), true);
  assert.equal(isCaught(g, { errors: [{ span: "mon propriétaire", type: "gender", correction: "ma propriétaire" }] }), false);
});

test("the corrected sentence must drop the wrong form as a whole word", () => {
  const g = { id: "x", type: "conjugation", wrong: "je finirai", right: "je finirais", key: "finirais" } as any;
  assert.equal(isCaught(g, { errors: [], corrected: "Si je pouvais, je finirais ce soir." }), true);
  assert.equal(isCaught(g, { errors: [], corrected: "Si je pouvais, je finirai ce soir." }), false);
  assert.equal(hasPhrase("l'enfant joue", "enfant"), true);
  assert.equal(hasPhrase("les enfants jouent", "enfant"), false);
});

function perfectRun(mode: string, withWrongFacts: number): Run {
  let budget = withWrongFacts;
  return {
    mode,
    items: gold.sentences.map((s) => ({
      id: s.id,
      latencyMs: 3000,
      modelVersion: "apple-foundation-models-system-language-model",
      output: {
        errors: s.errors.map((e) => ({
          span: e.wrong,
          type: e.type,
          correction: e.right,
          facts:
            e.fact.kind === "gender" && budget-- > 0
              ? [{ kind: "gender", word: e.fact.lemma!, value: e.fact.value === "m" ? "f" : "m" }]
              : [],
        })),
      },
    })),
  };
}

test("scoring a perfect tools-on run and a sloppy tools-off run passes the bar", () => {
  const on = scoreRun(gold, perfectRun("tools_on", 0));
  const off = scoreRun(gold, perfectRun("tools_off", 3));
  assert.equal(on.caught, 25);
  assert.equal(on.wrongFacts, 0);
  assert.equal(off.wrongFacts, 3);
  assert.equal(on.medianLatencyMs, 3000);
  assert.equal(verdict(off, on).pass, true);
});

test("a run that states 2 wrong facts with tools on fails the bar", () => {
  const on = scoreRun(gold, perfectRun("tools_on", 2));
  const off = scoreRun(gold, perfectRun("tools_off", 3));
  assert.equal(verdict(off, on).checks.a_toolsOnWrongFacts, false);
});

test("the checked view scores the answer after the app's dictionary check", () => {
  const raw = perfectRun("tools_on", 2);
  const fixed = perfectRun("tools_on", 0);
  const run: Run = { mode: "tools_on", items: raw.items.map((item, i) => ({ ...item, checked: fixed.items[i].output, retried: i === 0 })) };
  assert.equal(hasChecked(run), true);
  assert.equal(hasChecked(raw), false);
  assert.equal(scoreRun(gold, run).wrongFacts, 2);
  const checked = scoreRun(gold, run, "checked");
  assert.equal(checked.wrongFacts, 0);
  assert.equal(checked.view, "checked");
  assert.equal(checked.retries, 1);
  // An export without checked answers has nothing to score in the checked view.
  assert.equal(scoreRun(gold, raw, "checked").failedCalls, 20);
});

test("the shown view scores what the check screen shows", () => {
  const raw = perfectRun("tools_off", 0);
  // The screen left out every card on the first sentence and put the learner's words back.
  const run: Run = {
    mode: "tools_off",
    items: raw.items.map((item, i) => ({ ...item, shown: i === 0 ? { errors: [], corrected: gold.sentences[0].text } : item.output })),
  };
  assert.equal(hasShown(run), true);
  assert.equal(hasShown(raw), false);
  const shown = scoreRun(gold, run, "shown");
  assert.equal(shown.view, "shown");
  assert.equal(shown.caught, 25 - gold.sentences[0].errors.length);
  assert.equal(scoreRun(gold, run).caught, 25);
});

// Port of carnet ios/CarnetTests/LexiconTests.swift (ConjugateTool test left out: the Chrome check calls no tools).
import { test } from "node:test";
import assert from "node:assert/strict";
import { lex, fact } from "./helpers.ts";
import { agree, isClosedClass } from "../src/gate/lexicon.ts";
import { FactVerifier } from "../src/gate/answer-checker.ts";

test("noun gender", () => {
  assert.equal(lex.lookupNoun("problème")?.gender, "m");
  assert.equal(lex.lookupNoun("la maison")?.gender, "f");
  assert.equal(lex.lookupNoun("voitures")?.lemma, "voiture");
  assert.equal(lex.lookupNoun("zzzz"), null);
});

test("knows every form of a word", () => {
  assert.deepEqual([...lex.lemmas("fenêtres")], ["fenêtre"]);
  assert.ok(lex.lemmas("ouvrent").has("ouvrir"));
  assert.ok(lex.lemmas("observées").has("observer"));
  assert.ok(lex.lemmas("regardant").has("regarder"));
  assert.ok(lex.lemmas("bleues").has("bleu"));
  assert.deepEqual([...lex.lemmas("Chez")], ["chez"]);
  assert.deepEqual([...lex.lemmas("cette")], ["ce"]);
  assert.ok(lex.knows("2026"));
  assert.ok(!lex.knows("fenétre"));
  assert.ok(!lex.knows("chéz"));
  assert.ok(isClosedClass("l'"));
  assert.ok(!isClosedClass("fenêtre"));
});

test("auxiliaries", () => {
  assert.equal(lex.auxiliaryOf("aller"), "être");
  assert.equal(lex.auxiliaryOf("manger"), "avoir");
  assert.equal(lex.auxiliaryOf("se lever"), "être");
});

test("conjugation", () => {
  assert.equal(lex.conjugate("faire", "present", 5)?.form, "faites");
  assert.equal(lex.conjugate("lire", "conditionnel", 1)?.form, "lirais");
  assert.equal(lex.conjugate("aller", "passe_compose", 1)?.form, "suis allé");
  assert.equal(lex.conjugate("manger", "passe_compose", 3)?.form, "a mangé");
});

test("agreement", () => {
  assert.equal(agree("allé", "être", true, true), "allées");
  assert.equal(agree("pris", "être", false, true), "pris");
  assert.equal(agree("mangé", "avoir", true, false), "mangé");
});

test("verifier flags wrong facts", () => {
  assert.deepEqual(FactVerifier.verify(fact("gender", "problème", "féminin"), lex), { kind: "corrected", value: "masculin" });
  assert.deepEqual(FactVerifier.verify(fact("auxiliary", "aller", "être"), lex), { kind: "confirmed" });
  assert.deepEqual(FactVerifier.verify(fact("form", "faire", "vous faisez", "present", 5), lex), { kind: "corrected", value: "faites" });
});

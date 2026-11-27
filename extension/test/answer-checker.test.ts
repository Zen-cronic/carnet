// Port of carnet ios/CarnetTests/AnswerCheckerTests.swift, every test.
import { test } from "node:test";
import assert from "node:assert/strict";
import { lex, fact } from "./helpers.ts";
import { AnswerChecker, FactVerifier, type GrammarFact, type Mistake } from "../src/gate/answer-checker.ts";

const rule = (f: GrammarFact) => FactVerifier.verify(f, lex);
const C = { kind: "confirmed" }, U = { kind: "unverifiable" }, X = { kind: "contradicted" };
const corr = (value: string) => ({ kind: "corrected", value });
const m = (facts: GrammarFact[], span = "", correction = ""): Mistake => ({ span, type: "other", facts, correction, explanation: "" });

test("noun gender", () => {
  assert.deepEqual(rule(fact("gender", "lune", "masculin")), corr("féminin"));
  assert.deepEqual(rule(fact("gender", "soleil", "masculin")), C);
  assert.deepEqual(rule(fact("gender", "fenêtres", "m")), corr("féminin"));
  assert.deepEqual(rule(fact("gender", "la clé", "feminine")), C);
  assert.deepEqual(rule(fact("gender", "zzzz", "masculin")), U);
  assert.deepEqual(rule(fact("gender", "cahier", "le")), U);
});

test("double gender nouns are never corrected", () => {
  assert.deepEqual(rule(fact("gender", "livre", "masculin")), C);
  assert.deepEqual(rule(fact("gender", "livre", "féminin")), C);
  assert.deepEqual(rule(fact("gender", "voile", "féminin")), C);
});

test("gender facts are about nouns", () => {
  assert.deepEqual(rule(fact("gender", "heureuse", "masculin")), U);
  assert.deepEqual(rule(fact("gender", "vous", "féminin")), U);
});

test("auxiliary", () => {
  assert.deepEqual(rule(fact("auxiliary", "mourir", "avoir")), corr("être"));
  assert.deepEqual(rule(fact("auxiliary", "finir", "être")), corr("avoir"));
  assert.deepEqual(rule(fact("auxiliary", "entrer", "être")), C);
  assert.deepEqual(rule(fact("auxiliary", "se laver", "avoir")), corr("être"));
  assert.deepEqual(rule(fact("auxiliary", "mort", "avoir")), corr("être"));
  assert.deepEqual(rule(fact("auxiliary", "avoir", "être")), U);
  assert.deepEqual(rule(fact("agreement", "boire", "être")), corr("avoir"));
});

test("verbs that take either auxiliary are never corrected", () => {
  for (const verb of ["monter", "descendre", "rentrer"]) {
    assert.deepEqual(rule(fact("auxiliary", verb, "avoir")), C);
    assert.deepEqual(rule(fact("auxiliary", verb, "être")), C);
  }
});

test("simple tense forms", () => {
  assert.deepEqual(rule(fact("form", "finir", "nous finissez", "présent", 4)), corr("finissons"));
  assert.deepEqual(rule(fact("form", "boire", "vous buvez", "present", 5)), C);
  assert.deepEqual(rule(fact("form", "écrire", "j'écrivais", "imparfait", 1)), C);
  assert.deepEqual(rule(fact("form", "vouloir", "que tu veuilles", "subjonctif", 2)), C);
  assert.deepEqual(rule(fact("form", "vouloir", "que tu veux", "subjonctif", 2)), corr("veuilles"));
  assert.deepEqual(rule(fact("form", "boire", "buvez", "present", 0)), U);
  assert.deepEqual(rule(fact("form", "boire", "buvez", "plus-que-parfait", 5)), U);
});

test("passé composé forms", () => {
  assert.deepEqual(rule(fact("form", "boire", "j'ai buvé", "passé composé", 1)), corr("ai bu"));
  assert.deepEqual(rule(fact("form", "boire", "ai bu", "passé composé", 1)), C);
  assert.deepEqual(rule(fact("form", "entrer", "elle est entrée", "passé composé", 3)), C);
  assert.deepEqual(rule(fact("form", "entrer", "il a entré", "passé composé", 3)), X);
  assert.deepEqual(rule(fact("form", "monter", "a monté", "passé composé", 3)), C);
  assert.deepEqual(rule(fact("form", "monter", "est montée", "passé composé", 3)), C);
});

test("participle agreement", () => {
  assert.deepEqual(rule(fact("agreement", "mourir", "morte")), C);
  assert.deepEqual(rule(fact("agreement", "entrer", "entrés")), C);
  assert.deepEqual(rule(fact("agreement", "entrer", "entrer")), X);
  assert.deepEqual(rule(fact("agreement", "écrire", "écrit")), C);
  assert.deepEqual(rule(fact("agreement", "écrire", "écrites")), U);
  assert.deepEqual(rule(fact("agreement", "heureux", "heureuses")), C);
  assert.deepEqual(rule(fact("agreement", "heureux", "heureuxe")), X);
  assert.deepEqual(rule(fact("agreement", "chanson", "masculin")), corr("féminin"));
});

test("explanation claims", () => {
  const both = m([fact("gender", "lune", "masculin"), fact("auxiliary", "mourir", "avoir")]);
  const [t, records] = AnswerChecker.checkExplanation("Le mot lune est masculin, and mourir se conjugue avec avoir.", 0, both, lex);
  assert.equal(t, "Le mot lune est féminin, and mourir se conjugue avec être.");
  assert.deepEqual(records.map((r) => r.status), ["corrected", "corrected"]);
  const [english] = AnswerChecker.checkExplanation("'Jardin' is feminine here.", 0, m([], "la jardin", "le jardin"), lex);
  assert.equal(english, "'Jardin' is masculine here.");
  const [either, eitherRecords] = AnswerChecker.checkExplanation("Monter uses avoir with an object.", 0, m([], "est monté"), lex);
  assert.equal(either, "Monter uses avoir with an object.");
  assert.deepEqual(eitherRecords.map((r) => r.status), ["confirmed"]);
});

test("explanation claims about other words are left alone", () => {
  const owner = m([fact("gender", "cahiers", "masculin")], "les cahiers");
  const [out, records] = AnswerChecker.checkExplanation("Cahiers is feminine, so the article is feminine.", 0, owner, lex);
  assert.equal(out, "Cahiers is masculine, so the article is feminine.");
  assert.equal(records.length, 1);
});

test("whole answer", () => {
  const answer = {
    corrected: "Elle est morte et nous finissons la chanson.",
    mistakes: [
      { span: "a mort", type: "auxiliary", facts: [fact("auxiliary", "mourir", "avoir"), fact("agreement", "mourir", "mourir")], correction: "est morte", explanation: "Mourir takes être." },
      { span: "le chanson", type: "gender", facts: [fact("gender", "chanson", "féminin"), fact("gender", "zzzz", "m")], correction: "la chanson", explanation: "Le mot chanson est masculin." },
    ],
  };
  const { checked, report } = AnswerChecker.check(answer, lex);
  assert.equal(checked.corrected, answer.corrected);
  assert.deepEqual(checked.mistakes.map((x) => x.correction), ["est morte", "la chanson"]);
  assert.deepEqual(checked.mistakes[0].facts.map((f) => f.value), ["être"]);
  assert.deepEqual(checked.mistakes[1].facts.map((f) => f.value), ["féminin", "m"]);
  assert.equal(checked.mistakes[1].explanation, "Le mot chanson est féminin.");
  assert.equal(report.chip, "corrected_by_dictionary");
  assert.deepEqual([report.confirmed, report.corrected, report.dropped, report.unverified], [2, 2, 1, 1]);
  assert.equal(report.status(1, 1)?.status, "unverified");
  assert.equal(report.status(0, 0)?.dictionary, "être");
  const clean = { corrected: "Le soleil.", mistakes: [{ span: "la soleil", type: "gender", facts: [fact("gender", "soleil", "masculin")], correction: "le soleil", explanation: "" }] };
  assert.equal(AnswerChecker.check(clean, lex).report.chip, "checked");
  assert.equal(AnswerChecker.check({ corrected: "Bonjour.", mistakes: [] }, lex).report.chip, "unchecked");
});

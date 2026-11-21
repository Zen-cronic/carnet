import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { formPreserved, normalize, scorePart, wordEdits, words, type QuestionSet } from "../scripts/speaking.ts";

const set = JSON.parse(readFileSync("eval/speaking/questions.json", "utf8")) as QuestionSet;

test("the question set has 15 questions: 5 est-ce que, 5 inversion, 5 intonation", () => {
  assert.equal(set.questions.length, 15);
  const count = (f: string) => set.questions.filter((q) => q.form.startsWith(f)).length;
  assert.equal(count("est_ce_que"), 5);
  assert.equal(count("inversion"), 5);
  assert.equal(count("intonation"), 5);
  // Each question keeps its own marker, so a perfect transcript preserves every form.
  for (const q of set.questions) assert.ok(formPreserved(q, q.text), q.id);
});

test("normalisation splits elisions, drops hyphens and punctuation, keeps accents", () => {
  assert.equal(normalize("Est-ce qu’il faut réserver ?"), "est ce qu' il faut réserver");
  assert.deepEqual(words("Où ?"), ["où"]);
  assert.notEqual(normalize("où"), normalize("ou"));
});

test("word edits count substitutions, insertions and deletions", () => {
  assert.equal(wordEdits(["a", "b", "c"], ["a", "b", "c"]), 0);
  assert.equal(wordEdits(["a", "b", "c"], ["a", "x", "c"]), 1);
  assert.equal(wordEdits(["a", "b", "c"], ["a", "c"]), 1);
  assert.equal(wordEdits(["a", "b"], ["a", "b", "d", "e"]), 2);
});

test("question forms follow the pre-registered markers", () => {
  const q = (id: string) => set.questions.find((x) => x.id === id)!;
  assert.ok(formPreserved(q("q06"), "avez vous des places libres samedi soir"));
  assert.ok(!formPreserved(q("q06"), "vous avez des places libres samedi soir ?"));
  assert.ok(formPreserved(q("q13"), "Vous livrez à domicile ?"));
  assert.ok(!formPreserved(q("q13"), "Vous livrez à domicile."));
  assert.ok(!formPreserved(q("q12"), "Tu veux qu'on se retrouve ou pour réviser ?"));
});

test("a perfect run passes and an empty one fails every bar", () => {
  const perfect = scorePart(set, { engine: "x", locale: "fr-CA", voice: "Amelie", clips: set.questions.map((q) => ({ id: q.id, transcript: q.text, latencyMs: 800 })) });
  assert.equal(perfect.wer, 0);
  assert.equal(perfect.passes?.all, true);
  const empty = scorePart(set, { engine: "x", locale: "fr-CA", voice: "Amelie", clips: set.questions.map((q, i) => ({ id: q.id, transcript: "", latencyMs: i === 0 ? 900 : null, error: i === 0 ? null : "timeout" })) });
  assert.equal(empty.wer, 1);
  assert.deepEqual(empty.passes, { wer: false, form: false, latency: true, all: false });
  const missing = scorePart(set, { engine: "x", locale: "fr-CA", voice: "Amelie", unavailable: "no on-device model", clips: [] });
  assert.equal(missing.passes, null);
  const neverRan = scorePart(set, { engine: "x", locale: "fr-CA", voice: "Amelie", clips: set.questions.map((q) => ({ id: q.id, transcript: "", latencyMs: null, error: "no audio format" })) });
  assert.equal(neverRan.passes, null);
  assert.match(neverRan.unavailable!, /every clip failed: no audio format/);
});

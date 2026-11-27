// Voice input: how a transcript is compared with what was said (word error rate, exact, usable), how two
// transcripts are compared, and the voice test set's scoring.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { normaliseWords, wordEdits, scoreTranscript, agreement, frenchNumber } from "../src/chat/words.ts";
import { summarise, keepsMistake, quantile, passesBar, type ClipResult, type Sentence } from "../eval/voice/score.ts";

test("words ignore case, punctuation, curly apostrophes and French spacing", () => {
  assert.deepEqual(normaliseWords("Combien coûte ce sac, s’il vous plaît ?"), ["combien", "coûte", "ce", "sac", "s'il", "vous", "plaît"]);
  assert.deepEqual(normaliseWords("« Merci, à demain ! »"), ["merci", "à", "demain"]);
  assert.deepEqual(normaliseWords("Est-ce que tu viens ?"), ["est", "ce", "que", "tu", "viens"]);
  assert.deepEqual(normaliseWords("  "), []);
});

test("accents count: a missing accent is a different word", () => {
  assert.deepEqual(normaliseWords("Le CAFÉ"), ["le", "café"]);
  assert.equal(scoreTranscript("au marché", "au marche").errors, 1);
});

test("small numbers and clock times written as digits count as the words said", () => {
  assert.equal(frenchNumber(8), "huit");
  assert.equal(frenchNumber(21), "vingt et un");
  assert.equal(frenchNumber(35), "trente-cinq");
  assert.equal(frenchNumber(60), null);
  assert.deepEqual(normaliseWords("à 8h"), ["à", "huit", "heures"]);
  assert.deepEqual(normaliseWords("à 8 heures"), ["à", "huit", "heures"]);
  assert.deepEqual(normaliseWords("à 9h30"), ["à", "neuf", "heures", "trente"]);
  assert.equal(scoreTranscript("On se retrouve devant le café à huit heures ?", "On se retrouve devant le café à 8h.").exact, true);
});

test("word edits count substitutions, insertions and deletions", () => {
  assert.equal(wordEdits([], []), 0);
  assert.equal(wordEdits(["a", "b", "c"], ["a", "b", "c"]), 0);
  assert.equal(wordEdits(["a", "b", "c"], ["a", "x", "c"]), 1);
  assert.equal(wordEdits(["a", "b", "c"], ["a", "c"]), 1);
  assert.equal(wordEdits(["a", "b"], ["a", "b", "c", "d"]), 2);
  assert.equal(wordEdits(["a", "b"], []), 2);
});

test("a transcript is exact, usable with one word wrong, and not usable with two", () => {
  const said = "Je vais au cinéma avec mes amis ce soir.";
  assert.deepEqual(scoreTranscript(said, "je vais au cinéma avec mes amis ce soir"), { words: 9, errors: 0, wer: 0, exact: true, usable: true });
  const one = scoreTranscript(said, "Je vais au cinéma avec mes amies ce soir.");
  assert.equal(one.exact, false);
  assert.equal(one.usable, true);
  assert.equal(one.wer, 1 / 9);
  assert.equal(scoreTranscript(said, "Je vais au cinéma avec mes amies ce matin.").usable, false);
  assert.equal(scoreTranscript(said, "").wer, 1);
});

test("a corrected learner mistake is a wrong word, because the learner didn't say it", () => {
  const said = "Mes amis et moi avons regardé la match à la télévision.";
  assert.equal(scoreTranscript(said, "Mes amis et moi avons regardé le match à la télévision.").errors, 1);
  assert.equal(keepsMistake("la match", "Mes amis et moi avons regardé la match."), true);
  assert.equal(keepsMistake("la match", "Mes amis et moi avons regardé le match."), false);
  assert.equal(keepsMistake("j'ai allé", "J’ai allé au restaurant samedi."), true);
});

test("two transcripts of one recording: agreement runs from 0 to 1", () => {
  assert.equal(agreement("Merci, à demain !", "merci à demain"), 1);
  assert.equal(agreement("", ""), 1);
  assert.equal(agreement("Merci à demain", "Bonjour tout le monde"), 0);
  assert.equal(agreement("Je cherche un pull bleu", "Je cherche un pull vert"), 0.8);
});

test("a run's summary: median WER, usable and exact counts, latency and kept mistakes", () => {
  const sentences = new Map<string, Sentence>([
    ["a", { id: "a", topic: "x", text: "un deux trois quatre" }],
    ["b", { id: "b", topic: "x", text: "je veux un robe", mistake: "un robe" }],
  ]);
  const r = (sentence: string, heard: string, ms: number, error?: string): ClipResult => ({ option: "o", clip: sentence, sentence, voice: "v", condition: "clean", heard, ms, error });
  const s = summarise(sentences, [r("a", "un deux trois quatre", 100), r("a", "un deux six quatre", 200), r("b", "je veux une robe", 300), r("b", "", 0, "boom")]);
  assert.equal(s.clips, 4);
  assert.equal(s.exact, 1);
  assert.equal(s.usable, 3);
  assert.equal(s.errors, 1);
  assert.equal(s.medianWer, 0.25);
  assert.equal(s.p50ms, 200);
  assert.equal(s.mistakeClips, 2);
  assert.equal(s.mistakesKept, 0);
  assert.equal(quantile([1, 2, 3, 4], 0.5), 2.5);
});

test("the bar: median WER at most 10%, 14 in 20 usable on clean audio, 12 in 20 on degraded audio", () => {
  const sum = (medianWer: number, usableShare: number) => ({ clips: 20, medianWer, meanWer: medianWer, exact: 0, usable: 0, usableShare, errors: 0, p50ms: 0, p90ms: 0, mistakesKept: 0, mistakeClips: 0 });
  assert.equal(passesBar(sum(0.1, 0.7), sum(0.2, 0.6)), true);
  assert.equal(passesBar(sum(0.11, 0.9), sum(0, 1)), false);
  assert.equal(passesBar(sum(0, 0.65), sum(0, 1)), false);
  assert.equal(passesBar(sum(0, 1), sum(0, 0.55)), false);
});

test("the voice test set: 20 everyday sentences, five with a learner's mistake that is in the sentence", () => {
  const set = JSON.parse(readFileSync(new URL("../eval/voice/sentences.json", import.meta.url), "utf8")) as { sentences: Sentence[] };
  assert.equal(set.sentences.length, 20);
  assert.equal(new Set(set.sentences.map((s) => s.id)).size, 20);
  const withMistake = set.sentences.filter((s) => s.mistake);
  assert.equal(withMistake.length, 5);
  for (const s of withMistake) assert.ok(keepsMistake(s.mistake!, s.text), s.id);
  for (const s of set.sentences) assert.ok(["school", "work", "shopping", "friends", "going out"].includes(s.topic), s.id);
});

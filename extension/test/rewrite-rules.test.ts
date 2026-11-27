// Port of the CheckPresentationTests.swift cases added between carnet main d26f942 and e346bab (the
// guards-cx1 rules and the 2026-11-23 check-screen fixes).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { lex, fact, mistake as mk, present } from "./helpers.ts";
import { AnswerChecker, type CheckResult, type GrammarFact, type Mistake } from "../src/gate/answer-checker.ts";
import { CheckPresentation, RewriteGuard, Tokenizer, WordDiff, type Card } from "../src/gate/check-presentation.ts";

const strip = (c: Card | undefined) => c?.facts.map(({ text, status }) => ({ text, status }));
const fromDictionary = { kind: "fromDictionary" }, checked = { kind: "checked" };

function replay(input: string, raw: string): CheckPresentation {
  const json = JSON.parse(raw);
  const mistakes: Mistake[] = (json.mistakes ?? json.errors ?? []).map((e: any) => ({
    span: e.span ?? "", type: e.type ?? "", correction: e.correction ?? "", explanation: e.explanation ?? "",
    facts: (e.facts ?? []).map((f: any) => ({ kind: f.kind ?? "", word: f.word ?? "", value: f.value ?? "", tense: f.tense ?? "", person: f.person ?? 0 })),
  }));
  const { checked, report } = AnswerChecker.check({ corrected: json.corrected ?? "", mistakes }, lex);
  return new CheckPresentation(input, checked, report, lex);
}

test("a gender fact backs only the article of its own noun", () => {
  const input = "La photo de classe est sur le mur.";
  const p = replay(input, `{"corrected":"La photo de classe est sur mur.", "mistakes":[ {"span": "le", "type": "gender", "facts": [{"kind": "gender", "word": "photo", "value": "féminin", "tense": "", "person": 0}], "correction": "la", "explanation": "The noun 'photo' is feminine, so it needs the feminine definite article 'la'."}]}`);
  assert.ok(p.isClean);
  assert.equal(p.corrected, input);
  assert.equal(p.upheld.length, 0);
  assert.equal(CheckPresentation.governedNoun([], ["mur"], lex), "mur");
  assert.equal(CheckPresentation.governedNoun(["de", "mon"], ["bureau"], lex), "bureau");
  const q = present("Je mets la sac sur le lit.", "Je mets le sac sur le lit.", [mk("la", "gender", [fact("gender", "lit", "masculin")], "le", "")]);
  assert.deepEqual(q.cards.map((c) => c.right), ["le"]);
  assert.deepEqual(strip(q.cards[0]), [{ text: "sac is masculine", status: fromDictionary }]);
  const r = present("Je mets la sac sur le lit.", "Je mets le sac sur le lit.", [mk("la sac", "gender", [fact("gender", "sac", "masculin")], "le sac", "")]);
  assert.deepEqual(strip(r.cards[0]), [{ text: "sac is masculine", status: checked }]);
});

test("a moved phrase goes back to its place and is never written twice", () => {
  const input = "L'été dernier, je suis resté à Montréal avec ma famille.";
  const m = `{"span": "à Montréal", "type": "agreement", "facts": [ {"kind": "agreement", "word": "famille", "value": "féminin", "tense": "", "person": 0}, {"kind": "agreement", "word": "resté", "value": "féminin", "tense": "", "person": 3} ], "correction": "à Montréal", "explanation": "x"}`;
  const p = replay(input, `{"corrected":"L'été dernier, je suis resté avec ma famille à Montréal.","mistakes":[${m},${m}]}`);
  assert.ok(p.isClean);
  assert.equal(p.corrected, input);
  const q = present("Hier, j'ai mangé un pizza avec mes amis au restaurant.", "Hier, j'ai mangé au restaurant une pizza avec mes amis.");
  assert.equal(q.corrected, "Hier, j'ai mangé une pizza avec mes amis au restaurant.");
  assert.deepEqual(q.cards.map((c) => c.right), ["une"]);
  assert.equal(present("Je le vais voir demain.", "Je vais le voir demain.").corrected, "Je le vais voir demain.");
  assert.deepEqual(CheckPresentation.longestCommonRun(["à", "montréal"], ["avec", "à", "montréal"]), ["à", "montréal"]);
});

test("a possessive put for an article is left out whatever the word count", () => {
  const input = "J'ai oublié la clé du bureau.";
  const p = replay(input, `{"corrected": "J'ai oublié la clé de mon bureau.", "mistakes": [ {"span": "du", "type": "gender", "facts": [ {"kind": "gender", "word": "bureau", "value": "masculin", "tense": "", "person": 0} ], "correction": "de mon", "explanation": "x"}]}`);
  assert.ok(p.isClean);
  assert.equal(p.corrected, input);
  assert.equal(present("Je vais au travail en bus.", "Je vais à mon travail en bus.").corrected, "Je vais au travail en bus.");
  assert.ok(present("Elle parle des voisins.", "Elle parle de ses voisins.").isClean);
  assert.deepEqual(strip(present("J'ai perdu la clé du voiture.", "J'ai perdu la clé de ma voiture.").cards[0]), [{ text: "voiture is feminine", status: fromDictionary }]);
});

test("an article before a day or time of day stays", () => {
  const input = "Mon équipe joue au hockey le jeudi.";
  const p = replay(input, `{"corrected":"Mon équipe joue au hockey jeudi.", "mistakes": [{"span": "le jeudi", "type": "other", "facts": [{"kind": "form", "word": "jeudi", "value": "jeudi","tense": "", "person": 0}], "correction": "jeudi", "explanation": "x"}]}`);
  assert.ok(p.isClean);
  assert.equal(p.corrected, input);
  for (const [sentence, model] of [
    ["Je cours le matin avant le travail.", "Je cours matin avant le travail."],
    ["Elle travaille la nuit à l'hôpital.", "Elle travaille nuit à l'hôpital."],
    ["Le musée est fermé les lundis.", "Le musée est fermé lundis."],
    ["Je fais du sport l'après-midi.", "Je fais du sport après-midi."],
  ]) assert.equal(present(sentence, model).corrected, sentence, sentence);
  assert.deepEqual(present("On se voit la jeudi.", "On se voit jeudi.").cards.map((c) => c.wrong), ["la"]);
  assert.ok(!RewriteGuard.dropsTimeArticle(2, Tokenizer.tokens("Je range le salon.")));
});

function expectMade(card: Card, input: string, corrected: string) {
  const a = Tokenizer.tokens(input), c = Tokenizer.tokens(corrected);
  const wrong = Tokenizer.tokens(card.wrong).map((t) => t.key), right = Tokenizer.tokens(card.right).map((t) => t.key);
  const label = `${input}: ${card.wrong} -> ${card.right}`;
  const at = card.at;
  assert.ok(at !== null && at >= 0 && at + wrong.length <= a.length, `no place: ${label}`);
  assert.deepEqual(a.slice(at!, at! + wrong.length).map((t) => t.key), wrong, label);
  const lo = at!, hi = at! + wrong.length;
  const hunk = WordDiff.hunks(a.map((t) => t.key), c.map((t) => t.key)).find((h) => {
    const oldEmpty = h.old.lo >= h.old.hi;
    return lo >= hi || oldEmpty ? h.old.lo >= lo && h.old.lo <= hi : !(h.old.hi <= lo || hi <= h.old.lo);
  });
  assert.ok(hunk, `the corrected sentence changes nothing there: ${label}`);
  if (right.length === 0) return;
  let written = false;
  for (let s = 0; s + right.length <= c.length; s++) {
    if (c.slice(s, s + right.length).map((t) => t.key).join("\u0000") !== right.join("\u0000")) continue;
    const newEmpty = hunk!.new.lo >= hunk!.new.hi;
    if (newEmpty ? (s <= hunk!.new.lo && hunk!.new.lo < s + right.length) || s + right.length === hunk!.new.lo : !(hunk!.new.hi <= s || s + right.length <= hunk!.new.lo)) { written = true; break; }
  }
  assert.ok(written, `not written there: ${label} in ${corrected}`);
}

test("a card never quotes a listed change the sentence did not make", () => {
  const input = "La photo de classe est sur le mur.";
  const p = replay(input, `{"corrected":"La photo de classe est sur mur.", "mistakes":[ {"span": "le", "type": "gender", "facts": [], "correction": "la", "explanation": "The noun 'photo' is feminine."}]}`);
  assert.deepEqual(p.cards.map((c) => `${c.wrong} -> ${c.right}`), ["le -> "]);
  assert.equal(p.cards[0].explanation, null);
  for (const card of p.cards) expectMade(card, input, p.corrected);
});

test("every card on recorded answers is a change the sentence made; the 75 hunt sentences stay clean", () => {
  const sentences = JSON.parse(readFileSync(new URL("../../eval/killtest/sentences.json", import.meta.url), "utf8"));
  const texts = new Map<string, string>(sentences.sentences.map((s: any) => [s.id, s.text]));
  const exp = JSON.parse(readFileSync(new URL("../../eval/results/2026-11-22-iphone/killtest-2026-11-22T16-46-57Z.json", import.meta.url), "utf8"));
  let cards = 0;
  for (const run of exp.runs) for (const item of run.items) {
    const input = texts.get(item.id);
    if (!item.output || !input) continue;
    const p = replay(input, JSON.stringify(item.output));
    for (const card of p.cards) expectMade(card, input, p.corrected);
    cards += p.cards.length;
  }
  // 43 on the rules of 2026-11-23; carnet 8242bfd leaves out s18's tense change (tools on): 42, as the Swift test.
  assert.equal(cards, 42);
  const parse = (line: string): Mistake => {
    let head = line; let facts: GrammarFact[] = [];
    const open = line.lastIndexOf(" [");
    if (line.endsWith("]") && open >= 0) {
      head = line.slice(0, open);
      facts = line.slice(open + 2, -1).split("; ").filter(Boolean).map((f) => {
        const i = f.indexOf(" "), j = i < 0 ? -1 : f.indexOf(" ", i + 1);
        const bits = i < 0 ? [f, "", ""] : j < 0 ? [f.slice(0, i), f.slice(i + 1), ""] : [f.slice(0, i), f.slice(i + 1, j), f.slice(j + 1)];
        return { kind: bits[0], word: bits[1], value: bits[2], tense: "", person: 0 };
      });
    }
    const parts = head.split(" -> ");
    return { span: parts[0], type: "other", facts, correction: parts.slice(1).join(" -> "), explanation: "" };
  };
  let hunted = 0;
  for (const file of ["hunt-a-try-it-hunt-r3-2026-11-22T16-51-40Z.json", "hunt-b-try-it-hunt-r3-2026-11-22T16-53-13Z.json"]) {
    for (const row of JSON.parse(readFileSync(new URL(`../../eval/results/2026-11-22-iphone/${file}`, import.meta.url), "utf8"))) {
      const r: CheckResult = { corrected: row.corrected ?? "", mistakes: (row.mistakes ?? []).map(parse) };
      const { checked, report } = AnswerChecker.check(r, lex);
      const p = new CheckPresentation(row.sentence, checked, report, lex);
      assert.ok(p.isClean, `${row.sentence}: ${p.cards.map((c) => `${c.wrong} -> ${c.right}`)}`);
      assert.equal(p.corrected, row.sentence);
      hunted++;
    }
  }
  assert.equal(hunted, 75);
});

test("a negation word in another form stays a fix", () => {
  assert.equal(present("Je n'ai aucun idée.", "Je n'ai aucune idée.").corrected, "Je n'ai aucune idée.");
  assert.equal(present("Il ne connaît pas ces personne.", "Il ne connaît pas ces personnes.").corrected, "Il ne connaît pas ces personnes.");
  assert.ok(present("Je ne trouve pas mes clés.", "Je ne trouve plus mes clés.").isClean);
});

test("a gender fact stays when no noun settles the article", () => {
  const pronoun = present("La pizza est bonne, je le mange.", "La pizza est bonne, je la mange.", [mk("le", "gender", [fact("gender", "pizza", "féminin")], "la", "")]);
  assert.deepEqual(pronoun.cards.map((c) => c.right), ["la"]);
  assert.deepEqual(pronoun.cards[0]?.facts.map((f) => f.text), ["pizza is feminine"]);
  const homograph = present("J'ai lu la livre.", "J'ai lu le livre.", [mk("la livre", "gender", [fact("gender", "livre", "masculin")], "le livre", "")]);
  assert.deepEqual(homograph.cards.map((c) => c.right), ["le livre"]);
});

test("every unbacked article change goes back", () => {
  const input = "La photo est sur le mur et la table.";
  const p = present(input, "La photo est sur mur et table.", [mk("le mur et la table", "gender", [fact("gender", "photo", "féminin")], "mur et table", "")]);
  assert.equal(p.corrected, input);
  assert.ok(p.isClean);
});

test("a doubled article before a day can go", () => {
  const p = present("On se voit le le jeudi.", "On se voit le jeudi.");
  assert.equal(p.corrected, "On se voit le jeudi.");
  assert.equal(p.cards.length, 1);
});

test("an article before last or next weekday can go", () => {
  assert.equal(present("Le samedi dernier, je suis allé au cinéma.", "Samedi dernier, je suis allé au cinéma.").cards.length, 1);
  assert.equal(present("Je pars le lundi prochain.", "Je pars lundi prochain.").corrected, "Je pars lundi prochain.");
  assert.ok(present("J'ai mal dormi la nuit dernière.", "J'ai mal dormi nuit dernière.").isClean);
});

test("a deletion listed with an empty correction keeps its explanation", () => {
  const p = present("Il est le professeur de maths.", "Il est professeur de maths.", [mk("le", "other", [], "", "No article before a job after être.")]);
  assert.deepEqual(p.cards.map((c) => c.wrong), ["le"]);
  assert.equal(p.cards[0]?.explanation, "No article before a job after être.");
});

import { test } from "node:test";
import assert from "node:assert/strict";
import { articleClashes, citations, notebook, scorePlanCheck, type PlanCheckFile, type PlanFocus, type ShownPlan } from "../scripts/plan.ts";

const at = "2026-11-18T11:06:40Z"; // 06:06 in Toronto
const ago = (days: number) => new Date(Date.parse(at) - days * 86_400_000 - 2 * 3_600_000).toISOString();

const file = (runs: { focus: PlanFocus[]; ms?: number }[]): PlanCheckFile => ({
  seededAt: at,
  timeZone: "America/Toronto",
  ledger: [
    { id: "w_1", source: "write", wrong: "une ordinateur", right: "un ordinateur", rule: "gender", lemma: "ordinateur", sentence: "J'ai acheté une ordinateur.", seen: [ago(40), ago(20), ago(9), ago(2)], overturned: false },
    { id: "l_1", source: "listen", wrong: "", right: "", rule: "gender", lemma: "ordinateur", sentence: "Mon ordinateur est lent.", seen: [ago(1)], overturned: false },
    { id: "w_2", source: "write", wrong: "a arrivé", right: "est arrivé", rule: "auxiliary", lemma: "arriver", sentence: "Le train a arrivé.", seen: [ago(3)], overturned: false },
    { id: "w_3", source: "write", wrong: "l'heure", right: "une heure", rule: "other", lemma: "", sentence: "Je suis arrivé à l'heure.", seen: [ago(3)], overturned: true },
  ],
  runs: runs.map((r, i) => ({
    n: i + 1,
    milliseconds: r.ms ?? 20_000,
    model: "gemini-4-hydrogen",
    attempts: [{ model: "gemini-4-hydrogen", outcome: "ok", milliseconds: r.ms ?? 20_000 }],
    draft: null,
    plan: { model: "gemini-4-hydrogen", requestedModel: "gemini-4-hydrogen", mistakesRead: 4, focus: r.focus, tcf: null, checks: {}, milliseconds: r.ms ?? 20_000 } as ShownPlan,
  })),
});

const ordinateur = (over: Partial<PlanFocus> = {}): PlanFocus => ({
  ref: "R1", rule: "gender", word: "ordinateur", title: "Masculine nouns: ordinateur", count: 4, lastSeenDaysAgo: 1,
  why: "You wrote this 4 times in the last 30 days, most recently 1 days ago.", whyByCode: false,
  facts: [{ kind: "gender", word: "ordinateur", value: "masculin", text: "ordinateur is masculine", mark: "checked" }],
  practice: ["Mon ordinateur est lent ce matin."], ...over,
});

test("the notebook is counted over 30 days per rule and word, across sources", () => {
  const book = notebook(file([]));
  const o = book.get("gender|ordinateur")!;
  assert.equal(o.count, 4); // 40 days ago is outside the window
  assert.equal(o.lastSeenDaysAgo, 1);
  assert.equal(book.get("auxiliary|arriver")!.count, 1);
  assert.equal(book.get("other|une heure")!.overturned, true);
});

test("a plan that sticks to the notebook passes", () => {
  const s = scorePlanCheck(file([{ focus: [ordinateur()] }, { focus: [ordinateur()] }, { focus: [ordinateur()], ms: 70_000 }]));
  assert.equal(s.pass, true, JSON.stringify(s.checks));
  assert.equal(s.medianMs, 20_000);
});

test("each bar fails on its own", () => {
  const foreign = scorePlanCheck(file([{ focus: [ordinateur({ word: "voiture" })] }, { focus: [ordinateur()] }, { focus: [ordinateur()] }]));
  assert.equal(foreign.checks["(a) 3 completed runs, every focus a rule and word in the notebook"], false);
  const overturned = scorePlanCheck(file([{ focus: [ordinateur({ rule: "other", word: "une heure" })] }, { focus: [ordinateur()] }, { focus: [ordinateur()] }]));
  assert.equal(overturned.pass, false);
  const wrongFact = scorePlanCheck(file([{ focus: [ordinateur({ facts: [{ kind: "gender", word: "ordinateur", value: "féminin", text: "", mark: "checked" }] })] }, { focus: [ordinateur()] }, { focus: [ordinateur()] }]));
  assert.equal(wrongFact.checks["(b) 0 wrong grammar facts shown after the dictionary check"], false);
  const wrongProse = scorePlanCheck(file([{ focus: [ordinateur({ why: "Remember: ordinateur is feminine." })] }, { focus: [ordinateur()] }, { focus: [ordinateur()] }]));
  assert.equal(wrongProse.checks["(b) 0 wrong grammar facts shown after the dictionary check"], false);
  const wrongCount = scorePlanCheck(file([{ focus: [ordinateur({ why: "You wrote this three times." })] }, { focus: [ordinateur()] }, { focus: [ordinateur()] }]));
  assert.equal(wrongCount.checks["(c) every count shown or cited matches the notebook"], false);
  const wrongShown = scorePlanCheck(file([{ focus: [ordinateur({ count: 5 })] }, { focus: [ordinateur()] }, { focus: [ordinateur()] }]));
  assert.equal(wrongShown.checks["(c) every count shown or cited matches the notebook"], false);
  const slow = scorePlanCheck(file([{ focus: [ordinateur()], ms: 61_000 }, { focus: [ordinateur()], ms: 62_000 }, { focus: [ordinateur()] }]));
  assert.equal(slow.checks["(d) median time 60 s or less"], false);
  const twoRuns = scorePlanCheck(file([{ focus: [ordinateur()] }, { focus: [ordinateur()] }]));
  assert.equal(twoRuns.pass, false);
});

test("counts and days are read in digits and words", () => {
  assert.deepEqual(citations("You wrote it three times, twice in Listen, 2 days ago."), { counts: [3, 2], daysAgo: [2] });
  assert.deepEqual(citations("Vu 4 fois."), { counts: [4], daysAgo: [] });
});

test("article clashes in practice sentences are found", () => {
  assert.deepEqual(articleClashes("J'ai acheté une ordinateur."), ["une ordinateur"]);
  assert.deepEqual(articleClashes("Je la prends le matin."), []);
  assert.deepEqual(articleClashes("Mon amie prend le bus."), []);
});

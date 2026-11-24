// Recomputes the README's headline and proof-table numbers from the recorded iPhone run they cite,
// with the same scorer as `npm run eval:score`. If a number in the README stops matching the data,
// this test fails. The claims and their sources are listed in FACTS.md.
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync, readdirSync } from "node:fs";
import { scoreRun, type GoldSet, type Run } from "../scripts/lib.ts";

const RUN = "eval/results/2026-11-22-guards-cx1/iphone-killtest-2026-11-23T03-20-27Z.json";
const gold = JSON.parse(readFileSync("eval/killtest/sentences.json", "utf8")) as GoldSet;
const data = JSON.parse(readFileSync(RUN, "utf8")) as { device: string; runs: Run[] };
const off = data.runs.find((r) => r.mode === "tools_off");
const readme = readFileSync("README.md", "utf8");
const headline = readme.split("\n").find((l) => l.startsWith("**0 wrong grammar facts")) ?? "";
const seconds = (ms: number | null) => (ms === null ? "n/a" : (ms / 1000).toFixed(1));
const planted = gold.sentences.reduce((n, s) => n + s.errors.length, 0);

// The tools-off pass scored as the model wrote it and as the screen showed it. It is scored inside the
// tests, so a run without a tools-off pass fails the test that says so, not the whole file.
function scores() {
  assert.ok(off, "the run has a tools-off pass");
  return { raw: scoreRun(gold, off), shown: scoreRun(gold, off, "shown") };
}

// Whether a line says a phrase with its numbers whole: "stated 3" is not read in "stated 30".
function says(line: string, phrase: string): boolean {
  const escaped = phrase.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  return new RegExp(`(?<![0-9])${escaped}(?![0-9])`).test(line);
}

test("the cited run is an iPhone 17 Pro run of the everyday check", () => {
  assert.equal(data.device, "iPhone iPhone18,1"); // iPhone18,1 is the iPhone 17 Pro
  assert.ok(off, "the run has a tools-off pass");
  assert.ok(headline, "the README starts with the headline line");
  assert.ok(headline.includes(RUN.split("/").slice(0, 3).join("/")), "the headline cites the run's folder");
});

test("a number in the headline is read whole", () => {
  assert.ok(says("on its own stated 3. 19 of 25", "on its own stated 3"));
  assert.ok(!says("on its own stated 30.", "on its own stated 3"));
  assert.ok(!says("10 wrong grammar facts", "0 wrong grammar facts"));
  assert.ok(says("3.3 s median", "3.3 s median"));
  assert.ok(!says("3x3 s median", "3.3 s median"));
});

test("headline: wrong facts shown, against what the model stated alone", () => {
  const { raw, shown } = scores();
  assert.equal(shown.wrongFacts, 0);
  assert.equal(raw.wrongFacts, 3);
  assert.ok(says(headline, `${shown.wrongFacts} wrong grammar facts shown on ${gold.sentences.length} test sentences`));
  assert.ok(says(headline, `on its own stated ${raw.wrongFacts}`));
});

test("headline: planted errors caught and median time", () => {
  const { raw, shown } = scores();
  assert.ok(says(headline, `${shown.caught} of ${planted} planted errors caught`));
  assert.ok(says(headline, `${seconds(shown.medianLatencyMs)} s median per sentence`));
  assert.equal(shown.failedCalls, raw.failedCalls, "the screen view drops no sentence the model answered");
});

test("proof table rows match the run", () => {
  const { raw, shown } = scores();
  const row = (label: string) => readme.split("\n").find((l) => l.startsWith(`| ${label} |`)) ?? "";
  assert.ok(row("Wrong grammar facts stated").includes(`| ${raw.wrongFacts} | **${shown.wrongFacts}** |`));
  assert.ok(row(`Planted errors caught (of ${planted})`).includes(`| ${raw.caught} | **${shown.caught}** |`));
  assert.ok(row("False alarms on the 3 correct sentences").startsWith(`| False alarms on the 3 correct sentences | ${raw.falseAlarmsOnCleanSentences} |`));
  assert.ok(row("False alarms on the 3 correct sentences").includes(`**${shown.falseAlarmsOnCleanSentences}**`));
  assert.ok(row("Median time per sentence, iPhone 17 Pro").includes(`| ${seconds(raw.medianLatencyMs)} s | **${seconds(shown.medianLatencyMs)} s**`));
});

test("every source FACTS.md names exists", () => {
  const facts = readFileSync("FACTS.md", "utf8");
  const paths = [...facts.matchAll(/`((?:eval|ios|lexicon|firestore|docs)\/[^`\s]+)`/g)].map((m) => m[1]);
  assert.ok(paths.length > 0);
  for (const p of paths) assert.ok(existsSync(p), `${p} is missing`);
});

// The headline's disclosure of the failed call, and the proof table's answered row. A failed call is a
// sentence the model gave no usable answer for; the README names each one and says whether it was a
// correct sentence (false alarms are then counted on fewer correct sentences).
test("headline and proof table disclose the calls that failed", () => {
  const { raw, shown } = scores();
  const n = gold.sentences.length;
  const answered = n - shown.failedCalls;
  assert.equal(raw.failedCalls, 1);
  assert.ok(says(headline, `The model answered ${answered} of the ${n} sentences: ${shown.failedCalls} call failed`), "the headline gives answered of total and the failed count");
  const failedIds = gold.sentences.filter((s) => {
    const item = off!.items.find((i) => i.id === s.id);
    return !item || item.error || !item.output;
  });
  for (const s of failedIds) {
    assert.ok(headline.includes(s.id), `the headline names ${s.id}`);
    if (s.errors.length === 0) assert.ok(headline.includes(`${s.id}, one of the 3 correct sentences`), `the headline says ${s.id} is a correct sentence`);
  }
  const row = readme.split("\n").find((l) => l.startsWith(`| Sentences the model answered (of ${n}) |`)) ?? "";
  assert.ok(row.includes(`| ${n - raw.failedCalls} | **${answered}**`), "the proof table's answered row matches the run");
  const facts = readFileSync("FACTS.md", "utf8");
  assert.ok(facts.includes(`| Sentences the model answered | ${answered} of ${n}; ${shown.failedCalls} call failed (${failedIds.map((s) => s.id).join(", ")}`));
});

// "None in 120 correct everyday sentences": 75 on the iPhone and 45 on the Simulator, none of which
// produced a change the dictionary turned down ("Your words were right").
test("the 120 correct everyday sentences are 75 + 45 with no turned-down change", () => {
  const iphone = JSON.parse(readFileSync("eval/results/2026-11-22-iphone/hunt.json", "utf8")) as { sentences: number; errors: number; hitCount: number };
  assert.equal(iphone.sentences, 75);
  assert.equal(iphone.errors, 0);
  assert.equal(iphone.hitCount, 0);
  type Row = { sentence: string; upheld: unknown[] };
  const rounds = ["hunt-round1.json", "hunt-round2.json"].map((f) => JSON.parse(readFileSync(`eval/results/2026-11-21-try-it/${f}`, "utf8")) as Row[]);
  const unique = rounds.map((rows) => new Set(rows.map((r) => r.sentence)).size);
  assert.deepEqual(unique, [25, 20]);
  for (const rows of rounds) for (const r of rows) assert.equal(r.upheld.length, 0, `a change was turned down on "${r.sentence}"`);
  const total = iphone.sentences + unique[0] + unique[1];
  assert.equal(total, 120);
  const facts = readFileSync("FACTS.md", "utf8");
  assert.ok(facts.includes(`${total} = ${iphone.sentences} on the iPhone + ${unique[0] + unique[1]} on the Simulator`));
});

// The overrule the README opens with is a recorded "Why?" answer, quoted word for word.
test("the README's opening overrule is quoted from a recorded run", () => {
  const quote = "arriver takes être in the passé composé. Corrected by dictionary. The model said avoir.";
  const opening = readme.split("\n").find((l) => l.startsWith("**The AI said *arriver* takes *avoir*. The dictionary said *être*.**")) ?? "";
  assert.ok(opening, "the README opens with the overrule");
  assert.ok(opening.includes(quote) && opening.includes("Le bus a arrivé à la gare à huit heures."));
  const run = readFileSync("eval/results/2026-11-22-why-tools-off/README.md", "utf8").split("\n").find((l) => l.startsWith("| e04 |")) ?? "";
  assert.ok(run.includes("Le bus a arrivé à la gare à huit heures.") && run.includes(quote), "row e04 of the why-tools-off run shows the same words");
  assert.ok(existsSync("eval/results/2026-11-22-why-tools-off/sim-why-e04.png"));
});

// What gemini-4-hydrogen did in the recorded runs, recomputed from the files the README cites.
const HYDROGEN = "gemini-4-hydrogen";
type Attempt = { model: string; outcome: string };
const json = (p: string) => JSON.parse(readFileSync(p, "utf8"));

function hydrogenRecord() {
  const seed = "ios/Carnet/Resources/ListeningSeed";
  const packs = readdirSync(seed).filter((d) => existsSync(`${seed}/${d}/manifest.json`)).map((d) => json(`${seed}/${d}/manifest.json`).writer as { model: string; attempts: Attempt[] });
  const plans = (json("eval/results/2026-11-20-weekly-plan/plancheck-2026-11-21T04-09-51Z.json").runs as { attempts: Attempt[] }[]).flatMap((r) => r.attempts);
  const reviews = ["challenge-A-2026-11-21T16-18-23Z.json", "challenge-B-2026-11-21T16-26-33Z.json", "challenge-C-2026-11-21T16-27-49Z.json"].flatMap((f) =>
    (json(`eval/results/2026-11-21-var-latency/${f}`).results as { attempts: Attempt[] }[]).flatMap((r) => r.attempts),
  );
  const thinking = json("eval/results/2026-11-21-thinking-level/thinkingcheck-2026-11-21T16-39-12Z.json").calls as { model: string; error?: string }[];
  const firstReviews = json("eval/results/2026-11-20-var-challenge/challenge-2026-11-21T00-45-06Z.json").results as { model: string }[];
  const h = (xs: Attempt[]) => xs.filter((a) => a.model === HYDROGEN);
  return {
    packs,
    plans: h(plans),
    reviews: h(reviews),
    thinking: thinking.filter((c) => c.model === HYDROGEN),
    firstReviews,
  };
}

test("gemini-4-hydrogen: what the README says it did is what the recorded runs show", () => {
  const r = hydrogenRecord();
  // The four shipped packs: each written by hydrogen on its first and only attempt.
  assert.equal(r.packs.length, 4);
  for (const w of r.packs) {
    assert.equal(w.model, HYDROGEN);
    assert.deepEqual(w.attempts.map((a) => [a.model, a.outcome]), [[HYDROGEN, "ok"]]);
  }
  // The first review test (hydrogen asked first): it answered 4 of the 10 cases.
  assert.equal(r.firstReviews.length, 10);
  assert.equal(r.firstReviews.filter((x) => x.model === HYDROGEN).length, 4);
  // After that: 3 plan calls, 24 review calls and 12 thinking-level calls, none answered.
  assert.equal(r.plans.length, 3);
  assert.equal(r.reviews.length, 24);
  assert.equal(r.thinking.length, 12);
  assert.equal(r.plans.filter((a) => a.outcome === "ok").length + r.reviews.filter((a) => a.outcome === "ok").length, 0);
  assert.ok(r.thinking.every((c) => c.error), "every thinking-level hydrogen call ended in an error");
  const later = r.plans.length + r.reviews.length + r.thinking.length;
  assert.equal(later, 39);
  const line = readme.split("\n").find((l) => l.startsWith("- On the free tier, `gemini-4-hydrogen` rarely answers.")) ?? "";
  assert.ok(says(line, `it wrote all four listening packs that ship in the app`));
  assert.ok(says(line, `answered 4 of the 10 challenge reviews`));
  assert.ok(says(line, `it answered none of the ${later} calls after that: ${r.plans.length} weekly plans`));
  assert.ok(says(line, `${r.reviews.length} review calls`) && says(line, `${r.thinking.length} thinking-level calls`));
  const facts = readFileSync("FACTS.md", "utf8");
  assert.ok(facts.includes(`0 of ${later} calls: ${r.plans.length} plans, ${r.reviews.length} review calls, ${r.thinking.length} thinking-level calls`));
});

test("no line claims gemini-4-hydrogen wrote a plan or a review it didn't", () => {
  // No recorded plan came from hydrogen, so the README may not say one did.
  for (const phrase of ["Planned in the cloud by gemini-4-hydrogen after", "plans come from `gemini-4-hydrogen`", "Reviewed in the cloud by gemini-4-hydrogen"]) {
    assert.ok(!readme.includes(phrase), `the README says "${phrase}"`);
  }
});

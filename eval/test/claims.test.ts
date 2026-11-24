// Recomputes the README's headline and proof-table numbers from the recorded iPhone run they cite,
// with the same scorer as `npm run eval:score`. If a number in the README stops matching the data,
// this test fails. The claims and their sources are listed in FACTS.md.
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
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

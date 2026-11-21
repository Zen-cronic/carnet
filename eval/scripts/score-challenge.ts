// Scores a challenge-review export from the app.
// Usage: node eval/scripts/score-challenge.ts <challenge-<time>.json> [--cases eval/challenge/cases.json] [--out result.json]
import { readFileSync, writeFileSync } from "node:fs";
import { scoreChallenge, CHALLENGE_BAR, type ChallengeCaseSet, type ChallengeRun } from "./challenge.ts";

const args = process.argv.slice(2);
const flag = (name: string) => {
  const i = args.indexOf(name);
  if (i < 0) return undefined;
  const v = args[i + 1];
  args.splice(i, 2);
  return v;
};
const casesPath = flag("--cases") ?? "eval/challenge/cases.json";
const outPath = flag("--out");
if (args.length !== 1) {
  console.error("Usage: npm run eval:score-challenge -- <challenge-<time>.json> [--out result.json]");
  process.exit(2);
}
const set = JSON.parse(readFileSync(casesPath, "utf8")) as ChallengeCaseSet;
const run = JSON.parse(readFileSync(args[0], "utf8")) as ChallengeRun;
const s = scoreChallenge(set, run);

const pad = (x: unknown, n: number) => String(x ?? "").padEnd(n);
console.log(`Project: ${run.project ?? "unknown"}`);
console.log(pad("Case", 6) + pad("Expected", 12) + pad("Outcome", 14) + pad("Words shown", 26) + pad("Pass", 6) + pad("Wrong facts", 13) + pad("Time (s)", 10) + "Model attempts");
for (const c of s.cases) {
  const expected = c.kind === "wrong_call" ? "overturned" : "stands";
  const secs = c.milliseconds === null ? "" : (c.milliseconds / 1000).toFixed(1);
  console.log(pad(c.id, 6) + pad(expected, 12) + pad(c.outcome, 14) + pad(c.shownRight ?? "", 26) + pad(c.pass ? "yes" : "no", 6) + pad(c.wrongFacts.length, 13) + pad(secs, 10) + c.attempts);
}
console.log("");
console.log(`Wrong calls overturned with the right words: ${s.overturned}/5 (bar ≥${CHALLENGE_BAR.overturnMin})`);
console.log(`Right calls upheld: ${s.upheld}/5 (bar ≥${CHALLENGE_BAR.upholdMin})`);
console.log(`Wrong grammar facts shown: ${s.wrongFacts} (bar ${CHALLENGE_BAR.wrongFactsMax})`);
console.log(`Right calls wrongly overturned: ${s.rightCallsOverturned}; inconclusive: ${s.inconclusive}; failed or missing: ${s.failed}`);
console.log(`Cloud facts the dictionary corrected or removed: ${s.gateActions}`);
console.log(`Median challenge time: ${s.medianMs === null ? "n/a" : (s.medianMs / 1000).toFixed(1) + " s"}`);
for (const c of s.cases) for (const w of c.wrongFacts) console.log(`  wrong fact on ${c.id}: ${w.fact.kind} ${w.fact.word}=${w.fact.value} (lexicon: ${w.expected})`);
for (const [k, v] of Object.entries(s.checks)) console.log(`  ${v ? "PASS" : "FAIL"} ${k}`);
console.log(`VERDICT: ${s.pass ? "PASS" : "FAIL"}`);
if (outPath) writeFileSync(outPath, JSON.stringify({ project: run.project, ...s }, null, 2) + "\n");

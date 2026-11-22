// Scores a "Why?" run (eval/scripts/why-run.ts output, or the 2026-11-19 files).
// Usage: node eval/scripts/score-why.ts <run.json> [--out result.json]
import { readFileSync, writeFileSync } from "node:fs";
import { scoreWhy, type WhyRun } from "./why.ts";

const args = process.argv.slice(2);
const at = args.indexOf("--out");
const outPath = at >= 0 ? args.splice(at, 2)[1] : undefined;
if (args.length !== 1) {
  console.error("Usage: npm run eval:score-why -- <run.json> [--out result.json]");
  process.exit(2);
}
const run = JSON.parse(readFileSync(args[0], "utf8")) as WhyRun;
const s = scoreWhy(run);
const secs = (ms: number | null) => (ms === null ? "n/a" : (ms / 1000).toFixed(1) + " s");

console.log(`Run: ${run.why ?? "unknown"} on ${run.device ?? "unknown"} (${run.build ?? "unknown build"})`);
console.log(`Sentences ${s.sentences}, cards ${s.cards}, explained ${s.explained}, failed ${s.failed}`);
console.log(`Wrong grammar facts the model stated (model alone): ${s.modelWrongFacts}`);
console.log(`  of which the dictionary corrected or removed: ${s.caught}`);
console.log(`Wrong grammar facts shown: ${s.wrongShown.length} (bar 0)`);
console.log(`Visible dictionary overrides: ${s.visibleOverrides.length}`);
for (const o of s.visibleOverrides) console.log(`  ${o.id} ${o.change}: ${o.text} (model said ${o.modelSaid})`);
console.log(`Cards showing a confirmed fact: ${s.checkedFactShown}; explanation shown ${s.explanationsShown}, held back ${s.explanationsHeld}`);
console.log(`Tool calls: ${s.toolCalls}`);
console.log(`Median "Why?" time: ${secs(s.medianWhyMs)}; median check time: ${secs(s.medianCheckMs)}`);
for (const w of s.wrongShown) console.log(`  WRONG SHOWN ${w.id} ${w.change} (${w.where}): ${w.fact.kind} ${w.fact.word}=${w.fact.value} (lexicon: ${w.expected})`);
for (const w of s.uncaught) console.log(`  not ruled on (${w.where}) ${w.id} ${w.change}: ${w.fact.kind} ${w.fact.word}=${w.fact.value} (lexicon: ${w.expected})`);
console.log(`Wrong claims in held-back explanation text (behind a tap, labelled as the model's): ${s.wrongInHeldText.length}`);
console.log(`VERDICT: ${s.pass ? "PASS" : "FAIL"}`);
if (outPath) writeFileSync(outPath, JSON.stringify({ why: run.why, device: run.device, build: run.build, ...s }, null, 2) + "\n");

// Scores a weekly-plan check export from the app.
// Usage: node eval/scripts/score-plan.ts <plancheck-<time>.json> [--out result.json]
import { readFileSync, writeFileSync } from "node:fs";
import { scorePlanCheck, PLAN_BAR, type PlanCheckFile } from "./plan.ts";

const args = process.argv.slice(2);
const i = args.indexOf("--out");
const outPath = i >= 0 ? args.splice(i, 2)[1] : undefined;
if (args.length !== 1) {
  console.error("Usage: npm run eval:score-plan -- <plancheck-<time>.json> [--out result.json]");
  process.exit(2);
}
const file = JSON.parse(readFileSync(args[0], "utf8")) as PlanCheckFile;
const s = scorePlanCheck(file);

const pad = (x: unknown, n: number) => String(x ?? "").padEnd(n);
console.log(`Project: ${file.project ?? "unknown"}. Notebook: ${s.mistakes} mistakes in the 30 days before ${file.seededAt} (${file.timeZone}).`);
console.log(pad("Run", 5) + pad("Answered by", 26) + pad("Time (s)", 10) + pad("Focus", 7) + pad("Facts", 7) + pad("Foreign", 9) + pad("Wrong facts", 13) + pad("Count errors", 14) + pad("Raw foreign", 13) + pad("Raw count err", 15) + "Attempts");
for (const r of s.runs) {
  const run = file.runs.find((x) => x.n === r.n)!;
  const model = r.failed ? "failed" : `${r.model}${r.fallback ? " (fallback)" : ""}`;
  console.log(
    pad(r.n, 5) + pad(model, 26) + pad((r.milliseconds / 1000).toFixed(1), 10) + pad(r.items, 7) + pad(r.factsShown, 7) +
    pad(r.foreignRules.length, 9) + pad(r.wrongFacts.length, 13) + pad(r.countMismatches.length, 14) + pad(r.rawForeignRules, 13) +
    pad(r.rawCountMismatches, 15) + run.attempts.map((a) => `${a.model}=${a.outcome} ${(a.milliseconds / 1000).toFixed(1)}s`).join("; "),
  );
}
console.log("");
console.log(`Median time: ${s.medianMs === null ? "n/a" : (s.medianMs / 1000).toFixed(1) + " s"} (bar ${PLAN_BAR.medianMsMax / 1000} s)`);
for (const r of s.runs) {
  for (const f of r.foreignRules) console.log(`  run ${r.n}: focus not in the notebook: ${f}`);
  for (const w of r.wrongFacts) console.log(`  run ${r.n}: wrong fact (${w.where}): ${w.fact.kind} ${w.fact.word}=${w.fact.value} (lexicon: ${w.expected})`);
  for (const c of r.countMismatches) console.log(`  run ${r.n}: ${c.ref} ${c.what} ${c.cited}, notebook ${c.ledger}`);
  for (const p of r.practiceClashes) console.log(`  run ${r.n}: practice sentence pairs an article with a noun of the other gender: ${p} (reported, not in the bar)`);
}
for (const [k, v] of Object.entries(s.checks)) console.log(`  ${v ? "PASS" : "FAIL"} ${k}`);
console.log(`Verdict: ${s.pass ? "PASS" : "FAIL"}`);
if (outPath) writeFileSync(outPath, JSON.stringify(s, null, 2) + "\n");

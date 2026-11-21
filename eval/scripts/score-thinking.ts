// Scores the thinking-level check. Usage:
//   node eval/scripts/score-thinking.ts <thinkingcheck-<time>.json> [--out result.json]
// The three plancheck files it names must sit in the same folder.
import { readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { LEVELS, BAR, decide, fmt, scoreLevel, type ThinkingCheckFile } from "./thinking.ts";
import type { PlanCheckFile } from "./plan.ts";

const args = process.argv.slice(2);
const i = args.indexOf("--out");
const outPath = i >= 0 ? args.splice(i, 2)[1] : undefined;
if (args.length !== 1) {
  console.error("Usage: node eval/scripts/score-thinking.ts <thinkingcheck-<time>.json> [--out result.json]");
  process.exit(2);
}
const check = JSON.parse(readFileSync(args[0], "utf8")) as ThinkingCheckFile;
const scores = LEVELS.map((level) => {
  const name = check.planFiles[level];
  const plan = JSON.parse(readFileSync(join(dirname(args[0]), name), "utf8")) as PlanCheckFile;
  return scoreLevel(level, check, plan);
});
const decision = decide(scores);

const local = (iso: string) => new Date(iso).toLocaleString("en-CA", { timeZone: "America/Toronto", hour12: false }) + " Toronto";
const pad = (x: unknown, n: number) => String(x ?? "").padEnd(n);
console.log(`Project: ${check.project ?? "unknown"}. Started ${local(check.startedAt)}, finished ${check.finishedAt ? local(check.finishedAt) : "?"}.`);
console.log(pad("Level", 9) + pad("Answered", 10) + pad("Plans by H", 12) + pad("Scene", 16) + pad("H 429", 7) + pad("H timeout", 11) + pad("H other", 9) + pad("H ok median", 13) + pad("Plan median", 13) + pad("Wrong facts", 13) + pad("Foreign", 9) + pad("Count err", 11) + "Bars");
for (const s of scores) {
  const scene = s.sceneAnswered ? `ok ${s.sceneKept}/${s.sceneDrafted} ${fmt(s.sceneMs)}` : `no (${check.scenes.find((x) => x.level === s.level)?.outcome ?? "-"})`;
  console.log(pad(s.level, 9) + pad(`${s.answered}/${s.outOf}`, 10) + pad(`${s.plansByHydrogen}/${s.plans}`, 12) + pad(scene, 16) + pad(s.hydrogen429, 7) + pad(s.hydrogenTimeouts, 11)
    + pad(s.hydrogenOtherFailures, 9) + pad(fmt(s.hydrogenOkMedianMs), 13) + pad(fmt(s.planMedianMs), 13) + pad(s.wrongFacts, 13) + pad(s.foreignRules, 9) + pad(s.countMismatches, 11) + (s.barsHold ? "hold" : "FAIL"));
}
console.log("");
for (const p of check.plans) {
  console.log(`  r${p.round}.${p.position} ${pad(p.level, 8)} ${local(p.startedAt)}  ${pad(p.model ?? "failed", 24)} ${(p.milliseconds / 1000).toFixed(1)} s  ${p.attempts.map((a) => `${a.model}=${a.outcome} ${(a.milliseconds / 1000).toFixed(1)}s`).join("; ")}`);
}
for (const s of check.scenes) console.log(`  scene.${s.position} ${pad(s.level, 8)} ${local(s.startedAt)}  ${s.outcome} ${(s.milliseconds / 1000).toFixed(1)} s kept ${s.kept}/${s.drafted}`);
console.log("");
console.log(`HTTP 429 share of hydrogen attempts: ${(decision.share429 * 100).toFixed(0)}% (inconclusive at ${BAR.inconclusive429Share * 100}% or more)`);
console.log(`DECISION: ${decision.inconclusive ? "INCONCLUSIVE" : decision.level} (${decision.reason})`);
if (outPath) writeFileSync(outPath, JSON.stringify({ scores, decision }, null, 2) + "\n");

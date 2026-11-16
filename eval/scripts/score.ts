// Scores exported runs against the gold set and the lexicon.
// Usage: node eval/scripts/score.ts <tools_off.json> <tools_on.json> [--gold eval/killtest/sentences.json] [--out result.json]
// A single file holding { "runs": [run, run] } (the app's export) also works.
import { readFileSync, writeFileSync } from "node:fs";
import { scoreRun, verdict, PASS_BAR, type GoldSet, type Run } from "./lib.ts";

const args = process.argv.slice(2);
const flag = (name: string) => {
  const i = args.indexOf(name);
  if (i < 0) return undefined;
  const v = args[i + 1];
  args.splice(i, 2);
  return v;
};
const goldPath = flag("--gold") ?? "eval/killtest/sentences.json";
const outPath = flag("--out");
const gold = JSON.parse(readFileSync(goldPath, "utf8")) as GoldSet;

const runs: Run[] = [];
for (const p of args) {
  const data = JSON.parse(readFileSync(p, "utf8"));
  if (Array.isArray(data.runs)) runs.push(...data.runs);
  else runs.push(data);
}
const off = runs.find((r) => r.mode === "tools_off");
const on = runs.find((r) => r.mode === "tools_on");
if (!off || !on) {
  console.error("Need one tools_off run and one tools_on run.");
  process.exit(2);
}

const offScore = scoreRun(gold, off);
const onScore = scoreRun(gold, on);
const v = verdict(offScore, onScore);
const table = [
  ["Measure", "Tools off", "Tools on"],
  ["Wrong grammar facts stated", String(offScore.wrongFacts), String(onScore.wrongFacts)],
  ["  structured facts (wrong/total)", `${offScore.structuredFacts.wrong}/${offScore.structuredFacts.total}`, `${onScore.structuredFacts.wrong}/${onScore.structuredFacts.total}`],
  ["  facts in explanation text (wrong/total)", `${offScore.textFacts.wrong}/${offScore.textFacts.total}`, `${onScore.textFacts.wrong}/${onScore.textFacts.total}`],
  [`Planted errors caught (of ${onScore.plantedErrors})`, String(offScore.caught), String(onScore.caught)],
  ["False alarms on correct sentences", String(offScore.falseAlarmsOnCleanSentences), String(onScore.falseAlarmsOnCleanSentences)],
  ["Tool calls", String(offScore.toolCalls), String(onScore.toolCalls)],
  ["Median latency (s)", fmt(offScore.medianLatencyMs), fmt(onScore.medianLatencyMs)],
  ["Answered on device", offScore.onDeviceShare, onScore.onDeviceShare],
  ["Failed calls", String(offScore.failedCalls), String(onScore.failedCalls)],
];
function fmt(ms: number | null) {
  return ms === null ? "n/a" : (ms / 1000).toFixed(1);
}
for (const row of table) console.log(row[0].padEnd(44) + row[1].padEnd(12) + row[2]);
console.log("\nPass bar:", JSON.stringify(PASS_BAR));
for (const [k, ok] of Object.entries(v.checks)) console.log(`  ${ok ? "PASS" : "FAIL"} ${k}`);
console.log(v.pass ? "\nVERDICT: PASS" : "\nVERDICT: FAIL");
if (offScore.wrongFactDetails.length || onScore.wrongFactDetails.length) {
  console.log("\nWrong facts:");
  for (const d of [...offScore.wrongFactDetails.map((x) => ["off", x] as const), ...onScore.wrongFactDetails.map((x) => ["on", x] as const)]) {
    console.log(`  [${d[0]}] ${d[1].sentenceId} ${d[1].source} ${d[1].fact.kind} ${d[1].fact.word}=${d[1].fact.value} (lexicon: ${d[1].expected})`);
  }
}
if (outPath) writeFileSync(outPath, JSON.stringify({ toolsOff: offScore, toolsOn: onScore, verdict: v }, null, 2) + "\n");

// Scores exported runs against the gold set and the lexicon.
// Usage: node eval/scripts/score.ts <tools_off.json> <tools_on.json> [--gold eval/killtest/sentences.json] [--out result.json]
// A single file holding { "runs": [run, run] } (the app's export) also works.
// --off <mode> / --on <mode> pick the two runs to compare by name (default tools_off and tools_on),
// for exports with more variants (for example --on past_mistakes).
import { readFileSync, writeFileSync } from "node:fs";
import { scoreRun, verdict, hasChecked, hasShown, PASS_BAR, type GoldSet, type Run, type RunScore } from "./lib.ts";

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
const offMode = flag("--off") ?? "tools_off";
const onMode = flag("--on") ?? "tools_on";
const gold = JSON.parse(readFileSync(goldPath, "utf8")) as GoldSet;

const runs: Run[] = [];
for (const p of args) {
  const data = JSON.parse(readFileSync(p, "utf8"));
  if (Array.isArray(data.runs)) runs.push(...data.runs);
  else runs.push(data);
}
const off = runs.find((r) => r.mode === offMode);
const on = runs.find((r) => r.mode === onMode);
if (!off || !on) {
  console.error(`Need one ${offMode} run and one ${onMode} run.`);
  process.exit(2);
}

const offScore = scoreRun(gold, off);
const onScore = scoreRun(gold, on);
const v = verdict(offScore, onScore);
// Newer exports also carry the answer after the app's dictionary check. The product is the checked
// tools-on answer; the baseline stays the plain model (raw tools off).
const withChecked = hasChecked(off) && hasChecked(on);
const offChecked = withChecked ? scoreRun(gold, off, "checked") : null;
const onChecked = withChecked ? scoreRun(gold, on, "checked") : null;
const vChecked = onChecked ? verdict(offScore, onChecked) : null;
// Newest exports also carry what the check screen shows (its corrected sentence and cards).
const withShown = hasShown(off) && hasShown(on);
const offShown = withShown ? scoreRun(gold, off, "shown") : null;
const onShown = withShown ? scoreRun(gold, on, "shown") : null;

if (offMode !== "tools_off" || onMode !== "tools_on") console.log(`Comparing ${offMode} (off) with ${onMode} (on).\n`);
const cols: [string, RunScore][] = [["Tools off", offScore], ["Tools on", onScore]];
if (offChecked && onChecked) {
  cols.splice(0, 2, ["Off, raw", offScore], ["On, raw", onScore], ["Off, checked", offChecked], ["On, checked", onChecked]);
}
if (offShown && onShown) cols.push(["Off, shown", offShown], ["On, shown", onShown]);
const rows: [string, (r: RunScore) => string][] = [
  ["Wrong grammar facts stated", (r) => String(r.wrongFacts)],
  ["  structured facts (wrong/total)", (r) => `${r.structuredFacts.wrong}/${r.structuredFacts.total}`],
  ["  facts in explanation text (wrong/total)", (r) => `${r.textFacts.wrong}/${r.textFacts.total}`],
  [`Planted errors caught (of ${onScore.plantedErrors})`, (r) => String(r.caught)],
  ["False alarms on correct sentences", (r) => String(r.falseAlarmsOnCleanSentences)],
  ["Tool calls", (r) => String(r.toolCalls)],
  ["Median latency (s)", (r) => fmt(r.medianLatencyMs)],
  ["Answered on device", (r) => r.onDeviceShare],
  ["Failed calls", (r) => String(r.failedCalls)],
  ["Retried after a decoding failure", (r) => String(r.retries)],
];
function fmt(ms: number | null) {
  return ms === null ? "n/a" : (ms / 1000).toFixed(1);
}
console.log("Measure".padEnd(44) + cols.map(([h]) => h.padEnd(14)).join(""));
for (const [label, get] of rows) console.log(label.padEnd(44) + cols.map(([, r]) => get(r).padEnd(14)).join(""));
console.log("\nPass bar:", JSON.stringify(PASS_BAR));
const show = (title: string, x: ReturnType<typeof verdict>) => {
  console.log(`\n${title}`);
  for (const [k, ok] of Object.entries(x.checks)) console.log(`  ${ok ? "PASS" : "FAIL"} ${k}`);
  console.log(x.pass ? "VERDICT: PASS" : "VERDICT: FAIL");
};
if (vChecked) {
  show("Model alone (raw tools off vs raw tools on):", v);
  show("Product (raw tools off vs checked tools on):", vChecked);
} else {
  show("Tools off vs tools on:", v);
}
const details: [string, RunScore][] = [["off", offScore], ["on", onScore]];
if (offChecked && onChecked) details.push(["off checked", offChecked], ["on checked", onChecked]);
if (offShown && onShown) details.push(["off shown", offShown], ["on shown", onShown]);
if (details.some(([, r]) => r.wrongFactDetails.length)) {
  console.log("\nWrong facts:");
  for (const [tag, r] of details) {
    for (const d of r.wrongFactDetails) {
      console.log(`  [${tag}] ${d.sentenceId} ${d.source} ${d.fact.kind} ${d.fact.word}=${d.fact.value} (lexicon: ${d.expected})`);
    }
  }
}
if (outPath) {
  const out: Record<string, unknown> = { offMode, onMode, toolsOff: offScore, toolsOn: onScore, verdict: v };
  if (offChecked && onChecked && vChecked) out.checked = { toolsOff: offChecked, toolsOn: onChecked, verdict: vChecked };
  if (offShown && onShown) out.shown = { toolsOff: offShown, toolsOn: onShown };
  writeFileSync(outPath, JSON.stringify(out, null, 2) + "\n");
}

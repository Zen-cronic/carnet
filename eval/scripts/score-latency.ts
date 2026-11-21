// Scores the three challenge-review orders from one session and applies the pre-registered decision.
// Usage: node eval/scripts/score-latency.ts <A export> <B export> <C export> [--cases eval/challenge/cases.json] [--out result.json]
import { readFileSync, writeFileSync } from "node:fs";
import { decide, eastern, scoreOrder, LATENCY_BAR, type LatencyRun } from "./latency.ts";
import type { ChallengeCaseSet } from "./challenge.ts";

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
if (args.length !== 3) {
  console.error("Usage: node eval/scripts/score-latency.ts <A export> <B export> <C export> [--out result.json]");
  process.exit(2);
}
const set = JSON.parse(readFileSync(casesPath, "utf8")) as ChallengeCaseSet;
const [a, b, c] = args.map((path, i) => scoreOrder(set, JSON.parse(readFileSync(path, "utf8")) as LatencyRun, "ABC"[i]));
const orders = [a, b, c];
const decision = decide(a, [b, c]);

const secs = (ms: number | null) => (ms === null ? "n/a" : (ms / 1000).toFixed(1) + " s");
const pad = (x: unknown, n: number) => String(x ?? "").padEnd(n);
console.log(pad("Order", 7) + pad("Overturned", 12) + pad("Upheld", 8) + pad("Wrong facts", 13) + pad("Median", 9) + pad("p90", 9) + pad("2+ models", 11) + pad("Started", 22) + "Model mix");
for (const o of orders) {
  const mix = Object.entries(o.modelMix).map(([m, n]) => `${m} ${n}`).join(", ");
  console.log(pad(o.order, 7) + pad(`${o.overturned}/5`, 12) + pad(`${o.upheld}/5`, 8) + pad(o.wrongFacts, 13) + pad(secs(o.medianMs), 9) + pad(secs(o.p90Ms), 9) + pad(o.multiModel, 11) + pad(eastern(o.startedAt), 22) + mix);
}
console.log("");
console.log(`Bars: overturned ≥${LATENCY_BAR.overturnMin}/5, upheld ≥${LATENCY_BAR.upholdMin}/5, wrong facts ${LATENCY_BAR.wrongFactsMax}, median ≤${LATENCY_BAR.medianMsMax / 1000} s`);
for (const o of orders) {
  console.log(`  ${o.order}: ${Object.entries(o.checks).map(([k, v]) => `${v ? "PASS" : "FAIL"} ${k}`).join(", ")} (finished ${eastern(o.finishedAt)})`);
}
console.log(`DECISION: ${decision.adopted} (${decision.why})`);
if (outPath) writeFileSync(outPath, JSON.stringify({ orders, decision }, null, 2) + "\n");

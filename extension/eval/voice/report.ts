// Prints the voice test's tables from eval/voice/runs/*.jsonl, against the bar in README.md.
// Usage: node eval/voice/report.ts [--set supplementary] [--markdown] [<option> …]
import { readFileSync, readdirSync } from "node:fs";
import { resolve } from "node:path";
import { summarise, passesBar, scoreClip, type ClipResult, type Sentence, type Summary } from "./score.ts";

const here = import.meta.dirname;
const args = process.argv.slice(2);
const markdown = args.includes("--markdown");
const setAt = args.indexOf("--set");
const set = setAt >= 0 ? args.splice(setAt, 2)[1] : "main";
const wanted = args.filter((a) => !a.startsWith("--"));
const dir = resolve(here, "runs", set === "main" ? "." : set);
const { sentences } = JSON.parse(readFileSync(resolve(here, "sentences.json"), "utf8")) as { sentences: Sentence[] };
const byId = new Map(sentences.map((s) => [s.id, s]));
const files = readdirSync(dir).filter((f) => f.endsWith(".jsonl")).map((f) => f.replace(/\.jsonl$/, ""));
const options = wanted.length ? wanted : files.sort();

const pct = (x: number) => (Number.isFinite(x) ? `${(x * 100).toFixed(1)}%` : "n/a");
const per20 = (s: Summary) => (s.clips ? `${s.usable}/${s.clips} (${((s.usable / s.clips) * 20).toFixed(1)} of 20)` : "n/a");
const sec = (ms: number) => (Number.isFinite(ms) ? `${(ms / 1000).toFixed(2)} s` : "n/a");

const rows: string[][] = [];
for (const option of options) {
  const results = readFileSync(resolve(dir, `${option}.jsonl`), "utf8").trim().split("\n").filter(Boolean).map((l) => JSON.parse(l) as ClipResult);
  const clean = summarise(byId, results.filter((r) => r.condition === "clean"));
  const noisy = summarise(byId, results.filter((r) => r.condition !== "clean"));
  const all = summarise(byId, results);
  const flagged = results.filter((r) => r.flagged);
  const flagNote = results.some((r) => r.flagged !== undefined)
    ? ` flagged ${flagged.length}, of them not usable ${flagged.filter((r) => !scoreClip(byId.get(r.sentence)!, r).usable).length}; not usable and not flagged ${results.filter((r) => !r.flagged && !scoreClip(byId.get(r.sentence)!, r).usable).length}`
    : "";
  rows.push([
    option,
    pct(clean.medianWer), clean.clips ? pct(clean.meanWer) : "n/a", clean.clips ? `${clean.exact}/${clean.clips}` : "n/a", per20(clean),
    pct(noisy.medianWer), per20(noisy),
    sec(all.p50ms), sec(all.p90ms), `${all.mistakesKept}/${all.mistakeClips}`, String(all.errors),
    !clean.clips ? "n/a" : passesBar(clean, noisy) ? "PASS" : "fail",
  ]);
  if (flagNote) rows[rows.length - 1].push(flagNote.trim());
}
const head = ["option", "clean median WER", "clean mean WER", "clean exact", "clean usable", "noisy median WER", "noisy usable", "latency p50", "latency p90", "mistakes kept", "errors", "bar"];
if (markdown) {
  console.log(`| ${head.join(" | ")} |\n|${head.map(() => "---").join("|")}|`);
  for (const r of rows) console.log(`| ${r.slice(0, head.length).join(" | ")} |`);
} else {
  for (const r of rows) console.log(head.map((h, i) => `${h}: ${r[i]}`).join("  ") + (r[head.length] ? `  ${r[head.length]}` : ""));
}

// Scores a speaking-dictation export from the app (eval/prereg/speaking-2026-11-21.md).
// Usage: node eval/scripts/score-speaking.ts <speaking-<time>.json> [--out result.json]
import { readFileSync, writeFileSync } from "node:fs";
import { scoreSpeaking, SPEAKING_BAR, type QuestionSet, type SpeakingRun } from "./speaking.ts";

const args = process.argv.slice(2);
const i = args.indexOf("--out");
const outPath = i >= 0 ? args.splice(i, 2)[1] : undefined;
if (args.length !== 1) {
  console.error("Usage: npm run eval:score-speaking -- <speaking-<time>.json> [--out result.json]");
  process.exit(2);
}
const set = JSON.parse(readFileSync("eval/speaking/questions.json", "utf8")) as QuestionSet;
const run = JSON.parse(readFileSync(args[0], "utf8")) as SpeakingRun;
const parts = scoreSpeaking(set, run);

const pad = (x: unknown, n: number) => String(x ?? "").padEnd(n);
console.log(`Device: ${run.device ?? "unknown"}`);
console.log(`Bars (primary set, Amélie into fr-CA): WER <= ${SPEAKING_BAR.werMax * 100}%, form >= ${SPEAKING_BAR.formMin}/15, median <= ${SPEAKING_BAR.medianLatencyMsMax / 1000} s`);
console.log(pad("Engine", 22) + pad("Locale", 8) + pad("Voice", 9) + pad("WER", 8) + pad("Form", 7) + pad("?", 5) + pad("Median s", 10) + pad("Errors", 8) + pad("Timings", 9) + "Pass");
for (const p of parts) {
  if (p.unavailable) {
    console.log(pad(p.engine, 22) + pad(p.locale, 8) + pad(p.voice, 9) + `not measurable: ${p.unavailable}`);
    continue;
  }
  const pass = p.passes!;
  const verdict = pass.all ? "PASS" : `fail (${[!pass.wer && "WER", !pass.form && "form", !pass.latency && "latency"].filter(Boolean).join(", ")})`;
  console.log(
    pad(p.engine, 22) + pad(p.locale, 8) + pad(p.voice, 9) + pad(`${(p.wer! * 100).toFixed(1)}%`, 8) + pad(`${p.formPreserved}/15`, 7) + pad(p.questionMarks, 5)
      + pad(p.medianLatencyMs === null ? "" : (p.medianLatencyMs / 1000).toFixed(2), 10) + pad(p.errors, 8) + pad(p.hasWordTimings ? "yes" : "no", 9) + verdict,
  );
}
if (outPath) writeFileSync(outPath, JSON.stringify({ bar: SPEAKING_BAR, device: run.device ?? null, availability: run.availability ?? null, parts }, null, 2) + "\n");

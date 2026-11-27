// Every recorded model answer for Carnet's check, normalized to {input, raw CheckResult}: the iPhone and
// Simulator runs under eval/results/ and the two earlier Chrome runs under extension/eval/runs/. The Swift
// gate (run-oracle.ts) and the TypeScript port both read this one file, so any difference in their output is
// a difference in the gate. Hunt-format rows keep mistakes as "span -> correction [kind word value; ...]" and
// are parsed exactly as the Swift test helper `huntMistake` does.
import { readFileSync, writeFileSync, readdirSync, statSync } from "node:fs";
import { join, relative } from "node:path";

const CARNET = new URL("../../", import.meta.url).pathname;
const RUNS = new URL("../eval/runs/", import.meta.url).pathname;
const gold = JSON.parse(readFileSync(join(CARNET, "eval/killtest/sentences.json"), "utf8"));
const texts = new Map<string, string>(gold.sentences.map((s: any) => [s.id, s.text]));

type Fact = { kind: string; word: string; value: string; tense: string; person: number };
type Mistake = { span: string; type: string; facts: Fact[]; correction: string; explanation: string };
export type Entry = { source: string; id: string; input: string; raw: { corrected: string; mistakes: Mistake[] } };

export function fromOutput(o: any) {
  return {
    corrected: o.corrected ?? "",
    mistakes: (o.errors ?? o.mistakes ?? []).map((e: any) => ({
      span: e.span ?? "", type: e.type ?? "", correction: e.correction ?? "", explanation: e.explanation ?? "",
      facts: (e.facts ?? []).map((f: any) => ({ kind: f.kind ?? "", word: f.word ?? "", value: f.value ?? "", tense: f.tense ?? "", person: f.person ?? 0 })),
    })),
  };
}

function huntMistake(line: string): Mistake {
  let head = line; let facts: Fact[] = [];
  const open = line.lastIndexOf(" [");
  if (line.endsWith("]") && open >= 0) {
    head = line.slice(0, open);
    facts = line.slice(open + 2, line.length - 1).split("; ").filter((x) => x !== "").map((f) => {
      // Swift split(separator: " ", maxSplits: 2, omittingEmptySubsequences: false)
      const bits: string[] = [];
      let rest = f;
      for (let i = 0; i < 2; i++) { const k = rest.indexOf(" "); if (k < 0) break; bits.push(rest.slice(0, k)); rest = rest.slice(k + 1); }
      bits.push(rest);
      const b = [...bits, "", "", ""];
      return { kind: b[0], word: b[1], value: b[2], tense: "", person: 0 };
    });
  }
  const parts = head.split(" -> ");
  return { span: parts[0], type: "other", facts, correction: parts.slice(1).join(" -> "), explanation: "" };
}

function walk(dir: string): string[] {
  return readdirSync(dir).flatMap((n) => { const p = join(dir, n); return statSync(p).isDirectory() ? walk(p) : p.endsWith(".json") ? [p] : []; });
}

/** One recorded Chrome run (one answer per line) as corpus entries. */
export function chromeEntries(file: string, label: string): Entry[] {
  return readFileSync(file, "utf8").split("\n").filter((l) => l.trim()).map((l) => JSON.parse(l)).filter((r) => r.output)
    .map((r) => ({ source: label, id: `${r.set}:${r.id}`, input: r.text, raw: fromOutput(r.output) }));
}

export function buildCorpus(): Entry[] {
  const out: Entry[] = [];
  for (const file of walk(join(CARNET, "eval/results")).sort()) {
    const d = JSON.parse(readFileSync(file, "utf8"));
    const src = "carnet/" + relative(CARNET, file);
    if (d && !Array.isArray(d) && Array.isArray(d.runs)) {
      for (const run of d.runs) for (const item of Array.isArray(run.items) ? run.items : []) {
        if (!item.output || !texts.has(item.id)) continue;
        out.push({ source: src, id: `${run.mode ?? "run"}:${item.id}`, input: texts.get(item.id)!, raw: fromOutput(item.output) });
      }
    } else if (Array.isArray(d) && d.length && typeof d[0] === "object" && "sentence" in d[0]) {
      d.forEach((row: any, i: number) => {
        if (row.error != null) return;
        out.push({ source: src, id: `row${i}`, input: row.sentence, raw: { corrected: row.corrected ?? "", mistakes: (row.mistakes ?? []).map(huntMistake) } });
      });
    }
  }
  for (const day of ["2026-11-22", "2026-11-23"]) out.push(...chromeEntries(join(RUNS, `chrome-${day}.jsonl`), `chrome-${day}`));
  return out;
}

if (import.meta.main) {
  const out = buildCorpus();
  writeFileSync(new URL("./corpus.json", import.meta.url), JSON.stringify(out, null, 1));
  writeFileSync(new URL("./corpus-chrome-2026-11-26.json", import.meta.url), JSON.stringify(chromeEntries(join(RUNS, "chrome-2026-11-26.jsonl"), "chrome-2026-11-26"), null, 1));
  const bySource = new Map<string, number>();
  for (const e of out) bySource.set(e.source, (bySource.get(e.source) ?? 0) + 1);
  for (const [s, n] of bySource) console.log(String(n).padStart(4), s);
  console.log("total", out.length);
}

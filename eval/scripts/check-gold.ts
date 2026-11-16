// Checks every gold fact in the sentence set against the lexicon, so the
// answer key is refereed by published data rather than by us.
// Usage: node eval/scripts/check-gold.ts [eval/killtest/sentences.json]
import { readFileSync } from "node:fs";
import { checkFact, type GoldSet, type ModelFact } from "./lib.ts";

const path = process.argv[2] ?? "eval/killtest/sentences.json";
const gold = JSON.parse(readFileSync(path, "utf8")) as GoldSet;

let total = 0;
let ok = 0;
const problems: string[] = [];
const counts: Record<string, number> = {};
for (const s of gold.sentences) {
  for (const e of s.errors) {
    total += 1;
    counts[e.type] = (counts[e.type] ?? 0) + 1;
    const f = e.fact;
    const asModel: ModelFact = {
      kind: f.kind,
      word: (f.lemma ?? f.verb) as string,
      value: f.value,
      tense: f.tense ?? null,
      person: f.person ?? null,
    };
    const r = checkFact(asModel);
    if (r.verdict === "correct") ok += 1;
    else problems.push(`${e.id}: ${f.kind} ${asModel.word}=${f.value} -> ${r.verdict} (lexicon: ${r.expected ?? "n/a"})`);
    if (!s.text.includes(e.wrong)) problems.push(`${e.id}: wrong text "${e.wrong}" not found in sentence`);
  }
}
const clean = gold.sentences.filter((s) => s.errors.length === 0).length;
console.log(JSON.stringify({ sentences: gold.sentences.length, cleanSentences: clean, plantedErrors: total, byType: counts, goldFactsConfirmed: ok }, null, 2));
if (problems.length) {
  console.error(problems.join("\n"));
  process.exit(1);
}
console.log(`All ${ok}/${total} gold facts confirmed by the lexicon.`);

// Compiles carnet's Swift gate from ios/Carnet (unchanged except that Lexicon.shared reads the lexicon from
// CARNET_LEXICON instead of the app bundle), runs it on oracle/corpus.json and on the 2026-11-26 Chrome run,
// writes the Swift screens to oracle/oracle-out*.json, and compares them with the TypeScript gate the
// extension ships. Needs macOS with Xcode's swiftc.
import { execFileSync } from "node:child_process";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { runGate, exportReport, makeLexicon } from "../src/gate/gate.ts";

const here = new URL(".", import.meta.url).pathname;
const ios = new URL("../../ios/Carnet/", import.meta.url).pathname;
const lexiconPath = new URL("../../lexicon/data/lexicon-fr.json", import.meta.url).pathname;
const build = join(here, ".build");
mkdirSync(build, { recursive: true });

const sources = ["AI/AnswerChecker.swift", "Check/CheckPresentation.swift", "AI/CheckResult.swift", "Lexicon/Lexicon.swift"];
const BUNDLE = `    guard let url = Bundle.main.url(forResource: "lexicon-fr", withExtension: "json") else {
      fatalError("lexicon-fr.json is missing from the app bundle")
    }`;
const PATCH = `    guard let path = ProcessInfo.processInfo.environment["CARNET_LEXICON"] else { fatalError("set CARNET_LEXICON") }
    let url = URL(fileURLWithPath: path)`;
const copies = sources.map((s) => {
  let text = readFileSync(join(ios, s), "utf8");
  if (s.endsWith("Lexicon.swift")) {
    if (!text.includes(BUNDLE)) throw new Error("Lexicon.swift changed: the bundle lookup to patch is not there");
    text = text.replace(BUNDLE, PATCH);
  }
  const out = join(build, s.split("/").at(-1)!);
  writeFileSync(out, text);
  return out;
});
const binary = join(build, "gate-oracle");
execFileSync("swiftc", ["-O", "-o", binary, ...copies, join(here, "main.swift")], { stdio: "inherit" });

const sort = (x: any): any => Array.isArray(x) ? x.map(sort) : x && typeof x === "object" ? Object.fromEntries(Object.keys(x).sort().map((k) => [k, sort(x[k])])) : x;
const canon = (x: unknown) => JSON.stringify(sort(x));
const lex = makeLexicon(JSON.parse(readFileSync(lexiconPath, "utf8")));

let failed = false;
for (const [corpusFile, outFile] of [["corpus.json", "oracle-out.json"], ["corpus-chrome-2026-11-26.json", "oracle-out-chrome-2026-11-26.json"]]) {
  execFileSync(binary, [join(here, corpusFile), join(here, outFile)], { env: { ...process.env, CARNET_LEXICON: lexiconPath }, stdio: "inherit" });
  const corpus = JSON.parse(readFileSync(join(here, corpusFile), "utf8"));
  const oracle = JSON.parse(readFileSync(join(here, outFile), "utf8"));
  let equal = 0;
  const bad: string[] = [];
  corpus.forEach((e: any, i: number) => {
    const g = runGate(e.input, structuredClone(e.raw), lex);
    const o = oracle[i];
    const same = o.id === e.id && canon(g.checkedOutput) === canon(o.checked) && canon(exportReport(g.report)) === canon(o.check) && canon(g.shown) === canon(o.shown);
    if (same) equal++; else bad.push(`${e.source} ${e.id}`);
  });
  console.log(`${corpusFile}: TypeScript gate vs Swift gate, byte-equal ${equal} / ${corpus.length}${bad.length ? `; differ: ${bad.slice(0, 20).join(", ")}` : ""}`);
  if (bad.length) failed = true;
}
process.exitCode = failed ? 1 : 0;

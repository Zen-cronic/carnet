// Parity with carnet's Swift gate: every recorded model answer (oracle/corpus.json: eval/results on the iPhone
// and the Simulator, and the two earlier Chrome runs) gives, through the TypeScript gate the extension ships,
// byte for byte the same checked answer, dictionary report and shown screen as the Swift gate compiled from
// ios/Carnet (oracle/oracle-out.json, written by `npm run oracle`). The same for the 100 answers of the
// 2026-11-26 Chrome run.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { lex } from "./helpers.ts";
import { runGate, exportReport } from "../src/gate/gate.ts";

const load = (name: string) => JSON.parse(readFileSync(new URL(`../oracle/${name}`, import.meta.url), "utf8"));
const sort = (x: any): any => Array.isArray(x) ? x.map(sort) : x && typeof x === "object" ? Object.fromEntries(Object.keys(x).sort().map((k) => [k, sort(x[k])])) : x;
const canon = (x: unknown) => JSON.stringify(sort(x));

function parity(corpus: any[], oracle: any[]): number {
  assert.equal(oracle.length, corpus.length);
  let equal = 0;
  corpus.forEach((e: any, i: number) => {
    const g = runGate(e.input, structuredClone(e.raw), lex);
    assert.equal(oracle[i].id, e.id);
    assert.equal(canon(g.checkedOutput), canon(oracle[i].checked), `${e.source} ${e.id} checked`);
    assert.equal(canon(exportReport(g.report)), canon(oracle[i].check), `${e.source} ${e.id} check`);
    assert.equal(canon(g.shown), canon(oracle[i].shown), `${e.source} ${e.id} shown`);
    equal++;
  });
  return equal;
}

test("every recorded answer gives the Swift gate's checked, check and shown, byte for byte", () => {
  const corpus = load("corpus.json");
  assert.equal(corpus.length, 1737);
  assert.equal(parity(corpus, load("oracle-out.json")), 1737);
});

test("the 100 answers of the 2026-11-26 Chrome run give the Swift gate's screens", () => {
  const corpus = load("corpus-chrome-2026-11-26.json");
  assert.equal(corpus.length, 100);
  assert.equal(parity(corpus, load("oracle-out-chrome-2026-11-26.json")), 100);
});

test("the three false cards of the 2026-11-23 Chrome run are gone on the current rules", () => {
  const corpus = load("corpus.json");
  const rows = corpus.filter((e: any) => e.source === "chrome-2026-11-23" && ["heldout:n54", "heldout:n59", "heldout:n65"].includes(e.id));
  assert.equal(rows.length, 3);
  for (const e of rows) {
    const g = runGate(e.input, structuredClone(e.raw), lex);
    assert.deepEqual(g.shown.errors, [], e.id);
    assert.equal(g.shown.corrected, e.input, e.id);
  }
});

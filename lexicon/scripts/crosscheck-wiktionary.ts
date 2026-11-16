// Compares the built lexicon with the English Wiktionary: noun genders (from
// the MediaWiki API), the verbs that take être (from two Wiktionary
// categories) and verb and adjective forms (from the kaikki.org extraction of
// Wiktionary). Wiktionary is used only as a cross-check; disagreements are
// reviewed by hand and, when Lexique is wrong, fixed in the build script or in
// lexicon/scripts/noun-genders.ts.
//
// Usage:
//   node lexicon/scripts/crosscheck-wiktionary.ts [lexicon.json] [--out report.json]
//     [--only nouns,etre,verbs,adjectives] [--limit N] [--nouns-file kaikki-nouns.jsonl]
//
// Requests are sequential and spaced out: about 120 MediaWiki requests for
// 6000 nouns and one kaikki.org request per verb or adjective. With
// --nouns-file, noun genders are read from the kaikki.org French noun
// download (kaikki.org-dictionary-French-by-pos-noun.jsonl) instead of the
// MediaWiki API, which rate-limits large batches.

import { createReadStream, readFileSync, writeFileSync } from 'node:fs';
import { createInterface } from 'node:readline';
import { resolve } from 'node:path';

const API = 'https://en.wiktionary.org/w/api.php';
const USER_AGENT = 'carnet-lexicon-crosscheck/1.0 (offline French lexicon build)';

function parseArgs(argv: string[]) {
  let lexicon = 'lexicon/data/lexicon-fr.json';
  let out = 'lexicon/.cache/wiktionary-crosscheck.json';
  let limit = Infinity;
  let only = ['nouns', 'etre', 'verbs', 'adjectives'];
  let nounsFile: string | null = null;
  const rest: string[] = [];
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === '--out') out = argv[++i];
    else if (argv[i] === '--limit') limit = Number(argv[++i]);
    else if (argv[i] === '--only') only = argv[++i].split(',');
    else if (argv[i] === '--nouns-file') nounsFile = resolve(argv[++i]);
    else rest.push(argv[i]);
  }
  if (rest[0]) lexicon = rest[0];
  return { lexicon: resolve(lexicon), out: resolve(out), limit, only, nounsFile };
}

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

// GET with retries. Returns null for a 404 (no such page).
async function get(url: URL): Promise<Response | null> {
  for (let attempt = 0; attempt < 8; attempt++) {
    const res = await fetch(url, { headers: { 'user-agent': USER_AGENT } }).catch(() => null);
    if (res?.ok) return res;
    if (res?.status === 404) return null;
    const retryAfter = Number(res?.headers.get('retry-after')) || 0;
    await sleep(Math.max(retryAfter * 1000, Math.min(60000, 2000 * 2 ** attempt)));
  }
  throw new Error(`Request failed: ${url}`);
}

async function api(params: Record<string, string>): Promise<any> {
  const url = new URL(API);
  for (const [k, v] of Object.entries({ format: 'json', formatversion: '2', ...params })) url.searchParams.set(k, v);
  const res = await get(url);
  if (!res) throw new Error(`Wiktionary request failed: ${url}`);
  return res.json();
}

// All kaikki.org entries for a French word (one JSON object per line).
async function kaikki(word: string): Promise<any[]> {
  const url = new URL(`https://kaikki.org/dictionary/French/meaning/${encodeURIComponent(word[0])}/${encodeURIComponent(word.slice(0, 2))}/${encodeURIComponent(word)}.jsonl`);
  const res = await get(url);
  await sleep(300);
  if (!res) return [];
  return (await res.text()).split('\n').filter((l) => l.trim()).map((l) => JSON.parse(l));
}

type Form = { form: string; tags?: string[] };
const realForm = (f: Form) => !f.form.startsWith('/') && !f.form.includes(' ') && f.form !== '-';

const TENSE_TAGS: Record<string, (t: Set<string>) => boolean> = {
  pres: (t) => t.has('present') && t.has('indicative'),
  impf: (t) => t.has('imperfect') && t.has('indicative'),
  fut: (t) => t.has('future') && t.has('indicative') && !t.has('perfect'),
  cond: (t) => t.has('conditional') && !t.has('perfect'),
  subj: (t) => t.has('present') && t.has('subjunctive'),
};
const PERSON_TAGS = [
  ['first-person', 'singular'], ['second-person', 'singular'], ['third-person', 'singular'],
  ['first-person', 'plural'], ['second-person', 'plural'], ['third-person', 'plural'],
];

// The set of accepted spellings for every cell of a verb table.
export function verbForms(entries: any[]): Record<string, Set<string>> {
  const cells: Record<string, Set<string>> = {};
  for (const e of entries) {
    if (e.pos !== 'verb') continue;
    for (const f of (e.forms ?? []) as Form[]) {
      if (!realForm(f)) continue;
      const tags = new Set(f.tags ?? []);
      if (tags.has('multiword-construction') || tags.has('imperative')) continue;
      if (tags.has('participle') && tags.has('past')) (cells.pp ??= new Set()).add(f.form);
      for (const [tense, test] of Object.entries(TENSE_TAGS)) {
        if (!test(tags)) continue;
        PERSON_TAGS.forEach((pt, p) => {
          if (pt.every((x) => tags.has(x))) (cells[`${tense}:${p}`] ??= new Set()).add(f.form);
        });
      }
    }
  }
  return cells;
}

export function adjectiveForms(entries: any[]): Record<string, Set<string>> {
  const cells: Record<string, Set<string>> = {};
  for (const e of entries) {
    if (e.pos !== 'adj') continue;
    for (const f of (e.forms ?? []) as Form[]) {
      if (!realForm(f)) continue;
      const tags = new Set(f.tags ?? []);
      const key = tags.has('feminine') && tags.has('plural') ? 'fp'
        : tags.has('feminine') ? 'fs'
          : tags.has('masculine') && tags.has('plural') ? 'mp'
            : tags.has('plural') && !tags.has('feminine') ? 'mp' : null;
      if (key) (cells[key] ??= new Set()).add(f.form);
    }
  }
  return cells;
}


// Genders named by the noun headword templates in the French section.
export function frenchNounGenders(wikitext: string): string[] {
  const start = wikitext.indexOf('==French==');
  if (start < 0) return [];
  const rest = wikitext.slice(start + 10);
  const end = rest.search(/\n==[^=]/);
  const section = end < 0 ? rest : rest.slice(0, end);
  const genders = new Set<string>();
  for (const m of section.matchAll(/\{\{(fr-noun|head\|fr\|noun)([^}]*)\}\}/g)) {
    const params = m[2].split('|').slice(1);
    const values: string[] = [];
    if (m[1] === 'fr-noun' && params[0] && !params[0].includes('=')) values.push(params[0]);
    for (const p of params) {
      const kv = /^g\d?=(.*)$/.exec(p.trim());
      if (kv) values.push(kv[1]);
    }
    for (const v of values) {
      if (v.startsWith('mf') || v.startsWith('m-f')) { genders.add('m'); genders.add('f'); }
      else if (v.startsWith('m')) genders.add('m');
      else if (v.startsWith('f')) genders.add('f');
    }
  }
  return [...genders].sort();
}

async function categoryMembers(title: string): Promise<string[]> {
  const out: string[] = [];
  let cont: string | undefined;
  do {
    const params: Record<string, string> = { action: 'query', list: 'categorymembers', cmtitle: title, cmlimit: '500' };
    if (cont) params.cmcontinue = cont;
    const j = await api(params);
    for (const m of j.query.categorymembers) if (m.ns === 0) out.push(m.title);
    cont = j.continue?.cmcontinue;
  } while (cont);
  return out;
}

// Genders from the head templates of kaikki.org noun entries.
function addGenders(target: Set<string>, value: string | undefined) {
  if (!value) return;
  if (value.startsWith('mf') || value.startsWith('m-f')) { target.add('m'); target.add('f'); }
  else if (value.startsWith('m')) target.add('m');
  else if (value.startsWith('f')) target.add('f');
}

async function gendersFromFile(file: string, wanted: Set<string>, plurals: Map<string, Set<string>>): Promise<Record<string, string[] | null>> {
  const found = new Map<string, Set<string>>();
  const lines = createInterface({ input: createReadStream(file, 'utf8'), crlfDelay: Infinity });
  for await (const line of lines) {
    if (!line.trim()) continue;
    const e = JSON.parse(line);
    if (e.pos !== 'noun' || e.lang_code !== 'fr' || !wanted.has(e.word?.normalize('NFC'))) continue;
    const g = found.get(e.word.normalize('NFC')) ?? new Set<string>();
    for (const h of e.head_templates ?? []) {
      if (h.name === 'fr-noun') addGenders(g, h.args?.['1']);
      for (const k of ['g', 'g2', 'g3']) addGenders(g, h.args?.[k]);
    }
    found.set(e.word.normalize('NFC'), g);
    const pl = plurals.get(e.word.normalize('NFC')) ?? new Set<string>();
    for (const f of (e.forms ?? []) as Form[]) if (realForm(f) && f.tags?.includes('plural')) pl.add(f.form);
    if (/\(plural (same as singular|unchanged)\)|invariable/.test(e.head_templates?.[0]?.expansion ?? '')) pl.add(e.word);
    plurals.set(e.word.normalize('NFC'), pl);
  }
  const out: Record<string, string[] | null> = {};
  for (const w of wanted) out[w] = found.has(w) ? [...found.get(w)!].sort() : null;
  return out;
}

async function checkNouns(lex: any, limit: number, nounsFile: string | null) {
  const nouns = Object.keys(lex.nouns).slice(0, limit);
  let wk: Record<string, string[] | null> = {};
  const plurals = new Map<string, Set<string>>();
  if (nounsFile) wk = await gendersFromFile(nounsFile, new Set(nouns), plurals);
  for (let i = 0; !nounsFile && i < nouns.length; i += 50) {
    const batch = nouns.slice(i, i + 50);
    let cont: Record<string, string> = {};
    do {
      const j = await api({
        action: 'query', prop: 'revisions', rvprop: 'content', rvslots: 'main',
        redirects: '1', titles: batch.join('|'), ...cont,
      });
      const back = new Map<string, string>();
      for (const n of j.query.normalized ?? []) back.set(n.to, n.from);
      for (const r of j.query.redirects ?? []) back.set(r.to, back.get(r.from) ?? r.from);
      for (const p of j.query.pages) {
        const word = back.get(p.title) ?? p.title;
        const text = p.revisions?.[0]?.slots?.main?.content;
        if (text) wk[word] = frenchNounGenders(text);
        else if (!(word in wk)) wk[word] = null;
      }
      cont = j.continue ?? {};
      await sleep(1500);
    } while (Object.keys(cont).length);
    process.stderr.write(`\rnouns ${Math.min(i + 50, nouns.length)}/${nouns.length}`);
  }
  process.stderr.write('\n');

  let agree = 0;
  const disagree: { word: string; lexicon: string; wiktionary: string }[] = [];
  const noData: string[] = [];
  if (!nounsFile) process.stderr.write('\n');
  for (const word of nouns) {
    const g = lex.nouns[word].g as string;
    const w = wk[word];
    if (!w || w.length === 0) { noData.push(word); continue; }
    const wg = w.length === 2 ? 'mf' : w[0];
    if (wg === g) agree++;
    else disagree.push({ word, lexicon: g, wiktionary: wg });
  }
  console.log(`Nouns checked ${nouns.length}: agree ${agree}, disagree ${disagree.length}, no Wiktionary noun data ${noData.length}`);
  // Plurals (only with --nouns-file).
  let pluralCompared = 0, pluralAgree = 0;
  const pluralDisagree: { word: string; ours: string; wiktionary: string[] }[] = [];
  for (const word of nouns) {
    const ours = lex.nouns[word].pl as string | null;
    const accepted = plurals.get(word);
    if (!ours || !accepted || accepted.size === 0) continue;
    pluralCompared++;
    if (accepted.has(ours)) pluralAgree++;
    else pluralDisagree.push({ word, ours, wiktionary: [...accepted] });
  }
  if (pluralCompared) console.log(`Noun plurals compared ${pluralCompared}: agree ${pluralAgree}, disagree ${pluralDisagree.length}`);
  return { checked: nouns.length, agree, disagree, noData, pluralCompared, pluralAgree, pluralDisagree };
}

async function checkEtre(lex: any) {
  const etreOnly = await categoryMembers('Category:French verbs taking être as auxiliary');
  const either = await categoryMembers('Category:French verbs taking avoir or être as auxiliary');
  const ours = new Set<string>(lex.etreVerbs);
  const verbs = new Set(Object.keys(lex.verbs));
  const report = {
    wiktionaryEtre: etreOnly,
    wiktionaryEither: either,
    oursNotInWiktionary: [...ours].filter((v) => !etreOnly.includes(v) && !either.includes(v)),
    wiktionaryInLexiconNotOurs: [...etreOnly, ...either].filter((v) => verbs.has(v) && !ours.has(v)),
    auxDiffers: [...ours].filter((v) => {
      const a = lex.verbs[v].aux;
      return (etreOnly.includes(v) && a !== 'être') || (either.includes(v) && a !== 'both');
    }).map((v) => ({ verb: v, ours: lex.verbs[v].aux, wiktionary: etreOnly.includes(v) ? 'être' : 'both' })),
  };
  console.log(`être: ${ours.size} listed; not in either Wiktionary category: ${report.oursNotInWiktionary.join(', ') || 'none'}; auxiliary differs: ${report.auxDiffers.map((x) => x.verb).join(', ') || 'none'}`);
  return report;
}

async function checkVerbs(lex: any, limit: number) {
  const verbs = Object.keys(lex.verbs).slice(0, limit);
  const mismatches: { verb: string; cell: string; ours: string; wiktionary: string[]; derived: boolean }[] = [];
  let cells = 0, agree = 0, derivedCells = 0, derivedAgree = 0;
  const noData: string[] = [];
  for (const [i, verb] of verbs.entries()) {
    const wk = verbForms(await kaikki(verb));
    if (!Object.keys(wk).length) { noData.push(verb); continue; }
    const v = lex.verbs[verb];
    const derived = new Set<string>(v.derived ?? []);
    const check = (cell: string, ours: string | null) => {
      const accepted = wk[cell];
      if (!ours || !accepted) return;
      const isDerived = derived.has(cell);
      cells++;
      if (isDerived) derivedCells++;
      if (accepted.has(ours)) { agree++; if (isDerived) derivedAgree++; }
      else mismatches.push({ verb, cell, ours, wiktionary: [...accepted], derived: isDerived });
    };
    check('pp', v.pp);
    for (const tense of ['pres', 'impf', 'fut', 'cond', 'subj']) {
      (v[tense] as (string | null)[]).forEach((f, p) => check(`${tense}:${p}`, f));
    }
    process.stderr.write(`\rverbs ${i + 1}/${verbs.length}`);
  }
  process.stderr.write('\n');
  console.log(`Verb cells compared ${cells}: agree ${agree} (derived ${derivedAgree}/${derivedCells}); mismatches ${mismatches.length}; verbs with no data ${noData.length}`);
  return { verbs: verbs.length, cells, agree, derivedCells, derivedAgree, mismatches, noData };
}

async function checkAdjectives(lex: any, limit: number) {
  const adjectives = Object.keys(lex.adjectives).slice(0, limit);
  const mismatches: { adjective: string; cell: string; ours: string; wiktionary: string[] }[] = [];
  let cells = 0, agree = 0;
  const noData: string[] = [];
  for (const [i, adj] of adjectives.entries()) {
    const wk = adjectiveForms(await kaikki(adj));
    if (!Object.keys(wk).length) { noData.push(adj); continue; }
    const a = lex.adjectives[adj];
    for (const cell of ['fs', 'mp', 'fp']) {
      const accepted = wk[cell];
      if (!a[cell] || !accepted) continue;
      cells++;
      if (accepted.has(a[cell])) agree++;
      else mismatches.push({ adjective: adj, cell, ours: a[cell], wiktionary: [...accepted] });
    }
    process.stderr.write(`\radjectives ${i + 1}/${adjectives.length}`);
  }
  process.stderr.write('\n');
  console.log(`Adjective cells compared ${cells}: agree ${agree}; mismatches ${mismatches.length}; adjectives with no data ${noData.length}`);
  return { adjectives: adjectives.length, cells, agree, mismatches, noData };
}

async function main() {
  const { lexicon, out, limit, only, nounsFile } = parseArgs(process.argv.slice(2));
  const lex = JSON.parse(readFileSync(lexicon, 'utf8'));
  const report: Record<string, unknown> = { lexicon: lex.meta, checkedOn: new Date().toISOString().slice(0, 10) };
  if (only.includes('etre')) report.etre = await checkEtre(lex);
  if (only.includes('verbs')) report.verbs = await checkVerbs(lex, limit);
  if (only.includes('adjectives')) report.adjectives = await checkAdjectives(lex, limit);
  if (only.includes('nouns')) report.nouns = await checkNouns(lex, limit, nounsFile);
  writeFileSync(out, JSON.stringify(report, null, 1));
  console.log(`Report written to ${out}`);
}

if (import.meta.main) await main();

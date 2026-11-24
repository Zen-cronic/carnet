// Builds lexicon/data/lexicon-fr.json from the Lexique 3.83 TSV.
//
// Usage:
//   node lexicon/scripts/build.ts [path/to/Lexique383.tsv] [--out path] [--built YYYY-MM-DD]
//
// The source TSV is not committed (see lexicon/.cache/ and PROVENANCE.md for
// where to download it). Its sha256 is recorded in the output meta so a
// rebuild can be checked against the committed file.

import { createHash } from 'node:crypto';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { completeVerb } from './complete-verb.ts';
import { EXCLUDED_NOUNS, NOUN_GENDER_OVERRIDES } from './noun-genders.ts';

// Selection sizes
const NOUN_LIMIT = 6000;
const ADJECTIVE_LIMIT = 2000;
const VERB_LIMIT = 1000;

const LEXIQUE_URL = 'http://www.lexique.org/databases/Lexique383/Lexique383.zip';

// Verbs whose passé composé takes être in their non-reflexive use.
// Cross-checked against the English Wiktionary categories "French verbs taking
// être as auxiliary" and "French verbs taking avoir or être as auxiliary";
// see PROVENANCE.md for the comparison.
const ETRE_ONLY = [
  'aller', 'venir', 'arriver', 'partir', 'repartir', 'entrer', 'rester',
  'tomber', 'retomber', 'naître', 'renaître', 'mourir', 'devenir',
  'redevenir', 'revenir', 'parvenir', 'intervenir', 'survenir', 'advenir',
  'provenir', 'décéder', 'apparaître', 'réapparaître', 'éclore', 'échoir',
];

// Verbs that take être when intransitive and avoir when they have a direct
// object (or, for demeurer, in the sense "to live somewhere").
const ETRE_OR_AVOIR = [
  'monter', 'remonter', 'descendre', 'redescendre', 'sortir', 'ressortir',
  'rentrer', 'retourner', 'passer', 'repasser', 'demeurer', 'ressusciter',
  'accourir',
];

// Verbs used only in the pronominal form ("s'évanouir", "se méfier"), whose
// passé composé always takes être. Lexique files them under the bare
// infinitive, and a fact can name them that way ("évanouir: être"), so the
// bare entry takes être too. Wiktionary gives them no other sense, or only a
// rare, dated or literary transitive one (attarder, accroupir, réfugier,
// soucier, moquer); "marrer" (to hoe) is another word. Applied to the verbs
// the frequency cut selects; see PROVENANCE.md.
const PRONOMINAL_ONLY = [
  'accroupir', 'agenouiller', 'attarder', 'écrier', 'écrouler', 'efforcer',
  'effondrer', 'emparer', 'enfuir', 'envoler', 'évader', 'évanouir', 'marrer',
  'méfier', 'moquer', 'réfugier', 'soucier', 'souvenir', 'suicider',
];

// Verbs mostly used in the pronominal form (être) that also have a current
// transitive use with avoir ("balader son chien", "débrouiller un fil",
// "acharner les chiens"): either auxiliary can be right.
const PRONOMINAL_OR_TRANSITIVE = ['acharner', 'balader', 'débrouiller'];

// Lemmas Lexique files another verb's forms under. "saurer" (to smoke herring)
// has no attested form of its own: Lexique gives it savoir's futur and
// conditionnel (saurais, saurons, sauriez), so it would claim seven of
// savoir's forms. Left out before the frequency cut, like EXCLUDED_NOUNS; the
// build stops if a selected verb has no attested form of its own, so another
// such lemma has to be decided here by hand.
const EXCLUDED_VERBS = new Set(['saurer']);

// Past participles that Lexique files under another lemma ("plu" is listed
// only under pleuvoir, "éclos" only as an adjective).
const PARTICIPLE_OVERRIDES: Record<string, string> = {
  plaire: 'plu',
  éclore: 'éclos',
};

// Words learners get wrong most often. The build fails if any is missing, so a
// change in selection rules cannot silently drop them.
const REQUIRED_NOUNS = [
  'maison', 'problème', 'voiture', 'idée', 'appartement', 'propriétaire',
  'travail', 'semaine', 'ville', 'pays', 'eau', 'lait', 'fleur', 'page',
  'musée', 'plage', 'journée', 'photo', 'système', 'thème', 'lycée', 'école',
  'chanson',
];
const REQUIRED_VERBS = [
  'aller', 'venir', 'partir', 'arriver', 'rester', 'tomber', 'naître',
  'mourir', 'être', 'avoir', 'faire', 'prendre', 'mettre', 'voir', 'pouvoir',
  'vouloir', 'devoir', 'savoir', 'dire', 'écrire', 'lire', 'manger', 'finir',
  'lever', 'habiter', 'travailler',
];

// Lexique tense codes mapped to the keys used in the output file.
const TENSES: Record<string, string> = {
  'ind:pre': 'pres',
  'ind:imp': 'impf',
  'ind:fut': 'fut',
  'cnd:pre': 'cond',
  'sub:pre': 'subj',
};
const PERSONS = ['1s', '2s', '3s', '1p', '2p', '3p'];

// Endings a real form can have in each tense and person. Lexique has a few
// mis-tagged rows (for example "passer" tagged as a form of "prendre"); a
// candidate whose ending does not fit the slot is discarded.
const ENDINGS: Record<string, RegExp[]> = {
  pres: [/(s|x|e|ai)$/, /(s|x|es|as)$/, /(t|e|a|d|c)$/, /(ons|sommes)$/, /(ez|êtes|dites|faites)$/, /nt$/],
  impf: [/ais$/, /ais$/, /ait$/, /ions$/, /iez$/, /aient$/],
  fut: [/rai$/, /ras$/, /ra$/, /rons$/, /rez$/, /ront$/],
  cond: [/rais$/, /rais$/, /rait$/, /rions$/, /riez$/, /raient$/],
  subj: [/(e|s|ie)$/, /(es|s)$/, /(e|t)$/, /(ions|yons)$/, /(iez|yez)$/, /ent$/],
};

type Row = {
  ortho: string;
  lemme: string;
  cgram: string;
  genre: string;
  nombre: string;
  freqLem: number;
  freqForm: number;
  infover: string;
};

type Gender = 'm' | 'f' | 'mf';
type Noun = { g: Gender; pl: string | null };
type Adjective = {
  ms: string;
  fs: string | null;
  mp: string | null;
  fp: string | null;
  // Forms filled by a regular rule (fp = fs + s; mp = ms + s when ms ends in e;
  // mp = ms when ms ends in s or x).
  derived?: string[];
};
type Table = (string | null)[];
type Verb = {
  aux: 'avoir' | 'être' | 'both';
  pp: string | null;
  pres: Table;
  impf: Table;
  fut: Table;
  cond: Table;
  subj: Table;
  // Cells filled by a regular rule rather than read from the corpus,
  // as "tense:index" (index 0-5 in person order).
  derived?: string[];
};

function parseArgs(argv: string[]) {
  let source = 'lexicon/.cache/Lexique383.tsv';
  let out = 'lexicon/data/lexicon-fr.json';
  let built = new Date().toISOString().slice(0, 10);
  const rest: string[] = [];
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === '--out') out = argv[++i];
    else if (argv[i] === '--built') built = argv[++i];
    else rest.push(argv[i]);
  }
  if (rest[0]) source = rest[0];
  return { source: resolve(source), out: resolve(out), built };
}

// Lexique writes "oe" where standard spelling uses the ligature (coeur,
// soeur, oeil). Every French word with "oeu" or "oei" takes the ligature, so
// only those sequences are converted; foetus or coefficient are left as they are.
const ligature = (s: string) => s.replace(/oe(?=[ui])/g, 'œ');

function readRows(text: string): Row[] {
  const lines = text.split(/\r?\n/);
  const header = lines[0].split('\t');
  const col = (name: string) => {
    const i = header.indexOf(name);
    if (i < 0) throw new Error(`Lexique column missing: ${name}`);
    return i;
  };
  const c = {
    ortho: col('ortho'), lemme: col('lemme'), cgram: col('cgram'),
    genre: col('genre'), nombre: col('nombre'),
    lemFilms: col('freqlemfilms2'), lemLivres: col('freqlemlivres'),
    films: col('freqfilms2'), livres: col('freqlivres'), infover: col('infover'),
  };
  const rows: Row[] = [];
  for (let i = 1; i < lines.length; i++) {
    const line = lines[i];
    if (!line) continue;
    const f = line.split('\t');
    rows.push({
      ortho: ligature(f[c.ortho].normalize('NFC')),
      lemme: ligature(f[c.lemme].normalize('NFC')),
      cgram: f[c.cgram],
      genre: f[c.genre],
      nombre: f[c.nombre],
      freqLem: (Number(f[c.lemFilms]) || 0) + (Number(f[c.lemLivres]) || 0),
      freqForm: (Number(f[c.films]) || 0) + (Number(f[c.livres]) || 0),
      infover: f[c.infover] ?? '',
    });
  }
  return rows;
}

const isWord = (s: string) => /^[a-zàâäçéèêëîïôöùûüÿœæ][a-zàâäçéèêëîïôöùûüÿœæ' -]*$/.test(s) && s.length > 1;

// True when two words start with the same two letters, ignoring accents
// (so "sèche" still counts as a form of "sec").
const bare = (s: string) => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '');
const samePrefix = (a: string, b: string) => bare(a).slice(0, 2) === bare(b).slice(0, 2);

// Highest frequency first, then alphabetical so the output is deterministic.
const byFreq = (a: { freq: number; form: string }, b: { freq: number; form: string }) =>
  b.freq - a.freq || (a.form < b.form ? -1 : a.form > b.form ? 1 : 0);

function groupBy<T>(items: T[], key: (t: T) => string): Map<string, T[]> {
  const m = new Map<string, T[]>();
  for (const it of items) {
    const k = key(it);
    const list = m.get(k);
    if (list) list.push(it);
    else m.set(k, [it]);
  }
  return m;
}

// Nouns are keyed by their singular written form, so "ami" (m) and "amie" (f)
// are separate entries even though Lexique files both under the lemma "ami".
function buildNouns(rows: Row[]) {
  const nounRows = rows.filter((r) => r.cgram === 'NOM' && isWord(r.ortho) && !EXCLUDED_NOUNS.has(r.ortho));
  const byLemma = groupBy(nounRows, (r) => r.lemme);
  // Singular rows. A row with a blank number is singular only when it is the
  // lemma itself (pays, fonds); otherwise it is an untagged plural (jambes).
  const singular = groupBy(nounRows.filter((r) => r.nombre === 's' || (r.nombre === '' && r.ortho === r.lemme)), (r) => r.ortho);
  const byForm = groupBy(nounRows, (r) => r.ortho);

  type Candidate = { form: string; freq: number; noun: Noun; unresolved: boolean };
  const candidates: Candidate[] = [];

  for (const [form, sRows] of singular) {
    const lemmas = new Set(sRows.map((r) => r.lemme));
    const siblings = [...lemmas].flatMap((l) => byLemma.get(l) ?? []);
    const plurals = siblings.filter((r) => r.ortho !== form && (r.nombre === 'p' || (r.nombre === '' && r.ortho !== r.lemme)));

    let genders = new Set(sRows.map((r) => r.genre).filter((g) => g === 'm' || g === 'f'));
    if (genders.size === 0) {
      // Lexique leaves genre blank on some singular rows (for example
      // "maison"); the plural row of the same lemma often carries it.
      const pluralGenders = new Set(
        plurals.filter((r) => samePrefix(r.ortho, form)).map((r) => r.genre)
          .filter((g) => g === 'm' || g === 'f'),
      );
      if (pluralGenders.size === 1) genders = pluralGenders;
    }
    const override = NOUN_GENDER_OVERRIDES[form];
    let g: Gender | null = null;
    if (override) g = override.g;
    else if (genders.size === 1) g = [...genders][0] as Gender;
    else if (genders.size === 2) g = 'mf';

    // Plural: the most frequent plural row of the same lemma, preferring rows
    // of exactly this gender (so "amie" gets "amies", not "amis").
    let pl: string | null = null;
    const compatible = plurals.filter((r) => g === 'mf' || g === null || r.genre === '' || r.genre === g);
    const exact = compatible.filter((r) => (g === 'm' || g === 'f') && r.genre === g);
    const pool = (exact.length ? exact : compatible).map((r) => ({ form: r.ortho, freq: r.freqForm }));
    pool.sort(byFreq);
    const variant = sRows.every((r) => r.lemme !== form);
    if (variant && g === 'f' && !exact.length && form.endsWith('e')) {
      // A feminine form filed under the masculine lemma (professeure) whose
      // plural is not in the corpus: the feminine plural is always + s.
      pl = form + 's';
    } else if (pool.length) pl = pool[0].form;
    else if (form.length > 2) {
      // Lexique files some plurals as their own lemma (bijoux, neveux, cours).
      const guesses = [form + 's', form + 'x', form.replace(/al$/, 'aux'), form.replace(/ail$/, 'aux')];
      const found = guesses.flatMap((x) => (byForm.get(x) ?? []).filter((r) => r.nombre !== 's'))
        .map((r) => ({ form: r.ortho, freq: r.freqForm }));
      found.sort(byFreq);
      if (found.length) pl = found[0].form;
      else if (sRows.some((r) => r.nombre === '') || /[sxz]$/.test(form)) pl = form;
    } else if (sRows.some((r) => r.nombre === '')) pl = form;

    const freq = sRows.reduce((s, r) => s + r.freqForm, 0) +
      (pl && pl !== form ? plurals.filter((r) => r.ortho === pl).reduce((s, r) => s + r.freqForm, 0) : 0);
    candidates.push({ form, freq, noun: { g: g ?? 'mf', pl }, unresolved: g === null });
  }

  candidates.sort(byFreq);
  const selected = new Map<string, Candidate>();
  for (const c of candidates) {
    if (selected.size >= NOUN_LIMIT) break;
    selected.set(c.form, c);
  }
  for (const w of REQUIRED_NOUNS) {
    const c = candidates.find((x) => x.form === w);
    if (!c) throw new Error(`Required noun missing from Lexique: ${w}`);
    selected.set(w, c);
  }
  const unresolved = [...selected.values()].filter((c) => c.unresolved).map((c) => c.form);
  const nouns: Record<string, Noun> = {};
  for (const c of [...selected.values()].sort(byFreq)) nouns[c.form] = c.noun;
  return { nouns, unresolved };
}

// Masculine forms used before a vowel ("un bel homme"); the adjective is
// listed under its main form. "mal" is dropped because Lexique pairs it with
// "male", which is a different word ("mâle").
const ADJECTIVE_SKIP = new Set(['bel', 'nouvel', 'vieil', 'mol', 'fol', 'mal']);

// Adjectives that never change form: colours named after a thing (marron,
// orange, kaki), and words such as extra, super, cool.
const INVARIABLE_ADJECTIVES = new Set([
  'marron', 'orange', 'kaki', 'arrière', 'avant', 'extra', 'nature', 'super', 'cool', 'sexy', 'ok',
  'standard', 'cash', 'bidon', 'marine', 'olive', 'cerise', 'ivoire', 'crème', 'turquoise', 'pastel',
  'bordeaux', 'sépia', 'relax', 'feu', 'café', 'pop', 'rock',
]);

// Spellings a feminine singular can take. Used only to find a form that
// Lexique attests under another lemma (it files "nouvelle" as its own lemma).
function feminineCandidates(ms: string): string[] {
  const c = [ms + 'e'];
  if (ms.endsWith('e')) c.push(ms);
  const swaps: [RegExp, string][] = [
    [/eux$/, 'euse'], [/if$/, 'ive'], [/el$/, 'elle'], [/eil$/, 'eille'], [/en$/, 'enne'],
    [/on$/, 'onne'], [/er$/, 'ère'], [/et$/, 'ette'], [/eau$/, 'elle'], [/ou$/, 'olle'],
    [/c$/, 'que'], [/c$/, 'che'], [/g$/, 'gue'], [/eur$/, 'euse'], [/teur$/, 'trice'], [/s$/, 'sse'],
  ];
  for (const [re, to] of swaps) if (re.test(ms)) c.push(ms.replace(re, to));
  return c;
}

function buildAdjectives(rows: Row[]) {
  const adjRows = rows.filter((r) => r.cgram === 'ADJ' && isWord(r.ortho));
  const byLemma = groupBy(adjRows, (r) => r.lemme);
  // Adjective and participle forms Lexique attests with a gender and number.
  const seen = new Set(rows.filter((r) => r.cgram === 'ADJ' || r.cgram === 'VER')
    .map((r) => `${r.ortho}|${r.genre}|${r.nombre}`));
  const attested = (form: string, g: string, n: string) =>
    seen.has(`${form}|${g}|${n}`) || seen.has(`${form}||${n}`) || seen.has(`${form}|${g}|`) || seen.has(`${form}||`);

  const out: { form: string; freq: number; adj: Adjective }[] = [];
  for (const [lemma, lRows] of byLemma) {
    if (ADJECTIVE_SKIP.has(lemma)) continue;
    const base = lRows.filter((r) => r.ortho === lemma);
    // Skip lemmas that are really a feminine or plural form.
    if (!base.length || base.every((r) => r.genre === 'f' || r.nombre === 'p')) continue;
    const near = lRows.filter((r) => samePrefix(r.ortho, lemma));
    const pick = (g: string, n: string): string | null => {
      const exact = near.filter((r) => r.genre === g && r.nombre === n);
      // A row with no number counts for the plural only if it ends in s or x
      // (gris, heureux); "deuxième" with no number is not its own plural.
      const loose = near.filter((r) => (r.genre === g || r.genre === '') &&
        (r.nombre === n || (r.nombre === '' && (n === 's' || /[sx]$/.test(r.ortho)))));
      const pool = (exact.length ? exact : loose).map((r) => ({ form: r.ortho, freq: r.freqForm }));
      pool.sort(byFreq);
      return pool.length ? pool[0].form : null;
    };
    if (INVARIABLE_ADJECTIVES.has(lemma)) {
      out.push({ form: lemma, freq: Math.max(...lRows.map((r) => r.freqLem)), adj: { ms: lemma, fs: lemma, mp: lemma, fp: lemma } });
      continue;
    }
    const adj: Adjective = { ms: lemma, fs: pick('f', 's'), mp: pick('m', 'p'), fp: pick('f', 'p') };
    const derived: string[] = [];
    if (!adj.fs) adj.fs = feminineCandidates(lemma).find((f) => attested(f, 'f', 's')) ?? null;
    if (!adj.mp) {
      if (/[sx]$/.test(lemma)) adj.mp = lemma;
      else if (lemma.endsWith('e') && attested(lemma, 'm', 's')) adj.mp = lemma + 's';
      else adj.mp = [lemma + 's', lemma + 'x', lemma.replace(/al$/, 'aux')].find((f) => attested(f, 'm', 'p')) ?? null;
      if (adj.mp && !attested(adj.mp, 'm', 'p')) derived.push('mp');
    }
    if (!adj.fp && adj.fs) {
      adj.fp = adj.fs.endsWith('s') ? adj.fs : adj.fs + 's';
      if (!attested(adj.fp, 'f', 'p')) derived.push('fp');
    }
    if (!adj.fs && !adj.mp && !adj.fp) continue;
    if (derived.length) adj.derived = derived;
    out.push({ form: lemma, freq: Math.max(...lRows.map((r) => r.freqLem)), adj });
  }
  out.sort(byFreq);
  const adjectives: Record<string, Adjective> = {};
  for (const a of out.slice(0, ADJECTIVE_LIMIT)) adjectives[a.form] = a.adj;
  return adjectives;
}

function buildVerbs(rows: Row[]) {
  const verbRows = rows.filter((r) => (r.cgram === 'VER' || r.cgram === 'AUX') && isWord(r.lemme) && !EXCLUDED_VERBS.has(r.lemme));
  const byLemma = groupBy(verbRows, (r) => r.lemme);
  const etre = new Set([...ETRE_ONLY, ...PRONOMINAL_ONLY]);
  const both = new Set([...ETRE_OR_AVOIR, ...PRONOMINAL_OR_TRANSITIVE]);

  const ranked = [...byLemma.entries()].map(([lemma, lRows]) => {
    const ver = lRows.filter((r) => r.cgram === 'VER').map((r) => r.freqLem);
    const aux = lRows.filter((r) => r.cgram === 'AUX').map((r) => r.freqLem);
    const freq = (ver.length ? Math.max(...ver) : 0) + (aux.length ? Math.max(...aux) : 0);
    return { form: lemma, freq };
  }).filter((v) => byLemma.get(v.form)!.some((r) => r.infover.includes('inf')));
  ranked.sort(byFreq);

  const chosen = new Set(ranked.slice(0, VERB_LIMIT).map((v) => v.form));
  const missing: string[] = [];
  for (const v of [...ETRE_ONLY, ...ETRE_OR_AVOIR, ...REQUIRED_VERBS]) {
    if (byLemma.has(v)) chosen.add(v);
    else missing.push(v);
  }
  for (const v of REQUIRED_VERBS) {
    if (!byLemma.has(v)) throw new Error(`Required verb missing from Lexique: ${v}`);
  }

  const verbs: Record<string, Verb> = {};
  for (const { form: lemma } of ranked.filter((v) => chosen.has(v.form))) {
    const lRows = byLemma.get(lemma)!;
    const slots = new Map<string, { form: string; freq: number }[]>();
    const participles: { form: string; freq: number }[] = [];
    // A form can appear twice (once as VER, once as AUX); sum its frequency.
    const freqOf = new Map<string, number>();
    for (const r of lRows) freqOf.set(r.ortho, (freqOf.get(r.ortho) ?? 0) + r.freqForm);
    for (const r of lRows) {
      for (const code of r.infover.split(';')) {
        const parts = code.split(':');
        if (parts[0] === 'par' && parts[1] === 'pas') {
          if (r.genre !== 'f' && r.nombre !== 'p') participles.push({ form: r.ortho, freq: freqOf.get(r.ortho)! });
          continue;
        }
        const tense = TENSES[`${parts[0]}:${parts[1]}`];
        const person = PERSONS.indexOf(parts[2]);
        if (!tense || person < 0) continue;
        if (!ENDINGS[tense][person].test(r.ortho)) continue;
        const key = `${tense}:${person}`;
        const list = slots.get(key) ?? [];
        if (!list.some((x) => x.form === r.ortho)) list.push({ form: r.ortho, freq: freqOf.get(r.ortho)! });
        slots.set(key, list);
      }
    }
    const table = (tense: string, reject: (form: string, person: number) => boolean = () => false): Table =>
      PERSONS.map((_, p) => {
        const list = (slots.get(`${tense}:${p}`) ?? []).filter((x) => !reject(x.form, p));
        if (!list.length) return null;
        list.sort(byFreq);
        return list[0].form;
      });
    // Lexique sometimes tags a form with a second, wrong tense (for example
    // "sommes" as subjonctif, "étaient" as présent). The imparfait, futur and
    // conditionnel endings are distinctive, so those tables are read first and
    // their forms are refused elsewhere, except where French really reuses a
    // form: subjonctif je/tu/il/ils = présent (-er verbs) and subjonctif
    // nous/vous = imparfait.
    // The imparfait has one stem (spelt "ç"/"ge" before "a": commençais, commencions): a nous/vous
    // candidate on another stem is a présent form Lexique also tags as imparfait ("parions" for parier,
    // whose imparfait is "pariions"), and is refused so the stem rule fills the cell.
    const stemKey = (s: string) => s.replace(/ç$/, 'c').replace(/ge$/, 'g');
    const singularImpf = table('impf');
    const impfStems = new Set([0, 1, 2, 5].map((p) => singularImpf[p]).filter((f): f is string => f !== null).map((f) => stemKey(f.replace(/(ais|ait|aient)$/, ''))));
    const impf = table('impf', (f, p) => (p === 3 || p === 4) && impfStems.size > 0 && !impfStems.has(stemKey(f.replace(/(ions|iez)$/, ''))));
    const fut = table('fut');
    const cond = table('cond');
    const taken = new Set([...impf, ...fut, ...cond].filter((f) => f !== null));
    const pres = table('pres', (f) => taken.has(f));
    const singular = [0, 1, 2, 5];
    const subj = table('subj', (f, p) =>
      pres.some((x, i) => x === f && !(singular.includes(i) && singular.includes(p))) ||
      impf.some((x, i) => x === f && !(i === p && (p === 3 || p === 4))) ||
      taken.has(f) && !impf.includes(f));
    const tables = { pres, impf, fut, cond, subj };
    const derived = completeVerb(lemma, tables);
    participles.sort(byFreq);
    const verb: Verb = {
      aux: etre.has(lemma) ? 'être' : both.has(lemma) ? 'both' : 'avoir',
      pp: PARTICIPLE_OVERRIDES[lemma] ?? (participles.length ? participles[0].form : null),
      ...tables,
    };
    if (derived.length) verb.derived = derived;
    verbs[lemma] = verb;
  }
  const etreVerbs = [...etre, ...both].filter((v) => v in verbs).sort((a, b) => a.localeCompare(b, 'fr'));
  // The verbs most frequent first, the order they were built in, so code that has to choose between
  // two verbs sharing a form can take the more frequent one.
  const verbOrder = Object.keys(verbs);
  // A verb whose attested forms (cells read from the corpus, and its participle) all belong to a more
  // frequent verb is a Lexique filing error like saurer.
  const seen = new Set<string>();
  const shadowed: string[] = [];
  for (const v of verbOrder) {
    const e = verbs[v];
    const forms = (['pres', 'impf', 'fut', 'cond', 'subj'] as const)
      .flatMap((t) => e[t].filter((f, i): f is string => f !== null && !e.derived?.includes(`${t}:${i}`)));
    if (e.pp) forms.push(e.pp);
    if (!forms.some((f) => !seen.has(f))) shadowed.push(v);
    for (const f of forms) seen.add(f);
  }
  return { verbs, etreVerbs, verbOrder, missing, shadowed };
}

// Nouns that Lexique tags more often as an adjective or determiner (ADJ, ADJ:ind, ADJ:pos, ADJ:num...)
// than as a noun, by the summed film and book frequency of the same spelling: "autre", "seul", "propre",
// "petite". In front of a noun they are its adjective, so the app takes the gender an article needs from
// the noun after them, never from their own noun entry ("une autre fois" is about "fois").
function buildModifiers(rows: Row[], nouns: Record<string, Noun>): string[] {
  const asNoun = new Map<string, number>();
  const asModifier = new Map<string, number>();
  for (const r of rows) {
    if (!(r.ortho in nouns)) continue;
    if (r.cgram === 'NOM') asNoun.set(r.ortho, (asNoun.get(r.ortho) ?? 0) + r.freqForm);
    else if (r.cgram.startsWith('ADJ')) asModifier.set(r.ortho, (asModifier.get(r.ortho) ?? 0) + r.freqForm);
  }
  return Object.keys(nouns)
    .filter((w) => (asModifier.get(w) ?? 0) > (asNoun.get(w) ?? 0))
    .sort((a, b) => (a < b ? -1 : a > b ? 1 : 0));
}

// Compact JSON with one entry per line so diffs stay readable.
function serialise(data: {
  meta: unknown;
  nouns: Record<string, Noun>;
  adjectives: Record<string, Adjective>;
  verbs: Record<string, Verb>;
  etreVerbs: string[];
  verbOrder: string[];
  modifiers: string[];
}): string {
  const section = (obj: Record<string, unknown>) =>
    '{\n' + Object.entries(obj).map(([k, v]) => JSON.stringify(k) + ':' + JSON.stringify(v)).join(',\n') + '\n}';
  return '{\n' +
    '"meta":' + JSON.stringify(data.meta) + ',\n' +
    '"nouns":' + section(data.nouns) + ',\n' +
    '"adjectives":' + section(data.adjectives) + ',\n' +
    '"verbs":' + section(data.verbs) + ',\n' +
    '"etreVerbs":' + JSON.stringify(data.etreVerbs) + ',\n' +
    '"verbOrder":' + JSON.stringify(data.verbOrder) + ',\n' +
    '"modifiers":' + JSON.stringify(data.modifiers) + '\n}\n';
}

function main() {
  const { source, out, built } = parseArgs(process.argv.slice(2));
  const buf = readFileSync(source);
  const sha256 = createHash('sha256').update(buf).digest('hex');
  const rows = readRows(buf.toString('utf8'));

  const { nouns, unresolved } = buildNouns(rows);
  const adjectives = buildAdjectives(rows);
  const { verbs, etreVerbs, verbOrder, missing, shadowed } = buildVerbs(rows);
  const modifiers = buildModifiers(rows, nouns);

  if (unresolved.length) {
    // Every selected noun needs a reviewed gender; add these to noun-genders.ts.
    console.error(`Nouns with no gender in Lexique and no reviewed override (${unresolved.length}):`);
    console.error(unresolved.join(' '));
    process.exit(1);
  }
  if (shadowed.length) {
    // Every selected verb needs a form of its own; check these and add them to EXCLUDED_VERBS.
    console.error(`Verbs whose attested forms all belong to a more frequent verb (${shadowed.length}):`);
    console.error(shadowed.join(' '));
    process.exit(1);
  }
  if (missing.length) console.error(`Listed verbs not found in Lexique, skipped: ${missing.join(', ')}`);

  const meta = {
    version: '1',
    built,
    sources: [
      {
        name: 'Lexique 3.83',
        url: LEXIQUE_URL,
        licence: 'CC BY-SA 4.0',
        file: 'Lexique383.tsv',
        sha256,
        rows: rows.length,
      },
      {
        name: 'English Wiktionary (cross-check of noun genders and être verbs; hand-reviewed overrides only)',
        url: 'https://en.wiktionary.org/',
        licence: 'CC BY-SA 4.0',
      },
    ],
    counts: {
      nouns: Object.keys(nouns).length,
      adjectives: Object.keys(adjectives).length,
      verbs: Object.keys(verbs).length,
      etreVerbs: etreVerbs.length,
      modifiers: modifiers.length,
    },
  };
  const text = serialise({ meta, nouns, adjectives, verbs, etreVerbs, verbOrder, modifiers });
  mkdirSync(dirname(out), { recursive: true });
  writeFileSync(out, text);
  console.log(`Wrote ${out} (${Buffer.byteLength(text)} bytes)`);
  console.log(`Source sha256 ${sha256}, ${rows.length} rows`);
  console.log(JSON.stringify(meta.counts));
}

main();

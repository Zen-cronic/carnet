// Query functions over lexicon/data/lexicon-fr.json: noun gender and plural,
// verb conjugation, past participle agreement and the être rule.
// Pure functions over the loaded data; no network, no dependencies.

import { readFileSync } from 'node:fs';

export type Gender = 'm' | 'f' | 'mf';
export type Auxiliary = 'avoir' | 'être';
export type Tense = 'present' | 'imparfait' | 'futur' | 'conditionnel' | 'subjonctif' | 'passe_compose';
export type Person = 'je' | 'tu' | 'il' | 'elle' | 'on' | 'nous' | 'vous' | 'ils' | 'elles';

type Table = (string | null)[];
export type VerbEntry = {
  aux: Auxiliary | 'both';
  pp: string | null;
  pres: Table;
  impf: Table;
  fut: Table;
  cond: Table;
  subj: Table;
  derived?: string[];
};
export type NounEntry = { g: Gender; pl: string | null };
export type AdjectiveEntry = { ms: string; fs: string | null; mp: string | null; fp: string | null; derived?: string[] };
export type LexiconData = {
  meta: {
    version: string;
    built: string;
    sources: { name: string; url: string; licence: string; sha256?: string }[];
    counts: { nouns: number; adjectives: number; verbs: number; etreVerbs: number; modifiers?: number };
  };
  nouns: Record<string, NounEntry>;
  adjectives: Record<string, AdjectiveEntry>;
  verbs: Record<string, VerbEntry>;
  etreVerbs: string[];
  // Nouns Lexique uses more often as an adjective or determiner ("autre", "seul").
  modifiers?: string[];
};

export type NounResult = { lemma: string; gender: Gender; plural: string | null; source: string };
export type ConjugationResult = {
  form: string;
  // The passé composé auxiliary: être for être verbs and reflexive use, avoir
  // otherwise. Verbs that take either (passer, monter, sortir...) report
  // "both" unless the caller says whether there is a direct object; their
  // passé composé form then uses être (the intransitive use).
  auxiliary: Auxiliary | 'both';
  auxiliaryRule: Auxiliary | 'both' | 'reflexive';
  pastParticiple: string | null;
  source: string;
};
export type AdjectiveResult = { lemma: string; ms: string; fs: string | null; mp: string | null; fp: string | null; source: string };

const TENSE_KEYS: Record<Exclude<Tense, 'passe_compose'>, 'pres' | 'impf' | 'fut' | 'cond' | 'subj'> = {
  present: 'pres',
  imparfait: 'impf',
  futur: 'fut',
  conditionnel: 'cond',
  subjonctif: 'subj',
};
const PERSON_INDEX: Record<string, number> = {
  je: 0, "j'": 0, tu: 1, il: 2, elle: 2, on: 2, nous: 3, vous: 4, ils: 5, elles: 5,
};

const DEFAULT_PATH = new URL('../data/lexicon-fr.json', import.meta.url);

let current: Lexicon | null = null;

// Lowercase, NFC, straight apostrophes, single spaces, and the ligature
// spelling the data uses for "oeu"/"oei" (coeur -> cœur).
export function normalise(input: string): string {
  return input
    .normalize('NFC')
    .trim()
    .toLowerCase()
    .replace(/[’ʼ`]/g, "'")
    .replace(/\s+/g, ' ')
    .replace(/oe(?=[ui])/g, 'œ')
    .replace(/æ/g, 'ae');
}

// "se lever" -> { verb: "lever", reflexive: true }; "s'appeler" -> appeler.
export function stripReflexive(input: string): { verb: string; reflexive: boolean } {
  const v = normalise(input);
  const m = /^(?:se |s')(.+)$/.exec(v);
  return m ? { verb: m[1].trim(), reflexive: true } : { verb: v, reflexive: false };
}

const ARTICLE = /^(?:le |la |les |un |une |des |l')/;

export class Lexicon {
  readonly data: LexiconData;
  private readonly pluralIndex = new Map<string, string>();
  private readonly adjectiveIndex = new Map<string, string>();
  private readonly etre: Set<string>;

  constructor(data: LexiconData) {
    this.data = data;
    for (const [lemma, n] of Object.entries(data.nouns)) {
      if (n.pl && n.pl !== lemma && !(n.pl in data.nouns) && !this.pluralIndex.has(n.pl)) this.pluralIndex.set(n.pl, lemma);
    }
    for (const [lemma, a] of Object.entries(data.adjectives)) {
      for (const f of [a.fs, a.mp, a.fp]) {
        if (f && !(f in data.adjectives) && !this.adjectiveIndex.has(f)) this.adjectiveIndex.set(f, lemma);
      }
    }
    this.etre = new Set(data.etreVerbs);
  }

  private source(derived: boolean): string {
    const s = this.data.meta.sources[0]?.name ?? 'lexicon';
    return derived ? `${s} (regular rule)` : s;
  }

  // Accepts a singular or plural noun, with or without an article.
  lookupNoun(word: string): NounResult | null {
    const w = normalise(word).replace(ARTICLE, '');
    const lemma = w in this.data.nouns ? w : this.pluralIndex.get(w);
    if (!lemma) return null;
    const n = this.data.nouns[lemma];
    return { lemma, gender: n.g, plural: n.pl, source: this.source(false) };
  }

  // Accepts any of the four forms of an adjective.
  lookupAdjective(word: string): AdjectiveResult | null {
    const w = normalise(word);
    const lemma = w in this.data.adjectives ? w : this.adjectiveIndex.get(w);
    if (!lemma) return null;
    const a = this.data.adjectives[lemma];
    return { lemma, ms: a.ms, fs: a.fs, mp: a.mp, fp: a.fp, source: this.source(Boolean(a.derived?.length)) };
  }

  // "avoir", "être" or "both"; reflexive use is always "être". Null if unknown.
  auxiliaryOf(verb: string): Auxiliary | 'both' | null {
    const { verb: v, reflexive } = stripReflexive(verb);
    const entry = this.data.verbs[v];
    if (!entry) return null;
    return reflexive ? 'être' : entry.aux;
  }

  // True when the verb's passé composé can take être: listed être verbs,
  // verbs that take either auxiliary, and any reflexive use.
  isEtreVerb(verb: string): boolean {
    const { verb: v, reflexive } = stripReflexive(verb);
    return reflexive || this.etre.has(v);
  }

  conjugate(
    verb: string,
    tense: Tense,
    person: Person | string | number,
    options: { directObject?: boolean; gender?: 'm' | 'f' } = {},
  ): ConjugationResult | null {
    const { verb: v, reflexive } = stripReflexive(verb);
    const entry = this.data.verbs[v];
    if (!entry) return null;
    const p = typeof person === 'number' ? person - 1 : PERSON_INDEX[normalise(person)];
    if (p === undefined || p < 0 || p > 5 || Number.isNaN(p)) return null;

    const auxiliaryRule: ConjugationResult['auxiliaryRule'] = reflexive ? 'reflexive' : entry.aux;
    const used: Auxiliary =
      reflexive || entry.aux === 'être' || (entry.aux === 'both' && !options.directObject) ? 'être' : 'avoir';
    const auxiliary: ConjugationResult['auxiliary'] =
      !reflexive && entry.aux === 'both' && options.directObject === undefined ? 'both' : used;

    if (tense === 'passe_compose') {
      const auxForm = this.data.verbs[used]?.pres[p];
      if (!auxForm || !entry.pp) return null;
      const plural = p >= 3;
      const participle = agreement(entry.pp, used, options.gender ?? 'm', plural ? 'plural' : 'singular').form;
      return {
        form: `${auxForm} ${participle}`,
        auxiliary,
        auxiliaryRule,
        pastParticiple: entry.pp,
        source: this.source(false),
      };
    }

    const key = TENSE_KEYS[tense];
    if (!key) return null;
    const form = entry[key][p];
    if (!form) return null;
    return {
      form,
      auxiliary,
      auxiliaryRule,
      pastParticiple: entry.pp,
      source: this.source(Boolean(entry.derived?.includes(`${key}:${p}`))),
    };
  }
}

// Past participle agreement in the passé composé. With être the participle
// agrees with the subject: +e for feminine, +s for plural unless it already
// ends in s or x. With avoir it does not change (agreement with a preceding
// direct object is not handled here).
export function agreement(
  participle: string,
  auxiliary: Auxiliary | string,
  subjectGender: 'm' | 'f' | string,
  number: 'singular' | 'plural' | 's' | 'p' | string,
): { form: string } {
  let form = normalise(participle);
  if (normalise(auxiliary) !== 'être') return { form };
  if (subjectGender === 'f') form += 'e';
  if ((number === 'plural' || number === 'p') && !/[sx]$/.test(form)) form += 's';
  return { form };
}

// Loads the lexicon from a JSON file (default: the bundled data file) or from
// already-parsed data, and makes it the one the module-level functions use.
export function loadLexicon(source?: string | URL | LexiconData): Lexicon {
  const data: LexiconData =
    source && typeof source === 'object' && !(source instanceof URL)
      ? source
      : JSON.parse(readFileSync(source ?? DEFAULT_PATH, 'utf8'));
  current = new Lexicon(data);
  return current;
}

function lexicon(): Lexicon {
  return current ?? loadLexicon();
}

export function lookupNoun(lemma: string): NounResult | null {
  return lexicon().lookupNoun(lemma);
}

export function lookupAdjective(word: string): AdjectiveResult | null {
  return lexicon().lookupAdjective(word);
}

export function conjugate(
  verb: string,
  tense: Tense,
  person: Person | string | number,
  options?: { directObject?: boolean; gender?: 'm' | 'f' },
): ConjugationResult | null {
  return lexicon().conjugate(verb, tense, person, options);
}

export function isEtreVerb(verb: string): boolean {
  return lexicon().isEtreVerb(verb);
}

export function auxiliaryOf(verb: string): Auxiliary | 'both' | null {
  return lexicon().auxiliaryOf(verb);
}

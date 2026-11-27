// TypeScript port of carnet ios/Carnet/Lexicon/Lexicon.swift (carnet main 8242bfd).
// Same data file (lexicon-fr.json, Lexique 3.83 derived), same indexes, same lookups.
// The eval scorer keeps using carnet's own lexicon/src/lexicon.ts (vendored); this class is the app's dictionary.

export interface NounEntry { g: string; pl?: string | null }
export interface AdjectiveEntry { ms?: string | null; fs?: string | null; mp?: string | null; fp?: string | null }
export interface VerbEntry {
  aux: string;
  pp?: string | null;
  pres?: (string | null)[] | null;
  impf?: (string | null)[] | null;
  fut?: (string | null)[] | null;
  cond?: (string | null)[] | null;
  subj?: (string | null)[] | null;
}
export interface LexiconFile {
  nouns: Record<string, NounEntry>;
  adjectives?: Record<string, AdjectiveEntry>;
  verbs: Record<string, VerbEntry>;
  etreVerbs: string[];
  /** The verbs, most frequent first (Lexique lemma frequency in films and books). */
  verbOrder?: string[];
  modifiers?: string[];
}

export type Tense = "present" | "imparfait" | "futur" | "conditionnel" | "subjonctif" | "passe_compose";

/** Lexicon.Tense(loose:) */
export function looseTense(value: string): Tense | null {
  const v = normalize(value).replaceAll("_", " ");
  switch (v) {
    case "present": case "présent": case "présent de l'indicatif": case "indicatif présent": return "present";
    case "imparfait": case "imperfect": return "imparfait";
    case "futur": case "futur simple": case "future": return "futur";
    case "conditionnel": case "conditionnel présent": case "conditional": return "conditionnel";
    case "subjonctif": case "subjonctif présent": case "subjunctive": return "subjonctif";
    case "passé composé": case "passe compose": case "past": case "passé": return "passe_compose";
    default: return null;
  }
}

export interface Agreement { gender: string; plural: boolean }
export const agreementKey = (a: Agreement) => `${a.gender}|${a.plural ? "p" : "s"}`;
const keyToAgreement = (k: string): Agreement => ({ gender: k.split("|")[0], plural: k.endsWith("|p") });

export interface NounFact { lemma: string; gender: string; plural: string | null }
export interface VerbFact { verb: string; tense: Tense; person: number; form: string; auxiliary: string; pastParticiple: string | null }

// Lexicon.normalize: NFC, lower case, curly apostrophe straightened, whitespace and punctuation
// (except ' and -) trimmed from both ends.
const EDGE = /^[[\p{White_Space}\p{P}]--['\-]]+|[[\p{White_Space}\p{P}]--['\-]]+$/gv;
export function normalize(s: string): string {
  return s.normalize("NFC").toLowerCase().replaceAll("’", "'").replace(EDGE, "");
}

/** Lexicon.formKey */
export function formKey(word: string): string {
  return normalize(word).replaceAll("œ", "oe").replaceAll("æ", "ae");
}

/** String.folding(options: .diacriticInsensitive) */
export function fold(s: string): string {
  return s.normalize("NFD").replace(/\p{M}/gu, "").normalize("NFC");
}

const CLOSED_GROUPS: Record<string, string[]> = {
  // Articles and determiners
  le: ["le", "la", "les", "l'"], un: ["un", "une", "des"], du: ["du"], au: ["au", "aux"],
  mon: ["mon", "ma", "mes"], ton: ["ton", "ta", "tes"], son: ["son", "sa", "ses"],
  notre: ["notre", "nos"], votre: ["votre", "vos"], leur: ["leur", "leurs"],
  ce: ["ce", "cet", "cette", "ces", "c'"], quel: ["quel", "quelle", "quels", "quelles"],
  tout: ["tout", "toute", "tous", "toutes"], aucun: ["aucun", "aucune"], quelque: ["quelque", "quelques", "quelqu'"],
  chaque: ["chaque"], plusieurs: ["plusieurs"], certain: ["certain", "certaine", "certains", "certaines"],
  // Pronouns
  je: ["je", "j'"], tu: ["tu"], il: ["il", "ils"], elle: ["elle", "elles"], on: ["on"],
  nous: ["nous"], vous: ["vous"], me: ["me", "m'", "moi"], te: ["te", "t'", "toi"],
  se: ["se", "s'", "soi"], lui: ["lui"], eux: ["eux"], y: ["y"], en: ["en"],
  "ça": ["ça", "cela", "ceci"], celui: ["celui", "celle", "ceux", "celles"], qui: ["qui"],
  que: ["que", "qu'"], quoi: ["quoi"], dont: ["dont"], "où": ["où"],
  lequel: ["lequel", "laquelle", "lesquels", "lesquelles"], rien: ["rien"], t: ["t"],
  chacun: ["chacun", "chacune"],
  // Prepositions
  "à": ["à"], de: ["de", "d'"], dans: ["dans"], sur: ["sur"], sous: ["sous"], avec: ["avec"],
  sans: ["sans"], pour: ["pour"], par: ["par"], chez: ["chez"], vers: ["vers"], entre: ["entre"],
  contre: ["contre"], depuis: ["depuis"], pendant: ["pendant"], avant: ["avant"], "après": ["après"],
  devant: ["devant"], "derrière": ["derrière"], jusque: ["jusque", "jusqu'"], "malgré": ["malgré"],
  selon: ["selon"], parmi: ["parmi"], "près": ["près"], loin: ["loin"], durant: ["durant"],
  // Conjunctions
  et: ["et"], ou: ["ou"], mais: ["mais"], donc: ["donc"], or: ["or"], ni: ["ni"], car: ["car"],
  quand: ["quand"], si: ["si"], comme: ["comme"], lorsque: ["lorsque", "lorsqu'"],
  puisque: ["puisque", "puisqu'"], parce: ["parce"], quoique: ["quoique", "quoiqu'"],
  // Negation and common adverbs
  ne: ["ne", "n'"], pas: ["pas"], plus: ["plus"], jamais: ["jamais"], "très": ["très"],
  bien: ["bien"], aussi: ["aussi"], trop: ["trop"], peu: ["peu"], beaucoup: ["beaucoup"],
  "déjà": ["déjà"], encore: ["encore"], toujours: ["toujours"], souvent: ["souvent"],
  parfois: ["parfois"], hier: ["hier"], demain: ["demain"], "aujourd'hui": ["aujourd'", "hui"],
  ici: ["ici"], "là": ["là"], maintenant: ["maintenant"], ensuite: ["ensuite"], puis: ["puis"],
  alors: ["alors"], oui: ["oui"], non: ["non"], assez: ["assez"], moins: ["moins"],
  tard: ["tard"], "tôt": ["tôt"], vraiment: ["vraiment"], seulement: ["seulement"], vite: ["vite"],
  presque: ["presque", "presqu'"],
};
export const closedClass: Map<string, string> = (() => {
  const out = new Map<string, string>();
  for (const [lemma, words] of Object.entries(CLOSED_GROUPS)) for (const w of words) out.set(w, lemma);
  return out;
})();
export function isClosedClass(word: string): boolean {
  return closedClass.has(formKey(word));
}

const IRREGULAR_PRESENT_PARTICIPLES: Record<string, string> = { "être": "étant", avoir: "ayant", savoir: "sachant" };
const DETERMINERS = ["le ", "la ", "les ", "l'", "un ", "une ", "des ", "du ", "de la ", "mon ", "ma ", "mes ", "ton ", "ta ", "tes ", "son ", "sa ", "ses ", "ce ", "cet ", "cette ", "notre ", "votre ", "leur "];

function stripDeterminer(word: string): string {
  for (const d of DETERMINERS) if (word.startsWith(d)) return word.slice(d.length);
  return word;
}

/** Lexicon.stripReflexive */
export function stripReflexive(verb: string): { verb: string; reflexive: boolean } {
  const v = normalize(verb);
  if (v.startsWith("se ")) return { verb: v.slice(3), reflexive: true };
  if (v.startsWith("s'")) return { verb: v.slice(2), reflexive: true };
  return { verb: v, reflexive: false };
}

/** Participles that never agree (Lexicon.invariableParticiples). */
export const INVARIABLE_PARTICIPLES = new Set(["été", "pu", "plu", "nui", "lui", "relui", "ri", "souri", "suffi"]);

/** Lexicon.agree */
export function agree(pp: string, auxiliary: string, feminine: boolean, plural: boolean): string {
  if (auxiliary === "avoir" || INVARIABLE_PARTICIPLES.has(pp)) return pp;
  let form = pp;
  if (feminine) form += "e";
  if (plural && !(form.endsWith("s") || form.endsWith("x"))) form += "s";
  return form;
}

const isNumberChar = (s: string) => /\p{N}/u.test(s);

export class Lexicon {
  readonly nouns: Record<string, NounEntry>;
  readonly adjectives: Record<string, AdjectiveEntry>;
  readonly verbs: Record<string, VerbEntry>;
  readonly etreVerbs: Set<string>;
  readonly modifiers: Set<string>;
  private readonly pluralToLemma = new Map<string, string>();
  private readonly participleToVerbs = new Map<string, string[]>();
  private readonly adjectiveFormFamily = new Map<string, Set<string>>();
  private readonly formToLemmas = new Map<string, Set<string>>();
  private readonly formToAgreements = new Map<string, Set<string>>();
  /** Each verb's place in the frequency order, 0 for the most frequent. */
  private readonly verbRanks = new Map<string, number>();

  constructor(file: LexiconFile) {
    this.nouns = file.nouns;
    this.adjectives = file.adjectives ?? {};
    this.verbs = file.verbs;
    this.etreVerbs = new Set(file.etreVerbs);
    this.modifiers = new Set(file.modifiers ?? []);
    (file.verbOrder ?? []).forEach((v, i) => { if (!this.verbRanks.has(v)) this.verbRanks.set(v, i); });
    for (const [lemma, noun] of Object.entries(file.nouns)) {
      if (noun.pl && noun.pl !== lemma && !this.pluralToLemma.has(noun.pl)) this.pluralToLemma.set(noun.pl, lemma);
    }
    for (const [verb, entry] of Object.entries(file.verbs)) {
      if (!entry.pp) continue;
      for (const f of [false, true]) for (const p of [false, true]) {
        const form = agree(entry.pp, "être", f, p);
        if (isClosedClass(form)) continue;
        const list = this.participleToVerbs.get(form) ?? [];
        if (!list.includes(verb)) list.push(verb);
        this.participleToVerbs.set(form, list);
      }
    }
    for (const a of Object.values(this.adjectives)) {
      const forms = [a.ms, a.fs, a.mp, a.fp].filter((x): x is string => x != null);
      const family = new Set(forms);
      for (const form of forms) {
        const s = this.adjectiveFormFamily.get(form) ?? new Set<string>();
        for (const x of family) s.add(x);
        this.adjectiveFormFamily.set(form, s);
      }
    }
    const add = (form: string | null | undefined, lemma: string) => {
      if (!form) return;
      const k = formKey(form);
      const s = this.formToLemmas.get(k) ?? new Set<string>();
      s.add(lemma);
      this.formToLemmas.set(k, s);
    };
    for (const [lemma, noun] of Object.entries(file.nouns)) {
      add(lemma, lemma);
      add(noun.pl, lemma);
    }
    for (const [lemma, a] of Object.entries(this.adjectives)) for (const form of [lemma, a.ms, a.fs, a.mp, a.fp]) add(form, lemma);
    for (const [verb, entry] of Object.entries(file.verbs)) {
      add(verb, verb);
      for (const table of [entry.pres, entry.impf, entry.fut, entry.cond, entry.subj]) for (const form of table ?? []) add(form, verb);
      if (entry.pp) for (const f of [false, true]) for (const p of [false, true]) add(agree(entry.pp, "être", f, p), verb);
      const special = IRREGULAR_PRESENT_PARTICIPLES[verb];
      if (special) add(special, verb);
      else {
        const nous = entry.pres?.[3] ?? null;
        if (nous && nous.endsWith("ons")) add(nous.slice(0, -3) + "ant", verb);
      }
    }
    const addAgreement = (form: string | null | undefined, a: Agreement) => {
      if (!form) return;
      const k = formKey(form);
      const s = this.formToAgreements.get(k) ?? new Set<string>();
      s.add(agreementKey(a));
      this.formToAgreements.set(k, s);
    };
    for (const a of Object.values(this.adjectives)) {
      addAgreement(a.ms, { gender: "m", plural: false });
      addAgreement(a.fs, { gender: "f", plural: false });
      addAgreement(a.mp, { gender: "m", plural: true });
      addAgreement(a.fp, { gender: "f", plural: true });
    }
    for (const entry of Object.values(file.verbs)) {
      if (!entry.pp) continue;
      for (const f of [false, true]) for (const p of [false, true]) {
        const form = agree(entry.pp, "être", f, p);
        if (isClosedClass(form)) continue;
        addAgreement(form, { gender: f ? "f" : "m", plural: p });
      }
    }
  }

  /** Agreement keys ("f|s") an adjective form or past participle carries. */
  agreements(word: string): Set<string> {
    return this.formToAgreements.get(formKey(word)) ?? new Set();
  }
  agreementsList(word: string): Agreement[] {
    return [...this.agreements(word)].map(keyToAgreement);
  }

  lemmas(word: string): Set<string> {
    const w = formKey(word);
    const out = new Set(this.formToLemmas.get(w) ?? []);
    const closed = closedClass.get(w);
    if (closed !== undefined) out.add(closed);
    if (out.size === 0 && [...w].some(isNumberChar)) out.add(w);
    if (out.size === 0 && w.includes("-")) {
      const parts = w.split("-").filter((p) => p.length > 0);
      if (parts.length > 1 && parts.every((p) => this.lemmas(p).size > 0)) out.add(w);
    }
    return out;
  }

  knows(word: string): boolean {
    return this.lemmas(word).size > 0;
  }

  lookupNoun(word: string): NounFact | null {
    const w = stripDeterminer(normalize(word));
    for (const candidate of [w, w.replaceAll("oeu", "œu").replaceAll("oei", "œi")]) {
      const n = Object.hasOwn(this.nouns, candidate) ? this.nouns[candidate] : undefined;
      if (n) return { lemma: candidate, gender: n.g, plural: n.pl ?? null };
      const lemma = this.pluralToLemma.get(candidate);
      if (lemma && Object.hasOwn(this.nouns, lemma)) {
        const m = this.nouns[lemma];
        return { lemma, gender: m.g, plural: m.pl ?? null };
      }
    }
    return null;
  }

  isModifier(word: string): boolean {
    if (this.modifiers.has(normalize(word))) return true;
    const n = this.lookupNoun(word);
    return n ? this.modifiers.has(n.lemma) : false;
  }

  adjectiveForms(word: string): Set<string> | null {
    return this.adjectiveFormFamily.get(normalize(word)) ?? null;
  }

  verbForParticiple(word: string): string | null {
    const verbs = this.participleToVerbs.get(normalize(word));
    return verbs && verbs.length === 1 ? verbs[0] : null;
  }

  isPastParticiple(word: string): boolean {
    return this.participleToVerbs.has(normalize(word));
  }

  verb(v: string): VerbEntry | undefined {
    return Object.hasOwn(this.verbs, v) ? this.verbs[v] : undefined;
  }

  auxiliaryOf(verb: string): string | null {
    const { verb: v, reflexive } = stripReflexive(verb);
    const entry = this.verb(v);
    if (!entry) return null;
    return reflexive ? "être" : entry.aux;
  }

  /** The most frequent of these verbs; a verb the order doesn't list comes after the ones it does. */
  mostFrequent(candidates: Iterable<string>): string | null {
    let best: string | null = null;
    for (const c of candidates) {
      if (best === null) { best = c; continue; }
      const ra = this.verbRanks.get(c) ?? Number.MAX_SAFE_INTEGER, rb = this.verbRanks.get(best) ?? Number.MAX_SAFE_INTEGER;
      if (ra !== rb ? ra < rb : c < best) best = c;
    }
    return best;
  }

  /** The simple tenses in which `word` is a form of `verb` (Lexicon.tenses(of:verb:)). */
  tenses(word: string, verb: string): Set<Tense> {
    const entry = this.verb(stripReflexive(verb).verb);
    const out = new Set<Tense>();
    if (!entry) return out;
    const w = formKey(word);
    const tables: [Tense, (string | null)[] | null | undefined][] = [["present", entry.pres], ["imparfait", entry.impf], ["futur", entry.fut], ["conditionnel", entry.cond], ["subjonctif", entry.subj]];
    for (const [tense, table] of tables) if ((table ?? []).some((x) => x !== null && formKey(x) === w)) out.add(tense);
    return out;
  }

  conjugate(verb: string, tense: Tense, person: number): VerbFact | null {
    if (person < 1 || person > 6) return null;
    const { verb: v, reflexive } = stripReflexive(verb);
    const entry = this.verb(v);
    if (!entry) return null;
    const aux = reflexive ? "être" : entry.aux;
    const index = person - 1;
    let table: (string | null)[] | null | undefined;
    switch (tense) {
      case "present": table = entry.pres; break;
      case "imparfait": table = entry.impf; break;
      case "futur": table = entry.fut; break;
      case "conditionnel": table = entry.cond; break;
      case "subjonctif": table = entry.subj; break;
      case "passe_compose": {
        const auxVerb = aux === "avoir" ? "avoir" : "être";
        const auxForm = this.verb(auxVerb)?.pres?.[index] ?? null;
        const pp = entry.pp ?? null;
        if (!auxForm || !pp) return null;
        return { verb: v, tense, person, form: `${auxForm} ${pp}`, auxiliary: aux, pastParticiple: pp };
      }
    }
    const form = table?.[index] ?? null;
    if (!form) return null;
    return { verb: v, tense, person, form, auxiliary: aux, pastParticiple: entry.pp ?? null };
  }

  agreedForms(verb: string): Set<string> {
    const { verb: v } = stripReflexive(verb);
    const pp = this.verb(v)?.pp;
    const out = new Set<string>();
    if (!pp) return out;
    for (const f of [false, true]) for (const p of [false, true]) out.add(agree(pp, "être", f, p));
    return out;
  }
}

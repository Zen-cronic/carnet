// TypeScript port of carnet ios/Carnet/AI/CheckResult.swift (types) and ios/Carnet/AI/AnswerChecker.swift
// (FactVerifier, AnswerChecker, checkExplanation), carnet main 8242bfd.

import { Lexicon, normalize, stripReflexive, looseTense } from "./lexicon.ts";
import { Tokenizer } from "./check-presentation.ts";

export interface GrammarFact { kind: string; word: string; value: string; tense: string; person: number }
export interface Mistake { span: string; type: string; facts: GrammarFact[]; correction: string; explanation: string }
export interface CheckResult { corrected: string; mistakes: Mistake[] }

export type FactRuling =
  | { kind: "confirmed" }
  | { kind: "corrected"; value: string }
  | { kind: "contradicted" }
  | { kind: "unverifiable" };
const CONFIRMED: FactRuling = { kind: "confirmed" };
const CONTRADICTED: FactRuling = { kind: "contradicted" };
const UNVERIFIABLE: FactRuling = { kind: "unverifiable" };
const corrected = (value: string): FactRuling => ({ kind: "corrected", value });

const AUX_WORDS = ["être", "etre", "avoir"];

export const FactVerifier = {
  verify(f: GrammarFact, lexicon: Lexicon): FactRuling {
    let kind = normalize(f.kind);
    const value = normalize(f.value);
    if ((kind === "agreement" || kind === "form") && AUX_WORDS.includes(value)) kind = "auxiliary";
    switch (kind) {
      case "gender": return FactVerifier.gender(f.word, value, lexicon);
      case "auxiliary": return FactVerifier.auxiliary(f.word, value, lexicon);
      case "form": return FactVerifier.form(f.word, value, f.tense, f.person, lexicon);
      case "agreement": return FactVerifier.agreement(f.word, value, lexicon);
      default: return UNVERIFIABLE;
    }
  },

  gender(word: string, value: string, lexicon: Lexicon): FactRuling {
    const stated = FactVerifier.statedGender(value);
    if (!stated) return UNVERIFIABLE;
    const noun = lexicon.lookupNoun(word);
    if (!noun) return UNVERIFIABLE;
    if (lexicon.isModifier(word)) return UNVERIFIABLE;
    if (noun.gender === "mf") return CONFIRMED;
    return stated === noun.gender ? CONFIRMED : corrected(FactVerifier.genderWord(noun.gender));
  },

  auxiliary(word: string, value: string, lexicon: Lexicon): FactRuling {
    if (AUX_WORDS.includes(normalize(word))) return UNVERIFIABLE;
    const stated = FactVerifier.statedAuxiliary(value);
    const verb = FactVerifier.resolveVerb(word, lexicon);
    const aux = verb ? lexicon.auxiliaryOf(verb) : null;
    if (!stated || !verb || !aux) return UNVERIFIABLE;
    if (aux === "both") return CONFIRMED;
    return stated === aux ? CONFIRMED : corrected(aux);
  },

  form(word: string, value: string, tenseText: string, person: number, lexicon: Lexicon): FactRuling {
    const tense = looseTense(tenseText);
    if (!tense || person < 1 || person > 6) return UNVERIFIABLE;
    const verb = FactVerifier.resolveVerb(word, lexicon);
    if (!verb) return UNVERIFIABLE;
    const fact = lexicon.conjugate(verb, tense, person);
    if (!fact) return UNVERIFIABLE;
    const got = FactVerifier.stripPronouns(value);
    if (tense !== "passe_compose") return got === FactVerifier.stripPronouns(fact.form) ? CONFIRMED : corrected(fact.form);
    const pp = fact.pastParticiple;
    if (!pp) return UNVERIFIABLE;
    const tokens = got.split(" ").filter((t) => t.length > 0);
    if (tokens.length < 1 || tokens.length > 2) return UNVERIFIABLE;
    const participle = tokens[tokens.length - 1];
    const agreed = lexicon.agreedForms(verb);
    const auxForms: [string, string | null][] = [
      ["être", lexicon.verb("être")?.pres?.[person - 1] ?? null],
      ["avoir", lexicon.verb("avoir")?.pres?.[person - 1] ?? null],
    ];
    const allowed = fact.auxiliary === "both" ? ["être", "avoir"] : [fact.auxiliary === "avoir" ? "avoir" : "être"];
    const usedAux = tokens.length === 2 ? (auxForms.find(([, v]) => v === tokens[0])?.[0] ?? null) : null;
    if (tokens.length === 2 && (usedAux === null || !allowed.includes(usedAux))) {
      return fact.auxiliary === "avoir" ? corrected(fact.form) : CONTRADICTED;
    }
    const auxes = usedAux !== null ? [usedAux] : allowed;
    if (auxes.includes("être") && agreed.has(participle)) return CONFIRMED;
    if (auxes.includes("avoir")) {
      if (participle === pp) return CONFIRMED;
      if (agreed.has(participle)) return UNVERIFIABLE;
    }
    return fact.auxiliary === "avoir" ? corrected(tokens.length === 2 ? fact.form : pp) : CONTRADICTED;
  },

  agreement(word: string, value: string, lexicon: Lexicon): FactRuling {
    if (FactVerifier.statedGender(value) !== null) return FactVerifier.gender(word, value, lexicon);
    const stated = FactVerifier.stripPronouns(value).split(" ").filter((t) => t.length > 0).pop() ?? "";
    // An adjective is ruled on as one when the stated form is one of its forms, even when a verb's
    // participle is spelt the same way ("parfait: parfaite").
    const adjForms = lexicon.adjectiveForms(word);
    if (adjForms && adjForms.has(stated)) return CONFIRMED;
    const verb = FactVerifier.resolveVerb(word, lexicon);
    const aux = verb ? lexicon.auxiliaryOf(verb) : null;
    const pp = verb ? lexicon.verb(stripReflexive(verb).verb)?.pp : null;
    if (verb && aux && pp) {
      const agreed = lexicon.agreedForms(verb);
      if (aux === "avoir") {
        if (stated === pp) return CONFIRMED;
        return agreed.has(stated) ? UNVERIFIABLE : CONTRADICTED;
      }
      return agreed.has(stated) ? CONFIRMED : CONTRADICTED;
    }
    const forms = lexicon.adjectiveForms(word);
    if (forms) return forms.has(stated) ? CONFIRMED : CONTRADICTED;
    return UNVERIFIABLE;
  },

  resolveVerb(word: string, lexicon: Lexicon): string | null {
    const w = normalize(word);
    if (lexicon.verb(stripReflexive(w).verb)) return w;
    return lexicon.verbForParticiple(w);
  },

  statedGender(value: string): string | null {
    const first = normalize(value).match(/\p{L}+/u)?.[0] ?? "";
    if (["m", "masc", "masculin", "masculine", "male"].includes(first)) return "m";
    if (["f", "fem", "fém", "féminin", "feminin", "feminine", "female"].includes(first)) return "f";
    return null;
  },

  statedAuxiliary(value: string): string | null {
    const v = normalize(value);
    if (v.includes("être") || v.includes("etre")) return "être";
    if (v.includes("avoir")) return "avoir";
    return null;
  },

  genderWord(g: string): string {
    return g === "m" ? "masculin" : "féminin";
  },

  stripPronouns(text: string): string {
    const pronouns = ["je", "j'", "tu", "il", "elle", "on", "nous", "vous", "ils", "elles", "que", "qu'"];
    let out = normalize(text).split(/\s+/u).filter((t) => t.length > 0).join(" ");
    let changed = true;
    while (changed) {
      changed = false;
      for (const p of pronouns) {
        if (p.endsWith("'") && out.startsWith(p)) {
          out = out.slice(p.length).replace(/^[\p{Zs}\t]+|[\p{Zs}\t]+$/gu, "");
          changed = true;
        } else if (out.startsWith(p + " ")) {
          out = out.slice(p.length + 1);
          changed = true;
        }
      }
    }
    return out;
  },
};

export type FactStatus = "confirmed" | "corrected" | "dropped" | "unverified";
export interface FactCheckRecord {
  mistake: number;
  factIndex: number | null;
  source: "fact" | "explanation";
  kind: string;
  word: string;
  stated: string;
  status: FactStatus;
  dictionary: string | null;
}
export type Chip = "corrected_by_dictionary" | "checked" | "unchecked";

export class CheckReport {
  readonly records: FactCheckRecord[];
  readonly chip: Chip;
  readonly confirmed: number;
  readonly corrected: number;
  readonly dropped: number;
  readonly unverified: number;
  constructor(records: FactCheckRecord[]) {
    this.records = records;
    this.confirmed = records.filter((r) => r.status === "confirmed").length;
    this.corrected = records.filter((r) => r.status === "corrected").length;
    this.dropped = records.filter((r) => r.status === "dropped").length;
    this.unverified = records.filter((r) => r.status === "unverified").length;
    this.chip = this.corrected + this.dropped > 0 ? "corrected_by_dictionary" : this.confirmed > 0 ? "checked" : "unchecked";
  }
  status(mistake: number, fact: number): FactCheckRecord | undefined {
    return this.records.find((r) => r.source === "fact" && r.mistake === mistake && r.factIndex === fact);
  }
}

const LETTERS = "a-zàâçéèêëîïôûùüÿœæ\\-";
// NSRegularExpression's \b is Unicode-aware; JavaScript's is ASCII-only, so it is written as lookarounds.
const WORD = "[\\p{L}\\p{N}\\p{M}_]";
const GENDER_PATTERNS = [
  new RegExp(`(?:le mot |le nom |« ?|")?([${LETTERS}]+)(?: ?»|")? est (?:un nom )?(masculin|féminin|feminin)`, "giud"),
  new RegExp(`(?<!${WORD})([${LETTERS}]+)['"»]? is (?:an? )?(masculine|feminine)`, "giud"),
];
const AUXILIARY_PATTERN = new RegExp(
  `([${LETTERS}]+(?:er|ir|re|oir))(?!${WORD})[^.;]{0,40}?(?:se conjugue|se construit|est conjugué|utilise|prend|demande|takes|uses|requires|needs|is conjugated|goes with)[^.;]{0,20}?(?:l'auxiliaire |the auxiliary )?(être|etre|avoir)`,
  "giud",
);

const AUXILIARY_FORMS = new Set([
  "ai", "as", "a", "avons", "avez", "ont", "avais", "avait", "avions", "aviez", "avaient",
  "suis", "es", "est", "sommes", "êtes", "sont", "étais", "était", "étions", "étiez", "étaient",
]);
const BETWEEN_AUX_AND_PP = new Set(["pas", "jamais", "plus", "rien", "bien", "mal", "déjà", "encore", "toujours", "souvent", "vraiment", "enfin", "vite"]);
const ASPIRATED_H = new Set(["haïr", "hanter", "hâter", "hausser", "heurter", "hisser", "hocher", "hurler"]);

export const AnswerChecker = {
  check(answer: CheckResult, lexicon: Lexicon): { checked: CheckResult; report: CheckReport } {
    const checked: CheckResult = { corrected: answer.corrected, mistakes: answer.mistakes.map((m) => ({ ...m, facts: [...m.facts] })) };
    let records: FactCheckRecord[] = [];
    const reflexive = AnswerChecker.reflexiveVerbs(answer.corrected, lexicon);
    answer.mistakes.forEach((mistake, i) => {
      const kept: GrammarFact[] = [];
      for (const original of mistake.facts) {
        const fact = AnswerChecker.reflexiveReading(original, reflexive, lexicon);
        const ruling = FactVerifier.verify(fact, lexicon);
        const record = (status: FactStatus, index: number | null, dictionary: string | null = null) =>
          records.push({ mistake: i, factIndex: index, source: "fact", kind: original.kind, word: original.word, stated: original.value, status, dictionary });
        switch (ruling.kind) {
          case "confirmed":
            record("confirmed", kept.length);
            kept.push(original);
            break;
          case "corrected":
            record("corrected", kept.length, ruling.value);
            kept.push({ ...original, value: ruling.value });
            break;
          case "contradicted":
            record("dropped", null);
            break;
          case "unverifiable":
            record("unverified", kept.length);
            kept.push(original);
            break;
        }
      }
      checked.mistakes[i].facts = kept;
      const [text, claims] = AnswerChecker.checkExplanation(mistake.explanation, i, mistake, lexicon, reflexive);
      checked.mistakes[i].explanation = text;
      records = records.concat(claims);
    });
    return { checked, report: new CheckReport(records) };
  },

  /** The verbs the sentence uses reflexively in a compound tense (Swift AnswerChecker.reflexiveVerbs). */
  reflexiveVerbs(sentence: string, lexicon: Lexicon): Set<string> {
    const keys = Tokenizer.tokens(sentence).map((t) => t.key);
    const subject = (i: number): string | null => {
      let j = i - 1;
      while (j >= 0 && (keys[j] === "ne" || keys[j] === "n'")) j -= 1;
      if (j < 0) return null;
      return keys[j] === "j'" ? "je" : keys[j];
    };
    const out = new Set<string>();
    for (let i = 0; i < keys.length; i++) {
      let reflexive: boolean;
      switch (keys[i]) {
        case "se": case "s'": reflexive = true; break;
        case "me": case "m'": reflexive = subject(i) === "je"; break;
        case "te": case "t'": reflexive = subject(i) === "tu"; break;
        case "nous": case "vous": reflexive = subject(i) === keys[i]; break;
        default: reflexive = false;
      }
      if (!reflexive) continue;
      let a = i + 1;
      if (a < keys.length && (keys[a] === "y" || keys[a] === "en")) a += 1;
      if (!(a < keys.length && AUXILIARY_FORMS.has(keys[a]))) continue;
      let p = a + 1;
      while (p < keys.length && p <= a + 2 && BETWEEN_AUX_AND_PP.has(keys[p])) p += 1;
      if (!(p < keys.length)) continue;
      const verb = lexicon.verbForParticiple(keys[p]);
      if (!verb) continue;
      out.add(stripReflexive(verb).verb);
    }
    return out;
  },

  reflexiveReading(fact: GrammarFact, verbs: Set<string>, lexicon: Lexicon): GrammarFact {
    if (verbs.size === 0) return fact;
    const kind = normalize(fact.kind);
    const auxiliaryClaim = kind === "auxiliary" || ((kind === "agreement" || kind === "form") && ["être", "etre", "avoir"].includes(normalize(fact.value)));
    const word = normalize(fact.word);
    if (!auxiliaryClaim || stripReflexive(word).reflexive) return fact;
    const verb = lexicon.verb(word) ? word : lexicon.verbForParticiple(word);
    if (!verb || !verbs.has(verb)) return fact;
    return { ...fact, word: AnswerChecker.reflexiveName(verb) };
  },

  reflexiveName(verb: string): string {
    const first = [...verb][0];
    const vowel = first !== undefined && [..."aeiouyàâäéèêëîïôöùûüœæ"].includes(first);
    const muteH = verb.startsWith("h") && !ASPIRATED_H.has(verb);
    return vowel || muteH ? `s'${verb}` : `se ${verb}`;
  },

  checkExplanation(text: string, mistake: number, owner: Mistake, lexicon: Lexicon, reflexive: Set<string> = new Set()): [string, FactCheckRecord[]] {
    const words = (s: string): Set<string> => {
      const out = new Set<string>();
      for (const w of normalize(s).split(/[^\p{L}-]+/u).filter((x) => x.length > 0)) {
        out.add(w);
        const lemma = lexicon.lookupNoun(w)?.lemma;
        if (lemma) out.add(lemma);
        const verb = FactVerifier.resolveVerb(w, lexicon);
        if (verb) out.add(stripReflexive(verb).verb);
      }
      return out;
    };
    const subjects = new Set<string>();
    for (const s of [...owner.facts.map((f) => f.word), owner.span, owner.correction]) for (const w of words(s)) subjects.add(w);
    const matchable = text.replaceAll("’", "'");
    const edits: [number, number, string][] = [];
    const records: FactCheckRecord[] = [];
    const consider = (kind: string, word: string, stated: string, range: [number, number], ruling: () => FactRuling, english: boolean) => {
      const ws = words(word);
      if (![...ws].some((w) => subjects.has(w))) return;
      const r = ruling();
      if (r.kind === "confirmed") {
        records.push({ mistake, factIndex: null, source: "explanation", kind, word, stated, status: "confirmed", dictionary: null });
      } else if (r.kind === "corrected") {
        let replacement = r.value;
        if (english && kind === "gender") replacement = r.value === "masculin" ? "masculine" : "feminine";
        edits.push([range[0], range[1], replacement]);
        records.push({ mistake, factIndex: null, source: "explanation", kind, word, stated, status: "corrected", dictionary: r.value });
      }
    };
    GENDER_PATTERNS.forEach((pattern, n) => {
      for (const m of matchable.matchAll(pattern)) {
        const [ws, we] = m.indices![1]!;
        const [vs, ve] = m.indices![2]!;
        if (edits.some(([s, e]) => Math.min(e, ve) - Math.max(s, vs) > 0)) continue;
        const word = matchable.slice(ws, we), stated = matchable.slice(vs, ve);
        consider("gender", word, stated, [vs, ve], () => FactVerifier.gender(word, stated, lexicon), n === 1);
      }
    });
    const endsWithReflexivePronoun = (s: string) => ["se ", "s'"].some((p) => {
      if (!s.endsWith(p)) return false;
      const before = [...s.slice(0, s.length - p.length)].at(-1);
      return before === undefined || !/^\p{L}$/u.test(before);
    });
    for (const m of matchable.matchAll(AUXILIARY_PATTERN)) {
      const [ws, we] = m.indices![1]!;
      const [vs, ve] = m.indices![2]!;
      const written = matchable.slice(ws, we), stated = matchable.slice(vs, ve);
      const base = normalize(written);
      const pronominal = endsWithReflexivePronoun(matchable.slice(0, ws).toLowerCase());
      const word = pronominal || reflexive.has(base) ? AnswerChecker.reflexiveName(base) : written;
      consider("auxiliary", word, stated, [vs, ve], () => FactVerifier.auxiliary(word, stated, lexicon), false);
    }
    let out = text;
    for (const [s, e, rep] of [...edits].sort((a, b) => b[0] - a[0])) out = out.slice(0, s) + rep + out.slice(e);
    return [out, records];
  },
};

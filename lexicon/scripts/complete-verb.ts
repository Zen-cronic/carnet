// Fills the cells of a conjugation table that the corpus never attests but
// that follow from attested forms of the same verb by a rule with no
// exceptions among the verbs it is applied to. Each filled cell is reported
// so the output can mark it as derived.
//
// Rules, in the order they run:
//   1. imparfait: one stem for all six persons (with the -cer/-ger spelling change).
//   2. futur and conditionnel: one stem ending in r for all twelve cells.
//   3. présent nous/vous from the imparfait stem.
//   4. subjonctif nous/vous from each other, else from the imparfait nous/vous.
//   5. subjonctif je/tu/il/ils from each other, and subjonctif ils <-> présent ils.
//   6. présent je/tu/il/ils of -er verbs from each other.
//   7. présent je = tu for other verbs when the form ends in s or x (suis, peux).
// Verbs whose forms break a rule are listed below and skip it; those verbs are
// all fully attested in the corpus.

export type Tables = {
  pres: (string | null)[];
  impf: (string | null)[];
  fut: (string | null)[];
  cond: (string | null)[];
  subj: (string | null)[];
};

const FAIRE = ['faire', 'refaire', 'défaire', 'satisfaire', 'contrefaire', 'parfaire', 'surfaire'];
// Impersonal verbs: only the third person singular exists.
const IMPERSONAL = new Set(['falloir', 'pleuvoir', 'neiger', 'grêler', 'bruiner', 'venter']);
// Subjonctif nous/vous differs from the imparfait nous/vous.
const SUBJ_PLURAL_FROM_SINGULAR = new Set([...FAIRE, 'pouvoir', 'savoir']);
// Subjonctif ils differs from présent ils.
const SUBJ_DIFFERS_FROM_PRESENT = new Set([...FAIRE, 'être', 'avoir', 'aller', 'pouvoir', 'savoir', 'vouloir', 'valoir', 'revaloir', 'équivaloir', 'prévaloir', 'falloir']);
// Présent vous does not end in -ez.
const IRREGULAR_PRESENT_VOUS = new Set([...FAIRE, 'être', 'dire', 'redire']);
const NO_RULES = new Set(['être', 'avoir']);

const IMPF_END = ['ais', 'ais', 'ait', 'ions', 'iez', 'aient'];
const FUT_END = ['ai', 'as', 'a', 'ons', 'ez', 'ont'];
const COND_END = ['ais', 'ais', 'ait', 'ions', 'iez', 'aient'];

// Stem before a/o and stem before i/e for verbs in -cer and -ger
// (commençait/commencions, mangeait/mangions).
function stemPair(lemma: string, stem: string, before: 'a' | 'i'): { a: string; i: string } {
  if (lemma.endsWith('ger')) {
    if (before === 'a') return { a: stem, i: stem.replace(/ge$/, 'g') };
    return { a: stem.replace(/g$/, 'ge'), i: stem };
  }
  if (lemma.endsWith('cer')) {
    if (before === 'a') return { a: stem, i: stem.replace(/ç$/, 'c') };
    return { a: stem.replace(/c$/, 'ç'), i: stem };
  }
  return { a: stem, i: stem };
}

export function completeVerb(lemma: string, t: Tables): string[] {
  const derived: string[] = [];
  if (NO_RULES.has(lemma) || IMPERSONAL.has(lemma)) return derived;
  const set = (tense: keyof Tables, p: number, form: string) => {
    if (t[tense][p] === null) {
      t[tense][p] = form;
      derived.push(`${tense}:${p}`);
    }
  };

  // 1. Imparfait
  let impfStem: { a: string; i: string } | null = null;
  for (let p = 0; p < 6 && !impfStem; p++) {
    const f = t.impf[p];
    if (f && f.endsWith(IMPF_END[p])) {
      impfStem = stemPair(lemma, f.slice(0, -IMPF_END[p].length), p === 3 || p === 4 ? 'i' : 'a');
    }
  }
  if (impfStem) {
    const s = impfStem;
    const expected = IMPF_END.map((e, p) => (p === 3 || p === 4 ? s.i : s.a) + e);
    // Only fill when every attested form agrees with the stem.
    if (t.impf.every((f, p) => f === null || f === expected[p])) {
      expected.forEach((f, p) => set('impf', p, f));
    } else impfStem = null;
  }

  // 2. Futur and conditionnel
  let rStem: string | null = null;
  for (let p = 0; p < 6 && !rStem; p++) {
    const f = t.fut[p];
    if (f && f.endsWith('r' + FUT_END[p])) rStem = f.slice(0, -FUT_END[p].length);
    const c = t.cond[p];
    if (!rStem && c && c.endsWith('r' + COND_END[p])) rStem = c.slice(0, -COND_END[p].length);
  }
  if (rStem) {
    const s = rStem;
    const fut = FUT_END.map((e) => s + e);
    const cond = COND_END.map((e) => s + e);
    if (t.fut.every((f, p) => f === null || f === fut[p]) && t.cond.every((f, p) => f === null || f === cond[p])) {
      fut.forEach((f, p) => set('fut', p, f));
      cond.forEach((f, p) => set('cond', p, f));
    }
  }

  // 3. Présent nous/vous
  if (impfStem) {
    set('pres', 3, impfStem.a + 'ons');
    if (!IRREGULAR_PRESENT_VOUS.has(lemma)) set('pres', 4, impfStem.i + 'ez');
  }

  // 4. Subjonctif nous/vous
  if (SUBJ_PLURAL_FROM_SINGULAR.has(lemma)) {
    const one = t.subj[0] ?? t.subj[2];
    if (one && one.endsWith('e')) {
      set('subj', 3, one.slice(0, -1) + 'ions');
      set('subj', 4, one.slice(0, -1) + 'iez');
    }
  } else {
    const s1 = t.subj[3]?.endsWith('ions') ? t.subj[3].slice(0, -4) : null;
    const s2 = t.subj[4]?.endsWith('iez') ? t.subj[4].slice(0, -3) : null;
    const stem = s1 ?? s2 ?? (impfStem ? impfStem.i : null);
    if (stem) {
      set('subj', 3, stem + 'ions');
      set('subj', 4, stem + 'iez');
    }
  }

  // 5. Subjonctif je/tu/il/ils, and subjonctif ils <-> présent ils
  if (!SUBJ_DIFFERS_FROM_PRESENT.has(lemma)) {
    if (t.subj[5] === null && t.pres[5]?.endsWith('ent')) set('subj', 5, t.pres[5]);
    if (t.pres[5] === null && t.subj[5]?.endsWith('ent')) set('pres', 5, t.subj[5]);
  }
  const subjStem =
    t.subj[0]?.endsWith('e') ? t.subj[0].slice(0, -1)
      : t.subj[2]?.endsWith('e') ? t.subj[2].slice(0, -1)
        : t.subj[1]?.endsWith('es') ? t.subj[1].slice(0, -2)
          : t.subj[5]?.endsWith('ent') ? t.subj[5].slice(0, -3)
            : null;
  if (subjStem) {
    const forms = [subjStem + 'e', subjStem + 'es', subjStem + 'e', null, null, subjStem + 'ent'];
    if ([0, 1, 2, 5].every((p) => t.subj[p] === null || t.subj[p] === forms[p])) {
      for (const p of [0, 1, 2, 5]) set('subj', p, forms[p]!);
    }
  }

  // 6. Présent je/tu/il/ils of -er verbs
  if (lemma.endsWith('er') && lemma !== 'aller') {
    const stem =
      t.pres[0]?.endsWith('e') ? t.pres[0].slice(0, -1)
        : t.pres[2]?.endsWith('e') ? t.pres[2].slice(0, -1)
          : t.pres[1]?.endsWith('es') ? t.pres[1].slice(0, -2)
            : t.pres[5]?.endsWith('ent') ? t.pres[5].slice(0, -3)
              : null;
    if (stem) {
      const forms = [stem + 'e', stem + 'es', stem + 'e', null, null, stem + 'ent'];
      if ([0, 1, 2, 5].every((p) => t.pres[p] === null || t.pres[p] === forms[p])) {
        for (const p of [0, 1, 2, 5]) set('pres', p, forms[p]!);
      }
    }
    // Subjonctif singular of -er verbs equals the présent singular.
    if (t.subj[0] === null && t.pres[0]?.endsWith('e')) {
      const s = t.pres[0].slice(0, -1);
      for (const [p, e] of [[0, 'e'], [1, 'es'], [2, 'e'], [5, 'ent']] as const) set('subj', p, s + e);
    }
  }

  // 7. Présent je/tu of verbs not in -er
  if (!lemma.endsWith('er') && lemma !== 'aller') {
    if (t.pres[1] === null && t.pres[0] && /[sx]$/.test(t.pres[0])) set('pres', 1, t.pres[0]);
    if (t.pres[0] === null && t.pres[1] && /[sx]$/.test(t.pres[1])) set('pres', 0, t.pres[1]);
  }

  return derived;
}

import assert from 'node:assert/strict';
import { readFileSync, statSync } from 'node:fs';
import { test } from 'node:test';
import {
  agreement,
  auxiliaryOf,
  conjugate,
  isEtreVerb,
  loadLexicon,
  lookupAdjective,
  lookupNoun,
  normalise,
} from '../src/lexicon.ts';

const DATA = new URL('../data/lexicon-fr.json', import.meta.url);
const SIZE_CAP = 1.5 * 1024 * 1024;
const lex = loadLexicon(DATA);
const data = lex.data;

test('nouns: common learner errors have the right gender', () => {
  const expected: Record<string, string> = {
    maison: 'f', problème: 'm', voiture: 'f', idée: 'f', appartement: 'm',
    propriétaire: 'mf', travail: 'm', semaine: 'f', ville: 'f', pays: 'm',
    eau: 'f', lait: 'm', fleur: 'f', page: 'f', musée: 'm', plage: 'f',
    journée: 'f', photo: 'f', système: 'm', thème: 'm', lycée: 'm',
    école: 'f', chanson: 'f',
  };
  for (const [word, g] of Object.entries(expected)) {
    assert.equal(lookupNoun(word)?.gender, g, word);
  }
});

test('nouns: maison is feminine with plural maisons', () => {
  assert.deepEqual(lookupNoun('maison'), { lemma: 'maison', gender: 'f', plural: 'maisons', source: 'Lexique 3.83' });
});

test('nouns: problème is masculine', () => {
  assert.equal(lookupNoun('problème')?.gender, 'm');
});

test('nouns: irregular and invariable plurals', () => {
  assert.equal(lookupNoun('travail')?.plural, 'travaux');
  assert.equal(lookupNoun('pays')?.plural, 'pays');
  assert.equal(lookupNoun('eau')?.plural, 'eaux');
});

test('nouns: lookup accepts articles, capitals, plurals and the oe spelling', () => {
  assert.equal(lookupNoun('La Maison')?.lemma, 'maison');
  assert.equal(lookupNoun("l'eau")?.gender, 'f');
  assert.equal(lookupNoun('maisons')?.lemma, 'maison');
  assert.equal(lookupNoun('soeur')?.lemma, 'sœur');
  assert.equal(lookupNoun('cœur')?.gender, 'm');
  assert.equal(lookupNoun('xyzzy'), null);
});

test('nouns: homographs with two genders are "mf"', () => {
  for (const w of ['tour', 'livre', 'mode', 'poste', 'manche']) {
    assert.equal(lookupNoun(w)?.gender, 'mf', w);
  }
});

test('nouns: epicene nouns are "mf"', () => {
  for (const w of ['élève', 'propriétaire', 'collègue', 'artiste']) {
    assert.equal(lookupNoun(w)?.gender, 'mf', w);
  }
});

test('adjectives: four forms, irregular feminines', () => {
  assert.deepEqual(
    { ...data.adjectives.beau },
    { ms: 'beau', fs: 'belle', mp: 'beaux', fp: 'belles' },
  );
  assert.equal(data.adjectives.nouveau.fs, 'nouvelle');
  assert.equal(data.adjectives.vieux.mp, 'vieux');
  assert.equal(lookupAdjective('heureuse')?.lemma, 'heureux');
});

test('verbs: aller takes être, past participle allé', () => {
  const r = conjugate('aller', 'passe_compose', 'je');
  assert.equal(r?.auxiliary, 'être');
  assert.equal(r?.pastParticiple, 'allé');
  assert.equal(r?.form, 'suis allé');
  assert.equal(data.verbs.aller.aux, 'être');
});

test('verbs: "je suis allée" agreement for a feminine subject', () => {
  assert.equal(agreement('allé', 'être', 'f', 'singular').form, 'allée');
  assert.equal(conjugate('aller', 'passe_compose', 'je', { gender: 'f' })?.form, 'suis allée');
});

test('agreement: plural, s/x endings and avoir', () => {
  assert.equal(agreement('allé', 'être', 'm', 'plural').form, 'allés');
  assert.equal(agreement('allé', 'être', 'f', 'plural').form, 'allées');
  assert.equal(agreement('mis', 'être', 'm', 'plural').form, 'mis');
  assert.equal(agreement('mis', 'être', 'f', 'plural').form, 'mises');
  assert.equal(agreement('mangé', 'avoir', 'f', 'plural').form, 'mangé');
});

test('verbs: avoir present table', () => {
  assert.deepEqual(data.verbs.avoir.pres, ['ai', 'as', 'a', 'avons', 'avez', 'ont']);
  assert.equal(conjugate('avoir', 'present', 'nous')?.form, 'avons');
});

test('verbs: être present and subjonctif tables', () => {
  assert.deepEqual(data.verbs['être'].pres, ['suis', 'es', 'est', 'sommes', 'êtes', 'sont']);
  assert.deepEqual(data.verbs['être'].subj, ['sois', 'sois', 'soit', 'soyons', 'soyez', 'soient']);
});

test('verbs: faire futur je = ferai', () => {
  assert.equal(conjugate('faire', 'futur', 'je')?.form, 'ferai');
  assert.deepEqual(data.verbs.faire.fut, ['ferai', 'feras', 'fera', 'ferons', 'ferez', 'feront']);
});

test('verbs: other tenses of common irregular verbs', () => {
  assert.equal(conjugate('pouvoir', 'subjonctif', 'il')?.form, 'puisse');
  assert.equal(conjugate('venir', 'present', 'ils')?.form, 'viennent');
  assert.equal(conjugate('finir', 'imparfait', 'nous')?.form, 'finissions');
  assert.equal(conjugate('manger', 'present', 'nous')?.form, 'mangeons');
  assert.equal(conjugate('prendre', 'conditionnel', 'vous')?.form, 'prendriez');
  assert.equal(conjugate('dire', 'present', 'vous')?.form, 'dites');
});

test('verbs: rester takes être', () => {
  assert.equal(data.verbs.rester.aux, 'être');
  assert.equal(isEtreVerb('rester'), true);
  assert.equal(conjugate('rester', 'passe_compose', 'elles', { gender: 'f' })?.form, 'sont restées');
});

test('verbs: passer takes either auxiliary', () => {
  assert.equal(data.verbs.passer.aux, 'both');
  assert.equal(auxiliaryOf('passer'), 'both');
  assert.equal(conjugate('passer', 'passe_compose', 'il')?.auxiliary, 'both');
  assert.equal(conjugate('passer', 'passe_compose', 'il')?.form, 'est passé');
  const transitive = conjugate('passer', 'passe_compose', 'il', { directObject: true });
  assert.equal(transitive?.auxiliary, 'avoir');
  assert.equal(transitive?.form, 'a passé');
  assert.equal(conjugate('sortir', 'passe_compose', 'nous', { directObject: false })?.form, 'sommes sortis');
  assert.equal(isEtreVerb('monter'), true);
});

test('verbs: reflexive use takes être', () => {
  assert.equal(isEtreVerb('se lever'), true);
  assert.equal(isEtreVerb('lever'), false);
  assert.equal(auxiliaryOf("s'appeler"), 'être');
  const r = conjugate('se lever', 'passe_compose', 'elle', { gender: 'f' });
  assert.equal(r?.auxiliary, 'être');
  assert.equal(r?.auxiliaryRule, 'reflexive');
  assert.equal(r?.form, 'est levée');
  assert.equal(conjugate('lever', 'passe_compose', 'il')?.form, 'a levé');
});

test('verbs: pronominal-only verbs take être under their bare infinitive', () => {
  // Only ever used as "s'évanouir", "se méfier": a fact that names the bare infinitive is still about être.
  for (const v of ['évanouir', 'méfier', 'souvenir', 'enfuir', 'moquer', 'envoler', 'efforcer', 'attarder']) {
    assert.equal(auxiliaryOf(v), 'être', v);
    assert.equal(isEtreVerb(v), true, v);
  }
  assert.equal(conjugate('évanouir', 'passe_compose', 'elle', { gender: 'f' })?.form, 'est évanouie');
  // "balader son chien", "débrouiller un fil": the transitive use takes avoir, so either can be right.
  for (const v of ['balader', 'débrouiller', 'acharner']) assert.equal(auxiliaryOf(v), 'both', v);
  assert.equal(auxiliaryOf('se débrouiller'), 'être');
  // A verb with an everyday non-reflexive use stays avoir.
  assert.equal(auxiliaryOf('laver'), 'avoir');
});

test('verbs: every verb has a form of its own, and verbOrder lists them most frequent first', () => {
  // Lexique also files savoir's futur and conditionnel (saurais, saurons) under "saurer", to smoke
  // herring; a lemma whose attested forms all belong to a more frequent verb is left out.
  assert.equal(data.verbs.saurer, undefined);
  assert.equal(conjugate('savoir', 'conditionnel', 'nous')?.form, 'saurions');
  assert.deepEqual(data.verbOrder, Object.keys(data.verbs));
  assert.equal(data.verbOrder.indexOf('parier') < data.verbOrder.indexOf('parer'), true);
  const seen = new Set<string>();
  for (const v of data.verbOrder) {
    const e = data.verbs[v];
    const attested = (['pres', 'impf', 'fut', 'cond', 'subj'] as const).flatMap((t) =>
      e[t].filter((f: string | null, i: number) => f !== null && !e.derived?.includes(`${t}:${i}`)));
    const forms = [...attested, ...(e.pp ? [e.pp] : [])];
    assert.ok(forms.some((f) => !seen.has(f)), v);
    for (const f of forms) seen.add(f);
  }
});

test('file: no two adjective entries and no two noun entries share two forms', () => {
  // The app ranks lemmas that share a word by frequency only among verbs; for adjectives and nouns
  // this keeps the choice from ever falling to spelling order.
  const shared = (entries: [string, (string | null)[]][]) => {
    const byForm = new Map<string, string[]>();
    for (const [lemma, forms] of entries) {
      for (const f of new Set(forms.filter((x): x is string => x !== null))) byForm.set(f, [...(byForm.get(f) ?? []), lemma]);
    }
    const pairs = new Map<string, number>();
    for (const lemmas of byForm.values()) {
      for (let i = 0; i < lemmas.length; i++) {
        for (let j = i + 1; j < lemmas.length; j++) {
          const key = [lemmas[i], lemmas[j]].sort().join('/');
          pairs.set(key, (pairs.get(key) ?? 0) + 1);
        }
      }
    }
    return [...pairs].filter(([, n]) => n >= 2).map(([k]) => k);
  };
  assert.deepEqual(shared(Object.entries(data.adjectives).map(([l, a]: [string, any]) => [l, [l, a.ms, a.fs, a.mp, a.fp]])), []);
  assert.deepEqual(shared(Object.entries(data.nouns).map(([l, n]: [string, any]) => [l, [l, n.pl]])), []);
});

test('verbs: avoir verbs are not être verbs', () => {
  for (const v of ['manger', 'faire', 'prendre', 'habiter', 'travailler']) {
    assert.equal(isEtreVerb(v), false, v);
    assert.equal(conjugate(v, 'passe_compose', 'je')?.auxiliary, 'avoir', v);
  }
});

test('verbs: unknown verb, tense or person returns null', () => {
  assert.equal(conjugate('xyzzer', 'present', 'je'), null);
  assert.equal(conjugate('aller', 'present', 'moi'), null);
  assert.equal(conjugate('falloir', 'present', 'je'), null);
});

test('required verbs are present', () => {
  for (const v of [
    'aller', 'venir', 'partir', 'arriver', 'rester', 'tomber', 'naître', 'mourir', 'être', 'avoir',
    'faire', 'prendre', 'mettre', 'voir', 'pouvoir', 'vouloir', 'devoir', 'savoir', 'dire',
    'écrire', 'lire', 'manger', 'finir', 'lever', 'habiter', 'travailler',
  ]) {
    assert.ok(data.verbs[v], v);
    assert.ok(data.verbs[v].pp, `${v} past participle`);
  }
  assert.equal(data.verbs['naître'].pp, 'né');
  assert.equal(data.verbs.mourir.pp, 'mort');
});

test('input is normalised to lowercase NFC', () => {
  assert.equal(normalise('  ÉCOLE '), 'école');
  assert.equal(normalise('école'), 'école');
  assert.equal(lookupNoun('École')?.gender, 'f');
});

test('file: under the size cap', () => {
  assert.ok(statSync(DATA).size < SIZE_CAP, `${statSync(DATA).size} bytes`);
});

test('file: counts in meta match the data', () => {
  const raw = JSON.parse(readFileSync(DATA, 'utf8'));
  assert.deepEqual(raw.meta.counts, {
    nouns: Object.keys(raw.nouns).length,
    adjectives: Object.keys(raw.adjectives).length,
    verbs: Object.keys(raw.verbs).length,
    etreVerbs: raw.etreVerbs.length,
    modifiers: raw.modifiers.length,
  });
  assert.match(raw.meta.sources[0].sha256, /^[0-9a-f]{64}$/);
  assert.equal(raw.meta.sources[0].licence, 'CC BY-SA 4.0');
});

test('file: modifiers are nouns Lexique uses mostly as adjectives or determiners', () => {
  const raw = JSON.parse(readFileSync(DATA, 'utf8'));
  for (const w of raw.modifiers) assert.ok(raw.nouns[w], `${w} is not a noun entry`);
  const modifiers = new Set(raw.modifiers);
  for (const w of ['autre', 'seul', 'seule', 'propre', 'petite', 'nouvelle']) assert.ok(modifiers.has(w), w);
  for (const w of ['maison', 'garage', 'salle', 'ami', 'voiture', 'semaine']) assert.ok(!modifiers.has(w), w);
});

test('file: every verb has five six-slot tables', () => {
  for (const [v, e] of Object.entries(data.verbs)) {
    assert.ok(['avoir', 'être', 'both'].includes(e.aux), v);
    for (const t of ['pres', 'impf', 'fut', 'cond', 'subj'] as const) {
      assert.equal(e[t].length, 6, `${v} ${t}`);
      for (const f of e[t]) assert.ok(f === null || (typeof f === 'string' && f.length > 0), `${v} ${t}`);
    }
  }
});

test('file: every etreVerbs entry is a verb with aux être or both', () => {
  for (const v of data.etreVerbs) {
    assert.ok(data.verbs[v], v);
    assert.ok(data.verbs[v].aux === 'être' || data.verbs[v].aux === 'both', v);
  }
  const listed = new Set(data.etreVerbs);
  for (const [v, e] of Object.entries(data.verbs)) {
    if (e.aux !== 'avoir') assert.ok(listed.has(v), `${v} missing from etreVerbs`);
  }
});

test('file: noun and adjective entries are well formed', () => {
  for (const [w, n] of Object.entries(data.nouns)) {
    assert.ok(['m', 'f', 'mf'].includes(n.g), w);
    assert.equal(w, w.normalize('NFC'));
    assert.equal(w, w.toLowerCase());
  }
  for (const [w, a] of Object.entries(data.adjectives)) assert.equal(a.ms, w);
});

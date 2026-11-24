# Offline French lexicon

The dictionary the on-device model must call for every grammar fact, and the oracle the eval checks gold labels against. Built from published data by `lexicon/scripts/build.ts`; the generated file is committed so the app works offline from the first launch.

## File: `lexicon/data/lexicon-fr.json`

```jsonc
{
  "meta": {
    "version": "1",
    "built": "2026-11-16",
    "sources": [ { "name": "Lexique 3.83", "url": "...", "licence": "CC BY-SA 4.0", "sha256": "..." } ],
    "counts": { "nouns": 0, "adjectives": 0, "verbs": 0, "etreVerbs": 0, "modifiers": 0 }
  },
  // lemma -> gender ("m", "f" or "mf" when both are attested) and plural form
  "nouns": { "maison": { "g": "f", "pl": "maisons" } },
  // masculine singular lemma -> the four forms
  // (optional "derived": forms filled by a regular rule, e.g. ["fp"])
  "adjectives": { "petit": { "ms": "petit", "fs": "petite", "mp": "petits", "fp": "petites" } },
  // infinitive -> auxiliary, past participle (masculine singular) and tense tables.
  // Persons are always in this order: je, tu, il/elle/on, nous, vous, ils/elles.
  // A form that is neither attested nor derivable by a regular rule is null
  // (e.g. "je" forms of falloir). Cells filled by a rule rather than read from
  // the corpus are listed in the optional "derived" array as "tense:index".
  "verbs": {
    "aller": {
      "aux": "être",            // "avoir", "être" or "both" (e.g. passer, sortir, monter)
      "pp": "allé",
      "pres": ["vais", "vas", "va", "allons", "allez", "vont"],
      "impf": ["allais", "...", "..."],
      "fut":  ["irai", "..."],
      "cond": ["irais", "..."],
      "subj": ["aille", "..."],
      "derived": ["subj:3", "subj:4"]
    }
  },
  // The verbs, most frequent first. Code that must choose between two verbs
  // sharing a form takes the more frequent one.
  "verbOrder": ["être", "avoir", "..."],
  // Verbs whose passé composé takes être under their bare infinitive: être verbs,
  // verbs that take either auxiliary, and verbs used only in the pronominal form
  // (évanouir for s'évanouir). Any other reflexive use also takes être; code applies that rule.
  "etreVerbs": ["aller", "arriver", "..."],
  // Noun entries Lexique tags more often as an adjective or determiner than as a noun.
  // Before a noun they are its adjective, so an article's gender comes from that noun.
  "modifiers": ["autre", "petite", "seul", "..."]
}
```

## Query module: `lexicon/src/lexicon.ts`

`loadLexicon(path?)`, `lookupNoun(word)`, `lookupAdjective(word)`, `conjugate(verb, tense, person, { directObject?, gender? })`, `agreement(participle, auxiliary, subjectGender, number)`, `isEtreVerb(verb)`, `auxiliaryOf(verb)`. Inputs are lowercased and NFC-normalised; `se lever` / `s'appeler` are looked up as `lever` / `appeler` with auxiliary être.

## Building and checking

```sh
npm run lexicon:build -- path/to/Lexique383.tsv     # default: lexicon/.cache/Lexique383.tsv
node lexicon/scripts/crosscheck-wiktionary.ts         # compare with Wiktionary (network)
```

See `PROVENANCE.md` for sources, checksums, selection rules and the cross-check results.

## Rules the tools apply in code

- Past participle agreement with être: add `e` for feminine, `s` for plural, unless the participle already ends in `s` or `x` (plural only).
- Elision (`j'`) is a display concern, not stored here.

## Licences

See `LICENSE-DATA`. The app code is Apache-2.0; this data is CC BY-SA 4.0 because it is derived from Lexique 3.83.

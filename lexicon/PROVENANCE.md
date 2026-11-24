# Lexicon provenance

Where every fact in `lexicon/data/lexicon-fr.json` comes from, how it was selected, what was decided by hand and what is known to be missing.

## Sources

| Source | Role | Licence | Retrieved |
|---|---|---|---|
| Lexique 3.83, B. New, C. Pallier et al. — http://www.lexique.org/databases/Lexique383/Lexique383.zip | The only bulk source: every noun, adjective, verb form, gender and frequency | CC BY-SA 4.0 | 2026-11-16 |
| English Wiktionary via the MediaWiki API — https://en.wiktionary.org/ | Cross-check of the être list (categories "French verbs taking être as auxiliary" and "French verbs taking avoir or être as auxiliary") | CC BY-SA 4.0 | 2026-11-16 |
| kaikki.org extraction of the English Wiktionary (Ylonen, T., Wiktextract) — https://kaikki.org/dictionary/French/ | Cross-check of noun genders and plurals (French noun download, `kaikki.org-dictionary-French-by-pos-noun.jsonl`), verb tables and adjective forms (per-word pages) | CC BY-SA 4.0 | 2026-11-16 |

No other dictionary or conjugation database was used. Wiktionary data is never copied in bulk: it is compared with the built file, and each disagreement was decided by hand (the decisions are in `lexicon/scripts/noun-genders.ts` and `lexicon/scripts/build.ts`).

### Checksums

| File | sha256 | Size |
|---|---|---|
| `Lexique383.zip` | `e181d132b3b0d3d87efc98d376968441b517353933011cebea5366321a6024e6` | 27,243,156 bytes |
| `Lexique383.tsv` (inside the zip; the build input) | `637ba37a767a66679c48371d673ece50cbf541b49a4e40e598963d4f3fbce52b` | 25,850,780 bytes, 142,694 data rows + header |

The TSV checksum is also written to `meta.sources[0].sha256` in the output file.

## Rebuilding

```sh
mkdir -p lexicon/.cache
curl -L -o /tmp/Lexique383.zip http://www.lexique.org/databases/Lexique383/Lexique383.zip
unzip -p /tmp/Lexique383.zip Lexique383.tsv > lexicon/.cache/Lexique383.tsv
shasum -a 256 lexicon/.cache/Lexique383.tsv     # 637ba37a...fbce52b
npm run lexicon:build -- lexicon/.cache/Lexique383.tsv --built 2026-11-23
```

The build is deterministic: the same TSV and `--built` date give a byte-identical file. The build fails if a selected noun has no gender (neither in Lexique nor in the reviewed overrides) or if a required learner word is missing.

To repeat the cross-check (network; about 2,400 small requests to kaikki.org, spaced 0.3 s apart, and two to the MediaWiki API):

```sh
curl -L -o /tmp/fr-nouns.jsonl https://kaikki.org/dictionary/French/pos-noun/kaikki.org-dictionary-French-by-pos-noun.jsonl
node lexicon/scripts/crosscheck-wiktionary.ts --nouns-file /tmp/fr-nouns.jsonl --out /tmp/crosscheck.json
```

## Selection rules

- **Nouns (6,000).** Rows with `cgram = NOM`. Entries are keyed by the singular written form, not by Lexique's lemma, so `ami` (m) and `amie` (f) are separate entries although Lexique files both under `ami`. Ranked by the summed film and book frequency of the singular and its plural; the top 6,000 are kept, plus the required learner words. A short list of non-nouns is excluded (greetings such as `bonsoir`, abbreviations such as `mme`, first names, fragments of fixed phrases; see `EXCLUDED_NOUNS`).
  - Gender: Lexique's `genre` on the singular row; if blank, the gender of the plural row of the same lemma (this fixes `maison`, whose singular row has no gender in Lexique); otherwise a reviewed override. `mf` means both genders are correct for that spelling: either a person noun with one form for both genders (`élève`, `propriétaire`) or a homograph (see below).
  - Plural: the most frequent plural row of the same lemma, preferring rows of the same gender; else a plural Lexique files as its own lemma (`bijoux`, `neveux`, `cours`); else the singular itself when it ends in s, x or z or is invariable; else `null` (mostly mass nouns such as `humour`, `électricité`).
- **Adjectives (2,000).** Rows with `cgram = ADJ`, ranked by lemma frequency. The masculine singular is the lemma; the other three forms are the most frequent row of that gender and number. Pre-vowel variants (`bel`, `nouvel`, `vieil`, `mol`, `fol`) are not separate entries, and lemmas that are really a feminine or plural form are skipped. When Lexique files a feminine under another lemma (it lists `nouvelle` as its own lemma), the form is taken only if Lexique attests it as an adjective or participle of that gender and number. A row with no number counts as the plural only when it ends in s or x (`gris`), so `deuxième` gets `deuxièmes`. When unattested, `fp` = `fs` + s, `mp` = `ms` + s (for `ms` ending in e) and `mp` = `ms` (for `ms` ending in s or x) are filled and listed in `derived` (42 adjectives). Adjectives that never change form (marron, orange, kaki, extra, super, cool and a few more; `INVARIABLE_ADJECTIVES`) have the same four forms. 24 adjectives keep a `null` form (rare or slang words such as `gay`, `maximum`, `furax`).
- **Verbs (1,008).** Rows with `cgram = VER` or `AUX`, ranked by lemma frequency: the top 1,000, plus every verb in the être list and the required learner verbs. (Until 2026-11-23 the cut was the top 400, 416 verbs in all. Everyday verbs such as conseiller, fêter, célébrer, imprimer and déménager ranked between 400 and 1,000, so the check couldn't tell a synonym swap or a misspelt form of one from a real word.) Tables come from the `infover` column: `ind:pre` → `pres`, `ind:imp` → `impf`, `ind:fut` → `fut`, `cnd:pre` → `cond`, `sub:pre` → `subj`, persons `1s 2s 3s 1p 2p 3p`. When a cell has several candidates, the most frequent wins (variant spellings such as `paie`/`paye` keep only one). A candidate is refused if its ending cannot belong to that tense and person, or if it is a form of another tense of the same verb (Lexique tags `sommes` as a subjonctif, `étaient` as a présent and `réalises` as a vous form). The past participle is the most frequent masculine singular `par:pas` row; `plaire` → `plu` and `éclore` → `éclos` are set by hand because Lexique files those forms elsewhere.
  - Lemmas left out (`EXCLUDED_VERBS`). Lexique files `saurer` (to smoke herring) with savoir's futur and conditionnel (`saurais`, `saurons`, `sauriez`), and nothing of its own: its infinitive has a frequency of 0. It ranked in the top 1,000 through those forms and claimed seven of savoir's, so it is left out before the cut (since 2026-11-24; `diminuer` takes its place). The build stops if a selected verb has no attested form of its own, every one being a form of a more frequent verb; saurer is the only such lemma.
  - Frequency order. `verbOrder` lists the verbs most frequent first (the order above), so code that has to choose between two verbs sharing a form takes the more frequent one (`parions` is a form of parier and of parer: parier).
  - Derived cells. Lexique attests only forms that occur in its corpus, so rare cells (for example `nous naîtrions`) are missing. They are filled from attested forms of the same verb by rules that have no exception among the verbs they are applied to (`lexicon/scripts/complete-verb.ts`): one imparfait stem; one futur/conditionnel stem; présent nous/vous from the imparfait stem; subjonctif nous/vous from the imparfait; subjonctif je/tu/il/ils from each other and from présent ils; présent singular of -er verbs; présent je = tu for other verbs when the form ends in s or x. Verbs that break a rule (être, avoir, aller, faire and compounds, dire, pouvoir, savoir, vouloir, valoir) skip it. Each filled cell is listed in the verb's `derived` array; 10,479 of 30,240 cells are derived (2,620 of 12,480 with 416 verbs: rarer verbs have fewer attested forms). Cells of impersonal verbs (`falloir`, `pleuvoir`) other than il stay `null`; 273 cells are `null` in total, in 27 rare, defective or impersonal verbs (falloir, éclore, pleuvoir, faillir, échoir, clore, décéder, advenir, survenir, provenir, asseoir, and verbs Lexique attests mostly through their participle, such as douer, destiner, accroupir).
- **Modifiers (401).** Noun entries whose spelling Lexique tags more often as an adjective or determiner (`ADJ`, `ADJ:ind`, `ADJ:pos`, `ADJ:num` and the other `ADJ:` tags) than as a noun, by summed film and book frequency: `autre`, `seul`, `propre`, `petite`, `nouvelle`. Lexique lists them as nouns ("un autre", "le propre de"), but in front of a noun they are that noun's adjective, so the app takes the gender an article needs from the noun after them and never from their own noun entry ("une autre fois" is about `fois`).
- **Ligature.** Lexique writes `coeur`, `soeur`, `oeil`; the build writes `cœur`, `sœur`, `œil` (every French word with `oeu` or `oei` takes the ligature). Lookups accept both spellings.

## Auxiliaries and the être list

The list is written by hand in `lexicon/scripts/build.ts`:

- **être (25):** aller, venir, arriver, partir, repartir, entrer, rester, tomber, retomber, naître, renaître, mourir, devenir, redevenir, revenir, parvenir, intervenir, survenir, advenir, provenir, décéder, apparaître, réapparaître, éclore, échoir.
- **both (13):** monter, remonter, descendre, redescendre, sortir, ressortir, rentrer, retourner, passer, repasser, demeurer, ressusciter, accourir. These take être when intransitive and avoir with a direct object (demeurer: avoir in the sense "to live somewhere"; accourir: either, same meaning).
- **Pronominal only, être (19):** accroupir, agenouiller, attarder, écrier, écrouler, efforcer, effondrer, emparer, enfuir, envoler, évader, évanouir, marrer, méfier, moquer, réfugier, soucier, souvenir, suicider. These are used only as `s'évanouir`, `se méfier` and so on, so their passé composé always takes être. Lexique files them under the bare infinitive, and a model's fact can name them that way ("évanouir: être"), so the bare entry takes être too (until 2026-11-24 it said avoir, and the check turned down a right fix to être).
- **Pronominal, or transitive with avoir (3):** acharner, balader, débrouiller. The pronominal use takes être (`se débrouiller`); the transitive one takes avoir (`balader son chien`, `débrouiller un fil`, `acharner les chiens`), so they are listed as both.
- Every other verb is avoir. Reflexive use always takes être; the query code applies that rule (`se lever`, `s'appeler`).

All 60 listed verbs are in Lexique and in the file's `etreVerbs`. The pronominal lists apply only to verbs the frequency cut selects; they do not add verbs.

### Pronominal verbs: how the list was chosen (2026-11-24)

Every selected verb that standard grammars give as essentially pronominal was looked up in Wiktionary (kaikki.org per-word pages) and sorted by its senses:

- **No sense outside the pronominal form:** agenouiller, écrier, écrouler, efforcer, effondrer, emparer, envoler, évader, évanouir, méfier, souvenir, suicider. Wiktionary has an untagged "to escape (somewhere)" for enfuir next to the pronominal "to flee"; French dictionaries give only `s'enfuir`, so it is listed with these.
- **A transitive sense marked rare, dated or literary:** accroupir (rare), attarder (rare), réfugier (dated), soucier (dated), moquer (literary). Listed as être: learners meet the pronominal use.
- **Another word with the same spelling:** marrer "to hoe" (from `marre`); `se marrer` takes être.
- **A transitive sense with no such mark:** acharner ("on avait acharné les chiens"), balader ("to give someone the runaround"), débrouiller ("to disentangle threads"). Listed as both.

Verbs with a common non-reflexive use stay avoir, even when the reflexive one is frequent (lever, laver, dépêcher, taire): their reflexive use takes être only when the fact gives the pronoun (`se lever`).

### Cross-check with Wiktionary (2026-11-16)

Compared with the categories "French verbs taking être as auxiliary" (43 pages) and "French verbs taking avoir or être as auxiliary" (19 pages):

- **Agree (30 of 38):** être — advenir, aller, arriver, décéder, devenir, entrer, intervenir, mourir, naître, parvenir, provenir, réapparaître, redevenir, renaître, rester, retomber, revenir, survenir, venir; both — descendre, monter, passer, redescendre, remonter, rentrer, repasser, ressortir, ressusciter, retourner, sortir.
- **Wiktionary says both, kept as être:** apparaître, partir, repartir, tomber. Their avoir uses are archaic or colloquial (partir "to divide", repartir "to reply", transitive slang tomber); learners are taught and tested on être.
- **Wiktionary says être, kept as both:** demeurer (avoir in the sense "to live somewhere").
- **Not in either category, kept from standard grammars:** accourir (both), échoir and éclore (être).
- **In a Wiktionary category, not in our list:** disparaître and paraître (Wiktionary: both). Kept as avoir, the form taught today; `est paru` (of a book) and `est disparu` (a state) are also correct, so graders should not mark them wrong. allumer (category "être") is a miscategorised pronominal use and stays avoir. The other category members (déguiser, marrer, paralyser, catholiciser, etc., and the spelling variants naitre, renaitre, apparaitre, paraitre) are not among the selected verbs. (marrer is selected since the list grew to 1,008, and listed as être since 2026-11-24: `se marrer`.)

## Noun genders: decisions and homographs

Lexique leaves `genre` blank on 250 of the 6,000 most frequent singular nouns and disagrees with Wiktionary on others. Every such noun was reviewed; the decisions are in `lexicon/scripts/noun-genders.ts`.

**Homographs recorded as `mf`** (two words, one spelling): tour, livre, mode, poste, manche, voile, mémoire, aide, garde, rose, vase, orange, manœuvre, vapeur, critique, mousse, pub, poêle, physique, basket, casse, crêpe, solde, moule, faux, pique, martyre, greffe, pupille, faune, cache, platine, bohème, politique, mort, somme, chèvre, pendule, boum, relâche, pourpre, basque; and avant-guerre (both genders accepted). The meaning of each gender is noted next to it in `noun-genders.ts`.

**Homographs recorded with one gender** because the other sense is rare: page (f; le page "pageboy"), geste (m), ombre (f), gauche (f), œuvre (f), radio (f), espace (m), vague (f), barbe (f), souris (f), foudre (f), claque (f), cartouche (f), finale (f), orge (f), plastique (m), major (m), matricule (m), suspense (m), môle (m), crème (f), poche (f), and, unchanged from Lexique, merci (m), champagne (m), marine (f), enseigne (f), coke (f), paillasse (f), carpe (f), période (f), cave (f), couple (m), office (m), liquide (m), coco (m), aigle (m), amour (m; feminine only in the literary plural).

**Person nouns with one form for both genders** are `mf` (élève, collègue, propriétaire, enfant, ministre, médecin, malade, architecte, the ordinals used as nouns, and the rest of the `EPICENE` list). Person nouns with a separate feminine form keep the masculine (chef, professeur, auteur, amateur); the feminine form, when frequent enough, is its own entry (amie, actrice, infirmière).

### Gender cross-check result (2026-11-16)

Against the kaikki.org French noun download (Wiktionary headword genders), on the final 6,000 nouns:

- agree: 5,727; no Wiktionary noun entry: 150 (mostly adjectives and participles used as nouns, such as `petite`, `dernier`, `malheureux`, and a few loanwords); disagree: 123.
- Every disagreement is a reviewed decision listed above: Wiktionary marks some person nouns `mf` that are kept masculine (auteur, otage, pirate, clown, reporter) and some nouns `mf` for a rare second sense that is set aside (part, boule, date, passe, période); and three Wiktionary entries look wrong (samba, calamité listed as m; géranium as f) and are kept as Lexique has them.
- Plurals: 5,595 compared, 5,574 agree. The 21 others are months and numerals (`juin`, `cent`: Lexique gives the singular), accepted variants (`barmen`/`barmans`, `golfs`/`golf`, `pare-brises`), and compound plurals where Lexique has the correct form (`hauts-commissaires`, `arrière-grands-pères`).

## Verb and adjective cross-check result (2026-11-16)

Against the kaikki.org per-word pages (Wiktionary conjugation and inflection tables):

- Verbs: all 416 verbs found; 12,722 cells compared (past participle and the five tables), **12,722 agree**, including all 2,588 derived cells that Wiktionary covers. One Lexique mis-tag found on the way (`réalises` as présent vous) was fixed in the build before this run.
- Verbs again on 2026-11-23, after the list grew to 1,008: all 1,008 found; 30,758 cells compared, 30,617 agree, including 10,303 of the 10,349 derived cells Wiktionary covers. Of the 141 others, 140 are the seven pronominal-only verbs (s'efforcer, s'envoler, s'emparer, s'écrier, s'évanouir, s'évader, s'acharner), where Wiktionary writes the reflexive pronoun into each cell (`s'envole` for our `envole`): the same forms. The last one was a Lexique mis-tag, `parions` filed as the imparfait of parier; the build now refuses an imparfait nous/vous form on another stem than the singular ("pariions"), which changes only parier. (One of those 1,008, saurer, was left out on 2026-11-24 and replaced by diminuer; see "Lemmas left out" above.)
- Adjectives: 1,783 of 2,000 found (the 217 others are mostly participles used as adjectives, such as `vu`, `arrivé`, which Wiktionary lists only as verb forms); 4,145 forms compared, 4,130 agree. The 15 others are reviewed: invariable adjectives where Wiktionary also lists a rare inflected form (marron, kaki, extra, nature, café, arrière, relax), `glacials` (Wiktionary prefers `glaciaux`; both are accepted), `brochant`, and `feu` ("late", deceased), which agrees only after a determiner (`la feue reine`) and is stored invariable.

## Known gaps and caveats

- **Attested, not exhaustive.** Lexique is a corpus of film subtitles and books; a form that never occurs is not in it. Where no rule applies, the cell is `null` and the tools return "not found" rather than guess. 208 nouns have no plural (mostly mass nouns).
- **One spelling per cell.** Verbs with two accepted spellings (payer: paie/paye; asseoir: assieds/assois) keep the more frequent one, sometimes mixing the two series across persons. Code that grades learner answers should accept either.
- **Pronominal verbs** are stored under the bare infinitive (`évanouir` for s'évanouir). Those used only in the pronominal form take être there too, and the three with a current transitive use take both (see "Auxiliaries and the être list"). A verb with a common non-reflexive use (lever, laver, dépêcher, taire) takes avoir under its bare infinitive, so its reflexive use reads as être only when the reflexive pronoun is given (`se lever`).
- **Agreement with a preceding direct object** (avoir) and with reflexive indirect objects is not modelled; `agreement()` handles être agreement with the subject only.
- **Gender of person nouns** follows the dictionaries, not current usage debates: `la ministre`, `la médecin` are accepted (`mf`), while `la cheffe`, `la professeure`, `l'autrice` are separate words.
- **Corpus noise.** Lexique's subtitle corpus brings slang and some slurs into the frequent nouns; they are kept with correct grammar data because a learner may meet them, and are never suggested by the app.
- **Lexique errors noticed and corrected**: blank genders (250 nouns, e.g. `maison`, `fin`, `page`); `mort` given only as feminine; `chéri`/`saint` blank; `nouvelle` filed as its own adjective lemma; `mal` paired with `male`; mis-tagged verb forms (`passer` listed under prendre, `allier` under aller, `sommes` as subjonctif, `étaient` as présent and subjonctif, `réalises` as présent vous); untagged plurals (`jambes` with no number); plurals filed as their own lemma (`bijoux`, `neveux`).

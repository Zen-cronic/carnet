// Noun genders set by hand. Each entry was reviewed against the English
// Wiktionary (via kaikki.org); see PROVENANCE.md. An entry is needed when
// Lexique 3.83 leaves the genre column blank, or when its gender disagrees with
// standard usage.

export type GenderOverride = { g: 'm' | 'f' | 'mf'; why: string };

// Same spelling, two words of different gender, both in common use.
export const HOMOGRAPHS: Record<string, string> = {
  tour: 'la tour (tower) / le tour (turn, trip)',
  livre: 'le livre (book) / la livre (pound)',
  mode: 'la mode (fashion) / le mode (mode, method)',
  poste: 'la poste (post office) / le poste (job, set)',
  manche: 'la manche (sleeve) / le manche (handle)',
  voile: 'la voile (sail) / le voile (veil)',
  mémoire: 'la mémoire (memory) / le mémoire (dissertation)',
  aide: "l'aide f (help) / l'aide m (assistant)",
  garde: 'la garde (guard, custody) / le garde (guard, warden)',
  rose: 'la rose (flower) / le rose (colour)',
  vase: 'le vase (vase) / la vase (mud)',
  orange: "l'orange f (fruit) / l'orange m (colour)",
  manœuvre: 'la manœuvre (manoeuvre) / le manœuvre (labourer)',
  vapeur: 'la vapeur (steam) / le vapeur (steamship)',
  critique: 'la critique (review) / le critique (critic)',
  mousse: 'la mousse (foam, moss) / le mousse (cabin boy)',
  pub: 'la pub (advert) / le pub (bar)',
  poêle: 'la poêle (frying pan) / le poêle (stove)',
  physique: 'la physique (physics) / le physique (looks)',
  basket: 'le basket (basketball) / la basket (trainer)',
  casse: 'la casse (breakage, scrapyard) / le casse (heist)',
  crêpe: 'la crêpe (pancake) / le crêpe (fabric)',
  solde: 'le solde (balance, sale) / la solde (pay)',
  moule: 'la moule (mussel) / le moule (mould)',
  faux: 'la faux (scythe) / le faux (fake)',
  pique: 'la pique (pike, jibe) / le pique (spades)',
  martyre: 'le martyre (martyrdom) / la martyre (female martyr)',
  greffe: 'la greffe (graft) / le greffe (court registry)',
  pupille: 'la pupille (pupil of the eye) / le or la pupille (ward)',
  faune: 'la faune (fauna) / le faune (faun)',
  cache: 'la cache (hiding place) / le cache (mask)',
  platine: 'le platine (platinum) / la platine (turntable)',
  bohème: 'la bohème (lifestyle) / le or la bohème (person)',
  politique: 'la politique (politics) / le politique (politician)',
  mort: 'la mort (death) / le mort (dead man)',
  somme: 'la somme (sum) / le somme (nap)',
  chèvre: 'la chèvre (goat) / le chèvre (goat cheese)',
  pendule: 'la pendule (clock) / le pendule (pendulum)',
  boum: 'la boum (party) / le boum (bang, boom)',
  relâche: 'le relâche (break) / la relâche (port of call)',
  pourpre: 'la pourpre (dye) / le pourpre (colour)',
  basque: 'le basque (language) / la basque (coat tail)',
  'avant-guerre': 'masculine and feminine both accepted',
};

// Nouns for people whose form does not change with gender (un/une élève).
const EPICENE = [
  'enfant', 'capitaine', 'médecin', 'ministre', 'pote', 'esclave', 'poète', 'maire', 'malade',
  'architecte', 'baby-sitter', 'doudou', 'mystique', 'pauvre', 'russe', 'pilote', 'arabe', 'guide',
  'militaire', 'sauvage', 'fidèle', 'disciple', 'incapable', 'alchimiste', 'prolétaire', 'soprano',
  'mercenaire', 'comique', 'camarade', 'gosse', 'jeune', 'élève', 'môme', 'artiste', 'commissaire',
  'secrétaire', 'imbécile', 'collègue', 'propriétaire', 'journaliste', 'peintre', 'prof', 'adulte',
  'partenaire', 'concierge', 'touriste', 'responsable', 'riche', 'communiste', 'adversaire',
  'fonctionnaire', 'ancêtre', 'aveugle', 'boche', 'spécialiste', 'photographe', 'lâche', 'coupable',
  'complice', 'domestique', 'détective', 'proche', 'philosophe', 'ivrogne', 'fan', 'hérétique',
  'locataire', 'psychiatre', 'pro', 'psy', 'dentiste', 'dingue', 'catholique', 'terroriste',
  'semblable', 'scientifique', 'débile', 'rebelle', 'volontaire', 'compatriote', 'interprète',
  'pensionnaire', 'arbitre', 'sage', 'fleuriste', 'célibataire', 'diplomate', 'solitaire',
  'intermédiaire', 'comptable', 'misérable', 'pianiste', 'noble', 'extraterrestre', 'chauve',
  'psychologue', 'interne', 'maniaque', 'fasciste', 'psychopathe', 'légiste', 'antiquaire',
  'athlète', 'patriote', 'indigène', 'infirme', 'hypocrite', 'vétérinaire', 'révolutionnaire',
  'cycliste', 'fanatique', 'libraire', 'somnambule', 'parachutiste', 'socialiste', 'convive',
  'astronaute', 'géomètre', 'aristocrate', 'archéologue', 'guitariste', 'garagiste', 'anarchiste',
  'acrobate', 'invalide', 'raciste', 'nomade', 'pompiste', 'alcoolique', 'dactylo', 'adepte',
  'violoniste', 'métèque', 'homo', 'égoïste', 'gynécologue', 'cinéaste', 'sadique', 'aubergiste',
  'romantique', 'cannibale', 'britannique', 'minable', 'barbare', 'yankee', 'inutile', 'stupide',
  'tendre', 'belge', 'soviétique', 'colocataire', 'dignitaire',
  // Ordinals used as nouns: le troisième (étage) / la troisième (classe).
  'deuxième', 'troisième', 'quatrième', 'cinquième', 'sixième', 'septième', 'huitième',
  'neuvième', 'dixième',
];

// Feminine: Lexique leaves the gender blank, or a rare masculine sense is set aside.
const FEMININE = [
  'fin', 'poche', 'crème', 'ordonnance', 'technique', 'pratique', 'trompette', 'clope', 'bourre',
  'dope', 'romance', 'ombre', 'gauche', 'page', 'œuvre', 'radio', 'vague', 'barbe', 'souris',
  'foudre', 'claque', 'cartouche', 'finale', 'orge',
];

// Masculine: Lexique leaves the gender blank, the feminine is a separate entry
// in this lexicon (chérie, sainte), or a rare feminine sense is set aside.
const MASCULINE = [
  'pas', 'chef', 'professeur', 'rouge', 'chéri', 'saint', 'mai', 'drôle', 'malaise', 'jaune', 'litre',
  'amateur', 'micro', 'mannequin', 'simple', 'faible', 'coca', 'hymne', 'inverse', 'classique',
  'brave', 'punk', 'jockey', 'rapide', 'maigre', 'notable', 'faste', 'automate', 'internet', 'baume',
  'geste', 'espace', 'plastique', 'major', 'aigle', 'coco', 'matricule', 'suspense', 'môle', 'grave',
  'relax',
];

export const NOUN_GENDER_OVERRIDES: Record<string, GenderOverride> = {};
for (const [w, why] of Object.entries(HOMOGRAPHS)) NOUN_GENDER_OVERRIDES[w] = { g: 'mf', why: `homograph: ${why}` };
for (const w of EPICENE) NOUN_GENDER_OVERRIDES[w] = { g: 'mf', why: 'same form for both genders' };
for (const w of FEMININE) NOUN_GENDER_OVERRIDES[w] = { g: 'f', why: 'reviewed: feminine' };
for (const w of MASCULINE) NOUN_GENDER_OVERRIDES[w] = { g: 'm', why: 'reviewed: masculine' };

// Entries Lexique tags as nouns that are not common nouns a learner would
// look up: greetings, abbreviations, first names, fragments of fixed phrases.
export const EXCLUDED_NOUNS = new Set([
  'revoir', 'bonsoir', 'mme', 'mlle', 'pour', 'quant', 'com', 'ya', 'by', 'nan', 'cm', 'mm',
  'min', 'je', 'pa', 'ra', 'ana', 'ave', 'fur et à mesure', 'virginie', 'thomas', 'ève',
  'jenny', 'jésus', 'max', 'pradelle', 'notre-dame', 'man', 'jacques', 'der', 'roule', 'revient',
  'week end', 'mi-voix',
]);

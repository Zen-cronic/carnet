import Foundation

/// The offline French dictionary bundled with the app (derived from Lexique 3.83, CC BY-SA 4.0).
/// Every grammar fact the app shows comes from here, never from the model alone.
final class Lexicon: Sendable {
  struct Noun: Decodable, Sendable {
    let g: String
    let pl: String?
  }

  struct Adjective: Decodable, Sendable {
    let ms: String?
    let fs: String?
    let mp: String?
    let fp: String?
  }

  struct Verb: Decodable, Sendable {
    let aux: String
    let pp: String?
    let pres: [String?]?
    let impf: [String?]?
    let fut: [String?]?
    let cond: [String?]?
    let subj: [String?]?
  }

  private struct File: Decodable {
    let nouns: [String: Noun]
    let adjectives: [String: Adjective]?
    let verbs: [String: Verb]
    let etreVerbs: [String]
    /// The verbs, most frequent first (Lexique lemma frequency in films and books).
    let verbOrder: [String]?
    let modifiers: [String]?
  }

  enum Tense: String, CaseIterable, Sendable {
    case present
    case imparfait
    case futur
    case conditionnel
    case subjonctif
    case passeCompose = "passe_compose"

    init?(loose value: String) {
      let v = Lexicon.normalize(value).replacingOccurrences(of: "_", with: " ")
      switch v {
      case "present", "présent", "présent de l'indicatif", "indicatif présent": self = .present
      case "imparfait", "imperfect": self = .imparfait
      case "futur", "futur simple", "future": self = .futur
      case "conditionnel", "conditionnel présent", "conditional": self = .conditionnel
      case "subjonctif", "subjonctif présent", "subjunctive": self = .subjonctif
      case "passé composé", "passe compose", "past", "passé": self = .passeCompose
      default: return nil
      }
    }

    var label: String {
      switch self {
      case .present: "présent"
      case .imparfait: "imparfait"
      case .futur: "futur"
      case .conditionnel: "conditionnel"
      case .subjonctif: "subjonctif"
      case .passeCompose: "passé composé"
      }
    }
  }

  static let persons = ["je", "tu", "il/elle", "nous", "vous", "ils/elles"]

  let nouns: [String: Noun]
  let adjectives: [String: Adjective]
  let verbs: [String: Verb]
  let etreVerbs: Set<String>
  /// Noun entries Lexique uses more often as an adjective or determiner ("autre", "seul", "petite").
  let modifiers: Set<String>
  private let pluralToLemma: [String: String]
  /// Every agreed past participle form (allé, allée, allés, allées) to the infinitives that have it,
  /// leaving out the small grammar words of `closedClass` ("lui", "tu").
  private let participleToVerbs: [String: [String]]
  /// Every adjective form to all four forms of its adjective.
  private let adjectiveFormFamily: [String: Set<String>]
  /// Every word form the dictionary has (nouns and their plurals, adjective forms, infinitives,
  /// conjugated forms, participles) to the lemmas it is a form of.
  private let formToLemmas: [String: Set<String>]
  /// Every adjective form and agreed past participle to the agreements it carries ("froide" → fs).
  private let formToAgreements: [String: Set<Agreement>]
  /// Each verb's place in the frequency order, 0 for the most frequent.
  private let verbRanks: [String: Int]

  static let shared: Lexicon = {
    guard let url = Bundle.main.url(forResource: "lexicon-fr", withExtension: "json") else {
      fatalError("lexicon-fr.json is missing from the app bundle")
    }
    do {
      return try Lexicon(data: Data(contentsOf: url))
    } catch {
      fatalError("lexicon-fr.json could not be read: \(error)")
    }
  }()

  init(data: Data) throws {
    let file = try JSONDecoder().decode(File.self, from: data)
    nouns = file.nouns
    adjectives = file.adjectives ?? [:]
    verbs = file.verbs
    etreVerbs = Set(file.etreVerbs)
    modifiers = Set(file.modifiers ?? [])
    verbRanks = Dictionary((file.verbOrder ?? []).enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
    var plurals: [String: String] = [:]
    for (lemma, noun) in file.nouns {
      if let pl = noun.pl, pl != lemma, plurals[pl] == nil { plurals[pl] = lemma }
    }
    pluralToLemma = plurals
    var participles: [String: [String]] = [:]
    for (verb, entry) in file.verbs {
      guard let pp = entry.pp else { continue }
      for f in [false, true] {
        for p in [false, true] {
          let form = Lexicon.agree(participle: pp, auxiliary: "être", feminine: f, plural: p)
          // A pronoun or other small grammar word is never a participle, even when a verb's participle
          // is spelt the same way ("lui" from luire, "tu" from taire, "plus" from plaire).
          if Lexicon.isClosedClass(form) { continue }
          if !(participles[form]?.contains(verb) ?? false) { participles[form, default: []].append(verb) }
        }
      }
    }
    participleToVerbs = participles
    var families: [String: Set<String>] = [:]
    for (_, a) in file.adjectives ?? [:] {
      let forms: [(String?, String)] = [(a.ms, "m"), (a.fs, "f"), (a.mp, "m"), (a.fp, "f")]
      let family = Set(forms.compactMap(\.0))
      for case let (form?, _) in forms {
        families[form, default: []].formUnion(family)
      }
    }
    adjectiveFormFamily = families
    var forms: [String: Set<String>] = [:]
    func add(_ form: String?, _ lemma: String) {
      guard let form, !form.isEmpty else { return }
      forms[Lexicon.formKey(form), default: []].insert(lemma)
    }
    for (lemma, noun) in file.nouns {
      add(lemma, lemma)
      add(noun.pl, lemma)
    }
    for (lemma, a) in file.adjectives ?? [:] {
      for form in [lemma, a.ms, a.fs, a.mp, a.fp] { add(form, lemma) }
    }
    for (verb, entry) in file.verbs {
      add(verb, verb)
      for table in [entry.pres, entry.impf, entry.fut, entry.cond, entry.subj] {
        for form in table ?? [] { add(form, verb) }
      }
      if let pp = entry.pp {
        for f in [false, true] {
          for p in [false, true] { add(Lexicon.agree(participle: pp, auxiliary: "être", feminine: f, plural: p), verb) }
        }
      }
      // Present participle from the nous form (mangeons → mangeant), with the three irregular ones.
      if let special = Lexicon.irregularPresentParticiples[verb] {
        add(special, verb)
      } else if let nous = entry.pres?[3] ?? nil, nous.hasSuffix("ons") {
        add(String(nous.dropLast(3)) + "ant", verb)
      }
    }
    formToLemmas = forms
    var agreements: [String: Set<Agreement>] = [:]
    for (_, a) in file.adjectives ?? [:] {
      for (form, slot) in [(a.ms, Agreement(gender: "m", plural: false)), (a.fs, Agreement(gender: "f", plural: false)),
                           (a.mp, Agreement(gender: "m", plural: true)), (a.fp, Agreement(gender: "f", plural: true))] {
        if let form, !form.isEmpty { agreements[Lexicon.formKey(form), default: []].insert(slot) }
      }
    }
    for (_, entry) in file.verbs {
      guard let pp = entry.pp else { continue }
      for f in [false, true] {
        for p in [false, true] {
          let form = Lexicon.agree(participle: pp, auxiliary: "être", feminine: f, plural: p)
          // As above, a small grammar word carries no participle agreement.
          if Lexicon.isClosedClass(form) { continue }
          agreements[Lexicon.formKey(form), default: []].insert(Agreement(gender: f ? "f" : "m", plural: p))
        }
      }
    }
    formToAgreements = agreements
  }

  /// A gender ("m" or "f") and a number.
  struct Agreement: Hashable, Sendable {
    let gender: String
    let plural: Bool
  }

  /// The genders and numbers an adjective form or past participle agrees with: "froide" → feminine
  /// singular, "rapide" → masculine and feminine singular. Empty for any other word.
  func agreements(of word: String) -> Set<Agreement> {
    formToAgreements[Lexicon.formKey(word)] ?? []
  }

  private static let irregularPresentParticiples = ["être": "étant", "avoir": "ayant", "savoir": "sachant"]

  /// The lookup key for a word form: lower case, and "œ"/"æ" typed out the way the tokenizer keys them.
  static func formKey(_ word: String) -> String {
    normalize(word).replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "æ", with: "ae")
  }

  /// Small words the noun, adjective and verb lists leave out: articles, determiners, pronouns,
  /// prepositions, conjunctions and common adverbs, each with the word it is a form of.
  static let closedClass: [String: String] = {
    let groups: [String: [String]] = [
      // Articles and determiners
      "le": ["le", "la", "les", "l'"], "un": ["un", "une", "des"], "du": ["du"], "au": ["au", "aux"],
      "mon": ["mon", "ma", "mes"], "ton": ["ton", "ta", "tes"], "son": ["son", "sa", "ses"],
      "notre": ["notre", "nos"], "votre": ["votre", "vos"], "leur": ["leur", "leurs"],
      "ce": ["ce", "cet", "cette", "ces", "c'"], "quel": ["quel", "quelle", "quels", "quelles"],
      "tout": ["tout", "toute", "tous", "toutes"], "aucun": ["aucun", "aucune"], "quelque": ["quelque", "quelques", "quelqu'"],
      "chaque": ["chaque"], "plusieurs": ["plusieurs"], "certain": ["certain", "certaine", "certains", "certaines"],
      // Pronouns
      "je": ["je", "j'"], "tu": ["tu"], "il": ["il", "ils"], "elle": ["elle", "elles"], "on": ["on"],
      "nous": ["nous"], "vous": ["vous"], "me": ["me", "m'", "moi"], "te": ["te", "t'", "toi"],
      "se": ["se", "s'", "soi"], "lui": ["lui"], "eux": ["eux"], "y": ["y"], "en": ["en"],
      "ça": ["ça", "cela", "ceci"], "celui": ["celui", "celle", "ceux", "celles"], "qui": ["qui"],
      "que": ["que", "qu'"], "quoi": ["quoi"], "dont": ["dont"], "où": ["où"],
      "lequel": ["lequel", "laquelle", "lesquels", "lesquelles"], "rien": ["rien"], "t": ["t"],
      "chacun": ["chacun", "chacune"],
      // Prepositions
      "à": ["à"], "de": ["de", "d'"], "dans": ["dans"], "sur": ["sur"], "sous": ["sous"], "avec": ["avec"],
      "sans": ["sans"], "pour": ["pour"], "par": ["par"], "chez": ["chez"], "vers": ["vers"], "entre": ["entre"],
      "contre": ["contre"], "depuis": ["depuis"], "pendant": ["pendant"], "avant": ["avant"], "après": ["après"],
      "devant": ["devant"], "derrière": ["derrière"], "jusque": ["jusque", "jusqu'"], "malgré": ["malgré"],
      "selon": ["selon"], "parmi": ["parmi"], "près": ["près"], "loin": ["loin"], "durant": ["durant"],
      // Conjunctions
      "et": ["et"], "ou": ["ou"], "mais": ["mais"], "donc": ["donc"], "or": ["or"], "ni": ["ni"], "car": ["car"],
      "quand": ["quand"], "si": ["si"], "comme": ["comme"], "lorsque": ["lorsque", "lorsqu'"],
      "puisque": ["puisque", "puisqu'"], "parce": ["parce"], "quoique": ["quoique", "quoiqu'"],
      // Negation and common adverbs
      "ne": ["ne", "n'"], "pas": ["pas"], "plus": ["plus"], "jamais": ["jamais"], "très": ["très"],
      "bien": ["bien"], "aussi": ["aussi"], "trop": ["trop"], "peu": ["peu"], "beaucoup": ["beaucoup"],
      "déjà": ["déjà"], "encore": ["encore"], "toujours": ["toujours"], "souvent": ["souvent"],
      "parfois": ["parfois"], "hier": ["hier"], "demain": ["demain"], "aujourd'hui": ["aujourd'", "hui"],
      "ici": ["ici"], "là": ["là"], "maintenant": ["maintenant"], "ensuite": ["ensuite"], "puis": ["puis"],
      "alors": ["alors"], "oui": ["oui"], "non": ["non"], "assez": ["assez"], "moins": ["moins"],
      "tard": ["tard"], "tôt": ["tôt"], "vraiment": ["vraiment"], "seulement": ["seulement"], "vite": ["vite"],
      "presque": ["presque", "presqu'"],
    ]
    var out: [String: String] = [:]
    for (lemma, words) in groups {
      for word in words { out[word] = lemma }
    }
    return out
  }()

  static func isClosedClass(_ word: String) -> Bool { closedClass[formKey(word)] != nil }

  /// The lemmas this word is a form of ("allées" → aller, "voit" → voir, "la" → le). Empty for a word
  /// the dictionary does not have. Numbers count as known, and so does a hyphenated word whose parts are.
  func lemmas(of word: String) -> Set<String> {
    let w = Lexicon.formKey(word)
    var out = formToLemmas[w] ?? []
    if let closed = Lexicon.closedClass[w] { out.insert(closed) }
    if out.isEmpty, w.contains(where: \.isNumber) { out.insert(w) }
    if out.isEmpty, w.contains("-") {
      let parts = w.split(separator: "-").map(String.init)
      if parts.count > 1, parts.allSatisfy({ !lemmas(of: $0).isEmpty }) { out.insert(w) }
    }
    return out
  }

  /// Whether the dictionary has this word in any form.
  func knows(_ word: String) -> Bool { !lemmas(of: word).isEmpty }

  static func normalize(_ s: String) -> String {
    s.precomposedStringWithCanonicalMapping
      .lowercased()
      .replacingOccurrences(of: "’", with: "'")
      .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters.subtracting(CharacterSet(charactersIn: "'-"))))
  }

  private static let determiners = ["le ", "la ", "les ", "l'", "un ", "une ", "des ", "du ", "de la ", "mon ", "ma ", "mes ", "ton ", "ta ", "tes ", "son ", "sa ", "ses ", "ce ", "cet ", "cette ", "notre ", "votre ", "leur "]

  private static func stripDeterminer(_ word: String) -> String {
    for d in determiners where word.hasPrefix(d) {
      return String(word.dropFirst(d.count))
    }
    return word
  }

  struct NounFact: Sendable, Equatable {
    let lemma: String
    /// "m", "f", or "mf" when the dictionary lists both genders (homographs like "tour").
    let gender: String
    let plural: String?
  }

  func lookupNoun(_ word: String) -> NounFact? {
    let w = Lexicon.stripDeterminer(Lexicon.normalize(word))
    // The data spells "oeu"/"oei" with the ligature (cœur, œil); accept the typed "oe" too.
    for candidate in [w, w.replacingOccurrences(of: "oeu", with: "œu").replacingOccurrences(of: "oei", with: "œi")] {
      if let n = nouns[candidate] { return NounFact(lemma: candidate, gender: n.g, plural: n.pl) }
      if let lemma = pluralToLemma[candidate], let n = nouns[lemma] {
        return NounFact(lemma: lemma, gender: n.g, plural: n.pl)
      }
    }
    return nil
  }

  /// Whether this noun is mostly used as an adjective or determiner ("autre", "seules"). In front of a
  /// noun it is that noun's adjective, so it never says which article the phrase takes, and its own
  /// gender is not a fact about a noun.
  func isModifier(_ word: String) -> Bool {
    if modifiers.contains(Lexicon.normalize(word)) { return true }
    return lookupNoun(word).map { modifiers.contains($0.lemma) } ?? false
  }

  /// All four forms of the adjective this word is a form of (heureux, heureuse, heureuses).
  func adjectiveForms(of word: String) -> Set<String>? {
    adjectiveFormFamily[Lexicon.normalize(word)]
  }

  /// The infinitive whose past participle (in any agreed form) is this word, when only one verb has it.
  func verb(forParticiple word: String) -> String? {
    guard let verbs = participleToVerbs[Lexicon.normalize(word)], verbs.count == 1 else { return nil }
    return verbs[0]
  }

  /// Whether this word is a past participle (in any agreed form) of some verb in the dictionary.
  func isPastParticiple(_ word: String) -> Bool {
    participleToVerbs[Lexicon.normalize(word)] != nil
  }

  /// Splits "se lever" / "s'appeler" into ("lever", true).
  static func stripReflexive(_ verb: String) -> (verb: String, reflexive: Bool) {
    let v = normalize(verb)
    if v.hasPrefix("se ") { return (String(v.dropFirst(3)), true) }
    if v.hasPrefix("s'") { return (String(v.dropFirst(2)), true) }
    return (v, false)
  }

  /// The most frequent of these verbs ("parions" is a form of parer and of parier: parier). A verb the
  /// frequency order doesn't list comes after the ones it does.
  func mostFrequent(of candidates: some Collection<String>) -> String? {
    candidates.min { a, b in
      let (ra, rb) = (verbRanks[a] ?? Int.max, verbRanks[b] ?? Int.max)
      return ra != rb ? ra < rb : a < b
    }
  }

  /// "être", "avoir" or "both" (verbs like passer or sortir that take avoir when they have an object).
  func auxiliary(of verb: String) -> String? {
    let (v, reflexive) = Lexicon.stripReflexive(verb)
    guard let entry = verbs[v] else { return nil }
    return reflexive ? "être" : entry.aux
  }

  /// The simple tenses and moods in which `word` is a form of `verb` ("vais" → présent, "veniez" →
  /// imparfait and subjonctif). Empty when it is none of them: a past participle, an infinitive, or not
  /// a form of that verb.
  func tenses(of word: String, verb: String) -> Set<Tense> {
    guard let entry = verbs[Lexicon.stripReflexive(verb).verb] else { return [] }
    let w = Lexicon.formKey(word)
    let tables: [(Tense, [String?]?)] = [(.present, entry.pres), (.imparfait, entry.impf), (.futur, entry.fut), (.conditionnel, entry.cond), (.subjonctif, entry.subj)]
    return Set(tables.compactMap { tense, table in (table ?? []).contains { $0.map(Lexicon.formKey) == w } ? tense : nil })
  }

  struct VerbFact: Sendable, Equatable {
    let verb: String
    let tense: Tense
    let person: Int
    let form: String
    let auxiliary: String
    let pastParticiple: String?
  }

  func conjugate(_ verb: String, tense: Tense, person: Int) -> VerbFact? {
    guard (1 ... 6).contains(person) else { return nil }
    let (v, reflexive) = Lexicon.stripReflexive(verb)
    guard let entry = verbs[v] else { return nil }
    let aux = reflexive ? "être" : entry.aux
    let index = person - 1
    let table: [String?]?
    switch tense {
    case .present: table = entry.pres
    case .imparfait: table = entry.impf
    case .futur: table = entry.fut
    case .conditionnel: table = entry.cond
    case .subjonctif: table = entry.subj
    case .passeCompose:
      // The plain form uses être for être verbs; "both" verbs default to the être use here.
      let auxVerb = aux == "avoir" ? "avoir" : "être"
      guard let auxForm = verbs[auxVerb]?.pres?[index] ?? nil, let pp = entry.pp else { return nil }
      return VerbFact(verb: v, tense: tense, person: person, form: "\(auxForm) \(pp)", auxiliary: aux, pastParticiple: pp)
    }
    guard let form = table?[index] ?? nil else { return nil }
    return VerbFact(verb: v, tense: tense, person: person, form: form, auxiliary: aux, pastParticiple: entry.pp)
  }

  /// Past participle agreement with the subject. With être it agrees (allé, allée, allés, allées);
  /// with avoir it does not agree with the subject.
  static func agree(participle pp: String, auxiliary: String, feminine: Bool, plural: Bool) -> String {
    guard auxiliary != "avoir", !invariableParticiples.contains(pp) else { return pp }
    var form = pp
    if feminine { form += "e" }
    if plural, !(form.hasSuffix("s") || form.hasSuffix("x")) { form += "s" }
    return form
  }

  /// Participles that never agree: their verbs take avoir and never have a direct object, so no "-e" or
  /// "-s" form of them exists. Without this list "pu" (pouvoir) would give "pue" and "pues", which are
  /// puer's présent, and "été" would give "étée".
  static let invariableParticiples: Set<String> = ["été", "pu", "plu", "nui", "lui", "relui", "ri", "souri", "suffi"]

  /// All four agreed forms of a verb's past participle, for checking a stated form.
  func agreedForms(of verb: String) -> Set<String> {
    let (v, _) = Lexicon.stripReflexive(verb)
    guard let pp = verbs[v]?.pp else { return [] }
    var out = Set<String>()
    for f in [false, true] {
      for p in [false, true] { out.insert(Lexicon.agree(participle: pp, auxiliary: "être", feminine: f, plural: p)) }
    }
    return out
  }
}

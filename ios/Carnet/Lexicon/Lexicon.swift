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
  private let pluralToLemma: [String: String]
  /// Every agreed past participle form (allé, allée, allés, allées) to the infinitives that have it.
  private let participleToVerbs: [String: [String]]
  /// Every adjective form to the genders it can carry ("rapide" is both).
  private let adjectiveFormGenders: [String: Set<String>]
  /// Every adjective form to all four forms of its adjective.
  private let adjectiveFormFamily: [String: Set<String>]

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
          if !(participles[form]?.contains(verb) ?? false) { participles[form, default: []].append(verb) }
        }
      }
    }
    participleToVerbs = participles
    var genders: [String: Set<String>] = [:]
    var families: [String: Set<String>] = [:]
    for (_, a) in file.adjectives ?? [:] {
      let forms: [(String?, String)] = [(a.ms, "m"), (a.fs, "f"), (a.mp, "m"), (a.fp, "f")]
      let family = Set(forms.compactMap(\.0))
      for case let (form?, gender) in forms {
        genders[form, default: []].insert(gender)
        families[form, default: []].formUnion(family)
      }
    }
    adjectiveFormGenders = genders
    adjectiveFormFamily = families
  }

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

  /// The genders an adjective form can carry: ["f"] for "heureuse", ["m", "f"] for "rapide".
  func adjectiveGenders(of word: String) -> Set<String>? {
    adjectiveFormGenders[Lexicon.normalize(word)]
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

  /// Splits "se lever" / "s'appeler" into ("lever", true).
  static func stripReflexive(_ verb: String) -> (verb: String, reflexive: Bool) {
    let v = normalize(verb)
    if v.hasPrefix("se ") { return (String(v.dropFirst(3)), true) }
    if v.hasPrefix("s'") { return (String(v.dropFirst(2)), true) }
    return (v, false)
  }

  /// "être", "avoir" or "both" (verbs like passer or sortir that take avoir when they have an object).
  func auxiliary(of verb: String) -> String? {
    let (v, reflexive) = Lexicon.stripReflexive(verb)
    guard let entry = verbs[v] else { return nil }
    return reflexive ? "être" : entry.aux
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
    guard auxiliary != "avoir" else { return pp }
    var form = pp
    if feminine { form += "e" }
    if plural, !(form.hasSuffix("s") || form.hasSuffix("x")) { form += "s" }
    return form
  }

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

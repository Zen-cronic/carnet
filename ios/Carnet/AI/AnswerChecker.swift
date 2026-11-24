import Foundation

/// The dictionary's ruling on one grammar fact the model stated.
enum FactRuling: Equatable, Sendable {
  /// The dictionary agrees, or accepts either answer (double-gender nouns, verbs that take both auxiliaries).
  case confirmed
  /// The dictionary disagrees and has one answer: show this value instead.
  case corrected(String)
  /// The dictionary disagrees but has no single answer (an agreement that depends on the subject): drop the fact.
  case contradicted
  /// The dictionary cannot rule on it (unknown word, or the claim is not one it can check): keep it, marked unverified.
  case unverifiable
}

/// Rules on one grammar fact against the bundled dictionary. Generic: it knows the four fact kinds
/// and the dictionary, nothing about particular sentences.
enum FactVerifier {
  static func verify(_ f: GrammarFact, lexicon: Lexicon = .shared) -> FactRuling {
    var kind = Lexicon.normalize(f.kind)
    let value = Lexicon.normalize(f.value)
    // "appeler: avoir" filed as an agreement or form fact is a claim about the auxiliary.
    if kind == "agreement" || kind == "form", ["être", "etre", "avoir"].contains(value) { kind = "auxiliary" }
    switch kind {
    case "gender":
      return gender(word: f.word, value: value, lexicon: lexicon)
    case "auxiliary":
      return auxiliary(word: f.word, value: value, lexicon: lexicon)
    case "form":
      return form(word: f.word, value: value, tense: f.tense, person: f.person, lexicon: lexicon)
    case "agreement":
      return agreement(word: f.word, value: value, lexicon: lexicon)
    default:
      return .unverifiable
    }
  }

  static func gender(word: String, value: String, lexicon: Lexicon) -> FactRuling {
    guard let stated = statedGender(value) else { return .unverifiable }
    // A gender fact is about a noun. Pronouns and adjectives are not ruled on here, even when an
    // adjective or participle happens to share the spelling (tu, from taire).
    guard let noun = lexicon.lookupNoun(word) else { return .unverifiable }
    // "autre", "seul", "petite": Lexique lists them as nouns, but they are mostly adjectives that take the
    // gender of the noun after them ("une autre fois"), so their noun entry settles nothing.
    if lexicon.isModifier(word) { return .unverifiable }
    if noun.gender == "mf" { return .confirmed }
    return stated == noun.gender ? .confirmed : .corrected(genderWord(noun.gender))
  }

  static func auxiliary(word: String, value: String, lexicon: Lexicon) -> FactRuling {
    // "être: avoir" names the auxiliary as the verb; that is not a claim about a verb in the sentence.
    if ["être", "etre", "avoir"].contains(Lexicon.normalize(word)) { return .unverifiable }
    guard let stated = statedAuxiliary(value),
          let verb = resolveVerb(word, lexicon: lexicon),
          let aux = lexicon.auxiliary(of: verb) else { return .unverifiable }
    // passer, monter, sortir… take être, or avoir with a direct object: either can be right.
    if aux == "both" { return .confirmed }
    return stated == aux ? .confirmed : .corrected(aux)
  }

  static func form(word: String, value: String, tense tenseText: String, person: Int, lexicon: Lexicon) -> FactRuling {
    guard let tense = Lexicon.Tense(loose: tenseText), (1 ... 6).contains(person),
          let verb = resolveVerb(word, lexicon: lexicon),
          let fact = lexicon.conjugate(verb, tense: tense, person: person) else { return .unverifiable }
    let got = stripPronouns(value)
    guard tense == .passeCompose else {
      return got == stripPronouns(fact.form) ? .confirmed : .corrected(fact.form)
    }
    // Passé composé: auxiliary + participle. With être the participle agrees with a subject the fact
    // does not name, so any agreed form is accepted and a wrong one has no single correction.
    guard let pp = fact.pastParticiple else { return .unverifiable }
    let tokens = got.split(separator: " ").map(String.init)
    guard (1 ... 2).contains(tokens.count) else { return .unverifiable }
    let participle = tokens[tokens.count - 1]
    let agreed = lexicon.agreedForms(of: verb)
    let auxForms = ["être": lexicon.verbs["être"]?.pres?[person - 1] ?? nil, "avoir": lexicon.verbs["avoir"]?.pres?[person - 1] ?? nil]
    let allowed: [String] = fact.auxiliary == "both" ? ["être", "avoir"] : [fact.auxiliary == "avoir" ? "avoir" : "être"]
    let usedAux: String? = tokens.count == 2 ? auxForms.first(where: { $0.value == tokens[0] })?.key : nil
    if tokens.count == 2, usedAux == nil || !allowed.contains(usedAux!) {
      return fact.auxiliary == "avoir" ? .corrected(fact.form) : .contradicted
    }
    let auxes = usedAux.map { [$0] } ?? allowed
    if auxes.contains("être"), agreed.contains(participle) { return .confirmed }
    if auxes.contains("avoir") {
      if participle == pp { return .confirmed }
      // With avoir the participle can agree with a direct object placed before the verb.
      if agreed.contains(participle) { return .unverifiable }
    }
    return fact.auxiliary == "avoir" ? .corrected(tokens.count == 2 ? fact.form : pp) : .contradicted
  }

  static func agreement(word: String, value: String, lexicon: Lexicon) -> FactRuling {
    // "école: féminin" filed as agreement is a gender claim.
    if statedGender(value) != nil { return gender(word: word, value: value, lexicon: lexicon) }
    let stated = stripPronouns(value).split(separator: " ").last.map(String.init) ?? ""
    // An adjective is ruled on as one when the stated form is one of its forms, even when a verb's
    // participle is spelt the same way: "parfait: parfaite" is the adjective, not the participle of
    // parfaire, which takes avoir and would leave the agreement unchecked.
    if let forms = lexicon.adjectiveForms(of: word), forms.contains(stated) { return .confirmed }
    if let verb = resolveVerb(word, lexicon: lexicon), let aux = lexicon.auxiliary(of: verb),
       let pp = lexicon.verbs[Lexicon.stripReflexive(verb).verb]?.pp {
      let agreed = lexicon.agreedForms(of: verb)
      if aux == "avoir" {
        if stated == pp { return .confirmed }
        return agreed.contains(stated) ? .unverifiable : .contradicted
      }
      return agreed.contains(stated) ? .confirmed : .contradicted
    }
    if let forms = lexicon.adjectiveForms(of: word) {
      return forms.contains(stated) ? .confirmed : .contradicted
    }
    return .unverifiable
  }

  /// The verb the fact is about: an infinitive (reflexive or not), or a past participle that only one verb has.
  static func resolveVerb(_ word: String, lexicon: Lexicon) -> String? {
    let w = Lexicon.normalize(word)
    if lexicon.verbs[Lexicon.stripReflexive(w).verb] != nil { return w }
    return lexicon.verb(forParticiple: w)
  }

  static func statedGender(_ value: String) -> String? {
    let first = Lexicon.normalize(value).split(whereSeparator: { !$0.isLetter }).first.map(String.init) ?? ""
    if ["m", "masc", "masculin", "masculine", "male"].contains(first) { return "m" }
    if ["f", "fem", "fém", "féminin", "feminin", "feminine", "female"].contains(first) { return "f" }
    return nil
  }

  static func statedAuxiliary(_ value: String) -> String? {
    let v = Lexicon.normalize(value)
    if v.contains("être") || v.contains("etre") { return "être" }
    if v.contains("avoir") { return "avoir" }
    return nil
  }

  static func genderWord(_ g: String) -> String { g == "m" ? "masculin" : "féminin" }

  private static let pronouns = ["je", "j'", "tu", "il", "elle", "on", "nous", "vous", "ils", "elles", "que", "qu'"]

  /// "que vous veniez" → "veniez"; "j'ai bu" → "ai bu".
  static func stripPronouns(_ text: String) -> String {
    var out = Lexicon.normalize(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    var changed = true
    while changed {
      changed = false
      for p in pronouns {
        if p.hasSuffix("'"), out.hasPrefix(p) {
          out = String(out.dropFirst(p.count)).trimmingCharacters(in: .whitespaces)
          changed = true
        } else if out.hasPrefix(p + " ") {
          out = String(out.dropFirst(p.count + 1))
          changed = true
        }
      }
    }
    return out
  }
}

/// What the checker did with one fact, kept per answer so the screen can show
/// "checked" or "corrected by dictionary" and so the eval can count it.
struct FactCheckRecord: Codable, Sendable, Equatable {
  enum Status: String, Codable, Sendable {
    case confirmed
    case corrected
    case dropped
    case unverified
  }

  enum Source: String, Codable, Sendable {
    /// One of the structured facts attached to a mistake.
    case fact
    /// A gender or auxiliary claim written in the explanation text.
    case explanation
  }

  /// Index of the mistake in the model's answer.
  let mistake: Int
  /// Index of the fact in the checked mistake's facts; nil for dropped facts and explanation claims.
  let factIndex: Int?
  let source: Source
  let kind: String
  let word: String
  let stated: String
  let status: Status
  /// The dictionary's value when the checker replaced the stated one.
  let dictionary: String?
}

struct CheckReport: Codable, Sendable, Equatable {
  enum Chip: String, Codable, Sendable {
    /// At least one fact was corrected or dropped by the dictionary.
    case correctedByDictionary = "corrected_by_dictionary"
    /// Every fact the dictionary could check agreed with it.
    case checked
    /// Nothing in the answer was a fact the dictionary could check.
    case unchecked
  }

  let records: [FactCheckRecord]
  let chip: Chip
  let confirmed: Int
  let corrected: Int
  let dropped: Int
  let unverified: Int

  init(records: [FactCheckRecord]) {
    self.records = records
    confirmed = records.filter { $0.status == .confirmed }.count
    corrected = records.filter { $0.status == .corrected }.count
    dropped = records.filter { $0.status == .dropped }.count
    unverified = records.filter { $0.status == .unverified }.count
    chip = corrected + dropped > 0 ? .correctedByDictionary : confirmed > 0 ? .checked : .unchecked
  }

  func status(mistake: Int, fact: Int) -> FactCheckRecord? {
    records.first { $0.source == .fact && $0.mistake == mistake && $0.factIndex == fact }
  }
}

/// Runs after the model answers and before anything is shown: the model proposes, the dictionary decides.
/// Every stated fact is confirmed, corrected from the dictionary, dropped (the dictionary disagrees but has
/// no single answer), or kept as unverified. The corrected sentence and the corrections are left as the
/// model wrote them; only grammar facts are ruled on.
enum AnswerChecker {
  static func check(_ answer: CheckResult, lexicon: Lexicon = .shared) -> (checked: CheckResult, report: CheckReport) {
    var checked = answer
    var records: [FactCheckRecord] = []
    let reflexive = reflexiveVerbs(in: answer.corrected, lexicon: lexicon)
    for (i, mistake) in answer.mistakes.enumerated() {
      var kept: [GrammarFact] = []
      for original in mistake.facts {
        // A claim about the auxiliary of a verb the sentence uses reflexively is ruled on as the
        // reflexive verb; the fact is shown as the model wrote it.
        let fact = reflexiveReading(of: original, verbs: reflexive, lexicon: lexicon)
        let ruling = FactVerifier.verify(fact, lexicon: lexicon)
        func record(_ status: FactCheckRecord.Status, index: Int?, dictionary: String? = nil) {
          records.append(FactCheckRecord(mistake: i, factIndex: index, source: .fact, kind: original.kind, word: original.word, stated: original.value, status: status, dictionary: dictionary))
        }
        switch ruling {
        case .confirmed:
          record(.confirmed, index: kept.count)
          kept.append(original)
        case let .corrected(value):
          record(.corrected, index: kept.count, dictionary: value)
          var fixed = original
          fixed.value = value
          kept.append(fixed)
        case .contradicted:
          record(.dropped, index: nil)
        case .unverifiable:
          record(.unverified, index: kept.count)
          kept.append(original)
        }
      }
      checked.mistakes[i].facts = kept
      let (text, claims) = checkExplanation(mistake.explanation, mistake: i, about: mistake, lexicon: lexicon, reflexive: reflexive)
      checked.mistakes[i].explanation = text
      records += claims
    }
    return (checked, CheckReport(records: records))
  }

  private static let auxiliaryForms: Set<String> = [
    "ai", "as", "a", "avons", "avez", "ont", "avais", "avait", "avions", "aviez", "avaient",
    "suis", "es", "est", "sommes", "êtes", "sont", "étais", "était", "étions", "étiez", "étaient",
  ]
  private static let betweenAuxiliaryAndParticiple: Set<String> = [
    "pas", "jamais", "plus", "rien", "bien", "mal", "déjà", "encore", "toujours", "souvent", "vraiment", "enfin", "vite",
  ]

  /// The verbs the sentence uses reflexively in a compound tense: a reflexive pronoun that goes with its
  /// subject ("je me", "tu t'", "nous nous", "vous vous", and any "se" or "s'"), "y" or "en" at most, a
  /// form of avoir or être, and the verb's participle with at most two adverbs before it. "Il m'a vu"
  /// has an object pronoun, not a reflexive one.
  static func reflexiveVerbs(in sentence: String, lexicon: Lexicon) -> Set<String> {
    let keys = Tokenizer.tokens(sentence).map(\.key)
    func subject(before i: Int) -> String? {
      var j = i - 1
      while j >= 0, keys[j] == "ne" || keys[j] == "n'" { j -= 1 }
      guard j >= 0 else { return nil }
      return keys[j] == "j'" ? "je" : keys[j]
    }
    var out = Set<String>()
    for i in keys.indices {
      let reflexive: Bool
      switch keys[i] {
      case "se", "s'": reflexive = true
      case "me", "m'": reflexive = subject(before: i) == "je"
      case "te", "t'": reflexive = subject(before: i) == "tu"
      case "nous", "vous": reflexive = subject(before: i) == keys[i]
      default: reflexive = false
      }
      guard reflexive else { continue }
      var a = i + 1
      if a < keys.count, keys[a] == "y" || keys[a] == "en" { a += 1 }
      guard a < keys.count, auxiliaryForms.contains(keys[a]) else { continue }
      var p = a + 1
      while p < keys.count, p <= a + 2, betweenAuxiliaryAndParticiple.contains(keys[p]) { p += 1 }
      guard p < keys.count, let verb = lexicon.verb(forParticiple: keys[p]) else { continue }
      out.insert(Lexicon.stripReflexive(verb).verb)
    }
    return out
  }

  /// The fact as the dictionary rules on it: an auxiliary claim that names the bare infinitive or the
  /// participle of a verb in `verbs` is about that verb's reflexive use ("coucher: être" in "je me suis
  /// couché" is about se coucher). Every other fact is ruled on as written.
  static func reflexiveReading(of fact: GrammarFact, verbs: Set<String>, lexicon: Lexicon) -> GrammarFact {
    guard !verbs.isEmpty else { return fact }
    let kind = Lexicon.normalize(fact.kind)
    let auxiliaryClaim = kind == "auxiliary" || ((kind == "agreement" || kind == "form") && ["être", "etre", "avoir"].contains(Lexicon.normalize(fact.value)))
    let word = Lexicon.normalize(fact.word)
    guard auxiliaryClaim, !Lexicon.stripReflexive(word).reflexive,
          let verb = lexicon.verbs[word] != nil ? word : lexicon.verb(forParticiple: word), verbs.contains(verb) else { return fact }
    var f = fact
    f.word = reflexiveName(verb)
    return f
  }

  /// Verbs in the dictionary whose h is aspirated, so "se" keeps its vowel before them.
  private static let aspiratedH: Set<String> = ["haïr", "hanter", "hâter", "hausser", "heurter", "hisser", "hocher", "hurler"]

  /// "se coucher", "s'habiller", "se hâter".
  static func reflexiveName(_ verb: String) -> String {
    let vowel = verb.first.map { "aeiouyàâäéèêëîïôöùûüœæ".contains($0) } == true
    let muteH = verb.hasPrefix("h") && !aspiratedH.contains(verb)
    return vowel || muteH ? "s'\(verb)" : "se \(verb)"
  }

  // Claims in free text: "le mot X est masculin", "X is feminine", "X se conjugue avec avoir", "X takes être",
  // "X … requires the auxiliary avoir".
  private static let letters = "a-zàâçéèêëîïôûùüÿœæ-"
  private static let genderPatterns: [NSRegularExpression] = [
    "(?:le mot |le nom |« ?|\")?([\(letters)]+)(?: ?»|\")? est (?:un nom )?(masculin|féminin|feminin)",
    "\\b([\(letters)]+)['\"»]? is (?:an? )?(masculine|feminine)",
  ].map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
  private static let auxiliaryPattern = try! NSRegularExpression(
    pattern: "([\(letters)]+(?:er|ir|re|oir))\\b[^.;]{0,40}?(?:se conjugue|se construit|est conjugué|utilise|prend|demande|takes|uses|requires|needs|is conjugated|goes with)[^.;]{0,20}?(?:l'auxiliaire |the auxiliary )?(être|etre|avoir)",
    options: [.caseInsensitive]
  )

  /// Finds gender and auxiliary claims in the explanation and replaces a contradicted one with the dictionary's value.
  /// Only claims about a word the mistake is about (its span, correction or facts) are ruled on: in
  /// "parents is feminine, so the article is feminine" the second claim is about the article, not the noun "article".
  /// An auxiliary claim about a reflexive verb ("se coucher se conjugue avec être", or a verb in
  /// `reflexive`, the ones the sentence uses reflexively) is ruled on as that reflexive verb.
  static func checkExplanation(_ text: String, mistake: Int, about owner: Mistake, lexicon: Lexicon, reflexive: Set<String> = []) -> (String, [FactCheckRecord]) {
    func words(_ s: String) -> Set<String> {
      var out = Set<String>()
      for w in Lexicon.normalize(s).split(whereSeparator: { !$0.isLetter && $0 != "-" }).map(String.init) {
        out.insert(w)
        if let lemma = lexicon.lookupNoun(w)?.lemma { out.insert(lemma) }
        if let verb = FactVerifier.resolveVerb(w, lexicon: lexicon) { out.insert(Lexicon.stripReflexive(verb).verb) }
      }
      return out
    }
    let subjects = (owner.facts.map(\.word) + [owner.span, owner.correction]).reduce(into: Set<String>()) { $0.formUnion(words($1)) }
    // Same length in UTF-16, so ranges found in the matching copy apply to the original.
    let matchable = text.replacingOccurrences(of: "’", with: "'") as NSString
    let full = NSRange(location: 0, length: matchable.length)
    var edits: [(NSRange, String)] = []
    var records: [FactCheckRecord] = []
    func consider(_ kind: String, word: String, stated: String, valueRange: NSRange, ruling: @autoclosure () -> FactRuling, english: Bool) {
      guard !words(word).isDisjoint(with: subjects) else { return }
      switch ruling() {
      case .confirmed:
        records.append(FactCheckRecord(mistake: mistake, factIndex: nil, source: .explanation, kind: kind, word: word, stated: stated, status: .confirmed, dictionary: nil))
      case let .corrected(value):
        var replacement = value
        if english, kind == "gender" { replacement = value == "masculin" ? "masculine" : "feminine" }
        edits.append((valueRange, replacement))
        records.append(FactCheckRecord(mistake: mistake, factIndex: nil, source: .explanation, kind: kind, word: word, stated: stated, status: .corrected, dictionary: value))
      case .contradicted, .unverifiable:
        break
      }
    }
    for (n, pattern) in genderPatterns.enumerated() {
      for m in pattern.matches(in: matchable as String, range: full) {
        let word = matchable.substring(with: m.range(at: 1))
        let stated = matchable.substring(with: m.range(at: 2))
        guard !edits.contains(where: { NSIntersectionRange($0.0, m.range(at: 2)).length > 0 }) else { continue }
        consider("gender", word: word, stated: stated, valueRange: m.range(at: 2), ruling: FactVerifier.gender(word: word, value: stated, lexicon: lexicon), english: n == 1)
      }
    }
    // Whether the text before a claimed verb ends with "se " or "s'" as a word of its own.
    func endsWithReflexivePronoun(_ s: String) -> Bool {
      ["se ", "s'"].contains { p in s.hasSuffix(p) && (s.dropLast(p.count).last.map { !$0.isLetter } ?? true) }
    }
    for m in auxiliaryPattern.matches(in: matchable as String, range: full) {
      let written = matchable.substring(with: m.range(at: 1))
      let base = Lexicon.normalize(written)
      let pronominal = endsWithReflexivePronoun(matchable.substring(to: m.range(at: 1).location).lowercased())
      let word = pronominal || reflexive.contains(base) ? reflexiveName(base) : written
      let stated = matchable.substring(with: m.range(at: 2))
      consider("auxiliary", word: word, stated: stated, valueRange: m.range(at: 2), ruling: FactVerifier.auxiliary(word: word, value: stated, lexicon: lexicon), english: false)
    }
    let out = NSMutableString(string: text)
    for (range, replacement) in edits.sorted(by: { $0.0.location > $1.0.location }) {
      out.replaceCharacters(in: range, with: replacement)
    }
    return (out as String, records)
  }
}

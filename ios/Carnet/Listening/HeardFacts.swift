import Foundation

/// Prepares the grammar facts the on-device model states about a heard line before the dictionary checker
/// rules on them. Spoken lines are full of conjugated forms and pronouns, which the model often names as
/// the "word" of a fact; the checker expects nouns and infinitives.
enum HeardFacts {
  /// Words that are never a noun or a verb in a fact about a heard line. "moi: féminin" would otherwise be
  /// ruled on as the noun "le moi".
  static let pronouns: Set<String> = [
    "je", "j'", "tu", "il", "elle", "on", "nous", "vous", "ils", "elles", "me", "m'", "te", "t'", "se", "s'",
    "moi", "toi", "lui", "eux", "leur", "leurs", "ça", "ca", "ce", "c'", "cela", "ceci", "qui", "que", "qu'",
    "quoi", "dont", "où", "y", "en", "le", "la", "les", "l'",
  ]

  private static let subjectSuffixes: Set<String> = ["tu", "vous", "il", "elle", "on", "nous", "ils", "elles", "je", "t-il", "t-elle", "t-on"]

  /// Conjugated simple-tense form → infinitive, for forms only one verb has.
  static let infinitiveForForm: [String: String] = build(.shared)

  static func build(_ lexicon: Lexicon) -> [String: String] {
    var map: [String: Set<String>] = [:]
    for (infinitive, verb) in lexicon.verbs {
      for table in [verb.pres, verb.impf, verb.fut, verb.cond, verb.subj] {
        for form in table ?? [] {
          if let form { map[Lexicon.normalize(form), default: []].insert(infinitive) }
        }
      }
    }
    return map.compactMapValues { $0.count == 1 ? $0.first : nil }
  }

  /// "voulez-tu" → "voulez"; "arrive-t-il" → "arrive".
  static func dropInvertedSubject(_ word: String) -> String {
    let w = Lexicon.normalize(word)
    guard let dash = w.firstIndex(of: "-") else { return w }
    let tail = String(w[w.index(after: dash)...])
    return subjectSuffixes.contains(tail) ? String(w[..<dash]) : w
  }

  static func prepare(_ facts: [GrammarFact], lexicon: Lexicon = .shared) -> [GrammarFact] {
    // The form index is built once from the bundled dictionary.
    facts.compactMap { fact in
      var f = fact
      let kind = Lexicon.normalize(f.kind)
      let word = dropInvertedSubject(f.word)
      if pronouns.contains(word) { return nil }
      if kind == "form" || kind == "auxiliary" || kind == "agreement" {
        // An infinitive restated as itself ("pour manger") is not a conjugation claim; checked as one,
        // the dictionary would "correct" a right infinitive to a person.
        if kind == "form", Lexicon.normalize(f.value) == word { return nil }
        if lexicon.verbs[Lexicon.stripReflexive(word).verb] == nil,
           let infinitive = infinitiveForForm[word],
           !(kind == "agreement" && keepsOwnWord(word, value: f.value, verb: infinitive, lexicon: lexicon)) {
          f.word = infinitive
        } else {
          f.word = word
        }
      }
      return f
    }
  }

  /// An adjective or a noun is the word of its own agreement fact ("contente: contente", "célèbre:
  /// célèbres") even when a verb has the same spelling in a simple tense (contenter, célébrer); only a
  /// stated participle of that verb ("arrive: arrivée") makes the fact the verb's.
  static func keepsOwnWord(_ word: String, value: String, verb: String, lexicon: Lexicon) -> Bool {
    guard lexicon.adjectiveForms(of: word) != nil || lexicon.lookupNoun(word) != nil else { return false }
    let stated = Lexicon.normalize(value).split(whereSeparator: \.isWhitespace).last.map(String.init) ?? ""
    return !lexicon.agreedForms(of: verb).contains(stated)
  }
}

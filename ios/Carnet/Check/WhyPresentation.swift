import Foundation

/// What the "Why?" sheet shows for one change, built from the checked explanation and the dictionary
/// report. Only facts the dictionary confirmed or corrected are shown, and only when they are about
/// this change's words (the words changed, plus the two after it: the noun after an article, the
/// participle after an auxiliary). Facts the dictionary could not check stay out of sight.
/// Pure data: no SwiftUI, so tests build it from a hand-written answer.
struct WhyPresentation: Equatable {
  let explanation: String
  let facts: [CheckPresentation.FactLine]
  /// True when a shown fact is the dictionary's value in place of the model's.
  let overruled: Bool
  /// Facts left out because the dictionary could not check them, or they were about other words.
  let hidden: Int
  /// The corrected fact, when it shows this change wrong and the learner's words right (the same rule as
  /// the check screen, `ChangeRefutation`): "la salle → le salle" explained with "salle is masculine".
  let upholdsLearner: CheckPresentation.FactLine?

  /// The model's words are shown as the explanation only when the dictionary confirmed a fact about
  /// this change and overruled none. With nothing checked they are unchecked; when the dictionary
  /// overruled a fact, the rest of the explanation is likely wrong too (the mistake cards do the same),
  /// so the corrected fact is the answer.
  var showsExplanation: Bool { !explanation.isEmpty && !facts.isEmpty && !overruled }

  init(sentence: String, corrected: String? = nil, wrong: String, right: String, checked: ChangeExplanation, report: CheckReport, lexicon: Lexicon = .shared) {
    let about = Self.changeWords(sentence: sentence, corrected: corrected, wrong: wrong, right: right, lexicon: lexicon)
    // The words a verb-form fact may name: what the change writes and the two words after it.
    let written = Set(Tokenizer.tokens(right).map(\.key) + Self.following(right, in: corrected ?? ""))
    let wrongWords = Set(Tokenizer.tokens(wrong).map(\.key))
    let rightWords = Set(Tokenizer.tokens(right).map(\.key))
    var lines: [CheckPresentation.FactLine] = []
    var hidden = 0
    var upholds: CheckPresentation.FactLine?
    let after = Self.following(right, in: corrected ?? "")
    func refutes(kind: String, word: String, dictionary: String?) -> Bool {
      guard let dictionary else { return false }
      return ChangeRefutation.refutes(kind: kind, word: word, dictionary: dictionary, wrong: Tokenizer.tokens(wrong).map(\.key), right: Tokenizer.tokens(right).map(\.key), following: after, lexicon: lexicon)
    }
    func add(_ line: CheckPresentation.FactLine) {
      if !lines.contains(where: { $0.text.lowercased() == line.text.lowercased() }) { lines.append(line) }
    }
    for (i, fact) in checked.facts.enumerated() {
      let line = CheckPresentation.factLine(fact, record: report.status(mistake: 0, fact: i))
      guard line.status == .checked || line.status.isCorrection,
            Self.concerns(fact.word, about, lexicon: lexicon) else { hidden += 1; continue }
      // A verb form that is the learner's own wrong word ("tombé" for "tombé → tombée") reads as a contradiction.
      let k = Lexicon.normalize(fact.kind)
      if k == "form" || k == "agreement", let last = Tokenizer.tokens(fact.value).last?.key,
         wrongWords.contains(last), !rightWords.contains(last) { hidden += 1; continue }
      // A verb form is shown only when it is a form the change writes. "entrer: entrez (present)" on
      // "ont entré → sont entrées" is the dictionary fixing a tense the model mislabelled, not this change.
      if k == "form" || k == "agreement", FactVerifier.statedAuxiliary(fact.value) == nil,
         let last = Tokenizer.tokens(fact.value).last?.key, !written.contains(last) { hidden += 1; continue }
      add(line)
      if upholds == nil, let record = report.status(mistake: 0, fact: i), record.status == .corrected,
         refutes(kind: record.kind, word: record.word, dictionary: record.dictionary) { upholds = line }
    }
    // Removed facts were never kept, so they count as hidden too.
    hidden += report.records.filter { $0.source == .fact && $0.status == .dropped }.count
    // Gender and auxiliary claims written in the explanation, as the dictionary ruled on them.
    for record in report.records where record.source == .explanation {
      guard Self.concerns(record.word, about, lexicon: lexicon) else { continue }
      let word = Lexicon.normalize(record.word)
      switch record.status {
      case .confirmed:
        add(.init(text: CheckPresentation.claim(kind: record.kind, word: word, value: record.stated), status: .checked))
      case .corrected:
        let line = CheckPresentation.FactLine(
          text: CheckPresentation.claim(kind: record.kind, word: word, value: record.dictionary ?? record.stated),
          status: .corrected(modelSaid: CheckPresentation.valueWord(kind: record.kind, value: record.stated))
        )
        add(line)
        if upholds == nil, refutes(kind: record.kind, word: record.word, dictionary: record.dictionary) { upholds = line }
      case .dropped, .unverified:
        break
      }
    }
    explanation = checked.explanation.trimmingCharacters(in: .whitespacesAndNewlines)
    facts = lines
    overruled = lines.contains { $0.status.isCorrection }
    self.hidden = hidden
    upholdsLearner = upholds
  }

  /// "This change goes against the dictionary. Your words were right: salle is feminine. The model said masculine."
  var upholdsLine: String? {
    guard let fact = upholdsLearner else { return nil }
    let said: String = if case let .corrected(modelSaid) = fact.status { " The model said \(modelSaid)." } else { "" }
    return "This change goes against the dictionary. Your words were right: \(fact.text).\(said)"
  }

  /// The words a fact must be about to belong to this change: the changed words, the two words after
  /// them in the learner's sentence and in the corrected one, and their lemmas.
  static func changeWords(sentence: String, corrected: String?, wrong: String, right: String, lexicon: Lexicon) -> Set<String> {
    var tokens = Tokenizer.tokens(wrong).map(\.key) + Tokenizer.tokens(right).map(\.key)
    tokens += following(wrong, in: sentence)
    if let corrected { tokens += following(right, in: corrected) }
    return tokens.reduce(into: Set<String>()) { $0.formUnion(keys(for: $1, lexicon: lexicon)) }
  }

  /// The two words after `phrase` in `text`.
  static func following(_ phrase: String, in text: String) -> [String] {
    guard !phrase.isEmpty, let range = Tokenizer.find(phrase, in: text) else { return [] }
    return Tokenizer.tokens(text).filter { $0.range.lowerBound >= range.upperBound }.prefix(2).map(\.key)
  }

  /// A word and what it can be a form of: the noun's singular, the verb's infinitive, the dictionary's lemmas.
  static func keys(for word: String, lexicon: Lexicon) -> Set<String> {
    let w = Lexicon.normalize(word)
    guard !w.isEmpty else { return [] }
    var out: Set<String> = [w]
    if let noun = lexicon.lookupNoun(w) { out.insert(noun.lemma) }
    if let verb = FactVerifier.resolveVerb(w, lexicon: lexicon) { out.insert(Lexicon.stripReflexive(verb).verb) }
    if let verb = HeardFacts.infinitiveForForm[w] { out.insert(verb) }
    out.formUnion(lexicon.lemmas(of: w))
    return out
  }

  static func concerns(_ word: String, _ about: Set<String>, lexicon: Lexicon) -> Bool {
    !keys(for: word, lexicon: lexicon).isDisjoint(with: about)
  }
}

import Foundation
import FoundationModels

/// A grammar fact the model relied on. Code checks each one against the dictionary.
@Generable
struct GrammarFact: Equatable {
  @Guide(description: "What kind of fact", .anyOf(["gender", "auxiliary", "form", "agreement"]))
  var kind: String
  @Guide(description: "The noun in the singular, or the infinitive of the verb being corrected (for example rester). Never the auxiliary itself")
  var word: String
  @Guide(description: "gender: masculin or féminin. auxiliary: être or avoir. form or agreement: the correct verb form")
  var value: String
  @Guide(description: "For a verb form: present, imparfait, futur, conditionnel or subjonctif. Otherwise an empty string")
  var tense: String
  @Guide(description: "For a verb form: 1=je, 2=tu, 3=il/elle, 4=nous, 5=vous, 6=ils/elles. Otherwise 0")
  var person: Int
}

@Generable
struct Mistake: Equatable {
  @Guide(description: "The exact wrong words copied from the sentence")
  var span: String
  @Guide(description: "The kind of mistake", .anyOf(["gender", "agreement", "conjugation", "auxiliary", "other"]))
  var type: String
  @Guide(description: "The grammar facts this correction relies on", .maximumCount(3))
  var facts: [GrammarFact]
  @Guide(description: "The corrected words that replace the span")
  var correction: String
  @Guide(description: "One short sentence in English explaining the rule")
  var explanation: String
}

@Generable
struct CheckResult: Equatable {
  @Guide(description: "The learner's sentence with only the wrong words fixed; identical to the input if it is correct")
  var corrected: String
  @Guide(description: "One entry per word you changed in the corrected sentence; empty if you changed nothing", .maximumCount(6))
  var mistakes: [Mistake]
}

extension CheckResult {
  /// Entries whose correction is the same as the original words are not mistakes; the app drops them.
  var realMistakes: [Mistake] {
    mistakes.filter { Lexicon.normalize($0.span) != Lexicon.normalize($0.correction) }
  }
}

/// Export shape shared with eval/scripts (keep the field names in sync with lib.ts).
struct ExportFact: Codable, Sendable {
  let kind: String
  let word: String
  let value: String
  let tense: String?
  let person: Int?

  init(_ f: GrammarFact) {
    kind = f.kind
    word = f.word
    value = f.value
    tense = f.tense.isEmpty ? nil : f.tense
    person = f.person == 0 ? nil : f.person
  }
}

struct ExportMistake: Codable, Sendable {
  let span: String
  let type: String
  let correction: String
  let explanation: String
  let facts: [ExportFact]

  init(_ m: Mistake) {
    span = m.span
    type = m.type
    correction = m.correction
    explanation = m.explanation
    facts = m.facts.map(ExportFact.init)
  }

  /// A card on the check screen: the change it shows, and the explanation it shows under it. Its fact
  /// lines are the dictionary's own, so none are exported as model facts.
  init(card: CheckPresentation.Card) {
    span = card.wrong
    type = card.source == .model ? "model" : "diff"
    correction = card.right
    explanation = card.facts.contains { $0.status.isCorrection } ? "" : (card.explanation ?? "")
    facts = []
  }

  /// A change the dictionary turned down: the learner's words, the model's rejected change, and the line
  /// the screen shows. Not a fix, so it is kept apart from `errors`.
  init(upheld u: CheckPresentation.Upheld) {
    span = u.words
    type = "upheld"
    correction = u.rejected
    explanation = u.sentence
    facts = []
  }
}

struct ExportOutput: Codable, Sendable {
  let errors: [ExportMistake]
  let corrected: String
  /// Shown view only: changes the dictionary turned down, with the learner's words kept.
  let upheld: [ExportMistake]?

  init(_ r: CheckResult) {
    errors = r.mistakes.map(ExportMistake.init)
    corrected = r.corrected
    upheld = nil
  }

  /// What the check screen shows for the answer.
  init(_ p: CheckPresentation) {
    errors = p.cards.map(ExportMistake.init(card:))
    corrected = p.corrected
    upheld = p.upheld.isEmpty ? nil : p.upheld.map(ExportMistake.init(upheld:))
  }
}

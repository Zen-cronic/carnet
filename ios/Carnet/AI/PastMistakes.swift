import Foundation
import FoundationModels

/// One mistake the learner made in an earlier session.
struct PastMistake: Decodable, Sendable, Equatable {
  struct Fact: Decodable, Sendable, Equatable {
    let kind: String
    let lemma: String?
    let verb: String?
    /// For a conjugation mistake, the tense it is about (conditionnel, subjonctif...).
    let tense: String?
  }

  let id: String
  let type: String
  let sentence: String
  let wrong: String
  let right: String
  let rule: String
  let fact: Fact
}

/// The learner's mistake history, and which past mistakes are relevant to a new sentence.
/// Relevance is plain code over the words of the sentence; no model is involved.
struct MistakeHistory: Sendable {
  let mistakes: [PastMistake]
  /// Every surface form of each verb a past mistake is about (agreed participles and the five simple tenses).
  private let verbForms: [String: Set<String>]

  static let maxResults = 5
  static let maxCuePerType = 2

  init(mistakes: [PastMistake], lexicon: Lexicon) {
    self.mistakes = mistakes
    var forms: [String: Set<String>] = [:]
    for m in mistakes {
      guard let v = m.fact.verb, forms[v] == nil else { continue }
      var set = lexicon.agreedForms(of: v)
      if let entry = lexicon.verbs[v] {
        for row in [entry.pres, entry.impf, entry.fut, entry.cond, entry.subj] {
          for case let form? in row ?? [] { set.insert(Lexicon.normalize(form)) }
        }
      }
      forms[v] = set
    }
    verbForms = forms
  }

  /// The sample history bundled with the app (`past-mistakes-seed.json`), used until the learner has their own.
  static let seed: MistakeHistory = {
    struct File: Decodable { let mistakes: [PastMistake] }
    guard let url = Bundle.main.url(forResource: "past-mistakes-seed", withExtension: "json"),
          let data = try? Data(contentsOf: url),
          let file = try? JSONDecoder().decode(File.self, from: data)
    else { return MistakeHistory(mistakes: [], lexicon: .shared) }
    return MistakeHistory(mistakes: file.mistakes, lexicon: .shared)
  }()

  static func words(_ text: String) -> [String] {
    Lexicon.normalize(text)
      .components(separatedBy: CharacterSet.letters.inverted)
      .filter { !$0.isEmpty }
  }

  private static let auxiliaryForms: Set<String> = ["ai", "as", "a", "avons", "avez", "ont", "suis", "es", "est", "sommes", "êtes", "sont"]

  /// Mistake types whose rule the sentence's shape calls for (passé composé, si, que, a past habit, a future time).
  static func cues(in words: [String], lexicon: Lexicon) -> Set<String> {
    var out = Set<String>()
    let set = Set(words)
    for (w, next) in zip(words, words.dropFirst()) where auxiliaryForms.contains(w) && lexicon.isPastParticiple(next) {
      out.formUnion(["auxiliary", "agreement"])
      break
    }
    if set.contains("si") { out.insert("conditionnel") }
    if set.contains("que") || set.contains("qu") { out.insert("subjonctif") }
    if !set.isDisjoint(with: ["quand", "autrefois", "étais", "était", "étions", "étiez", "étaient"]) { out.insert("imparfait") }
    if !set.isDisjoint(with: ["demain", "prochain", "prochaine"]) { out.insert("futur") }
    return out
  }

  /// Word matches first, then at most two rule matches per mistake type, in history order; at most five.
  func relevant(to text: String, lexicon: Lexicon = .shared) -> [PastMistake] {
    let words = Self.words(text)
    let set = Set(words)
    let cues = Self.cues(in: words, lexicon: lexicon)
    var byWord: [PastMistake] = []
    var byCue: [PastMistake] = []
    var cueCount: [String: Int] = [:]
    for m in mistakes {
      let wordMatch: Bool
      if let lemma = m.fact.lemma {
        wordMatch = set.contains(Lexicon.normalize(lemma))
      } else if let verb = m.fact.verb {
        wordMatch = !(verbForms[verb] ?? []).isDisjoint(with: set)
      } else {
        wordMatch = false
      }
      if wordMatch {
        byWord.append(m)
        continue
      }
      let cue = m.type == "conjugation" ? (m.fact.tense ?? "") : m.type
      if cues.contains(cue), cueCount[m.type, default: 0] < Self.maxCuePerType {
        cueCount[m.type, default: 0] += 1
        byCue.append(m)
      }
    }
    return Array((byWord + byCue).prefix(Self.maxResults))
  }

  static func describe(_ found: [PastMistake]) -> String {
    guard !found.isEmpty else { return "No past mistakes recorded for these words." }
    return found.map { "Past mistake: «\($0.wrong)» → «\($0.right)». \($0.rule)" }.joined(separator: "\n")
  }
}

/// The learner's own past mistakes that bear on the sentence being checked.
/// The app holds the sentence, so the tool matches against it as well as the words the model passes.
struct PastMistakesTool: FoundationModels.Tool {
  let name = "pastMistakes"
  let description = "Look up mistakes this learner made in earlier sessions that are relevant to the sentence: what they wrote, the fix and the rule. Call it once before correcting."
  let sentence: String
  let history: MistakeHistory
  let log: ToolCallLog

  @Generable
  struct Arguments {
    @Guide(description: "The words of the sentence you want to check, separated by spaces")
    var words: String
  }

  func call(arguments: Arguments) async throws -> String {
    let result = MistakeHistory.describe(history.relevant(to: sentence + " " + arguments.words))
    log.append(ToolCallRecord(tool: name, args: ["words": arguments.words], result: result))
    return result
  }
}

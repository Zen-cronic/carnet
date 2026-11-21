import FirebaseAILogic
import Foundation
import FoundationModels

@Generable
struct LinePoint: Equatable {
  @Guide(description: "A word or short phrase copied exactly from the line")
  var phrase: String
  @Guide(description: "One short English sentence: what it means, or why it is easy to miss when you hear it")
  var note: String
}

@Generable
struct LineExplanation: Equatable {
  @Guide(description: "What the whole line means, in plain English")
  var meaning: String
  @Guide(description: "Up to three words or phrases from the line that are hard to catch or understand", .maximumCount(3))
  var points: [LinePoint]
  @Guide(description: "Grammar facts about nouns or verbs in the line: a noun's gender, a verb form, or a verb's auxiliary", .maximumCount(3))
  var facts: [GrammarFact]
}

/// Explains one line the learner missed, on the phone, with no network: Apple's on-device model
/// through Firebase AI Logic writes the explanation, and the dictionary checker rules on every grammar
/// fact it states before anything is shown.
struct LineExplainer {
  struct Outcome: Sendable {
    let line: String
    /// The explanation after the dictionary ruled on it; this is what the screen shows.
    let explanation: LineExplanation
    let report: CheckReport
    let modelVersion: String
    let latency: Duration
    var ranOnDevice: Bool { modelVersion == LineExplainer.onDeviceModelVersion }
  }

  /// `rawResponse.modelVersion` when Apple's on-device model answered.
  static let onDeviceModelVersion = "apple-foundation-models-system-language-model"

  /// Whether Apple's on-device model can run here.
  static var onDeviceReady: Bool {
    if case .available = FirebaseAI.SystemLanguageModel.default.availability { return true }
    return false
  }

  static let instructions = """
  You help an English-speaking learner understand one line of spoken Canadian French that they missed \
  in a listening exercise. Say what the line means in plain English. Then point out at most three \
  words or phrases from the line that make it hard to catch or understand: fast or reduced speech, \
  a Canadian French word or expression, a number or a time. Then list grammar facts about nouns or verbs in \
  the line (a noun's gender, a verb form, or which auxiliary a verb takes). Keep every note short.
  """

  static let maxResponseTokens = 600

  /// - Parameter gloss: the pack's English meaning for a key line, if there is one; it anchors the
  ///   on-device model so a small model does not invent a different meaning.
  func explain(line: String, gloss: String? = nil, scene: ListeningScene) async throws -> Outcome {
    let ai = FirebaseAI.firebaseAI(backend: .googleAI())
    // On-device only: this runs where there is no signal, and it costs nothing.
    let session = ai.generativeModelSession(model: .systemModel(), instructions: Self.instructions)
    let options = FoundationModels.GenerationOptions(sampling: .greedy, maximumResponseTokens: Self.maxResponseTokens)
    var prompt = """
    Situation: \(scene.situation)
    Speaker: \(scene.speaker)
    Line: \(line)
    """
    if let gloss, !gloss.isEmpty { prompt += "\nMeaning of the line (from the lesson, keep to it): \(gloss)" }
    let trace = AITrace.start(.explain, route: .onDeviceOnly)
    let start = ContinuousClock.now
    let response: GenerativeModelSession.Response<LineExplanation>
    do {
      response = try await session.respond(to: prompt, generating: LineExplanation.self, options: options)
    } catch {
      trace.failed()
      throw error
    }
    let latency = ContinuousClock.now - start
    let version = response.rawResponse.modelVersion
    trace.succeeded(modelVersion: version, model: AITrace.modelName(modelVersion: version, cloudModel: version))
    let (checked, report) = Self.check(response.content, line: line)
    return Outcome(
      line: line,
      explanation: checked,
      report: report,
      modelVersion: response.rawResponse.modelVersion,
      latency: latency
    )
  }

  /// Runs the same dictionary checker the sentence check uses: every grammar fact is confirmed,
  /// corrected from the dictionary, dropped, or marked unverified; gender and auxiliary claims written
  /// in the notes are ruled on too, but only about words in the line.
  static func check(_ e: LineExplanation, line: String, lexicon: Lexicon = .shared) -> (LineExplanation, CheckReport) {
    let facts = HeardFacts.prepare(e.facts, lexicon: lexicon)
    let owner = Mistake(span: line, type: "other", facts: facts, correction: line, explanation: e.meaning)
    let (checked, report) = AnswerChecker.check(CheckResult(corrected: line, mistakes: [owner]), lexicon: lexicon)
    var out = e
    out.facts = checked.mistakes[0].facts
    out.meaning = checked.mistakes[0].explanation
    var records = report.records
    for i in out.points.indices {
      let (text, claims) = AnswerChecker.checkExplanation(out.points[i].note, mistake: 0, about: owner, lexicon: lexicon)
      out.points[i].note = text
      records += claims
    }
    return (out, CheckReport(records: records))
  }
}

/// What "Explain this line" shows, by the same rule as "Why?": the model's words are never presented
/// as the explanation on their own. Facts the dictionary confirmed or corrected about words in the line
/// come first; the lesson's own meaning for the line (the pack gloss) is the reliable part when there
/// is one. The model's meaning and notes are shown muted under the facts when the dictionary checked
/// something, and kept behind "The model's unchecked words" when it checked nothing.
/// Pure data: no SwiftUI, so tests build it from a hand-written explanation.
struct LineExplainPresentation: Equatable {
  /// The pack's English meaning for the line, if it has one.
  let gloss: String?
  /// Facts the dictionary confirmed or corrected about words in the line.
  let facts: [CheckPresentation.FactLine]
  /// The model's meaning for the whole line, after the dictionary check.
  let meaning: String
  /// The model's "listen for" notes, after the dictionary check.
  let points: [LinePoint]
  /// Facts left out: unchecked, removed by the dictionary, or about words that aren't in the line.
  let hidden: Int

  /// True when a shown fact is the dictionary's value in place of the model's.
  var overruled: Bool { facts.contains { $0.status.isCorrection } }
  /// The model's text sits under checked facts; with none, it goes behind a disclosure.
  var modelTextIsUnchecked: Bool { facts.isEmpty }
  var chip: CheckReport.Chip { overruled ? .correctedByDictionary : facts.isEmpty ? .unchecked : .checked }

  init(line: String, gloss: String?, explanation: LineExplanation, report: CheckReport, lexicon: Lexicon = .shared) {
    let lineWords = Tokenizer.tokens(line).map(\.key)
    let about = lineWords.reduce(into: Set<String>()) { $0.formUnion(WhyPresentation.keys(for: $1, lexicon: lexicon)) }
    var lines: [CheckPresentation.FactLine] = []
    var hidden = 0
    func add(_ line: CheckPresentation.FactLine) {
      if !lines.contains(where: { $0.text.lowercased() == line.text.lowercased() }) { lines.append(line) }
    }
    for (i, fact) in explanation.facts.enumerated() {
      let line = CheckPresentation.factLine(fact, record: report.status(mistake: 0, fact: i))
      guard line.status == .checked || line.status.isCorrection,
            WhyPresentation.concerns(fact.word, about, lexicon: lexicon) else { hidden += 1; continue }
      // A verb form is shown only when the line says it. The dictionary "correcting" a form the model
      // filed under the wrong person would put a form on screen that the speaker never said.
      let k = Lexicon.normalize(fact.kind)
      if k == "form" || k == "agreement", FactVerifier.statedAuxiliary(fact.value) == nil,
         let last = Tokenizer.tokens(fact.value).last?.key, !lineWords.contains(last) { hidden += 1; continue }
      add(line)
    }
    hidden += report.records.filter { $0.source == .fact && $0.status == .dropped }.count
    for record in report.records where record.source == .explanation {
      guard WhyPresentation.concerns(record.word, about, lexicon: lexicon) else { continue }
      let word = Lexicon.normalize(record.word)
      switch record.status {
      case .confirmed:
        add(.init(text: CheckPresentation.claim(kind: record.kind, word: word, value: record.stated), status: .checked))
      case .corrected:
        add(.init(
          text: CheckPresentation.claim(kind: record.kind, word: word, value: record.dictionary ?? record.stated),
          status: .corrected(modelSaid: CheckPresentation.valueWord(kind: record.kind, value: record.stated))
        ))
      case .dropped, .unverified:
        break
      }
    }
    let trimmedGloss = gloss?.trimmingCharacters(in: .whitespacesAndNewlines)
    self.gloss = (trimmedGloss?.isEmpty ?? true) ? nil : trimmedGloss
    facts = lines
    meaning = explanation.meaning.trimmingCharacters(in: .whitespacesAndNewlines)
    points = explanation.points
    self.hidden = hidden
  }
}

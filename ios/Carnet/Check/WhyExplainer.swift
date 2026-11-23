import FirebaseAILogic
import Foundation
import FoundationModels

/// The model's account of one change, before the dictionary rules on it.
@Generable
struct ChangeExplanation: Equatable {
  @Guide(description: "The grammar facts the explanation relies on: a noun's gender, a verb form, or the auxiliary a verb takes", .maximumCount(3))
  var facts: [GrammarFact]
  @Guide(description: "Why the change is right, in one or two short sentences of plain English, about this change only")
  var explanation: String
}

/// "Why?" for one change on a mistake card. Apple's on-device model, through Firebase AI Logic,
/// explains the change from what it knows, with no tool calls; the dictionary checker then rules on
/// every grammar fact it states before anything is shown, so a wrong gender or auxiliary is shown
/// corrected on the highlighter. Debug builds can hand the model the dictionary tools to compare.
struct WhyExplainer {
  struct Outcome: Sendable {
    /// The model's answer as it came back.
    let raw: ChangeExplanation
    /// The same answer after the dictionary check.
    let checked: ChangeExplanation
    let report: CheckReport
    let modelVersion: String
    let toolCalls: [ToolCallRecord]
    let latency: Duration
    let retried: Bool
    var ranOnDevice: Bool { modelVersion == SentenceChecker.onDeviceModelVersion }
    var seconds: Double { Double(latency.components.seconds) + Double(latency.components.attoseconds) / 1e18 }
  }

  static let instructions = """
  You explain one correction to an English-speaking learner of French. You get the learner's \
  sentence and one change that fixes it. Before you state a noun's gender, a verb form or the \
  auxiliary a verb takes, call lookupNoun (nouns) or conjugate (verbs) and use only what the tool \
  returns. List the grammar facts the change relies on, then say why the change is right in one or \
  two short sentences of plain English, about this change only.
  """

  /// Without the dictionary tools: the plain on-device model explains from what it knows.
  static let instructionsWithoutTools = """
  You explain one correction to an English-speaking learner of French. You get the learner's \
  sentence and one change that fixes it. List the grammar facts the change relies on (a noun's \
  gender, a verb form, or the auxiliary a verb takes), then say why the change is right in one or \
  two short sentences of plain English, about this change only.
  """

  static let maxResponseTokens = 600

  /// Whether the model may call the dictionary tools before it answers. Off in the app: measured on
  /// 2026-11-19 and 2026-11-22, the tools made "Why?" slower and hid the model's wrong facts from the
  /// dictionary instead of letting it correct them (`eval/results/2026-11-22-why-tools-off/`). Debug
  /// runs can turn them on (`-whyTools on`) to compare on the same changes.
  var useTools = false

  /// Whether Apple's on-device model can run here.
  static var onDeviceReady: Bool {
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("-simulateModelUnavailable") { return false }
    #endif
    if case .available = FirebaseAI.SystemLanguageModel.default.availability { return true }
    return false
  }

  static func prompt(sentence: String, corrected: String? = nil, wrong: String, right: String) -> String {
    let change: String = if wrong.isEmpty {
      "add « \(right) »"
    } else if right.isEmpty {
      "remove « \(wrong) »"
    } else {
      "« \(wrong) » → « \(right) »"
    }
    var out = "Sentence: \(sentence)\n"
    if let corrected, corrected != sentence { out += "Corrected sentence: \(corrected)\n" }
    return out + "Change: \(change)"
  }

  func explain(sentence: String, corrected: String? = nil, wrong: String, right: String) async throws -> Outcome {
    let ai = AppCheckConfig.ai()
    let prompt = Self.prompt(sentence: sentence, corrected: corrected, wrong: wrong, right: right)
    let trace = AITrace.start(.why, route: .onDeviceOnly)
    let clock = ContinuousClock()
    let start = clock.now
    var retried = false
    let answer: (content: ChangeExplanation, version: String, log: ToolCallLog)
    do {
      do {
        answer = try await respond(prompt, ai: ai, retry: false)
      } catch where SentenceChecker.isDecodingFailure(error) {
        // Same rule as the sentence check: one seeded retry, so runs repeat.
        retried = true
        answer = try await respond(prompt, ai: ai, retry: true)
      }
    } catch {
      trace.failed(metrics: ["retries": retried ? 1 : 0])
      throw error
    }
    let latency = clock.now - start
    trace.succeeded(
      modelVersion: answer.version, model: AITrace.modelName(modelVersion: answer.version, cloudModel: answer.version),
      metrics: ["tool_calls": answer.log.all.count, "retries": retried ? 1 : 0]
    )
    let (checked, report) = Self.check(answer.content, sentence: sentence, corrected: corrected, wrong: wrong, right: right)
    return Outcome(raw: answer.content, checked: checked, report: report, modelVersion: answer.version, toolCalls: answer.log.all, latency: latency, retried: retried)
  }

  private func respond(_ prompt: String, ai: FirebaseAI, retry: Bool) async throws -> (content: ChangeExplanation, version: String, log: ToolCallLog) {
    let log = ToolCallLog()
    // On-device only: the explanation works with no signal and costs nothing.
    let session = ai.generativeModelSession(
      model: .systemModel(),
      tools: useTools ? [LookupNounTool(log: log), ConjugateTool(log: log), AgreementTool(log: log)] : [],
      instructions: useTools ? Self.instructions : Self.instructionsWithoutTools
    )
    let sampling: FoundationModels.GenerationOptions.SamplingMode = retry
      ? .random(probabilityThreshold: 0.9, seed: SentenceChecker.retrySeed)
      : .greedy
    let options = FoundationModels.GenerationOptions(sampling: sampling, maximumResponseTokens: Self.maxResponseTokens)
    let response = try await session.respond(to: prompt, generating: ChangeExplanation.self, options: options)
    return (response.content, response.rawResponse.modelVersion, log)
  }

  /// The dictionary checker the sentence check uses, on this one change: every stated fact is
  /// confirmed, corrected, dropped or marked unverified, and gender and auxiliary claims in the
  /// explanation are ruled on when they are about the change's words.
  static func check(_ e: ChangeExplanation, sentence: String = "", corrected: String? = nil, wrong: String, right: String, lexicon: Lexicon = .shared) -> (ChangeExplanation, CheckReport) {
    // Pronouns and articles named as the fact's word go; conjugated forms become infinitives.
    let facts = HeardFacts.prepare(e.facts, lexicon: lexicon)
    // Claims in the explanation are ruled on when they are about the change or the two words after it
    // ("café is masculine" on "la → le" before "café").
    let span = ([wrong] + WhyPresentation.following(wrong, in: sentence)).joined(separator: " ")
    let correction = ([right] + WhyPresentation.following(right, in: corrected ?? "")).joined(separator: " ")
    let owner = Mistake(span: span, type: "other", facts: facts, correction: correction, explanation: e.explanation)
    let (checked, report) = AnswerChecker.check(CheckResult(corrected: right, mistakes: [owner]), lexicon: lexicon)
    var out = e
    out.facts = checked.mistakes[0].facts
    out.explanation = checked.mistakes[0].explanation
    return (out, report)
  }
}

/// Runs one explanation at a time: the on-device model takes one request at a time.
@MainActor
enum WhyQueue {
  private static var tail: Task<Void, Never>?

  static func run<T: Sendable>(_ operation: @escaping @Sendable () async -> T) async -> T {
    let previous = tail
    let task = Task { () -> T in
      await previous?.value
      return await operation()
    }
    tail = Task { _ = await task.value }
    return await task.value
  }
}

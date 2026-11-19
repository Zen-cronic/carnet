import FirebaseAILogic
import FirebasePerformance
import FoundationModels
import Foundation

/// Checks one learner sentence through Firebase AI Logic.
///
/// The short check runs on Apple's on-device model. With tools on, the model must look up every
/// grammar fact in the bundled dictionary; with tools off it answers from its own knowledge
/// (the plain-model baseline the eval compares against).
struct SentenceChecker {
  enum Route: String, Codable, Sendable, CaseIterable {
    /// Apple's on-device model only; fails rather than leaving the phone.
    case onDeviceOnly = "on_device_only"
    /// Apple's on-device model first, Gemini in the cloud if it is unavailable.
    case hybrid
    /// Gemini in the cloud first, Apple's on-device model if the cloud call fails (for example offline).
    case cloudFirst = "cloud_first"
  }

  /// Fast cloud model used as the fallback (and the primary for cloud-first features).
  /// The weekly planner uses a larger model; this one should feel as quick as the phone.
  static let cloudModelName = "gemini-3.5-flash-lite"
  static let onDeviceModelVersion = "apple-foundation-models-system-language-model"
  /// Keeps one check inside the on-device model's 4,096-token context (greedy decoding can repeat itself).
  static let maxResponseTokens = 800

  struct Outcome: Sendable {
    /// The model's answer as it came back.
    let result: CheckResult
    /// The same answer after the dictionary ruled on every grammar fact in it; this is what the app shows.
    let checked: CheckResult
    /// What the dictionary confirmed, corrected, dropped or could not check.
    let report: CheckReport
    let modelVersion: String
    let toolCalls: [ToolCallRecord]
    let latency: Duration
    /// True when the first answer could not be decoded and the check was asked again.
    let retried: Bool
    var ranOnDevice: Bool { modelVersion == SentenceChecker.onDeviceModelVersion }
  }

  static let instructionsWithTools = """
  You correct French written by a learner. First write the corrected sentence, changing only words \
  that are wrong: noun gender (article or possessive), verb conjugation, past participle agreement, \
  or être/avoir in the passé composé. Keep the learner's tense and meaning. Most sentences have zero, \
  one or two mistakes. Then list each change you made. Before you state a noun's gender, a verb form \
  or an auxiliary, call lookupNoun (nouns) or conjugate (verbs, every tense) and use only what the \
  tool returns.
  """

  static let instructionsWithoutTools = """
  You correct French written by a learner. First write the corrected sentence, changing only words \
  that are wrong: noun gender (article or possessive), verb conjugation, past participle agreement, \
  or être/avoir in the passé composé. Keep the learner's tense and meaning. Most sentences have zero, \
  one or two mistakes. Then list each change you made and the grammar facts it relies on.
  """

  let route: Route
  let useTools: Bool

  func check(_ text: String) async throws -> Outcome {
    let ai = FirebaseAI.firebaseAI(backend: .googleAI())
    let model: any LanguageModelProvider = switch route {
    case .onDeviceOnly:
      .systemModel()
    case .hybrid:
      .hybridModel(primary: .systemModel(), secondary: .geminiModel(name: Self.cloudModelName))
    case .cloudFirst:
      .hybridModel(primary: .geminiModel(name: Self.cloudModelName), secondary: .systemModel())
    }
    // One Performance Monitoring trace per check, tagged with where it actually ran,
    // so on-device and cloud latency show up separately in the console.
    let trace = Performance.startTrace(name: "hybrid_inference")
    trace?.setValue(route.rawValue, forAttribute: "route")
    trace?.setValue(useTools ? "on" : "off", forAttribute: "tools")
    let clock = ContinuousClock()
    let start = clock.now
    var retried = false
    let answer: (response: GenerativeModelSession.Response<CheckResult>, log: ToolCallLog)
    do {
      do {
        answer = try await respond(to: text, ai: ai, model: model, options: options(retry: false))
      } catch where Self.isDecodingFailure(error) {
        // Greedy decoding can loop on one token until the answer no longer parses. Asking again
        // greedily would repeat the same loop, so the one retry samples (seeded, so runs repeat).
        retried = true
        trace?.setValue("yes", forAttribute: "retried")
        answer = try await respond(to: text, ai: ai, model: model, options: options(retry: true))
      }
    } catch {
      trace?.setValue("failed", forAttribute: "inference_source")
      trace?.stop()
      throw error
    }
    let latency = clock.now - start
    let version = answer.response.rawResponse.modelVersion ?? "unknown"
    trace?.setValue(version == Self.onDeviceModelVersion ? "on_device" : "in_cloud", forAttribute: "inference_source")
    trace?.incrementMetric("tool_calls", by: Int64(answer.log.all.count))
    trace?.stop()
    let (checked, report) = AnswerChecker.check(answer.response.content)
    return Outcome(
      result: answer.response.content,
      checked: checked,
      report: report,
      modelVersion: version,
      toolCalls: answer.log.all,
      latency: latency,
      retried: retried
    )
  }

  /// Seed for the single retry after a decoding failure.
  static let retrySeed: UInt64 = 1

  private func options(retry: Bool) -> any GenerationOptionsRepresentable {
    let sampling: FoundationModels.GenerationOptions.SamplingMode = retry
      ? .random(probabilityThreshold: 0.9, seed: Self.retrySeed)
      : .greedy
    let onDevice = FoundationModels.GenerationOptions(sampling: sampling, maximumResponseTokens: Self.maxResponseTokens)
    return switch route {
    case .onDeviceOnly:
      onDevice
    case .hybrid, .cloudFirst:
      .hybrid(
        gemini: GenerationConfig(temperature: retry ? 0.4 : 0, maxOutputTokens: Self.maxResponseTokens),
        foundationModels: onDevice
      )
    }
  }

  private func respond(
    to text: String,
    ai: FirebaseAI,
    model: any LanguageModelProvider,
    options: any GenerationOptionsRepresentable
  ) async throws -> (response: GenerativeModelSession.Response<CheckResult>, log: ToolCallLog) {
    let log = ToolCallLog()
    let tools: [any FoundationModels.Tool] = useTools
      ? [LookupNounTool(log: log), ConjugateTool(log: log), AgreementTool(log: log)]
      : []
    // A new session per attempt: a session keeps history, and each check must stand alone.
    let session = ai.generativeModelSession(
      model: model,
      tools: tools,
      instructions: useTools ? Self.instructionsWithTools : Self.instructionsWithoutTools
    )
    let response = try await session.respond(to: "Phrase : \(text)", generating: CheckResult.self, options: options)
    return (response, log)
  }

  static func isDecodingFailure(_ error: any Error) -> Bool {
    if let e = error as? FoundationModels.LanguageModelSession.GenerationError, case .decodingFailure = e { return true }
    return String(describing: error).hasPrefix("decodingFailure")
  }

  /// Whether Apple's on-device model can run here, and why not if it can't.
  static var onDeviceAvailability: String {
    switch FirebaseAI.SystemLanguageModel.default.availability {
    case .available: "available"
    case let .unavailable(reason): "unavailable (\(reason))"
    }
  }
}

import FirebaseAILogic
import FoundationModels
import Foundation

/// Checks one learner sentence through Firebase AI Logic.
///
/// The short check runs on Apple's on-device model. With the dictionary tools, the model must look up
/// every grammar fact in the bundled dictionary; with no tools it answers from its own knowledge
/// (the plain-model baseline the eval compares against). With the past-mistakes tool, it is first
/// shown the learner's own earlier mistakes that bear on the sentence.
/// Either way, the dictionary checker rules on every grammar fact in the answer afterwards.
struct SentenceChecker {
  /// Which tools the on-device model may call during a check.
  struct Tools: OptionSet, Sendable, Hashable {
    let rawValue: Int
    /// lookupNoun, conjugate and agreement over the bundled dictionary.
    static let dictionary = Tools(rawValue: 1 << 0)
    /// The learner's own past mistakes relevant to the sentence.
    static let pastMistakes = Tools(rawValue: 1 << 1)

    /// Run names used in the eval export.
    static let byExportName: [String: Tools] = [
      "tools_off": [],
      "tools_on": .dictionary,
      "past_mistakes": .pastMistakes,
      "past_mistakes_dict": [.pastMistakes, .dictionary],
    ]

    var exportName: String {
      Self.byExportName.first { $0.value == self }?.key ?? "tools_\(rawValue)"
    }

    /// The everyday check: no tool calls, then the dictionary checker. On the 20-sentence eval, tool
    /// calls caught no more errors than this (dictionary tools) or fewer (past mistakes, which the model
    /// copied into its answers), and were slower (eval/results/2026-11-18-past-mistakes/).
    static let `default`: Tools = []
    /// The dictionary tools: the model looks each fact up before stating it. Slower; kept for the eval
    /// comparison (`tools_on`). "Why?" (`WhyExplainer`) runs without tools.
    static let explain: Tools = .dictionary
  }

  enum Route: String, Codable, Sendable, CaseIterable {
    /// Apple's on-device model only; fails rather than leaving the phone.
    case onDeviceOnly = "on_device_only"
    /// Apple's on-device model first, Gemini in the cloud if it is unavailable.
    case hybrid
    /// Gemini in the cloud first, Apple's on-device model if the cloud call fails (for example offline).
    case cloudFirst = "cloud_first"
    /// Gemini in the cloud only, with no fallback to Apple's model. Used only when the learner asks for the
    /// cloud after Apple's on-device model couldn't answer, so the answer can't quietly come from the
    /// phone again.
    case cloudOnly = "cloud_only"

    var traceRoute: AITrace.Route {
      switch self {
      case .onDeviceOnly: .onDeviceOnly
      case .hybrid: .hybrid
      case .cloudFirst: .cloudFirst
      case .cloudOnly: .cloudOnly
      }
    }
  }

  /// The check's fast cloud model: the first model on the cloud-first route, the fallback on the hybrid
  /// route, and the only model on the cloud-only route ("Check it in the cloud instead"). The weekly
  /// planner uses a larger model; this one should feel as quick as the phone.
  /// From Remote Config (`check_cloud_model`); the default is `gemini-3.5-flash-lite`.
  static var cloudModelName: String { CloudModelConfig.checkCloudModel }
  static let onDeviceModelVersion = "apple-foundation-models-system-language-model"
  /// Keeps one check inside the on-device model's 4,096-token context (greedy decoding can repeat itself).
  static let maxResponseTokens = 800

  /// Gemini's output budget for one check: one token per character of the text plus 1,024 for the list
  /// of mistakes, from 2,048 up to 8,192. Gemini has no 4,096-token context to fit, and its corrected text
  /// repeats the whole text (about a token per three or four characters of French). The cloud check is
  /// offered for texts too long for Apple's model, so the on-device cap of 800 would cut its answer short.
  static func cloudResponseTokens(for text: String) -> Int {
    min(8_192, max(2_048, text.count + 1_024))
  }

  /// How long a check waits for Gemini before it gives up, on every route that asks it. The SDK's own
  /// default is 180 s; like every other cloud job, the check sets its own.
  static let cloudTimeout: TimeInterval = 30
  static var cloudRequestOptions: RequestOptions { RequestOptions(timeout: cloudTimeout) }
  /// The one Gemini model a check can ask, with the check's own request timeout.
  static var cloudModel: GeminiModelProvider { .geminiModel(name: cloudModelName, requestOptions: cloudRequestOptions) }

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

  /// Added in front of the instructions when the past-mistakes tool is on.
  static let pastMistakesPreamble = "First call pastMistakes once: it returns mistakes this learner made before "
    + "(what they wrote, the fix and the rule). Treat them as hints about what to check, not as proof: "
    + "a past mistake does not mean this sentence has it. "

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
  let tools: Tools
  /// The `feature` tag on this check's Performance trace (`speak` for a spoken answer).
  var traceFeature: AITrace.Feature = .check
  /// Past mistakes the pastMistakes tool reads from.
  var history: MistakeHistory = .seed

  init(route: Route, tools: Tools = .default) {
    self.route = route
    self.tools = tools
  }

  /// true = the dictionary tools (`Tools.explain`, for the eval comparison); false = no tools (`Tools.default`).
  init(route: Route, useTools: Bool) {
    self.init(route: route, tools: useTools ? .dictionary : [])
  }

  var useTools: Bool { !tools.isEmpty }

  var instructions: String {
    let base = tools.contains(.dictionary) ? Self.instructionsWithTools : Self.instructionsWithoutTools
    return tools.contains(.pastMistakes) ? Self.pastMistakesPreamble + base : base
  }

  func check(_ text: String) async throws -> Outcome {
    let ai = AppCheckConfig.ai()
    let model: any LanguageModelProvider = switch route {
    case .onDeviceOnly:
      .systemModel()
    case .hybrid:
      .hybridModel(primary: .systemModel(), secondary: Self.cloudModel)
    case .cloudFirst:
      .hybridModel(primary: Self.cloudModel, secondary: .systemModel())
    case .cloudOnly:
      Self.cloudModel
    }
    // One Performance Monitoring trace per check, tagged with where it actually ran (AITrace),
    // so on-device and cloud latency show up separately in the console.
    let trace = AITrace.start(traceFeature, route: route.traceRoute)
    let clock = ContinuousClock()
    let start = clock.now
    var retried = false
    let answer: (response: GenerativeModelSession.Response<CheckResult>, log: ToolCallLog)
    do {
      do {
        answer = try await respond(to: text, ai: ai, model: model, options: options(retry: false, text: text))
      } catch where Self.isDecodingFailure(error) {
        // Greedy decoding can loop on one token until the answer no longer parses. Asking again
        // greedily would repeat the same loop, so the one retry samples (seeded, so runs repeat).
        retried = true
        answer = try await respond(to: text, ai: ai, model: model, options: options(retry: true, text: text))
      }
    } catch {
      trace.failed(metrics: ["retries": retried ? 1 : 0])
      throw error
    }
    let latency = clock.now - start
    let version = answer.response.rawResponse.modelVersion ?? "unknown"
    let ranOnDevice = AITrace.source(modelVersion: version) == .onDevice
    // The fallback is the second model of a hybrid route answering (cloud on .hybrid, Apple's model on .cloudFirst).
    let fallback = switch route {
    case .onDeviceOnly: false
    case .hybrid: !ranOnDevice
    case .cloudFirst: ranOnDevice
    case .cloudOnly: false
    }
    trace.succeeded(
      modelVersion: version, model: AITrace.modelName(modelVersion: version, cloudModel: Self.cloudModelName), fallback: fallback,
      metrics: ["tool_calls": answer.log.all.count, "retries": retried ? 1 : 0]
    )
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

  /// The options for one attempt at checking `text`. Apple's model keeps its 800-token cap on every route;
  /// Gemini gets `cloudResponseTokens(for:)`.
  func options(retry: Bool, text: String) -> any GenerationOptionsRepresentable {
    let sampling: FoundationModels.GenerationOptions.SamplingMode = retry
      ? .random(probabilityThreshold: 0.9, seed: Self.retrySeed)
      : .greedy
    let onDevice = FoundationModels.GenerationOptions(sampling: sampling, maximumResponseTokens: Self.maxResponseTokens)
    let gemini = GenerationConfig(temperature: retry ? 0.4 : 0, maxOutputTokens: Self.cloudResponseTokens(for: text))
    return switch route {
    case .onDeviceOnly:
      onDevice
    case .hybrid, .cloudFirst:
      .hybrid(gemini: gemini, foundationModels: onDevice)
    case .cloudOnly:
      gemini
    }
  }

  private func respond(
    to text: String,
    ai: FirebaseAI,
    model: any LanguageModelProvider,
    options: any GenerationOptionsRepresentable
  ) async throws -> (response: GenerativeModelSession.Response<CheckResult>, log: ToolCallLog) {
    let log = ToolCallLog()
    var callable: [any FoundationModels.Tool] = []
    if tools.contains(.pastMistakes) {
      callable.append(PastMistakesTool(sentence: text, history: history, log: log))
    }
    if tools.contains(.dictionary) {
      callable += [LookupNounTool(log: log), ConjugateTool(log: log), AgreementTool(log: log)]
    }
    // A new session per attempt: a session keeps history, and each check must stand alone.
    let session = ai.generativeModelSession(
      model: model,
      tools: callable,
      instructions: instructions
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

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
    let result: CheckResult
    let modelVersion: String
    let toolCalls: [ToolCallRecord]
    let latency: Duration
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
    let log = ToolCallLog()
    let tools: [any FoundationModels.Tool] = useTools
      ? [LookupNounTool(log: log), ConjugateTool(log: log), AgreementTool(log: log)]
      : []
    let model: any LanguageModelProvider = switch route {
    case .onDeviceOnly:
      .systemModel()
    case .hybrid:
      .hybridModel(primary: .systemModel(), secondary: .geminiModel(name: Self.cloudModelName))
    case .cloudFirst:
      .hybridModel(primary: .geminiModel(name: Self.cloudModelName), secondary: .systemModel())
    }
    // A new session per sentence: a session keeps history, and each check must stand alone.
    let session = ai.generativeModelSession(
      model: model,
      tools: tools,
      instructions: useTools ? Self.instructionsWithTools : Self.instructionsWithoutTools
    )
    let options: any GenerationOptionsRepresentable = switch route {
    case .onDeviceOnly:
      FoundationModels.GenerationOptions(sampling: .greedy, maximumResponseTokens: Self.maxResponseTokens)
    case .hybrid, .cloudFirst:
      .hybrid(
        gemini: GenerationConfig(temperature: 0, maxOutputTokens: Self.maxResponseTokens),
        foundationModels: FoundationModels.GenerationOptions(sampling: .greedy, maximumResponseTokens: Self.maxResponseTokens)
      )
    }
    // One Performance Monitoring trace per check, tagged with where it actually ran,
    // so on-device and cloud latency show up separately in the console.
    let trace = Performance.startTrace(name: "hybrid_inference")
    trace?.setValue(route.rawValue, forAttribute: "route")
    trace?.setValue(useTools ? "on" : "off", forAttribute: "tools")
    let clock = ContinuousClock()
    let start = clock.now
    let response: GenerativeModelSession.Response<CheckResult>
    do {
      response = try await session.respond(
        to: "Phrase : \(text)",
        generating: CheckResult.self,
        options: options
      )
    } catch {
      trace?.setValue("failed", forAttribute: "inference_source")
      trace?.stop()
      throw error
    }
    let latency = clock.now - start
    let version = response.rawResponse.modelVersion ?? "unknown"
    trace?.setValue(version == Self.onDeviceModelVersion ? "on_device" : "in_cloud", forAttribute: "inference_source")
    trace?.incrementMetric("tool_calls", by: Int64(log.all.count))
    trace?.stop()
    return Outcome(
      result: response.content,
      modelVersion: version,
      toolCalls: log.all,
      latency: latency
    )
  }

  /// Whether Apple's on-device model can run here, and why not if it can't.
  static var onDeviceAvailability: String {
    switch FirebaseAI.SystemLanguageModel.default.availability {
    case .available: "available"
    case let .unavailable(reason): "unavailable (\(reason))"
    }
  }
}

/// Checks each fact the model stated against the dictionary, so the screen can mark it
/// "dictionary ✓" or show the dictionary's value instead.
enum FactVerifier {
  enum Status: Equatable, Sendable {
    case confirmed
    case corrected(String)
    case notInDictionary
  }

  static func verify(_ f: GrammarFact, lexicon: Lexicon = .shared) -> Status {
    let value = Lexicon.normalize(f.value)
    switch f.kind {
    case "gender":
      guard let noun = lexicon.lookupNoun(f.word), noun.gender != "mf" else { return .notInDictionary }
      let stated = value.hasPrefix("m") ? "m" : value.hasPrefix("f") ? "f" : ""
      return stated == noun.gender ? .confirmed : .corrected(noun.gender == "m" ? "masculin" : "féminin")
    case "auxiliary":
      guard let aux = lexicon.auxiliary(of: f.word) else { return .notInDictionary }
      if aux == "both" { return .confirmed }
      return value.contains(aux == "être" ? "être" : "avoir") ? .confirmed : .corrected(aux)
    case "form":
      guard let tense = Lexicon.Tense(loose: f.tense),
            let fact = lexicon.conjugate(f.word, tense: tense, person: f.person) else { return .notInDictionary }
      let stated = value.split(separator: " ").last.map(String.init) ?? value
      let want = fact.form.split(separator: " ").last.map(String.init) ?? fact.form
      return stated == want ? .confirmed : .corrected(fact.form)
    case "agreement":
      let forms = lexicon.agreedForms(of: f.word)
      guard !forms.isEmpty else { return .notInDictionary }
      let stated = value.split(separator: " ").last.map(String.init) ?? value
      return forms.contains(stated) ? .confirmed : .corrected(forms.sorted().joined(separator: " / "))
    default:
      return .notInDictionary
    }
  }
}

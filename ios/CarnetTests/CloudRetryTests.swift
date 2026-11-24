import FirebaseAILogic
import Foundation
import FoundationModels
import Testing
@testable import Carnet

/// After Apple's on-device model couldn't answer a text, the Write tab offers to check it in the cloud,
/// and sends nothing until the learner taps. These tests pin when the offer appears, that the tap uses
/// the cloud-only route (no quiet fallback to the phone), that the cloud answer has room for the text and
/// says plainly why it stopped, and that the Remote Config switch turns the offer off.
@Suite("Check it in the cloud instead")
struct CloudRetryTests {
  struct Failure: Error, CustomStringConvertible {
    let description: String
  }

  @Test func offeredOnlyAfterTheOnDeviceModelCouldNotAnswer() {
    for text in ["decodingFailure(context)", "guardrailViolation(x)", "exceededContextWindowSize(y)"] {
      #expect(CheckView.offersCloudRetry(Failure(description: text), route: .onDeviceOnly, enabled: true), "\(text)")
    }
    // The model isn't on this iPhone, or the check already went to the cloud: no offer.
    #expect(!CheckView.offersCloudRetry(Failure(description: "unavailable(assetsUnavailable)"), route: .onDeviceOnly, enabled: true))
    #expect(!CheckView.offersCloudRetry(Failure(description: "something else"), route: .onDeviceOnly, enabled: true))
    for route in [SentenceChecker.Route.cloudFirst, .cloudOnly, .hybrid] {
      #expect(!CheckView.offersCloudRetry(Failure(description: "decodingFailure"), route: route, enabled: true), "\(route)")
    }
  }

  @Test func aTextApplesModelRefusedIsOfferedTheCloudAndReadsAsDeclined() {
    // The error as Foundation Models throws it, and its description, which is what the screen reads.
    typealias GenerationError = FoundationModels.LanguageModelSession.GenerationError
    let refusal = GenerationError.refusal(GenerationError.Refusal(transcriptEntries: []), GenerationError.Context(debugDescription: "The model refused."))
    #expect(String(describing: refusal as any Error).hasPrefix("refusal(FoundationModels.LanguageModelSession.GenerationError.Refusal("))
    let declined = "The on-device model declined to read this text. Try rewording it."
    #expect(CheckView.offersCloudRetry(refusal, route: .onDeviceOnly, enabled: true))
    #expect(CheckView.plainError(refusal, route: .onDeviceOnly) == declined)
    let described = Failure(description: "refusal(FoundationModels.LanguageModelSession.GenerationError.Refusal(record: x), FoundationModels.LanguageModelSession.GenerationError.Context(debugDescription: \"x\"))")
    #expect(CheckView.offersCloudRetry(described, route: .onDeviceOnly, enabled: true))
    #expect(CheckView.plainError(described, route: .onDeviceOnly) == declined)
    // A guardrail reads the same way.
    let guardrail = GenerationError.guardrailViolation(GenerationError.Context(debugDescription: "Detected content likely to be unsafe"))
    #expect(CheckView.plainError(guardrail, route: .onDeviceOnly) == declined)
    // The word alone is not Apple's refusal.
    #expect(!CheckView.offersCloudRetry(Failure(description: "the server sent a refusal(403)"), route: .onDeviceOnly, enabled: true))
    // Still never after a cloud check, and never with the switch off.
    #expect(!CheckView.offersCloudRetry(refusal, route: .cloudOnly, enabled: true))
    #expect(!CheckView.offersCloudRetry(refusal, route: .onDeviceOnly, enabled: false))
  }

  @Test func theRemoteConfigSwitchTurnsTheOfferOff() {
    #expect(!CheckView.offersCloudRetry(Failure(description: "decodingFailure"), route: .onDeviceOnly, enabled: false))
    #expect(CloudModelConfig.defaults[CloudModelConfig.cloudRetryKey] as? String == "true")
    for off in ["false", "off", "0", "no"] { #expect(!CloudModelConfig.enabled(off)) }
    // Unit tests never read Remote Config, so the in-app default applies.
    #expect(CloudModelConfig.cloudRetryEnabled)
  }

  @Test func theCloudOnlyRouteNeverFallsBackToThePhoneAndWaitsForSignIn() {
    #expect(SentenceChecker.Route.cloudOnly.waitsForSignIn)
    #expect(SentenceChecker.Route.cloudOnly.traceRoute == .cloudOnly)
    #expect(!SentenceChecker.Route.onDeviceOnly.waitsForSignIn)
  }

  @Test func theButtonIsTheOnlyWayToTheCloudOnlyRoute() throws {
    let ios = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let checker = try String(contentsOf: ios.appendingPathComponent("Carnet/AI/SentenceChecker.swift"), encoding: .utf8)
    // The cloud-only route is Gemini alone, with no HybridModel around it.
    #expect(checker.contains("case .cloudOnly:\n      Self.cloudModel\n"))
    let root = ios.appendingPathComponent("Carnet")
    var users: [String] = []
    let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)!
    for case let url as URL in files where url.pathExtension == "swift" {
      let text = try String(contentsOf: url, encoding: .utf8)
      if text.contains("check(route: .cloudOnly") { users.append(url.lastPathComponent) }
      #expect(!text.contains("SentenceChecker(route: .cloudOnly"), "\(url.lastPathComponent) builds a cloud-only check outside the button")
    }
    #expect(users == ["CheckView.swift"])
    let view = try String(contentsOf: root.appendingPathComponent("Views/CheckView.swift"), encoding: .utf8)
    // One call site, inside the button's action; and it goes through the sign-in wait like every check.
    #expect(view.components(separatedBy: "check(route: .cloudOnly").count == 2)
    #expect(view.contains("Task { await check(route: .cloudOnly, input: input) }"))
    #expect(view.contains("SentenceChecker(route: route, tools: .default).checkSignedIn(input)"))
    // The button exists only for the text the on-device model failed on, and that text is what it sends.
    #expect(view.contains("if let input = Self.cloudRetryInput(failed: cloudRetryText, editor: text) {\n                cloudRetry(input)"))
    #expect(view.contains("cloudRetryText = Self.offersCloudRetry(error, route: route, enabled: CloudModelConfig.cloudRetryEnabled) ? input : nil"))
  }

  @Test func theButtonSendsOnlyTheTextTheOnDeviceModelTried() {
    let failed = "Hier, j'ai allé au marché avec mes amis après le travail."
    // The editor still holds the text that failed (spaces around it don't count): that text is sent.
    #expect(CheckView.cloudRetryInput(failed: failed, editor: failed) == failed)
    #expect(CheckView.cloudRetryInput(failed: failed, editor: "  \(failed)\n") == failed)
    // The learner shortened or reworded it, as the failure message asks: no button, nothing to send.
    #expect(CheckView.cloudRetryInput(failed: failed, editor: "Hier, j'ai allé au marché.") == nil)
    #expect(CheckView.cloudRetryInput(failed: failed, editor: failed + " Il faisait beau.") == nil)
    #expect(CheckView.cloudRetryInput(failed: failed, editor: "") == nil)
    // No failure offered the button.
    #expect(CheckView.cloudRetryInput(failed: nil, editor: failed) == nil)
    #expect(CheckView.cloudRetryInput(failed: "", editor: "") == nil)
  }

  @Test func theBusyButtonSaysWhereTheCheckRuns() throws {
    // "Check it in the cloud instead" runs where Apple's model is ready: the title still says the cloud.
    #expect(CheckView.buttonTitle(checking: .cloudOnly, onDeviceReady: true) == "Checking in the cloud…")
    #expect(CheckView.buttonTitle(checking: .cloudFirst, onDeviceReady: false) == "Checking in the cloud…")
    #expect(CheckView.buttonTitle(checking: .onDeviceOnly, onDeviceReady: true) == "Checking on this iPhone…")
    // At rest, the title says what a tap does.
    #expect(CheckView.buttonTitle(checking: nil, onDeviceReady: true) == "Check")
    #expect(CheckView.buttonTitle(checking: nil, onDeviceReady: false) == "Check in the cloud")
    // The screen keeps the route of the check it started and titles the button from it.
    let ios = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let view = try String(contentsOf: ios.appendingPathComponent("Carnet/Views/CheckView.swift"), encoding: .utf8)
    #expect(view.contains("checkingRoute = route\n    phase = .checking"))
    #expect(view.contains("Self.buttonTitle(checking: phase == .checking ? checkingRoute : nil, onDeviceReady: onDeviceReady)"))
  }

  @Test func everyGeminiCallInACheckHasItsOwnTimeout() throws {
    // Like every other cloud job, the check sets its own timeout instead of the SDK's 180 s.
    #expect(SentenceChecker.cloudTimeout == 30)
    #expect(SentenceChecker.cloudRequestOptions == RequestOptions(timeout: 30))
    #expect(SentenceChecker.cloudRequestOptions != RequestOptions())
    // The check makes its one Gemini model in one place, with that timeout, and every cloud route uses it.
    let ios = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let checker = try String(contentsOf: ios.appendingPathComponent("Carnet/AI/SentenceChecker.swift"), encoding: .utf8)
    #expect(checker.components(separatedBy: ".geminiModel(").count == 2)
    #expect(checker.contains("static var cloudModel: GeminiModelProvider { .geminiModel(name: cloudModelName, requestOptions: cloudRequestOptions) }"))
    #expect(checker.contains("case .hybrid:\n      .hybridModel(primary: .systemModel(), secondary: Self.cloudModel)"))
    #expect(checker.contains("case .cloudFirst:\n      .hybridModel(primary: Self.cloudModel, secondary: .systemModel())"))
    #expect(checker.contains("case .cloudOnly:\n      Self.cloudModel\n"))
  }

  @Test func theCloudAnswerHasRoomForTheWholeText() {
    // Apple's model keeps the measured 800-token cap; Gemini's budget grows with the text.
    #expect(SentenceChecker.maxResponseTokens == 800)
    let short = "Je prends la bus pour aller au travail."
    let middle = String(repeating: "a", count: 3_000)
    let long = String(repeating: "Hier soir, je suis allé au cinéma avec mes amis du bureau. ", count: 200)
    #expect(SentenceChecker.cloudResponseTokens(for: short) == 2_048)
    #expect(SentenceChecker.cloudResponseTokens(for: middle) == 4_024)
    #expect(SentenceChecker.cloudResponseTokens(for: long) == 8_192)
    for text in [short, middle, long] {
      let onDevice = FoundationModels.GenerationOptions(sampling: .greedy, maximumResponseTokens: 800)
      let gemini = GenerationConfig(temperature: 0, maxOutputTokens: SentenceChecker.cloudResponseTokens(for: text))
      let options = { (route: SentenceChecker.Route) in SentenceChecker(route: route).options(retry: false, text: text).responseGenerationOptions }
      // The on-device route is exactly as measured; the cloud routes give Gemini its own budget.
      #expect(options(.onDeviceOnly) == onDevice.responseGenerationOptions)
      #expect(options(.cloudOnly) == gemini.responseGenerationOptions)
      #expect(options(.cloudFirst) == ResponseGenerationOptions.hybrid(gemini: gemini, foundationModels: onDevice))
      #expect(options(.hybrid) == ResponseGenerationOptions.hybrid(gemini: gemini, foundationModels: onDevice))
      #expect(options(.cloudOnly) != GenerationConfig(temperature: 0, maxOutputTokens: 800).responseGenerationOptions)
    }
    // The one retry samples on both halves, with the same budgets.
    let retry = SentenceChecker(route: .cloudOnly).options(retry: true, text: short).responseGenerationOptions
    #expect(retry == GenerationConfig(temperature: 0.4, maxOutputTokens: 2_048).responseGenerationOptions)
  }

  @Test func aCloudAnswerCutShortSaysWhy() {
    let empty = GenerateContentResponse(candidates: [])
    let tooLong = GenerateContentError.responseStoppedEarly(reason: .maxTokens, response: empty)
    let unsafe = GenerateContentError.responseStoppedEarly(reason: .safety, response: empty)
    let blocked = GenerateContentError.promptBlocked(response: GenerateContentResponse(candidates: [], promptFeedback: PromptFeedback(blockReason: .safety, safetyRatings: [])))
    #expect(CloudFailure.stop(tooLong) == .tooLong)
    #expect(CloudFailure.stop(unsafe) == .declined)
    #expect(CloudFailure.stop(GenerateContentError.responseStoppedEarly(reason: .prohibitedContent, response: empty)) == .declined)
    #expect(CloudFailure.stop(blocked) == .declined)
    // Other stops and other errors keep their existing messages.
    #expect(CloudFailure.stop(GenerateContentError.responseStoppedEarly(reason: .other, response: empty)) == nil)
    #expect(CloudFailure.stop(backendError(503)) == nil)
    #expect(CloudFailure.stop(URLError(.timedOut)) == nil)
    for route in [SentenceChecker.Route.cloudOnly, .cloudFirst] {
      #expect(CheckView.plainError(tooLong, route: route) == "The text is too long for one cloud check. Check a few sentences at a time.")
      #expect(CheckView.plainError(unsafe, route: route) == "The cloud model declined to check this text. Try rewording it.")
      #expect(CheckView.plainError(blocked, route: route) == "The cloud model declined to check this text. Try rewording it.")
      #expect(CheckView.plainError(backendError(503), route: route) == "The cloud model was busy. Try again in a minute.")
    }
  }
}

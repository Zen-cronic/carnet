import Foundation
import Testing
@testable import Carnet

/// After Apple's on-device model couldn't answer a text, the Write tab offers to check it in the cloud,
/// and sends nothing until the learner taps. These tests pin when the offer appears, that the tap uses
/// the cloud-only route (no quiet fallback to the phone), and that the Remote Config switch turns it off.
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
    #expect(checker.contains("case .cloudOnly:\n      .geminiModel(name: Self.cloudModelName)"))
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
}

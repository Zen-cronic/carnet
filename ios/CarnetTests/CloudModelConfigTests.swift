import FirebaseAILogic
import Foundation
import Testing
@testable import Carnet

/// Remote Config over every cloud model: the in-app defaults are today's behaviour, and every value is
/// parsed so a bad one falls back to the default instead of reaching a request.
@Suite("Cloud model config")
struct CloudModelConfigTests {
  @Test func defaultsAreTheAppsOwnBehaviour() {
    #expect(CloudModelConfig.plannerModel == "gemini-4-hydrogen")
    #expect(CloudModelConfig.sceneModel == "gemini-4-hydrogen")
    #expect(CloudModelConfig.checkCloudModel == "gemini-3.5-flash-lite")
    #expect(SentenceChecker.cloudModelName == "gemini-3.5-flash-lite")
    #expect(CloudModelConfig.reviewOrder == CallReviewer.defaultOrder)
    #expect(CloudModelConfig.reviewModel == CallReviewer.newest)
    #expect(CloudModelConfig.reviewPlan == CallReviewer.Plan(CallReviewer.defaultOrder))
    #expect(CloudModelConfig.hydrogenThinking == CloudModelConfig.defaultThinkingLevel)
    #expect(CloudModelConfig.tracesEnabled)
  }

  @Test func theDefaultsDictionaryHasEveryKeyWithTheDefaultValue() {
    let d = CloudModelConfig.defaults.mapValues { "\($0)" }
    #expect(d[CloudModelConfig.key] == "gemini-4-hydrogen")
    #expect(d[CloudModelConfig.sceneModelKey] == "gemini-4-hydrogen")
    #expect(d[CloudModelConfig.checkCloudModelKey] == "gemini-3.5-flash-lite")
    #expect(d[CloudModelConfig.reviewOrderKey] == CallReviewer.defaultOrder.rawValue)
    #expect(d[CloudModelConfig.reviewModelKey] == "gemini-4-hydrogen")
    #expect(d[CloudModelConfig.thinkingLevelKey] == CloudModelConfig.defaultThinkingLevel.rawValue)
    #expect(d[CloudModelConfig.tracesEnabledKey] == "true")
    #expect(d[AppCheckConfig.limitedUseKey] == "false")
    #expect(d[CloudModelConfig.cloudRetryKey] == "true")
    #expect(d[CloudModelConfig.fastModelKey] == "gemini-3.5-flash-lite")
    #expect(d[CloudModelConfig.ttsModelKey] == "gemini-3.8-flash-tts")
    #expect(d.count == 11)
  }

  @Test func theTemplateInTheRepoMatchesTheInAppDefaults() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let data = try Data(contentsOf: root.appendingPathComponent("remoteconfig.template.json"))
    let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    let parameters = try #require(json["parameters"] as? [String: [String: Any]])
    #expect(Set(parameters.keys) == Set(CloudModelConfig.defaults.keys))
    for (key, value) in CloudModelConfig.defaults {
      let published = (parameters[key]?["defaultValue"] as? [String: Any])?["value"] as? String
      #expect(published == "\(value)", "\(key) is published as \(published ?? "nil"), the app's default is \(value)")
    }
  }

  @Test func onlyAGeminiModelNameIsAccepted() {
    #expect(CloudModelConfig.validated("gemini-4-hydrogen", default: "x") == "gemini-4-hydrogen")
    #expect(CloudModelConfig.validated(" gemini-3.5-flash-lite\n", default: "x") == "gemini-3.5-flash-lite")
    #expect(CloudModelConfig.validated("", default: "gemini-3.5-flash-lite") == "gemini-3.5-flash-lite")
    #expect(CloudModelConfig.validated(nil, default: "gemini-3.5-flash-lite") == "gemini-3.5-flash-lite")
    #expect(CloudModelConfig.validated("gpt-5", default: "d") == "d")
    #expect(CloudModelConfig.validated("Gemini-4-Hydrogen", default: "d") == "d")
    #expect(CloudModelConfig.validated("gemini-4-hydrogen; drop", default: "d") == "d")
  }

  @Test func aModelNameMustFitItsJob() throws {
    // tts_model takes only a speech model, and the text keys never take one.
    #expect(CloudModelConfig.validated("gemini-3.8-flash-tts", default: "d", role: .speech) == "gemini-3.8-flash-tts")
    #expect(CloudModelConfig.validated(" gemini-2.5-flash-preview-tts ", default: "d", role: .speech) == "gemini-2.5-flash-preview-tts")
    #expect(CloudModelConfig.validated("gemini-3.5-flash-lite", default: "gemini-3.8-flash-tts", role: .speech) == "gemini-3.8-flash-tts")
    #expect(CloudModelConfig.validated("gemini-4-hydrogen", default: "d", role: .speech) == "d")
    #expect(CloudModelConfig.validated("gemini-3.8-flash-tts", default: "gemini-3.5-flash-lite") == "gemini-3.5-flash-lite")
    #expect(CloudModelConfig.validated("gemini-3.8-flash-tts", default: "d", role: .text) == "d")
    // Every in-app default fits its own job.
    #expect(CloudModelConfig.validated(CloudModelConfig.defaultTTSModel, default: "d", role: .speech) == CloudModelConfig.defaultTTSModel)
    for model in [CloudModelConfig.defaultModel, CloudModelConfig.defaultFastModel, CloudModelConfig.defaultSceneModel, CloudModelConfig.defaultCheckCloudModel, CloudModelConfig.defaultReviewModel] {
      #expect(CloudModelConfig.validated(model, default: "d") == model)
    }
    #expect(CloudModelConfig.ttsModel == "gemini-3.8-flash-tts")
    // The speech key is read as a speech model; every other model key as a text model.
    let config = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Carnet/Setup/CloudModelConfig.swift"), encoding: .utf8)
    #expect(config.contains("validated(remote(ttsModelKey), default: defaultTTSModel, role: .speech)"))
    #expect(config.components(separatedBy: "role: .speech)").count == 2)
  }

  @Test func theReviewOrderIsOneOfTheReviewersOwnOrders() {
    #expect(CloudModelConfig.reviewOrder("A") == .newestWithRetry)
    #expect(CloudModelConfig.reviewOrder(" b ") == .newestShortTimeout)
    #expect(CloudModelConfig.reviewOrder("C") == .fastFirst)
    #expect(CloudModelConfig.reviewOrder("") == CallReviewer.defaultOrder)
    #expect(CloudModelConfig.reviewOrder("D") == CallReviewer.defaultOrder)
    #expect(CloudModelConfig.reviewOrder(nil) == CallReviewer.defaultOrder)
  }

  @Test func theTracesSwitchIsOnUnlessTurnedOffExplicitly() {
    for on in [nil, "", "true", "TRUE", "1", "yes", "anything"] { #expect(CloudModelConfig.enabled(on)) }
    for off in ["false", "False", " off ", "0", "no"] { #expect(!CloudModelConfig.enabled(off)) }
  }

  @Test func thinkingLevelsParseAndMinimalIsRefused() {
    #expect(HydrogenThinking.parse("") == .modelDefault)
    #expect(HydrogenThinking.parse(nil) == .modelDefault)
    #expect(HydrogenThinking.parse("default") == .modelDefault)
    #expect(HydrogenThinking.parse("low") == .low)
    #expect(HydrogenThinking.parse(" MEDIUM ") == .medium)
    #expect(HydrogenThinking.parse("HIGH") == .high)
    #expect(HydrogenThinking.parse("MINIMAL") == nil)
    #expect(HydrogenThinking.parse("1024") == nil)
  }

  @Test func aThinkingLevelIsSentToHydrogenOnly() {
    #expect(HydrogenThinking.low.config(for: "gemini-4-hydrogen") == ThinkingConfig(thinkingLevel: .low))
    #expect(HydrogenThinking.medium.config(for: "gemini-4-hydrogen") == ThinkingConfig(thinkingLevel: .medium))
    #expect(HydrogenThinking.low.config(for: "gemini-3.5-flash-lite") == nil)
    #expect(HydrogenThinking.modelDefault.config(for: "gemini-4-hydrogen") == nil)
    #expect(CloudModelConfig.thinkingConfig(for: "gemini-3.8-flash-tts", level: .high) == nil)
  }

  @Test func theLaddersComeFromTheConfiguredModels() {
    #expect(ModelLadder.sceneWriter == ModelLadder(primary: "gemini-4-hydrogen", fallbacks: ["gemini-3.5-flash-lite"]))
    #expect(CloudModelConfig.sceneLadder(primary: "gemini-3.5-flash-lite").fallbacks.isEmpty)
    #expect(CloudModelConfig.sceneLadder(primary: "gemini-4-carbon") == ModelLadder(primary: "gemini-4-carbon", fallbacks: ["gemini-3.5-flash-lite"]))
    #expect(CloudModelConfig.plannerLadder().primary == "gemini-4-hydrogen")
    #expect(!CloudModelConfig.plannerLadder().retryAfterTimeout)
  }
}

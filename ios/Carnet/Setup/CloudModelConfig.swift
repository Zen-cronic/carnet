import FirebaseAILogic
import FirebaseRemoteConfig
import Foundation

/// Every cloud model name, the challenge review's order and `gemini-4-hydrogen`'s thinking level, from
/// Firebase Remote Config, so they can change without a new build (Firebase recommends Remote Config for
/// these model names). Remote Config is free on the Spark plan.
///
/// The in-app defaults are the app's own behaviour, so a missing template, a failed fetch or a value that
/// doesn't parse changes nothing. The published template is `remoteconfig.template.json` at the repo root.
enum CloudModelConfig {
  // Keys

  /// The weekly planner's first model.
  static let key = "hybrid_cloud_model"
  static let sceneModelKey = "scene_model"
  /// The everyday check's cloud model: Gemini's half of the check on iPhones without Apple Intelligence
  /// (and of the hybrid route), and the model "Check it in the cloud instead" asks.
  static let checkCloudModelKey = "check_cloud_model"
  /// The challenge review's order, `A`, `B` or `C` (`CallReviewer.Order`).
  static let reviewOrderKey = "review_order"
  /// The challenge review's newest model (C asks it for a second opinion; A and B ask it first).
  static let reviewModelKey = "review_model"
  /// The fast model: the challenge review's first model (order C) and the fallback of the weekly plan and
  /// the listening scenes.
  static let fastModelKey = "fast_model"
  /// The speech model that voices the listening scenes.
  static let ttsModelKey = "tts_model"
  /// `gemini-4-hydrogen`'s thinking level: "" (the model's default, HIGH), `LOW` or `MEDIUM`.
  static let thinkingLevelKey = "hydrogen_thinking_level"
  /// Off stops the Performance Monitoring traces around AI calls (`AITrace`); nothing else changes.
  static let tracesEnabledKey = "ai_traces_enabled"
  /// Off hides the "Check it in the cloud instead" button that a failed on-device check offers; the
  /// failure then reads as before. On (the default) only offers the button: nothing is sent without a tap.
  static let cloudRetryKey = "check_cloud_retry"

  // In-app defaults

  static let defaultModel = "gemini-4-hydrogen"
  static let defaultFastModel = "gemini-3.5-flash-lite"
  static let defaultTTSModel = "gemini-3.8-flash-tts"
  static let defaultSceneModel = "gemini-4-hydrogen"
  static let defaultCheckCloudModel = "gemini-3.5-flash-lite"
  static let defaultReviewModel = "gemini-4-hydrogen"
  /// The level the app uses when Remote Config has no value (eval/prereg/thinking-level-2026-11-21.md).
  static let defaultThinkingLevel: HydrogenThinking = .modelDefault

  static var defaults: [String: NSObject] {
    [
      key: defaultModel as NSObject,
      sceneModelKey: defaultSceneModel as NSObject,
      checkCloudModelKey: defaultCheckCloudModel as NSObject,
      reviewOrderKey: CallReviewer.defaultOrder.rawValue as NSObject,
      reviewModelKey: defaultReviewModel as NSObject,
      fastModelKey: defaultFastModel as NSObject,
      ttsModelKey: defaultTTSModel as NSObject,
      thinkingLevelKey: defaultThinkingLevel.rawValue as NSObject,
      tracesEnabledKey: "true" as NSObject,
      cloudRetryKey: "true" as NSObject,
      // App Check limited-use tokens (`AppCheckConfig`), off until the TestFlight smoke passes with it on.
      AppCheckConfig.limitedUseKey: (AppCheckConfig.defaultLimitedUse ? "true" : "false") as NSObject,
    ]
  }

  /// Sets the in-app defaults and fetches the published values in the background. Call once at launch.
  static func configure() {
    let rc = RemoteConfig.remoteConfig()
    rc.setDefaults(defaults)
    let settings = RemoteConfigSettings()
    settings.minimumFetchInterval = 3600
    rc.configSettings = settings
    rc.fetchAndActivate { status, error in
      if let error { print("[config] Remote Config fetch failed: \(error.localizedDescription)") }
      else { print("[config] Remote Config \(status.rawValue): \(summary)") }
    }
  }

  /// One line for the log: every value the app is using now.
  static var summary: String {
    "planner \(plannerModel), scenes \(sceneModel), check \(checkCloudModel), review \(reviewOrder.rawValue)/\(reviewModel), "
      + "fast \(fastModel), speech \(ttsModel), "
      + "hydrogen thinking \(hydrogenThinking.label), traces \(tracesEnabled ? "on" : "off"), "
      + "limited-use App Check tokens \(AppCheckConfig.limitedUse ? "on" : "off")"
  }

  /// The published string for `key`, or nil in unit tests (which never touch Firebase).
  private static func remote(_ key: String) -> String? {
    guard !RunContext.isTesting else { return nil }
    return RemoteConfig.remoteConfig().configValue(forKey: key).stringValue
  }

  // Typed values

  /// The model the planner asks first.
  static var plannerModel: String { validated(remote(key), default: defaultModel) }
  /// The model that writes the listening scenes first.
  static var sceneModel: String { validated(remote(sceneModelKey), default: defaultSceneModel) }
  /// The everyday check's cloud model, on every route that asks the cloud (`SentenceChecker.cloudModel`).
  static var checkCloudModel: String { validated(remote(checkCloudModelKey), default: defaultCheckCloudModel) }
  /// The review's order. `CallReviewer.configuredOrder` can read this in place of its constant.
  static var reviewOrder: CallReviewer.Order { reviewOrder(remote(reviewOrderKey)) }
  /// The review's newest model. Debug builds can name one with `-reviewModel gemini-3.5-flash-lite`, which
  /// keeps a smoke test off gemini-4-hydrogen's small daily quota (the plan then asks the fast model only).
  static var reviewModel: String {
    #if DEBUG
      if let forced = UserDefaults.standard.string(forKey: "reviewModel") { return validated(forced, default: defaultReviewModel) }
    #endif
    return validated(remote(reviewModelKey), default: defaultReviewModel)
  }
  /// The fast model (Remote Config `fast_model`): the review's first model in order C, and the model the
  /// plan and the scene writer fall back to.
  static var fastModel: String { validated(remote(fastModelKey), default: defaultFastModel) }
  /// The fallback of the plan and scene ladders: the fast model.
  static var fallbackModel: String { fastModel }
  /// The speech model (Remote Config `tts_model`).
  static var ttsModel: String { validated(remote(ttsModelKey), default: defaultTTSModel, role: .speech) }
  /// The review plan for the configured order (the same `CallReviewer.Plan` the reviewer runs).
  static var reviewPlan: CallReviewer.Plan { CallReviewer.Plan(reviewOrder) }
  /// `gemini-4-hydrogen`'s thinking level. Debug builds can name one with `-hydrogenThinking LOW`.
  static var hydrogenThinking: HydrogenThinking {
    #if DEBUG
      if let forced = UserDefaults.standard.string(forKey: "hydrogenThinking"), let level = HydrogenThinking.parse(forced) { return level }
    #endif
    return HydrogenThinking.parse(remote(thinkingLevelKey)) ?? defaultThinkingLevel
  }
  static var tracesEnabled: Bool { enabled(remote(tracesEnabledKey)) }
  /// Whether a failed on-device check offers to check the same text in the cloud.
  static var cloudRetryEnabled: Bool { enabled(remote(cloudRetryKey)) }

  // Parsing (pure, unit-tested)

  /// What a model name is for: text, for every key but one, or speech, for `tts_model`.
  enum ModelRole: Sendable {
    case text
    case speech
  }

  /// A Gemini model name that fits `role`, or the default for anything else: an empty value, a typo with
  /// spaces, a model from another family, or a model for the other job. A speech model has "-tts" in its
  /// name ("gemini-3.8-flash-tts"), so `tts_model` takes only such a name and the text keys never do.
  static func validated(_ value: String?, default fallback: String = defaultModel, role: ModelRole = .text) -> String {
    let v = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard v.range(of: #"^gemini-[a-z0-9.\-]{1,40}$"#, options: .regularExpression) != nil else { return fallback }
    guard v.contains("-tts") == (role == .speech) else { return fallback }
    return v
  }

  static func reviewOrder(_ value: String?) -> CallReviewer.Order {
    let v = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    return CallReviewer.Order(rawValue: v) ?? CallReviewer.defaultOrder
  }

  /// Anything but an explicit "false"/"off"/"0"/"no" keeps the traces on.
  static func enabled(_ value: String?) -> Bool {
    let v = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    return !["false", "off", "0", "no"].contains(v)
  }

  // Ladders

  /// The planner's ladder: the configured model with one retry after a fast server failure (not after a
  /// timeout, since the learner is waiting), then the fast model once.
  static func plannerLadder(primary: String = plannerModel) -> ModelLadder {
    var ladder = ModelLadder(primary: primary, fallbacks: primary == fallbackModel ? [] : [fallbackModel])
    ladder.retryAfterTimeout = false
    return ladder
  }

  /// The scene writer's ladder: the configured model, one retry when it is busy, then the fast model.
  static func sceneLadder(primary: String = sceneModel) -> ModelLadder {
    ModelLadder(primary: primary, fallbacks: primary == fallbackModel ? [] : [fallbackModel])
  }

  /// The thinking setting a cloud call adds for `model`: a level on `gemini-4-hydrogen` only.
  static func thinkingConfig(for model: String, level: HydrogenThinking = hydrogenThinking) -> ThinkingConfig? {
    level.config(for: model)
  }
}

/// A thinking level for `gemini-4-hydrogen`. Its default is HIGH; the model rejects `MINIMAL` and a token
/// budget (Firebase release notes, 2026-11-12), so those are never sent.
enum HydrogenThinking: String, CaseIterable, Sendable, Codable {
  /// Send no thinking setting: the model's own default (HIGH).
  case modelDefault = ""
  case low = "LOW"
  case medium = "MEDIUM"
  case high = "HIGH"

  static let model = "gemini-4-hydrogen"

  var label: String { self == .modelDefault ? "default" : rawValue }

  /// "", "default", "LOW", "low", " medium " → a level; anything else (MINIMAL, a typo) → nil.
  static func parse(_ value: String?) -> HydrogenThinking? {
    let v = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    if v.isEmpty || v == "DEFAULT" { return .modelDefault }
    return HydrogenThinking(rawValue: v)
  }

  var level: ThinkingConfig.ThinkingLevel? {
    switch self {
    case .modelDefault: nil
    case .low: .low
    case .medium: .medium
    case .high: .high
    }
  }

  /// A `ThinkingConfig` for hydrogen calls when a level is set; nil for every other model.
  func config(for model: String) -> ThinkingConfig? {
    guard model.hasPrefix(Self.model), let level else { return nil }
    return ThinkingConfig(thinkingLevel: level)
  }
}

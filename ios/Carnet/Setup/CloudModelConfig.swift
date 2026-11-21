import FirebaseRemoteConfig
import Foundation

/// The weekly planner's first cloud model, from Firebase Remote Config (`hybrid_cloud_model`), so the model
/// can be swapped without a new build. Remote Config is free on the Spark plan. Until a fetch succeeds, and
/// whenever the value is not a Gemini model name, the planner uses `defaultModel`.
enum CloudModelConfig {
  static let key = "hybrid_cloud_model"
  static let defaultModel = "gemini-4-hydrogen"
  static let fallbackModel = "gemini-3.5-flash-lite"

  /// Sets the in-app default and fetches the published value in the background. Call once at launch.
  static func configure() {
    let rc = RemoteConfig.remoteConfig()
    rc.setDefaults([key: defaultModel as NSObject])
    let settings = RemoteConfigSettings()
    settings.minimumFetchInterval = 3600
    rc.configSettings = settings
    rc.fetchAndActivate { status, error in
      if let error { print("[config] Remote Config fetch failed: \(error.localizedDescription)") }
      else { print("[config] Remote Config \(status.rawValue), \(key) = \(plannerModel)") }
    }
  }

  /// The model the planner asks first.
  static var plannerModel: String {
    guard !RunContext.isTesting else { return defaultModel }
    return validated(RemoteConfig.remoteConfig().configValue(forKey: key).stringValue)
  }

  /// A Gemini model name ("gemini-4-hydrogen"), or the default for anything else (an empty value, a typo
  /// with spaces, a model from another family).
  static func validated(_ value: String?) -> String {
    let v = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard v.range(of: #"^gemini-[a-z0-9.\-]{1,40}$"#, options: .regularExpression) != nil else { return defaultModel }
    return v
  }

  /// The planner's ladder: the configured model with one retry after a fast server failure (not after a
  /// timeout, since the learner is waiting), then the fast model once.
  static func plannerLadder(primary: String = plannerModel) -> ModelLadder {
    var ladder = ModelLadder(primary: primary, fallbacks: primary == fallbackModel ? [] : [fallbackModel])
    ladder.retryAfterTimeout = false
    return ladder
  }
}

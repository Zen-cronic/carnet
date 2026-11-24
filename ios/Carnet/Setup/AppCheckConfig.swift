import FirebaseAILogic
import FirebaseAppCheck
import FirebaseCore
import FirebaseRemoteConfig
import Foundation

/// How Carnet proves to Firebase that a request comes from the real app (Firebase App Check), and the one
/// place every `FirebaseAI` instance is made.
///
/// - Release builds (TestFlight, App Store) attest with Apple's App Attest. Their entitlements file sets
///   the App Attest environment to `production`, because App Check doesn't accept tokens from Apple's
///   sandbox environment. Carnet targets iOS 26, so every device it runs on has App Attest and no
///   DeviceCheck fallback is needed (Firebase's docs use DeviceCheck only below iOS 14).
/// - Debug builds use the debug provider with a registered debug token (`AppCheckDebugToken` in the
///   scheme's environment), which is how the Simulator and Xcode installs reach the models.
///
/// Once App Check is enforced for Firebase AI Logic in the console, a cloud call without a valid token is rejected.
enum AppCheckConfig {
  /// Installs the provider for this build type. Call before `FirebaseApp.configure()`.
  static func installProvider() {
    #if DEBUG
      AppCheck.setAppCheckProviderFactory(AppCheckDebugProviderFactory())
    #else
      AppCheck.setAppCheckProviderFactory(CarnetAppCheckProviderFactory())
    #endif
  }

  // Limited-use tokens (replay protection)

  /// Remote Config key: "true" makes AI requests carry a fresh limited-use App Check token each time
  /// instead of the cached session token. Firebase AI Logic's replay protection needs it, and the docs
  /// suggest a Remote Config parameter so it can be turned off without a new build.
  static let limitedUseKey = "appcheck_limited_use"
  /// Off until the TestFlight build has passed a smoke test with it on.
  static let defaultLimitedUse = false

  /// Debug builds can force it with `-appCheckLimitedUse YES` (or `NO`) to test it on the Simulator.
  static var limitedUse: Bool {
    guard !RunContext.isTesting else { return defaultLimitedUse }
    #if DEBUG
      if UserDefaults.standard.object(forKey: "appCheckLimitedUse") != nil {
        return UserDefaults.standard.bool(forKey: "appCheckLimitedUse")
      }
    #endif
    return switchedOn(RemoteConfig.remoteConfig().configValue(forKey: limitedUseKey).stringValue)
  }

  /// Only an explicit "true"/"on"/"1"/"yes" turns limited-use tokens on; anything else (missing, empty,
  /// a typo) keeps the cached session tokens, which is the safe state.
  static func switchedOn(_ value: String?) -> Bool {
    let v = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    return ["true", "on", "1", "yes"].contains(v)
  }

  /// The Firebase AI Logic instance (Gemini Developer API) every model call starts from. The SDK keeps
  /// one instance per setting, so asking again is cheap.
  static func ai(limitedUse: Bool = limitedUse) -> FirebaseAI {
    FirebaseAI.firebaseAI(backend: .googleAI(), useLimitedUseAppCheckTokens: limitedUse)
  }
}

/// Release builds: App Attest on every device (iOS 26 and later all support it).
final class CarnetAppCheckProviderFactory: NSObject, AppCheckProviderFactory {
  func createProvider(with app: FirebaseApp) -> AppCheckProvider? {
    AppAttestProvider(app: app)
  }
}

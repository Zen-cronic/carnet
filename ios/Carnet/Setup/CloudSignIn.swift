import FirebaseAILogic
import Foundation

/// Every cloud AI call waits for this install's anonymous Firebase account before it starts.
///
/// Firebase AI Logic adds the signed-in user's ID token to each request by itself (the SDK reads Firebase
/// Auth through the app's component container at request time), so nothing is passed in. What it can't
/// do is wait: on a fresh install the first cloud call can go out before the anonymous sign-in has
/// finished, and once authenticated-users mode is enforced in the console that call would be refused
/// with a 401. Waiting here closes that gap.
///
/// On-device calls never wait: the Why? sheet and "Explain this line" take `AppCheckConfig.ai()`, and
/// the everyday check waits only on its cloud routes: cloud-first (iPhones without Apple Intelligence)
/// and cloud-only ("Check it in the cloud instead").
enum CloudSignIn {
  typealias Waiter = @Sendable () async throws -> Void

  /// The app's account: `LedgerAccount.awaitSignedIn`.
  static let shared: Waiter = { try await LedgerAccount.shared.awaitSignedIn() }

  /// Waits for the account before a cloud-only call. Throws `CloudSignInError` (read as `.offline`)
  /// when there is no signal to sign in with.
  static func ready(_ waiter: Waiter = shared) async throws {
    try await waiter()
  }

  /// Before an everyday check, on the routes that ask the cloud first or only. The cloud-only route has
  /// no model to stand in, so a failed wait (no signal) throws `CloudSignInError`, which the screen reads
  /// as offline, and nothing is sent without the account. On the cloud-first route a failed wait is let
  /// go: the check still runs and the hybrid model's own path decides (Apple's model can stand in when
  /// the cloud can't be reached), exactly as before the wait existed.
  static func beforeCheck(_ route: SentenceChecker.Route, waiter: Waiter = shared) async throws {
    guard route.waitsForSignIn else { return }
    if route == .cloudOnly {
      try await ready(waiter)
    } else {
      _ = try? await waiter()
    }
  }
}

extension SentenceChecker.Route {
  /// Whether a check on this route asks the cloud first (cloud-first) or only (cloud-only). `.hybrid`
  /// asks Apple's on-device model first, so it doesn't wait (it is used only by the eval runner).
  var waitsForSignIn: Bool { self == .cloudFirst || self == .cloudOnly }
}

extension SentenceChecker {
  /// What the screens call: the check, after the account wait on the cloud routes (on the cloud-only
  /// route a failed wait ends the check before any request). On the on-device route this is `check(_:)`
  /// with nothing in front of it.
  func checkSignedIn(_ text: String, waiter: CloudSignIn.Waiter = CloudSignIn.shared) async throws -> Outcome {
    try await CloudSignIn.beforeCheck(route, waiter: waiter)
    return try await check(text)
  }
}

extension AppCheckConfig {
  /// The Firebase AI Logic instance for a cloud call: waits for the anonymous account first
  /// (`CloudSignIn`), so the request carries a Firebase Auth ID token. On-device calls use `ai()`.
  static func cloudAI(limitedUse: Bool = limitedUse, waiter: CloudSignIn.Waiter = CloudSignIn.shared) async throws -> FirebaseAI {
    try await CloudSignIn.ready(waiter)
    return ai(limitedUse: limitedUse)
  }
}

import FirebaseAILogic
import Foundation

/// How a failed cloud call should be handled.
enum CloudFailure: Equatable, Sendable {
  /// Server overload or a timeout (HTTP 500/502/503/504, "high demand", deadline exceeded): worth one retry.
  case transient(String)
  /// The model is not available to this project right now (quota, not found, a parameter it rejects)
  /// or answered in a shape we cannot use: skip to the next model.
  case modelUnavailable(String)
  /// No network: every model will fail the same way.
  case offline
  /// The request itself is refused (App Check, permission): another model will not help.
  case fatal(String)

  var label: String {
    switch self {
    case let .transient(l), let .modelUnavailable(l), let .fatal(l): l
    case .offline: "offline"
    }
  }

  static let firebaseErrorDomain = "com.google.firebase.firebaseai.BackendError"

  /// Reads the HTTP status and message out of Firebase AI Logic errors without depending on internal types.
  static func classify(_ error: any Error) -> CloudFailure {
    if let e = error as? GenerateContentError, case let .internalError(underlying) = e {
      return classify(underlying)
    }
    if error is SceneDraft.DecodeError { return .modelUnavailable("bad json") }
    // The call waited for the anonymous sign-in and there was no signal to finish it.
    if error is CloudSignInError { return .offline }
    // The SDK refreshes the account's ID token before each request; offline, that refresh fails first.
    if AccountGone.isNetwork(error) { return .offline }
    if let url = error as? URLError {
      switch url.code {
      case .timedOut: return .transient("timeout")
      case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .cannotFindHost, .cannotConnectToHost:
        return .offline
      default: return .transient("network \(url.code.rawValue)")
      }
    }
    let ns = error as NSError
    if ns.domain == NSURLErrorDomain {
      return classify(URLError(URLError.Code(rawValue: ns.code)))
    }
    let text = (String(describing: error) + " " + ns.localizedDescription).lowercased()
    let code = ns.domain == firebaseErrorDomain ? ns.code : httpCode(in: text)
    switch code {
    case 500, 502, 503, 504: return .transient("http \(code!)")
    // A 400 can be a parameter one model does not accept, so the next model is worth one call.
    case 400, 404, 429: return .modelUnavailable("http \(code!)")
    case 401, 403: return .fatal("http \(code!)")
    default: break
    }
    if text.contains("high demand") || text.contains("overloaded") || text.contains("unavailable")
      || text.contains("deadline") || text.contains("internal error") {
      return .transient("server busy")
    }
    if text.contains("resource_exhausted") || text.contains("quota") || text.contains("not found") {
      return .modelUnavailable("quota or missing")
    }
    return .fatal(String(String(describing: error).prefix(80)))
  }

  private static func httpCode(in text: String) -> Int? {
    guard let r = text.range(of: #"http (\d{3})"#, options: .regularExpression) else { return nil }
    return Int(text[r].dropFirst(5))
  }

  /// Why Gemini stopped before a complete answer, when the reason tells the learner what to do.
  enum Stop: Equatable, Sendable {
    /// The answer reached its output limit (finish reason `MAX_TOKENS`): the text is too long for one answer.
    case tooLong
    /// The prompt was blocked, or the answer was stopped as unsafe (`SAFETY`, `PROHIBITED_CONTENT`,
    /// `BLOCKLIST`, `SPII`): the model declined the text.
    case declined
  }

  /// Reads Firebase AI Logic's `GenerateContentError.responseStoppedEarly` and `.promptBlocked`. Nil for
  /// every other error, and for a stop the learner can't act on (`RECITATION`, `OTHER`).
  static func stop(_ error: any Error) -> Stop? {
    guard let e = error as? GenerateContentError else { return nil }
    switch e {
    case .promptBlocked:
      return .declined
    case let .responseStoppedEarly(reason, _):
      if reason == .maxTokens { return .tooLong }
      return [FinishReason.safety, .prohibitedContent, .blocklist, .spii].contains(reason) ? .declined : nil
    default:
      return nil
    }
  }
}

/// The models a cloud job may use, in order, and the retry rule.
struct ModelLadder: Sendable, Equatable {
  /// First choice: the newest model, which writes the best scenes but is sometimes overloaded.
  var primary: String
  /// Tried in order after the primary gives up.
  var fallbacks: [String]
  /// Extra tries on the primary after a transient failure.
  var primaryRetries: Int = 1
  var backoff: Duration = .seconds(4)
  /// Whether a timeout on the primary is retried. A job the learner waits on can turn this off, so a
  /// slow model costs one timeout before the fallback, not two.
  var retryAfterTimeout = true

  /// The listening scene writer: first model from Remote Config (`scene_model`), then the fast model.
  static var sceneWriter: ModelLadder { CloudModelConfig.sceneLadder() }

  /// Upper bound on calls this ladder can make.
  var maxCalls: Int { 1 + primaryRetries + fallbacks.count }
}

struct LadderError: Error, CustomStringConvertible {
  let failure: CloudFailure
  let attempts: [ModelAttempt]
  let underlying: String

  /// The ladder runs packs, challenge reviews and weekly plans, so the text names none of them; the
  /// screen that shows it says which job failed ("Couldn't make the pack").
  var description: String {
    switch failure {
    case .offline: "You're offline. This needs the internet. Saved packs, checks and notes still work offline."
    default: "No cloud model could finish this (\(attempts.map { "\($0.model): \($0.outcome)" }.joined(separator: "; ")))."
    }
  }
}

/// Runs one cloud job down the ladder: the primary, one retry after a transient failure, then each fallback once.
/// Every attempt is recorded so the screen and the manifest can say which model really produced the result.
enum ModelLadderRunner {
  static func run<T: Sendable>(
    _ ladder: ModelLadder,
    clock: any ClockSleeping = ContinuousClockSleeper(),
    attempt: (String) async throws -> T
  ) async throws -> (value: T, model: String, attempts: [ModelAttempt]) {
    var attempts: [ModelAttempt] = []
    var last: (CloudFailure, String)?
    let plan: [(model: String, isRetry: Bool)] =
      [(ladder.primary, false)] + Array(repeating: (ladder.primary, true), count: ladder.primaryRetries)
      + ladder.fallbacks.map { ($0, false) }
    var skipPrimary = false
    for step in plan {
      if step.model == ladder.primary, skipPrimary { continue }
      if step.isRetry {
        // Retry the primary only after a transient failure on it.
        guard case let .transient(label) = last?.0 else { continue }
        if !ladder.retryAfterTimeout, label == "timeout" { continue }
        try await clock.sleep(for: ladder.backoff)
      }
      let start = ContinuousClock.now
      do {
        let value = try await attempt(step.model)
        attempts.append(ModelAttempt(model: step.model, outcome: "ok", milliseconds: start.millisecondsSince))
        return (value, step.model, attempts)
      } catch {
        let failure = CloudFailure.classify(error)
        attempts.append(ModelAttempt(model: step.model, outcome: failure.label, milliseconds: start.millisecondsSince))
        last = (failure, String(describing: error))
        switch failure {
        case .offline, .fatal:
          throw LadderError(failure: failure, attempts: attempts, underlying: String(describing: error))
        case .modelUnavailable:
          if step.model == ladder.primary { skipPrimary = true }
        case .transient:
          break
        }
      }
    }
    throw LadderError(failure: last?.0 ?? .fatal("no attempt"), attempts: attempts, underlying: last?.1 ?? "")
  }
}

protocol ClockSleeping: Sendable {
  func sleep(for duration: Duration) async throws
}

struct ContinuousClockSleeper: ClockSleeping {
  func sleep(for duration: Duration) async throws { try await Task.sleep(for: duration) }
}

extension ContinuousClock.Instant {
  var millisecondsSince: Int {
    let d = ContinuousClock.now - self
    return Int(d.components.seconds * 1000 + d.components.attoseconds / 1_000_000_000_000_000)
  }
}

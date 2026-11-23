import FirebaseAuth
import Foundation

/// Anonymous sign-in, behind a protocol so the recovery path is tested with a fake.
@MainActor
protocol AnonymousAuthenticating: AnyObject {
  /// The account cached on this phone, if any. It can outlive the account on the server.
  var currentUID: String? { get }
  func signInAnonymously() async throws -> String
  /// Asks the server whether the cached account still exists; throws the server's error when it doesn't.
  func confirmCurrentUser() async throws
  func signOut() throws
}

/// A store that can report the server refusing the account.
@MainActor
protocol AccessDenying: AnyObject {
  var onDenied: (@MainActor () -> Void)? { get set }
}

extension FirestoreLedgerStore: AccessDenying {}

/// Errors that mean the cached anonymous account is gone, and errors that mean the server refused it.
enum AccountGone {
  static let authDomain = "FIRAuthErrorDomain"
  static let firestoreDomain = "FIRFirestoreErrorDomain"
  /// The account was deleted (Firebase clears anonymous accounts 30 days after they were made), its token
  /// can no longer be refreshed, or it was disabled.
  static let codes: Set<Int> = [
    AuthErrorCode.userNotFound.rawValue, AuthErrorCode.userTokenExpired.rawValue,
    AuthErrorCode.invalidUserToken.rawValue, AuthErrorCode.userDisabled.rawValue,
  ]
  static let networkCode = AuthErrorCode.networkError.rawValue

  static func matches(_ error: any Error) -> Bool {
    let ns = error as NSError
    return ns.domain == authDomain && codes.contains(ns.code)
  }

  static func isNetwork(_ error: any Error) -> Bool {
    let ns = error as NSError
    return ns.domain == authDomain && ns.code == networkCode
  }

  /// Firestore's permission-denied (7) or unauthenticated (16): with owner-only rules, the account behind
  /// the cached token is not one the server accepts any more.
  static func isPermissionDenied(_ error: any Error) -> Bool {
    let ns = error as NSError
    return ns.domain == firestoreDomain && (ns.code == 7 || ns.code == 16)
  }
}

/// The anonymous account behind the notebook. No name, email or phone number: just the id Firebase makes
/// for this install. Offline on the very first launch, the notebook waits in a file and moves into
/// Firestore once the account exists.
///
/// Firebase deletes anonymous accounts 30 days after they were made (auto clean-up is on). The phone still
/// has the old account cached, so at launch, and whenever Firestore refuses the account, the server is asked
/// whether it still exists. If it doesn't, the app signs out on this phone, starts an empty notebook and
/// signs in again, quietly: the learner never sees "permission denied".
@MainActor
final class LedgerAccount {
  static let shared = LedgerAccount(auth: FirebaseAnonymousAuth(), ledger: .shared)

  let auth: any AnonymousAuthenticating
  let ledger: MistakeLedger
  var makeCloudStore: @MainActor (String) -> any LedgerStore = { FirestoreLedgerStore(uid: $0) }
  var makeLocalStore: @MainActor () -> any LedgerStore = { LocalLedgerStore(file: LocalLedgerStore.defaultFile) }
  /// Wakes a sign-in or account check that failed for lack of signal: at the next path change, or on a
  /// backoff timer (5 s, 15 s, 45 s, then every 2 minutes), since the path can stay up while requests fail.
  let signInRetry = SignalRetry()
  let confirmRetry = SignalRetry()
  /// Runs the closure the next time the phone is online.
  var whenOnline: @MainActor (@escaping @MainActor () -> Void) -> Void {
    get { signInRetry.whenOnline }
    set {
      signInRetry.whenOnline = newValue
      confirmRetry.whenOnline = newValue
    }
  }
  /// The clock the retry timers sleep on. Replaced by a manual one in tests.
  var clock: any ClockSleeping {
    get { signInRetry.clock }
    set {
      signInRetry.clock = newValue
      confirmRetry.clock = newValue
    }
  }

  /// Times a deleted account was replaced in this launch.
  private(set) var recoveries = 0
  private var signingIn = false
  private var confirming = false
  /// Cloud AI calls waiting for the sign-in in flight (`awaitSignedIn`).
  private var signInWaiters: [UUID: CheckedContinuation<SignInEnd, Never>] = [:]
  /// The clock `awaitSignedIn` times out on. Replaced by a manual one in tests.
  var waitClock: any ClockSleeping = ContinuousClockSleeper()

  init(auth: any AnonymousAuthenticating, ledger: MistakeLedger) {
    self.auth = auth
    self.ledger = ledger
  }

  /// At launch: the cached account's notebook at once (from Firestore's cache, offline too), then a check
  /// that the account still exists. With no account yet, a file on the phone until sign-in works. The store
  /// is attached before this returns; the returned task is the check or the sign-in.
  @discardableResult
  func start() -> Task<Void, Never> {
    if let uid = auth.currentUID {
      attachCloud(uid)
      return Task { await confirm() }
    }
    ledger.attach(makeLocalStore())
    return Task { await signIn() }
  }

  private func attachCloud(_ uid: String) {
    let store = makeCloudStore(uid)
    (store as? any AccessDenying)?.onDenied = { [weak self] in
      Task { @MainActor in await self?.confirm() }
    }
    ledger.attach(store)
  }

  /// Asks the server whether the cached account still exists, and replaces it if it doesn't.
  func confirm() async {
    guard !confirming, !signingIn, let uid = auth.currentUID else { return }
    confirming = true
    defer { confirming = false }
    do {
      try await auth.confirmCurrentUser()
      confirmRetry.succeeded()
    } catch {
      if AccountGone.matches(error) {
        await recover(from: uid)
      } else {
        // Offline or a passing server error: keep the cached account and look again when online.
        print("[ledger] couldn't confirm the account: \(error.localizedDescription)")
        if AccountGone.isNetwork(error) { confirmRetry.afterFailure { [weak self] in Task { @MainActor in await self?.confirm() } } }
      }
    }
  }

  /// The cached account no longer exists: sign out on this phone, start an empty notebook and sign in again.
  func recover(from uid: String) async {
    print("[ledger] the cached anonymous account no longer exists; starting a new notebook")
    try? auth.signOut()
    recoveries += 1
    ledger.startFresh()
    ledger.attach(makeLocalStore())
    await signIn()
  }

  func signIn() async {
    await startSignIn()?.value
  }

  /// Starts an anonymous sign-in unless one is already running, and returns it. The flag is set before
  /// anything suspends, so two callers on the main actor can never start two sign-ins (two accounts).
  private func startSignIn() -> Task<Void, Never>? {
    guard !signingIn else { return nil }
    signingIn = true
    ledger.account = .signingIn
    return Task { @MainActor in await self.runSignIn() }
  }

  private func runSignIn() async {
    do {
      let uid = try await auth.signInAnonymously()
      signingIn = false
      signInRetry.succeeded()
      attachCloud(uid)
      endSignInWaits(.signedIn)
    } catch {
      signingIn = false
      let text = String(describing: error)
      print("[ledger] anonymous sign-in failed: \(text)")
      let disabled = ["ADMIN_ONLY_OPERATION", "17006", "OPERATION_NOT_ALLOWED", "CONFIGURATION_NOT_FOUND"].contains(where: text.contains)
      ledger.account = disabled ? .signInDisabled : .waitingForSignal
      let again: @MainActor () -> Void = { [weak self] in Task { @MainActor in await self?.signIn() } }
      // Sign-in turned off for the project: asking again on a timer won't change that, so only a path
      // change tries again. Otherwise the backoff timer runs too, as the path may never change.
      if disabled { signInRetry.whenPathComesUp(again) } else { signInRetry.afterFailure(again) }
      endSignInWaits(disabled ? .disabled : AccountGone.isNetwork(error) ? .offline : .failed)
    }
  }

  // Waiting for the account before a cloud AI call

  /// How long a cloud AI call waits for the anonymous sign-in. A sign-in normally takes about a second;
  /// one that can't finish in this time won't get a model answer either.
  static let cloudSignInTimeout: Duration = .seconds(10)

  /// How a sign-in attempt ended, for the calls waiting on it.
  enum SignInEnd: Equatable, Sendable {
    case signedIn
    /// No signal (Firebase Auth's network error).
    case offline
    /// Anonymous sign-in is turned off for the project.
    case disabled
    /// Any other refusal.
    case failed
    /// Still running when the wait ran out.
    case timedOut
  }

  /// What a cloud call goes ahead with.
  enum CloudAccount: Equatable, Sendable {
    /// Signed in: Firebase AI Logic attaches the account's ID token to the request.
    case signedIn
    /// Sign-in can't work right now for a reason waiting won't fix (turned off for the project, or
    /// refused). The call goes ahead without a token, as it did before this wait existed.
    case withoutAccount(SignInEnd)
  }

  /// Waits until this install has its anonymous account, so a cloud AI call carries a Firebase Auth ID
  /// token (Firebase AI Logic reads the signed-in user and adds the token to every request itself).
  ///
  /// - Signed in: returns at once.
  /// - A sign-in is running (first launch, or a new account after Firebase's 30-day clean-up): waits for
  ///   that one; no second sign-in starts.
  /// - None is running and the last one failed for lack of signal: starts one now.
  /// - Anonymous sign-in turned off in the console: doesn't ask again (only a network change does, as
  ///   before) and the call goes ahead without a token.
  ///
  /// Throws `CloudSignInError` when there is no signal or the sign-in doesn't finish within `timeout`;
  /// `CloudFailure.classify` reads it as `.offline`, so each job takes its existing offline path (the
  /// challenge waits in the queue, the plan says "No signal", packs keep what's on the phone).
  /// On-device calls never come here.
  @discardableResult
  func awaitSignedIn(timeout: Duration = LedgerAccount.cloudSignInTimeout) async throws -> CloudAccount {
    if auth.currentUID != nil { return .signedIn }
    if !signingIn {
      if ledger.account == .signInDisabled { return .withoutAccount(.disabled) }
      _ = startSignIn()
    }
    print("[ledger] a cloud AI call is waiting for the anonymous sign-in")
    let start = ContinuousClock.now
    let end = await waitForSignIn(timeout: timeout)
    print("[ledger] sign-in wait ended: \(end) after \(start.millisecondsSince) ms")
    switch end {
    case .signedIn: return .signedIn
    case .offline: throw CloudSignInError.offline
    case .timedOut: throw CloudSignInError.timedOut
    case .disabled, .failed: return .withoutAccount(end)
    }
  }

  /// Calls waiting right now (for tests).
  var signInWaitCount: Int { signInWaiters.count }

  private func waitForSignIn(timeout: Duration) async -> SignInEnd {
    let id = UUID()
    let clock = waitClock
    // Nothing else on the main actor runs before the continuation is stored, so neither the timer nor the
    // sign-in can end the wait before it starts.
    let timer = Task { @MainActor [weak self] in
      do { try await clock.sleep(for: timeout) } catch { return }
      self?.signInWaiters.removeValue(forKey: id)?.resume(returning: .timedOut)
    }
    defer { timer.cancel() }
    return await withCheckedContinuation { signInWaiters[id] = $0 }
  }

  private func endSignInWaits(_ end: SignInEnd) {
    let waiting = signInWaiters
    signInWaiters = [:]
    for continuation in waiting.values { continuation.resume(returning: end) }
  }
}

/// A cloud AI call that couldn't start because the anonymous account isn't there yet and signing in
/// can't reach Firebase. Read as `.offline` by `CloudFailure.classify`.
enum CloudSignInError: Error, Equatable, CustomStringConvertible {
  case offline
  case timedOut

  var description: String {
    switch self {
    case .offline: "Signing in needs the internet."
    case .timedOut: "Signing in didn't finish in time."
    }
  }
}

/// Firebase Authentication's anonymous provider.
@MainActor
final class FirebaseAnonymousAuth: AnonymousAuthenticating {
  var currentUID: String? { Auth.auth().currentUser?.uid }

  func signInAnonymously() async throws -> String {
    #if DEBUG
      // `-signInDelay 4` holds the first sign-in back, so a smoke test can start a cloud call while it runs.
      if let seconds = Double(UserDefaults.standard.string(forKey: "signInDelay") ?? ""), seconds > 0 {
        try? await Task.sleep(for: .seconds(seconds))
      }
    #endif
    return try await withCheckedThrowingContinuation { (c: CheckedContinuation<String, any Error>) in
      Auth.auth().signInAnonymously { result, error in
        if let uid = result?.user.uid {
          c.resume(returning: uid)
        } else {
          c.resume(throwing: error ?? NSError(domain: AccountGone.authDomain, code: -1))
        }
      }
    }
  }

  /// `reload()` asks the server for the account; a deleted one answers USER_NOT_FOUND, and an expired token
  /// that can't be refreshed answers with a token error.
  func confirmCurrentUser() async throws {
    guard let user = Auth.auth().currentUser else { return }
    try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, any Error>) in
      user.reload { error in
        if let error { c.resume(throwing: error) } else { c.resume() }
      }
    }
  }

  func signOut() throws {
    try Auth.auth().signOut()
  }
}

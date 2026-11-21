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
    guard !signingIn else { return }
    signingIn = true
    ledger.account = .signingIn
    do {
      let uid = try await auth.signInAnonymously()
      signingIn = false
      signInRetry.succeeded()
      attachCloud(uid)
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
    }
  }
}

/// Firebase Authentication's anonymous provider.
@MainActor
final class FirebaseAnonymousAuth: AnonymousAuthenticating {
  var currentUID: String? { Auth.auth().currentUser?.uid }

  func signInAnonymously() async throws -> String {
    try await withCheckedThrowingContinuation { (c: CheckedContinuation<String, any Error>) in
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

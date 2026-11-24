import Foundation
import Testing
@testable import Carnet

/// Cloud AI calls wait for the anonymous account (`LedgerAccount.awaitSignedIn`), so each request carries a
/// Firebase Auth ID token once authenticated-users mode is enforced. A fake Firebase Auth whose sign-in
/// finishes only when the test says so; manual clocks for the retry timer and the wait's timeout.
@Suite("Sign-in before cloud AI")
@MainActor
struct CloudSignInTests {
  /// Firebase Auth whose anonymous sign-in waits until `finish` or `fail` is called.
  final class SlowAuth: AnonymousAuthenticating {
    var currentUID: String?
    private(set) var signIns = 0
    private var pending: [CheckedContinuation<String, any Error>] = []

    init(cached: String? = nil) { currentUID = cached }

    var waiting: Bool { !pending.isEmpty }

    func signInAnonymously() async throws -> String {
      signIns += 1
      return try await withCheckedThrowingContinuation { pending.append($0) }
    }

    func finish(_ uid: String = "new-account") {
      currentUID = uid
      let ready = pending
      pending = []
      ready.forEach { $0.resume(returning: uid) }
    }

    func fail(_ error: any Error) {
      let ready = pending
      pending = []
      ready.forEach { $0.resume(throwing: error) }
    }

    func confirmCurrentUser() async throws {}
    func signOut() throws { currentUID = nil }
  }

  static let network = NSError(domain: AccountGone.authDomain, code: AccountGone.networkCode, userInfo: [NSLocalizedDescriptionKey: "Network error"])
  static let turnedOff = NSError(domain: AccountGone.authDomain, code: 17999, userInfo: [NSLocalizedDescriptionKey: "CONFIGURATION_NOT_FOUND"])

  private struct Setup {
    let account: LedgerAccount
    let ledger: MistakeLedger
    let retryClock: ManualClock
    let waitClock: ManualClock
    let goOnline: () -> Void
  }

  private func make(_ auth: any AnonymousAuthenticating) -> Setup {
    let ledger = MistakeLedger()
    let account = LedgerAccount(auth: auth, ledger: ledger)
    account.makeCloudStore = { LedgerAccountTests.FakeCloudStore(uid: $0) }
    account.makeLocalStore = { LocalLedgerStore() }
    var online: [@MainActor () -> Void] = []
    account.whenOnline = { online.append($0) }
    let retryClock = ManualClock()
    let waitClock = ManualClock()
    account.clock = retryClock
    account.waitClock = waitClock
    return Setup(account: account, ledger: ledger, retryClock: retryClock, waitClock: waitClock, goOnline: {
      let ready = online
      online = []
      ready.forEach { $0() }
    })
  }

  // The wait

  @Test func signedInReturnsAtOnce() async throws {
    let auth = SlowAuth(cached: "old-account")
    let s = make(auth)
    let got = try await s.account.awaitSignedIn()
    #expect(got == .signedIn)
    #expect(auth.signIns == 0)
    #expect(s.account.signInWaitCount == 0)
    // No timeout was even started.
    #expect(s.waitClock.requested.isEmpty)
  }

  @Test func callersDuringTheFirstSignInJoinItAndAllResume() async throws {
    let auth = SlowAuth()
    let s = make(auth)
    // First launch: the sign-in starts at once and is still running.
    let launch = s.account.start()
    await eventually { auth.waiting }
    #expect(s.ledger.account == .signingIn)

    // A challenge, a plan and a pack ask for the cloud at the same time.
    let account = s.account
    let calls = (0 ..< 3).map { _ in Task { @MainActor in try await account.awaitSignedIn() } }
    await eventually { account.signInWaitCount == 3 }
    #expect(account.signInWaitCount == 3)
    #expect(auth.signIns == 1)

    auth.finish()
    for call in calls { #expect(try await call.value == .signedIn) }
    await launch.value
    #expect(auth.signIns == 1)
    #expect(s.ledger.account == .signedIn)
    #expect(account.signInWaitCount == 0)
  }

  @Test func withNoSignInRunningTheFirstCloudCallStartsExactlyOne() async throws {
    let auth = SlowAuth()
    let s = make(auth)
    // The launch sign-in failed for lack of signal; the retry timer hasn't fired yet.
    let first = s.account.start()
    await eventually { auth.waiting }
    auth.fail(Self.network)
    await first.value
    #expect(s.ledger.account == .waitingForSignal)
    #expect(auth.signIns == 1)

    // Two cloud calls arrive together: one new sign-in, both wait for it.
    let account = s.account
    let a = Task { @MainActor in try await account.awaitSignedIn() }
    let b = Task { @MainActor in try await account.awaitSignedIn() }
    await eventually { account.signInWaitCount == 2 }
    #expect(auth.signIns == 2)
    auth.finish()
    #expect(try await a.value == .signedIn)
    #expect(try await b.value == .signedIn)
    #expect(auth.signIns == 2)
  }

  @Test func offlineTheWaitThrowsAnOfflineErrorAndTheRetryTimerStillRuns() async {
    let auth = SlowAuth()
    let s = make(auth)
    let account = s.account
    let call = Task { @MainActor in try await account.awaitSignedIn() }
    await eventually { auth.waiting && s.waitClock.requested.count == 1 }
    auth.fail(Self.network)
    do {
      _ = try await call.value
      Issue.record("expected the wait to throw")
    } catch {
      #expect(error as? CloudSignInError == .offline)
      // Every job reads it as "no signal", so each takes its existing offline path.
      #expect(CloudFailure.classify(error) == .offline)
    }
    // The timeout never had to fire: the network error ended the wait.
    #expect(s.waitClock.requested == [LedgerAccount.cloudSignInTimeout])
    // The account keeps trying on its own backoff timer, as before.
    #expect(s.ledger.account == .waitingForSignal)
    await eventually { s.retryClock.requested.count == 1 }
    #expect(s.retryClock.requested == [.seconds(5)])
  }

  @Test func aSignInThatHangsEndsTheWaitAtTheTimeout() async throws {
    let auth = SlowAuth()
    let s = make(auth)
    let account = s.account
    let call = Task { @MainActor in try await account.awaitSignedIn(timeout: .seconds(10)) }
    await eventually { s.waitClock.requested.count == 1 }
    #expect(s.waitClock.requested == [.seconds(10)])
    s.waitClock.advance()
    do {
      _ = try await call.value
      Issue.record("expected the wait to time out")
    } catch {
      #expect(error as? CloudSignInError == .timedOut)
      #expect(CloudFailure.classify(error) == .offline)
    }
    #expect(account.signInWaitCount == 0)
    // The sign-in itself carries on, and the next call finds the account.
    auth.finish()
    await eventually { s.ledger.account == .signedIn }
    #expect(try await account.awaitSignedIn() == .signedIn)
    #expect(auth.signIns == 1)
  }

  @Test func signInTurnedOffInTheConsoleNeitherBlocksNorAsksAgain() async throws {
    let auth = SlowAuth()
    let s = make(auth)
    let first = s.account.start()
    await eventually { auth.waiting }
    auth.fail(Self.turnedOff)
    await first.value
    #expect(s.ledger.account == .signInDisabled)
    // Only a path change tries again (no timer), as before.
    #expect(s.retryClock.requested.isEmpty)

    // A cloud call goes ahead without a token and doesn't start a sign-in that can't work.
    let got = try await s.account.awaitSignedIn()
    #expect(got == .withoutAccount(.disabled))
    #expect(auth.signIns == 1)
    #expect(s.waitClock.requested.isEmpty)

    // A network change still tries again, and a later call then finds the account.
    s.goOnline()
    await eventually { auth.waiting }
    #expect(auth.signIns == 2)
    auth.finish()
    await eventually { s.ledger.account == .signedIn }
    #expect(try await s.account.awaitSignedIn() == .signedIn)
  }

  @Test func aCallWaitingWhenSignInIsRefusedGoesAheadWithoutAToken() async throws {
    let auth = SlowAuth()
    let s = make(auth)
    let account = s.account
    let call = Task { @MainActor in try await account.awaitSignedIn() }
    await eventually { auth.waiting }
    auth.fail(Self.turnedOff)
    #expect(try await call.value == .withoutAccount(.disabled))
    let other = Task { @MainActor in try await account.awaitSignedIn() }
    #expect(try await other.value == .withoutAccount(.disabled))
    #expect(auth.signIns == 1)
  }

  @Test func aDeletedAccountsReplacementIsWaitedFor() async throws {
    // Firebase's 30-day clean-up deleted the cached account: the app signs out and signs in again.
    let auth = SlowAuth(cached: "old-account")
    let s = make(auth)
    let recovery = Task { @MainActor in await s.account.recover(from: "old-account") }
    await eventually { auth.waiting }
    let account = s.account
    let call = Task { @MainActor in try await account.awaitSignedIn() }
    await eventually { account.signInWaitCount == 1 }
    auth.finish("replacement")
    #expect(try await call.value == .signedIn)
    await recovery.value
    #expect(auth.signIns == 1)
    #expect(auth.currentUID == "replacement")
  }

  // On-device calls never wait

  @Test func theOnDeviceCheckNeverAwaitsTheWait() async throws {
    let count = Counter()
    let waiter: CloudSignIn.Waiter = { count.add() }
    try await CloudSignIn.beforeCheck(.onDeviceOnly, waiter: waiter)
    // The hybrid route asks Apple's model first, so it doesn't wait either.
    try await CloudSignIn.beforeCheck(.hybrid, waiter: waiter)
    #expect(count.value == 0)
    try await CloudSignIn.beforeCheck(.cloudFirst, waiter: waiter)
    #expect(count.value == 1)
    try await CloudSignIn.beforeCheck(.cloudOnly, waiter: waiter)
    #expect(count.value == 2)
    #expect(!SentenceChecker.Route.onDeviceOnly.waitsForSignIn)
    #expect(!SentenceChecker.Route.hybrid.waitsForSignIn)
    #expect(SentenceChecker.Route.cloudFirst.waitsForSignIn)
  }

  @Test func theCloudFirstCheckWaitsAndAFailedWaitLeavesTheCheckToRun() async throws {
    let count = Counter()
    try await CloudSignIn.beforeCheck(.cloudFirst) {
      count.add()
      throw CloudSignInError.offline
    }
    // No throw: the check then runs, and its hybrid model handles the missing signal as it always has.
    #expect(count.value == 1)
  }

  @Test func theCloudOnlyCheckStopsAtAFailedWaitAndSaysItNeedsTheInternet() async throws {
    // "Check it in the cloud instead" has no model to stand in: no signal to sign in with ends the check
    // before any request, as offline, instead of a request without the account and a generic error.
    for failure in [CloudSignInError.offline, .timedOut] {
      let count = Counter()
      do {
        try await CloudSignIn.beforeCheck(.cloudOnly) {
          count.add()
          throw failure
        }
        Issue.record("expected the wait to throw")
      } catch {
        #expect(error as? CloudSignInError == failure)
        #expect(CloudFailure.classify(error) == .offline)
        #expect(CheckView.plainError(error, route: .cloudOnly) == "The cloud check needs an internet connection.")
      }
      #expect(count.value == 1)
    }
    // The screens' check waits first and stops there when the wait throws.
    let text = try #require(try swiftFiles().first { $0.path == "Setup/CloudSignIn.swift" }).text
    #expect(text.contains("try await CloudSignIn.beforeCheck(route, waiter: waiter)\n    return try await check(text)"))
    #expect(text.contains("if route == .cloudOnly {\n      try await ready(waiter)"))
  }

  @Test func aCloudInstanceIsNeverMadeBeforeTheWaitPasses() async {
    do {
      _ = try await AppCheckConfig.cloudAI(limitedUse: false) { throw CloudSignInError.offline }
      Issue.record("expected cloudAI to throw")
    } catch {
      #expect(error as? CloudSignInError == .offline)
    }
  }

  final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    var value: Int { lock.withLock { n } }
    func add() { lock.withLock { n += 1 } }
  }

  // Offline paths stay the existing ones

  @Test nonisolated func aLadderStopsAtTheFirstSignInFailureAsOffline() async {
    let count = Counter()
    do {
      _ = try await ModelLadderRunner.run(ModelLadder(primary: "gemini-3.5-flash-lite", fallbacks: ["other"]), clock: AITraceTests.NoSleep()) { _ -> String in
        count.add()
        throw CloudSignInError.timedOut
      }
      Issue.record("expected the ladder to throw")
    } catch let error as LadderError {
      #expect(error.failure == .offline)
      #expect(error.attempts.map(\.outcome) == ["offline"])
      #expect(error.description.hasPrefix("You're offline."))
    } catch {
      Issue.record("unexpected \(error)")
    }
    #expect(count.value == 1)
  }

  @Test func anAuthTokenRefreshWithNoSignalIsOffline() {
    // The SDK refreshes the ID token before each request; offline, Firebase Auth's network error comes first.
    #expect(CloudFailure.classify(Self.network) == .offline)
    #expect(CloudFailure.classify(NSError(domain: AccountGone.authDomain, code: 17011)) != .offline)
  }

  // Every cloud call goes through the wait

  private var app: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Carnet") }

  private func swiftFiles() throws -> [(path: String, text: String)] {
    let e = try #require(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
    var out: [(String, String)] = []
    for case let url as URL in e where url.pathExtension == "swift" {
      out.append((String(url.path.dropFirst(app.path.count + 1)), try String(contentsOf: url, encoding: .utf8)))
    }
    #expect(out.count > 20)
    return out
  }

  @Test func everyCloudModelCallTakesItsInstanceFromCloudAI() throws {
    var cloud: [String] = []
    // `generativeModel(` is the cloud-only API; on-device and hybrid calls use `generativeModelSession(`.
    for (path, text) in try swiftFiles() where text.contains("generativeModel(") {
      cloud.append(path)
      #expect(text.contains("AppCheckConfig.cloudAI("), "\(path) calls a cloud model without waiting for sign-in")
      #expect(!text.contains("AppCheckConfig.ai()"), "\(path) makes a cloud instance without waiting for sign-in")
    }
    #expect(Set(cloud).isSuperset(of: ["Check/CallReviewer.swift", "Plan/WeeklyPlanner.swift", "Listening/PackCloud.swift"]))
    let config = try #require(try swiftFiles().first { $0.path == "Setup/CloudSignIn.swift" }).text
    #expect(config.contains("try await CloudSignIn.ready(waiter)\n    return ai(limitedUse: limitedUse)"))
  }

  @Test func theCheckScreensGoThroughTheWait() throws {
    let files = try swiftFiles()
    // The only file that can put Gemini in a check session is the checker itself.
    let gemini = files.filter { $0.text.contains(".geminiModel(") }.map(\.path)
    #expect(gemini == ["AI/SentenceChecker.swift"])
    var callers: [String] = []
    for (path, text) in files where text.contains("SentenceChecker(route:") && !path.hasPrefix("Eval/") {
      callers.append(path)
      // No screen calls the bare check: the cloud-first route would skip the wait.
      #expect(text.firstMatch(of: /SentenceChecker\([^\n]*\)\.check\(/) == nil, "\(path) checks without the sign-in wait")
      #expect(!text.contains("checker.check("), "\(path) checks without the sign-in wait")
      #expect(text.contains(".checkSignedIn("), "\(path) checks without the sign-in wait")
    }
    #expect(Set(callers).isSuperset(of: ["Views/CheckView.swift", "Views/SpeakView.swift", "FirstRun/TryItView.swift"]))
  }

  @Test func onDeviceOnlyFeaturesNeverWait() throws {
    for path in ["Check/WhyExplainer.swift", "Listening/LineExplainer.swift"] {
      let text = try #require(try swiftFiles().first { $0.path == path }).text
      #expect(text.contains("AppCheckConfig.ai()"))
      #expect(text.contains("model: .systemModel()"))
      #expect(!text.contains("cloudAI("), "\(path) waits for sign-in")
      #expect(!text.contains("awaitSignedIn"), "\(path) waits for sign-in")
      #expect(!text.contains(".geminiModel("), "\(path) reaches the cloud")
    }
    // The checker itself is unchanged: it never waits; only its screens do, and only on the cloud-first route.
    let checker = try #require(try swiftFiles().first { $0.path == "AI/SentenceChecker.swift" }).text
    #expect(checker.contains("let ai = AppCheckConfig.ai()"))
    #expect(!checker.contains("awaitSignedIn") && !checker.contains("cloudAI("))
  }
}

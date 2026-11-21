import Foundation
import Testing
@testable import Carnet

/// The anonymous account behind the notebook, with a fake Firebase Auth: a cached account Firebase has
/// deleted (anonymous accounts are cleared 30 days after they were made) is replaced quietly with a new one
/// and an empty notebook, and the learner never sees "permission denied".
@Suite("Anonymous account")
@MainActor
struct LedgerAccountTests {
  /// Firebase Auth as the phone sees it: a cached account, and a server that may have deleted it.
  final class FakeAuth: AnonymousAuthenticating {
    var currentUID: String?
    var serverAccounts: Set<String>
    var confirmError: (any Error)?
    var signInError: (any Error)?
    var nextUID = "new-account"
    private(set) var signOuts = 0
    private(set) var signIns = 0

    init(cached: String?, server: Set<String>) {
      currentUID = cached
      serverAccounts = server
    }

    func signInAnonymously() async throws -> String {
      signIns += 1
      if let signInError { throw signInError }
      serverAccounts.insert(nextUID)
      currentUID = nextUID
      return nextUID
    }

    func confirmCurrentUser() async throws {
      if let confirmError { throw confirmError }
      guard let uid = currentUID else { return }
      // What Firebase answers for an account its clean-up deleted.
      if !serverAccounts.contains(uid) { throw NSError(domain: AccountGone.authDomain, code: 17011, userInfo: [NSLocalizedDescriptionKey: "There is no user record corresponding to this identifier."]) }
    }

    func signOut() throws {
      signOuts += 1
      currentUID = nil
    }
  }

  /// The notebook of one account in the cloud (a fake Firestore store that can refuse the account).
  final class FakeCloudStore: LedgerStore, AccessDenying {
    let uid: String
    var mistakes: [String: LedgerEntry]
    var onDenied: (@MainActor () -> Void)?
    private var onMistakes: (([LedgerEntry], Bool) -> Void)?
    let place = LedgerPlace.firestore

    init(uid: String, mistakes: [LedgerEntry] = []) {
      self.uid = uid
      self.mistakes = Dictionary(uniqueKeysWithValues: mistakes.map { ($0.id, $0) })
    }

    func start(onMistakes: @escaping ([LedgerEntry], Bool) -> Void, onChallenges: @escaping ([StoredChallenge]) -> Void) {
      self.onMistakes = onMistakes
      onMistakes(Array(mistakes.values), false)
      onChallenges([])
    }

    func stop() { onMistakes = nil }
    func put(_ entry: LedgerEntry) { mistakes[entry.id] = entry; onMistakes?(Array(mistakes.values), false) }
    func put(_ challenge: StoredChallenge) {}
    func startPlans(_ onPlans: @escaping ([WeeklyPlan]) -> Void) { onPlans([]) }
    func put(_ plan: WeeklyPlan) {}
  }

  private let now = Date(timeIntervalSince1970: 1_795_000_000)
  private var oldNotes: [LedgerEntry] { LedgerSeed.entries(now: now) }

  /// An account controller over a fake auth, with stores made per account and an online hook the test fires.
  private func make(_ auth: FakeAuth, cloud: [String: [LedgerEntry]] = [:]) -> (LedgerAccount, MistakeLedger, () -> [String], () -> Void) {
    let ledger = MistakeLedger()
    let account = LedgerAccount(auth: auth, ledger: ledger)
    var made: [String] = []
    var online: [@MainActor () -> Void] = []
    account.makeCloudStore = { uid in
      made.append(uid)
      return FakeCloudStore(uid: uid, mistakes: cloud[uid] ?? [])
    }
    account.makeLocalStore = { LocalLedgerStore() }
    account.whenOnline = { online.append($0) }
    return (account, ledger, { made }, {
      let ready = online
      online = []
      ready.forEach { $0() }
    })
  }

  @Test func anAccountThatStillExistsKeepsItsNotebook() async {
    let auth = FakeAuth(cached: "old-account", server: ["old-account"])
    let (account, ledger, made, _) = make(auth, cloud: ["old-account": oldNotes])
    await account.start().value
    #expect(made() == ["old-account"])
    #expect(ledger.entries.count == oldNotes.count)
    #expect(ledger.account == .signedIn)
    #expect(auth.signOuts == 0)
    #expect(account.recoveries == 0)
  }

  @Test func aDeletedAccountIsReplacedWithAnEmptyNotebook() async {
    let auth = FakeAuth(cached: "old-account", server: [])
    let (account, ledger, made, _) = make(auth, cloud: ["old-account": oldNotes])
    await account.start().value
    #expect(auth.signOuts == 1)
    #expect(auth.signIns == 1)
    #expect(made() == ["old-account", "new-account"])
    #expect(ledger.entries.isEmpty)
    #expect(ledger.place == .firestore)
    #expect(ledger.account == .signedIn)
    #expect(account.recoveries == 1)
    // The new notebook takes new notes as usual.
    ledger.put(oldNotes[0])
    #expect(ledger.entries.count == 1)
  }

  @Test func anExpiredTokenCountsAsADeletedAccount() async {
    let auth = FakeAuth(cached: "old-account", server: ["old-account"])
    auth.confirmError = NSError(domain: AccountGone.authDomain, code: 17021)
    let (account, ledger, _, _) = make(auth, cloud: ["old-account": oldNotes])
    await account.start().value
    #expect(account.recoveries == 1)
    #expect(ledger.entries.isEmpty)
  }

  @Test func offlineTheCachedAccountIsKeptAndCheckedLater() async {
    let auth = FakeAuth(cached: "old-account", server: [])
    auth.confirmError = NSError(domain: AccountGone.authDomain, code: AccountGone.networkCode)
    let (account, ledger, made, goOnline) = make(auth, cloud: ["old-account": oldNotes])
    await account.start().value
    // No signal: the cached notebook opens from the cache and nothing is signed out.
    #expect(auth.signOuts == 0)
    #expect(ledger.entries.count == oldNotes.count)
    // Back online, the server says the account is gone.
    auth.confirmError = nil
    goOnline()
    for _ in 0 ..< 20 where account.recoveries == 0 { await Task.yield() }
    for _ in 0 ..< 20 where made().count < 2 { await Task.yield() }
    #expect(account.recoveries == 1)
    #expect(made() == ["old-account", "new-account"])
    #expect(ledger.entries.isEmpty)
  }

  @Test func aRefusedSnapshotStartsTheCheck() async {
    let auth = FakeAuth(cached: "old-account", server: ["old-account"])
    let ledger = MistakeLedger()
    let account = LedgerAccount(auth: auth, ledger: ledger)
    var stores: [FakeCloudStore] = []
    account.makeCloudStore = { uid in
      let s = FakeCloudStore(uid: uid, mistakes: uid == "old-account" ? self.oldNotes : [])
      stores.append(s)
      return s
    }
    account.makeLocalStore = { LocalLedgerStore() }
    account.whenOnline = { _ in }
    await account.start().value
    #expect(account.recoveries == 0)
    // Firebase's clean-up deletes the account; Firestore then refuses its listener.
    auth.serverAccounts = []
    stores[0].onDenied?()
    for _ in 0 ..< 40 where stores.count < 2 { await Task.yield() }
    #expect(account.recoveries == 1)
    #expect(stores.map(\.uid) == ["old-account", "new-account"])
    #expect(ledger.entries.isEmpty)
    #expect(ledger.account == .signedIn)
  }

  @Test func withNoSignalAfterTheDeleteTheNotebookWaitsOnThePhone() async {
    let auth = FakeAuth(cached: "old-account", server: [])
    auth.signInError = NSError(domain: AccountGone.authDomain, code: AccountGone.networkCode)
    let (account, ledger, made, goOnline) = make(auth, cloud: ["old-account": oldNotes])
    await account.start().value
    #expect(account.recoveries == 1)
    #expect(ledger.place == .device)
    #expect(ledger.account == .waitingForSignal)
    #expect(ledger.entries.isEmpty)
    // A mistake noted now waits in the file and moves into the new account's notebook.
    ledger.put(oldNotes[0])
    auth.signInError = nil
    goOnline()
    for _ in 0 ..< 40 where made().count < 2 { await Task.yield() }
    #expect(made() == ["old-account", "new-account"])
    #expect(ledger.place == .firestore)
    #expect(ledger.entries.keys.sorted() == [oldNotes[0].id])
  }

  @Test func aSignInThatFailsWhileThePathStaysUpIsRetriedOnATimer() async {
    let auth = FakeAuth(cached: nil, server: [])
    auth.signInError = NSError(domain: AccountGone.authDomain, code: AccountGone.networkCode)
    let (account, ledger, made, _) = make(auth)
    let clock = ManualClock()
    account.clock = clock
    await account.start().value
    #expect(ledger.account == .waitingForSignal)
    await eventually { clock.requested.count == 1 }
    #expect(clock.requested == [.seconds(5)])
    // No path update ever comes; the timer tries again, later each time.
    clock.advance()
    await eventually { clock.requested.count == 2 }
    #expect(clock.requested == [.seconds(5), .seconds(15)])
    #expect(auth.signIns == 2)
    auth.signInError = nil
    clock.advance()
    await eventually { ledger.place == .firestore }
    #expect(auth.signIns == 3)
    #expect(made() == ["new-account"])
    #expect(ledger.account == .signedIn)
  }

  @Test func theFooterNeverSaysPermissionDenied() {
    for place in [LedgerPlace.firestore, .device] {
      for account in [MistakeLedger.Account.starting, .signingIn, .signedIn, .waitingForSignal, .signInDisabled] {
        for pending in [false, true] {
          let text = SyncFooter.statusText(place: place, pending: pending, account: account).lowercased()
          #expect(!text.contains("permission"))
          #expect(!text.contains("denied"))
          #expect(!text.contains("error"))
        }
      }
    }
  }

  @Test func onlyAccountErrorsCountAsGone() {
    #expect(AccountGone.matches(NSError(domain: "FIRAuthErrorDomain", code: 17011)))
    #expect(AccountGone.matches(NSError(domain: "FIRAuthErrorDomain", code: 17017)))
    #expect(!AccountGone.matches(NSError(domain: "FIRAuthErrorDomain", code: 17020)))
    #expect(!AccountGone.matches(NSError(domain: NSURLErrorDomain, code: 17011)))
    #expect(AccountGone.isPermissionDenied(NSError(domain: "FIRFirestoreErrorDomain", code: 7)))
    #expect(!AccountGone.isPermissionDenied(NSError(domain: "FIRFirestoreErrorDomain", code: 14)))
  }
}

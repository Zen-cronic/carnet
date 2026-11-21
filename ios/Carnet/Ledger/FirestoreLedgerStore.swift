import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Foundation

/// The notebook in Cloud Firestore, under `users/{uid}` of the anonymous account. Firestore's local cache
/// (on by default on iOS, set explicitly in `LedgerFirebase.configure`) takes every write at once and
/// sends it when there is a signal; the listeners read from the cache first, so the notebook works offline.
@MainActor
final class FirestoreLedgerStore: LedgerStore {
  let uid: String
  private let db: Firestore
  private var listeners: [ListenerRegistration] = []

  let place = LedgerPlace.firestore

  init(uid: String, db: Firestore = Firestore.firestore()) {
    self.uid = uid
    self.db = db
  }

  private var mistakes: CollectionReference { db.collection("users").document(uid).collection("mistakes") }
  private var challenges: CollectionReference { db.collection("users").document(uid).collection("challenges") }
  private var plans: CollectionReference { db.collection("users").document(uid).collection("plans") }
  /// Called when the server refuses the account (a deleted anonymous account, for one), so the owner can
  /// check it and sign in again. The learner never sees the error.
  var onDenied: (@MainActor () -> Void)?

  func start(onMistakes: @escaping ([LedgerEntry], Bool) -> Void, onChallenges: @escaping ([StoredChallenge]) -> Void) {
    stop()
    listeners.append(mistakes.addSnapshotListener(includeMetadataChanges: true) { [weak self] snapshot, error in
      if let error { self?.failed("mistakes", error) }
      guard let snapshot else { return }
      let entries = snapshot.documents.compactMap { LedgerCoding.entry(id: $0.documentID, Self.dates($0.data())) }
      onMistakes(entries, snapshot.metadata.hasPendingWrites)
    })
    listeners.append(challenges.addSnapshotListener { [weak self] snapshot, error in
      if let error { self?.failed("challenges", error) }
      guard let snapshot else { return }
      onChallenges(snapshot.documents.compactMap { LedgerCoding.challenge(id: $0.documentID, Self.dates($0.data())) })
    })
  }

  func startPlans(_ onPlans: @escaping ([WeeklyPlan]) -> Void) {
    listeners.append(plans.addSnapshotListener { [weak self] snapshot, error in
      if let error { self?.failed("plans", error) }
      guard let snapshot else { return }
      onPlans(snapshot.documents.compactMap { PlanCoding.plan(id: $0.documentID, Self.dates($0.data())) })
    })
  }

  func stop() {
    listeners.forEach { $0.remove() }
    listeners = []
  }

  private func failed(_ what: String, _ error: Error) {
    print("[ledger] \(what) listener: \(error.localizedDescription)")
    if AccountGone.isPermissionDenied(error) { onDenied?() }
  }

  func put(_ plan: WeeklyPlan) {
    guard let fields = PlanCoding.fields(plan) else { return }
    plans.document(plan.weekId).setData(fields) { error in
      if let error { print("[ledger] plan \(plan.weekId) not saved: \(error.localizedDescription)") }
    }
  }

  func put(_ entry: LedgerEntry) {
    // Not awaited: offline, the completion runs only once the server has the write.
    mistakes.document(entry.id).setData(LedgerCoding.fields(entry)) { error in
      if let error { print("[ledger] mistake \(entry.id) not saved: \(error.localizedDescription)") }
    }
  }

  func put(_ challenge: StoredChallenge) {
    challenges.document(challenge.id).setData(LedgerCoding.fields(challenge)) { error in
      if let error { print("[ledger] challenge \(challenge.id) not saved: \(error.localizedDescription)") }
    }
  }

  /// Firestore hands back Timestamps; the notebook's mapping reads Dates.
  nonisolated static func dates(_ data: [String: Any]) -> [String: Any] {
    data.mapValues { value in
      if let t = value as? Timestamp { return t.dateValue() }
      if let list = value as? [Any] { return list.map { ($0 as? Timestamp)?.dateValue() ?? $0 } }
      return value
    }
  }
}

/// Firebase setup for the notebook: Firestore's local cache and, in Debug builds, the local emulators.
enum LedgerFirebase {
  /// Debug builds only: `-ledgerEmulator` talks to the Auth and Firestore emulators on this Mac.
  static var usesEmulator: Bool {
    #if DEBUG
      ProcessInfo.processInfo.arguments.contains("-ledgerEmulator")
    #else
      false
    #endif
  }

  /// Call once, after `FirebaseApp.configure()` and before anything touches Firestore.
  static func configure() {
    let settings = Firestore.firestore().settings
    // Everything is written to the cache on the phone first and synced when online.
    settings.cacheSettings = PersistentCacheSettings()
    if usesEmulator {
      settings.host = "127.0.0.1:8080"
      settings.isSSLEnabled = false
      Auth.auth().useEmulator(withHost: "127.0.0.1", port: 9099)
    }
    Firestore.firestore().settings = settings
    #if DEBUG
      // `-firestoreOffline` cuts Firestore off the network, so the notebook and the plan open from the
      // cache on the phone exactly as they do in airplane mode.
      if ProcessInfo.processInfo.arguments.contains("-firestoreOffline") { Firestore.firestore().disableNetwork() }
    #endif
  }
}

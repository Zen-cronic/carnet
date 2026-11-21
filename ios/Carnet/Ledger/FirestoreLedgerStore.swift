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

  func start(onMistakes: @escaping ([LedgerEntry], Bool) -> Void, onChallenges: @escaping ([StoredChallenge]) -> Void) {
    stop()
    listeners.append(mistakes.addSnapshotListener(includeMetadataChanges: true) { snapshot, error in
      if let error { print("[ledger] mistakes listener: \(error.localizedDescription)") }
      guard let snapshot else { return }
      let entries = snapshot.documents.compactMap { LedgerCoding.entry(id: $0.documentID, Self.dates($0.data())) }
      onMistakes(entries, snapshot.metadata.hasPendingWrites)
    })
    listeners.append(challenges.addSnapshotListener { snapshot, error in
      if let error { print("[ledger] challenges listener: \(error.localizedDescription)") }
      guard let snapshot else { return }
      onChallenges(snapshot.documents.compactMap { LedgerCoding.challenge(id: $0.documentID, Self.dates($0.data())) })
    })
  }

  func stop() {
    listeners.forEach { $0.remove() }
    listeners = []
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
  }
}

/// The anonymous account behind the notebook. No name, email or phone number: just the id Firebase
/// makes for this install. Offline on the very first launch, the notebook waits in a file and moves into
/// Firestore once the account exists.
@MainActor
enum LedgerAccount {
  private static var signingIn = false

  static func start(_ ledger: MistakeLedger) {
    if let user = Auth.auth().currentUser {
      ledger.attach(FirestoreLedgerStore(uid: user.uid))
      return
    }
    ledger.attach(LocalLedgerStore(file: LocalLedgerStore.defaultFile))
    signIn(ledger)
  }

  private static func signIn(_ ledger: MistakeLedger) {
    guard !signingIn else { return }
    signingIn = true
    ledger.account = .signingIn
    Auth.auth().signInAnonymously { result, error in
      Task { @MainActor in
        signingIn = false
        if let uid = result?.user.uid {
          ledger.attach(FirestoreLedgerStore(uid: uid))
          return
        }
        let text = error.map { String(describing: $0) } ?? "no user"
        print("[ledger] anonymous sign-in failed: \(text)")
        ledger.account = ["ADMIN_ONLY_OPERATION", "17006", "OPERATION_NOT_ALLOWED", "CONFIGURATION_NOT_FOUND"].contains(where: text.contains)
          ? .signInDisabled : .waitingForSignal
        // Try again the next time the phone is online.
        Connectivity.shared.whenOnline { signIn(ledger) }
      }
    }
  }
}

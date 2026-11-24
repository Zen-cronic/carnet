import CryptoKit
import FirebaseAuth
import Foundation
import Observation

/// What the checks on this iPhone have shown so far: how many ran, where they ran, and every time the
/// dictionary confirmed, corrected or turned down what the model said. Counted in code from what the
/// check screen showed (`CheckPresentation`), never by a model.
struct RecordCounts: Codable, Equatable, Sendable {
  /// Checks counted (a re-check of the same sentence within 30 minutes is not counted again).
  var checks = 0
  /// Checks Apple's on-device model answered.
  var onDevice = 0
  /// Checks Gemini answered in the cloud (iPhones without Apple Intelligence, and texts sent with
  /// "Check it in the cloud instead").
  var inCloud = 0
  /// Checks with nothing flagged.
  var nothingFlagged = 0
  /// Grammar facts the model stated and the dictionary confirmed (an ink tick on a card).
  var confirmed = 0
  /// Facts the app looked up for a change the model didn't explain.
  var lookedUp = 0
  /// Facts the model got wrong that the dictionary fixed before they were shown ("Corrected by dictionary").
  var fixed = 0
  /// Changes the dictionary turned down, keeping the learner's words ("Your words were right").
  var turnedDown = 0

  /// Times the dictionary overruled the model: a fact fixed or a change turned down.
  var overruled: Int { fixed + turnedDown }

  /// Whole percent of checks that ran on this iPhone; nil before the first check.
  var onDevicePercent: Int? {
    let ran = onDevice + inCloud
    guard ran > 0 else { return nil }
    return Int((Double(onDevice) * 100 / Double(ran)).rounded())
  }
}

/// One time the dictionary overruled the model, kept for the record's short list.
struct Overrule: Codable, Equatable, Sendable, Identifiable {
  enum Kind: String, Codable, Sendable {
    /// The model stated a wrong fact; the card showed the dictionary's instead.
    case fixed
    /// The model's change rested on a wrong fact; the learner's words stayed.
    case turnedDown
  }

  var kind: Kind
  /// The dictionary's fact, as the card wrote it ("garage is masculine").
  var dictionarySays: String
  /// What the model said instead ("feminine").
  var modelSaid: String
  /// The learner's sentence, trimmed for the list.
  var sentence: String
  var at: Date

  var id: String { "\(kind.rawValue)|\(at.timeIntervalSince1970)|\(dictionarySays)" }

  /// "The model said feminine. The dictionary says garage is masculine."
  var line: String {
    switch kind {
    case .fixed:
      return modelSaid.isEmpty ? "The dictionary says \(dictionarySays)." : "The model said \(modelSaid). The dictionary says \(dictionarySays)."
    case .turnedDown:
      return modelSaid.isEmpty ? "Your words were right: \(dictionarySays)." : "Your words were right: \(dictionarySays). The model said \(modelSaid)."
    }
  }
}

/// The record as it is saved on this iPhone.
struct RecordState: Codable, Equatable, Sendable {
  /// The anonymous account the record belongs to; nil until the first sign-in. When Firebase's 30-day
  /// clean-up replaces the account, the record starts again with the new, empty notebook.
  var owner: String?
  var counts = RecordCounts()
  /// The last few facts the dictionary fixed, newest first.
  var fixes: [Overrule] = []
  /// The last few changes the dictionary turned down, newest first.
  var turnedDown: [Overrule] = []
  /// When each recently counted sentence was counted (by a hash of the sentence, not its text), so a
  /// re-check of the same sentence soon after is not counted twice.
  var recent: [String: Date] = [:]

  static let listLimit = 5
}

/// Counting one check into the record. Pure, so tests pass the clock and hand-built presentations.
enum RecordTally {
  /// The notebook's rule: a re-check of the same sentence within 30 minutes is the same moment.
  static var recheckWindow: TimeInterval { LedgerRules.recheckWindow }
  /// Sentences in the short lists are cut to this many characters.
  static let sentenceLimit = 70

  /// The sentence as the notebook compares it (`LedgerMapping.clip`), hashed.
  static func key(_ sentence: String) -> String {
    let clipped = LedgerMapping.clip(sentence, LedgerEntry.Limit.sentence)
    return SHA256.hash(data: Data(clipped.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
  }

  /// True when the same sentence was counted less than 30 minutes ago.
  static func isRecheck(_ state: RecordState, sentence: String, now: Date) -> Bool {
    guard let last = state.recent[key(sentence)] else { return false }
    return now.timeIntervalSince(last) < recheckWindow && now >= last
  }

  /// The record after one finished check, or nil when it is a re-check and nothing is counted.
  /// Each fact line on a card counts once in exactly one counter; each turned-down change counts once.
  static func note(_ state: RecordState, presentation: CheckPresentation, sentence: String, source: AITrace.Source, now: Date) -> RecordState? {
    if isRecheck(state, sentence: sentence, now: now) { return nil }
    var s = state
    s.recent = s.recent.filter { now.timeIntervalSince($0.value) < recheckWindow && $0.value <= now }
    s.recent[key(sentence)] = now
    s.counts.checks += 1
    switch source {
    case .onDevice: s.counts.onDevice += 1
    case .inCloud: s.counts.inCloud += 1
    case .failed: break
    }
    if presentation.isClean { s.counts.nothingFlagged += 1 }
    let short = trim(sentence)
    var fixes: [Overrule] = []
    for card in presentation.cards {
      for fact in card.facts {
        switch fact.status {
        case .checked:
          s.counts.confirmed += 1
        case .fromDictionary:
          s.counts.lookedUp += 1
        case let .corrected(modelSaid):
          s.counts.fixed += 1
          fixes.append(Overrule(kind: .fixed, dictionarySays: fact.text, modelSaid: modelSaid, sentence: short, at: now))
        case .removed, .unchecked:
          // Never on a card (`CheckPresentation` shows only facts the dictionary stands behind).
          break
        }
      }
    }
    var downs: [Overrule] = []
    for item in presentation.upheld {
      s.counts.turnedDown += 1
      let modelSaid: String
      if case let .corrected(said) = item.fact.status { modelSaid = said } else { modelSaid = "" }
      downs.append(Overrule(kind: .turnedDown, dictionarySays: item.fact.text, modelSaid: modelSaid, sentence: short, at: now))
    }
    s.fixes = Array((fixes.reversed() + s.fixes).prefix(RecordState.listLimit))
    s.turnedDown = Array((downs.reversed() + s.turnedDown).prefix(RecordState.listLimit))
    return s
  }

  /// The record for the account now signed in: the same record, adopted on the first sign-in, or a new
  /// one when the account changed (Firebase deleted the old one after 30 days).
  static func owned(_ state: RecordState, by uid: String?) -> RecordState {
    guard let uid else { return state }
    guard let owner = state.owner else {
      var s = state
      s.owner = uid
      return s
    }
    return owner == uid ? state : RecordState(owner: uid)
  }

  /// The learner's sentence, cut for the list at a word boundary.
  static func trim(_ sentence: String) -> String {
    let t = sentence.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
    guard t.count > sentenceLimit else { return t }
    let cut = String(t.prefix(sentenceLimit))
    let word = cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? cut
    return word.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)) + "…"
  }
}

/// Challenges, counted from the notebook's own challenge documents (`users/{uid}/challenges`), so they
/// follow the notebook: offline, and reset with the account.
struct ChallengeTally: Equatable, Sendable {
  var sent = 0
  /// The review put the learner's words or another fix in place of the phone's call.
  var overturned = 0
  /// The review agreed with the phone's call.
  var upheld = 0
  /// The review couldn't settle it with a fact the dictionary confirms, so the call stayed.
  var inconclusive = 0
  /// Queued or under review.
  var waiting = 0
  /// The review couldn't finish (shown in My mistakes with Try again).
  var unfinished = 0

  init() {}

  init(_ challenges: some Sequence<StoredChallenge>) {
    for c in challenges {
      sent += 1
      switch c.status {
      case .queued, .reviewing: waiting += 1
      case .failed: unfinished += 1
      case .decided:
        switch c.outcome {
        case .overturned: overturned += 1
        case .stands: upheld += 1
        case .inconclusive, nil: inconclusive += 1
        }
      }
    }
  }
}

/// The record on this iPhone, in a small file next to the notebook's own pre-sign-in file. It reads only
/// what the check screen already showed; nothing in it is sent anywhere.
///
/// Why a file and not Firestore: every number in it is about this phone (where the checks ran is a
/// property of the phone), it can be rebuilt from nothing, and keeping it here leaves the list of what
/// Carnet stores in the cloud unchanged. It is tagged with the anonymous account, so it starts again when
/// Firebase's 30-day clean-up replaces that account, the same moment the notebook starts again.
@MainActor
@Observable
final class ProofRecord {
  static let shared = ProofRecord()

  private(set) var state: RecordState
  @ObservationIgnored private let file: URL?
  @ObservationIgnored var uid: @MainActor () -> String?
  @ObservationIgnored var now: () -> Date = Date.init

  init(file: URL? = ProofRecord.defaultFile, uid: (@MainActor () -> String?)? = nil) {
    self.file = file
    self.uid = uid ?? { RunContext.isTesting ? nil : Auth.auth().currentUser?.uid }
    if let file, let data = try? Data(contentsOf: file), let saved = try? Self.decoder.decode(RecordState.self, from: data) {
      state = saved
    } else {
      state = RecordState()
    }
    #if DEBUG
      if file == Self.defaultFile, !RunContext.isTesting, ProcessInfo.processInfo.arguments.contains("-seedRecord") {
        state = RecordSeed.state(now: Date(), owner: self.uid())
        save()
      }
    #endif
  }

  static var defaultFile: URL? {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
      .appendingPathComponent("proof-record.json")
  }

  /// Counts one finished check. Returns false when it was a re-check and nothing was counted.
  @discardableResult
  func noteCheck(_ answer: CheckedAnswer) -> Bool {
    noteCheck(answer.presentation, sentence: answer.input, source: AITrace.source(modelVersion: answer.modelVersion))
  }

  @discardableResult
  func noteCheck(_ presentation: CheckPresentation, sentence: String, source: AITrace.Source) -> Bool {
    refreshOwner()
    guard let next = RecordTally.note(state, presentation: presentation, sentence: sentence, source: source, now: now()) else { return false }
    state = next
    save()
    return true
  }

  /// Starts a new record if the account changed since it was saved.
  func refreshOwner() {
    let next = RecordTally.owned(state, by: uid())
    guard next != state else { return }
    state = next
    save()
  }

  private static let encoder: JSONEncoder = {
    let e = JSONEncoder()
    e.dateEncodingStrategy = .iso8601
    e.outputFormatting = [.sortedKeys]
    return e
  }()

  private static let decoder: JSONDecoder = {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .iso8601
    return d
  }()

  private func save() {
    guard let file else { return }
    try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    if let data = try? Self.encoder.encode(state) {
      try? data.write(to: file, options: [.atomic, .completeFileProtection])
    }
  }
}

#if DEBUG
  /// Debug builds only: `-seedRecord` fills the record with a few weeks of daily-life checks, for
  /// screenshots. The facts are real dictionary facts; the sentences are the kind the app sees.
  enum RecordSeed {
    static func state(now: Date, owner: String?) -> RecordState {
      func ago(_ days: Double) -> Date { now.addingTimeInterval(-days * 86400) }
      var s = RecordState(owner: owner)
      s.counts = RecordCounts(checks: 48, onDevice: 46, inCloud: 2, nothingFlagged: 17, confirmed: 61, lookedUp: 9, fixed: 4, turnedDown: 2)
      s.fixes = [
        Overrule(kind: .fixed, dictionarySays: "arriver takes être in the passé composé", modelSaid: "avoir", sentence: "Le bus a arrivé à la gare à huit heures.", at: ago(0.2)),
        Overrule(kind: .fixed, dictionarySays: "garage is masculine", modelSaid: "feminine", sentence: "Hier, j'ai réparé la garage.", at: ago(2)),
        Overrule(kind: .fixed, dictionarySays: "entrer takes être in the passé composé", modelSaid: "avoir", sentence: "Les clients ont entré dans le magasin à neuf heures.", at: ago(5)),
        Overrule(kind: .fixed, dictionarySays: "café is masculine", modelSaid: "feminine", sentence: "Je prends une café avec mes collègues avant le travail.", at: ago(9)),
      ]
      s.turnedDown = [
        Overrule(kind: .turnedDown, dictionarySays: "salle is feminine", modelSaid: "masculine", sentence: "Après le cours, je range la salle.", at: ago(1)),
        Overrule(kind: .turnedDown, dictionarySays: "réunion is feminine", modelSaid: "masculine", sentence: "La réunion commence à dix heures au bureau.", at: ago(6)),
      ]
      return s
    }
  }
#endif

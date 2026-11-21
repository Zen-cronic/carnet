import Foundation
import Observation

/// The learner's mistake notebook: every correction card, missed listening question and explained line,
/// counted by lemma and rule. The everyday check, "Why?", the challenge review and the listening pack never
/// read it (the past-mistakes experiment showed the on-device model copies history into new answers). Its
/// one reader outside code is the weekly planner, and only when the learner asks for a plan: a short summary
/// built in code (`PlanSummary`) goes to the cloud, and the plan is checked in code before it is shown.
@MainActor
@Observable
final class MistakeLedger {
  static let shared = MistakeLedger()

  enum Account: Equatable {
    case starting
    case signingIn
    case signedIn
    /// The first sign-in needs a signal; the notebook waits on this iPhone until then.
    case waitingForSignal
    /// The Firebase project has anonymous sign-in turned off.
    case signInDisabled
  }

  private(set) var entries: [String: LedgerEntry] = [:]
  private(set) var challenges: [String: StoredChallenge] = [:]
  /// Weekly plans by week id ("2026-W47").
  private(set) var plans: [String: WeeklyPlan] = [:]
  /// Some writes are on this iPhone and not yet in the cloud.
  private(set) var pendingSync = false
  var account: Account = .starting
  private(set) var place: LedgerPlace = .device
  /// Called whenever the challenges change (the queue resumes from here after a launch).
  var onChallenges: (([StoredChallenge]) -> Void)?

  private var store: LedgerStore?
  /// Entries written in the last few seconds, kept over any older snapshot.
  private var recent: [String: (entry: LedgerEntry, at: Date)] = [:]
  private static let recentWindow: TimeInterval = 10
  var now: () -> Date = Date.init

  init(store: LedgerStore? = nil) {
    if let store { attach(store) }
  }

  /// Switches to a store, moving anything noted in the previous one (the pre-sign-in file) into it.
  func attach(_ next: LedgerStore) {
    let previous = store
    previous?.stop()
    store = next
    place = next.place
    if next.place == .firestore { account = .signedIn }
    if let local = previous as? LocalLedgerStore, next !== local {
      // A new anonymous account starts empty, so the file's notes go in as they are.
      for entry in local.mistakes.values { next.put(entry) }
      for challenge in local.challenges.values { next.put(challenge) }
      for plan in local.plans.values { next.put(plan) }
      local.clear()
    }
    next.start(
      onMistakes: { [weak self] list, pending in
        guard let self else { return }
        var next = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        // A snapshot raised just before the store took a write can lack it; keep what was written here.
        let at = now()
        recent = recent.filter { at.timeIntervalSince($0.value.at) < Self.recentWindow }
        for (id, write) in recent where next[id].map({ $0.lastSeenAt < write.entry.lastSeenAt || $0.count < write.entry.count }) ?? true {
          next[id] = write.entry
        }
        entries = next
        pendingSync = pending
      },
      onChallenges: { [weak self] list in
        guard let self else { return }
        challenges = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        onChallenges?(list)
      }
    )
    next.startPlans { [weak self] list in
      guard let self else { return }
      var next = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
      // A plan just made here stays until the store's copy is at least as new.
      for (id, plan) in plans where (next[id]?.createdAt ?? .distantPast) < plan.createdAt { next[id] = plan }
      plans = next
    }
  }

  /// Forgets everything held in memory, for a new account: Firebase deleted the old one, and with it the
  /// way back to its notebook. The next `attach` starts from the new store's contents.
  func startFresh() {
    store?.stop()
    store = nil
    entries = [:]
    challenges = [:]
    plans = [:]
    recent = [:]
    pendingSync = false
    place = .device
  }

  // Weekly plans

  func put(_ plan: WeeklyPlan) {
    plans[plan.id] = plan
    store?.put(plan)
  }

  /// The newest plan, whichever week it is for.
  var latestPlan: WeeklyPlan? { plans.values.max { $0.createdAt < $1.createdAt } }

  // Noting mistakes

  /// Notes one check's cards and returns the "seen before" line for each card that has one, worked out
  /// from the notebook as it was before this check.
  @discardableResult
  func noteCheck(_ presentation: CheckPresentation, sentence: String) -> [Int: String] {
    let at = now()
    var notes: [Int: String] = [:]
    for (card, draft) in LedgerMapping.drafts(for: presentation, sentence: sentence) {
      let before = entries[draft.id]
      if let line = LedgerRules.seenBefore(before, draft: draft, now: at) { notes[card] = line }
      note(draft, at: at)
    }
    return notes
  }

  func note(_ draft: MistakeDraft, at: Date? = nil) {
    let at = at ?? now()
    let before = entries[draft.id]
    let after = LedgerRules.merge(before, draft: draft, now: at)
    guard after != before else { return }
    write(after)
  }

  /// A finished challenge review of a card noted under `mistakeId`.
  func applyReview(mistakeId: String, decision: ReviewDecision) {
    guard let entry = entries[mistakeId] else { return }
    let fact = decision.facts.first { $0.line.status == .checked || $0.line.status.isCorrection }?.line.text
    guard let updated = LedgerRules.applyReview(entry, outcome: decision.outcome, learnersWords: decision.learnersWords, settled: decision.settled, fact: fact) else { return }
    write(updated)
  }

  /// Writes an entry as it is (the Debug seed for screenshots).
  func put(_ entry: LedgerEntry) {
    write(entry)
  }

  private func write(_ entry: LedgerEntry) {
    entries[entry.id] = entry
    recent[entry.id] = (entry, now())
    store?.put(entry)
  }

  func put(_ challenge: StoredChallenge) {
    challenges[challenge.id] = challenge
    store?.put(challenge)
  }

  // Reading the notebook

  /// The entries that count as mistakes (an overturned one was the learner being right).
  var mistakes: [LedgerEntry] { entries.values.filter { !$0.overturned } }

  /// Sections for "My mistakes": by rule, most-seen first, each with its total.
  var groups: [(rule: RuleKind, total: Int, entries: [LedgerEntry])] {
    RuleKind.allCases.compactMap { rule in
      let list = mistakes.filter { $0.rule == rule }
        .sorted { ($0.count, $0.lastSeenAt) > ($1.count, $1.lastSeenAt) }
      return list.isEmpty ? nil : (rule, list.reduce(0) { $0 + $1.count }, list)
    }
  }

  /// Corrections the learner was right about, after a review.
  var overturned: [LedgerEntry] { entries.values.filter(\.overturned).sorted { $0.lastSeenAt > $1.lastSeenAt } }
}

/// Whether the app is running its unit tests, where nothing signs in or touches the network.
enum RunContext {
  static var isTesting: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil || NSClassFromString("XCTestCase") != nil }
}

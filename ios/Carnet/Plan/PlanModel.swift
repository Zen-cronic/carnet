import Foundation
import Observation

/// The plan screen's state: the cached plan (from the notebook's store, so it opens offline) and the one
/// cloud job that makes a new one.
@MainActor
@Observable
final class PlanModel {
  enum Phase: Equatable {
    case idle
    /// `model` is the one being asked now; `fallback` once the first model gave up.
    case planning(model: String, read: Int, fallback: Bool)
    /// No signal: planning needs the cloud once.
    case offline
    /// The cloud models could not plan (never a raw error: the details go to the console).
    case failed
  }

  private(set) var phase: Phase = .idle
  /// The model the current or last run asked first.
  private(set) var askedFirst = CloudModelConfig.defaultModel
  let ledger: MistakeLedger
  var makePlanner: @MainActor () -> WeeklyPlanner = { WeeklyPlanner() }
  var packs: @MainActor () -> [ListeningPack] = {
    let store = PackStore.standard
    store.installSeeds(from: PackStore.bundledSeedRoot)
    return store.list()
  }
  var isOnline: @MainActor () -> Bool = { Connectivity.shared.online }
  var now: () -> Date = Date.init

  init(ledger: MistakeLedger) {
    self.ledger = ledger
  }

  var plan: WeeklyPlan? { ledger.latestPlan }
  var isPlanning: Bool { if case .planning = phase { true } else { false } }
  /// Mistakes the planner would read now.
  var mistakesToRead: Int { PlanSummary.build(Array(ledger.entries.values), now: now()).total }

  func makePlan() async {
    guard !isPlanning else { return }
    let entries = Array(ledger.entries.values)
    let at = now()
    let read = PlanSummary.build(entries, now: at).total
    guard read > 0 else { return }
    guard isOnline() else {
      phase = .offline
      return
    }
    let planner = makePlanner()
    let first = planner.ladder.primary
    askedFirst = first
    phase = .planning(model: first, read: read, fallback: false)
    do {
      let result = try await planner.plan(entries: entries, packs: packs(), now: at) { model in
        Task { @MainActor [weak self] in
          guard let self, self.isPlanning else { return }
          self.phase = .planning(model: model, read: read, fallback: model != first)
        }
      }
      ledger.put(result.plan)
      phase = .idle
      print("[plan] \(result.plan.weekId) by \(result.plan.model) in \(result.plan.milliseconds) ms, \(result.plan.focus.count) items, attempts \(result.plan.attempts.map { "\($0.model)=\($0.outcome) \($0.milliseconds)ms" })")
    } catch {
      let failure = (error as? LadderError)?.failure ?? CloudFailure.classify(error)
      print("[plan] failed: \(failure) \((error as? LadderError)?.underlying ?? String(describing: error))")
      phase = failure == .offline ? .offline : .failed
    }
  }
}

/// Every line the plan screen shows. No middle dots: a sentence or a comma does the job.
enum PlanCopy {
  static let title = "This week"
  static let button = "Plan my week"
  static let again = "Plan again"
  static let openButton = "This week's plan"
  static let intro = "Gemini in the cloud reads the last 30 days of your notebook and picks 3 to 5 things to practise, each with sentences to say and a listening scene to play."
  static let empty = "Nothing to plan from yet. Check a few sentences on the Write tab first: each fix goes into your notebook."
  static let offline = "You're offline. Planning reads your notebook in the cloud, so it needs a signal once. After that, the plan opens with no signal."
  static let failed = "The cloud models couldn't plan your week just now. Try again in a minute."
  static let wait = "This can take up to a minute. Planning runs in the cloud, so you can keep this open or come back."
  static let savedOffline = "Saved on this iPhone. It opens with no signal."
  static let practiseHeading = "Practise"
  static let practiseNote = "Exercises, not rules: say each one aloud, then write one about your own day."
  static let tcfHeading = "TCF Canada task"
  static let privacy = "To plan, a short summary of your notebook goes to Gemini through Firebase AI Logic: each rule and word, how often and how recently it came up, and your own short sentences. Nothing else is sent, and code checks the plan before you see it."

  static func planning(_ model: String) -> String { "Planning with \(model)…" }

  static func read(_ n: Int) -> String {
    "Read \(n == 1 ? "1 mistake" : "\(n) mistakes") from the last \(PlanSummary.windowDays) days of your notebook"
  }

  static func busy(first: String, now model: String) -> String { "\(first) was busy, so \(model) is planning." }

  static func ready(_ n: Int) -> String {
    "\(n == 1 ? "1 mistake" : "\(n) mistakes") from the last \(PlanSummary.windowDays) days to read."
  }

  /// "Planned in the cloud by gemini-4-hydrogen after reading 25 mistakes from 30 days", with "(fallback)"
  /// after the model's name when the fast model answered.
  static func source(_ p: WeeklyPlan) -> String {
    let fallback = p.usedFallback ? " (fallback)" : ""
    let n = p.mistakesRead == 1 ? "1 mistake" : "\(p.mistakesRead) mistakes"
    return "Planned in the cloud by \(p.model)\(fallback) after reading \(n) from \(p.days) days"
  }

  static func planned(_ p: WeeklyPlan, now: Date = Date()) -> String {
    "\(p.weekLabel). Made \(MistakeRow.when(p.createdAt, now: now))."
  }

  /// What code did to the model's plan, in plain words. The first line is always there.
  static func checks(_ c: PlanChecks) -> [String] {
    var out = ["Every focus is from your notebook, and the counts are the notebook's own. Grammar facts are checked against a French dictionary."]
    if c.factsCorrected + c.textClaimsCorrected > 0 {
      let n = c.factsCorrected + c.textClaimsCorrected
      out.append("The dictionary corrected \(n == 1 ? "1 fact" : "\(n) facts") the model got wrong.")
    }
    if c.itemsDropped > 0 { out.append("Left out \(c.itemsDropped == 1 ? "1 focus" : "\(c.itemsDropped) focuses") that didn't match your notebook.") }
    if c.whysRewritten > 0 { out.append("Rewrote \(c.whysRewritten == 1 ? "1 reason" : "\(c.whysRewritten) reasons") whose numbers didn't match your notebook.") }
    if c.practiceDropped > 0 { out.append("Left out \(c.practiceDropped == 1 ? "1 practice sentence" : "\(c.practiceDropped) practice sentences").") }
    return out
  }

  /// "3 times in 30 days, last seen 2 days ago".
  static func count(_ f: PlanFocus) -> String {
    let when = f.lastSeenDaysAgo == 0 ? "today" : f.lastSeenDaysAgo == 1 ? "yesterday" : "\(f.lastSeenDaysAgo) days ago"
    return "\(MistakesView.times(f.count).capitalizedFirst) in \(PlanSummary.windowDays) days, last seen \(when)"
  }

  /// "In your writing", "In your writing and in Listen".
  static func sources(_ f: PlanFocus) -> String {
    let names = f.sources.map { s -> String in
      switch s {
      case .write: "in your writing"
      case .listen: "in Listen"
      case .challenge: "after a review"
      }
    }
    return names.joined(separator: " and ").capitalizedFirst
  }
}

extension String {
  var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

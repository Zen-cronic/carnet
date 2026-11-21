import Foundation

/// Where the notebook lives. Writes return at once and are never awaited: Firestore keeps them in its
/// local cache and sends them when the phone is online, so the app never waits on the network to note
/// a mistake. Reads arrive through the callbacks, from the cache first.
@MainActor
protocol LedgerStore: AnyObject {
  /// Starts delivering the notebook. `pending` is true while some writes are not yet in the cloud.
  func start(onMistakes: @escaping ([LedgerEntry], _ pending: Bool) -> Void, onChallenges: @escaping ([StoredChallenge]) -> Void)
  func stop()
  func put(_ entry: LedgerEntry)
  func put(_ challenge: StoredChallenge)
  /// Starts delivering the weekly plans (`users/{uid}/plans`), from the cache first.
  func startPlans(_ onPlans: @escaping ([WeeklyPlan]) -> Void)
  func put(_ plan: WeeklyPlan)
  /// A short description for the notebook footer ("Cloud Firestore", "this iPhone only").
  var place: LedgerPlace { get }
}

enum LedgerPlace: Equatable, Sendable {
  /// Firestore under an anonymous account; `synced` is false while writes wait for a signal.
  case firestore
  /// Not signed in yet (first launch with no signal): kept in a file until the account exists.
  case device
}

/// A notebook in memory, optionally saved to a JSON file. Used before the anonymous account exists (the
/// first launch with no signal) and by the tests as the fake store.
@MainActor
final class LocalLedgerStore: LedgerStore {
  private(set) var mistakes: [String: LedgerEntry] = [:]
  private(set) var challenges: [String: StoredChallenge] = [:]
  private(set) var plans: [String: WeeklyPlan] = [:]
  private var onMistakes: (([LedgerEntry], Bool) -> Void)?
  private var onChallenges: (([StoredChallenge]) -> Void)?
  private var onPlans: (([WeeklyPlan]) -> Void)?
  private let file: URL?
  /// Counts writes, for tests.
  private(set) var writes = 0

  let place = LedgerPlace.device

  init(file: URL? = nil) {
    self.file = file
    guard let file, let data = try? Data(contentsOf: file),
          let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
    mistakes = Dictionary(saved.mistakes.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
    challenges = Dictionary(saved.challenges.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
    plans = Dictionary((saved.plans ?? []).map { ($0.id, $0) }, uniquingKeysWith: { $1 })
  }

  /// The file next to the app's other private data.
  static var defaultFile: URL? {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
      .appendingPathComponent("notebook-before-sign-in.json")
  }

  func start(onMistakes: @escaping ([LedgerEntry], Bool) -> Void, onChallenges: @escaping ([StoredChallenge]) -> Void) {
    self.onMistakes = onMistakes
    self.onChallenges = onChallenges
    publish()
  }

  func stop() {
    onMistakes = nil
    onChallenges = nil
    onPlans = nil
  }

  func startPlans(_ onPlans: @escaping ([WeeklyPlan]) -> Void) {
    self.onPlans = onPlans
    onPlans(Array(plans.values))
  }

  func put(_ plan: WeeklyPlan) {
    writes += 1
    plans[plan.id] = plan
    save()
    onPlans?(Array(plans.values))
  }

  func put(_ entry: LedgerEntry) {
    writes += 1
    mistakes[entry.id] = entry
    save()
    onMistakes?(Array(mistakes.values), false)
  }

  func put(_ challenge: StoredChallenge) {
    writes += 1
    challenges[challenge.id] = challenge
    save()
    onChallenges?(Array(challenges.values))
  }

  /// Empties the file once its contents are in Firestore.
  func clear() {
    mistakes = [:]
    challenges = [:]
    plans = [:]
    if let file { try? FileManager.default.removeItem(at: file) }
  }

  private func publish() {
    onMistakes?(Array(mistakes.values), false)
    onChallenges?(Array(challenges.values))
  }

  private struct Saved: Codable {
    var mistakes: [LedgerEntry]
    var challenges: [StoredChallenge]
    var plans: [WeeklyPlan]?
  }

  private func save() {
    guard let file else { return }
    try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    if let data = try? JSONEncoder().encode(Saved(mistakes: Array(mistakes.values), challenges: Array(challenges.values), plans: Array(plans.values))) {
      try? data.write(to: file, options: [.atomic, .completeFileProtection])
    }
  }
}

/// The fields of a notebook document, exactly as the security rules expect them. Dates stay `Date` here;
/// the Firestore store turns them into Timestamps and back, so this mapping is tested without Firebase.
enum LedgerCoding {
  static func fields(_ e: LedgerEntry) -> [String: Any] {
    [
      "source": e.source.rawValue,
      "wrong": e.wrong,
      "right": e.right,
      "rule": e.rule.rawValue,
      "lemma": e.lemma,
      "fact": e.fact,
      "sentence": e.sentence,
      "createdAt": e.createdAt,
      "lastSeenAt": e.lastSeenAt,
      "count": e.count,
      "seen": e.seen,
      "overturned": e.overturned,
    ]
  }

  static func entry(id: String, _ f: [String: Any]) -> LedgerEntry? {
    guard let source = (f["source"] as? String).flatMap(MistakeSource.init(rawValue:)),
          let rule = (f["rule"] as? String).flatMap(RuleKind.init(rawValue:)),
          let createdAt = f["createdAt"] as? Date,
          let lastSeenAt = f["lastSeenAt"] as? Date else { return nil }
    return LedgerEntry(
      id: id, source: source,
      wrong: f["wrong"] as? String ?? "", right: f["right"] as? String ?? "",
      rule: rule, lemma: f["lemma"] as? String ?? "", fact: f["fact"] as? String ?? "",
      sentence: f["sentence"] as? String ?? "",
      createdAt: createdAt, lastSeenAt: lastSeenAt,
      count: max(1, (f["count"] as? Int) ?? (f["count"] as? NSNumber)?.intValue ?? 1),
      seen: (f["seen"] as? [Date]) ?? [lastSeenAt],
      overturned: f["overturned"] as? Bool ?? false
    )
  }

  static func fields(_ c: StoredChallenge) -> [String: Any] {
    let call = StoredChallenge.fitted(c.call)
    return [
      "sentence": call.sentence,
      "corrected": call.corrected,
      "wrong": call.wrong,
      "right": call.right,
      "reasons": call.reasons.joined(separator: "\n"),
      "explanation": call.explanation ?? "",
      "mistakeId": c.mistakeId,
      "status": c.status.rawValue,
      "outcome": c.outcome?.rawValue ?? "",
      "settled": LedgerMapping.clip(c.settled, LedgerEntry.Limit.short),
      "model": LedgerMapping.clip(c.model, 60),
      "createdAt": c.createdAt,
      "updatedAt": max(c.updatedAt, c.createdAt),
    ]
  }

  static func challenge(id: String, _ f: [String: Any]) -> StoredChallenge? {
    guard let status = (f["status"] as? String).flatMap(StoredChallenge.Status.init(rawValue:)),
          let sentence = f["sentence"] as? String,
          let createdAt = f["createdAt"] as? Date else { return nil }
    let reasons = (f["reasons"] as? String ?? "").split(separator: "\n").map(String.init)
    let explanation = f["explanation"] as? String ?? ""
    let call = ReviewCall(
      sentence: sentence, corrected: f["corrected"] as? String ?? "",
      wrong: f["wrong"] as? String ?? "", right: f["right"] as? String ?? "",
      reasons: reasons, explanation: explanation.isEmpty ? nil : explanation
    )
    return StoredChallenge(
      id: id, call: call, mistakeId: f["mistakeId"] as? String ?? "", status: status,
      outcome: (f["outcome"] as? String).flatMap(ReviewDecision.Outcome.init(rawValue:)),
      settled: f["settled"] as? String ?? "", model: f["model"] as? String ?? "",
      createdAt: createdAt, updatedAt: f["updatedAt"] as? Date ?? createdAt
    )
  }
}

/// The fields of a plan document, as the security rules expect them. The plan itself is one JSON string
/// (`body`); the fields beside it are what the rules check and what a reader needs without decoding it.
enum PlanCoding {
  static let encoder: JSONEncoder = {
    let e = JSONEncoder()
    e.dateEncodingStrategy = .iso8601
    e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return e
  }()

  static let decoder: JSONDecoder = {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .iso8601
    return d
  }()

  /// Nil when the plan is too large for the rules (it never is in practice: about 4 KB).
  static func fields(_ p: WeeklyPlan) -> [String: Any]? {
    guard let data = try? encoder.encode(p), let body = String(data: data, encoding: .utf8), body.count <= WeeklyPlan.Limit.body else { return nil }
    return [
      "model": LedgerMapping.clip(p.model, 60),
      "requestedModel": LedgerMapping.clip(p.requestedModel, 60),
      "usedFallback": p.usedFallback,
      "mistakesRead": p.mistakesRead,
      "days": p.days,
      "createdAt": p.createdAt,
      "body": body,
    ]
  }

  static func plan(id: String, _ f: [String: Any]) -> WeeklyPlan? {
    guard let body = f["body"] as? String, var plan = try? decoder.decode(WeeklyPlan.self, from: Data(body.utf8)) else { return nil }
    plan.weekId = id
    return plan
  }
}

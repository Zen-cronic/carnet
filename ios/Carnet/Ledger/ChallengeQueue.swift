import Foundation
import Observation

/// Challenges kept in the notebook, so one sent with no signal still runs after the app is closed.
///
/// A card's own `ChallengeModel` keeps the review state machine (`ReviewMachine`); this queue only
/// stores each challenge and its result. When the signal comes back, a queued challenge whose card is
/// still on screen is handed back to that card's machine; one whose card is gone (the app was closed)
/// is reviewed here, and its result goes into the notebook all the same.
@MainActor
@Observable
final class ChallengeQueue {
  static let shared = ChallengeQueue(ledger: .shared)

  let ledger: MistakeLedger
  /// The cloud review. Replaced by a scripted one in tests.
  var review: @Sendable (ReviewCall) async throws -> ReviewResult = { try await CallReviewer().tracedReview($0) }
  var isOnline: @MainActor () -> Bool = { Connectivity.shared.online }
  /// Wakes the queue after a failure for lack of signal: at the next path change, or on a backoff timer.
  let retry = SignalRetry()
  /// Runs the closure the next time the phone is online.
  var whenOnline: @MainActor (@escaping @MainActor () -> Void) -> Void {
    get { retry.whenOnline }
    set { retry.whenOnline = newValue }
  }
  /// The clock the retry timer sleeps on. Replaced by a manual one in tests.
  var clock: any ClockSleeping {
    get { retry.clock }
    set { retry.clock = newValue }
  }
  var now: () -> Date = Date.init

  /// Cards on screen waiting for a signal: returns false once the card is gone.
  private var waiting: [String: @MainActor () -> Bool] = [:]
  private var running: Set<String> = []
  private var drainScheduled = false
  /// A review that was running when the app closed is stale after this long, and is queued again.
  static let staleReview: TimeInterval = 120

  init(ledger: MistakeLedger) {
    self.ledger = ledger
    ledger.onChallenges = { [weak self] _ in self?.scheduleDrain() }
  }

  /// Challenges still waiting for a review.
  var queued: [StoredChallenge] {
    let at = now()
    return ledger.challenges.values
      .filter { $0.status == .queued || ($0.status == .reviewing && at.timeIntervalSince($0.updatedAt) > Self.staleReview && !running.contains($0.id)) }
      .sorted { $0.createdAt < $1.createdAt }
  }

  // Calls from a card's ChallengeModel

  /// No signal: the challenge is saved as queued; `resume` hands it back to the card when it can run.
  func enqueue(id: String, call: ReviewCall, mistakeId: String, resume: @escaping @MainActor () -> Bool) {
    waiting[id] = resume
    // A card whose review lost the signal mid-call was running; it waits now, so a drain can hand it back.
    running.remove(id)
    save(id: id, call: call, mistakeId: mistakeId, status: .queued)
    scheduleDrain()
  }

  /// The card's review started.
  func started(id: String, call: ReviewCall, mistakeId: String) {
    waiting[id] = nil
    running.insert(id)
    save(id: id, call: call, mistakeId: mistakeId, status: .reviewing)
  }

  /// The card's review finished: the result is saved and an overturned call updates the notebook.
  func finished(id: String, result: ReviewResult, mistakeId: String) {
    running.remove(id)
    retry.succeeded()
    var c = ledger.challenges[id] ?? StoredChallenge(id: id, call: result.call, mistakeId: mistakeId, status: .decided, outcome: nil, settled: "", model: "", createdAt: now(), updatedAt: now())
    // The same challenge can be reviewed again ("Try again" in My mistakes, then on its card): an overturn
    // already applied to the notebook is not applied a second time.
    let alreadyApplied = c.outcome == .overturned
    c.status = .decided
    c.outcome = result.decision.outcome
    c.settled = result.decision.settled
    c.model = result.model
    c.updatedAt = now()
    ledger.put(c)
    if !c.mistakeId.isEmpty, !alreadyApplied { ledger.applyReview(mistakeId: c.mistakeId, decision: result.decision) }
  }

  /// The review could not finish for a reason other than the signal (a lost signal queues it again).
  func failed(id: String) {
    running.remove(id)
    // The review reached the cloud; the signal is fine.
    retry.succeeded()
    guard var c = ledger.challenges[id] else { return }
    c.status = .failed
    c.updatedAt = now()
    ledger.put(c)
  }

  /// Challenges whose review couldn't finish (both cloud models busy, or the cloud refused it). They are
  /// shown in "My mistakes" with a way to try again, so a challenge never ends in silence.
  var unfinished: [StoredChallenge] {
    ledger.challenges.values.filter { $0.status == .failed }.sorted { $0.updatedAt > $1.updatedAt }
  }

  /// The learner asked to try an unfinished review again: it is queued and runs here (its card is gone).
  func retry(id: String) {
    guard let c = ledger.challenges[id], c.status == .failed, !running.contains(id) else { return }
    attempts[id] = 0
    waiting[id] = nil
    save(id: id, call: c.call, mistakeId: c.mistakeId, status: .queued)
    // Online: run it now, even while an earlier wait for the signal is still armed.
    if isOnline(), !waitingForNetwork {
      Task { @MainActor in await drain() }
    } else {
      scheduleDrain()
    }
  }

  // Running queued challenges

  /// Set when a review failed for lack of signal: the queue then waits for a path change or the backoff
  /// timer (`SignalRetry`) rather than trusting a stale "online", so it never loops on a dead connection
  /// and never stalls on one that looks up but isn't.
  private var waitingForNetwork = false

  /// The armed wake-up includes the backoff timer (it followed a failure), not only a path change.
  private var armedAfterFailure = false

  private func scheduleDrain() {
    guard !queued.isEmpty else { return }
    // A wait for the path alone is armed again with the timer once a review fails for lack of signal.
    if drainScheduled, !(waitingForNetwork && !armedAfterFailure) { return }
    drainScheduled = true
    let wake: @MainActor () -> Void = { [weak self] in
      guard let self else { return }
      drainScheduled = false
      waitingForNetwork = false
      armedAfterFailure = false
      Task { @MainActor in await self.drain() }
    }
    if isOnline(), !waitingForNetwork {
      Task { @MainActor in
        drainScheduled = false
        await drain()
      }
    } else if waitingForNetwork {
      armedAfterFailure = true
      retry.afterFailure(wake)
    } else {
      retry.whenPathComesUp(wake)
    }
  }

  /// A card's review lost the signal: wait for the network before trying again.
  func lostSignal() {
    waitingForNetwork = true
  }

  /// Runs every queued challenge once.
  func drain() async {
    for id in queued.map(\.id) {
      if waitingForNetwork { break }
      // Read it again: while this loop waited on a review, another drain (started by a notebook update)
      // may have reviewed it already, and a decided challenge must not go to the cloud twice.
      guard !running.contains(id), let c = queued.first(where: { $0.id == id }) else { continue }
      // The card is still on screen: its own machine runs the review and shows it.
      if let resume = waiting.removeValue(forKey: c.id), resume() { continue }
      await runHere(c)
    }
  }

  /// Cloud reviews started here per challenge in this launch. A write the server keeps refusing could
  /// otherwise send the same challenge to the cloud again and again.
  private var attempts: [String: Int] = [:]
  static let maxAttempts = 3

  /// Reviews a challenge whose card is gone, and saves the result.
  private func runHere(_ c: StoredChallenge) async {
    guard attempts[c.id, default: 0] < Self.maxAttempts else { return }
    attempts[c.id, default: 0] += 1
    running.insert(c.id)
    save(id: c.id, call: c.call, mistakeId: c.mistakeId, status: .reviewing)
    do {
      let result = try await review(c.call)
      finished(id: c.id, result: result, mistakeId: c.mistakeId)
    } catch {
      running.remove(c.id)
      let failure = (error as? LadderError)?.failure ?? CloudFailure.classify(error)
      print("[ledger] queued challenge \(c.id) review failed: \(failure) \(error)")
      if failure == .offline {
        // It never reached the cloud, so it doesn't count against the attempts; the backoff paces it.
        attempts[c.id, default: 1] -= 1
        waitingForNetwork = true
        save(id: c.id, call: c.call, mistakeId: c.mistakeId, status: .queued)
        scheduleDrain()
      } else {
        failed(id: c.id)
      }
    }
  }

  private func save(id: String, call: ReviewCall, mistakeId: String, status: StoredChallenge.Status) {
    let at = now()
    var c = ledger.challenges[id] ?? StoredChallenge(id: id, call: StoredChallenge.fitted(call), mistakeId: mistakeId, status: status, outcome: nil, settled: "", model: "", createdAt: at, updatedAt: at)
    c.status = status
    c.updatedAt = max(at, c.createdAt)
    ledger.put(c)
  }
}

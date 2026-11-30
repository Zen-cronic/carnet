import Network
import SwiftUI

/// Whether the Challenge button ships. The pre-planned challenge test decides it
/// (eval/plans/var-challenge-2026-11-20.md); Debug builds can force it with `-challenge on|off`.
enum ChallengeFeature {
  static let shipped = true

  static var enabled: Bool {
    #if DEBUG
      switch UserDefaults.standard.string(forKey: "challenge") {
      case "on": return true
      case "off": return false
      default: break
      }
    #endif
    return shipped
  }
}

/// Whether the phone can reach the cloud. Queued challenges start when it can.
@MainActor
@Observable
final class Connectivity {
  static let shared = Connectivity()

  private(set) var online = true
  private let monitor = NWPathMonitor()
  private var waiting: [@MainActor () -> Void] = []

  private init() {
    #if DEBUG
      // `-simulateOffline` keeps the app offline, for the "Waiting for signal" screen.
      if ProcessInfo.processInfo.arguments.contains("-simulateOffline") {
        online = false
        return
      }
    #endif
    monitor.pathUpdateHandler = { path in
      let up = path.status == .satisfied
      Task { @MainActor in Connectivity.shared.update(up) }
    }
    monitor.start(queue: DispatchQueue(label: "carnet.connectivity"))
  }

  private func update(_ up: Bool) {
    online = up
    guard up else { return }
    let ready = waiting
    waiting = []
    ready.forEach { $0() }
  }

  /// Runs `action` the next time the phone is online.
  func whenOnline(_ action: @escaping @MainActor () -> Void) {
    waiting.append(action)
  }
}

/// Wakes a job that failed for lack of signal. A path update alone is not enough: a request can fail as
/// offline (connection lost, host unreachable, a captive portal) while the network path stays up, and then
/// no update ever comes. So the job also runs again on a timer, 5 s, 15 s and 45 s after the first, second
/// and third failure, then every 2 minutes, whichever comes first. Each `afterFailure` arms one wake-up.
@MainActor
final class SignalRetry {
  static let delays: [Duration] = [.seconds(5), .seconds(15), .seconds(45)]
  static let steady: Duration = .seconds(120)

  /// The wait after the `n`th failure in a row (counting from 1).
  static func delay(afterFailures n: Int) -> Duration {
    n >= 1 && n <= delays.count ? delays[n - 1] : n < 1 ? delays[0] : steady
  }

  /// Runs the closure the next time the network path comes up.
  var whenOnline: @MainActor (@escaping @MainActor () -> Void) -> Void = { action in Connectivity.shared.whenOnline(action) }
  var clock: any ClockSleeping = ContinuousClockSleeper()
  /// Failures for lack of signal since the last success or path change.
  private(set) var failures = 0
  private var generation = 0
  private var timer: Task<Void, Never>?

  /// One more failure for lack of signal: `action` runs once, at the next path change or when the timer fires.
  func afterFailure(_ action: @escaping @MainActor () -> Void) {
    failures += 1
    arm(action, delay: Self.delay(afterFailures: failures))
  }

  /// No failure yet, the phone just says it's offline: `action` runs at the next path change.
  func whenPathComesUp(_ action: @escaping @MainActor () -> Void) {
    arm(action, delay: nil)
  }

  /// The job reached the cloud: the next failure starts the backoff again.
  func succeeded() {
    failures = 0
  }

  private func arm(_ action: @escaping @MainActor () -> Void, delay: Duration?) {
    generation += 1
    let armed = generation
    timer?.cancel()
    timer = nil
    // Whichever comes first runs the job; the other finds the generation moved on and does nothing.
    let fire: @MainActor (Bool) -> Void = { [weak self] fromPath in
      guard let self, generation == armed else { return }
      generation += 1
      timer?.cancel()
      timer = nil
      if fromPath { failures = 0 }
      action()
    }
    whenOnline { fire(true) }
    guard let delay else { return }
    let clock = clock
    timer = Task { @MainActor in
      do { try await clock.sleep(for: delay) } catch { return }
      fire(false)
    }
  }
}

/// One card's challenge: the state machine plus the cloud call it starts. Each challenge is kept in the
/// notebook (`ChallengeQueue`), so one queued with no signal survives closing the app.
@MainActor
@Observable
final class ChallengeModel {
  private(set) var phase: ReviewPhase = .idle
  var reviewer = CallReviewer()
  @ObservationIgnored private(set) var queue: ChallengeQueue
  /// The challenge's document id in the notebook.
  let id = UUID().uuidString
  /// The notebook entry of the challenged card, so an overturned call updates it.
  private(set) var mistakeId = ""

  init(queue: ChallengeQueue = .shared) {
    self.queue = queue
  }

  /// "Try it": before the first challenge, swaps the notebook's queue for one over an empty notebook of
  /// its own, so the tour's challenge is never saved, counted on the record or applied to a real entry.
  func keepOutOfNotebook() {
    guard case .idle = phase, !keptOut else { return }
    keptOut = true
    queue = ChallengeQueue(ledger: MistakeLedger())
  }

  @ObservationIgnored private var keptOut = false

  func challenge(_ call: ReviewCall, mistakeId: String = "") {
    if !mistakeId.isEmpty { self.mistakeId = mistakeId }
    send(.challenge(online: queue.isOnline()), call)
  }

  private func send(_ event: ReviewEvent, _ call: ReviewCall) {
    let (next, effect) = ReviewMachine.next(phase, event)
    phase = next
    if case .waitingForSignal = next {
      if case .failed(.offline, _) = event { queue.lostSignal() }
      // Saved as queued; the queue hands it back here when the signal returns, or reviews it itself if
      // this card is gone by then.
      queue.enqueue(id: id, call: call, mistakeId: mistakeId) { [weak self] in
        guard let self else { return false }
        send(.connectivity(online: true), call)
        return true
      }
    }
    if effect == .startReview { start(call) }
  }

  private func start(_ call: ReviewCall) {
    let reviewer = reviewer
    queue.started(id: id, call: call, mistakeId: mistakeId)
    Task {
      do {
        let result = try await reviewer.tracedReview(call)
        queue.finished(id: id, result: result, mistakeId: mistakeId)
        send(.finished(result), call)
      } catch let error as LadderError {
        fail(error.failure, call)
      } catch {
        fail(CloudFailure.classify(error), call)
      }
    }
  }

  private func fail(_ failure: CloudFailure, _ call: ReviewCall) {
    if failure != .offline { queue.failed(id: id) }
    send(.failed(failure, message: Self.plain(failure)), call)
  }

  nonisolated static func plain(_ failure: CloudFailure) -> String {
    switch failure {
    case .offline: ReviewCopy.waitingBody
    case .transient: "The cloud models were busy. Try again in a minute."
    case .modelUnavailable: "No cloud model could take the review right now. Try again later."
    case .fatal: "The cloud refused the review. The correction on the card is unchanged."
    }
  }
}

/// The small "Challenge" button on a mistake card. Its label follows the review, so the card keeps the
/// result after the sheet is closed.
struct ChallengeButton: View {
  let card: CheckPresentation.Card
  @Environment(\.whyContext) private var context
  @State private var model = ChallengeModel()
  @State private var showing = false
  @State private var detent: PresentationDetent = .medium
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.notesToNotebook) private var notesToNotebook

  var body: some View {
    if let context, ChallengeFeature.enabled {
      Button {
        if case .idle = model.phase { start(context) }
        // Full height at the accessibility text sizes, where half a screen holds only the change.
        if typeSize.isAccessibilitySize { detent = .large }
        showing = true
      } label: {
        Label(label, systemImage: icon)
      }
      .buttonStyle(ChipButtonStyle())
      .accessibilityLabel(accessibilityText)
      .accessibilityIdentifier("challengeButton")
      .sheet(isPresented: $showing) {
        ChallengeSheet(card: card, context: context, model: model)
          .presentationDetents([.medium, .large], selection: $detent)
      }
      #if DEBUG
      .task { await debugAuto(context) }
      #endif
    }
  }

  /// Sends the challenge; inside "Try it" it runs on a queue of its own (`notesToNotebook`).
  private func start(_ context: WhyContext) {
    if !notesToNotebook { model.keepOutOfNotebook() }
    model.challenge(ReviewCall(card: card, context: context), mistakeId: mistakeId(context))
  }

  /// The notebook entry this card was noted under.
  private func mistakeId(_ context: WhyContext) -> String {
    LedgerMapping.draft(card: card, sentence: context.sentence, corrected: context.corrected).id
  }

  private var label: String {
    switch model.phase {
    case .idle, .failed: ReviewCopy.button
    case .waitingForSignal: ReviewCopy.waitingButton
    case .reviewing: ReviewCopy.reviewingButton
    case let .decided(r): ReviewCopy.title(r.decision.outcome)
    }
  }

  private var icon: String {
    switch model.phase {
    case .idle, .failed: "flag"
    case .waitingForSignal: "antenna.radiowaves.left.and.right.slash"
    case .reviewing: "ellipsis"
    case let .decided(r): ReviewCopy.icon(r.decision.outcome)
    }
  }

  private var accessibilityText: String {
    let change = card.wrong.isEmpty ? "adding \(card.right)" : "\(card.wrong) corrected to \(card.right)"
    if case .idle = model.phase { return "Challenge \(change)" }
    return "\(label), \(change)"
  }

  #if DEBUG
    /// `-autoChallenge N` challenges card N and opens its sheet.
    private func debugAuto(_ context: WhyContext) async {
      guard let flag = UserDefaults.standard.string(forKey: "autoChallenge"), Int(flag) == card.id else { return }
      UIApplication.shared.isIdleTimerDisabled = true
      try? await Task.sleep(for: .seconds(1))
      if case .idle = model.phase { start(context) }
      // `-challengeShot` opens the sheet full height, so the whole review is in the picture.
      if UserDefaults.standard.string(forKey: "challengeShot") != nil { detent = .large }
      // `-challengeSheet NO` leaves the sheet closed, for a shot of the card's stamp.
      if UserDefaults.standard.object(forKey: "challengeSheet") as? Bool != false { showing = true }
    }
  #endif
}

struct ChallengeSheet: View {
  let card: CheckPresentation.Card
  let context: WhyContext
  let model: ChallengeModel

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          HStack(alignment: .top, spacing: 12) {
            CallLine(heading: ReviewCopy.callHeading(context), wrong: card.wrong, right: card.right, overturned: overturned, restored: restored)
            Spacer(minLength: 0)
            // The ink drop raises the highlighter when the review overturns the call.
            if overturned {
              Mascot(mood: .highlighting)
                .frame(width: 64)
                .accessibilityHidden(true)
            }
          }
          content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .background(Theme.desk.ignoresSafeArea())
      .navigationTitle(ReviewCopy.sheetTitle)
      .navigationBarTitleDisplayMode(.inline)
    }
    .tint(Theme.pen)
    #if DEBUG
      .task(id: phaseKey) {
        // `-challengeShot name` saves Documents/name.png once the review is on screen.
        guard let name = UserDefaults.standard.string(forKey: "challengeShot") else { return }
        switch model.phase {
        case .decided, .waitingForSignal, .failed:
          try? await Task.sleep(for: .seconds(1.2))
          WhyDebug.capture(name)
        default: break
        }
      }
    #endif
    .accessibilityIdentifier("challengeSheet")
  }

  private var phaseKey: String {
    switch model.phase {
    case .idle: "idle"
    case .waitingForSignal: "waiting"
    case .reviewing: "reviewing"
    case .decided: "decided"
    case .failed: "failed"
    }
  }

  private var overturned: Bool {
    if case let .decided(r) = model.phase { return r.decision.outcome == .overturned }
    return false
  }

  /// The review put the learner's own words back.
  private var restored: Bool {
    if case let .decided(r) = model.phase { return r.decision.outcome == .overturned && r.decision.learnersWords }
    return false
  }

  @ViewBuilder private var content: some View {
    switch model.phase {
    case .idle, .reviewing:
      HStack(spacing: 10) {
        ProgressView()
        Text(ReviewCopy.reviewing).font(.callout).foregroundStyle(Theme.ink)
      }
      .padding(.vertical, 8)
      .accessibilityIdentifier("challengeReviewing")
    case .waitingForSignal:
      message(icon: "antenna.radiowaves.left.and.right.slash", title: ReviewCopy.waitingTitle, body: ReviewCopy.waitingBody)
        .accessibilityIdentifier("challengeWaiting")
    case let .failed(text):
      VStack(alignment: .leading, spacing: 12) {
        message(icon: "exclamationmark.triangle", title: ReviewCopy.failedTitle, body: text)
        Button(ReviewCopy.retry) { model.challenge(ReviewCall(card: card, context: context)) }
          .buttonStyle(OutlinePillStyle())
          .accessibilityIdentifier("challengeRetry")
      }
    case let .decided(result):
      ReviewVerdictView(result: result)
    }
  }

  private func message(icon: String, title: String, body: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Label(title, systemImage: icon).font(.headline).foregroundStyle(Theme.ink)
      Text(body).font(.subheadline).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Theme.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    .accessibilityElement(children: .combine)
  }
}

/// A change in blue ink under a small heading. When the review overturns it, the call's fix is struck in
/// ink, and the learner's words lose their strike when the review puts them back.
private struct CallLine: View {
  let heading: String
  let wrong: String
  let right: String
  var overturned = false
  var restored = false

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(heading)
        .font(.caption.weight(.bold))
        .foregroundStyle(Theme.pen)
        .textCase(.uppercase)
      ChangeText(wrong: wrong, right: right, size: 24, relativeTo: .title3, wrongKept: restored, rightWithdrawn: overturned)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(heading): \(wrong.isEmpty ? "add \(right)" : "\(wrong), corrected to \(right)")\(overturned ? ", overturned" : "")")
  }
}

/// The finished review: the outcome as a referee would give it, the words it settles on, and each fact as
/// the dictionary ruled.
struct ReviewVerdictView: View {
  let result: ReviewResult

  private var d: ReviewDecision { result.decision }
  private var bannerFill: Color {
    switch d.outcome {
    case .stands: Theme.fill
    case .overturned: Theme.highlighter
    case .inconclusive: .clear
    }
  }
  private var bannerText: Color {
    switch d.outcome {
    case .stands: Theme.onFill
    case .overturned: Theme.onHighlighter
    case .inconclusive: Theme.ink
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      NotebookPage(margin: false) {
        VStack(alignment: .leading, spacing: 12) {
          VStack(alignment: .leading, spacing: 6) {
              Label {
                Text(ReviewCopy.title(d.outcome))
              } icon: {
                Image(systemName: ReviewCopy.icon(d.outcome)).fontWeight(.heavy)
              }
              // 26 pt keeps "Correction overturned" and its icon on one line on a 6.3 inch iPhone.
              .displayFont(26, relativeTo: .title2)
              .foregroundStyle(bannerText)
              .accessibilityIdentifier("challengeOutcome")
              Text(ReviewCopy.body(d))
                .font(.callout)
                .foregroundStyle(bannerText)
                .fixedSize(horizontal: false, vertical: true)
          }
          // The outcome on a banner, like a result's headline: blue when the correction stands, lime when
          // the learner's words win, plain when the review couldn't tell.
          .padding(d.outcome == .inconclusive ? 0 : 12)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(bannerFill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
          if d.outcome == .overturned {
            VStack(alignment: .leading, spacing: 4) {
              Text(d.learnersWords ? "Your words" : ReviewCopy.reviewHeading)
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.pen)
                .textCase(.uppercase)
              Text(d.settled.isEmpty ? "remove" : d.settled)
                .displayFont(24, weight: 850, relativeTo: .title3)
                .foregroundStyle(Theme.ink)
                .accessibilityIdentifier("challengeSettled")
            }
            .padding(.top, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Rectangle().fill(Theme.ruling).frame(height: 1) }
          }
          ForEach(Array(d.facts.enumerated()), id: \.offset) { _, shown in
            FactRow(fact: shown.line, prominent: true)
              .accessibilityIdentifier("challengeFact")
          }
          if d.showsExplanation {
            Text(d.explanation)
              .font(.body)
              .foregroundStyle(Theme.ink)
              .fixedSize(horizontal: false, vertical: true)
          } else if !d.explanation.isEmpty {
            DisclosureGroup(ReviewCopy.refereeProse) {
              Text(d.explanation)
                .font(.footnote)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.ink)
          }
        }
      }

      Label {
        Text(ReviewCopy.source(model: result.model, attempts: result.attempts))
          .fixedSize(horizontal: false, vertical: true)
      } icon: {
        Image(systemName: "cloud")
      }
      .font(.footnote.weight(.semibold))
      .foregroundStyle(Theme.muted)
      .accessibilityIdentifier("challengeBadge")

      Text(ReviewCopy.took(milliseconds: result.milliseconds) + ".")
        .font(.caption)
        .foregroundStyle(Theme.muted)
    }
  }
}

#if DEBUG
  import SwiftUI

  /// The pre-registered plan check (eval/prereg/weekly-plan-2026-11-20.md), started from the command line
  /// with `-runPlanCheck N` (default 3). The notebook is the Debug seed (`LedgerSeed`, 25 daily-life
  /// mistakes, the same entries `-seedLedger` writes), held in memory so the runs touch no account. Each run
  /// goes through the same `WeeklyPlanner` the "Plan my week" button uses, one after another, and the app
  /// writes `Documents/plancheck-<time>.json` for `npm run eval:score-plan`.
  enum PlanRun {
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains("-runPlanCheck") }

    static var count: Int {
      let args = ProcessInfo.processInfo.arguments
      guard let i = args.firstIndex(of: "-runPlanCheck"), i + 1 < args.count, let n = Int(args[i + 1]) else { return 3 }
      return max(1, min(n, 10))
    }
  }

  struct PlanCheckReport: Encodable {
    struct Run: Encodable {
      let n: Int
      let startedAt: Date
      /// From the start of the run to the checked plan (or to the failure).
      let milliseconds: Int
      let model: String?
      let requestedModel: String
      let attempts: [ModelAttempt]
      let rawText: String?
      let draft: PlanDraft?
      let plan: WeeklyPlan?
      let error: String?
    }

    let project: String?
    let ladder: [String]
    let retryAfterTimeout: Bool
    let seededAt: Date
    /// The phone's time zone: "days ago" counts calendar days in it.
    let timeZone: String
    /// The notebook every run read, exactly as stored.
    let ledger: [LedgerEntry]
    let summary: PlanSummary
    let prompt: String
    var runs: [Run] = []
  }

  @MainActor
  @Observable
  final class PlanRunner {
    private(set) var lines: [String] = []
    private(set) var finished = false

    func run() async {
      UIApplication.shared.isIdleTimerDisabled = true
      let seededAt = Date()
      let entries = LedgerSeed.entries(now: seededAt)
      let store = PackStore.standard
      store.installSeeds(from: PackStore.bundledSeedRoot)
      let packs = store.list()
      // Remote Config fetches at launch; give it a moment so the run uses the published value if there is one.
      try? await Task.sleep(for: .seconds(3))
      let ladder = CloudModelConfig.plannerLadder()
      let summary = PlanSummary.build(entries, now: seededAt)
      var report = PlanCheckReport(
        project: FirebaseSetup.currentProjectID, ladder: [ladder.primary] + ladder.fallbacks,
        retryAfterTimeout: ladder.retryAfterTimeout, seededAt: seededAt, timeZone: TimeZone.current.identifier, ledger: entries, summary: summary,
        prompt: PlanPrompt.prompt(summary, packs: PlanPackOption.from(packs))
      )
      say("Project \(report.project ?? "none"), ladder \(report.ladder.joined(separator: " then ")), \(summary.total) mistakes, \(packs.count) packs")
      for n in 1 ... PlanRun.count {
        let started = Date()
        let clock = ContinuousClock.now
        let planner = WeeklyPlanner(ladder: ladder)
        do {
          // The notebook is read as of the seed time, so every run sees the same summary.
          let r = try await planner.plan(entries: entries, packs: packs, now: seededAt)
          report.runs.append(.init(n: n, startedAt: started, milliseconds: clock.millisecondsSince, model: r.plan.model,
                                   requestedModel: ladder.primary, attempts: r.plan.attempts, rawText: r.rawText,
                                   draft: r.draft, plan: r.plan, error: nil))
          say("PLAN_RUN \(n) \(r.plan.model) \(clock.millisecondsSince)ms items \(r.plan.focus.count) attempts \(r.plan.attempts.map { "\($0.model)=\($0.outcome)" })")
        } catch {
          let attempts = (error as? LadderError)?.attempts ?? []
          report.runs.append(.init(n: n, startedAt: started, milliseconds: clock.millisecondsSince, model: nil,
                                   requestedModel: ladder.primary, attempts: attempts, rawText: nil, draft: nil, plan: nil,
                                   error: (error as? LadderError)?.underlying ?? String(describing: error)))
          say("PLAN_RUN \(n) failed \(attempts.map { "\($0.model)=\($0.outcome)" })")
        }
      }
      let stamp = ISO8601DateFormatter().string(from: seededAt).replacingOccurrences(of: ":", with: "-")
      let url = URL.documentsDirectory.appending(path: "plancheck-\(stamp).json")
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
      encoder.dateEncodingStrategy = .iso8601
      do {
        try encoder.encode(report).write(to: url)
        say("PLAN_DONE \(url.lastPathComponent)")
      } catch {
        say("PLAN_ERROR write failed: \(error)")
      }
      finished = true
    }

    private func say(_ line: String) {
      print(line)
      lines.append(line)
    }
  }

  struct PlanRunView: View {
    @State private var runner = PlanRunner()

    var body: some View {
      NavigationStack {
        List(runner.lines, id: \.self) { Text($0).font(.footnote.monospaced()) }
          .navigationTitle(runner.finished ? "Plan check done" : "Plan check")
      }
      .task { await runner.run() }
    }
  }
#endif

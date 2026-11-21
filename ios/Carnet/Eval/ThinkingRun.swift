#if DEBUG
  import FirebaseAILogic
  import SwiftUI

  /// The pre-registered thinking-level check (eval/prereg/thinking-level-2026-11-21.md), started with
  /// `-runThinkingCheck R` (R rounds, default 3). Each round asks for one weekly plan per level, the levels
  /// in a rotated order (round 1: default, LOW, MEDIUM; round 2: LOW, MEDIUM, default; ...), through the
  /// same `WeeklyPlanner`, ladder, timeouts and `PlanGate` as "Plan my week". Then one listening-scene
  /// draft per level from `gemini-4-hydrogen` alone (no fallback, no speech). A pause separates calls.
  /// Writes `Documents/plancheck-<level>-<time>.json` per level (for `npm run eval:score-plan`) and
  /// `Documents/thinkingcheck-<time>.json` (every attempt, its error text, the scene drafts).
  enum ThinkingRun {
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains("-runThinkingCheck") }

    static var rounds: Int {
      let args = ProcessInfo.processInfo.arguments
      guard let i = args.firstIndex(of: "-runThinkingCheck"), i + 1 < args.count, let n = Int(args[i + 1]) else { return 3 }
      return max(1, min(n, 6))
    }

    static let levels: [HydrogenThinking] = [.modelDefault, .low, .medium]
    static var gap: Duration { .seconds(max(0, UserDefaults.standard.integer(forKey: "thinkingGap").nonZero ?? 30)) }

    /// Round `r` (1-based) asks the levels in this order, so each level goes first, second and third once.
    static func order(round r: Int) -> [HydrogenThinking] {
      let k = (r - 1) % levels.count
      return Array(levels[k...] + levels[..<k])
    }
  }

  private extension Int {
    var nonZero: Int? { self == 0 ? nil : self }
  }

  /// Wraps a plan writer and keeps each call's error text (to tell a per-minute 429 from a daily one).
  actor CallLog {
    struct Call: Codable, Sendable {
      let model: String
      let level: String
      let startedAt: Date
      let milliseconds: Int
      let error: String?
    }

    private(set) var calls: [Call] = []
    func add(_ c: Call) { calls.append(c) }
  }

  struct LoggingPlanWriter: PlanWriting {
    let inner: FirebasePlanWriter
    let log: CallLog

    func write(model: String, prompt: String, packs: [String]) async throws -> (text: String, modelVersion: String?) {
      let started = Date()
      let clock = ContinuousClock.now
      do {
        let r = try await inner.write(model: model, prompt: prompt, packs: packs)
        await log.add(.init(model: model, level: inner.thinking.label, startedAt: started, milliseconds: clock.millisecondsSince, error: nil))
        return r
      } catch {
        await log.add(.init(model: model, level: inner.thinking.label, startedAt: started, milliseconds: clock.millisecondsSince,
                            error: String(String(describing: error).prefix(600))))
        throw error
      }
    }
  }

  struct ThinkingCheckReport: Encodable {
    struct PlanRun: Encodable {
      let round: Int
      let position: Int
      let level: String
      let startedAt: Date
      let milliseconds: Int
      let model: String?
      let attempts: [ModelAttempt]
      let error: String?
    }

    struct SceneRun: Encodable {
      let level: String
      let position: Int
      let startedAt: Date
      let milliseconds: Int
      let outcome: String
      let error: String?
      let drafted: Int
      let kept: Int
      let checks: PackChecks?
      let rawText: String?
    }

    let project: String?
    let model: String
    let rounds: Int
    let gapSeconds: Int
    let startedAt: Date
    let timeZone: String
    var finishedAt: Date?
    var plans: [PlanRun] = []
    var scenes: [SceneRun] = []
    var calls: [CallLog.Call] = []
    var planFiles: [String: String] = [:]
  }

  @MainActor
  @Observable
  final class ThinkingRunner {
    private(set) var lines: [String] = []
    private(set) var finished = false

    func run() async {
      UIApplication.shared.isIdleTimerDisabled = true
      let hydrogen = HydrogenThinking.model
      let seededAt = Date()
      let entries = LedgerSeed.entries(now: seededAt)
      let store = PackStore.standard
      store.installSeeds(from: PackStore.bundledSeedRoot)
      let packs = store.list()
      let ladder = CloudModelConfig.plannerLadder(primary: hydrogen)
      let summary = PlanSummary.build(entries, now: seededAt)
      let prompt = PlanPrompt.prompt(summary, packs: PlanPackOption.from(packs))
      let log = CallLog()
      let gap = ThinkingRun.gap
      var report = ThinkingCheckReport(
        project: FirebaseSetup.currentProjectID, model: hydrogen, rounds: ThinkingRun.rounds,
        gapSeconds: Int(gap.components.seconds), startedAt: seededAt, timeZone: TimeZone.current.identifier
      )
      var perLevel: [HydrogenThinking: PlanCheckReport] = [:]
      for level in ThinkingRun.levels {
        perLevel[level] = PlanCheckReport(
          project: report.project, ladder: [ladder.primary] + ladder.fallbacks, retryAfterTimeout: ladder.retryAfterTimeout,
          seededAt: seededAt, timeZone: report.timeZone, ledger: entries, summary: summary, prompt: prompt
        )
      }
      say("Project \(report.project ?? "none"), \(report.rounds) rounds x \(ThinkingRun.levels.count) levels, gap \(report.gapSeconds) s")
      var first = true

      // Weekly plans, rotated order per round.
      for round in 1 ... ThinkingRun.rounds {
        for (position, level) in ThinkingRun.order(round: round).enumerated() {
          if !first { try? await Task.sleep(for: gap) }
          first = false
          let writer = LoggingPlanWriter(inner: FirebasePlanWriter(primary: hydrogen, thinking: level), log: log)
          let planner = WeeklyPlanner(ladder: ladder, writer: writer)
          let started = Date()
          let clock = ContinuousClock.now
          let n = (perLevel[level]?.runs.count ?? 0) + 1
          do {
            let r = try await planner.plan(entries: entries, packs: packs, now: seededAt)
            let ms = clock.millisecondsSince
            perLevel[level]?.runs.append(.init(n: n, startedAt: started, milliseconds: ms, model: r.plan.model, requestedModel: hydrogen,
                                                attempts: r.plan.attempts, rawText: r.rawText, draft: r.draft, plan: r.plan, error: nil))
            report.plans.append(.init(round: round, position: position + 1, level: level.label, startedAt: started, milliseconds: ms,
                                      model: r.plan.model, attempts: r.plan.attempts, error: nil))
            say("THINK_PLAN r\(round) \(level.label) \(r.plan.model) \(ms)ms \(r.plan.attempts.map { "\($0.model)=\($0.outcome)" })")
          } catch {
            let ms = clock.millisecondsSince
            let attempts = (error as? LadderError)?.attempts ?? []
            let text = (error as? LadderError)?.underlying ?? String(describing: error)
            perLevel[level]?.runs.append(.init(n: n, startedAt: started, milliseconds: ms, model: nil, requestedModel: hydrogen,
                                                attempts: attempts, rawText: nil, draft: nil, plan: nil, error: text))
            report.plans.append(.init(round: round, position: position + 1, level: level.label, startedAt: started, milliseconds: ms,
                                      model: nil, attempts: attempts, error: String(text.prefix(600))))
            say("THINK_PLAN r\(round) \(level.label) failed \(attempts.map { "\($0.model)=\($0.outcome)" })")
          }
        }
      }

      // One scene draft per level: hydrogen only, the pack's prompt and schema, no speech.
      let scenePrompt = SceneDraft.prompt(sceneCount: PackBuilder.defaultSceneCount, week: PackBuilder.weekLabel(seededAt))
      for (position, level) in ThinkingRun.order(round: ThinkingRun.rounds + 1).enumerated() {
        try? await Task.sleep(for: gap)
        let writer = FirebaseSceneWriter(thinking: level)
        let started = Date()
        let clock = ContinuousClock.now
        do {
          let answer = try await writer.write(model: hydrogen, prompt: scenePrompt)
          let ms = clock.millisecondsSince
          await log.add(.init(model: hydrogen, level: level.label, startedAt: started, milliseconds: ms, error: nil))
          do {
            let draft = try SceneDraft.decode(answer.text)
            let cleaned = PackValidator.clean(draft)
            report.scenes.append(.init(level: level.label, position: position + 1, startedAt: started, milliseconds: ms, outcome: "ok", error: nil,
                                       drafted: draft.scenes.count, kept: cleaned.scenes.count, checks: cleaned.checks, rawText: answer.text))
            say("THINK_SCENE \(level.label) ok \(ms)ms kept \(cleaned.scenes.count)/\(draft.scenes.count)")
          } catch {
            report.scenes.append(.init(level: level.label, position: position + 1, startedAt: started, milliseconds: ms, outcome: "bad json",
                                       error: String(describing: error), drafted: 0, kept: 0, checks: nil, rawText: answer.text))
            say("THINK_SCENE \(level.label) bad json \(ms)ms")
          }
        } catch {
          let ms = clock.millisecondsSince
          let text = String(String(describing: error).prefix(600))
          await log.add(.init(model: hydrogen, level: level.label, startedAt: started, milliseconds: ms, error: text))
          let label = CloudFailure.classify(error).label
          report.scenes.append(.init(level: level.label, position: position + 1, startedAt: started, milliseconds: ms, outcome: label,
                                     error: text, drafted: 0, kept: 0, checks: nil, rawText: nil))
          say("THINK_SCENE \(level.label) \(label) \(ms)ms")
        }
      }

      report.finishedAt = Date()
      report.calls = await log.calls
      let stamp = ISO8601DateFormatter().string(from: seededAt).replacingOccurrences(of: ":", with: "-")
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
      encoder.dateEncodingStrategy = .iso8601
      do {
        for level in ThinkingRun.levels {
          let name = "plancheck-\(level == .modelDefault ? "default" : level.rawValue.lowercased())-\(stamp).json"
          try encoder.encode(perLevel[level]!).write(to: URL.documentsDirectory.appending(path: name))
          report.planFiles[level.label] = name
        }
        let name = "thinkingcheck-\(stamp).json"
        try encoder.encode(report).write(to: URL.documentsDirectory.appending(path: name))
        say("THINK_DONE \(name)")
      } catch {
        say("THINK_ERROR write failed: \(error)")
      }
      finished = true
    }

    private func say(_ line: String) {
      print(line)
      lines.append(line)
    }
  }

  struct ThinkingRunView: View {
    @State private var runner = ThinkingRunner()

    var body: some View {
      NavigationStack {
        List(runner.lines, id: \.self) { Text($0).font(.footnote.monospaced()) }
          .navigationTitle(runner.finished ? "Thinking check done" : "Thinking check")
      }
      .task { await runner.run() }
    }
  }
#endif

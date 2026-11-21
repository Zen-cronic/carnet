import FirebaseAILogic
import Foundation

/// Asks one named cloud model for a plan and returns its JSON.
protocol PlanWriting: Sendable {
  func write(model: String, prompt: String, packs: [String]) async throws -> (text: String, modelVersion: String?)
}

/// Gemini in the cloud through Firebase AI Logic, with the plan's response schema. Planning reads a month
/// of the notebook, so it is the hybrid split's big job: cloud only, never the on-device model.
struct FirebasePlanWriter: PlanWriting {
  /// The first model gets longer (it writes the whole plan); the fallback is fast.
  var primaryTimeout: TimeInterval = 45
  var fallbackTimeout: TimeInterval = 30
  var primary: String
  /// `gemini-4-hydrogen`'s thinking level (Remote Config `hydrogen_thinking_level`); other models ignore it.
  var thinking: HydrogenThinking = CloudModelConfig.hydrogenThinking

  func write(model: String, prompt: String, packs: [String]) async throws -> (text: String, modelVersion: String?) {
    let ai = FirebaseAI.firebaseAI(backend: .googleAI())
    let generativeModel = ai.generativeModel(
      modelName: model,
      generationConfig: GenerationConfig(
        temperature: 0.4, responseMIMEType: "application/json", responseSchema: PlanPrompt.schema(packs: packs),
        thinkingConfig: thinking.config(for: model)
      ),
      systemInstruction: ModelContent(role: "system", parts: PlanPrompt.instructions),
      requestOptions: RequestOptions(timeout: model == primary ? primaryTimeout : fallbackTimeout)
    )
    let response = try await generativeModel.generateContent(prompt)
    guard let text = response.text else { throw SceneDraft.DecodeError.empty }
    return (text, response.modelVersion)
  }
}

/// Everything one planning run produced: the plan as shown, and for the plan check, what the model wrote.
struct PlanRunResult: Sendable {
  let plan: WeeklyPlan
  let summary: PlanSummary
  let prompt: String
  let rawText: String
  let draft: PlanDraft
}

/// The weekly planner: a code-built summary of the notebook goes to the cloud model ladder, and the
/// answer goes through `PlanGate` before anything is shown.
struct WeeklyPlanner: Sendable {
  var ladder: ModelLadder
  var writer: any PlanWriting
  var clock: any ClockSleeping = ContinuousClockSleeper()

  init(ladder: ModelLadder = CloudModelConfig.plannerLadder(), writer: (any PlanWriting)? = nil, clock: any ClockSleeping = ContinuousClockSleeper()) {
    self.ladder = ladder
    self.writer = writer ?? FirebasePlanWriter(primary: ladder.primary)
    self.clock = clock
  }

  /// Plans the week. `onModel` is called with each model as it is asked (for "Planning with …").
  /// Throws `LadderError` when no model answered (its `failure` is `.offline` without a network).
  func plan(entries: [LedgerEntry], packs: [ListeningPack], now: Date = Date(), onModel: @escaping @Sendable (String) -> Void = { _ in }) async throws -> PlanRunResult {
    let start = ContinuousClock.now
    let summary = PlanSummary.build(entries, now: now)
    let options = PlanPackOption.from(packs)
    let prompt = PlanPrompt.prompt(summary, packs: options)
    let packIDs = options.map(\.pack)
    let writer = self.writer
    let (answer, model, attempts) = try await AITrace.runLadder(.plan, ladder, clock: clock) { model in
      onModel(model)
      let reply = try await writer.write(model: model, prompt: prompt, packs: packIDs)
      let draft = try PlanDraft.decode(reply.text)
      let gated = PlanGate.check(draft, summary: summary, packs: options)
      // A plan with nothing left after the checks is no plan: the next model is asked.
      guard !gated.focus.isEmpty else { throw SceneDraft.DecodeError.noScenes("every focus item failed the checks") }
      return (text: reply.text, draft: draft, gated: gated, version: reply.modelVersion)
    }
    let gated = answer.gated
    let plan = WeeklyPlan(
      weekId: PlanSummary.weekId(now), weekLabel: summary.weekLabel,
      createdAt: Date(timeIntervalSince1970: now.timeIntervalSince1970.rounded(.down)),
      model: model, requestedModel: ladder.primary, modelVersion: answer.version, attempts: attempts,
      mistakesRead: summary.total, days: PlanSummary.windowDays, focus: gated.focus, tcf: gated.tcf,
      checks: gated.checks, milliseconds: start.millisecondsSince
    )
    return PlanRunResult(plan: plan, summary: summary, prompt: prompt, rawText: answer.text, draft: answer.draft)
  }
}

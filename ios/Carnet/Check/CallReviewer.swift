import FirebaseAILogic
import Foundation

/// Asks one named cloud model for a review and returns its JSON. `instructions` is the system instruction
/// for the call (`CallReviewer.instructions(for:)`), which says where the challenged correction was made.
protocol RefereeCalling: Sendable {
  func ask(model: String, instructions: String, prompt: String) async throws -> (text: String, modelVersion: String?)
  /// The same call with its own request timeout.
  func ask(model: String, instructions: String, prompt: String, timeout: Duration) async throws -> (text: String, modelVersion: String?)
}

extension RefereeCalling {
  func ask(model: String, instructions: String, prompt: String, timeout: Duration) async throws -> (text: String, modelVersion: String?) {
    try await ask(model: model, instructions: instructions, prompt: prompt)
  }
}

/// Gemini in the cloud through Firebase AI Logic (cloud only: a review needs a bigger model than the
/// one on the iPhone), with the review's response schema.
struct FirebaseReferee: RefereeCalling {
  var timeout: TimeInterval = 60

  func ask(model: String, instructions: String, prompt: String) async throws -> (text: String, modelVersion: String?) {
    try await ask(model: model, instructions: instructions, prompt: prompt, timeout: timeout)
  }

  func ask(model: String, instructions: String, prompt: String, timeout: TimeInterval) async throws -> (text: String, modelVersion: String?) {
    let ai = try await AppCheckConfig.cloudAI()
    let generativeModel = ai.generativeModel(
      modelName: model,
      generationConfig: GenerationConfig(
        temperature: 0, responseMIMEType: "application/json", responseSchema: CallReviewer.schema,
        thinkingConfig: CloudModelConfig.thinkingConfig(for: model)
      ),
      systemInstruction: ModelContent(role: "system", parts: instructions),
      requestOptions: RequestOptions(timeout: timeout)
    )
    let response = try await generativeModel.generateContent(prompt)
    guard let text = response.text else { throw SceneDraft.DecodeError.empty }
    return (text, response.modelVersion)
  }

  func ask(model: String, instructions: String, prompt: String, timeout: Duration) async throws -> (text: String, modelVersion: String?) {
    try await ask(model: model, instructions: instructions, prompt: prompt, timeout: TimeInterval(timeout.components.seconds) + Double(timeout.components.attoseconds) / 1e18)
  }
}

/// The video referee: when the learner challenges one correction, a cloud model reviews that single call
/// and the dictionary rules on the review before anything is shown (`ReviewGate`).
struct CallReviewer: Sendable {
  /// The newest cloud model, set by Remote Config (`review_model`); defaults to gemini-4-hydrogen.
  static var newest: String { CloudModelConfig.reviewModel }
  /// The fast cloud model, set by Remote Config (`fast_model`); defaults to gemini-3.5-flash-lite.
  static var fast: String { CloudModelConfig.fastModel }

  /// Which models a review asks, in what order (eval/prereg/var-latency-2026-11-21.md).
  enum Order: String, CaseIterable, Sendable {
    /// The newest model with a 60 s timeout and one retry when it is busy, then the fast model (as the
    /// listening pack does).
    case newestWithRetry = "A"
    /// The newest model with a 20 s timeout and no retry, then the fast model.
    case newestShortTimeout = "B"
    /// The fast model; the newest (20 s, no retry) only when the fast model's review is unsure, fails the
    /// dictionary gate or does not come back.
    case fastFirst = "C"
  }

  /// The order the app uses: C, chosen by the pre-registered test on 2026-11-21
  /// (eval/results/2026-11-21-var-latency/): same accuracy, median 0.9 s against 9.3 s for A.
  static let defaultOrder: Order = .fastFirst

  /// The default order, or in Debug builds the one named with `-reviewOrder A|B|C`.
  static var configuredOrder: Order {
    #if DEBUG
      if let value = UserDefaults.standard.string(forKey: "reviewOrder"), let order = Order(rawValue: value) { return order }
    #endif
    return CloudModelConfig.reviewOrder
  }

  /// One order as a ladder, its per-model timeouts and the model asked again when the first review is
  /// inconclusive.
  struct Plan: Sendable, Equatable {
    var order: Order
    var ladder: ModelLadder
    /// A model with no entry uses the referee's own timeout (60 s) and no deadline in code.
    var timeouts: [String: Duration]
    /// Asked once when the ladder's review is inconclusive or the ladder got no answer it could use.
    var escalation: String?

    static let shortTimeout: Duration = .seconds(20)

    /// `newest` comes from Remote Config (`review_model`). When it names the fast model itself, the plan
    /// asks that model once: a fallback or second opinion of the same name would repeat the same call,
    /// and the ladder skips a fallback named like a primary that was unavailable, so none would run.
    init(_ order: Order, newest: String = CallReviewer.newest) {
      self.order = order
      let fast = CallReviewer.fast
      let fallbacks = newest == fast ? [] : [fast]
      switch order {
      case .newestWithRetry:
        ladder = ModelLadder(primary: newest, fallbacks: fallbacks)
        timeouts = [:]
        escalation = nil
      case .newestShortTimeout:
        ladder = ModelLadder(primary: newest, fallbacks: fallbacks, primaryRetries: 0)
        timeouts = [newest: Self.shortTimeout]
        escalation = nil
      case .fastFirst:
        ladder = ModelLadder(primary: fast, fallbacks: [], primaryRetries: 0)
        timeouts = newest == fast ? [:] : [newest: Self.shortTimeout]
        escalation = newest == fast ? nil : newest
      }
    }

    /// Every model this order may ask, in order.
    var models: [String] { [ladder.primary] + ladder.fallbacks + [escalation].compactMap { $0 } }

    /// The plan for a correction `maker` made in the cloud. The model that made a change never referees
    /// it first: when this plan would ask `maker` first, the plan's other models go first, each once, and
    /// `maker` is asked last, only when none of them answers. With the default models the cloud check's
    /// `gemini-3.5-flash-lite` is also the fast model, so the newest model (`review_model`) goes first,
    /// with its 20 s timeout. Any other plan, and a correction Apple's model made (`maker` nil), is kept.
    func first(notBy maker: String?) -> Plan {
      guard let maker, ladder.primary == maker else { return self }
      let others = models.filter { $0 != maker }
      // Only the maker is configured (`review_model` names the fast model): it is the only referee.
      guard let primary = others.first else { return self }
      var plan = self
      plan.ladder = ModelLadder(
        primary: primary, fallbacks: Array(others.dropFirst()) + [maker], primaryRetries: 0,
        backoff: ladder.backoff, retryAfterTimeout: ladder.retryAfterTimeout
      )
      plan.escalation = nil
      return plan
    }
  }

  /// The configured order's ladder: its primary is the model asked first.
  static var ladder: ModelLadder { Plan(configuredOrder).ladder }

  var referee: any RefereeCalling = FirebaseReferee()
  var clock: any ClockSleeping = ContinuousClockSleeper()
  var plan = Plan(CallReviewer.configuredOrder)

  static let instructions = """
  You are the video referee for a French grammar checker used by an English-speaking learner. A small \
  on-device model corrected the learner's sentence, and the learner challenged one of its changes. \
  Decide whether that one change is right.
  verdict: "stands" if the learner's words were wrong and the change fixes them. "overturned" if the \
  learner's words were already correct, or the change is wrong. "unsure" only if the sentence cannot \
  settle it (for example, it depends on who is speaking).
  correction: the words that should replace the learner's changed words. For stands, repeat the \
  change's new words. For overturned, the learner's own words if they were correct, otherwise your fix. \
  Keep the learner's meaning and tense.
  facts: at most 3 grammar facts that decide it. kind "gender": word is the noun in the singular, value \
  masculin or féminin. kind "auxiliary": word is the infinitive, value être or avoir. kind "form": word \
  is the infinitive, value the conjugated form, tense present, imparfait, futur, conditionnel or \
  subjonctif, person 1 to 6 (1=je, 2=tu, 3=il/elle, 4=nous, 5=vous, 6=ils/elles). kind "agreement": word \
  is the infinitive, value the agreed past participle. Use an empty tense and person 0 when they do not apply. \
  The on-device model's reasons may be wrong; do not repeat them unless they are right.
  explanation: one or two short sentences of plain English for the learner.
  """

  /// Response schema. Plain on purpose: no integer bounds or array limits (they make the constraint too
  /// large for the server); the fact count is capped in code.
  static var schema: Schema {
    let fact = Schema.object(
      properties: [
        "kind": .enumeration(values: ["gender", "auxiliary", "form", "agreement"]),
        "word": .string(),
        "value": .string(),
        "tense": .string(),
        "person": .integer(),
      ],
      propertyOrdering: ["kind", "word", "value", "tense", "person"]
    )
    return .object(
      properties: [
        "facts": .array(items: fact),
        "verdict": .enumeration(values: ["stands", "overturned", "unsure"]),
        "correction": .string(),
        "explanation": .string(),
      ],
      propertyOrdering: ["facts", "verdict", "correction", "explanation"]
    )
  }

  /// The instructions for one call. A correction Apple's on-device model made gets `instructions` as
  /// measured (eval/results/2026-11-21-var-latency/); one the cloud check made gets the same rules,
  /// naming a cloud model instead of the on-device one.
  static func instructions(for call: ReviewCall) -> String {
    guard call.correctedBy != nil else { return instructions }
    return instructions
      .replacingOccurrences(of: "A small on-device model corrected", with: "A cloud model corrected")
      .replacingOccurrences(of: "The on-device model's reasons may be wrong", with: "That model's reasons may be wrong")
  }

  /// The call as the referee reads it, saying where the correction was made: unchanged for a correction
  /// Apple's on-device model made, "Cloud correction" for one the cloud check made.
  static func prompt(_ call: ReviewCall) -> String {
    let change: String = if call.wrong.isEmpty {
      "add « \(call.right) »"
    } else if call.right.isEmpty {
      "remove « \(call.wrong) »"
    } else {
      "« \(call.wrong) » → « \(call.right) »"
    }
    let maker = call.correctedBy == nil ? "on-device" : "cloud"
    var out = "Learner's sentence: \(call.sentence)\n"
    out += call.correctedBy == nil ? "On-device correction: \(call.corrected)\n" : "Cloud correction: \(call.corrected)\n"
    out += "Challenged change: \(change)\n"
    let reasons = call.reasons + [call.explanation ?? ""].filter { !$0.isEmpty }
    out += reasons.isEmpty ? "The \(maker) model gave no reason." : "The \(maker) model's reasons: \(reasons.joined(separator: "; "))"
    return out
  }

  /// Reviews one call: the plan's cloud models (`Plan.first(notBy:)`: never first the model that made the
  /// change), then the dictionary gate. Throws `LadderError` when no model answered (its `failure` is
  /// `.offline` without a network).
  func review(_ call: ReviewCall) async throws -> ReviewResult {
    let start = ContinuousClock.now
    let prompt = Self.prompt(call)
    let instructions = Self.instructions(for: call)
    let plan = self.plan.first(notBy: call.correctedBy)
    let referee = self.referee
    let timeouts = plan.timeouts
    let ask: @Sendable (String) async throws -> (RefereeAnswer, String?) = { model in
      let reply: (text: String, modelVersion: String?)
      if let timeout = timeouts[model] {
        reply = try await Self.withDeadline(timeout) { try await referee.ask(model: model, instructions: instructions, prompt: prompt, timeout: timeout) }
      } else {
        reply = try await referee.ask(model: model, instructions: instructions, prompt: prompt)
      }
      return (try RefereeAnswer.decode(reply.text), reply.modelVersion)
    }
    func result(_ answer: (RefereeAnswer, String?), _ decision: ReviewDecision, _ model: String, _ attempts: [ModelAttempt]) -> ReviewResult {
      ReviewResult(call: call, answer: answer.0, decision: decision, model: model, modelVersion: answer.1, attempts: attempts, milliseconds: start.millisecondsSince)
    }

    var attempts: [ModelAttempt] = []
    var first: (answer: (RefereeAnswer, String?), decision: ReviewDecision, model: String)?
    var lastError: LadderError?
    do {
      let (answer, model, tried) = try await ModelLadderRunner.run(plan.ladder, clock: clock) { try await ask($0) }
      attempts = tried
      first = (answer, ReviewGate.decide(call: call, answer: answer.0), model)
    } catch let error as LadderError {
      // No network, or a refused request: another model will not help.
      guard plan.escalation != nil, Self.worthAnotherModel(error.failure) else { throw error }
      attempts = error.attempts
      lastError = error
    }

    if let next = plan.escalation, first == nil || first?.decision.outcome == .inconclusive {
      do {
        let (answer, model, tried) = try await ModelLadderRunner.run(ModelLadder(primary: next, fallbacks: [], primaryRetries: 0), clock: clock) { try await ask($0) }
        attempts += tried
        return result(answer, ReviewGate.decide(call: call, answer: answer.0), model, attempts)
      } catch let error as LadderError {
        attempts += error.attempts
        lastError = LadderError(failure: error.failure, attempts: attempts, underlying: error.underlying)
      }
    }
    if let first { return result(first.answer, first.decision, first.model, attempts) }
    throw lastError ?? LadderError(failure: .fatal("no attempt"), attempts: attempts, underlying: "")
  }

  /// A failure the next model may not share.
  static func worthAnotherModel(_ failure: CloudFailure) -> Bool {
    switch failure {
    case .transient, .modelUnavailable: true
    case .offline, .fatal: false
    }
  }

  /// Runs `operation`, or throws a timeout once `timeout` has passed (the request is cancelled).
  static func withDeadline<T: Sendable>(_ timeout: Duration, _ operation: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
      group.addTask { try await operation() }
      group.addTask {
        try await Task.sleep(for: timeout)
        throw URLError(.timedOut)
      }
      defer { group.cancelAll() }
      guard let value = try await group.next() else { throw URLError(.timedOut) }
      return value
    }
  }
}

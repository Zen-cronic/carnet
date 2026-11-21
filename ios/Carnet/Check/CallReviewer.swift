import FirebaseAILogic
import Foundation

/// Asks one named cloud model for a review and returns its JSON.
protocol RefereeCalling: Sendable {
  func ask(model: String, prompt: String) async throws -> (text: String, modelVersion: String?)
}

/// Gemini in the cloud through Firebase AI Logic (cloud only: a review is the one step that needs the
/// bigger model), with the review's response schema.
struct FirebaseReferee: RefereeCalling {
  var timeout: TimeInterval = 60

  func ask(model: String, prompt: String) async throws -> (text: String, modelVersion: String?) {
    let ai = FirebaseAI.firebaseAI(backend: .googleAI())
    let generativeModel = ai.generativeModel(
      modelName: model,
      generationConfig: GenerationConfig(temperature: 0, responseMIMEType: "application/json", responseSchema: CallReviewer.schema),
      systemInstruction: ModelContent(role: "system", parts: CallReviewer.instructions),
      requestOptions: RequestOptions(timeout: timeout)
    )
    let response = try await generativeModel.generateContent(prompt)
    guard let text = response.text else { throw SceneDraft.DecodeError.empty }
    return (text, response.modelVersion)
  }
}

/// The video referee: when the learner challenges one correction, a cloud model reviews that single call
/// and the dictionary rules on the review before anything is shown (`ReviewGate`).
struct CallReviewer: Sendable {
  /// The newest model first, one retry when it is busy, then the fast model (as the listening pack does).
  static let ladder = ModelLadder(primary: "gemini-4-hydrogen", fallbacks: ["gemini-3.5-flash-lite"])

  var referee: any RefereeCalling = FirebaseReferee()
  var clock: any ClockSleeping = ContinuousClockSleeper()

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

  static func prompt(_ call: ReviewCall) -> String {
    let change: String = if call.wrong.isEmpty {
      "add « \(call.right) »"
    } else if call.right.isEmpty {
      "remove « \(call.wrong) »"
    } else {
      "« \(call.wrong) » → « \(call.right) »"
    }
    var out = "Learner's sentence: \(call.sentence)\n"
    out += "On-device correction: \(call.corrected)\n"
    out += "Challenged change: \(change)\n"
    let reasons = call.reasons + [call.explanation ?? ""].filter { !$0.isEmpty }
    out += reasons.isEmpty ? "The on-device model gave no reason." : "The on-device model's reasons: \(reasons.joined(separator: "; "))"
    return out
  }

  /// Reviews one call: the ladder of cloud models, then the dictionary gate. Throws `LadderError` when no
  /// model answered (its `failure` is `.offline` without a network).
  func review(_ call: ReviewCall) async throws -> ReviewResult {
    let start = ContinuousClock.now
    let prompt = Self.prompt(call)
    let referee = self.referee
    let (answer, model, attempts) = try await ModelLadderRunner.run(Self.ladder, clock: clock) { model in
      let reply = try await referee.ask(model: model, prompt: prompt)
      return (try RefereeAnswer.decode(reply.text), reply.modelVersion)
    }
    let decision = ReviewGate.decide(call: call, answer: answer.0)
    return ReviewResult(call: call, answer: answer.0, decision: decision, model: model, modelVersion: answer.1, attempts: attempts, milliseconds: start.millisecondsSince)
  }
}

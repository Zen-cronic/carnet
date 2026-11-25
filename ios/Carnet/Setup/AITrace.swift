import FirebasePerformance
import Foundation

/// Where a Performance Monitoring trace's values go: Firebase's `Trace`, or a recorder in the unit tests.
protocol AITraceSink: AnyObject {
  func setValue(_ value: String, forAttribute attribute: String)
  func incrementMetric(_ metricName: String, by incrementValue: Int64)
  func stop()
}

extension Trace: AITraceSink {}

/// One Firebase Performance Monitoring trace per AI call, tagged with the feature, where the answer was
/// produced and by which model. Firebase AI monitoring sees only the cloud half of the hybrid split;
/// on-device calls never reach it, so this trace is where both halves show up side by side
/// (console: Performance, Custom traces, `hybrid_inference`, filtered by attribute).
///
/// Five attributes, Firebase's limit per trace: `feature`, `inference_source`, `model`, `route`, `fallback`.
/// Counts go in metrics (`attempts`, `retries`, `tool_calls`). Remote Config `ai_traces_enabled` false
/// stops the traces; nothing else changes.
struct AITrace {
  static let name = "hybrid_inference"

  enum Feature: String, CaseIterable, Sendable {
    /// The everyday sentence check.
    case check
    /// The grammar check of a spoken (transcribed) task-2 answer in Speak.
    case speak
    /// "Why?" on one change.
    case why
    /// "Explain this line" in Listen.
    case explain
    /// The weekly plan.
    case plan
    /// The challenge review.
    case review
    /// Writing a listening pack's scenes.
    case scene
    /// Voicing one scene.
    case tts
  }

  enum Source: String, Sendable {
    case onDevice = "on_device"
    case inCloud = "in_cloud"
    case failed
  }

  /// How the call was routed, in Firebase AI Logic's terms.
  enum Route: String, Sendable {
    /// Apple's on-device model only (ONLY_ON_DEVICE).
    case onDeviceOnly = "on_device_only"
    /// Apple's model first, Gemini if it is unavailable (PREFER_ON_DEVICE).
    case hybrid
    /// Gemini first, Apple's model if the cloud call fails (PREFER_IN_CLOUD).
    case cloudFirst = "cloud_first"
    /// Gemini only (ONLY_IN_CLOUD).
    case cloudOnly = "cloud_only"
  }

  /// The `model` attribute when Apple's on-device model answered.
  static let onDeviceModel = "apple-foundation-models"

  /// On-device when the response names Apple's system model, otherwise in the cloud.
  static func source(modelVersion: String?) -> Source {
    modelVersion == SentenceChecker.onDeviceModelVersion ? .onDevice : .inCloud
  }

  /// The `model` attribute for an answer: Apple's model by a short name, a cloud model by its name.
  static func modelName(modelVersion: String?, cloudModel: String) -> String {
    source(modelVersion: modelVersion) == .onDevice ? onDeviceModel : cloudModel
  }

  /// The five attributes, pure, so tests check them without Firebase.
  static func attributes(feature: Feature, route: Route, source: Source, model: String?, fallback: Bool) -> [String: String] {
    var out = [
      "feature": feature.rawValue,
      "route": route.rawValue,
      "inference_source": source.rawValue,
      "fallback": fallback ? "yes" : "no",
    ]
    if let model, !model.isEmpty { out["model"] = String(model.prefix(100)) }
    return out
  }

  let feature: Feature
  let route: Route
  private let sink: (any AITraceSink)?

  init(feature: Feature, route: Route, sink: (any AITraceSink)?) {
    self.feature = feature
    self.route = route
    self.sink = sink
  }

  /// Starts a trace, unless traces are off or the unit tests are running.
  static func start(_ feature: Feature, route: Route) -> AITrace {
    let sink: (any AITraceSink)? = (RunContext.isTesting || !CloudModelConfig.tracesEnabled) ? nil : Performance.startTrace(name: name)
    return AITrace(feature: feature, route: route, sink: sink)
  }

  /// Stops the trace after an answer. `fallback` is true when a model other than the first one asked answered.
  func succeeded(modelVersion: String?, model: String, fallback: Bool = false, metrics: [String: Int] = [:]) {
    finish(source: Self.source(modelVersion: modelVersion), model: model, fallback: fallback, metrics: metrics)
  }

  /// Stops the trace after an answer from a cloud-only job.
  func answeredInCloud(model: String, fallback: Bool, metrics: [String: Int] = [:]) {
    finish(source: .inCloud, model: model, fallback: fallback, metrics: metrics)
  }

  /// Stops the trace after no model answered.
  func failed(model: String? = nil, metrics: [String: Int] = [:]) {
    finish(source: .failed, model: model, fallback: false, metrics: metrics)
  }

  private func finish(source: Source, model: String?, fallback: Bool, metrics: [String: Int]) {
    guard let sink else { return }
    for (k, v) in Self.attributes(feature: feature, route: route, source: source, model: model, fallback: fallback) {
      sink.setValue(v, forAttribute: k)
    }
    for (k, v) in metrics.sorted(by: { $0.key < $1.key }) where v != 0 { sink.incrementMetric(k, by: Int64(v)) }
    sink.stop()
  }
}

extension AITrace {
  /// Runs a cloud-only job down its model ladder inside one trace: the model that answered, whether it
  /// was a fallback, and how many calls it took.
  static func runLadder<T: Sendable>(
    _ feature: Feature,
    _ ladder: ModelLadder,
    clock: any ClockSleeping = ContinuousClockSleeper(),
    trace given: AITrace? = nil,
    attempt: (String) async throws -> T
  ) async throws -> (value: T, model: String, attempts: [ModelAttempt]) {
    let trace = given ?? start(feature, route: .cloudOnly)
    do {
      let r = try await ModelLadderRunner.run(ladder, clock: clock, attempt: attempt)
      trace.answeredInCloud(model: r.model, fallback: r.model != ladder.primary, metrics: ["attempts": r.attempts.count])
      return r
    } catch {
      trace.failed(model: (error as? LadderError)?.lastModel, metrics: ["attempts": (error as? LadderError)?.attempts.count ?? 0])
      throw error
    }
  }
}

extension LadderError {
  /// The model asked last, for a failed trace.
  var lastModel: String? { attempts.last?.model }
}

extension CallReviewer {
  /// The review, inside an `AITrace` (`review`, cloud only). The route itself is `review(_:)`.
  func tracedReview(_ call: ReviewCall) async throws -> ReviewResult {
    let trace = AITrace.start(.review, route: .cloudOnly)
    do {
      let result = try await review(call)
      trace.answeredInCloud(model: result.model, fallback: Self.isFallback(answeredBy: result.model, plan: plan, call: call), metrics: ["attempts": result.attempts.count])
      return result
    } catch {
      trace.failed(model: (error as? LadderError)?.lastModel, metrics: ["attempts": (error as? LadderError)?.attempts.count ?? 0])
      throw error
    }
  }

  /// Whether a model other than the first one asked answered. The first model is the plan's after
  /// `first(notBy:)`: for a correction the cloud made, the review never asks that model first, so its
  /// ladder's primary is not always the first model asked.
  static func isFallback(answeredBy model: String, plan: Plan, call: ReviewCall) -> Bool {
    model != plan.first(notBy: call.correctedBy).ladder.primary
  }
}

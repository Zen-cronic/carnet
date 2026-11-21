import Foundation
import Testing
@testable import Carnet

/// Every AI call is wrapped in one Performance Monitoring trace tagged with its feature, where it ran and
/// which model answered, so on-device calls (which AI monitoring never sees) show up next to cloud ones.
@Suite("AI traces")
struct AITraceTests {
  final class Recorder: AITraceSink, @unchecked Sendable {
    var attributes: [String: String] = [:]
    var metrics: [String: Int64] = [:]
    var stopped = 0
    func setValue(_ value: String, forAttribute attribute: String) { attributes[attribute] = value }
    func incrementMetric(_ metricName: String, by incrementValue: Int64) { metrics[metricName, default: 0] += incrementValue }
    func stop() { stopped += 1 }
  }

  struct NoSleep: ClockSleeping {
    func sleep(for duration: Duration) async throws {}
  }

  @Test func theSourceComesFromTheModelVersion() {
    #expect(AITrace.source(modelVersion: SentenceChecker.onDeviceModelVersion) == .onDevice)
    #expect(AITrace.source(modelVersion: "gemini-3.5-flash-lite-001") == .inCloud)
    #expect(AITrace.source(modelVersion: nil) == .inCloud)
    #expect(AITrace.modelName(modelVersion: SentenceChecker.onDeviceModelVersion, cloudModel: "gemini-3.5-flash-lite") == "apple-foundation-models")
    #expect(AITrace.modelName(modelVersion: "gemini-3.5-flash-lite-001", cloudModel: "gemini-3.5-flash-lite") == "gemini-3.5-flash-lite")
  }

  @Test func fiveAttributesAtMostAndTheirValues() {
    let a = AITrace.attributes(feature: .why, route: .onDeviceOnly, source: .onDevice, model: "apple-foundation-models", fallback: false)
    #expect(a == ["feature": "why", "route": "on_device_only", "inference_source": "on_device", "model": "apple-foundation-models", "fallback": "no"])
    let b = AITrace.attributes(feature: .plan, route: .cloudOnly, source: .failed, model: nil, fallback: false)
    #expect(b["model"] == nil)
    #expect(b["inference_source"] == "failed")
    for f in AITrace.Feature.allCases {
      let all = AITrace.attributes(feature: f, route: .cloudOnly, source: .inCloud, model: String(repeating: "m", count: 300), fallback: true)
      // Firebase Performance Monitoring allows 5 custom attributes per trace, names up to 40 and values up to 100 characters.
      #expect(all.count <= 5)
      #expect(all.keys.allSatisfy { $0.count <= 40 })
      #expect(all.values.allSatisfy { $0.count <= 100 && !$0.isEmpty })
    }
  }

  @Test func theFeatureNamesAreTheOnesTheConsoleIsFilteredBy() {
    #expect(AITrace.Feature.allCases.map(\.rawValue) == ["check", "speak", "why", "explain", "plan", "review", "scene", "tts"])
    #expect(AITrace.name == "hybrid_inference")
  }

  @Test func anAnswerSetsTheTagsAndMetricsAndStopsOnce() {
    let r = Recorder()
    AITrace(feature: .check, route: .hybrid, sink: r)
      .succeeded(modelVersion: "gemini-3.5-flash-lite", model: "gemini-3.5-flash-lite", fallback: true, metrics: ["tool_calls": 0, "retries": 1])
    #expect(r.attributes == ["feature": "check", "route": "hybrid", "inference_source": "in_cloud", "model": "gemini-3.5-flash-lite", "fallback": "yes"])
    #expect(r.metrics == ["retries": 1])
    #expect(r.stopped == 1)
  }

  @Test func aFailureIsTaggedFailed() {
    let r = Recorder()
    AITrace(feature: .explain, route: .onDeviceOnly, sink: r).failed()
    #expect(r.attributes["inference_source"] == "failed")
    #expect(r.attributes["feature"] == "explain")
    #expect(r.stopped == 1)
  }

  @Test func noSinkMeansNoTraceAndNoCrash() {
    AITrace(feature: .tts, route: .cloudOnly, sink: nil).answeredInCloud(model: "gemini-3.8-flash-tts", fallback: false)
    // In the unit tests start() never reaches Firebase.
    AITrace.start(.plan, route: .cloudOnly).failed()
  }

  @Test func aCloudLadderRecordsTheModelThatAnsweredAndAFallback() async throws {
    let r = Recorder()
    let ladder = ModelLadder(primary: "gemini-4-hydrogen", fallbacks: ["gemini-3.5-flash-lite"])
    let out = try await AITrace.runLadder(.plan, ladder, clock: NoSleep(), trace: AITrace(feature: .plan, route: .cloudOnly, sink: r)) { model in
      if model == "gemini-4-hydrogen" { throw NSError(domain: CloudFailure.firebaseErrorDomain, code: 429) }
      return "plan"
    }
    #expect(out.value == "plan")
    #expect(r.attributes == ["feature": "plan", "route": "cloud_only", "inference_source": "in_cloud", "model": "gemini-3.5-flash-lite", "fallback": "yes"])
    #expect(r.metrics == ["attempts": 2])
    #expect(r.stopped == 1)
  }

  @Test func aCloudLadderThatGetsNoAnswerIsTaggedFailed() async {
    let r = Recorder()
    let ladder = ModelLadder(primary: "gemini-4-hydrogen", fallbacks: [])
    await #expect(throws: LadderError.self) {
      try await AITrace.runLadder(.scene, ladder, clock: NoSleep(), trace: AITrace(feature: .scene, route: .cloudOnly, sink: r)) { _ -> String in
        throw URLError(.notConnectedToInternet)
      }
    }
    #expect(r.attributes["inference_source"] == "failed")
    #expect(r.attributes["model"] == "gemini-4-hydrogen")
    #expect(r.stopped == 1)
  }

  // Every model call in the app goes through a trace

  private var app: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Carnet") }

  private func swiftFiles() throws -> [(path: String, text: String)] {
    let e = try #require(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
    var out: [(String, String)] = []
    for case let url as URL in e where url.pathExtension == "swift" {
      out.append((String(url.path.dropFirst(app.path.count + 1)), try String(contentsOf: url, encoding: .utf8)))
    }
    return out
  }

  @Test func theSpeakTabTagsItsChecksAsSpeak() throws {
    let speak = try swiftFiles().first { $0.path == "Views/SpeakView.swift" }!.text
    #expect(speak.contains("traceFeature = .speak"))
    #expect(SentenceChecker(route: .onDeviceOnly).traceFeature == .check)
  }

  @Test func everyFileThatCallsAModelIsTraced() throws {
    // Debug-only runners (eval and content generation) are not part of the shipped app.
    let debugOnly: Set<String> = ["Listening/PackRun.swift"]
    // The review's model calls are traced by `tracedReview` (in AITrace.swift), which every product call site uses.
    let tracedElsewhere: Set<String> = ["Check/CallReviewer.swift"]
    var calling: [String] = []
    for (path, text) in try swiftFiles() where text.contains("generativeModel(") || text.contains("generativeModelSession(") {
      calling.append(path)
      if debugOnly.contains(path) || tracedElsewhere.contains(path) { continue }
      #expect(text.contains("AITrace"), "\(path) calls a model without an AITrace")
    }
    #expect(Set(calling).isSuperset(of: ["AI/SentenceChecker.swift", "Check/WhyExplainer.swift", "Listening/LineExplainer.swift", "Listening/PackCloud.swift", "Plan/WeeklyPlanner.swift", "Check/CallReviewer.swift"]))
    // The scene writer in PackCloud.swift is traced by the pack builder's ladder.
    let builder = try swiftFiles().first { $0.path == "Listening/PackBuilder.swift" }!.text
    #expect(builder.contains("AITrace.runLadder(.scene"))
  }

  @Test func noShippedCodeRunsACloudLadderOrAReviewOutsideATrace() throws {
    for (path, text) in try swiftFiles() where !path.hasPrefix("Eval/") && path != "Setup/AITrace.swift" && path != "Check/CallReviewer.swift" {
      #expect(!text.contains("ModelLadderRunner.run("), "\(path) runs a model ladder without AITrace.runLadder")
      #expect(!text.contains(".review(call)") && !text.contains("CallReviewer().review("), "\(path) reviews without tracedReview")
    }
  }
}

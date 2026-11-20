import Foundation
import Observation
import UIKit

/// Runs the bundled eval sentences through the on-device model once per tool set (by default no tools,
/// then the dictionary tools) and writes one JSON file that eval/scripts/score.ts reads.
/// Launch with `-killTestVariants tools_off,past_mistakes,past_mistakes_dict` to choose the tool sets.
@MainActor
@Observable
final class KillTestRunner {
  struct GoldFile: Decodable {
    struct Sentence: Decodable {
      let id: String
      let text: String
    }

    let sentences: [Sentence]
  }

  struct Item: Codable, Sendable {
    let id: String
    let latencyMs: Int
    let modelVersion: String?
    /// The model's answer as it came back (scored as "model alone").
    let output: ExportOutput?
    /// The answer after the dictionary ruled on its facts (scored as "checked").
    let checked: ExportOutput?
    /// What the check screen shows: its corrected sentence, and one entry per card (scored as "shown").
    let shown: ExportOutput?
    /// What the dictionary did with each fact.
    let check: CheckReport?
    let retried: Bool
    let toolCalls: [ToolCallRecord]
    let error: String?
  }

  struct Run: Codable, Sendable {
    let mode: String
    let route: String
    let model: String
    let device: String
    let startedAt: String
    var items: [Item]
  }

  struct Export: Codable, Sendable {
    let app: String
    let device: String
    let os: String
    let onDeviceAvailability: String
    let createdAt: String
    let runs: [Run]
  }

  var isRunning = false
  var status = "Ready"
  var progress: (done: Int, total: Int) = (0, 0)
  var lastExportURL: URL?
  var summary: [String] = []

  private let route: SentenceChecker.Route = .onDeviceOnly

  /// Tool sets to run, in order, by export name (see SentenceChecker.Tools.byExportName).
  static var variants: [(name: String, tools: SentenceChecker.Tools)] {
    let args = ProcessInfo.processInfo.arguments
    var names = ["tools_off", "tools_on"]
    if let i = args.firstIndex(of: "-killTestVariants"), i + 1 < args.count {
      names = args[i + 1].split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
    }
    return names.compactMap { name in SentenceChecker.Tools.byExportName[name].map { (name, $0) } }
  }

  func run() async {
    guard !isRunning else { return }
    isRunning = true
    // The on-device model only runs while the app is in front, so keep the screen on for the whole run.
    UIApplication.shared.isIdleTimerDisabled = true
    defer {
      isRunning = false
      UIApplication.shared.isIdleTimerDisabled = false
    }
    summary = []
    let sentences: [GoldFile.Sentence]
    do {
      guard let url = Bundle.main.url(forResource: "sentences", withExtension: "json") else {
        status = "sentences.json is missing from the bundle"
        return
      }
      sentences = try JSONDecoder().decode(GoldFile.self, from: Data(contentsOf: url)).sentences
    } catch {
      status = "Could not read sentences: \(error.localizedDescription)"
      return
    }

    let device = Self.deviceDescription
    let iso = ISO8601DateFormatter()
    var runs: [Run] = []
    let variants = Self.variants
    progress = (0, sentences.count * variants.count)
    for (mode, tools) in variants {
      var run = Run(mode: mode, route: route.rawValue, model: "apple-foundation-models (via Firebase AI Logic)", device: device, startedAt: iso.string(from: .now), items: [])
      let checker = SentenceChecker(route: route, tools: tools)
      for s in sentences {
        status = "\(mode): \(s.id)"
        let clock = ContinuousClock()
        let start = clock.now
        do {
          let out = try await checker.check(s.text)
          let screen = CheckPresentation(input: s.text, checked: out.checked, report: out.report)
          run.items.append(Item(id: s.id, latencyMs: Self.ms(out.latency), modelVersion: out.modelVersion, output: ExportOutput(out.result), checked: ExportOutput(out.checked), shown: ExportOutput(screen), check: out.report, retried: out.retried, toolCalls: out.toolCalls, error: nil))
        } catch {
          run.items.append(Item(id: s.id, latencyMs: Self.ms(clock.now - start), modelVersion: nil, output: nil, checked: nil, shown: nil, check: nil, retried: false, toolCalls: [], error: String(describing: error)))
        }
        progress.done += 1
      }
      let failed = run.items.filter { $0.error != nil }.count
      let lat = run.items.filter { $0.error == nil }.map(\.latencyMs).sorted()
      let median = lat.isEmpty ? 0 : lat[lat.count / 2]
      summary.append("\(mode): \(run.items.count - failed)/\(run.items.count) answered, median \(median) ms")
      runs.append(run)
    }

    let export = Export(
      app: "Carnet \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")",
      device: device,
      os: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
      onDeviceAvailability: SentenceChecker.onDeviceAvailability,
      createdAt: iso.string(from: .now),
      runs: runs
    )
    do {
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
      let stamp = iso.string(from: .now).replacingOccurrences(of: ":", with: "-")
      let url = URL.documentsDirectory.appending(path: "killtest-\(stamp).json")
      try encoder.encode(export).write(to: url)
      lastExportURL = url
      status = "Done. Saved \(url.lastPathComponent)"
      print("KILLTEST_DONE \(url.path)")
    } catch {
      status = "Could not save results: \(error.localizedDescription)"
    }
  }

  private static func ms(_ d: Duration) -> Int {
    Int(d.components.seconds * 1000) + Int(d.components.attoseconds / 1_000_000_000_000_000)
  }

  static var deviceDescription: String {
    var info = utsname()
    uname(&info)
    let machine = withUnsafeBytes(of: &info.machine) { raw in
      String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
    }
    #if targetEnvironment(simulator)
      return "Simulator (\(UIDevice.current.model), host \(machine))"
    #else
      return "\(UIDevice.current.model) \(machine)"
    #endif
  }
}

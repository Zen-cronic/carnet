#if DEBUG
  import FirebaseAILogic
  import SwiftUI

  /// Debug-only cloud runs started from the command line (Simulator), with a JSON report in Documents.
  ///
  /// - `-cloudPing YES`: one tiny text call to check that the configured project and App Check accept the app.
  /// - `-generatePacks N`: checks the same way, then makes N listening packs, one per theme in `PackTheme.all`
  ///   (or the themes listed in `-packThemes a,b,c`, where `default` is the everyday set with no theme),
  ///   keeping the speech model's WAV files.
  enum PackRun {
    static let pingModel = "gemini-3.5-flash-lite"

    static var isRequested: Bool {
      let d = UserDefaults.standard
      return d.bool(forKey: "cloudPing") || d.integer(forKey: "generatePacks") > 0
    }

    /// Name for the everyday set in `-packThemes`; nil in the returned list.
    static let defaultSetName = "default"

    static func themes(count: Int, listed: String?) -> [PackTheme?] {
      let named: [PackTheme?] = (listed ?? "").split(separator: ",").compactMap { part in
        let id = String(part).trimmingCharacters(in: .whitespaces)
        if id == defaultSetName { return .some(nil) }
        return PackTheme.named(id).map { .some($0) }
      }
      return Array((named.isEmpty ? PackTheme.all.map { .some($0) } : named).prefix(max(0, count)))
    }
  }

  struct PackRunReport: Codable {
    struct Ping: Codable {
      var model: String
      /// "ok" or a short failure label ("http 403", "timeout", ...).
      var outcome: String
      var milliseconds: Int
      var servedVersion: String?
      var detail: String?
    }

    struct Entry: Codable {
      var theme: String
      var packID: String?
      var error: String?
      var wallMilliseconds: Int
      var writerModel: String?
      var usedFallback: Bool?
      var attempts: [ModelAttempt]
      var voiceModel: String?
      var languageCode: String?
      var voiceCalls: Int
      var voiceFailures: Int
      var voiceMilliseconds: Int
      var scenes: Int
      var voicedScenes: Int
      var audioBytes: Int
      var sourceAudioBytes: Int
      var audioSeconds: Double
      var notes: [String]
    }

    var project: String?
    var startedAt: Date
    /// Whether the calls carried limited-use App Check tokens (`AppCheckConfig.limitedUse`).
    var limitedUseAppCheckTokens: Bool?
    var ping: Ping?
    var packs: [Entry] = []
  }

  @MainActor
  @Observable
  final class PackRunner {
    private(set) var lines: [String] = []
    private(set) var finished = false
    private var report = PackRunReport(
      project: FirebaseSetup.currentProjectID, startedAt: Date(), limitedUseAppCheckTokens: AppCheckConfig.limitedUse
    )
    private let file: URL

    init() {
      let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
      let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
      file = docs.appendingPathComponent("packrun-\(stamp).json")
    }

    func run() async {
      let d = UserDefaults.standard
      say("Project \(report.project ?? "none"), limited-use App Check tokens \(AppCheckConfig.limitedUse ? "on" : "off")")
      let pingOK = await ping()
      let count = d.integer(forKey: "generatePacks")
      if count > 0, pingOK {
        let themes = PackRun.themes(count: count, listed: d.string(forKey: "packThemes"))
        for (i, theme) in themes.enumerated() {
          if i > 0 { try? await Task.sleep(for: .seconds(20)) }
          await make(theme)
        }
      } else if count > 0 {
        say("Not generating: the test call failed.")
      }
      finished = true
      say("Done. Saved \(file.lastPathComponent)")
    }

    private func ping() async -> Bool {
      guard let ai = try? await AppCheckConfig.cloudAI() else {
        report.ping = .init(model: PackRun.pingModel, outcome: "offline", milliseconds: 0, servedVersion: nil, detail: "not signed in")
        save()
        say("Ping \(PackRun.pingModel): not signed in")
        return false
      }
      let model = ai.generativeModel(
        modelName: PackRun.pingModel,
        generationConfig: GenerationConfig(maxOutputTokens: 16),
        requestOptions: RequestOptions(timeout: 30)
      )
      let start = ContinuousClock.now
      do {
        let r = try await model.generateContent("Réponds par un seul mot : bonjour.")
        report.ping = .init(model: PackRun.pingModel, outcome: "ok", milliseconds: start.millisecondsSince,
                            servedVersion: r.modelVersion, detail: r.text.map { String($0.prefix(40)) })
      } catch {
        let failure = CloudFailure.classify(error)
        report.ping = .init(model: PackRun.pingModel, outcome: failure.label, milliseconds: start.millisecondsSince,
                            servedVersion: nil, detail: String(String(describing: error).prefix(240)))
      }
      save()
      say("Ping \(PackRun.pingModel): \(report.ping!.outcome) in \(report.ping!.milliseconds) ms")
      return report.ping?.outcome == "ok"
    }

    private func make(_ theme: PackTheme?) async {
      let label = theme?.id ?? PackRun.defaultSetName
      say("Pack \(label): writing…")
      var builder = PackBuilder()
      builder.theme = theme
      builder.keepOriginalWAV = true
      let start = ContinuousClock.now
      do {
        let pack = try await builder.build()
        let audio = pack.scenes.compactMap(\.audio)
        report.packs.append(.init(
          theme: label, packID: pack.id, error: nil, wallMilliseconds: start.millisecondsSince,
          writerModel: pack.writer.model, usedFallback: pack.writer.usedFallback, attempts: pack.writer.attempts,
          voiceModel: pack.voice.model, languageCode: pack.voice.languageCode, voiceCalls: pack.voice.calls,
          voiceFailures: pack.voice.failures, voiceMilliseconds: pack.voice.totalMilliseconds,
          scenes: pack.scenes.count, voicedScenes: audio.count, audioBytes: audio.reduce(0) { $0 + $1.bytes },
          sourceAudioBytes: audio.reduce(0) { $0 + $1.sourceBytes }, audioSeconds: audio.reduce(0) { $0 + $1.seconds },
          notes: pack.checks.notes
        ))
        say("Pack \(pack.id): \(pack.writer.model)\(pack.writer.usedFallback ? " (fallback)" : ""), \(audio.count)/\(pack.scenes.count) voiced")
      } catch {
        let attempts = (error as? LadderError)?.attempts ?? []
        report.packs.append(.init(
          theme: label, packID: nil, error: String(String(describing: error).prefix(600)), wallMilliseconds: start.millisecondsSince,
          writerModel: nil, usedFallback: nil, attempts: attempts, voiceModel: nil, languageCode: nil, voiceCalls: 0,
          voiceFailures: 0, voiceMilliseconds: 0, scenes: 0, voicedScenes: 0, audioBytes: 0, sourceAudioBytes: 0,
          audioSeconds: 0, notes: []
        ))
        say("Pack \(label) failed: \(error)")
      }
      save()
    }

    private func save() {
      try? PackStore.encoder.encode(report).write(to: file, options: .atomic)
    }

    private func say(_ s: String) {
      lines.append(s)
      print("[packrun] \(s)")
    }
  }

  struct PackRunView: View {
    @State private var runner = PackRunner()

    var body: some View {
      List(Array(runner.lines.enumerated()), id: \.offset) { _, line in
        Text(line).font(.caption.monospaced())
      }
      .overlay(alignment: .bottom) {
        if !runner.finished { ProgressView().padding() }
      }
      .task { await runner.run() }
    }
  }
#endif

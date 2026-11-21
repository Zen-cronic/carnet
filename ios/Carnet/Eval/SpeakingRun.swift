#if DEBUG
  import AVFoundation
  import SwiftUI

  /// The pre-registered dictation measurement (eval/prereg/speaking-2026-11-21.md), started with
  /// `-runSpeakingTest`. Reads `Documents/speaking/cases.json` (a copy of eval/speaking/questions.json)
  /// and `Documents/speaking/audio/<voice>/<id>.wav`, feeds each clip to each on-device engine in
  /// 100 ms buffers at real-time pace (as a microphone would), and writes `Documents/speaking-<time>.json`
  /// for `npm run eval:score-speaking`. The engines are the same `SpeechEngines` the Speak tab uses.
  enum SpeakingRun {
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains("-runSpeakingTest") }

    static var folder: URL { URL.documentsDirectory.appending(path: "speaking") }

    struct CaseFile: Decodable {
      struct Question: Decodable {
        let id: String
        let text: String
      }

      let questions: [Question]
    }

    struct Part: Encodable {
      let engine: String
      let locale: String
      let voice: String
      let unavailable: String?
      let installedBefore: Bool
      let downloaded: Bool
      let clips: [ClipFeeder.ClipResult]
    }

    struct Report: Encodable {
      let device: String
      let system: String
      let startedAt: String
      let speechAuthorized: Bool
      let availability: [SpeechAvailability]
      let parts: [Part]
    }

    static let engines: [SpeechEngineKind] = [.dictation, .transcriber, .legacy]
    static let locales = ["fr-CA", "fr-FR"]
    static let voices = ["amelie", "thomas"]

    @MainActor
    static func run(log: @escaping @MainActor (String) -> Void) async -> URL? {
      let started = Date()
      let authorized = await SpeechEngines.requestAuthorization()
      log("Speech recognition allowed: \(authorized)")
      guard let file = try? JSONDecoder().decode(CaseFile.self, from: Data(contentsOf: folder.appending(path: "cases.json"))) else {
        log("Missing Documents/speaking/cases.json")
        return nil
      }
      var availability: [SpeechAvailability] = []
      var parts: [Part] = []
      for engine in engines {
        for locale in locales {
          let before = await SpeechEngines.availability(engine, locale: locale)
          availability.append(before)
          log("\(engine.rawValue) \(locale): \(before.detail)")
          var downloaded = false
          var unavailable: String?
          if !before.supported {
            unavailable = before.detail
          } else if !before.installed {
            if engine == .legacy {
              unavailable = "no on-device recognition (\(before.detail))"
            } else {
              log("Installing the \(locale) model for \(engine.rawValue)…")
              do {
                try await SpeechEngines.install(engine, locale: locale)
                downloaded = true
                let after = await SpeechEngines.availability(engine, locale: locale)
                availability.append(after)
                if !after.installed { unavailable = "install finished but not installed (\(after.detail))" }
              } catch {
                unavailable = "install failed: \(error)"
              }
            }
          }
          if unavailable == nil, engine != .legacy {
            log("Formats: \(await SpeechEngines.diagnostics(engine, locale: locale))")
          }
          for voice in voices {
            if let unavailable {
              parts.append(Part(engine: engine.rawValue, locale: locale, voice: voice, unavailable: unavailable, installedBefore: before.installed, downloaded: downloaded, clips: []))
              continue
            }
            var clips: [ClipFeeder.ClipResult] = []
            for q in file.questions {
              let url = folder.appending(path: "audio/\(voice)/\(q.id).wav")
              let clip = await ClipFeeder.measure(engine: engine, locale: locale, id: q.id, url: url)
              log("\(engine.rawValue) \(locale) \(voice) \(q.id) \(clip.latencyMs.map { "\($0) ms" } ?? "-") \(clip.error ?? clip.transcript)")
              clips.append(clip)
            }
            parts.append(Part(engine: engine.rawValue, locale: locale, voice: voice, unavailable: nil, installedBefore: before.installed, downloaded: downloaded, clips: clips))
          }
        }
      }
      let stamp = ISO8601DateFormatter().string(from: started).replacingOccurrences(of: ":", with: "-")
      let report = Report(
        device: UIDevice.current.model + (ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"].map { " (Simulator: \($0))" } ?? ""),
        system: "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
        startedAt: ISO8601DateFormatter().string(from: started),
        speechAuthorized: authorized,
        availability: availability,
        parts: parts
      )
      let out = URL.documentsDirectory.appending(path: "speaking-\(stamp).json")
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
      do {
        try encoder.encode(report).write(to: out)
        log("Done. Saved \(out.lastPathComponent)")
        return out
      } catch {
        log("Could not save: \(error)")
        return nil
      }
    }
  }

  /// The measurement's log while it runs.
  struct SpeakingRunView: View {
    @State private var lines: [String] = []

    var body: some View {
      ScrollView {
        VStack(alignment: .leading, spacing: 4) {
          Text("Dictation measurement").font(.headline)
          ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
            Text(line).font(.caption.monospaced())
          }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .task {
        UIApplication.shared.isIdleTimerDisabled = true
        _ = await SpeakingRun.run { line in
          print("SpeakingRun: \(line)")
          lines.append(line)
        }
      }
    }
  }
#endif

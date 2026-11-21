// The dictation measurement on the Mac (eval/prereg/speaking-2026-11-21.md, amendment 1).
// Same engines and clip feeder as the app; built and run by eval/speaking/host/run.sh.
import AVFoundation
import Foundation
import Speech

struct Question: Decodable { let id: String; let text: String }
struct QuestionFile: Decodable { let questions: [Question] }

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

let args = CommandLine.arguments

// `--transcribe <engine> <locale> <file.wav>`: one clip, printed as {text, words} JSON (a screenshot fixture).
if args.count == 5, args[1] == "--transcribe", let engine = SpeechEngineKind(rawValue: args[2]) {
  let clip = await ClipFeeder.measure(engine: engine, locale: args[3], id: "clip", url: URL(fileURLWithPath: args[4]))
  struct Fixture: Encodable { let text: String; let words: [HeardWord]; let engine: String; let locale: String; let latencyMs: Int? }
  let encoder = JSONEncoder()
  encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
  print(String(decoding: try encoder.encode(Fixture(text: clip.transcript, words: clip.words, engine: engine.rawValue, locale: args[3], latencyMs: clip.latencyMs)), as: UTF8.self))
  if let error = clip.error { FileHandle.standardError.write(Data((error + "\n").utf8)) }
  exit(0)
}
let root = URL(fileURLWithPath: args[1])
let outDir = URL(fileURLWithPath: args[2])
let file = try JSONDecoder().decode(QuestionFile.self, from: Data(contentsOf: root.appending(path: "questions.json")))
let engines: [SpeechEngineKind] = [.dictation, .transcriber, .legacy]
let locales = ["fr-CA", "fr-FR"]
let voices = ["amelie", "thomas"]

func log(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }

let started = Date()
// No prompt: the tool uses a permission only if the Mac already gave it.
let authorized = SFSpeechRecognizer.authorizationStatus() == .authorized
log("SFSpeechRecognizer authorized: \(authorized) (status \(SFSpeechRecognizer.authorizationStatus().rawValue))")
var availability: [SpeechAvailability] = []
var parts: [Part] = []
for engine in engines {
  for locale in locales {
    let before = await SpeechEngines.availability(engine, locale: locale)
    availability.append(before)
    log("\(engine.rawValue) \(locale): \(before.detail)")
    var downloaded = false
    var unavailable: String?
    if engine == .legacy, !authorized {
      unavailable = "not authorized on the Mac"
    } else if !before.supported {
      unavailable = before.detail
    } else if !before.installed {
      if engine == .legacy {
        unavailable = "no on-device recognition (\(before.detail))"
      } else {
        log("Installing \(locale) for \(engine.rawValue)…")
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
    if unavailable == nil, engine != .legacy { log("Formats: \(await SpeechEngines.diagnostics(engine, locale: locale))") }
    for voice in voices {
      if let unavailable {
        parts.append(Part(engine: engine.rawValue, locale: locale, voice: voice, unavailable: unavailable, installedBefore: before.installed, downloaded: downloaded, clips: []))
        continue
      }
      var clips: [ClipFeeder.ClipResult] = []
      for q in file.questions {
        let clip = await ClipFeeder.measure(engine: engine, locale: locale, id: q.id, url: root.appending(path: "audio/\(voice)/\(q.id).wav"))
        log("\(engine.rawValue) \(locale) \(voice) \(q.id) \(clip.latencyMs.map { "\($0) ms" } ?? "-") \(clip.error ?? clip.transcript)")
        clips.append(clip)
      }
      parts.append(Part(engine: engine.rawValue, locale: locale, voice: voice, unavailable: nil, installedBefore: before.installed, downloaded: downloaded, clips: clips))
    }
  }
}
let info = ProcessInfo.processInfo
var size = 0
sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
var chip = [CChar](repeating: 0, count: size)
sysctlbyname("machdep.cpu.brand_string", &chip, &size, nil, 0)
let report = Report(
  device: "Mac (\(String(decoding: chip.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)))",
  system: "macOS \(info.operatingSystemVersion.majorVersion).\(info.operatingSystemVersion.minorVersion).\(info.operatingSystemVersion.patchVersion)",
  startedAt: ISO8601DateFormatter().string(from: started),
  speechAuthorized: authorized,
  availability: availability,
  parts: parts
)
let stamp = ISO8601DateFormatter().string(from: started).replacingOccurrences(of: ":", with: "-")
let out = outDir.appending(path: "speaking-mac-\(stamp).json")
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
try encoder.encode(report).write(to: out)
log("Done. Saved \(out.path)")

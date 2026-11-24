import Foundation

/// Makes one listening pack while online: a cloud model writes the scenes, code reviews them,
/// the speech model voices each one, and everything is saved for offline use.
///
/// Call budget per pack: the scene writer makes at most `ladder.maxCalls` calls (3), and speech makes
/// one call per scene plus one spare (used for a rejected locale, a busy server or a rate limit).
struct PackBuilder: Sendable {
  static let requestedLanguageCode = "fr-CA"
  /// Used only if the speech model rejects fr-CA; the pack is then labelled fr-FR.
  static let fallbackLanguageCode = "fr-FR"
  static let defaultSceneCount = 6

  var writer: any SceneWriting = FirebaseSceneWriter()
  var speech: any SpeechMaking = FirebaseSpeechMaker()
  /// The speech model, read once (Remote Config `tts_model`) when the builder is made. Every scene is
  /// voiced with it and the manifest names it, so a value published mid-build can't split the pack.
  var speechModelName = FirebaseSpeechMaker.model
  var store: PackStore = .standard
  var ladder: ModelLadder = .sceneWriter
  var clock: any ClockSleeping = ContinuousClockSleeper()
  var sceneCount = defaultSceneCount
  /// The situations to write about; nil uses the default everyday set.
  var theme: PackTheme?
  /// The Firebase project the cloud calls go through, saved in the manifest.
  var project: String? = FirebaseSetup.currentProjectID
  var speechSpareCalls = 1
  var rateLimitWait: Duration = .seconds(30)
  /// Also keep the WAV files as the speech model returned them (next to the store, not in the pack).
  var keepOriginalWAV = false
  var now: @Sendable () -> Date = { Date() }

  enum Stage: Sendable, Equatable {
    case writing(model: String)
    case reviewing
    case voicing(scene: Int, of: Int)
    case saving
  }

  func build(progress: @escaping @Sendable (Stage) -> Void = { _ in }) async throws -> ListeningPack {
    // Whole seconds, so the manifest (ISO 8601) reads back exactly what was written.
    let created = Date(timeIntervalSince1970: now().timeIntervalSince1970.rounded(.down))
    let week = Self.weekLabel(created)
    let prompt = SceneDraft.prompt(sceneCount: sceneCount, week: week, theme: theme)

    // 1. Write the scenes in the cloud, down the model ladder.
    let written = try await AITrace.runLadder(.scene, ladder, clock: clock) { model in
      progress(.writing(model: model))
      let answer = try await writer.write(model: model, prompt: prompt)
      return (try SceneDraft.decode(answer.text), answer.servedVersion)
    }

    // 2. Code review: keep only what code can stand behind.
    progress(.reviewing)
    let cleaned = PackValidator.clean(written.value.0)
    var scenes = cleaned.scenes
    var checks = cleaned.checks
    guard !scenes.isEmpty else {
      throw SceneDraft.DecodeError.noScenes("\(written.value.0.scenes.count) drafted; " + checks.notes.prefix(4).joined(separator: " | "))
    }
    let voices = VoicePicker.voices(for: cleaned.voices)

    let id = "week-" + Self.idFormatter.string(from: created) + (theme.map { "-" + $0.id } ?? "")
    let dir = store.folder(for: id)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let originals = store.root.deletingLastPathComponent().appendingPathComponent("ListeningOriginals/\(id)", isDirectory: true)
    if keepOriginalWAV { try FileManager.default.createDirectory(at: originals, withIntermediateDirectories: true) }

    // 3. Voice each scene.
    var language = Self.requestedLanguageCode
    var spare = speechSpareCalls
    var calls = 0, failures = 0, speechMs = 0
    var offline = false
    for i in scenes.indices {
      if offline { failures += 1; continue }
      progress(.voicing(scene: i + 1, of: scenes.count))
      var done = false
      while !done {
        let start = ContinuousClock.now
        calls += 1
        do {
          let answer = try await speech.speak(scenes[i].transcript, model: speechModelName, voiceName: voices[i], languageCode: language)
          let ms = start.millisecondsSince
          speechMs += ms
          let wav = AudioFiles.wavData(from: answer.data, mimeType: answer.mimeType)
          scenes[i].audio = try saveAudio(wav, sceneID: scenes[i].id, in: dir, originals: keepOriginalWAV ? originals : nil,
                                          voice: voices[i], language: language, milliseconds: ms)
          done = true
        } catch {
          speechMs += start.millisecondsSince
          let failure = CloudFailure.classify(error)
          let rejectedLocale = language == Self.requestedLanguageCode && failure == .modelUnavailable("http 400")
          if case .offline = failure {
            offline = true
          } else if spare > 0, rejectedLocale {
            spare -= 1
            language = Self.fallbackLanguageCode
            checks.notes.append("Speech: \(Self.requestedLanguageCode) was rejected (\(failure.label)); used \(language).")
            continue
          } else if spare > 0, case .transient = failure {
            spare -= 1
            checks.notes.append("Speech: scene \(i + 1) retried once (\(failure.label)).")
            try await clock.sleep(for: ladder.backoff)
            continue
          } else if spare > 0, failure == .modelUnavailable("http 429") {
            spare -= 1
            checks.notes.append("Speech: scene \(i + 1) hit the rate limit; waited and retried once.")
            try await clock.sleep(for: rateLimitWait)
            continue
          }
          failures += 1
          checks.notes.append("Speech: scene \(i + 1) not voiced (\(failure.label)).")
          done = true
        }
      }
    }

    // 4. Save the manifest.
    progress(.saving)
    let pack = ListeningPack(
      format: ListeningPack.currentFormat,
      id: id,
      title: written.value.0.title.isEmpty ? "Listening, \(week)" : written.value.0.title,
      createdAt: created,
      theme: theme?.id,
      writer: WriterProvenance(model: written.model, requestedModel: ladder.primary, servedVersion: written.value.1,
                               attempts: written.attempts, project: project),
      voice: VoiceProvenance(model: speechModelName, requestedLanguageCode: Self.requestedLanguageCode, languageCode: language,
                             calls: calls, failures: failures, totalMilliseconds: speechMs),
      checks: checks,
      scenes: scenes
    )
    try store.writeManifest(pack)
    return pack
  }

  private func saveAudio(_ wav: Data, sceneID: String, in dir: URL, originals: URL?, voice: String, language: String, milliseconds: Int) throws -> SceneAudio {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).wav")
    try wav.write(to: tmp)
    defer { try? FileManager.default.removeItem(at: tmp) }
    if let originals { try? wav.write(to: originals.appendingPathComponent("\(sceneID).wav")) }
    let m4a = dir.appendingPathComponent("\(sceneID).m4a")
    do {
      let seconds = try AudioFiles.compress(wavAt: tmp, to: m4a)
      let bytes = (try? FileManager.default.attributesOfItem(atPath: m4a.path)[.size] as? Int) ?? 0
      return SceneAudio(file: m4a.lastPathComponent, voiceName: voice, languageCode: language, seconds: seconds,
                        bytes: bytes, sourceBytes: wav.count, milliseconds: milliseconds)
    } catch {
      // Keep the WAV if compression is not available.
      let file = dir.appendingPathComponent("\(sceneID).wav")
      try wav.write(to: file)
      return SceneAudio(file: file.lastPathComponent, voiceName: voice, languageCode: language,
                        seconds: AudioFiles.duration(of: file) ?? 0, bytes: wav.count, sourceBytes: wav.count, milliseconds: milliseconds)
    }
  }

  static let idFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd-HHmm"
    return f
  }()

  static func weekLabel(_ date: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "'week of' MMMM d, yyyy"
    return f.string(from: date)
  }
}

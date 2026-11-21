@preconcurrency import AVFoundation
import Foundation
import Speech

/// One word the speech model heard, with when it was said (seconds from the start of the recording).
struct HeardWord: Equatable, Sendable, Codable {
  let text: String
  let start: Double
  let end: Double
}

/// What the speech model heard: the text and, when the engine gives them, word timings.
struct Heard: Equatable, Sendable {
  var text: String
  var words: [HeardWord]
}

/// Apple's on-device speech engines Carnet can use. All three run on the iPhone; none sends audio away.
enum SpeechEngineKind: String, CaseIterable, Sendable, Codable {
  /// `DictationTranscriber` (iOS 26): the dictation model, with punctuation.
  case dictation = "dictation_transcriber"
  /// `SpeechTranscriber` (iOS 26): the general transcriber.
  case transcriber = "speech_transcriber"
  /// `SFSpeechRecognizer` with on-device recognition required.
  case legacy = "sf_speech_recognizer"
}

/// A recognition in progress: audio buffers go in, partial text comes out, the final text at the end.
protocol SpeechSession: AnyObject, Sendable {
  func append(_ buffer: AVAudioPCMBuffer)
  /// Ends the audio and waits for the final text.
  func finish() async throws -> Heard
  /// Stops without waiting for a result.
  func cancel()
}

enum SpeechEngineError: Error, CustomStringConvertible {
  case unsupportedLocale(String)
  case notOnDevice(String)
  case notAuthorized
  case noAudioFormat
  case timedOut

  var description: String {
    switch self {
    case let .unsupportedLocale(l): "unsupported locale \(l)"
    case let .notOnDevice(l): "no on-device model for \(l)"
    case .notAuthorized: "speech recognition not allowed"
    case .noAudioFormat: "no audio format"
    case .timedOut: "timed out"
    }
  }
}

/// Whether an engine can run a locale on this iPhone, and what it needs first.
struct SpeechAvailability: Equatable, Sendable, Codable {
  let engine: SpeechEngineKind
  let locale: String
  /// The engine has a model for this language at all.
  let supported: Bool
  /// The model is on this iPhone now, so recognition works offline.
  let installed: Bool
  /// What the engine said, in its own terms (for the measurement log).
  let detail: String
}

enum SpeechEngines {
  /// Whether `kind` can run `locale` on-device now.
  static func availability(_ kind: SpeechEngineKind, locale id: String) async -> SpeechAvailability {
    let locale = Locale(identifier: id)
    switch kind {
    case .legacy:
      guard let recognizer = SFSpeechRecognizer(locale: locale) else {
        return .init(engine: kind, locale: id, supported: false, installed: false, detail: "no recognizer for this locale")
      }
      let onDevice = recognizer.supportsOnDeviceRecognition
      return .init(engine: kind, locale: id, supported: true, installed: onDevice, detail: "supportsOnDeviceRecognition=\(onDevice) isAvailable=\(recognizer.isAvailable)")
    case .dictation:
      guard let match = await DictationTranscriber.supportedLocale(equivalentTo: locale) else {
        return .init(engine: kind, locale: id, supported: false, installed: false, detail: "not in supportedLocales")
      }
      let module = dictationModule(match)
      let status = await AssetInventory.status(forModules: [module])
      return .init(engine: kind, locale: id, supported: status != .unsupported, installed: status == .installed, detail: "locale=\(match.identifier) assets=\(status)")
    case .transcriber:
      guard SpeechTranscriber.isAvailable else {
        return .init(engine: kind, locale: id, supported: false, installed: false, detail: "SpeechTranscriber.isAvailable=false")
      }
      guard let match = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
        return .init(engine: kind, locale: id, supported: false, installed: false, detail: "not in supportedLocales")
      }
      let module = transcriberModule(match)
      let status = await AssetInventory.status(forModules: [module])
      return .init(engine: kind, locale: id, supported: status != .unsupported, installed: status == .installed, detail: "locale=\(match.identifier) assets=\(status)")
    }
  }

  /// Downloads the on-device model when it is supported but not on the iPhone yet (needs a connection once).
  static func install(_ kind: SpeechEngineKind, locale id: String) async throws {
    let locale = Locale(identifier: id)
    let module: any SpeechModule
    switch kind {
    case .legacy:
      return
    case .dictation:
      guard let match = await DictationTranscriber.supportedLocale(equivalentTo: locale) else { throw SpeechEngineError.unsupportedLocale(id) }
      module = dictationModule(match)
    case .transcriber:
      guard let match = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else { throw SpeechEngineError.unsupportedLocale(id) }
      module = transcriberModule(match)
    }
    // The analyzer keeps a few languages ready at once; this one is asked for by name.
    _ = try? await AssetInventory.reserve(locale: locale)
    if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
      try await request.downloadAndInstall()
    }
  }

  /// Asks once for speech recognition. The iOS 26 transcribers run without it; `SFSpeechRecognizer` needs it.
  static func requestAuthorization() async -> Bool {
    let status = SFSpeechRecognizer.authorizationStatus()
    if status == .authorized { return true }
    if status != .notDetermined { return false }
    return await withCheckedContinuation { done in
      SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) }
    }
  }

  /// Starts a recognition for audio in `format`. `onPartial` gets the text so far, on any thread.
  static func start(
    _ kind: SpeechEngineKind,
    locale id: String,
    format: AVAudioFormat,
    onPartial: @escaping @Sendable (String) -> Void = { _ in }
  ) async throws -> any SpeechSession {
    let locale = Locale(identifier: id)
    switch kind {
    case .legacy:
      guard let recognizer = SFSpeechRecognizer(locale: locale) else { throw SpeechEngineError.unsupportedLocale(id) }
      guard recognizer.supportsOnDeviceRecognition else { throw SpeechEngineError.notOnDevice(id) }
      return LegacySession(recognizer: recognizer, onPartial: onPartial)
    case .dictation:
      guard let match = await DictationTranscriber.supportedLocale(equivalentTo: locale) else { throw SpeechEngineError.unsupportedLocale(id) }
      let module = dictationModule(match)
      let results = module.results
      return try await AnalyzerSession.start(module: module, inputFormat: format) { sink in
        for try await r in results { sink(r.text, r.isFinal) }
      } onPartial: { onPartial($0) }
    case .transcriber:
      guard let match = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else { throw SpeechEngineError.unsupportedLocale(id) }
      let module = transcriberModule(match)
      let results = module.results
      return try await AnalyzerSession.start(module: module, inputFormat: format) { sink in
        for try await r in results { sink(r.text, r.isFinal) }
      } onPartial: { onPartial($0) }
    }
  }

  /// The audio formats a module says it takes, for when the analyzer names no best one.
  static func formats(_ module: any SpeechModule) async -> [AVAudioFormat] {
    if let m = module as? DictationTranscriber { return await m.availableCompatibleAudioFormats }
    if let m = module as? SpeechTranscriber { return await m.availableCompatibleAudioFormats }
    return []
  }

  /// Dictation with punctuation, partial results while speaking, and word timings.
  static func dictationModule(_ locale: Locale) -> DictationTranscriber {
    DictationTranscriber(locale: locale, contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [.volatileResults], attributeOptions: [.audioTimeRange])
  }

  static func transcriberModule(_ locale: Locale) -> SpeechTranscriber {
    SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults], attributeOptions: [.audioTimeRange])
  }

  /// Words and their times from a result's attributed text. A run with several words shares its time evenly.
  static func words(in text: AttributedString, offset: Double = 0) -> [HeardWord] {
    var out: [HeardWord] = []
    for run in text.runs {
      guard let range = run[AttributeScopes.SpeechAttributes.TimeRangeAttribute.self] else { continue }
      let pieces = String(text[run.range].characters).split(whereSeparator: \.isWhitespace).map(String.init)
      guard !pieces.isEmpty else { continue }
      let start = range.start.seconds + offset
      let step = range.duration.seconds / Double(pieces.count)
      for (i, piece) in pieces.enumerated() {
        out.append(HeardWord(text: piece, start: start + step * Double(i), end: start + step * Double(i + 1)))
      }
    }
    return out
  }
}

/// A `DictationTranscriber` or `SpeechTranscriber` behind `SpeechAnalyzer`, fed buffers as they arrive.
final class AnalyzerSession: SpeechSession, @unchecked Sendable {
  typealias Sink = @Sendable (AttributedString, Bool) -> Void

  private let analyzer: SpeechAnalyzer
  private let input: AsyncStream<AnalyzerInput>.Continuation
  private let converter: AVAudioConverter?
  private let target: AVAudioFormat
  private let collector: Task<Heard, any Error>

  private init(analyzer: SpeechAnalyzer, input: AsyncStream<AnalyzerInput>.Continuation, converter: AVAudioConverter?, target: AVAudioFormat, collector: Task<Heard, any Error>) {
    self.analyzer = analyzer
    self.input = input
    self.converter = converter
    self.target = target
    self.collector = collector
  }

  static func start(
    module: any SpeechModule,
    inputFormat: AVAudioFormat,
    read: @escaping @Sendable (_ sink: Sink) async throws -> Void,
    onPartial: @escaping @Sendable (String) -> Void = { _ in }
  ) async throws -> AnalyzerSession {
    var best = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module], considering: inputFormat)
    if best == nil { best = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) }
    if best == nil { best = await SpeechEngines.formats(module).first }
    guard let target = best else { throw SpeechEngineError.noAudioFormat }
    let converter = inputFormat == target ? nil : AVAudioConverter(from: inputFormat, to: target)
    let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
    let analyzer = SpeechAnalyzer(modules: [module])
    try await analyzer.prepareToAnalyze(in: target)
    let collector = Task<Heard, any Error> {
      let state = Collected()
      try await read { text, isFinal in
        state.add(text, isFinal: isFinal)
        onPartial(state.textSoFar)
      }
      return state.heard
    }
    try await analyzer.start(inputSequence: stream)
    return AnalyzerSession(analyzer: analyzer, input: continuation, converter: converter, target: target, collector: collector)
  }

  func append(_ buffer: AVAudioPCMBuffer) {
    guard let converted = convert(buffer) else { return }
    input.yield(AnalyzerInput(buffer: converted))
  }

  func finish() async throws -> Heard {
    input.finish()
    try await analyzer.finalizeAndFinishThroughEndOfInput()
    return try await collector.value
  }

  func cancel() {
    input.finish()
    collector.cancel()
    Task { await analyzer.cancelAndFinishNow() }
  }

  private func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
    guard let converter else { return buffer }
    let ratio = target.sampleRate / buffer.format.sampleRate
    let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 16
    guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
    // The converter asks for input until told there is none; this buffer is given once.
    final class Once: @unchecked Sendable { var given = false }
    let once = Once()
    var error: NSError?
    converter.convert(to: out, error: &error) { _, status in
      if once.given {
        status.pointee = .noDataNow
        return nil
      }
      once.given = true
      status.pointee = .haveData
      return buffer
    }
    return error == nil ? out : nil
  }

  /// Final results so far plus the latest partial one.
  private final class Collected: @unchecked Sendable {
    private let lock = NSLock()
    private var finals = AttributedString()
    private var volatile = AttributedString()

    func add(_ text: AttributedString, isFinal: Bool) {
      lock.withLock {
        if isFinal {
          // A model that writes no punctuation (SpeechTranscriber) finalizes one phrase at a time, at a
          // pause; each goes on its own line so the question counter can tell the questions apart.
          let previous = String(finals.characters).trimmingCharacters(in: .whitespaces)
          if let last = previous.last, !".?!".contains(last) { finals += AttributedString("\n") }
          finals += text
          volatile = AttributedString()
        } else {
          volatile = text
        }
      }
    }

    var textSoFar: String { lock.withLock { String((finals + volatile).characters) } }

    /// Trims each line and drops empty ones.
    static func tidy(_ text: String) -> String {
      text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    var heard: Heard {
      lock.withLock {
        Heard(text: Self.tidy(String(finals.characters)), words: SpeechEngines.words(in: finals))
      }
    }
  }
}

/// `SFSpeechRecognizer` with on-device recognition required, punctuation on, and the dictation hint.
final class LegacySession: SpeechSession, @unchecked Sendable {
  private let request = SFSpeechAudioBufferRecognitionRequest()
  private var task: SFSpeechRecognitionTask?
  private let lock = NSLock()
  private var final: Result<Heard, any Error>?
  private var waiter: CheckedContinuation<Heard, any Error>?

  init(recognizer: SFSpeechRecognizer, onPartial: @escaping @Sendable (String) -> Void) {
    request.requiresOnDeviceRecognition = true
    request.addsPunctuation = true
    request.taskHint = .dictation
    request.shouldReportPartialResults = true
    task = recognizer.recognitionTask(with: request) { [weak self] result, error in
      guard let self else { return }
      if let result {
        onPartial(result.bestTranscription.formattedString)
        if result.isFinal {
          let words = result.bestTranscription.segments.map {
            HeardWord(text: $0.substring, start: $0.timestamp, end: $0.timestamp + $0.duration)
          }
          self.complete(.success(Heard(text: result.bestTranscription.formattedString, words: words)))
        }
      } else if let error {
        self.complete(.failure(error))
      }
    }
  }

  private func complete(_ result: Result<Heard, any Error>) {
    let waiting: CheckedContinuation<Heard, any Error>? = lock.withLock {
      guard final == nil else { return nil }
      final = result
      defer { waiter = nil }
      return waiter
    }
    waiting?.resume(with: result)
  }

  func append(_ buffer: AVAudioPCMBuffer) { request.append(buffer) }

  func finish() async throws -> Heard {
    request.endAudio()
    return try await withCheckedThrowingContinuation { continuation in
      let ready: Result<Heard, any Error>? = lock.withLock {
        if let final { return final }
        waiter = continuation
        return nil
      }
      if let ready { continuation.resume(with: ready) }
    }
  }

  func cancel() {
    task?.cancel()
    complete(.failure(CancellationError()))
  }
}

/// Waits for `operation`, or throws `SpeechEngineError.timedOut` after `seconds`, whether or not the
/// operation stops when cancelled. A task group would wait for its child before returning, and a speech
/// session's `finish` waits on work that ignores cancellation, so the limit would never fire. On timeout
/// the operation is cancelled and `onTimeout` runs (stop the session there).
func withSpeechTimeout<T: Sendable>(
  _ seconds: Double,
  onTimeout: @escaping @Sendable () -> Void = {},
  _ operation: @escaping @Sendable () async throws -> T
) async throws -> T {
  let gate = SpeechDeadlineGate()
  return try await withCheckedThrowingContinuation { (done: CheckedContinuation<T, any Error>) in
    let work = Task {
      do {
        let value = try await operation()
        if gate.claim() { done.resume(returning: value) }
      } catch {
        if gate.claim() { done.resume(throwing: error) }
      }
    }
    Task {
      try? await Task.sleep(for: .seconds(seconds))
      guard gate.claim() else { return }
      work.cancel()
      onTimeout()
      done.resume(throwing: SpeechEngineError.timedOut)
    }
  }
}

/// Lets exactly one of the operation and the timer resume the caller.
private final class SpeechDeadlineGate: @unchecked Sendable {
  private let lock = NSLock()
  private var claimed = false

  func claim() -> Bool {
    lock.withLock {
      if claimed { return false }
      claimed = true
      return true
    }
  }
}

extension SpeechEngines {
  /// What the analyzer offers for a module (for the measurement log).
  static func diagnostics(_ kind: SpeechEngineKind, locale id: String) async -> String {
    let locale = Locale(identifier: id)
    let module: any SpeechModule
    switch kind {
    case .legacy: return "n/a"
    case .dictation:
      guard let m = await DictationTranscriber.supportedLocale(equivalentTo: locale) else { return "unsupported" }
      module = dictationModule(m)
    case .transcriber:
      guard let m = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else { return "unsupported" }
      module = transcriberModule(m)
    }
    let best = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module])
    let listed = await formats(module)
    let reserved = await AssetInventory.reservedLocales.map(\.identifier)
    return "best=\(best.map { "\($0)" } ?? "nil") listed=\(listed.count) reserved=\(reserved)"
  }
}

@preconcurrency import AVFoundation
import Foundation
import Observation

/// The Speak tab's microphone: records the learner and turns it into text with Apple's on-device
/// speech model. The audio goes from the microphone straight into the model on this iPhone; it is
/// not saved and not sent anywhere.
@MainActor
@Observable
final class MicRecorder {
  enum State: Equatable {
    case idle
    case starting
    case listening
    case finishing
  }

  enum MicError: Error {
    case microphoneDenied
    /// The recording was cancelled, for example by leaving the Speak tab.
    case cancelled
  }

  private(set) var state: State = .idle
  /// The text so far, while listening.
  private(set) var partial = ""
  /// The input level, 0 to 1, for the meter.
  private(set) var level: Float = 0
  private(set) var startedAt: Date?

  private var engine: AVAudioEngine?
  private var session: (any SpeechSession)?
  /// Counts recordings, so a start or stop that is still waiting can tell it was cancelled meanwhile.
  private var run = 0

  func start(engine kind: SpeechEngineKind, locale: String) async throws {
    guard state == .idle else { return }
    run += 1
    let current = run
    state = .starting
    partial = ""
    do {
      guard await AVAudioApplication.requestRecordPermission() else { throw MicError.microphoneDenied }
      guard current == run else { throw MicError.cancelled }
      if kind == .legacy, !(await SpeechEngines.requestAuthorization()) { throw SpeechEngineError.notAuthorized }
      guard current == run else { throw MicError.cancelled }
      let audio = AVAudioSession.sharedInstance()
      try audio.setCategory(.record, mode: .measurement, options: [.duckOthers])
      try audio.setActive(true, options: .notifyOthersOnDeactivation)
      let engine = AVAudioEngine()
      let format = engine.inputNode.outputFormat(forBus: 0)
      let session = try await SpeechEngines.start(kind, locale: locale, format: format, onPartial: Self.partialSink(self))
      guard current == run else {
        session.cancel()
        throw MicError.cancelled
      }
      engine.inputNode.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tap(session: session, recorder: self))
      engine.prepare()
      try engine.start()
      self.engine = engine
      self.session = session
      startedAt = Date()
      state = .listening
    } catch {
      // A cancel has already torn down; a newer recording must not be torn down by this one.
      if current == run { teardown() }
      throw error
    }
  }

  /// Stops listening and returns what the model heard.
  func stop() async throws -> Heard {
    guard state == .listening, let session else { throw SpeechEngineError.timedOut }
    let current = run
    state = .finishing
    engine?.inputNode.removeTap(onBus: 0)
    engine?.stop()
    defer { if current == run { teardown() } }
    do {
      // A session that never finishes is stopped, so the recorder doesn't stay "finishing" for good.
      let heard = try await withSpeechTimeout(10, onTimeout: { session.cancel() }) { try await session.finish() }
      guard current == run else { throw MicError.cancelled }
      return heard
    } catch {
      throw current == run ? error : MicError.cancelled
    }
  }

  /// Stops the microphone and drops the recording in progress. Nothing it heard is kept.
  /// Does nothing when the recorder is idle, so it never touches another tab's audio.
  func cancel() {
    guard state != .idle else { return }
    run += 1
    session?.cancel()
    teardown()
  }

  private func teardown() {
    engine?.inputNode.removeTap(onBus: 0)
    engine?.stop()
    engine = nil
    session = nil
    level = 0
    startedAt = nil
    state = .idle
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }

  // The tap and the partial-text callback run on audio threads, so they are built outside the main actor.

  private nonisolated static func tap(session: any SpeechSession, recorder: MicRecorder) -> AVAudioNodeTapBlock {
    { buffer, _ in
      session.append(buffer)
      let level = rms(buffer)
      Task { @MainActor in recorder.level = level }
    }
  }

  private nonisolated static func partialSink(_ recorder: MicRecorder) -> @Sendable (String) -> Void {
    { text in Task { @MainActor in recorder.partial = text } }
  }

  private nonisolated static func rms(_ buffer: AVAudioPCMBuffer) -> Float {
    guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
    var sum: Float = 0
    for i in 0 ..< Int(buffer.frameLength) { sum += data[i] * data[i] }
    let rms = (sum / Float(buffer.frameLength)).squareRoot()
    // Speech sits around -40 to -10 dBFS; map that onto 0 to 1.
    let db = 20 * log10(max(rms, 1e-6))
    return min(1, max(0, (db + 50) / 40))
  }
}

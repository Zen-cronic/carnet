import Foundation
import Testing

@testable import Carnet

@MainActor
struct MicRecorderTests {
  @Test func cancelWhenIdleDoesNothing() {
    let mic = MicRecorder()
    mic.cancel()
    #expect(mic.state == .idle)
    #expect(mic.startedAt == nil)
  }

  @Test func stopWithoutARecordingFails() async {
    let mic = MicRecorder()
    await #expect(throws: (any Error).self) { _ = try await mic.stop() }
    #expect(mic.state == .idle)
  }

  /// Leaving the Speak tab must cancel a recording, so the microphone never stays on behind another tab.
  @Test func speakTabCancelsTheRecordingWhenItDisappears() throws {
    let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Carnet/Views/SpeakView.swift")
    let source = try String(contentsOf: file, encoding: .utf8)
    #expect(source.contains(".onDisappear { mic.cancel() }"))
    // A cancelled recording is not reported as a failure.
    #expect(source.components(separatedBy: "catch MicRecorder.MicError.cancelled").count == 3)
  }
}

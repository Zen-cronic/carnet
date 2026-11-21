#if DEBUG || SPEAKING_HOST
  import AVFoundation
  import Foundation

  /// Feeds a recorded clip to an on-device speech engine the way a microphone would, for the dictation
  /// measurement (eval/prereg/speaking-2026-11-21.md). Shared by the app's `-runSpeakingTest` and the
  /// Mac tool in eval/speaking/host/.
  enum ClipFeeder {
    static let chunkSeconds = 0.1
    static let finishTimeout = 10.0

    struct ClipResult: Codable {
      let id: String
      let transcript: String
      /// From the end of the audio to the final transcript.
      let latencyMs: Int?
      let audioSeconds: Double
      let error: String?
      let hasWordTimings: Bool
      let words: [HeardWord]
    }

    /// Sends 100 ms buffers at real-time pace, ends the audio, and times the wait for the final text.
    static func measure(engine: SpeechEngineKind, locale: String, id: String, url: URL) async -> ClipResult {
      do {
        let audio = try AVAudioFile(forReading: url)
        let format = audio.processingFormat
        let seconds = Double(audio.length) / format.sampleRate
        let session = try await SpeechEngines.start(engine, locale: locale, format: format)
        let chunk = AVAudioFrameCount(format.sampleRate * chunkSeconds)
        let clock = ContinuousClock()
        let begin = clock.now
        var sent = 0.0
        while audio.framePosition < audio.length {
          guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else { break }
          try audio.read(into: buffer, frameCount: chunk)
          if buffer.frameLength == 0 { break }
          session.append(buffer)
          sent += Double(buffer.frameLength) / format.sampleRate
          // Real time: the next buffer is due when the audio sent so far would have finished playing.
          try await clock.sleep(until: begin + .seconds(sent))
        }
        let end = clock.now
        do {
          let heard = try await withSpeechTimeout(finishTimeout) { try await session.finish() }
          let ms = Int(((clock.now - end) / .milliseconds(1)).rounded())
          return ClipResult(id: id, transcript: heard.text, latencyMs: ms, audioSeconds: seconds, error: nil, hasWordTimings: !heard.words.isEmpty, words: heard.words)
        } catch {
          session.cancel()
          return ClipResult(id: id, transcript: "", latencyMs: nil, audioSeconds: seconds, error: String(describing: error), hasWordTimings: false, words: [])
        }
      } catch {
        return ClipResult(id: id, transcript: "", latencyMs: nil, audioSeconds: 0, error: String(describing: error), hasWordTimings: false, words: [])
      }
    }
  }
#endif

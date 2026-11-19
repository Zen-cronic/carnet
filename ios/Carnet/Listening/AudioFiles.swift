import AVFoundation
import Foundation

/// Audio helpers for the pack: wrap raw PCM in a WAV header, and compress WAV to AAC for storage.
enum AudioFiles {
  /// The speech model returns WAV for a full request; some backends send raw 16-bit PCM instead.
  static func wavData(from data: Data, mimeType: String, sampleRate: Int = 24000) -> Data {
    if data.count >= 12, data.prefix(4) == Data("RIFF".utf8), data[8 ..< 12] == Data("WAVE".utf8) { return data }
    let mime = mimeType.lowercased()
    var rate = sampleRate
    if let r = mime.range(of: #"rate=(\d+)"#, options: .regularExpression) {
      rate = Int(mime[r].dropFirst(5)) ?? sampleRate
    }
    return wavHeader(pcmBytes: data.count, sampleRate: rate) + data
  }

  static func wavHeader(pcmBytes: Int, sampleRate: Int, channels: Int = 1, bitDepth: Int = 16) -> Data {
    var h = Data()
    func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { h.append(contentsOf: $0) } }
    h.append(contentsOf: "RIFF".utf8); put(UInt32(36 + pcmBytes))
    h.append(contentsOf: "WAVE".utf8)
    h.append(contentsOf: "fmt ".utf8); put(UInt32(16)); put(UInt16(1)); put(UInt16(channels))
    put(UInt32(sampleRate)); put(UInt32(sampleRate * channels * bitDepth / 8))
    put(UInt16(channels * bitDepth / 8)); put(UInt16(bitDepth))
    h.append(contentsOf: "data".utf8); put(UInt32(pcmBytes))
    return h
  }

  /// Writes the WAV as AAC in an .m4a file (about a tenth of the size). Returns the duration in seconds.
  static func compress(wavAt source: URL, to destination: URL, bitRate: Int = 48000) throws -> Double {
    let input = try AVAudioFile(forReading: source)
    let format = input.processingFormat
    let settings: [String: Any] = [
      AVFormatIDKey: kAudioFormatMPEG4AAC,
      AVSampleRateKey: format.sampleRate,
      AVNumberOfChannelsKey: format.channelCount,
      AVEncoderBitRateKey: bitRate,
    ]
    try? FileManager.default.removeItem(at: destination)
    do {
      let output = try AVAudioFile(forWriting: destination, settings: settings, commonFormat: format.commonFormat, interleaved: format.isInterleaved)
      guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8192) else { throw AudioError.buffer }
      while input.framePosition < input.length {
        try input.read(into: buffer)
        if buffer.frameLength == 0 { break }
        try output.write(from: buffer)
      }
    }
    return Double(input.length) / format.sampleRate
  }

  static func duration(of url: URL) -> Double? {
    guard let f = try? AVAudioFile(forReading: url) else { return nil }
    return Double(f.length) / f.processingFormat.sampleRate
  }

  enum AudioError: Error { case buffer }
}

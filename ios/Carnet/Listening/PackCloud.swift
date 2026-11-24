import FirebaseAILogic
import Foundation

/// Writes a pack's scenes as JSON with one named cloud model.
protocol SceneWriting: Sendable {
  func write(model: String, prompt: String) async throws -> (text: String, servedVersion: String?)
}

/// Turns one transcript into speech with the named speech model.
protocol SpeechMaking: Sendable {
  func speak(_ text: String, model: String, voiceName: String, languageCode: String) async throws -> (data: Data, mimeType: String)
}

/// Gemini in the cloud through Firebase AI Logic, with the pack's response schema.
struct FirebaseSceneWriter: SceneWriting {
  var timeout: TimeInterval = 150
  /// `gemini-4-hydrogen`'s thinking level (Remote Config `hydrogen_thinking_level`); other models ignore it.
  var thinking: HydrogenThinking = CloudModelConfig.hydrogenThinking

  func write(model: String, prompt: String) async throws -> (text: String, servedVersion: String?) {
    let ai = try await AppCheckConfig.cloudAI()
    let generativeModel = ai.generativeModel(
      modelName: model,
      generationConfig: GenerationConfig(
        responseMIMEType: "application/json", responseSchema: SceneDraft.schema, thinkingConfig: thinking.config(for: model)
      ),
      systemInstruction: ModelContent(role: "system", parts: SceneDraft.instructions),
      requestOptions: RequestOptions(timeout: timeout)
    )
    let response = try await generativeModel.generateContent(prompt)
    guard let text = response.text else { throw SceneDraft.DecodeError.empty }
    return (text, response.modelVersion)
  }
}

/// Gemini text-to-speech through Firebase AI Logic. Returns WAV (24 kHz, mono, 16-bit).
struct FirebaseSpeechMaker: SpeechMaking {
  /// Set by Remote Config (`tts_model`); defaults to gemini-3.8-flash-tts. A pack reads it once
  /// (`PackBuilder.speechModelName`) and passes it to every call, so all its scenes, and its manifest,
  /// name the same model.
  static var model: String { CloudModelConfig.ttsModel }
  var timeout: TimeInterval = 90

  func speak(_ text: String, model: String, voiceName: String, languageCode: String) async throws -> (data: Data, mimeType: String) {
    let ai = try await AppCheckConfig.cloudAI()
    let generativeModel = ai.generativeModel(
      modelName: model,
      generationConfig: GenerationConfig(
        responseModalities: [.audio],
        speechConfig: SpeechConfig(voiceName: voiceName, languageCode: languageCode)
      ),
      requestOptions: RequestOptions(timeout: timeout)
    )
    let trace = AITrace.start(.tts, route: .cloudOnly)
    do {
      let response = try await generativeModel.generateContent(text)
      guard let part = response.inlineDataParts.first(where: { $0.mimeType.lowercased().hasPrefix("audio") }) else {
        throw SpeechError.noAudio
      }
      trace.answeredInCloud(model: model, fallback: false)
      return (part.data, part.mimeType)
    } catch {
      trace.failed(model: model)
      throw error
    }
  }
}

enum SpeechError: Error, CustomStringConvertible {
  case noAudio
  var description: String { "The speech model returned no audio." }
}

/// Voices are multilingual; these four core voices read French well and sound different from each other.
enum VoicePicker {
  static let female = ["Kore", "Aoede"]
  static let male = ["Charon", "Puck"]

  static func voices(for genders: [String]) -> [String] {
    var f = 0, m = 0
    return genders.map { g in
      if g.lowercased().hasPrefix("m") {
        defer { m += 1 }
        return male[m % male.count]
      }
      defer { f += 1 }
      return female[f % female.count]
    }
  }
}

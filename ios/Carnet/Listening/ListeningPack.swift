import Foundation

/// One week's listening pack as saved on the phone (`manifest.json` beside one audio file per scene).
/// It is written and voiced in the cloud once, then read and played with no network.
struct ListeningPack: Codable, Sendable, Equatable, Identifiable {
  static let currentFormat = 1

  var format: Int
  var id: String
  var title: String
  var createdAt: Date
  /// The set of situations the pack was written around (see `PackTheme`); nil for the default set.
  var theme: String? = nil
  /// Which cloud model wrote the scenes, and what happened on the way.
  var writer: WriterProvenance
  /// Which speech model voiced the scenes, and in which locale.
  var voice: VoiceProvenance
  /// What code changed in the model's draft before it was saved.
  var checks: PackChecks
  var scenes: [ListeningScene]

  var playableSceneCount: Int { scenes.filter { $0.audio != nil }.count }
}

struct ModelAttempt: Codable, Sendable, Equatable {
  var model: String
  /// "ok", or a short failure label such as "http 503", "timeout", "bad json".
  var outcome: String
  var milliseconds: Int
}

struct WriterProvenance: Codable, Sendable, Equatable {
  /// The model that produced the saved scenes.
  var model: String
  /// The model we asked first.
  var requestedModel: String
  /// The version string the server reported for the answer that was kept.
  var servedVersion: String?
  var attempts: [ModelAttempt]
  /// The Firebase project the calls went through (nil in packs made before this was recorded).
  var project: String? = nil

  var usedFallback: Bool { model != requestedModel }
  var totalMilliseconds: Int { attempts.reduce(0) { $0 + $1.milliseconds } }
}

struct VoiceProvenance: Codable, Sendable, Equatable {
  var model: String
  /// The locale we asked for (fr-CA).
  var requestedLanguageCode: String
  /// The locale the saved audio was made with; differs only when the requested one was rejected.
  var languageCode: String
  var calls: Int
  var failures: Int
  var totalMilliseconds: Int

  var usedLocaleFallback: Bool { languageCode != requestedLanguageCode }
}

/// The code-side review of the model's draft: the model proposes, code decides what is kept.
struct PackChecks: Codable, Sendable, Equatable {
  /// Key lines the model quoted that are not in the transcript word for word; dropped.
  var keyLinesDropped: Int = 0
  /// Questions whose answer index or choices were malformed; dropped.
  var questionsDropped: Int = 0
  /// Scenes with no transcript or no usable question; dropped.
  var scenesDropped: Int = 0
  var notes: [String] = []

  var total: Int { keyLinesDropped + questionsDropped + scenesDropped }
}

struct ListeningScene: Codable, Sendable, Equatable, Identifiable {
  var id: String
  /// metro, cafe, voicemail, clinic, meeting, weather (free text from the writer, used for the icon).
  var kind: String
  /// Short English title.
  var title: String
  /// One English sentence that sets the scene before listening (like the exam's context line).
  var situation: String
  /// Who is speaking, in English (for example "Station announcer").
  var speaker: String
  var transcript: String
  var questions: [ComprehensionQuestion]
  var keyLines: [KeyLine]
  /// Nil when the scene could not be voiced; the transcript still works for reading.
  var audio: SceneAudio?
}

struct ComprehensionQuestion: Codable, Sendable, Equatable {
  /// The question in French.
  var prompt: String
  var choices: [String]
  /// Index of the right choice; graded in code.
  var answer: Int
  /// One English sentence pointing at the words in the transcript that give the answer.
  var why: String
}

struct KeyLine: Codable, Sendable, Equatable, Identifiable {
  /// Copied word for word from the transcript (checked in code).
  var text: String
  /// English meaning.
  var gloss: String
  var id: String { text }
}

struct SceneAudio: Codable, Sendable, Equatable {
  /// File name inside the pack folder.
  var file: String
  var voiceName: String
  var languageCode: String
  var seconds: Double
  var bytes: Int
  /// Size of the audio as the speech model returned it (WAV) before it was compressed on the phone.
  var sourceBytes: Int
  var milliseconds: Int
}

extension ListeningScene {
  /// The transcript split into sentences, for "explain this line" on any sentence.
  var sentences: [String] {
    var out: [String] = []
    transcript.enumerateSubstrings(in: transcript.startIndex..., options: .bySentences) { s, _, _, _ in
      if let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { out.append(s) }
    }
    return out
  }
}

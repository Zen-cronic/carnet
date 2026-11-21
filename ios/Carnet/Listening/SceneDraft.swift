import FirebaseAILogic
import Foundation

/// The scenes exactly as the cloud model returns them (JSON constrained by `SceneDraft.schema`).
struct PackDraft: Codable, Sendable, Equatable {
  struct Scene: Codable, Sendable, Equatable {
    var kind: String
    var title: String
    var situation: String
    var speaker: String
    var voice: String
    var transcript: String
    var questions: [ComprehensionQuestion]
    var keyLines: [KeyLine]
  }

  var title: String
  var scenes: [Scene]
}

enum SceneDraft {
  /// The everyday situations a pack covers, in order. A pack of N scenes uses the first N.
  static let situations: [(kind: String, brief: String)] = [
    ("metro", "A recorded announcement at a city transit station: a service interruption on one line, a shuttle bus replacing it, and when service should resume."),
    ("cafe", "A barista at a café counter greets a customer, describes today's specials and prices, and asks a question about the order."),
    ("voicemail", "A landlord leaves a voicemail for a tenant: a repair in the apartment, the day and time someone will enter, and what the tenant should do."),
    ("clinic", "A receptionist at a walk-in clinic calls back a patient to move an appointment, and says what to bring (health card) and when to arrive."),
    ("meeting", "A manager opens a short team meeting at work: one change in the schedule, one new procedure, and a request to the team."),
    ("weather", "A radio weather and traffic bulletin for a Canadian city: temperatures in Celsius, snow or freezing rain, and one road or bridge to avoid."),
    ("pharmacy", "A pharmacist explains to a customer how and when to take a medicine and what to avoid."),
    ("school", "An adult French class teacher leaves a message for a student about a class outing, a form to sign and a date."),
  ]

  /// Where scenes are set: francophone communities across Canada, plus a plain "Canadian city".
  static let settings = [
    "Ottawa", "Toronto's francophone community", "Moncton, New Brunswick", "Sudbury",
    "Saint-Boniface in Winnipeg", "a Canadian city",
  ]

  static let instructions = """
  You write listening practice for adults in Canada preparing for the TCF Canada French exam. \
  Set the scenes in everyday Canadian life, in a mix of these places: \(settings.joined(separator: ", ")). \
  Name a place only when it fits the scene, and vary the places across the pack. Write natural \
  spoken Canadian French with standard Canadian vocabulary where it fits (for example fin de \
  semaine, courriel, présentement, souper, magasiner, la carte santé), avoiding strong regional \
  slang, and keep it clear enough for a B1 to B2 learner. Each scene is ONE speaker talking for \
  about 25 seconds (60 to 95 words), like a TCF listening item. Use numbers, times, days and prices \
  the listener has to catch. Stay in daily life (school, work, transit, shopping, errands, friends, \
  going out); never mention family members or deaths. \
  Questions are in French, like the exam: each has 4 choices, exactly one is right, and the answer \
  is said in the transcript. `answer` is the 0-based index of the right choice; vary its position. \
  `why` is one English sentence quoting the words that give the answer. Key lines are 2 to 4 \
  sentences or phrases copied WORD FOR WORD from the transcript that a learner is most likely to \
  miss (fast speech, a Canadian French word, a number), each with an English gloss. Do not use stage \
  directions, sound effects or speaker labels inside the transcript.
  """

  static func prompt(sceneCount: Int, week: String, theme: PackTheme? = nil) -> String {
    let all = theme?.situations ?? situations
    let picked = all.prefix(max(1, min(sceneCount, all.count)))
    let list = picked.enumerated().map { i, s in "\(i + 1). kind \"\(s.kind)\": \(s.brief)" }.joined(separator: "\n")
    return """
    Write this week's listening pack (\(week))\(theme.map { ", on \($0.summary)," } ?? "") with exactly \(picked.count) scenes, in this order:
    \(list)
    Give the pack a short English title. For each scene: `kind` as given above; `title`, a short \
    English title; `situation`, one English sentence that sets the scene before listening; `speaker`, \
    who speaks, in English; `voice`, "female" or "male" (mix them across the pack); `transcript`, \
    French only; 2 or 3 questions; 2 to 4 key lines.
    """
  }

  /// Response schema for the cloud model (Firebase AI Logic structured output). Kept plain on purpose:
  /// bounds on integers and nested array lengths make the constraint too large for the server
  /// ("too many states"), so counts and the answer index are checked in code by `PackValidator`.
  static var schema: Schema {
    let question = Schema.object(
      properties: [
        "prompt": .string(),
        "choices": .array(items: .string()),
        "answer": .integer(),
        "why": .string(),
      ],
      propertyOrdering: ["prompt", "choices", "answer", "why"]
    )
    let keyLine = Schema.object(
      properties: ["text": .string(), "gloss": .string()],
      propertyOrdering: ["text", "gloss"]
    )
    let scene = Schema.object(
      properties: [
        "kind": .string(),
        "title": .string(),
        "situation": .string(),
        "speaker": .string(),
        "voice": .enumeration(values: ["female", "male"]),
        "transcript": .string(),
        "questions": .array(items: question),
        "keyLines": .array(items: keyLine),
      ],
      propertyOrdering: ["kind", "title", "situation", "speaker", "voice", "transcript", "questions", "keyLines"]
    )
    return .object(
      properties: ["title": .string(), "scenes": .array(items: scene)],
      propertyOrdering: ["title", "scenes"]
    )
  }

  enum DecodeError: Error, CustomStringConvertible {
    case empty
    case badJSON(String)
    /// Every drafted scene was dropped in review; carries the first reasons.
    case noScenes(String = "")

    var description: String {
      switch self {
      case .empty: "The model returned no text."
      case let .badJSON(detail): "The model's JSON did not match the pack shape (\(detail))."
      case let .noScenes(why): "The model's pack had no usable scenes." + (why.isEmpty ? "" : " " + why)
      }
    }
  }

  static func decode(_ text: String) throws -> PackDraft {
    var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !body.isEmpty else { throw DecodeError.empty }
    // Some models wrap JSON in a code fence even in JSON mode.
    if body.hasPrefix("```") {
      body = body.split(separator: "\n", omittingEmptySubsequences: false).dropFirst().joined(separator: "\n")
      if let end = body.range(of: "```", options: .backwards) { body = String(body[..<end.lowerBound]) }
    }
    do {
      return try JSONDecoder().decode(PackDraft.self, from: Data(body.utf8))
    } catch {
      throw DecodeError.badJSON(String(describing: error).prefix(160).description)
    }
  }
}

/// Code review of the model's draft before anything is saved or shown.
enum PackValidator {
  static func normalize(_ s: String) -> String {
    s.lowercased()
      .replacingOccurrences(of: "’", with: "'")
      .replacingOccurrences(of: "«", with: "\"")
      .replacingOccurrences(of: "»", with: "\"")
      .components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "'")).inverted)
      .filter { !$0.isEmpty }
      .joined(separator: " ")
  }

  /// Keeps only what code can stand behind: key lines that are really in the transcript, questions
  /// with four distinct choices and a valid answer index, scenes with a transcript and a question.
  static func clean(_ draft: PackDraft) -> (scenes: [ListeningScene], voices: [String], checks: PackChecks) {
    var checks = PackChecks()
    var scenes: [ListeningScene] = []
    var voices: [String] = []
    for (i, d) in draft.scenes.enumerated() {
      let transcript = d.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
      let haystack = normalize(transcript)
      var keyLines: [KeyLine] = []
      for line in d.keyLines {
        let needle = normalize(line.text)
        if !needle.isEmpty, haystack.contains(needle), !keyLines.contains(where: { normalize($0.text) == needle }) {
          keyLines.append(line)
        } else {
          checks.keyLinesDropped += 1
          checks.notes.append("Scene \(i + 1): dropped key line not found in the transcript: \"\(line.text)\"")
        }
      }
      var questions: [ComprehensionQuestion] = []
      for q in d.questions {
        let distinct = Set(q.choices.map(normalize)).count
        if q.choices.count >= 3, distinct == q.choices.count, q.choices.indices.contains(q.answer),
           !q.prompt.trimmingCharacters(in: .whitespaces).isEmpty {
          questions.append(q)
        } else {
          checks.questionsDropped += 1
          checks.notes.append("Scene \(i + 1): dropped a malformed question: \"\(q.prompt)\"")
        }
      }
      guard !transcript.isEmpty, !questions.isEmpty else {
        checks.scenesDropped += 1
        checks.notes.append("Scene \(i + 1): dropped (no transcript or no usable question)")
        continue
      }
      scenes.append(ListeningScene(
        id: "s\(scenes.count + 1)",
        kind: d.kind,
        title: d.title,
        situation: d.situation,
        speaker: d.speaker,
        transcript: transcript,
        questions: questions,
        keyLines: keyLines,
        audio: nil
      ))
      voices.append(d.voice)
    }
    return (scenes, voices, checks)
  }
}

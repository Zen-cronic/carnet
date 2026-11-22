import Foundation

/// The five guided steps of "Try it in 60 seconds". Daily-life sentences only, each with an English gloss.
enum TryItStep: Int, CaseIterable, Identifiable, Sendable {
  case gender
  case wordsWereRight
  case challenge
  case listen
  case speak

  var id: Int { rawValue }
  var number: Int { rawValue + 1 }

  var title: String {
    switch self {
    case .gender: "Spot a mistake"
    case .wordsWereRight: "When the AI is wrong, your words stay"
    case .challenge: "Challenge a correction"
    case .listen: "Listen with no signal"
    case .speak: "Ask a question"
    }
  }

  /// The French on the step's page. The Listen step shows a line from the scene instead.
  var french: String {
    switch self {
    case .gender: "Je pense que tu as pris la bus ce matin."
    case .wordsWereRight: "Après le cours, je range la salle."
    case .challenge: "Tu viens au cinéma avec nous ce soir ?"
    case .listen: TryItContent.listenLine.french
    case .speak: "Est-ce que vous cherchez quelqu'un pour les fins de semaine ?"
    }
  }

  var gloss: String {
    switch self {
    case .gender: "I think you took the bus this morning."
    case .wordsWereRight: "After class, I tidy up the room."
    case .challenge: "Are you coming to the movies with us tonight?"
    case .listen: TryItContent.listenLine.gloss
    case .speak: "Are you looking for someone for the weekends?"
    }
  }

  /// What to do and what to look for, in plain words.
  var intro: String {
    switch self {
    case .gender:
      "One word is wrong. Tap Check: Carnet marks it in red pen and says the rule."
    case .wordsWereRight:
      "This sentence is already right. If the AI model \"fixes\" a right word with a wrong rule, the French dictionary in the app turns the change down, and Carnet keeps your words and tells you."
    case .challenge:
      "Here the phone made a wrong call: it changed viens to venez. Tap Challenge on the card. A bigger model in the cloud reviews the change, and the French dictionary decides."
    case .listen:
      "Each week Gemini writes and voices short everyday Canadian scenes in the cloud. They're saved on the phone, so they play and get graded in airplane mode."
    case .speak:
      "In TCF Canada speaking task 2 you ask the examiner questions. On an iPhone you can say them on the Speak tab; here, check this one as typed text."
    }
  }

  var buttonTitle: String {
    switch self {
    case .gender, .wordsWereRight: "Check this sentence"
    case .challenge: "Show the phone's correction"
    case .listen: "Open the scene"
    case .speak: "Check this question"
    }
  }
}

enum TryItContent {
  struct Line: Equatable {
    let french: String
    let gloss: String
  }

  /// The Listen step's scene: "Morning Specials at the Café" in the default bundled pack.
  static let listenPackID = "week-2026-11-20-1943"
  static let listenSceneID = "s2"
  static let listenLine = Line(french: "le café filtre grand format à trois dollars vingt-cinq", gloss: "large drip coffee for $3.25")

  /// The Speak step's role-play: a part-time job at a café (vous).
  static let speakScenarioID = "cafe-job"

  /// Step 3: the phone's wrong call, a prepared example (eval/challenge/cases.json, case w5). Apple's
  /// on-device model mixed up viens and venez in the accuracy test (sentence s17). The dictionary check on
  /// it and the cloud review the learner starts are live.
  static let challengeAnswer = CheckResult(
    corrected: "Tu venez au cinéma avec nous ce soir ?",
    mistakes: [
      Mistake(
        span: "viens", type: "other",
        facts: [GrammarFact(kind: "form", word: "venir", value: "venez", tense: "present", person: 5)],
        correction: "venez", explanation: "Venir is conjugated venez in the present."
      ),
    ]
  )

  /// Step 2's fallback, shown only when the live check doesn't make the change. It is a prepared answer,
  /// not a recording: on the iOS 26.5 Simulator the live model made no change the dictionary turns down on
  /// this sentence or 44 other everyday ones (eval/results/2026-11-21-try-it/). It is the answer the model
  /// would give if it called salle masculine, and it goes through the real dictionary check on this iPhone.
  static let preparedTurnedDown = CheckResult(
    corrected: "Après le cours, je range le salle.",
    mistakes: [
      Mistake(
        span: "la salle", type: "gender",
        facts: [GrammarFact(kind: "gender", word: "salle", value: "masculin", tense: "", person: 0)],
        correction: "le salle", explanation: "Salle is masculine."
      ),
    ]
  )
}

/// Plain words for where a step ran.
enum TryItWhere {
  static func check(onDevice: Bool) -> String {
    onDevice
      ? "Ran on this iPhone: Apple's on-device model, then the French dictionary in the app. No internet used."
      : "Ran in the cloud: Google's Gemini, because this iPhone can't run Apple's model. Then the French dictionary on this iPhone."
  }

  static let challengeBefore = "The correction is a prepared example. The dictionary check on it runs on this iPhone; the review runs in the cloud and needs a signal."

  static let listen = "Plays from this iPhone with no signal. Written and voiced in the cloud ahead of time, then saved on the phone. Answers are graded on the phone."

  static func speak(onDevice: Bool) -> String {
    let grammar = onDevice ? "grammar checked on this iPhone by Apple's on-device model and the French dictionary" : "grammar checked in the cloud by Gemini, then by the French dictionary on this iPhone"
    return "Questions counted by code on this iPhone, \(grammar)."
  }
}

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
    case .wordsWereRight: "The dictionary catches AI mistakes"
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
      "One word is wrong. Check the sentence to find it."
    case .wordsWereRight:
      "This sentence is right. A wrong AI fix gets turned down."
    case .challenge:
      "The phone wrongly changes viens to venez. Show it, then tap Challenge."
    case .listen:
      "Each week's scenes download once, then play with no signal."
    case .speak:
      "In the TCF Canada speaking test, you ask the examiner questions."
    }
  }

  /// A small label over the French: where the line comes from.
  var caption: String? {
    switch self {
    case .listen: "A line from the scene"
    case .speak: "Role-play: a part-time job at a café"
    default: nil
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
      ? "Checked on this iPhone by Apple's AI and the dictionary. No internet used."
      : "Checked in the cloud by Google's Gemini, then by the dictionary on this iPhone."
  }

  static let challengeBefore = "A prepared example. A challenge goes to a cloud AI, so it needs a signal."

  static let listen = "Made in the cloud earlier. Plays and grades on this iPhone, no signal needed."

  /// Under "Prepared example, not a live check" on step 3.
  static let challengePrepared = "Apple's AI made this mix-up in our test. Venez is a real form, so the dictionary passes it. Your challenge is live."

  /// Under "Prepared example, not a live check" on step 2, when the live check made no wrong fix.
  static let wordsPrepared = "We wrote this AI answer, which calls salle (room) masculine. The dictionary check on it is live."

  /// Step 2, when the live check left salle alone.
  static let wordsNoRepro = "The AI got it right this time. Below: the live result, then a prepared wrong fix."

  static func speak(onDevice: Bool) -> String {
    onDevice
      ? "Questions counted and grammar checked on this iPhone."
      : "Questions counted on this iPhone. Grammar checked by Gemini in the cloud, then the dictionary."
  }
}

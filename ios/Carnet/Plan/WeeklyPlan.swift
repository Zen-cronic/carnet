import Foundation

/// One week's plan as it is shown and cached (`users/{uid}/plans/{weekId}`): only what `PlanGate` kept,
/// with where it came from. Opens offline from Firestore's cache.
struct WeeklyPlan: Codable, Equatable, Sendable, Identifiable {
  /// "2026-W47".
  var weekId: String
  /// "Week of Nov 16".
  var weekLabel: String
  var createdAt: Date
  /// The model that answered.
  var model: String
  /// The model asked first.
  var requestedModel: String
  var modelVersion: String?
  var attempts: [ModelAttempt]
  /// Mistakes read from the notebook (sightings in the window, overturned ones left out).
  var mistakesRead: Int
  var days: Int
  var focus: [PlanFocus]
  var tcf: PlanTask?
  var checks: PlanChecks
  /// From the tap to the checked plan.
  var milliseconds: Int

  var id: String { weekId }
  var usedFallback: Bool { model != requestedModel }

  enum Limit {
    static let body = 30000
  }
}

struct PlanFocus: Codable, Equatable, Sendable, Identifiable {
  var ref: String
  var rule: RuleKind
  var word: String
  var title: String
  /// Times seen in the last 30 days, from the notebook (never from the model).
  var count: Int
  var lastSeenDaysAgo: Int
  var sources: [MistakeSource]
  /// The learner's own slip, "une ordinateur → un ordinateur", split for the red-pen strike.
  var wrong: String
  var right: String
  /// The model's reason, after code checked its numbers and its grammar claims. When its numbers didn't
  /// match the notebook, code wrote it instead (`whyByCode`).
  var why: String
  var whyByCode: Bool
  var facts: [PlanFact]
  /// Exercises, not facts: sentences to say and copy, then to rewrite about one's own day.
  var practice: [String]
  var listen: PlanListen?

  var id: String { ref }
}

/// A grammar fact on the plan, with the dictionary's mark.
struct PlanFact: Codable, Equatable, Sendable {
  enum Mark: String, Codable, Sendable {
    /// The model stated it and the dictionary agrees.
    case checked
    /// The model stated it wrong; the dictionary's value is shown.
    case corrected
    /// The model gave none the dictionary could stand behind; code looked it up.
    case fromDictionary
  }

  var kind: String
  var word: String
  var value: String
  var tense: String
  var person: Int
  /// "ordinateur is masculine".
  var text: String
  var mark: Mark
  /// What the model said, when the dictionary corrected it.
  var modelSaid: String?
}

/// The listening scene the plan points to, checked against the packs on the phone.
struct PlanListen: Codable, Equatable, Sendable {
  var packID: String
  var packTitle: String
  /// Nil when the model named a pack but not one of its scenes: the link opens the pack.
  var sceneID: String?
  var sceneTitle: String?
}

struct PlanTask: Codable, Equatable, Sendable {
  var section: String
  var task: String
  var tip: String
  /// The model's task broke a content rule, so code put in a standard one.
  var byCode: Bool
}

/// What code changed in the model's plan before it was shown. The plan screen says so in one line.
struct PlanChecks: Codable, Equatable, Sendable {
  /// Focus items the model proposed.
  var itemsProposed = 0
  /// Dropped: not in the notebook, a different rule or word than the notebook's, overturned, repeated, or past five.
  var itemsDropped = 0
  var factsConfirmed = 0
  var factsCorrected = 0
  /// Facts the dictionary couldn't check, contradicted with no single answer, or about another word.
  var factsLeftOut = 0
  /// Facts code added from the dictionary when the model gave none it could stand behind.
  var factsAdded = 0
  /// Gender or auxiliary claims in the model's prose that the dictionary corrected.
  var textClaimsCorrected = 0
  /// Counts the model cited that differ from the notebook.
  var countsWrong = 0
  /// Reasons code rewrote because their numbers didn't match the notebook.
  var whysRewritten = 0
  var practiceDropped = 0
  var listenLinksDropped = 0
  var tcfReplaced = false
  var notes: [String] = []
}

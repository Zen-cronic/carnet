import FirebaseAILogic
import Foundation

/// The cloud model's plan, exactly as it came back (JSON constrained by `PlanDraft.schema`). Nothing in it
/// is shown before `PlanGate` has checked it.
struct PlanDraft: Codable, Equatable, Sendable {
  struct Focus: Codable, Equatable, Sendable {
    var ref: String
    var rule: String
    var word: String
    var title: String
    var why: String
    var count: Int?
    var facts: [RefereeFact]
    var practice: [String]
    var pack: String
    var scene: String
  }

  struct Task: Codable, Equatable, Sendable {
    var section: String
    var task: String
    var tip: String
  }

  var focus: [Focus]
  var tcf: Task?

  static func decode(_ text: String) throws -> PlanDraft {
    var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
    // Some models wrap JSON in a code fence even with a JSON response type.
    if body.hasPrefix("```") {
      body = body.split(separator: "\n", omittingEmptySubsequences: false).dropFirst().joined(separator: "\n")
      if let fence = body.range(of: "```", options: .backwards) { body = String(body[..<fence.lowerBound]) }
    }
    guard !body.isEmpty else { throw SceneDraft.DecodeError.empty }
    do {
      let draft = try JSONDecoder().decode(PlanDraft.self, from: Data(body.utf8))
      guard !draft.focus.isEmpty else { throw SceneDraft.DecodeError.noScenes("no focus items") }
      return draft
    } catch let error as SceneDraft.DecodeError {
      throw error
    } catch {
      // Classified as "bad json", so the ladder moves on to the next model.
      throw SceneDraft.DecodeError.badJSON(String(describing: error).prefix(160).description)
    }
  }
}

/// The planner's instructions, schema and prompt.
enum PlanPrompt {
  static let instructions = """
  You plan one week of French practice for an English-speaking adult preparing for the TCF Canada. You \
  get a summary of the learner's mistakes from the last 30 days, worked out by the app, and the listening \
  scenes on their phone.
  Pick 3 to 5 focus items from the summary, the most useful first: prefer what came back most often and \
  most recently. Never pick an item marked overturned (the learner was right). Use only items from the \
  summary, and copy each item's ref, rule and word exactly.
  For each focus item:
  title: a short English title naming the rule and the word, for example "Masculine nouns: ordinateur".
  why: one or two short English sentences that cite the learner's own numbers from the summary (how many \
  times, how many days ago), written as digits.
  count: the item's count from the summary, copied exactly.
  facts: one or two grammar facts the item is about. kind "gender": word is the noun in the singular, \
  value masculin or féminin. kind "auxiliary": word is the infinitive, value être or avoir. kind "form": \
  word is the infinitive, value the conjugated form, tense present, imparfait, futur, conditionnel or \
  subjonctif, person 1 to 6 (1=je, 2=tu, 3=il/elle, 4=nous, 5=vous, 6=ils/elles). kind "agreement": word \
  is the infinitive or the adjective, value the agreed form. Use an empty tense and person 0 when they do \
  not apply. No facts for an item whose rule is other.
  practice: 2 or 3 short, correct French sentences that use the rule with the item's word, about daily \
  life in Canada: school, work, shopping, friends, going out, getting around. Never mention family \
  members, illness or death.
  pack and scene: the listening pack and scene from the list that best fits the item's situation or words.
  Then tcf: one TCF Canada practice task for the week. section is one of the four TCF sections; task says \
  what to do in English, on the same daily-life topics, so the learner uses the focus items; tip is one \
  short English sentence.
  """

  /// Response schema. Plain on purpose: no integer bounds or array limits (they make the constraint too
  /// large for the server, HTTP 400 "too many states"); every limit is enforced in code by `PlanGate`.
  static func schema(packs: [String]) -> Schema {
    let fact = Schema.object(
      properties: [
        "kind": .enumeration(values: ["gender", "auxiliary", "form", "agreement"]),
        "word": .string(),
        "value": .string(),
        "tense": .string(),
        "person": .integer(),
      ],
      propertyOrdering: ["kind", "word", "value", "tense", "person"]
    )
    let focus = Schema.object(
      properties: [
        "ref": .string(),
        "rule": .enumeration(values: RuleKind.allCases.map(\.rawValue)),
        "word": .string(),
        "title": .string(),
        "why": .string(),
        "count": .integer(),
        "facts": .array(items: fact),
        "practice": .array(items: .string()),
        "pack": packs.isEmpty ? .string() : .enumeration(values: packs),
        "scene": .string(),
      ],
      propertyOrdering: ["ref", "rule", "word", "title", "why", "count", "facts", "practice", "pack", "scene"]
    )
    let task = Schema.object(
      properties: [
        "section": .enumeration(values: PlanGate.tcfSections),
        "task": .string(),
        "tip": .string(),
      ],
      propertyOrdering: ["section", "task", "tip"]
    )
    return .object(
      properties: ["focus": .array(items: focus), "tcf": task],
      propertyOrdering: ["focus", "tcf"]
    )
  }

  static func prompt(_ summary: PlanSummary, packs: [PlanPackOption]) -> String {
    """
    \(summary.weekLabel). The learner made \(summary.total) mistakes in the last \(PlanSummary.windowDays) days.
    Mistake summary (JSON, most frequent first): \(summary.json())
    Listening scenes on the phone (JSON): \(PlanPackOption.json(packs))
    """
  }
}

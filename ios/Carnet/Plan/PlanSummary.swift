import Foundation

/// What the weekly planner is told about the learner: a short summary of the notebook, worked out in code.
/// One item per rule and word (a change, for other fixes), counted over the last 30 days. It holds the
/// learner's own short sentences (cut to `sentenceLimit`) and nothing else from the notebook: no ids, no
/// account, no timestamps beyond "days ago".
struct PlanSummary: Codable, Equatable, Sendable {
  struct Item: Codable, Equatable, Sendable {
    /// "R1", "R2"… in the order given to the model, most frequent first.
    var ref: String
    var rule: RuleKind
    /// The word the rule is about; for other fixes, the fix itself.
    var word: String
    /// Times seen in the window.
    var count: Int
    var lastSeenDaysAgo: Int
    var sources: [MistakeSource]
    /// "une ordinateur → un ordinateur", or "" for an explained line.
    var change: String
    /// The dictionary fact the card showed, if any.
    var fact: String
    /// The learner's latest sentence for it (or the heard line), cut short.
    var example: String
    /// A challenge review found the learner was right: not a mistake to practise.
    var overturned: Bool
  }

  static let windowDays = 30
  static let itemLimit = 40
  static let sentenceLimit = 120

  var items: [Item]
  /// Mistakes read: every sighting in the window, overturned ones left out.
  var total: Int
  var weekLabel: String

  var practisable: [Item] { items.filter { !$0.overturned } }
  func item(ref: String) -> Item? { items.first { $0.ref.caseInsensitiveCompare(ref.trimmingCharacters(in: .whitespaces)) == .orderedSame } }

  /// Builds the summary from the notebook as it is now.
  static func build(_ entries: [LedgerEntry], now: Date, calendar: Calendar = .current) -> PlanSummary {
    let start = now.addingTimeInterval(-Double(windowDays) * 86400)
    struct Group {
      var rule: RuleKind
      var word: String
      var count = 0
      var last: Date = .distantPast
      var sources: [MistakeSource] = []
      var latest: LedgerEntry?
      var overturned = true
    }
    var groups: [String: Group] = [:]
    var order: [String] = []
    for entry in entries {
      let inWindow = entry.seen.filter { $0 > start && $0 <= now.addingTimeInterval(3600) }
      // An entry whose sightings all fell out of the window is old news; an overturned one still counts
      // as present (with no sightings) so the planner knows the learner was right.
      guard !inWindow.isEmpty || (entry.overturned && entry.lastSeenAt > start) else { continue }
      let word = entry.rule == .other || entry.lemma.isEmpty ? otherWord(entry) : Lexicon.normalize(entry.lemma)
      let key = "\(entry.rule.rawValue)|\(word)"
      if groups[key] == nil { groups[key] = Group(rule: entry.rule, word: word); order.append(key) }
      var g = groups[key]!
      if !entry.overturned { g.count += inWindow.count; g.overturned = false }
      let last = inWindow.last ?? entry.lastSeenAt
      if !g.sources.contains(entry.source) { g.sources.append(entry.source) }
      if last >= g.last { g.last = last; g.latest = entry }
      groups[key] = g
    }
    var list = order.compactMap { groups[$0] }
    list.sort { ($0.overturned ? 0 : 1, $0.count, $0.last) > ($1.overturned ? 0 : 1, $1.count, $1.last) }
    list = Array(list.prefix(itemLimit))
    let today = calendar.startOfDay(for: now)
    let items = list.enumerated().map { n, g in
      let e = g.latest!
      let change = e.wrong.isEmpty && e.right.isEmpty ? "" : "\(e.wrong.isEmpty ? "(missing)" : e.wrong) → \(e.right.isEmpty ? "(remove)" : e.right)"
      let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: g.last), to: today).day ?? 0
      return Item(
        ref: "R\(n + 1)", rule: g.rule, word: g.word, count: g.count, lastSeenDaysAgo: max(0, days),
        sources: MistakeSource.allCases.filter(g.sources.contains), change: change, fact: e.fact,
        example: LedgerMapping.clip(e.sentence, sentenceLimit), overturned: g.overturned
      )
    }
    return PlanSummary(items: items, total: items.filter { !$0.overturned }.reduce(0) { $0 + $1.count }, weekLabel: weekLabel(now, calendar: calendar))
  }

  /// An other fix is named by its change; an explained line by the line.
  private static func otherWord(_ e: LedgerEntry) -> String {
    if e.wrong.isEmpty, e.right.isEmpty { return LedgerMapping.clip(Lexicon.normalize(e.sentence), 60) }
    return Lexicon.normalize(e.right.isEmpty ? e.wrong : e.right)
  }

  // Weeks

  /// "2026-W47": the ISO week, used as the plan's document id.
  static func weekId(_ date: Date) -> String {
    var iso = Calendar(identifier: .iso8601)
    iso.timeZone = .current
    let c = iso.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
    return String(format: "%04d-W%02d", c.yearForWeekOfYear ?? 0, c.weekOfYear ?? 0)
  }

  /// "Week of Nov 16": the Monday of this week.
  static func weekLabel(_ date: Date, calendar: Calendar = .current) -> String {
    var iso = Calendar(identifier: .iso8601)
    iso.timeZone = calendar.timeZone
    let monday = iso.dateInterval(of: .weekOfYear, for: date)?.start ?? date
    return "Week of " + monday.formatted(.dateTime.month(.abbreviated).day().locale(Locale(identifier: "en_US")))
  }

  // What the model reads

  /// The summary as compact JSON for the prompt. Field names are the ones the instructions use.
  func json() -> String {
    struct Line: Encodable {
      let ref: String, rule: String, word: String, count: Int, lastSeenDaysAgo: Int, sources: [String]
      let change: String?, fact: String?, example: String?, overturned: Bool?
    }
    let lines = items.map {
      Line(ref: $0.ref, rule: $0.rule.rawValue, word: $0.word, count: $0.count, lastSeenDaysAgo: $0.lastSeenDaysAgo,
           sources: $0.sources.map(\.rawValue), change: $0.change.isEmpty ? nil : $0.change,
           fact: $0.fact.isEmpty ? nil : $0.fact, example: $0.example.isEmpty ? nil : $0.example,
           overturned: $0.overturned ? true : nil)
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.withoutEscapingSlashes]
    return (try? encoder.encode(lines)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
  }
}

/// A listening scene the plan can point to: the bundled packs and any made since.
struct PlanPackOption: Codable, Equatable, Sendable {
  struct Scene: Codable, Equatable, Sendable {
    var scene: String
    var title: String
    var kind: String
  }

  var pack: String
  var title: String
  var scenes: [Scene]

  static func from(_ packs: [ListeningPack]) -> [PlanPackOption] {
    packs.map { p in
      PlanPackOption(pack: p.id, title: p.themeName ?? p.title, scenes: p.scenes.map { Scene(scene: $0.id, title: $0.title, kind: $0.kind) })
    }
  }

  static func json(_ options: [PlanPackOption]) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.withoutEscapingSlashes]
    return (try? encoder.encode(options)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
  }
}

import CryptoKit
import Foundation

/// Where a mistake was noted.
enum MistakeSource: String, Codable, Sendable, CaseIterable {
  /// A correction card on a sentence the learner wrote.
  case write
  /// A missed listening question, or a line the learner asked to have explained.
  case listen
  /// A correction a challenge review replaced with a different fix.
  case challenge
}

/// The kind of rule a mistake broke, decided in code from the change and the dictionary.
enum RuleKind: String, Codable, Sendable, CaseIterable {
  case gender
  case auxiliary
  case form
  case agreement
  case other

  /// Section titles in "My mistakes".
  var title: String {
    switch self {
    case .gender: "Noun gender"
    case .auxiliary: "être or avoir"
    case .form: "Verb forms"
    case .agreement: "Agreement"
    case .other: "Other fixes"
    }
  }
}

/// One mistake as it is kept in the notebook (`users/{uid}/mistakes/{id}`). The same lemma and rule share
/// one entry, so the count says how often it came back. It never holds a name or an email.
struct LedgerEntry: Codable, Equatable, Sendable, Identifiable {
  var id: String
  var source: MistakeSource
  var wrong: String
  var right: String
  var rule: RuleKind
  /// The word the rule is about ("bus", "arriver"); for other fixes, the fix itself.
  var lemma: String
  /// The dictionary fact shown on the card, if any ("bus is masculine").
  var fact: String
  /// The learner's own sentence (Write) or the heard line (Listen), the latest time it was seen.
  var sentence: String
  var createdAt: Date
  var lastSeenAt: Date
  var count: Int
  /// When it was seen, oldest first, the last `LedgerEntry.seenLimit` times.
  var seen: [Date]
  /// A challenge review put the learner's own words back.
  var overturned: Bool

  static let seenLimit = 30

  /// Size limits, the same as the security rules.
  enum Limit {
    static let short = 200
    static let lemma = 80
    static let sentence = 600
  }
}

/// A mistake about to be noted: what a card, a missed question or an explained line says, before it is
/// merged into the notebook.
struct MistakeDraft: Equatable, Sendable {
  var source: MistakeSource
  var wrong: String
  var right: String
  var rule: RuleKind
  var lemma: String
  var fact: String
  var sentence: String

  /// The notebook entry this draft belongs to: one per source group, rule and lemma (or, for other fixes,
  /// per change). Write and challenge share the Write group, so an overturned card finds its entry.
  var id: String { LedgerKey.id(source: source, rule: rule, lemma: lemma, wrong: wrong, right: right, sentence: sentence) }
}

enum LedgerKey {
  /// "w_" or "l_" and 16 hex digits of a SHA-256: no slashes or dots, and the same on every launch.
  /// An explained line with no fact has no change to key on, so its line is the key.
  static func id(source: MistakeSource, rule: RuleKind, lemma: String, wrong: String, right: String, sentence: String = "") -> String {
    let group = source == .listen ? "l" : "w"
    let subject: String
    if rule != .other, !lemma.isEmpty {
      subject = Lexicon.normalize(lemma)
    } else if wrong.isEmpty, right.isEmpty {
      subject = "line:" + Lexicon.normalize(sentence)
    } else {
      subject = "\(Lexicon.normalize(wrong))>\(Lexicon.normalize(right))"
    }
    let digest = SHA256.hash(data: Data("\(group)|\(rule.rawValue)|\(subject)".utf8))
    return group + "_" + digest.prefix(8).map { String(format: "%02x", $0) }.joined()
  }
}

/// Turns what the screens show into drafts. Pure: it reads the card, the line or the question and the
/// dictionary, never a model.
enum LedgerMapping {
  /// One draft per correction card. `corrected` is the corrected sentence, for the words after the change.
  static func draft(card: CheckPresentation.Card, sentence: String, corrected: String, lexicon: Lexicon = .shared) -> MistakeDraft {
    // The words after the change at the card's own place, not after the first "le" in the sentence.
    let after = ChangeSite.following(wrong: card.wrong, right: card.right, sentence: sentence, corrected: corrected, at: card.at)
    let (rule, lemma) = classify(wrong: card.wrong, right: card.right, facts: card.facts, corrected: corrected, following: after.map(\.key), lexicon: lexicon)
    let fact = card.facts.first { $0.status == .checked || $0.status.isCorrection || $0.status == .fromDictionary }?.text ?? ""
    var wrong = card.wrong, right = card.right
    // "la → le" reads better in the notebook as "la bus → le bus": add the noun the article goes with.
    if rule == .gender, !wrong.isEmpty, !right.isEmpty,
       !Tokenizer.tokens(right).contains(where: { lexicon.lookupNoun($0.key)?.lemma == lemma }),
       let next = after.first,
       lexicon.lookupNoun(next.key)?.lemma == lemma {
      wrong += " " + next.text
      right += " " + next.text
    }
    return MistakeDraft(
      source: .write, wrong: clip(wrong, LedgerEntry.Limit.short), right: clip(right, LedgerEntry.Limit.short),
      rule: rule, lemma: clip(lemma, LedgerEntry.Limit.lemma), fact: clip(fact, LedgerEntry.Limit.short),
      sentence: clip(sentence, LedgerEntry.Limit.sentence)
    )
  }

  /// The cards of one check, one draft per notebook entry (two cards about "bus" count once).
  static func drafts(for presentation: CheckPresentation, sentence: String, lexicon: Lexicon = .shared) -> [(card: Int, draft: MistakeDraft)] {
    var seen = Set<String>()
    var out: [(Int, MistakeDraft)] = []
    for card in presentation.cards {
      let d = draft(card: card, sentence: sentence, corrected: presentation.corrected, lexicon: lexicon)
      if seen.insert(d.id).inserted { out.append((card.id, d)) }
    }
    return out
  }

  /// A listening question answered wrong: the pick and the right choice, with the question as the line.
  static func missedQuestion(prompt: String, picked: String, answer: String) -> MistakeDraft {
    MistakeDraft(
      source: .listen, wrong: clip(picked, LedgerEntry.Limit.short), right: clip(answer, LedgerEntry.Limit.short),
      rule: .other, lemma: "", fact: "", sentence: clip(prompt, LedgerEntry.Limit.sentence)
    )
  }

  /// A heard line the learner asked to have explained. The rule comes from the first fact the dictionary
  /// confirmed or corrected about a word in the line, and shown on the sheet (`shown`), so the entry's
  /// word and its fact are the same; with none, it is filed under other fixes.
  static func explainedLine(_ line: String, facts: [GrammarFact], report: CheckReport, shown: [CheckPresentation.FactLine]) -> MistakeDraft {
    var rule = RuleKind.other
    var lemma = ""
    let shownTexts = Set(shown.map { $0.text.lowercased() })
    for (i, fact) in facts.enumerated() {
      let record = report.status(mistake: 0, fact: i)
      guard let status = record?.status, status == .confirmed || status == .corrected,
            shownTexts.contains(CheckPresentation.factLine(fact, record: record).text.lowercased()),
            let kind = RuleKind(rawValue: Lexicon.normalize(fact.kind)), kind != .other else { continue }
      rule = kind
      lemma = Lexicon.normalize(fact.word)
      break
    }
    let fact = shown.first { $0.status == .checked || $0.status.isCorrection }?.text ?? ""
    return MistakeDraft(
      source: .listen, wrong: "", right: "", rule: rule, lemma: clip(lemma, LedgerEntry.Limit.lemma),
      fact: clip(fact, LedgerEntry.Limit.short), sentence: clip(line, LedgerEntry.Limit.sentence)
    )
  }

  /// The rule and the word it is about. A fact the dictionary stands behind decides first (its sentence
  /// is one `CheckPresentation.claim` wrote); otherwise the change itself is read against the dictionary.
  /// `following` is the words after the change in the corrected sentence (`ChangeSite`); without it, the
  /// words after the first place `right` appears.
  static func classify(wrong: String, right: String, facts: [CheckPresentation.FactLine], corrected: String, following given: [String]? = nil, lexicon: Lexicon = .shared) -> (RuleKind, String) {
    for line in facts where line.status == .checked || line.status.isCorrection || line.status == .fromDictionary {
      if let parsed = parse(claim: line.text, lexicon: lexicon) { return parsed }
    }
    let w = Tokenizer.tokens(wrong).map(\.key)
    let r = Tokenizer.tokens(right).map(\.key)
    var following: [String] = given.map { Array($0.prefix(3)) } ?? []
    if given == nil, !right.isEmpty, let range = Tokenizer.find(right, in: corrected) {
      following = Array(Tokenizer.tokens(String(corrected[range.upperBound...])).prefix(3).map(\.key))
    }
    let ws = Set(w), rs = Set(r)

    // Gender: the article or possessive switched in front of a noun the dictionary knows.
    let masculine: Set<String> = ["le", "un", "mon", "ton", "son", "ce", "cet", "du", "au"]
    let feminine: Set<String> = ["la", "une", "ma", "ta", "sa", "cette"]
    let articles = masculine.union(feminine)
    if !ws.isDisjoint(with: articles) || !rs.isDisjoint(with: articles) {
      // The first noun after the article decides, as on the card (`DiffExplainer.firstNoun`).
      if let noun = DiffExplainer.firstNoun(in: r + following, lexicon: lexicon) {
        let rightGender = noun.gender == "m" ? !rs.isDisjoint(with: masculine) : !rs.isDisjoint(with: feminine)
        let otherGender = noun.gender == "m" ? !ws.isDisjoint(with: feminine) : !ws.isDisjoint(with: masculine)
        if rightGender, otherGender { return (.gender, noun.lemma) }
      }
    }

    // Auxiliary: avoir became être, or the other way, before a past participle.
    let avoir: Set<String> = ["ai", "as", "a", "avons", "avez", "ont"]
    let etre: Set<String> = ["suis", "es", "est", "sommes", "êtes", "sont"]
    if (!ws.isDisjoint(with: avoir) && !rs.isDisjoint(with: etre)) || (!ws.isDisjoint(with: etre) && !rs.isDisjoint(with: avoir)) {
      for candidate in r + following {
        if let verb = lexicon.verb(forParticiple: candidate) { return (.auxiliary, verb) }
      }
    }

    // Agreement or a verb form: a word swapped for another form of the same lemma.
    for old in w where !rs.contains(old) {
      for new in r where !ws.contains(new) {
        let shared = lexicon.lemmas(of: old).intersection(lexicon.lemmas(of: new))
        if let rule = sharedLemmaRule(new: new, shared: shared, lexicon: lexicon) { return rule }
      }
    }
    let subject = right.isEmpty ? wrong : right
    return (.other, Lexicon.normalize(subject))
  }

  /// The rule for a word swapped for another form of a lemma, read from the lemmas both words share.
  /// When several share them, the choice never rests on spelling order:
  /// - a participle that agrees with être is its verb's agreement ("arrivé" → "arrivée": arriver);
  /// - then an adjective's form is its agreement ("parfait" → "parfaite": the participle of parfaire,
  ///   which takes avoir, agrees only with a direct object before it);
  /// - then a noun's plural is left to the other rules, like any noun's ("entreprise" → "entreprises",
  ///   not entreprendre);
  /// - then the more frequent verb is meant ("parions" → "pariez" is parier, not parer): its participle
  ///   is agreement, any other of its forms a verb form.
  /// No two adjective entries or two noun entries share two forms, so only verbs are ever ranked.
  static func sharedLemmaRule(new: String, shared: Set<String>, lexicon: Lexicon) -> (RuleKind, String)? {
    let verbs = shared.filter { lexicon.verbs[$0] != nil }
    let agreesWithEtre = verbs.filter { lexicon.auxiliary(of: $0) != "avoir" && lexicon.agreedForms(of: $0).contains(new) }
    if let verb = lexicon.mostFrequent(of: agreesWithEtre) { return (.agreement, verb) }
    // A small grammar word is never the adjective meant, even when the lexicon has an adjective spelt
    // like it ("tu, tue, tus, tues", taire's participle): "tue" → "tues" is tuer, not "tu".
    let adjectives = shared.filter { lemma in
      guard !Lexicon.isClosedClass(lemma), let a = lexicon.adjectives[lemma] else { return false }
      return [a.ms, a.fs, a.mp, a.fp].contains { $0.map(Lexicon.formKey) == new }
    }
    if let adjective = adjectives.min() { return (.agreement, adjective) }
    // A lemma can be a noun and a verb ("le savoir"): only the noun's own singular or plural counts.
    if shared.contains(where: { lemma in
      lexicon.nouns[lemma].map { Lexicon.formKey(lemma) == new || $0.pl.map(Lexicon.formKey) == new } ?? false
    }) { return nil }
    guard let verb = lexicon.mostFrequent(of: verbs) else { return nil }
    return (lexicon.agreedForms(of: verb).contains(new) ? .agreement : .form, verb)
  }

  /// Reads back a fact sentence: "bus is masculine", "arriver takes être in the passé composé",
  /// "venir: veniez (subjonctif)", "aller: allées".
  static func parse(claim text: String, lexicon: Lexicon = .shared) -> (RuleKind, String)? {
    if let r = text.range(of: " is masculine", options: .anchored.union(.backwards)) ?? text.range(of: " is feminine", options: .anchored.union(.backwards)) {
      return (.gender, Lexicon.normalize(String(text[..<r.lowerBound])))
    }
    if let r = text.range(of: " takes ") , text.hasSuffix("in the passé composé") {
      return (.auxiliary, Lexicon.normalize(String(text[..<r.lowerBound])))
    }
    if let colon = text.firstIndex(of: ":") {
      let word = Lexicon.normalize(String(text[..<colon]))
      // `CheckPresentation.claim` writes agreement and verb-form facts the same way. With no tense, a
      // participle or an adjective form is an agreement ("aller: allées"), as `classify` reads a change.
      let value = String(text[text.index(after: colon)...])
      if !value.contains("("), let last = Tokenizer.tokens(value).last?.key,
         lexicon.isPastParticiple(last) || lexicon.adjectiveForms(of: last) != nil {
        return (.agreement, word)
      }
      return (.form, word)
    }
    return nil
  }

  static func clip(_ s: String, _ max: Int) -> String {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    return t.count <= max ? t : String(t.prefix(max))
  }
}

/// Merging a draft into the notebook, and the small "seen before" line. Pure, so tests pass the clock.
enum LedgerRules {
  /// A re-check of the same sentence soon after is the same moment, not a new mistake.
  static let recheckWindow: TimeInterval = 30 * 60

  static func isRecheck(_ entry: LedgerEntry, draft: MistakeDraft, now: Date) -> Bool {
    entry.sentence == draft.sentence && now.timeIntervalSince(entry.lastSeenAt) < recheckWindow && !entry.overturned
  }

  /// The entry after this draft is seen: a new entry, or the old one with one more sighting.
  static func merge(_ existing: LedgerEntry?, draft: MistakeDraft, now: Date) -> LedgerEntry {
    guard var e = existing else {
      return LedgerEntry(
        id: draft.id, source: draft.source, wrong: draft.wrong, right: draft.right, rule: draft.rule,
        lemma: draft.lemma, fact: draft.fact, sentence: draft.sentence,
        createdAt: now, lastSeenAt: now, count: 1, seen: [now], overturned: false
      )
    }
    if isRecheck(e, draft: draft, now: now) { return e }
    if e.overturned {
      // The review put the learner's words back last time; this is a fresh mistake on the same word. The
      // overturned sighting leaves the list too, so the times seen (the weekly plan's counts, "You've
      // written this 3 times") agree with the count.
      e.overturned = false
      if !e.seen.isEmpty { e.seen.removeLast() }
    } else {
      e.count += 1
    }
    e.source = draft.source
    e.wrong = draft.wrong
    e.right = draft.right
    if !draft.fact.isEmpty { e.fact = draft.fact }
    e.sentence = draft.sentence
    e.lastSeenAt = max(now, e.createdAt)
    e.seen = Array((e.seen + [now]).suffix(LedgerEntry.seenLimit))
    return e
  }

  /// The entry after a challenge review of the card it came from. Nil when nothing changes.
  static func applyReview(_ entry: LedgerEntry, outcome: ReviewDecision.Outcome, learnersWords: Bool, settled: String, fact: String?) -> LedgerEntry? {
    guard outcome == .overturned else { return nil }
    var e = entry
    if learnersWords {
      // This time the learner was right. Earlier sightings stay; only this one is taken back.
      if e.count > 1 {
        e.count -= 1
        if e.seen.count > 1 { e.seen.removeLast() }
        e.lastSeenAt = max(e.seen.last ?? e.lastSeenAt, e.createdAt)
      } else {
        e.overturned = true
      }
    } else {
      e.source = .challenge
      e.right = LedgerMapping.clip(settled, LedgerEntry.Limit.short)
      if let fact, !fact.isEmpty { e.fact = LedgerMapping.clip(fact, LedgerEntry.Limit.short) }
    }
    return e
  }

  /// The line under a new card when the same lemma and rule were seen before: "You wrote this last week
  /// too", or "You've written this 3 times this month". `previous` is the entry before this check.
  static func seenBefore(_ previous: LedgerEntry?, draft: MistakeDraft, now: Date, calendar: Calendar = .current) -> String? {
    guard let previous, !previous.overturned, previous.source != .listen else { return nil }
    var earlier = previous.seen.filter { $0 <= now }
    // A re-check of the same sentence: its last sighting is this same moment.
    if isRecheck(previous, draft: draft, now: now) { earlier = Array(earlier.dropLast()) }
    guard let last = earlier.last else { return nil }
    let monthAgo = now.addingTimeInterval(-30 * 86400)
    let thisMonth = earlier.filter { $0 > monthAgo }.count + 1
    if thisMonth >= 3 { return "You've written this \(thisMonth) times this month" }
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: last), to: calendar.startOfDay(for: now)).day ?? 0
    switch days {
    case ..<1: return "You wrote this earlier today too"
    case 1: return "You wrote this yesterday too"
    case 2 ... 6: return "You wrote this a few days ago too"
    case 7 ... 13: return "You wrote this last week too"
    case 14 ... 31: return "You wrote this a few weeks ago too"
    default: return "You wrote this before too"
    }
  }
}

/// A challenge kept in the notebook (`users/{uid}/challenges/{id}`) so a queued one survives closing the app.
struct StoredChallenge: Codable, Equatable, Sendable, Identifiable {
  enum Status: String, Codable, Sendable {
    case queued
    case reviewing
    case decided
    case failed
  }

  var id: String
  var call: ReviewCall
  /// The notebook entry of the challenged card ("" when there is none).
  var mistakeId: String
  var status: Status
  var outcome: ReviewDecision.Outcome?
  var settled: String
  var model: String
  var createdAt: Date
  var updatedAt: Date

  enum Limit {
    static let reasons = 1000
    static let explanation = 1000
    /// The security rules' limit on a model name.
    static let model = 60
  }

  /// A call with its text cut to the security rules' limits.
  static func fitted(_ call: ReviewCall) -> ReviewCall {
    ReviewCall(
      sentence: LedgerMapping.clip(call.sentence, LedgerEntry.Limit.sentence),
      corrected: LedgerMapping.clip(call.corrected, LedgerEntry.Limit.sentence),
      wrong: LedgerMapping.clip(call.wrong, LedgerEntry.Limit.short),
      right: LedgerMapping.clip(call.right, LedgerEntry.Limit.short),
      reasons: LedgerMapping.clip(call.reasons.joined(separator: "\n"), Limit.reasons).split(separator: "\n").map(String.init),
      explanation: call.explanation.map { LedgerMapping.clip($0, Limit.explanation) },
      at: call.at,
      // Kept while the app is open, so a challenge queued with no signal still never asks the model that
      // made the correction first. The notebook's copy in Firestore doesn't store it.
      correctedBy: call.correctedBy.map { LedgerMapping.clip($0, Limit.model) }
    )
  }
}

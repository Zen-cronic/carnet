import Foundation

/// One correction the learner challenges: the call the check made on their sentence, on the device or,
/// after "Check it in the cloud instead" or on an iPhone without Apple Intelligence, in the cloud.
struct ReviewCall: Codable, Sendable, Equatable, Hashable {
  /// The learner's sentence.
  let sentence: String
  /// The sentence as the check corrected it.
  let corrected: String
  /// The learner's words the call changed (empty when it added a word).
  let wrong: String
  /// What the call changed them to (empty when it removed them).
  let right: String
  /// The reasons the card gave, as plain lines ("bus is masculine").
  let reasons: [String]
  /// The model's explanation on the card, if any.
  let explanation: String?
  /// Where `wrong` starts in the sentence, as a word index (`Tokenizer.tokens`), when the card recorded it.
  /// The notebook's copy in Firestore doesn't keep it; `ReviewGate.spanRange` then finds the place from
  /// where the corrected sentence differs.
  let at: Int?
  /// The cloud model that made the correction (the check's cloud model, `check_cloud_model`), or nil when
  /// Apple's on-device model made it. The referee's wording and its first model depend on it
  /// (`CallReviewer.instructions(for:)`, `CallReviewer.Plan.first(notBy:)`). A challenge read back from the
  /// notebook doesn't keep it, and reads as made on the device.
  let correctedBy: String?

  init(sentence: String, corrected: String, wrong: String, right: String, reasons: [String] = [], explanation: String? = nil, at: Int? = nil, correctedBy: String? = nil) {
    self.sentence = sentence
    self.corrected = corrected
    self.wrong = wrong
    self.right = right
    self.reasons = reasons
    self.explanation = explanation
    self.at = at
    self.correctedBy = correctedBy
  }

  /// The call on a mistake card, in the sentence it belongs to.
  init(card: CheckPresentation.Card, context: WhyContext) {
    self.init(
      sentence: context.sentence,
      corrected: context.corrected,
      wrong: card.wrong,
      right: card.right,
      reasons: card.facts.map(\.text),
      explanation: card.explanation,
      at: card.at,
      correctedBy: context.correctedBy
    )
  }
}

/// A grammar fact as the cloud model writes it in JSON.
struct RefereeFact: Codable, Sendable, Equatable {
  var kind: String
  var word: String
  var value: String
  var tense: String?
  var person: Int?

  var grammarFact: GrammarFact {
    GrammarFact(kind: kind, word: word, value: value, tense: tense ?? "", person: person ?? 0)
  }

  init(kind: String, word: String, value: String, tense: String? = nil, person: Int? = nil) {
    self.kind = kind
    self.word = word
    self.value = value
    self.tense = tense
    self.person = person
  }
}

/// The cloud model's review, exactly as it came back (JSON constrained by `CallReviewer.schema`).
struct RefereeAnswer: Codable, Sendable, Equatable {
  /// "stands", "overturned" or "unsure".
  var verdict: String
  /// The words that should replace the learner's span: the call's own fix when it stands, the learner's
  /// words when they were right, or another fix.
  var correction: String
  var facts: [RefereeFact]
  var explanation: String

  static func decode(_ text: String) throws -> RefereeAnswer {
    var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
    // Some models wrap JSON in a code fence even with a JSON response type.
    if body.hasPrefix("```") {
      body = body.split(separator: "\n", omittingEmptySubsequences: false).dropFirst().joined(separator: "\n")
      if let fence = body.range(of: "```", options: .backwards) { body = String(body[..<fence.lowerBound]) }
    }
    guard !body.isEmpty else { throw SceneDraft.DecodeError.empty }
    do {
      var answer = try JSONDecoder().decode(RefereeAnswer.self, from: Data(body.utf8))
      answer.facts = Array(answer.facts.prefix(3))
      return answer
    } catch {
      // Classified as "bad json", so the ladder moves on to the next model.
      throw SceneDraft.DecodeError.badJSON(String(describing: error).prefix(160).description)
    }
  }
}

/// What the learner sees after a review. Code decides it from the cloud model's structured answer and
/// the dictionary's rulings; the model's prose never decides anything.
struct ReviewDecision: Equatable, Sendable {
  enum Outcome: String, Codable, Sendable {
    case stands
    case overturned
    case inconclusive
  }

  enum Reason: Equatable, Sendable {
    case none
    /// The cloud model said it could not tell.
    case refereeUnsure
    /// The dictionary corrected or removed a fact the review relied on (the claim as the dictionary has it).
    case dictionaryDisagreed(String)
    /// The review said overturned but proposed the call's own fix.
    case sameAsCall
    /// The review's fix has a word the dictionary doesn't know and the learner didn't write.
    case unknownWord(String)
    /// The review proposed a third fix and the dictionary confirmed none of its facts.
    case noCheckedFact
  }

  /// A fact shown on the review, with the dictionary's mark.
  struct ShownFact: Equatable, Sendable {
    /// After the dictionary check: a corrected fact carries the dictionary's value.
    let fact: GrammarFact
    let line: CheckPresentation.FactLine
  }

  let outcome: Outcome
  let reason: Reason
  /// The words the review settles on: the review's fix when the call is overturned, the call's own fix otherwise.
  let settled: String
  /// True when an overturn puts back the learner's own words.
  let learnersWords: Bool
  let facts: [ShownFact]
  /// The cloud model's explanation after the dictionary check.
  let explanation: String
  /// The explanation is shown as text only beside a confirmed fact and with no corrected one.
  let showsExplanation: Bool
  /// Every ruling the dictionary made on the review, for the export.
  let records: [FactCheckRecord]
}

/// Turns the cloud model's answer into a decision. Generic: it reads the structured answer, the call and
/// the dictionary, nothing about particular sentences.
enum ReviewGate {
  static func decide(call: ReviewCall, answer: RefereeAnswer, lexicon: Lexicon = .shared) -> ReviewDecision {
    let verdict = Lexicon.normalize(answer.verdict)
    let correction = answer.correction.trimmingCharacters(in: .whitespacesAndNewlines)
    let overturning = verdict == "overturned"
    let settled = overturning ? correction : call.right
    let settledSentence = overturning ? replacing(call.wrong, with: correction, in: call.sentence, at: call.at, corrected: call.corrected, fallback: call.corrected) : call.corrected

    // The dictionary checker the "Why?" sheet uses, on the review's facts and explanation.
    let (checked, report) = WhyExplainer.check(
      ChangeExplanation(facts: answer.facts.map(\.grammarFact), explanation: answer.explanation),
      sentence: call.sentence, corrected: settledSentence, wrong: call.wrong, right: settled, lexicon: lexicon
    )
    // The words a fact must be about: the call's change and the review's, with the two words after each.
    let about = WhyPresentation.changeWords(sentence: call.sentence, corrected: call.corrected, wrong: call.wrong, right: call.right, lexicon: lexicon)
      .union(WhyPresentation.changeWords(sentence: call.sentence, corrected: settledSentence, wrong: call.wrong, right: settled, lexicon: lexicon))
    let written = Set(Tokenizer.tokens(settled).map(\.key) + WhyPresentation.following(settled, in: settledSentence))
    let wrongWords = Set(Tokenizer.tokens(call.wrong).map(\.key))
    let settledWords = Set(Tokenizer.tokens(settled).map(\.key))

    var shown: [ReviewDecision.ShownFact] = []
    func add(_ fact: GrammarFact, _ line: CheckPresentation.FactLine) {
      if !shown.contains(where: { $0.line.text.lowercased() == line.text.lowercased() }) {
        shown.append(.init(fact: fact, line: line))
      }
    }
    for (i, fact) in checked.facts.enumerated() {
      let line = CheckPresentation.factLine(fact, record: report.status(mistake: 0, fact: i))
      guard line.status == .checked || line.status.isCorrection,
            WhyPresentation.concerns(fact.word, about, lexicon: lexicon) else { continue }
      let k = Lexicon.normalize(fact.kind)
      if k == "form" || k == "agreement", let last = Tokenizer.tokens(fact.value).last?.key {
        // A verb form that is only the learner's wrong word, or a form the settled words don't write.
        if wrongWords.contains(last), !settledWords.contains(last) { continue }
        if FactVerifier.statedAuxiliary(fact.value) == nil, !written.contains(last) { continue }
      }
      add(fact, line)
    }
    for record in report.records where record.source == .explanation {
      guard WhyPresentation.concerns(record.word, about, lexicon: lexicon) else { continue }
      let word = Lexicon.normalize(record.word)
      let value = record.dictionary ?? record.stated
      let fact = GrammarFact(kind: record.kind, word: word, value: value, tense: "", person: 0)
      switch record.status {
      case .confirmed:
        add(fact, .init(text: CheckPresentation.claim(kind: record.kind, word: word, value: record.stated), status: .checked))
      case .corrected:
        add(fact, .init(
          text: CheckPresentation.claim(kind: record.kind, word: word, value: value),
          status: .corrected(modelSaid: CheckPresentation.valueWord(kind: record.kind, value: record.stated))
        ))
      case .dropped, .unverified:
        break
      }
    }

    let explanation = checked.explanation.trimmingCharacters(in: .whitespacesAndNewlines)
    let overruled = shown.contains { $0.line.status.isCorrection }
    let confirmed = shown.contains { $0.line.status == .checked }
    func decision(_ outcome: ReviewDecision.Outcome, _ reason: ReviewDecision.Reason = .none) -> ReviewDecision {
      let final = outcome == .overturned ? settled : call.right
      return ReviewDecision(
        outcome: outcome, reason: reason, settled: final,
        learnersWords: outcome == .overturned && sameWords(settled, call.wrong),
        facts: shown, explanation: explanation,
        showsExplanation: !explanation.isEmpty && confirmed && !overruled,
        records: report.records
      )
    }

    guard verdict == "stands" || verdict == "overturned" else { return decision(.inconclusive, .refereeUnsure) }
    // A fact about the change the dictionary corrected or removed: the review stands on a wrong fact.
    if let disputed = report.records.first(where: { ($0.status == .corrected || $0.status == .dropped) && WhyPresentation.concerns($0.word, about, lexicon: lexicon) }) {
      let claim = CheckPresentation.claim(kind: disputed.kind, word: Lexicon.normalize(disputed.word), value: disputed.dictionary ?? disputed.stated)
      return decision(.inconclusive, .dictionaryDisagreed(disputed.status == .corrected ? claim : ""))
    }
    guard overturning else { return decision(.stands) }
    if sameWords(correction, call.right) { return decision(.inconclusive, .sameAsCall) }
    let learnerWrote = Set(Tokenizer.tokens(call.sentence).map(\.key))
    if let unknown = Tokenizer.tokens(correction).first(where: { !lexicon.knows($0.key) && !learnerWrote.contains($0.key) }) {
      return decision(.inconclusive, .unknownWord(unknown.text))
    }
    if sameWords(correction, call.wrong) {
      // Putting the learner's words back needs no fact of its own, but it can't go against the dictionary:
      // when the dictionary backs the call by itself ("fromage is masculine" for "la fromage → le fromage"),
      // the review is wrong about it.
      if let backed = dictionaryBacking(call, lexicon: lexicon) { return decision(.inconclusive, .dictionaryDisagreed(backed)) }
      return decision(.overturned)
    }
    return confirmed ? decision(.overturned) : decision(.inconclusive, .noCheckedFact)
  }

  /// The fact the dictionary gives for the call on its own, as the check screen finds it for a change the
  /// model didn't explain (`DiffExplainer`): an article's gender before its noun, or être for avoir.
  static func dictionaryBacking(_ call: ReviewCall, lexicon: Lexicon = .shared) -> String? {
    let wrong = Tokenizer.tokens(call.wrong).map(\.key)
    let right = Tokenizer.tokens(call.right).map(\.key)
    // The words after the change at its own place: a bare article ("le") may also appear earlier.
    let after = ChangeSite.following(wrong: call.wrong, right: call.right, sentence: call.sentence, corrected: call.corrected, at: call.at).map(\.key)
    for hunk in WordDiff.hunks(wrong, right) {
      let following = Array((right[hunk.new.upperBound...] + after).prefix(3))
      if let fact = DiffExplainer.explain(wrong: Array(wrong[hunk.old]), right: Array(right[hunk.new]), following: following, lexicon: lexicon) {
        return fact
      }
    }
    return nil
  }

  /// Same words, ignoring case, apostrophe style and punctuation at the edges.
  static func sameWords(_ a: String, _ b: String) -> Bool {
    Tokenizer.tokens(a).map(\.key) == Tokenizer.tokens(b).map(\.key)
  }

  /// The learner's sentence with the challenged span replaced by the review's words, at the place the
  /// call changed it (see `spanRange`), not wherever the same words first appear.
  static func replacing(_ span: String, with words: String, in sentence: String, at: Int? = nil, corrected: String? = nil, fallback: String) -> String {
    guard !span.isEmpty, let range = spanRange(span, in: sentence, at: at, corrected: corrected) else { return fallback }
    var out = sentence
    out.replaceSubrange(range, with: words)
    return out
  }

  /// Where the challenged words are in the learner's sentence. In order: the word index the card recorded,
  /// when the words are there; else the place the corrected sentence changed ("la tasse … la bureau" →
  /// "… le bureau" is the second "la"); else the first place they appear.
  static func spanRange(_ span: String, in sentence: String, at: Int? = nil, corrected: String? = nil) -> Range<String.Index>? {
    let needle = Tokenizer.tokens(span).map(\.key)
    let hay = Tokenizer.tokens(sentence)
    guard !needle.isEmpty, hay.count >= needle.count else { return nil }
    let starts = (0 ... hay.count - needle.count).filter { hay[$0 ..< $0 + needle.count].map(\.key) == needle }
    func range(_ start: Int) -> Range<String.Index> { hay[start].range.lowerBound ..< hay[start + needle.count - 1].range.upperBound }
    guard let first = starts.first else { return nil }
    if let at, starts.contains(at) { return range(at) }
    if let corrected, starts.count > 1 {
      let changed = WordDiff.hunks(hay.map(\.key), Tokenizer.tokens(corrected).map(\.key)).map(\.old).filter { !$0.isEmpty }
      if let start = starts.first(where: { s in changed.contains { $0.overlaps(s ..< s + needle.count) } }) { return range(start) }
    }
    return range(first)
  }
}

/// Everything one finished review produced, for the screen and the export.
struct ReviewResult: Equatable, Sendable {
  let call: ReviewCall
  let answer: RefereeAnswer
  let decision: ReviewDecision
  /// The model in the ladder that answered.
  let model: String
  /// The version the server reports, when it reports one.
  let modelVersion: String?
  let attempts: [ModelAttempt]
  let milliseconds: Int
}

/// Where a challenge is. Pure, so every transition is tested without the network.
enum ReviewPhase: Equatable, Sendable {
  case idle
  /// Offline: the challenge waits and runs when the phone is back online.
  case waitingForSignal
  case reviewing
  case decided(ReviewResult)
  /// The review could not finish (not offline); the learner can try again.
  case failed(String)
}

enum ReviewEvent: Equatable, Sendable {
  /// The learner tapped Challenge.
  case challenge(online: Bool)
  /// The network came or went.
  case connectivity(online: Bool)
  case finished(ReviewResult)
  case failed(CloudFailure, message: String)
}

enum ReviewMachine {
  enum Effect: Equatable { case none, startReview }

  static func next(_ phase: ReviewPhase, _ event: ReviewEvent) -> (ReviewPhase, Effect) {
    switch (phase, event) {
    case let (.idle, .challenge(online)), let (.failed, .challenge(online)):
      return online ? (.reviewing, .startReview) : (.waitingForSignal, .none)
    case (.waitingForSignal, .connectivity(online: true)):
      return (.reviewing, .startReview)
    case let (.reviewing, .finished(result)):
      return (.decided(result), .none)
    case (.reviewing, .failed(.offline, _)):
      // The signal dropped during the call: queue it again.
      return (.waitingForSignal, .none)
    case let (.reviewing, .failed(_, message)):
      return (.failed(message), .none)
    default:
      // One review per call: a decided challenge stays decided, and a running or queued one is not restarted.
      return (phase, .none)
    }
  }
}

/// Every line the challenge shows. No middle dots: a sentence or a comma does the job.
enum ReviewCopy {
  static let button = "Challenge"
  static let reviewingButton = "Reviewing"
  static let waitingButton = "Waiting for signal"
  static let sheetTitle = "Challenge"
  static let callHeading = "The correction on this iPhone"
  static let cloudCallHeading = "The correction made in the cloud"
  static let preparedCallHeading = "The prepared correction"

  /// The heading over the challenged change: who made it. A prepared example ("Try it") was made by no
  /// model just now, and a cloud check's change wasn't made on this iPhone.
  static func callHeading(_ context: WhyContext) -> String {
    context.prepared ? preparedCallHeading : context.correctedBy == nil ? callHeading : cloudCallHeading
  }
  static let reviewHeading = "The review"
  static let reviewing = "Reviewing this correction in the cloud…"
  static let waitingTitle = "Waiting for signal"
  static let waitingBody = "The review runs in the cloud. It will start by itself when this iPhone is back online, and you can close this."
  static let failedTitle = "Couldn't finish the review"
  static let retry = "Try again"
  /// A challenge whose review failed after its card was gone, in "My mistakes".
  static let unfinishedTitle = "Reviews that couldn't finish"
  static let unfinished = "The cloud models were busy or turned the review down. The correction is unchanged."
  static let refereeProse = "What the referee wrote (not checked)"

  static func title(_ outcome: ReviewDecision.Outcome) -> String {
    switch outcome {
    case .stands: "Correction upheld"
    case .overturned: "Correction overturned"
    case .inconclusive: "Inconclusive"
    }
  }

  static func icon(_ outcome: ReviewDecision.Outcome) -> String {
    switch outcome {
    case .stands: "checkmark"
    case .overturned: "arrow.uturn.backward"
    case .inconclusive: "questionmark"
    }
  }

  static func body(_ d: ReviewDecision) -> String {
    switch d.outcome {
    case .stands:
      return "The review agrees with the correction."
    case .overturned:
      return d.learnersWords ? "Your words were right. The correction is withdrawn." : "The review replaces the correction."
    case .inconclusive:
      let stays = "The correction stays as it was."
      switch d.reason {
      case .refereeUnsure, .none:
        return "The review couldn't decide from this sentence. \(stays)"
      case let .dictionaryDisagreed(claim):
        return claim.isEmpty
          ? "The review relied on a fact the dictionary disagrees with, so it doesn't count. \(stays)"
          : "The review relied on a fact the dictionary disagrees with (\(claim)), so it doesn't count. \(stays)"
      case .sameAsCall:
        return "The review contradicted itself, so it doesn't count. \(stays)"
      case let .unknownWord(word):
        return "The review suggested \u{201C}\(word)\u{201D}, a word the dictionary doesn't know, so it doesn't count. \(stays)"
      case .noCheckedFact:
        return "The review suggested a different fix, but the dictionary couldn't confirm any of its facts. \(stays)"
      }
    }
  }

  /// "Reviewed in the cloud by gemini-3.5-flash-lite, checked against a French dictionary". Always names the
  /// model that answered. When another model was asked first, the note says what happened to it, read from
  /// this review's own attempts (not today's settings): it answered but couldn't settle the call, it was busy,
  /// or it gave no usable answer.
  static func source(model: String, attempts: [ModelAttempt]) -> String {
    var note = ""
    if let first = attempts.first, first.model != model {
      let outcome = first.outcome
      if outcome == "ok" {
        note = " after \(first.model) couldn't settle it"
      } else if outcome == "timeout" || outcome == "http 429" || outcome.hasPrefix("http 5") {
        note = " (\(first.model) was busy)"
      } else {
        note = " (\(first.model) gave no usable answer)"
      }
    }
    return "Reviewed in the cloud by \(model)\(note), checked against a French dictionary"
  }

  static func took(milliseconds: Int) -> String {
    "Took \(String(format: "%.1f", Double(milliseconds) / 1000)) s"
  }
}

import Foundation
import Testing
@testable import Carnet

/// A clock that sleeps until the test moves it on, and records every wait asked for.
final class ManualClock: ClockSleeping, @unchecked Sendable {
  private let lock = NSLock()
  private var sleepers: [(id: UUID, continuation: CheckedContinuation<Void, any Error>)] = []
  private var waits: [Duration] = []

  var requested: [Duration] { lock.withLock { waits } }

  func sleep(for duration: Duration) async throws {
    let id = UUID()
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, any Error>) in
        lock.withLock {
          waits.append(duration)
          if Task.isCancelled { c.resume(throwing: CancellationError()) } else { sleepers.append((id, c)) }
        }
      }
    } onCancel: {
      let gone = lock.withLock { () -> CheckedContinuation<Void, any Error>? in
        guard let i = sleepers.firstIndex(where: { $0.id == id }) else { return nil }
        return sleepers.remove(at: i).continuation
      }
      gone?.resume(throwing: CancellationError())
    }
  }

  /// Ends every wait in progress.
  func advance() {
    let ready = lock.withLock { () -> [CheckedContinuation<Void, any Error>] in
      let out = sleepers.map(\.continuation)
      sleepers = []
      return out
    }
    ready.forEach { $0.resume() }
  }
}

/// Waits (briefly) for a condition other tasks make true.
@MainActor
func eventually(_ condition: @MainActor () -> Bool) async {
  for _ in 0 ..< 400 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
}

/// The mistake notebook: what a card becomes, the "seen before" line, the stored fields, the challenge
/// queue that survives closing the app, and that the notebook never reaches a model. Daily-life sentences;
/// none come from the eval set.
@Suite("Mistake notebook")
@MainActor
struct LedgerTests {
  private let now = Date(timeIntervalSince1970: 1_795_000_000) // a fixed Wednesday
  private var calendar: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "America/Toronto")!
    return c
  }

  private func days(_ n: Double) -> Date { now.addingTimeInterval(-n * 86400) }

  private func card(_ wrong: String, _ right: String, facts: [CheckPresentation.FactLine] = []) -> CheckPresentation.Card {
    CheckPresentation.Card(id: 0, wrong: wrong, right: right, explanation: nil, facts: facts, source: .model)
  }

  private func present(_ input: String, corrected: String, _ mistakes: [Mistake]) -> CheckPresentation {
    let (checked, report) = AnswerChecker.check(CheckResult(corrected: corrected, mistakes: mistakes))
    return CheckPresentation(input: input, checked: checked, report: report)
  }

  private func busDraft(_ sentence: String = "Je pense que tu as pris la bus ce matin.") -> MistakeDraft {
    LedgerMapping.draft(card: card("la bus", "le bus", facts: [.init(text: "bus is masculine", status: .checked)]), sentence: sentence, corrected: sentence.replacingOccurrences(of: "la bus", with: "le bus"))
  }

  // Mapping a card

  @Test func aGenderCardBecomesAGenderEntryForItsNoun() {
    let d = busDraft()
    #expect(d.source == .write)
    #expect(d.rule == .gender)
    #expect(d.lemma == "bus")
    #expect(d.wrong == "la bus")
    #expect(d.right == "le bus")
    #expect(d.fact == "bus is masculine")
    #expect(d.sentence == "Je pense que tu as pris la bus ce matin.")
    #expect(d.id.range(of: #"^w_[0-9a-f]{16}$"#, options: .regularExpression) != nil)
  }

  @Test func aBareArticleChangeIsNotedWithItsNoun() {
    let d = LedgerMapping.draft(card: card("la", "le", facts: [.init(text: "bus is masculine", status: .fromDictionary)]), sentence: "Je pense que tu as pris la bus ce matin.", corrected: "Je pense que tu as pris le bus ce matin.")
    #expect(d.wrong == "la bus")
    #expect(d.right == "le bus")
    #expect(d.id == busDraft().id)
  }

  @Test func theRuleComesFromTheChangeWhenNoFactIsShown() {
    func classify(_ wrong: String, _ right: String, _ corrected: String) -> (RuleKind, String) {
      LedgerMapping.classify(wrong: wrong, right: right, facts: [], corrected: corrected)
    }
    #expect(classify("une", "un", "J'ai acheté un ordinateur pour le travail.") == (.gender, "ordinateur"))
    #expect(classify("a arrivé", "est arrivé", "Le train est arrivé en retard.") == (.auxiliary, "arriver"))
    #expect(classify("prend", "prennent", "Mes collègues prennent le métro.") == (.form, "prendre"))
    #expect(classify("froid", "froide", "La soupe est froide ce midi.") == (.agreement, "froid"))
    #expect(classify("en retard", "à l'heure", "Le bus est à l'heure.").0 == .other)
  }

  /// The participle of a verb that takes avoir agrees only with a direct object before it, so a word that
  /// is also an adjective or a noun is filed as itself: "parfait" → "parfaite" is the adjective, not
  /// parfaire, and "entreprise" → "entreprises" is a noun's plural, filed like any other noun's, not
  /// under entreprendre. The participle of an être verb still files under its verb.
  @Test func anAdjectiveOrNounIsNotFiledUnderAVerbThatTakesAvoir() {
    func classify(_ wrong: String, _ right: String, _ corrected: String) -> (RuleKind, String) {
      LedgerMapping.classify(wrong: wrong, right: right, facts: [], corrected: corrected)
    }
    #expect(classify("parfait", "parfaite", "Elle est parfaite.") == (.agreement, "parfait"))
    #expect(classify("déçu", "déçue", "Elle est déçue.") == (.agreement, "déçu"))
    #expect(classify("fatigué", "fatiguée", "Elle est fatiguée.") == (.agreement, "fatigué"))
    #expect(classify("entreprise", "entreprises", "Les entreprises recrutent.") == (.other, "entreprises"))
    #expect(classify("cité", "cités", "Les cités sont calmes.") == (.other, "cités"))
    #expect(classify("ville", "villes", "Les villes sont calmes.") == (.other, "villes"))
    #expect(classify("arrivé", "arrivée", "Elle est arrivée.") == (.agreement, "arriver"))
  }

  /// When two words share more than one lemma, the choice never rests on spelling order: of two verbs
  /// the more frequent is meant ("parions" → "pariez" is parier's présent, not parer's imparfait), and
  /// a participle that agrees with être belongs to its verb even when an adjective or a noun has its
  /// spelling ("parti" → "partie" files under partir, as "arrivé" → "arrivée" files under arriver).
  @Test func theRuleNeverRestsOnSpellingOrder() {
    func classify(_ wrong: String, _ right: String, _ corrected: String) -> (RuleKind, String) {
      LedgerMapping.classify(wrong: wrong, right: right, facts: [], corrected: corrected)
    }
    #expect(classify("saurait", "saurais", "Je saurais quoi dire.") == (.form, "savoir"))
    #expect(classify("parions", "pariez", "Vous pariez sur le match.") == (.form, "parier"))
    #expect(classify("parti", "partie", "Elle est partie avant moi.") == (.agreement, "partir"))
    // A noun's plural is still left to the other rules, and an adjective is still filed as itself.
    #expect(classify("porte", "portes", "Les portes ferment.") == (.other, "portes"))
    #expect(classify("vieille", "vieilles", "Les vieilles maisons.") == (.agreement, "vieux"))
  }

  /// A verb's own present form is filed under the verb, even when the lexicon has an adjective or an
  /// agreed participle spelt the same way: "tue" → "tues" is tuer (not the adjective "tu", taire's
  /// participle), and "pue" → "pues" is puer (pouvoir's "pu" never agrees, so "pue" is not one of its forms).
  @Test func aPresentFormIsNotFiledUnderASpellingTwin() {
    func classify(_ wrong: String, _ right: String, _ corrected: String) -> (RuleKind, String) {
      LedgerMapping.classify(wrong: wrong, right: right, facts: [], corrected: corrected)
    }
    #expect(classify("tue", "tues", "Tu tues le temps avant le cours.") == (.form, "tuer"))
    #expect(classify("pue", "pues", "Tu pues après le match de foot.") == (.form, "puer"))
    let lexicon = Lexicon.shared
    #expect(lexicon.agreedForms(of: "pouvoir") == ["pu"])
    #expect(lexicon.agreedForms(of: "être") == ["été"])
    #expect(lexicon.verb(forParticiple: "pue") != "pouvoir")
    // A participle that does agree keeps its four forms.
    #expect(lexicon.agreedForms(of: "aller") == ["allé", "allée", "allés", "allées"])
  }

  @Test func aLaterNounDoesNotDecideAnArticleSwap() {
    // "la salle de bain" → "le salle de bain" is not a mistake about "bain".
    let (rule, lemma) = LedgerMapping.classify(wrong: "la", right: "le", facts: [], corrected: "Je range le salle de bain.")
    #expect(rule != .gender)
    #expect(lemma != "bain")
  }

  @Test func aCardIsFiledByTheWordsAfterItsOwnPlace() {
    // A wrong "la → le" before "clé", on a card with no fact. The sentence has an earlier "le", before
    // "stylo": the learner never wrote "la stylo", so the notebook must not file it under "stylo".
    let sentence = "Il a le stylo et la clé."
    let corrected = "Il a le stylo et le clé."
    let placed = CheckPresentation.Card(id: 0, wrong: "la", right: "le", explanation: nil, facts: [], source: .diff, at: 5)
    let d = LedgerMapping.draft(card: placed, sentence: sentence, corrected: corrected)
    #expect(d.lemma != "stylo")
    #expect(d.wrong == "la")
    #expect(d.right == "le")
    // Without a recorded place, where the two sentences differ finds it.
    #expect(LedgerMapping.draft(card: card("la", "le"), sentence: sentence, corrected: corrected).lemma != "stylo")
  }

  @Test func anExplainedLineIsFiledUnderAFactTheSheetShows() {
    // The model also named "train", which isn't in the line, so the sheet hides that fact. The notebook
    // entry must be about "gare", the fact it shows, not about "train".
    let line = "Le bus arrive à la gare."
    let e = LineExplanation(meaning: "", points: [], facts: [
      GrammarFact(kind: "gender", word: "train", value: "masculin", tense: "", person: 0),
      GrammarFact(kind: "gender", word: "gare", value: "féminin", tense: "", person: 0),
    ])
    let (checked, report) = LineExplainer.check(e, line: line)
    let shown = LineExplainPresentation(line: line, gloss: nil, explanation: checked, report: report).facts
    #expect(shown.map(\.text) == ["gare is feminine"])
    let d = LedgerMapping.explainedLine(line, facts: checked.facts, report: report, shown: shown)
    #expect(d.rule == .gender)
    #expect(d.lemma == "gare")
    #expect(d.fact == "gare is feminine")
  }

  @Test func anAgreementFactFilesTheCardUnderAgreement() {
    // The card's fact line for an agreement reads like a verb form ("aller: allées"); it is agreement.
    let agreed = [CheckPresentation.FactLine(text: "aller: allées", status: .checked)]
    #expect(LedgerMapping.classify(wrong: "allé", right: "allées", facts: agreed, corrected: "Les étudiantes sont allées à la cantine.") == (.agreement, "aller"))
    // The same change with no fact on the card lands in the same entry.
    #expect(LedgerMapping.classify(wrong: "allé", right: "allées", facts: [], corrected: "Les étudiantes sont allées à la cantine.") == (.agreement, "aller"))
    // A verb form carries its tense and stays a verb form.
    let form = [CheckPresentation.FactLine(text: "prendre: prennent (present)", status: .checked)]
    #expect(LedgerMapping.classify(wrong: "prend", right: "prennent", facts: form, corrected: "") == (.form, "prendre"))
  }

  @Test func aFactTheDictionaryStandsBehindDecidesTheRule() {
    let corrected = [CheckPresentation.FactLine(text: "arriver takes être in the passé composé", status: .corrected(modelSaid: "avoir"))]
    #expect(LedgerMapping.classify(wrong: "a", right: "est", facts: corrected, corrected: "") == (.auxiliary, "arriver"))
    // A claim the dictionary could not check doesn't count.
    let unchecked = [CheckPresentation.FactLine(text: "zorg is feminine", status: .unchecked)]
    #expect(LedgerMapping.classify(wrong: "en retard", right: "à l'heure", facts: unchecked, corrected: "").0 == .other)
  }

  @Test func theSameNounAndRuleShareOneEntryAcrossSentences() {
    let a = busDraft("Je pense que tu as pris la bus ce matin.")
    let b = LedgerMapping.draft(card: card("une bus", "un bus"), sentence: "Il y a une bus toutes les dix minutes.", corrected: "Il y a un bus toutes les dix minutes.")
    #expect(a.id == b.id)
    // Listening keeps its own entries.
    let heard = MistakeDraft(source: .listen, wrong: "", right: "", rule: .gender, lemma: "bus", fact: "", sentence: "Le bus arrive.")
    #expect(heard.id != a.id)
    #expect(heard.id.hasPrefix("l_"))
  }

  @Test func twoCardsAboutTheSameWordCountOnceInACheck() {
    let p = present("La bus et la bus.", corrected: "Le bus et le bus.", [
      Mistake(span: "La bus", type: "gender", facts: [], correction: "Le bus", explanation: ""),
      Mistake(span: "la bus", type: "gender", facts: [], correction: "le bus", explanation: ""),
    ])
    #expect(p.cards.count == 2)
    #expect(LedgerMapping.drafts(for: p, sentence: "La bus et la bus.").count == 1)
  }

  @Test func listeningMissesAndExplainedLines() {
    let q = LedgerMapping.missedQuestion(prompt: "Le magasin ouvre à quelle heure ?", picked: "À huit heures", answer: "À neuf heures")
    #expect(q.source == .listen)
    #expect(q.rule == .other)
    #expect(q.sentence == "Le magasin ouvre à quelle heure ?")
    let records = [FactCheckRecord(mistake: 0, factIndex: 0, source: .fact, kind: "gender", word: "pharmacie", stated: "féminin", status: .confirmed, dictionary: "f")]
    let line = LedgerMapping.explainedLine(
      "On se rejoint devant la pharmacie vers midi.",
      facts: [GrammarFact(kind: "gender", word: "pharmacie", value: "féminin", tense: "", person: 0)],
      report: CheckReport(records: records),
      shown: [.init(text: "pharmacie is feminine", status: .checked)]
    )
    #expect(line.rule == .gender)
    #expect(line.lemma == "pharmacie")
    #expect(line.fact == "pharmacie is feminine")
    // Two lines with no fact stay two entries.
    let a = LedgerMapping.explainedLine("On se voit demain.", facts: [], report: CheckReport(records: []), shown: [])
    let b = LedgerMapping.explainedLine("Le café ferme à six heures.", facts: [], report: CheckReport(records: []), shown: [])
    #expect(a.id != b.id)
  }

  @Test func longTextIsCutToTheRulesLimits() {
    let d = LedgerMapping.draft(card: card(String(repeating: "a", count: 300), "b"), sentence: String(repeating: "c ", count: 400), corrected: "")
    #expect(d.wrong.count == 200)
    #expect(d.sentence.count <= 600)
  }

  // Stored fields

  @Test func entryFieldsMatchTheSecurityRulesAndRoundTrip() throws {
    let e = LedgerRules.merge(nil, draft: busDraft(), now: now)
    let f = LedgerCoding.fields(e)
    #expect(Set(f.keys) == ["source", "wrong", "right", "rule", "lemma", "fact", "sentence", "createdAt", "lastSeenAt", "count", "seen", "overturned"])
    #expect(f["source"] as? String == "write")
    #expect(f["rule"] as? String == "gender")
    #expect(f["count"] as? Int == 1)
    #expect(try #require(LedgerCoding.entry(id: e.id, f)) == e)
    // Nothing that names a person.
    #expect(!f.keys.contains { ["name", "email", "phone", "uid"].contains($0) })
  }

  @Test func challengeFieldsMatchTheSecurityRulesAndRoundTrip() throws {
    let call = ReviewCall(sentence: "Le bus a arrivé à la gare.", corrected: "Le bus est arrivé à la gare.", wrong: "a arrivé", right: "est arrivé", reasons: ["arriver takes être in the passé composé"], explanation: "Arriver uses être.")
    let c = StoredChallenge(id: "8F0E2B4C-1D3A-4E5F-9A8B-7C6D5E4F3A2B", call: call, mistakeId: "w_0123456789abcdef", status: .queued, outcome: nil, settled: "", model: "", createdAt: now, updatedAt: now)
    let f = LedgerCoding.fields(c)
    #expect(Set(f.keys) == ["sentence", "corrected", "wrong", "right", "reasons", "explanation", "mistakeId", "status", "outcome", "settled", "model", "createdAt", "updatedAt"])
    #expect(f["outcome"] as? String == "")
    #expect(try #require(LedgerCoding.challenge(id: c.id, f)) == c)
  }

  // Merging and the "seen before" line

  @Test func seeingItAgainCountsOnceAndKeepsTheLast30Times() {
    var e = LedgerRules.merge(nil, draft: busDraft(), now: days(40))
    for d in stride(from: 39.0, through: 1, by: -1) {
      e = LedgerRules.merge(e, draft: busDraft("Sentence \(d)."), now: days(d))
    }
    #expect(e.count == 40)
    #expect(e.seen.count == 30)
    #expect(e.createdAt == days(40))
    #expect(e.lastSeenAt == days(1))
    #expect(e.sentence == "Sentence 1.0.")
  }

  @Test func checkingTheSameSentenceAgainIsNotANewMistake() {
    let e = LedgerRules.merge(nil, draft: busDraft(), now: now)
    let again = LedgerRules.merge(e, draft: busDraft(), now: now.addingTimeInterval(120))
    #expect(again == e)
    #expect(LedgerRules.seenBefore(e, draft: busDraft(), now: now.addingTimeInterval(120), calendar: calendar) == nil)
  }

  @Test func seenBeforeSaysWhen() {
    func line(_ seen: [Date]) -> String? {
      var e = LedgerRules.merge(nil, draft: busDraft("J'attends la bus devant le café."), now: seen[0])
      for d in seen.dropFirst() { e = LedgerRules.merge(e, draft: busDraft("Autre phrase \(d)."), now: d) }
      return LedgerRules.seenBefore(e, draft: busDraft(), now: now, calendar: calendar)
    }
    #expect(LedgerRules.seenBefore(nil, draft: busDraft(), now: now, calendar: calendar) == nil)
    #expect(line([days(8)]) == "You wrote this last week too")
    #expect(line([days(1)]) == "You wrote this yesterday too")
    #expect(line([days(4)]) == "You wrote this a few days ago too")
    #expect(line([now.addingTimeInterval(-3 * 3600)]) == "You wrote this earlier today too")
    #expect(line([days(20)]) == "You wrote this a few weeks ago too")
    #expect(line([days(90)]) == "You wrote this before too")
    #expect(line([days(20), days(9)]) == "You've written this 3 times this month")
    #expect(line([days(60), days(9)]) == "You wrote this last week too")
  }

  @Test func noSeenBeforeLineForListeningOrAnOverturnedCall() {
    var e = LedgerRules.merge(nil, draft: busDraft("J'attends la bus devant le café."), now: days(8))
    e.overturned = true
    #expect(LedgerRules.seenBefore(e, draft: busDraft(), now: now, calendar: calendar) == nil)
    e.overturned = false
    e.source = .listen
    #expect(LedgerRules.seenBefore(e, draft: busDraft(), now: now, calendar: calendar) == nil)
  }

  @Test func anOverturnedReviewUpdatesTheEntry() {
    let one = LedgerRules.merge(nil, draft: busDraft(), now: now)
    // Count 1 and the learner was right: the entry is marked, not counted.
    let marked = LedgerRules.applyReview(one, outcome: .overturned, learnersWords: true, settled: "la bus", fact: nil)
    #expect(marked?.overturned == true)
    // Seen before too: only this sighting is taken back.
    let two = LedgerRules.merge(LedgerRules.merge(nil, draft: busDraft("J'attends la bus."), now: days(8)), draft: busDraft(), now: now)
    let back = LedgerRules.applyReview(two, outcome: .overturned, learnersWords: true, settled: "la bus", fact: nil)
    #expect(back?.count == 1)
    #expect(back?.overturned == false)
    #expect(back?.lastSeenAt == days(8))
    // A different fix replaces the card's.
    let replaced = LedgerRules.applyReview(one, outcome: .overturned, learnersWords: false, settled: "ce bus", fact: "bus is masculine")
    #expect(replaced?.source == .challenge)
    #expect(replaced?.right == "ce bus")
    // A call that stands changes nothing.
    #expect(LedgerRules.applyReview(one, outcome: .stands, learnersWords: false, settled: "le bus", fact: nil) == nil)
    #expect(LedgerRules.applyReview(one, outcome: .inconclusive, learnersWords: false, settled: "le bus", fact: nil) == nil)
  }

  @Test func aFreshMistakeAfterAnOverturnCountsOnlyItself() throws {
    // Last week a review said the learner was right; today they write the same slip for real.
    let one = LedgerRules.merge(nil, draft: busDraft("J'attends la bus."), now: days(8))
    let marked = try #require(LedgerRules.applyReview(one, outcome: .overturned, learnersWords: true, settled: "la bus", fact: nil))
    let fresh = LedgerRules.merge(marked, draft: busDraft(), now: now)
    #expect(fresh.count == 1)
    #expect(fresh.seen == [now])
    // The weekly plan reads the same count as "My mistakes".
    #expect(PlanSummary.build([fresh], now: now, calendar: calendar).items.first?.count == 1)
    // And the next time, "seen before" counts two sightings, not three.
    let again = LedgerRules.merge(fresh, draft: busDraft("Je prends la bus demain."), now: now.addingTimeInterval(3600))
    #expect(again.count == 2)
    #expect(again.seen.count == 2)
  }

  @Test func aCheckNotesItsCardsAndReadsTheNotebookAsItWasBefore() {
    let store = LocalLedgerStore()
    let ledger = MistakeLedger(store: store)
    var clock = days(8)
    ledger.now = { clock }
    let p1 = present("J'attends la bus devant le café.", corrected: "J'attends le bus devant le café.", [Mistake(span: "la bus", type: "gender", facts: [], correction: "le bus", explanation: "")])
    #expect(ledger.noteCheck(p1, sentence: "J'attends la bus devant le café.").isEmpty)
    #expect(store.mistakes.count == 1)
    clock = now
    let p2 = present("Je pense que tu as pris la bus ce matin.", corrected: "Je pense que tu as pris le bus ce matin.", [Mistake(span: "la bus", type: "gender", facts: [], correction: "le bus", explanation: "")])
    let notes = ledger.noteCheck(p2, sentence: "Je pense que tu as pris la bus ce matin.")
    #expect(notes.count == 1)
    #expect(notes[0]?.hasPrefix("You wrote this") == true)
    #expect(store.mistakes.values.first?.count == 2)
    #expect(ledger.groups.map(\.rule) == [.gender])
  }

  // The challenge queue

  private let call = ReviewCall(sentence: "J'ai réparé le garage hier.", corrected: "J'ai réparé la garage hier.", wrong: "le garage", right: "la garage", reasons: [], explanation: nil)

  private nonisolated static func overturned(_ call: ReviewCall) -> ReviewResult {
    let answer = RefereeAnswer(verdict: "overturned", correction: "le garage", facts: [RefereeFact(kind: "gender", word: "garage", value: "masculin")], explanation: "Garage is masculine.")
    return ReviewResult(call: call, answer: answer, decision: ReviewGate.decide(call: call, answer: answer), model: "gemini-4-hydrogen", modelVersion: nil, attempts: [], milliseconds: 10)
  }

  private final class Calls: @unchecked Sendable {
    var count = 0
  }

  @Test func aChallengeWithNoSignalIsSavedAsQueued() {
    let store = LocalLedgerStore()
    let ledger = MistakeLedger(store: store)
    let queue = ChallengeQueue(ledger: ledger)
    var waiters = 0
    queue.isOnline = { false }
    queue.whenOnline = { _ in waiters += 1 }
    queue.enqueue(id: "challenge-0001", call: call, mistakeId: "w_0123456789abcdef") { true }
    let saved = store.challenges["challenge-0001"]
    #expect(saved?.status == .queued)
    #expect(saved?.call == call)
    #expect(saved?.mistakeId == "w_0123456789abcdef")
    #expect(waiters == 1)
  }

  @Test func aQueuedChallengeRunsAfterTheAppIsReopened() async throws {
    let store = LocalLedgerStore()
    // First launch: a card noted "le garage → la garage", then the learner challenged it with no signal.
    let first = MistakeLedger(store: store)
    let draft = LedgerMapping.draft(card: card("le garage", "la garage"), sentence: call.sentence, corrected: call.corrected)
    first.note(draft, at: now)
    let firstQueue = ChallengeQueue(ledger: first)
    firstQueue.isOnline = { false }
    firstQueue.whenOnline = { _ in }
    firstQueue.enqueue(id: "challenge-0002", call: call, mistakeId: draft.id) { true }

    // The app closes. Next launch: a new notebook and queue over the same store, back online.
    let calls = Calls()
    let ledger = MistakeLedger()
    let queue = ChallengeQueue(ledger: ledger)
    queue.isOnline = { false } // drain by hand below
    queue.whenOnline = { _ in }
    queue.review = { c in
      calls.count += 1
      return Self.overturned(c)
    }
    ledger.attach(store)
    #expect(queue.queued.map(\.id) == ["challenge-0002"])
    queue.isOnline = { true }
    await queue.drain()
    #expect(calls.count == 1)
    let done = try #require(store.challenges["challenge-0002"])
    #expect(done.status == .decided)
    #expect(done.outcome == .overturned)
    #expect(done.settled == "le garage")
    #expect(done.model == "gemini-4-hydrogen")
    // The overturned call updates the notebook entry it came from.
    #expect(store.mistakes[draft.id]?.overturned == true)
    #expect(queue.queued.isEmpty)
  }

  @Test func losingTheSignalAgainKeepsItQueued() async throws {
    let store = LocalLedgerStore()
    let ledger = MistakeLedger(store: store)
    let queue = ChallengeQueue(ledger: ledger)
    let calls = Calls()
    var waiters: [@MainActor () -> Void] = []
    queue.isOnline = { false }
    queue.whenOnline = { waiters.append($0) }
    queue.review = { _ in
      calls.count += 1
      throw LadderError(failure: .offline, attempts: [], underlying: "offline")
    }
    queue.enqueue(id: "challenge-0003", call: call, mistakeId: "") { false }
    #expect(waiters.count == 1)
    // The signal comes back for a moment, and the review fails offline again.
    queue.isOnline = { true }
    waiters[0]()
    for _ in 0 ..< 50 where calls.count == 0 { try await Task.sleep(for: .milliseconds(10)) }
    try await Task.sleep(for: .milliseconds(50))
    #expect(calls.count == 1)
    #expect(store.challenges["challenge-0003"]?.status == .queued)
    // It waits for the network to come back rather than retrying at once, even though "online" says yes.
    #expect(waiters.count == 2)
  }

  @Test func theBackoffIs5Then15Then45SecondsThenEveryTwoMinutes() {
    #expect((1 ... 6).map { SignalRetry.delay(afterFailures: $0) } == [.seconds(5), .seconds(15), .seconds(45), .seconds(120), .seconds(120), .seconds(120)])
  }

  @Test func aReviewThatFailsOfflineWhileThePathStaysUpIsRetriedOnATimer() async {
    let store = LocalLedgerStore()
    let ledger = MistakeLedger(store: store)
    let queue = ChallengeQueue(ledger: ledger)
    let clock = ManualClock()
    let calls = Calls()
    var waiters: [@MainActor () -> Void] = []
    queue.clock = clock
    // The network path says it's up the whole time and never changes; the host can't be reached.
    queue.isOnline = { true }
    queue.whenOnline = { waiters.append($0) }
    queue.review = { c in
      calls.count += 1
      if calls.count < 4 { throw LadderError(failure: .offline, attempts: [], underlying: "cannot connect to host") }
      return Self.overturned(c)
    }
    queue.enqueue(id: "challenge-0008", call: call, mistakeId: "") { false }
    await eventually { clock.requested.count == 1 }
    #expect(calls.count == 1)
    #expect(clock.requested == [.seconds(5)])
    #expect(store.challenges["challenge-0008"]?.status == .queued)
    // No path update comes; the timer runs it again, waiting longer each time.
    clock.advance()
    await eventually { clock.requested.count == 2 }
    clock.advance()
    await eventually { clock.requested.count == 3 }
    #expect(clock.requested == [.seconds(5), .seconds(15), .seconds(45)])
    #expect(calls.count == 3)
    clock.advance()
    await eventually { store.challenges["challenge-0008"]?.status == .decided }
    #expect(store.challenges["challenge-0008"]?.status == .decided)
    // Offline failures never reached the cloud, so they don't use up the three attempts.
    #expect(calls.count == 4)
    #expect(queue.retry.failures == 0)
  }

  @Test func aPathChangeStillWakesTheQueueAndTheOldTimerDoesNothing() async {
    let store = LocalLedgerStore()
    let ledger = MistakeLedger(store: store)
    let queue = ChallengeQueue(ledger: ledger)
    let clock = ManualClock()
    let calls = Calls()
    var waiters: [@MainActor () -> Void] = []
    queue.clock = clock
    queue.isOnline = { true }
    queue.whenOnline = { waiters.append($0) }
    queue.review = { _ in
      calls.count += 1
      throw LadderError(failure: .offline, attempts: [], underlying: "connection lost")
    }
    queue.enqueue(id: "challenge-0009", call: call, mistakeId: "") { false }
    await eventually { clock.requested.count == 1 }
    // The path changes before the timer is due: it runs at once, and the backoff starts over.
    waiters.last?()
    await eventually { calls.count == 2 && clock.requested.count == 2 }
    #expect(clock.requested == [.seconds(5), .seconds(5)])
    // Only the newest timer runs the review again.
    clock.advance()
    await eventually { calls.count == 3 }
    try? await Task.sleep(for: .milliseconds(50))
    #expect(calls.count == 3)
  }

  @Test func aCardWaitingForSignalIsHandedBackByTheTimer() async {
    // The card's own review failed offline while the path stayed up ("Waiting for signal").
    let store = LocalLedgerStore()
    let ledger = MistakeLedger(store: store)
    let queue = ChallengeQueue(ledger: ledger)
    let clock = ManualClock()
    queue.clock = clock
    queue.isOnline = { true }
    queue.whenOnline = { _ in }
    var resumed = 0
    queue.lostSignal()
    queue.enqueue(id: "challenge-0010", call: call, mistakeId: "") {
      resumed += 1
      return true
    }
    #expect(resumed == 0)
    await eventually { clock.requested.count == 1 }
    clock.advance()
    await eventually { resumed == 1 }
    #expect(resumed == 1)
  }

  @Test func aCardWhoseReviewLosesTheSignalMidCallRunsAgainOnTheTimer() async {
    // The card's review starts online, then the call fails as offline while the network path stays up.
    let store = LocalLedgerStore()
    let ledger = MistakeLedger(store: store)
    let queue = ChallengeQueue(ledger: ledger)
    let clock = ManualClock()
    queue.clock = clock
    queue.isOnline = { true }
    queue.whenOnline = { _ in }
    let referee = CallReviewTests.ScriptedReferee([
      .failure(URLError(.cannotConnectToHost)),
      .success(#"{"facts":[{"kind":"gender","word":"garage","value":"masculin","tense":"","person":0}],"verdict":"overturned","correction":"le garage","explanation":"Garage is masculine."}"#),
    ])
    let model = ChallengeModel(queue: queue)
    model.reviewer = CallReviewer(referee: referee, clock: NoSleep(), plan: .init(.fastFirst))
    model.challenge(call)
    await eventually { if case .waitingForSignal = model.phase { true } else { false } }
    await eventually { clock.requested.count == 1 }
    // The timer fires: the queue hands the challenge back to its card, which reviews it again.
    clock.advance()
    await eventually { if case .decided = model.phase { true } else { false } }
    #expect(referee.asked.count == 2)
    #expect(store.challenges[model.id]?.status == .decided)
  }

  @Test func aTryItChallengeIsKeptOutOfTheNotebook() async {
    // "Try it" swaps in a queue over an empty notebook of its own before the challenge is sent, so the
    // tour's prepared example never shows up in the notebook, "My mistakes" or the dictionary record.
    let store = LocalLedgerStore()
    let ledger = MistakeLedger(store: store)
    let queue = ChallengeQueue(ledger: ledger)
    queue.isOnline = { false }
    queue.whenOnline = { _ in }
    let model = ChallengeModel(queue: queue)
    model.keepOutOfNotebook()
    #expect(model.queue !== queue)
    model.queue.isOnline = { false }
    model.queue.whenOnline = { _ in }
    model.challenge(call)
    await eventually { if case .waitingForSignal = model.phase { true } else { false } }
    #expect(model.queue.ledger.challenges[model.id]?.status == .queued)
    #expect(ledger.challenges.isEmpty)
    #expect(store.challenges.isEmpty)
    // Once a challenge is under way its queue stays the same.
    let own = model.queue
    model.keepOutOfNotebook()
    #expect(model.queue === own)
  }

  @Test func aChallengeReviewedTwiceTakesBackItsSightingOnce() async {
    // The card's review couldn't finish; the learner sent it again from "My mistakes", then from the card.
    let store = LocalLedgerStore()
    let ledger = MistakeLedger(store: store)
    var clock = days(8)
    ledger.now = { clock }
    let card = card("le garage", "la garage")
    let draft = { (s: String) in LedgerMapping.draft(card: card, sentence: s, corrected: s.replacingOccurrences(of: "le garage", with: "la garage")) }
    ledger.note(draft("Le garage ferme tôt."))
    clock = days(4)
    ledger.note(draft("Je passe au garage demain."))
    clock = now
    ledger.note(draft(call.sentence))
    let id = draft(call.sentence).id
    #expect(store.mistakes[id]?.count == 3)
    let queue = ChallengeQueue(ledger: ledger)
    queue.isOnline = { true }
    queue.whenOnline = { _ in }
    let learnerWasRight = Self.overturned(call)
    #expect(learnerWasRight.decision.learnersWords)
    queue.started(id: "challenge-0013", call: call, mistakeId: id)
    queue.failed(id: "challenge-0013")
    // "Try again" in My mistakes: the queue reviews it.
    queue.finished(id: "challenge-0013", result: learnerWasRight, mistakeId: id)
    #expect(store.mistakes[id]?.count == 2)
    // "Try again" on the card, still on screen in its failed state: the same challenge comes back the same way.
    queue.started(id: "challenge-0013", call: call, mistakeId: id)
    queue.finished(id: "challenge-0013", result: learnerWasRight, mistakeId: id)
    #expect(store.mistakes[id]?.count == 2)
  }

  @Test func aChangeTheDictionaryTurnedDownIsNotNoted() {
    // Write and Speak both note a check through `noteCheck`: the learner's words were right, so nothing goes in.
    let ledger = MistakeLedger(store: LocalLedgerStore())
    let p = present("Je range la salle.", corrected: "Je range le salle.", [
      Mistake(span: "la salle", type: "gender", facts: [GrammarFact(kind: "gender", word: "salle", value: "masculin", tense: "", person: 0)], correction: "le salle", explanation: ""),
    ])
    #expect(p.upheld.count == 1)
    let notes = ledger.noteCheck(p, sentence: "Je range la salle.")
    #expect(notes.isEmpty)
    #expect(ledger.entries.isEmpty)
  }

  @Test func aReviewThatCouldNotFinishIsShownWithATryAgain() async {
    let store = LocalLedgerStore()
    let ledger = MistakeLedger(store: store)
    let queue = ChallengeQueue(ledger: ledger)
    let calls = Calls()
    queue.isOnline = { false }
    queue.whenOnline = { _ in }
    // Both cloud models are busy the first time.
    queue.review = { c in
      calls.count += 1
      if calls.count == 1 { throw LadderError(failure: .transient("http 503"), attempts: [], underlying: "busy") }
      return Self.overturned(c)
    }
    // Sent with no signal; its card is gone by the time it runs.
    queue.enqueue(id: "challenge-0011", call: call, mistakeId: "") { false }
    queue.isOnline = { true }
    await queue.drain()
    #expect(store.challenges["challenge-0011"]?.status == .failed)
    // It is not dropped: "My mistakes" lists it with the line and a way to send it again.
    #expect(queue.unfinished.map(\.id) == ["challenge-0011"])
    #expect(ReviewCopy.unfinished == "The cloud models were busy or turned the review down. The correction is unchanged.")
    queue.retry(id: "challenge-0011")
    await eventually { store.challenges["challenge-0011"]?.status == .decided }
    #expect(store.challenges["challenge-0011"]?.status == .decided)
    #expect(calls.count == 2)
    #expect(queue.unfinished.isEmpty)
  }

  @Test func aChallengeIsSentToTheCloudAtMostThreeTimesALaunch() async {
    let store = LocalLedgerStore()
    let ledger = MistakeLedger(store: store)
    let queue = ChallengeQueue(ledger: ledger)
    let calls = Calls()
    queue.isOnline = { false }
    queue.whenOnline = { _ in }
    queue.review = { _ in
      calls.count += 1
      throw LadderError(failure: .transient("http 503"), attempts: [], underlying: "busy")
    }
    queue.enqueue(id: "challenge-0005", call: call, mistakeId: "") { false }
    for _ in 0 ..< 5 {
      // Put it back in the queue by hand, as a refused write would.
      var c = store.challenges["challenge-0005"]!
      c.status = .queued
      ledger.put(c)
      await queue.drain()
    }
    #expect(calls.count == 3)
  }

  @Test func aCardStillOnScreenRunsItsOwnReview() async {
    let store = LocalLedgerStore()
    let ledger = MistakeLedger(store: store)
    let queue = ChallengeQueue(ledger: ledger)
    let calls = Calls()
    queue.isOnline = { false }
    queue.whenOnline = { _ in }
    queue.review = { c in
      calls.count += 1
      return Self.overturned(c)
    }
    var resumed = 0
    queue.enqueue(id: "challenge-0004", call: call, mistakeId: "") {
      resumed += 1
      return true
    }
    queue.isOnline = { true }
    await queue.drain()
    #expect(resumed == 1)
    #expect(calls.count == 0)
  }

  @Test func aQueuedChallengeGoesToTheCloudOnceWhenTwoDrainsOverlap() async throws {
    let store = LocalLedgerStore()
    let ledger = MistakeLedger(store: store)
    let queue = ChallengeQueue(ledger: ledger)
    let second = ReviewCall(sentence: "Je coupe la fromage pour le pique-nique.", corrected: "Je coupe le fromage pour le pique-nique.", wrong: "la fromage", right: "le fromage")
    let secondCalls = Calls()
    var waiters: [@MainActor () -> Void] = []
    queue.isOnline = { false }
    queue.whenOnline = { waiters.append($0) }
    queue.review = { c in
      if c == second {
        secondCalls.count += 1
        return Self.overturned(c)
      }
      // The first review is slow: it ends only once the second one, run by a second drain, is decided.
      for _ in 0 ..< 300 {
        if await MainActor.run(body: { store.challenges["challenge-0007"]?.status == .decided }) { break }
        try await Task.sleep(for: .milliseconds(10))
      }
      return Self.overturned(c)
    }
    // Two challenges sent with no signal; their cards are gone (the app was closed).
    queue.enqueue(id: "challenge-0006", call: call, mistakeId: "") { false }
    queue.enqueue(id: "challenge-0007", call: second, mistakeId: "") { false }
    // The signal comes back. Starting the first review updates the notebook, which starts a second drain.
    queue.isOnline = { true }
    waiters[0]()
    for _ in 0 ..< 400 where store.challenges["challenge-0006"]?.status != .decided { try await Task.sleep(for: .milliseconds(10)) }
    try await Task.sleep(for: .milliseconds(100))
    #expect(store.challenges["challenge-0006"]?.status == .decided)
    #expect(store.challenges["challenge-0007"]?.status == .decided)
    #expect(secondCalls.count == 1)
  }

  // The notebook never reaches a model

  @Test func theEverydayCheckReadsNoHistory() {
    #expect(!SentenceChecker.Tools.default.contains(.pastMistakes))
    let checker = SentenceChecker(route: .onDeviceOnly)
    #expect(!checker.instructions.contains("pastMistakes"))
    #expect(!checker.instructions.localizedCaseInsensitiveContains("past mistakes"))
  }

  @Test func promptsAreTheSameWithAFullNotebook() {
    let empty = (CallReviewer.prompt(call), WhyExplainer.prompt(sentence: call.sentence, corrected: call.corrected, wrong: call.wrong, right: call.right))
    let ledger = MistakeLedger(store: LocalLedgerStore())
    for entry in LedgerSeed.entries(now: now) { ledger.put(entry) }
    let full = (CallReviewer.prompt(call), WhyExplainer.prompt(sentence: call.sentence, corrected: call.corrected, wrong: call.wrong, right: call.right))
    #expect(empty == full)
    for entry in ledger.entries.values where !entry.sentence.isEmpty {
      #expect(!full.0.contains(entry.sentence))
      #expect(!full.1.contains(entry.sentence))
    }
  }

  @Test func noModelCallingCodeMentionsTheNotebook() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Carnet")
    let files = [
      "AI/SentenceChecker.swift", "AI/LexiconTools.swift", "AI/PastMistakes.swift", "AI/CheckResult.swift",
      "Check/CallReviewer.swift", "Check/WhyExplainer.swift",
      "Listening/LineExplainer.swift", "Listening/PackCloud.swift", "Listening/SceneDraft.swift", "Listening/PackBuilder.swift",
    ]
    for file in files {
      let text = try String(contentsOf: app.appendingPathComponent(file), encoding: .utf8)
      for name in ["MistakeLedger", "LedgerEntry", "LedgerStore", "ChallengeQueue", "LedgerMapping", "Firestore"] {
        #expect(!text.contains(name), "\(file) mentions \(name)")
      }
    }
  }
}

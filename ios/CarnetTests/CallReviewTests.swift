import Foundation
import Testing
@testable import Carnet

/// The challenge: the state machine, the dictionary gate on the cloud's answer, the cloud route with a
/// scripted model, and the copy. None of these sentences are in the challenge test set.
@Suite("Challenge review")
struct CallReviewTests {
  private func fact(_ kind: String, _ word: String, _ value: String, tense: String? = nil, person: Int? = nil) -> RefereeFact {
    RefereeFact(kind: kind, word: word, value: value, tense: tense, person: person)
  }

  /// A wrong call: the learner wrote "le garage" and the on-device check changed it to "la garage".
  private let wrongCall = ReviewCall(sentence: "J'ai réparé le garage hier.", corrected: "J'ai réparé la garage hier.", wrong: "le garage", right: "la garage", reasons: [], explanation: "Garage takes la.")
  /// A right call: "la fromage" → "le fromage".
  private let rightCall = ReviewCall(sentence: "Je coupe la fromage pour le pique-nique.", corrected: "Je coupe le fromage pour le pique-nique.", wrong: "la fromage", right: "le fromage", reasons: ["fromage is masculine"])

  private func decide(_ call: ReviewCall, _ verdict: String, _ correction: String, _ facts: [RefereeFact] = [], _ explanation: String = "") -> ReviewDecision {
    ReviewGate.decide(call: call, answer: RefereeAnswer(verdict: verdict, correction: correction, facts: facts, explanation: explanation))
  }

  // State machine

  @Test func challengeOnlineStartsTheReview() {
    let (phase, effect) = ReviewMachine.next(.idle, .challenge(online: true))
    #expect(phase == .reviewing)
    #expect(effect == .startReview)
  }

  @Test func challengeOfflineIsQueuedUntilTheSignalComesBack() {
    var (phase, effect) = ReviewMachine.next(.idle, .challenge(online: false))
    #expect(phase == .waitingForSignal)
    #expect(effect == .none)
    (phase, effect) = ReviewMachine.next(phase, .connectivity(online: false))
    #expect(phase == .waitingForSignal)
    #expect(effect == .none)
    // A second tap while queued doesn't start a second review.
    (phase, effect) = ReviewMachine.next(phase, .challenge(online: true))
    #expect(phase == .waitingForSignal)
    #expect(effect == .none)
    (phase, effect) = ReviewMachine.next(phase, .connectivity(online: true))
    #expect(phase == .reviewing)
    #expect(effect == .startReview)
  }

  @Test func losingTheSignalMidReviewQueuesItAgain() {
    let (phase, effect) = ReviewMachine.next(.reviewing, .failed(.offline, message: "x"))
    #expect(phase == .waitingForSignal)
    #expect(effect == .none)
  }

  @Test func otherFailuresCanBeRetried() {
    var (phase, _) = ReviewMachine.next(.reviewing, .failed(.transient("http 503"), message: "busy"))
    #expect(phase == .failed("busy"))
    let effect: ReviewMachine.Effect
    (phase, effect) = ReviewMachine.next(phase, .challenge(online: true))
    #expect(phase == .reviewing)
    #expect(effect == .startReview)
  }

  @Test func aDecidedChallengeStaysDecided() {
    let result = ReviewResult(call: rightCall, answer: RefereeAnswer(verdict: "stands", correction: "le fromage", facts: [], explanation: ""), decision: decide(rightCall, "stands", "le fromage"), model: "m", modelVersion: nil, attempts: [], milliseconds: 1)
    let (decided, _) = ReviewMachine.next(.reviewing, .finished(result))
    #expect(decided == .decided(result))
    for event in [ReviewEvent.challenge(online: true), .connectivity(online: true), .failed(.offline, message: "")] {
      let (phase, effect) = ReviewMachine.next(decided, event)
      #expect(phase == decided)
      #expect(effect == .none)
    }
    // A running review ignores another tap.
    #expect(ReviewMachine.next(.reviewing, .challenge(online: true)).0 == .reviewing)
  }

  // The dictionary gate

  @Test func aRightCallStandsWithTheConfirmedFact() {
    let d = decide(rightCall, "stands", "le fromage", [fact("gender", "fromage", "masculin")], "Fromage is masculine, so it takes le.")
    #expect(d.outcome == .stands)
    #expect(d.settled == "le fromage")
    #expect(d.facts.map(\.line) == [.init(text: "fromage is masculine", status: .checked)])
    #expect(d.showsExplanation)
  }

  @Test func aWrongCallIsOverturnedBackToTheLearnersWords() {
    let d = decide(wrongCall, "overturned", "le garage", [fact("gender", "garage", "masculin")], "Garage is masculine, so le was right.")
    #expect(d.outcome == .overturned)
    #expect(d.learnersWords)
    #expect(d.settled == "le garage")
    #expect(d.facts.map(\.line) == [.init(text: "garage is masculine", status: .checked)])
  }

  @Test func anOverturnToTheLearnersWordsNeedsNoFact() {
    // "à l'heure" → "à une heure" changes the meaning; the review puts the learner's words back.
    let call = ReviewCall(sentence: "Le train part à l'heure ce soir.", corrected: "Le train part à une heure ce soir.", wrong: "l'heure", right: "une heure")
    let d = decide(call, "overturned", "l’heure", [], "À l'heure means on time.")
    #expect(d.outcome == .overturned)
    #expect(d.learnersWords)
    #expect(d.facts.isEmpty)
    // With no checked fact, the referee's prose is not shown as fact.
    #expect(!d.showsExplanation)
  }

  @Test func anOverturnTheDictionaryContradictsIsInconclusive() {
    // The dictionary backs "la fromage → le fromage" on its own: a review that puts "la fromage" back
    // without a fact doesn't count, and neither does one with a fact about another word.
    let bare = decide(rightCall, "overturned", "la fromage", [], "The learner was right.")
    #expect(bare.outcome == .inconclusive)
    #expect(bare.reason == .dictionaryDisagreed("fromage is masculine"))
    #expect(bare.settled == "le fromage")
    #expect(ReviewGate.dictionaryBacking(rightCall) == "fromage is masculine")
    // Avoir for être is backed the same way.
    let aux = ReviewCall(sentence: "Le bus a arrivé à la gare.", corrected: "Le bus est arrivé à la gare.", wrong: "a arrivé", right: "est arrivé")
    #expect(decide(aux, "overturned", "a arrivé", []).outcome == .inconclusive)
    // A call the dictionary does not back can still be overturned to the learner's words.
    #expect(ReviewGate.dictionaryBacking(wrongCall) == nil)
  }

  @Test func aReviewThatReliesOnAWrongFactIsInconclusive() {
    // The referee upholds the wrong call by calling garage feminine; the dictionary says masculine.
    let d = decide(wrongCall, "stands", "la garage", [fact("gender", "garage", "féminin")])
    #expect(d.outcome == .inconclusive)
    #expect(d.reason == .dictionaryDisagreed("garage is masculine"))
    #expect(d.settled == "la garage")
    // The dictionary's value is shown on the highlighter, never the referee's.
    #expect(d.facts.map(\.line) == [.init(text: "garage is masculine", status: .corrected(modelSaid: "feminine"))])
    #expect(!d.showsExplanation)
  }

  @Test func aWrongClaimInTheExplanationAlsoMakesItInconclusive() {
    let d = decide(wrongCall, "stands", "la garage", [], "Garage is feminine, so it takes la.")
    #expect(d.outcome == .inconclusive)
    #expect(d.reason == .dictionaryDisagreed("garage is masculine"))
    #expect(d.explanation.contains("masculine"))
  }

  @Test func aWrongFactAboutAnotherWordIsHiddenNotDecisive() {
    let d = decide(rightCall, "stands", "le fromage", [fact("gender", "fromage", "masculin"), fact("gender", "maison", "masculin")])
    #expect(d.outcome == .stands)
    #expect(d.facts.map(\.line.text) == ["fromage is masculine"])
  }

  @Test func unsureIsInconclusive() {
    let d = decide(rightCall, "unsure", "", [])
    #expect(d.outcome == .inconclusive)
    #expect(d.reason == .refereeUnsure)
    #expect(d.settled == "le fromage")
  }

  @Test func anOverturnToTheCallsOwnFixIsInconclusive() {
    let d = decide(rightCall, "overturned", "le fromage", [fact("gender", "fromage", "masculin")])
    #expect(d.outcome == .inconclusive)
    #expect(d.reason == .sameAsCall)
  }

  @Test func anOverturnToAWordTheDictionaryDoesNotKnowIsInconclusive() {
    let d = decide(wrongCall, "overturned", "le garrage", [fact("gender", "garage", "masculin")])
    #expect(d.outcome == .inconclusive)
    #expect(d.reason == .unknownWord("garrage"))
  }

  @Test func aThirdFixNeedsAFactTheDictionaryConfirms() {
    let call = ReviewCall(sentence: "Nous avons parti tôt du travail.", corrected: "Nous avons partis tôt du travail.", wrong: "avons parti", right: "avons partis")
    let backed = decide(call, "overturned", "sommes partis", [fact("auxiliary", "partir", "être")])
    #expect(backed.outcome == .overturned)
    #expect(!backed.learnersWords)
    #expect(backed.settled == "sommes partis")
    #expect(backed.facts.map(\.line) == [.init(text: "partir takes être in the passé composé", status: .checked)])
    let bare = decide(call, "overturned", "sommes partis", [])
    #expect(bare.outcome == .inconclusive)
    #expect(bare.reason == .noCheckedFact)
  }

  @Test func theSettledSentenceEditsTheChallengedPlaceWhenTheWordsAppearTwice() throws {
    // "la" appears twice; the call changed the second one ("la bureau" → "le bureau").
    let sentence = "Je pose la tasse sur la bureau."
    let corrected = "Je pose la tasse sur le bureau."
    // The card records where its change starts, and the challenge carries it.
    let (checked, report) = AnswerChecker.check(CheckResult(corrected: corrected, mistakes: [
      Mistake(span: "la", type: "gender", facts: [], correction: "le", explanation: ""),
    ]))
    let p = CheckPresentation(input: sentence, checked: checked, report: report)
    let card = try #require(p.cards.first)
    #expect(card.wrong == "la")
    #expect(card.at == 5)
    let call = ReviewCall(card: card, context: WhyContext(sentence: sentence, corrected: p.corrected))
    #expect(call.at == 5)
    #expect(ReviewGate.replacing(call.wrong, with: "mon", in: sentence, at: call.at, corrected: call.corrected, fallback: corrected) == "Je pose la tasse sur mon bureau.")
    // A challenge kept in Firestore has no position: where the corrected sentence differs decides.
    #expect(ReviewGate.replacing("la", with: "mon", in: sentence, corrected: corrected, fallback: corrected) == "Je pose la tasse sur mon bureau.")
    // A recorded position that doesn't hold the words falls back to the same rule.
    #expect(ReviewGate.replacing("la", with: "mon", in: sentence, at: 4, corrected: corrected, fallback: corrected) == "Je pose la tasse sur mon bureau.")
    // With nothing to go on, the first place the words appear.
    #expect(ReviewGate.replacing("la", with: "mon", in: sentence, fallback: corrected) == "Je pose mon tasse sur la bureau.")
    // The stored copy of the call keeps its position.
    #expect(StoredChallenge.fitted(call).at == 5)
  }

  @Test func refereeJSONDecodesWithOrWithoutAFence() throws {
    let json = #"{"facts":[{"kind":"gender","word":"garage","value":"masculin","tense":"","person":0}],"verdict":"overturned","correction":"le garage","explanation":"x"}"#
    let a = try RefereeAnswer.decode(json)
    #expect(a.verdict == "overturned")
    #expect(a.facts.first?.grammarFact == GrammarFact(kind: "gender", word: "garage", value: "masculin", tense: "", person: 0))
    #expect(try RefereeAnswer.decode("```json\n\(json)\n```") == a)
    #expect(throws: SceneDraft.DecodeError.self) { try RefereeAnswer.decode("not json") }
  }

  // The cloud route, with a scripted model

  final class ScriptedReferee: RefereeCalling, @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [Result<String, any Error>]
    private(set) var asked: [String] = []

    init(_ replies: [Result<String, any Error>]) { self.replies = replies }

    func ask(model: String, instructions: String, prompt: String) async throws -> (text: String, modelVersion: String?) {
      let next: Result<String, any Error> = lock.withLock {
        asked.append(model)
        return replies.isEmpty ? .failure(URLError(.badServerResponse)) : replies.removeFirst()
      }
      return (try next.get(), model + "-001")
    }
  }

  private static let overturnJSON = #"{"facts":[{"kind":"gender","word":"garage","value":"masculin","tense":"","person":0}],"verdict":"overturned","correction":"le garage","explanation":"Garage is masculine."}"#

  @Test func theReviewFallsBackToTheFastModelWhenTheNewestIsBusy() async throws {
    let referee = ScriptedReferee([
      .failure(NSError(domain: CloudFailure.firebaseErrorDomain, code: 503)),
      .failure(NSError(domain: CloudFailure.firebaseErrorDomain, code: 503)),
      .success(Self.overturnJSON),
    ])
    let reviewer = CallReviewer(referee: referee, clock: NoSleep(), plan: .init(.newestWithRetry))
    let r = try await reviewer.review(wrongCall)
    #expect(referee.asked == ["gemini-4-hydrogen", "gemini-4-hydrogen", "gemini-3.5-flash-lite"])
    #expect(r.model == "gemini-3.5-flash-lite")
    #expect(r.modelVersion == "gemini-3.5-flash-lite-001")
    #expect(r.attempts.map(\.outcome) == ["http 503", "http 503", "ok"])
    #expect(r.decision.outcome == .overturned)
    #expect(ReviewCopy.source(model: r.model, attempts: r.attempts) == "Reviewed in the cloud by gemini-3.5-flash-lite (gemini-4-hydrogen was busy), checked against a French dictionary")
  }

  @Test func offlineFailsFastAsOffline() async {
    let referee = ScriptedReferee([.failure(URLError(.notConnectedToInternet))])
    let reviewer = CallReviewer(referee: referee, clock: NoSleep())
    do {
      _ = try await reviewer.review(wrongCall)
      Issue.record("expected the review to fail offline")
    } catch let error as LadderError {
      #expect(error.failure == .offline)
      #expect(referee.asked == ["gemini-3.5-flash-lite"])
    } catch {
      Issue.record("unexpected error \(error)")
    }
  }

  @Test func aRightOverturnIsNotBlockedByTheSameArticleEarlierInTheSentence() {
    // The check wrote "le clé"; the sentence's first "le" is before "stylo". Putting "la" back is right,
    // and "stylo is masculine" says nothing about it.
    let call = ReviewCall(sentence: "Il a le stylo et la clé.", corrected: "Il a le stylo et le clé.", wrong: "la", right: "le", at: 5)
    let answer = RefereeAnswer(verdict: "overturned", correction: "la", facts: [], explanation: "")
    #expect(ReviewGate.dictionaryBacking(call) == nil)
    let d = ReviewGate.decide(call: call, answer: answer)
    #expect(d.outcome == .overturned)
    #expect(d.learnersWords)
    // A challenge read back from the notebook has no word index: where the sentences differ finds it.
    let stored = ReviewCall(sentence: call.sentence, corrected: call.corrected, wrong: "la", right: "le")
    #expect(ReviewGate.decide(call: stored, answer: answer).outcome == .overturned)
    // The dictionary still backs a call by itself at its own place ("la garage → le garage").
    let backed = ReviewCall(sentence: "Il a la clé et la garage.", corrected: "Il a la clé et le garage.", wrong: "la", right: "le", at: 5)
    #expect(ReviewGate.dictionaryBacking(backed) == "garage is masculine")
  }

  @Test func aReviewModelNamedLikeTheFastModelIsAskedOnce() {
    // Remote Config's review_model can name the fast model itself.
    let fast = CallReviewer.fast
    #expect(CallReviewer.Plan(.fastFirst, newest: fast).models == [fast])
    #expect(CallReviewer.Plan(.newestWithRetry, newest: fast).models == [fast])
    #expect(CallReviewer.Plan(.newestShortTimeout, newest: fast).models == [fast])
    // The built-in plans are unchanged.
    #expect(CallReviewer.Plan(.fastFirst, newest: "gemini-4-hydrogen").models == [fast, "gemini-4-hydrogen"])
    #expect(CallReviewer.Plan(.newestWithRetry, newest: "gemini-4-hydrogen").models == ["gemini-4-hydrogen", fast])
  }

  // Review orders (eval/prereg/var-latency-2026-11-21.md), with a model scripted per name

  final class ModelScript: RefereeCalling, @unchecked Sendable {
    enum Reply {
      case json(String)
      case error(any Error)
      /// Never answers on its own; only a deadline ends it.
      case hang
    }

    private let lock = NSLock()
    private var replies: [String: [Reply]]
    private(set) var asked: [String] = []
    /// The request timeout each call carried (nil: the referee's own).
    private(set) var timeouts: [Duration?] = []
    /// The system instructions and the prompt each call carried.
    private(set) var instructions: [String] = []
    private(set) var prompts: [String] = []

    init(_ replies: [String: [Reply]]) { self.replies = replies }

    func ask(model: String, instructions: String, prompt: String) async throws -> (text: String, modelVersion: String?) {
      try await answer(model: model, instructions: instructions, prompt: prompt, timeout: nil)
    }

    func ask(model: String, instructions: String, prompt: String, timeout: Duration) async throws -> (text: String, modelVersion: String?) {
      try await answer(model: model, instructions: instructions, prompt: prompt, timeout: timeout)
    }

    private func answer(model: String, instructions: String, prompt: String, timeout: Duration?) async throws -> (text: String, modelVersion: String?) {
      let next: Reply = lock.withLock {
        asked.append(model)
        timeouts.append(timeout)
        self.instructions.append(instructions)
        prompts.append(prompt)
        guard var list = replies[model], !list.isEmpty else { return .error(URLError(.badServerResponse)) }
        let first = list.removeFirst()
        replies[model] = list
        return first
      }
      switch next {
      case let .json(text): return (text, model + "-001")
      case let .error(error): throw error
      case .hang:
        try await Task.sleep(for: .seconds(30))
        throw URLError(.badServerResponse)
      }
    }
  }

  private static let busy = NSError(domain: CloudFailure.firebaseErrorDomain, code: 503)
  private static let rateLimited = NSError(domain: CloudFailure.firebaseErrorDomain, code: 429)
  private static let unsureJSON = #"{"facts":[],"verdict":"unsure","correction":"","explanation":"It depends."}"#
  /// The fast model upholds the wrong call on a fact the dictionary corrects (garage is masculine).
  private static let wrongFactJSON = #"{"facts":[{"kind":"gender","word":"garage","value":"féminin","tense":"","person":0}],"verdict":"stands","correction":"la garage","explanation":"Garage is feminine."}"#

  private func reviewer(_ order: CallReviewer.Order, _ script: ModelScript, deadline: Duration? = nil) -> CallReviewer {
    var plan = CallReviewer.Plan(order)
    if let deadline { plan.timeouts = plan.timeouts.mapValues { _ in deadline } }
    return CallReviewer(referee: script, clock: NoSleep(), plan: plan)
  }

  @Test func theOrdersAreTheOnesPreRegistered() {
    // C won the pre-registered latency test (eval/results/2026-11-21-var-latency/).
    #expect(CallReviewer.defaultOrder == .fastFirst)
    #expect(CallReviewer.Order.allCases.map(\.rawValue) == ["A", "B", "C"])
    let a = CallReviewer.Plan(.newestWithRetry)
    #expect(a.ladder == ModelLadder(primary: "gemini-4-hydrogen", fallbacks: ["gemini-3.5-flash-lite"], primaryRetries: 1, backoff: .seconds(4)))
    #expect(a.timeouts.isEmpty)
    #expect(a.escalation == nil)
    let b = CallReviewer.Plan(.newestShortTimeout)
    #expect(b.ladder.primary == "gemini-4-hydrogen")
    #expect(b.ladder.primaryRetries == 0)
    #expect(b.timeouts == ["gemini-4-hydrogen": .seconds(20)])
    #expect(b.models == ["gemini-4-hydrogen", "gemini-3.5-flash-lite"])
    let c = CallReviewer.Plan(.fastFirst)
    #expect(c.ladder == ModelLadder(primary: "gemini-3.5-flash-lite", fallbacks: [], primaryRetries: 0))
    #expect(c.timeouts == ["gemini-4-hydrogen": .seconds(20)])
    #expect(c.models == ["gemini-3.5-flash-lite", "gemini-4-hydrogen"])
    // Tests run with no -reviewOrder, so the app's order is the default.
    #expect(CallReviewer.configuredOrder == CallReviewer.defaultOrder)
    #expect(CallReviewer.ladder == CallReviewer.Plan(CallReviewer.defaultOrder).ladder)
    #expect(CallReviewer.ladder.primary == "gemini-3.5-flash-lite")
  }

  @Test func theDefaultReviewAsksTheFastModelAndNamesTheOneThatAnswered() async throws {
    // The sheet passes the default ladder's primary as the model asked first.
    let fastOnly = ModelScript(["gemini-3.5-flash-lite": [.json(Self.overturnJSON)]])
    let r1 = try await CallReviewer(referee: fastOnly, clock: NoSleep()).review(wrongCall)
    #expect(fastOnly.asked == ["gemini-3.5-flash-lite"])
    #expect(ReviewCopy.source(model: r1.model, attempts: r1.attempts) == "Reviewed in the cloud by gemini-3.5-flash-lite, checked against a French dictionary")
    let escalated = ModelScript(["gemini-3.5-flash-lite": [.json(Self.unsureJSON)], "gemini-4-hydrogen": [.json(Self.overturnJSON)]])
    let r2 = try await CallReviewer(referee: escalated, clock: NoSleep()).review(wrongCall)
    #expect(r2.model == "gemini-4-hydrogen")
    #expect(ReviewCopy.source(model: r2.model, attempts: r2.attempts) == "Reviewed in the cloud by gemini-4-hydrogen after gemini-3.5-flash-lite couldn't settle it, checked against a French dictionary")
  }

  @Test func orderAKeepsItsRetryAndTheRefereesOwnTimeout() async throws {
    let script = ModelScript(["gemini-4-hydrogen": [.error(Self.busy), .error(Self.busy)], "gemini-3.5-flash-lite": [.json(Self.overturnJSON)]])
    let r = try await reviewer(.newestWithRetry, script).review(wrongCall)
    #expect(script.asked == ["gemini-4-hydrogen", "gemini-4-hydrogen", "gemini-3.5-flash-lite"])
    #expect(script.timeouts == [nil, nil, nil])
    #expect(r.model == "gemini-3.5-flash-lite")
  }

  @Test func orderBDoesNotRetryTheNewestModel() async throws {
    let script = ModelScript(["gemini-4-hydrogen": [.error(Self.busy)], "gemini-3.5-flash-lite": [.json(Self.overturnJSON)]])
    let r = try await reviewer(.newestShortTimeout, script).review(wrongCall)
    #expect(script.asked == ["gemini-4-hydrogen", "gemini-3.5-flash-lite"])
    #expect(script.timeouts == [.seconds(20), nil])
    #expect(r.model == "gemini-3.5-flash-lite")
    #expect(r.attempts.map(\.outcome) == ["http 503", "ok"])
    #expect(r.decision.outcome == .overturned)
  }

  @Test func orderBStopsWaitingOnTheNewestModelAtItsDeadline() async throws {
    let script = ModelScript(["gemini-4-hydrogen": [.hang], "gemini-3.5-flash-lite": [.json(Self.overturnJSON)]])
    let started = ContinuousClock.now
    let r = try await reviewer(.newestShortTimeout, script, deadline: .milliseconds(100)).review(wrongCall)
    #expect(ContinuousClock.now - started < .seconds(5))
    #expect(script.asked == ["gemini-4-hydrogen", "gemini-3.5-flash-lite"])
    #expect(r.attempts.map(\.outcome) == ["timeout", "ok"])
    #expect(r.model == "gemini-3.5-flash-lite")
    #expect(ReviewCopy.source(model: r.model, attempts: r.attempts) == "Reviewed in the cloud by gemini-3.5-flash-lite (gemini-4-hydrogen was busy), checked against a French dictionary")
  }

  @Test func orderCAsksOnlyTheFastModelWhenItsReviewIsDecided() async throws {
    let script = ModelScript(["gemini-3.5-flash-lite": [.json(Self.overturnJSON)]])
    let r = try await reviewer(.fastFirst, script).review(wrongCall)
    #expect(script.asked == ["gemini-3.5-flash-lite"])
    #expect(r.model == "gemini-3.5-flash-lite")
    #expect(r.decision.outcome == .overturned)
    #expect(ReviewCopy.source(model: r.model, attempts: r.attempts) == "Reviewed in the cloud by gemini-3.5-flash-lite, checked against a French dictionary")
  }

  @Test func orderCAsksTheNewestModelWhenTheFastOneIsUnsure() async throws {
    let script = ModelScript(["gemini-3.5-flash-lite": [.json(Self.unsureJSON)], "gemini-4-hydrogen": [.json(Self.overturnJSON)]])
    let r = try await reviewer(.fastFirst, script).review(wrongCall)
    #expect(script.asked == ["gemini-3.5-flash-lite", "gemini-4-hydrogen"])
    #expect(script.timeouts == [nil, .seconds(20)])
    #expect(r.model == "gemini-4-hydrogen")
    #expect(r.modelVersion == "gemini-4-hydrogen-001")
    #expect(r.attempts.map(\.model) == ["gemini-3.5-flash-lite", "gemini-4-hydrogen"])
    #expect(r.decision.outcome == .overturned)
    #expect(ReviewCopy.source(model: r.model, attempts: r.attempts) == "Reviewed in the cloud by gemini-4-hydrogen after gemini-3.5-flash-lite couldn't settle it, checked against a French dictionary")
  }

  @Test func orderCAsksTheNewestModelWhenTheFastOneFailsTheDictionaryGate() async throws {
    let script = ModelScript(["gemini-3.5-flash-lite": [.json(Self.wrongFactJSON)], "gemini-4-hydrogen": [.json(Self.overturnJSON)]])
    let r = try await reviewer(.fastFirst, script).review(wrongCall)
    #expect(script.asked == ["gemini-3.5-flash-lite", "gemini-4-hydrogen"])
    #expect(r.model == "gemini-4-hydrogen")
    #expect(r.answer.verdict == "overturned")
    #expect(r.decision.outcome == .overturned)
  }

  @Test func orderCAsksTheNewestModelWhenTheFastOneIsUnavailable() async throws {
    let script = ModelScript(["gemini-3.5-flash-lite": [.error(Self.rateLimited)], "gemini-4-hydrogen": [.json(Self.overturnJSON)]])
    let r = try await reviewer(.fastFirst, script).review(wrongCall)
    #expect(script.asked == ["gemini-3.5-flash-lite", "gemini-4-hydrogen"])
    #expect(r.attempts.map(\.outcome) == ["http 429", "ok"])
    #expect(r.model == "gemini-4-hydrogen")
  }

  @Test func orderCKeepsTheFastModelsInconclusiveReviewWhenTheNewestTimesOut() async throws {
    let script = ModelScript(["gemini-3.5-flash-lite": [.json(Self.unsureJSON)], "gemini-4-hydrogen": [.hang]])
    let r = try await reviewer(.fastFirst, script, deadline: .milliseconds(100)).review(wrongCall)
    #expect(r.model == "gemini-3.5-flash-lite")
    #expect(r.decision.outcome == .inconclusive)
    #expect(r.decision.reason == .refereeUnsure)
    #expect(r.attempts.map(\.outcome) == ["ok", "timeout"])
  }

  @Test func orderCFailsOnlyWhenNeitherModelAnswers() async {
    let script = ModelScript(["gemini-3.5-flash-lite": [.error(Self.busy)], "gemini-4-hydrogen": [.error(Self.rateLimited)]])
    do {
      _ = try await reviewer(.fastFirst, script).review(wrongCall)
      Issue.record("expected the review to fail")
    } catch let error as LadderError {
      #expect(error.attempts.map(\.outcome) == ["http 503", "http 429"])
      #expect(error.failure == .modelUnavailable("http 429"))
    } catch {
      Issue.record("unexpected error \(error)")
    }
  }

  @Test func orderCStopsAtOnceOffline() async {
    let script = ModelScript(["gemini-3.5-flash-lite": [.error(URLError(.notConnectedToInternet))], "gemini-4-hydrogen": [.json(Self.overturnJSON)]])
    do {
      _ = try await reviewer(.fastFirst, script).review(wrongCall)
      Issue.record("expected the review to fail offline")
    } catch let error as LadderError {
      #expect(error.failure == .offline)
      #expect(script.asked == ["gemini-3.5-flash-lite"])
    } catch {
      Issue.record("unexpected error \(error)")
    }
  }

  @Test func aDeadlineReturnsTheAnswerWhenItComesInTime() async throws {
    let value = try await CallReviewer.withDeadline(.seconds(5)) { 42 }
    #expect(value == 42)
    await #expect(throws: URLError.self) {
      try await CallReviewer.withDeadline(.milliseconds(50)) { try await Task.sleep(for: .seconds(30)); return 1 }
    }
  }

  @Test func thePromptCarriesTheCallAndItsReasons() {
    let p = CallReviewer.prompt(rightCall)
    #expect(p.contains("Learner's sentence: Je coupe la fromage pour le pique-nique."))
    #expect(p.contains("« la fromage » → « le fromage »"))
    #expect(p.contains("fromage is masculine"))
    #expect(CallReviewer.prompt(ReviewCall(sentence: "a", corrected: "a b", wrong: "", right: "b")).contains("The on-device model gave no reason."))
  }

  // Where the challenged correction was made

  @Test func theRefereeIsToldWhereTheCorrectionWasMade() {
    // Apple's on-device model made it: the prompt and the instructions are the measured ones, word for word.
    #expect(rightCall.correctedBy == nil)
    #expect(CallReviewer.instructions(for: rightCall) == CallReviewer.instructions)
    #expect(CallReviewer.prompt(rightCall) == "Learner's sentence: Je coupe la fromage pour le pique-nique.\nOn-device correction: Je coupe le fromage pour le pique-nique.\nChallenged change: « la fromage » → « le fromage »\nThe on-device model's reasons: fromage is masculine")
    // The cloud check made it: nothing calls it on-device.
    let cloud = ReviewCall(sentence: rightCall.sentence, corrected: rightCall.corrected, wrong: rightCall.wrong, right: rightCall.right, reasons: rightCall.reasons, correctedBy: "gemini-3.5-flash-lite")
    let prompt = CallReviewer.prompt(cloud)
    #expect(prompt == "Learner's sentence: Je coupe la fromage pour le pique-nique.\nCloud correction: Je coupe le fromage pour le pique-nique.\nChallenged change: « la fromage » → « le fromage »\nThe cloud model's reasons: fromage is masculine")
    let instructions = CallReviewer.instructions(for: cloud)
    #expect(instructions.contains("A cloud model corrected the learner's sentence, and the learner challenged one of its changes."))
    #expect(instructions.contains("That model's reasons may be wrong; do not repeat them unless they are right."))
    for text in [prompt, instructions] { #expect(!text.contains("on-device"), "\(text)") }
    #expect(CallReviewer.prompt(ReviewCall(sentence: "a", corrected: "a b", wrong: "", right: "b", correctedBy: "gemini-3.5-flash-lite")).hasSuffix("The cloud model gave no reason."))
  }

  @Test func aCardsChallengeCarriesWhereItsCheckRan() throws {
    let sentence = "Je coupe la fromage pour le pique-nique."
    let model = CheckResult(corrected: "Je coupe le fromage pour le pique-nique.", mistakes: [
      Mistake(span: "la fromage", type: "gender", facts: [GrammarFact(kind: "gender", word: "fromage", value: "masculin", tense: "", person: 0)], correction: "le fromage", explanation: ""),
    ])
    let (checked, report) = AnswerChecker.check(model)
    func answer(ranOn version: String) -> CheckedAnswer {
      CheckedAnswer(input: sentence, outcome: .init(result: model, checked: checked, report: report, modelVersion: version, toolCalls: [], latency: .seconds(1), retried: false), cloudModel: "gemini-3.5-flash-lite")
    }
    let onDevice = answer(ranOn: SentenceChecker.onDeviceModelVersion)
    let cloud = answer(ranOn: "gemini-3.5-flash-lite-001")
    #expect(WhyContext(onDevice).correctedBy == nil)
    #expect(WhyContext(cloud).correctedBy == "gemini-3.5-flash-lite")
    #expect(WhyContext(cloud).sentence == sentence)
    let card = try #require(cloud.presentation.cards.first)
    #expect(ReviewCall(card: card, context: WhyContext(cloud)).correctedBy == "gemini-3.5-flash-lite")
    #expect(ReviewCall(card: card, context: WhyContext(onDevice)).correctedBy == nil)
    // The Challenge sheet's heading says who made the change: this iPhone (unchanged, filmed), the cloud,
    // or nobody just now (Try it's prepared example).
    #expect(ReviewCopy.callHeading(WhyContext(onDevice)) == "The correction on this iPhone")
    #expect(ReviewCopy.callHeading(WhyContext(cloud)) == "The correction made in the cloud")
    #expect(ReviewCopy.callHeading(WhyContext(onDevice, prepared: true)) == "The prepared correction")
  }

  @Test func aChangeTheCloudMadeIsNotRefereedFirstByTheModelThatMadeIt() async throws {
    let fast = CallReviewer.fast
    let c = CallReviewer.Plan(.fastFirst, newest: "gemini-4-hydrogen")
    // Apple's model made it: the configured plan.
    #expect(c.first(notBy: nil) == c)
    // The cloud check's default model is the fast model: the newest goes first, with its 20 s timeout,
    // and the fast model only when the newest doesn't answer.
    let cloud = c.first(notBy: fast)
    #expect(cloud.ladder == ModelLadder(primary: "gemini-4-hydrogen", fallbacks: [fast], primaryRetries: 0))
    #expect(cloud.timeouts == ["gemini-4-hydrogen": .seconds(20)])
    #expect(cloud.escalation == nil)
    #expect(cloud.models == ["gemini-4-hydrogen", fast])
    // A cloud model the plan doesn't ask first changes nothing.
    #expect(c.first(notBy: "gemini-3.5-flash") == c)
    let a = CallReviewer.Plan(.newestWithRetry, newest: "gemini-4-hydrogen")
    #expect(a.first(notBy: fast) == a)
    // The newest made it (check_cloud_model set to it): the fast model goes first.
    #expect(a.first(notBy: "gemini-4-hydrogen").models == [fast, "gemini-4-hydrogen"])
    // Only one model is configured: it is the only one that can answer.
    let single = CallReviewer.Plan(.fastFirst, newest: fast)
    #expect(single.first(notBy: fast) == single)

    // A challenge queued with no signal keeps who made the change while the app is open, so the queue's
    // review still doesn't ask that model first.
    let queuedCall = ReviewCall(sentence: "J'ai pris la bus.", corrected: "J'ai pris le bus.", wrong: "la", right: "le", correctedBy: fast)
    #expect(StoredChallenge.fitted(queuedCall).correctedBy == fast)
    #expect(StoredChallenge.fitted(ReviewCall(sentence: "a", corrected: "b", wrong: "a", right: "b")).correctedBy == nil)
    // The trace's fallback flag compares with the model the review really asked first.
    #expect(!CallReviewer.isFallback(answeredBy: "gemini-4-hydrogen", plan: c, call: queuedCall))
    #expect(CallReviewer.isFallback(answeredBy: fast, plan: c, call: queuedCall))
    let onDeviceCall = ReviewCall(sentence: "J'ai pris la bus.", corrected: "J'ai pris le bus.", wrong: "la", right: "le")
    #expect(!CallReviewer.isFallback(answeredBy: fast, plan: c, call: onDeviceCall))
    #expect(CallReviewer.isFallback(answeredBy: "gemini-4-hydrogen", plan: c, call: onDeviceCall))

    // A challenge of a change the cloud check made, with the app's plan.
    let call = ReviewCall(sentence: wrongCall.sentence, corrected: wrongCall.corrected, wrong: wrongCall.wrong, right: wrongCall.right, explanation: wrongCall.explanation, correctedBy: fast)
    let script = ModelScript(["gemini-4-hydrogen": [.json(Self.overturnJSON)], fast: [.json(Self.overturnJSON)]])
    let r = try await CallReviewer(referee: script, clock: NoSleep()).review(call)
    #expect(script.asked == ["gemini-4-hydrogen"])
    #expect(script.timeouts == [.seconds(20)])
    #expect(r.model == "gemini-4-hydrogen")
    #expect(r.decision.outcome == .overturned)
    #expect(script.instructions == [CallReviewer.instructions(for: call)])
    #expect(script.prompts == [CallReviewer.prompt(call)])
    // The newest is busy: the fast model answers, and the source line says the newest was busy.
    let busy = ModelScript(["gemini-4-hydrogen": [.error(Self.rateLimited)], fast: [.json(Self.overturnJSON)]])
    let r2 = try await CallReviewer(referee: busy, clock: NoSleep()).review(call)
    #expect(busy.asked == ["gemini-4-hydrogen", fast])
    #expect(ReviewCopy.source(model: r2.model, attempts: r2.attempts) == "Reviewed in the cloud by gemini-3.5-flash-lite (gemini-4-hydrogen was busy), checked against a French dictionary")
    // The same change made on the device: the fast model first, with the measured instructions.
    let onDevice = ModelScript([fast: [.json(Self.overturnJSON)]])
    _ = try await CallReviewer(referee: onDevice, clock: NoSleep()).review(wrongCall)
    #expect(onDevice.asked == [fast])
    #expect(onDevice.instructions == [CallReviewer.instructions])
  }

  // Copy

  @Test func copyReadsLikeAReviewWithNoMiddleDots() {
    let stands = decide(rightCall, "stands", "le fromage", [fact("gender", "fromage", "masculin")])
    let overturned = decide(wrongCall, "overturned", "le garage", [fact("gender", "garage", "masculin")])
    #expect(ReviewCopy.title(.stands) == "Correction upheld")
    #expect(ReviewCopy.title(.overturned) == "Correction overturned")
    #expect(ReviewCopy.title(.inconclusive) == "Inconclusive")
    #expect(ReviewCopy.body(overturned) == "Your words were right. The correction is withdrawn.")
    #expect(ReviewCopy.waitingButton == "Waiting for signal")
    #expect(ReviewCopy.source(model: "gemini-4-hydrogen", attempts: [ModelAttempt(model: "gemini-4-hydrogen", outcome: "ok", milliseconds: 900)]) == "Reviewed in the cloud by gemini-4-hydrogen, checked against a French dictionary")
    #expect(ReviewCopy.source(model: "gemini-4-hydrogen", attempts: []) == "Reviewed in the cloud by gemini-4-hydrogen, checked against a French dictionary")
    // The fast model was busy, not unsure: the sheet says so.
    let busyFirst = [ModelAttempt(model: "gemini-3.5-flash-lite", outcome: "http 503", milliseconds: 300), ModelAttempt(model: "gemini-4-hydrogen", outcome: "ok", milliseconds: 4000)]
    #expect(ReviewCopy.source(model: "gemini-4-hydrogen", attempts: busyFirst) == "Reviewed in the cloud by gemini-4-hydrogen (gemini-3.5-flash-lite was busy), checked against a French dictionary")
    let timedOut = [ModelAttempt(model: "gemini-4-hydrogen", outcome: "timeout", milliseconds: 20000), ModelAttempt(model: "gemini-3.5-flash-lite", outcome: "ok", milliseconds: 900)]
    #expect(ReviewCopy.source(model: "gemini-3.5-flash-lite", attempts: timedOut) == "Reviewed in the cloud by gemini-3.5-flash-lite (gemini-4-hydrogen was busy), checked against a French dictionary")
    let quota = [ModelAttempt(model: "gemini-4-hydrogen", outcome: "http 429", milliseconds: 200), ModelAttempt(model: "gemini-3.5-flash-lite", outcome: "ok", milliseconds: 900)]
    #expect(ReviewCopy.source(model: "gemini-3.5-flash-lite", attempts: quota) == "Reviewed in the cloud by gemini-3.5-flash-lite (gemini-4-hydrogen was busy), checked against a French dictionary")
    let garbled = [ModelAttempt(model: "gemini-3.5-flash-lite", outcome: "bad json", milliseconds: 800), ModelAttempt(model: "gemini-4-hydrogen", outcome: "ok", milliseconds: 4000)]
    #expect(ReviewCopy.source(model: "gemini-4-hydrogen", attempts: garbled) == "Reviewed in the cloud by gemini-4-hydrogen (gemini-3.5-flash-lite gave no usable answer), checked against a French dictionary")
    let reasons: [ReviewDecision.Reason] = [.none, .refereeUnsure, .dictionaryDisagreed("garage is masculine"), .dictionaryDisagreed(""), .sameAsCall, .unknownWord("garrage"), .noCheckedFact]
    var lines = [ReviewCopy.button, ReviewCopy.reviewingButton, ReviewCopy.waitingButton, ReviewCopy.sheetTitle, ReviewCopy.callHeading, ReviewCopy.reviewHeading, ReviewCopy.reviewing, ReviewCopy.waitingTitle, ReviewCopy.waitingBody, ReviewCopy.failedTitle, ReviewCopy.retry, ReviewCopy.refereeProse, ReviewCopy.body(stands), ReviewCopy.body(overturned), ReviewCopy.took(milliseconds: 2345)]
    for reason in reasons {
      let d = ReviewDecision(outcome: .inconclusive, reason: reason, settled: "", learnersWords: false, facts: [], explanation: "", showsExplanation: false, records: [])
      lines.append(ReviewCopy.body(d))
      #expect(ReviewCopy.body(d).hasSuffix("The correction stays as it was."))
    }
    for failure in [CloudFailure.offline, .transient("x"), .modelUnavailable("x"), .fatal("x")] { lines.append(ChallengeModel.plain(failure)) }
    for line in lines {
      #expect(!line.contains("·"), "middle dot in: \(line)")
      #expect(!line.isEmpty)
    }
    #expect(ReviewCopy.took(milliseconds: 2345) == "Took 2.3 s")
  }

  /// A merge once left `ChallengeModel`'s first doc sentence twice on one line, with a second `///` in the middle.
  @Test func noDocCommentIsRepeatedOnOneLine() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Carnet")
    let walker = try #require(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
    var files = 0
    for case let url as URL in walker where url.pathExtension == "swift" {
      files += 1
      let text = try String(contentsOf: url, encoding: .utf8)
      for (n, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
        let doc = line.trimmingCharacters(in: .whitespaces)
        guard doc.hasPrefix("///") else { continue }
        #expect(!doc.dropFirst(3).contains("///"), "\(url.lastPathComponent):\(n + 1) has two doc comments on one line")
      }
    }
    #expect(files > 20)
  }
}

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

    func ask(model: String, prompt: String) async throws -> (text: String, modelVersion: String?) {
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
    let reviewer = CallReviewer(referee: referee, clock: NoSleep())
    let r = try await reviewer.review(wrongCall)
    #expect(referee.asked == ["gemini-4-hydrogen", "gemini-4-hydrogen", "gemini-3.5-flash-lite"])
    #expect(r.model == "gemini-3.5-flash-lite")
    #expect(r.modelVersion == "gemini-3.5-flash-lite-001")
    #expect(r.attempts.map(\.outcome) == ["http 503", "http 503", "ok"])
    #expect(r.decision.outcome == .overturned)
    #expect(ReviewCopy.source(model: r.model, asked: CallReviewer.ladder.primary) == "Reviewed in the cloud by gemini-3.5-flash-lite (gemini-4-hydrogen was busy), checked against a French dictionary")
  }

  @Test func offlineFailsFastAsOffline() async {
    let referee = ScriptedReferee([.failure(URLError(.notConnectedToInternet))])
    let reviewer = CallReviewer(referee: referee, clock: NoSleep())
    do {
      _ = try await reviewer.review(wrongCall)
      Issue.record("expected the review to fail offline")
    } catch let error as LadderError {
      #expect(error.failure == .offline)
      #expect(referee.asked == ["gemini-4-hydrogen"])
    } catch {
      Issue.record("unexpected error \(error)")
    }
  }

  @Test func thePromptCarriesTheCallAndItsReasons() {
    let p = CallReviewer.prompt(rightCall)
    #expect(p.contains("Learner's sentence: Je coupe la fromage pour le pique-nique."))
    #expect(p.contains("« la fromage » → « le fromage »"))
    #expect(p.contains("fromage is masculine"))
    #expect(CallReviewer.prompt(ReviewCall(sentence: "a", corrected: "a b", wrong: "", right: "b")).contains("The on-device model gave no reason."))
  }

  // Copy

  @Test func copyReadsLikeAReviewWithNoMiddleDots() {
    let stands = decide(rightCall, "stands", "le fromage", [fact("gender", "fromage", "masculin")])
    let overturned = decide(wrongCall, "overturned", "le garage", [fact("gender", "garage", "masculin")])
    #expect(ReviewCopy.title(.stands) == "Call stands")
    #expect(ReviewCopy.title(.overturned) == "Call overturned")
    #expect(ReviewCopy.title(.inconclusive) == "Inconclusive")
    #expect(ReviewCopy.body(overturned) == "Your words were right. The correction is withdrawn.")
    #expect(ReviewCopy.waitingButton == "Waiting for signal")
    #expect(ReviewCopy.source(model: "gemini-4-hydrogen", asked: "gemini-4-hydrogen") == "Reviewed in the cloud by gemini-4-hydrogen, checked against a French dictionary")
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
}

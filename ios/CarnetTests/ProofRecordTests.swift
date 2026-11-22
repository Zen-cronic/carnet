import Foundation
import Testing
@testable import Carnet

/// The dictionary record's counters: each verdict the check screen shows counts once, in one counter.
/// The sentences are daily-life ones written for these tests, not the eval set.
@Suite("Dictionary record")
@MainActor
struct ProofRecordTests {
  let t0 = Date(timeIntervalSince1970: 1_800_000_000)

  private func fact(_ kind: String, _ word: String, _ value: String) -> GrammarFact {
    GrammarFact(kind: kind, word: word, value: value, tense: "", person: 0)
  }

  /// A hand-written model answer through the real dictionary check, as the screen would show it.
  private func present(_ input: String, corrected: String, _ mistakes: [Mistake]) -> CheckPresentation {
    let (checked, report) = AnswerChecker.check(CheckResult(corrected: corrected, mistakes: mistakes))
    return CheckPresentation(input: input, checked: checked, report: report)
  }

  /// The counters that changed, and by how much.
  private func delta(_ a: RecordCounts, _ b: RecordCounts) -> [String: Int] {
    let pairs: [(String, Int, Int)] = [
      ("checks", a.checks, b.checks), ("onDevice", a.onDevice, b.onDevice), ("inCloud", a.inCloud, b.inCloud),
      ("nothingFlagged", a.nothingFlagged, b.nothingFlagged), ("confirmed", a.confirmed, b.confirmed),
      ("lookedUp", a.lookedUp, b.lookedUp), ("fixed", a.fixed, b.fixed), ("turnedDown", a.turnedDown, b.turnedDown),
    ]
    return Dictionary(uniqueKeysWithValues: pairs.compactMap { $0.2 != $0.1 ? ($0.0, $0.2 - $0.1) : nil })
  }

  private func counted(_ p: CheckPresentation, _ sentence: String, source: AITrace.Source = .onDevice) throws -> (RecordState, [String: Int]) {
    let before = RecordState()
    let after = try #require(RecordTally.note(before, presentation: p, sentence: sentence, source: source, now: t0))
    return (after, delta(before.counts, after.counts))
  }

  // Each verdict path

  @Test func aConfirmedFactCountsOnceAsConfirmed() throws {
    let s = "Hier, j'ai réparé la garage."
    let p = present(s, corrected: "Hier, j'ai réparé le garage.", [
      Mistake(span: "la garage", type: "gender", facts: [fact("gender", "garage", "masculin")], correction: "le garage", explanation: ""),
    ])
    #expect(p.cards.flatMap(\.facts).map(\.status) == [.checked])
    let (state, d) = try counted(p, s)
    #expect(d == ["checks": 1, "onDevice": 1, "confirmed": 1])
    #expect(state.fixes.isEmpty && state.turnedDown.isEmpty)
  }

  @Test func aFactTheDictionaryFixedCountsOnceAndIsListed() throws {
    let s = "Hier, j'ai réparé la garage."
    let p = present(s, corrected: "Hier, j'ai réparé le garage.", [
      Mistake(span: "la garage", type: "gender", facts: [fact("gender", "garage", "féminin")], correction: "le garage", explanation: ""),
    ])
    #expect(p.chip == .correctedByDictionary)
    let (state, d) = try counted(p, s)
    #expect(d == ["checks": 1, "onDevice": 1, "fixed": 1])
    let item = try #require(state.fixes.first)
    #expect(state.fixes.count == 1)
    #expect(item.kind == .fixed)
    #expect(item.dictionarySays == "garage is masculine")
    #expect(item.modelSaid == "feminine")
    #expect(item.line == "The model said feminine. The dictionary says garage is masculine.")
    #expect(item.sentence == s)
  }

  @Test func aFactLookedUpForAnUnexplainedChangeCountsOnce() throws {
    let s = "Hier, j'ai réparé la garage."
    let p = present(s, corrected: "Hier, j'ai réparé le garage.", [])
    #expect(p.cards.flatMap(\.facts).map(\.status) == [.fromDictionary])
    let (_, d) = try counted(p, s)
    #expect(d == ["checks": 1, "onDevice": 1, "lookedUp": 1])
  }

  @Test func aTurnedDownChangeCountsOnceAndIsListed() throws {
    let s = "Après le cours, je range la salle."
    let p = present(s, corrected: "Après le cours, je range le salle.", [
      Mistake(span: "la salle", type: "gender", facts: [fact("gender", "salle", "masculin")], correction: "le salle", explanation: "Salle is masculine."),
    ])
    #expect(p.upheld.count == 1 && p.cards.isEmpty)
    let (state, d) = try counted(p, s)
    // Nothing is left to fix, so it is also a check with nothing flagged.
    #expect(d == ["checks": 1, "onDevice": 1, "turnedDown": 1, "nothingFlagged": 1])
    let item = try #require(state.turnedDown.first)
    #expect(item.line == "Your words were right: salle is feminine. The model said masculine.")
  }

  @Test func aCleanCheckCountsOnceAsNothingFlagged() throws {
    let s = "Je prends le métro pour aller au travail."
    let p = present(s, corrected: s, [])
    #expect(p.isClean)
    let (_, d) = try counted(p, s)
    #expect(d == ["checks": 1, "onDevice": 1, "nothingFlagged": 1])
  }

  @Test func whereTheCheckRanCountsOnce() throws {
    let s = "Je prends le métro pour aller au travail."
    let p = present(s, corrected: s, [])
    #expect(try counted(p, s, source: .inCloud).1 == ["checks": 1, "inCloud": 1, "nothingFlagged": 1])
    #expect(try counted(p, s, source: .failed).1 == ["checks": 1, "nothingFlagged": 1])
    // The source is AITrace's: Apple's model by its version string, anything else is the cloud.
    #expect(AITrace.source(modelVersion: SentenceChecker.onDeviceModelVersion) == .onDevice)
    #expect(AITrace.source(modelVersion: "gemini-3.5-flash-lite") == .inCloud)
  }

  @Test func aMixedCheckCountsEachFactInOneCounter() throws {
    // An auxiliary fact confirmed, and an article change turned down (its fact was wrong).
    let s = "Hier, j'ai entré dans la salle."
    let p = present(s, corrected: "Hier, je suis entré dans le salle.", [
      Mistake(span: "j'ai entré", type: "auxiliary", facts: [fact("auxiliary", "entrer", "être")], correction: "je suis entré", explanation: ""),
      Mistake(span: "la salle", type: "gender", facts: [fact("gender", "salle", "masculin")], correction: "le salle", explanation: ""),
    ])
    let shown = p.cards.flatMap(\.facts)
    let (_, d) = try counted(p, s)
    #expect(d["checks"] == 1)
    #expect(d["turnedDown"] == p.upheld.count)
    #expect((d["confirmed"] ?? 0) + (d["fixed"] ?? 0) + (d["lookedUp"] ?? 0) == shown.count)
    #expect(d["nothingFlagged"] == nil)
  }

  // Re-checks, the notebook's 30-minute rule

  @Test func aReCheckOfTheSameSentenceWithin30MinutesIsNotCounted() throws {
    let s = "Hier, j'ai réparé la garage."
    let p = present(s, corrected: "Hier, j'ai réparé le garage.", [
      Mistake(span: "la garage", type: "gender", facts: [fact("gender", "garage", "féminin")], correction: "le garage", explanation: ""),
    ])
    let first = try #require(RecordTally.note(RecordState(), presentation: p, sentence: s, source: .onDevice, now: t0))
    #expect(RecordTally.note(first, presentation: p, sentence: s, source: .onDevice, now: t0.addingTimeInterval(60)) == nil)
    // Spaces around the sentence don't make it a new one (the notebook trims it the same way).
    #expect(RecordTally.note(first, presentation: p, sentence: " \(s) ", source: .onDevice, now: t0.addingTimeInterval(29 * 60)) == nil)
    // The window runs from the check that was counted, as in the notebook.
    let later = try #require(RecordTally.note(first, presentation: p, sentence: s, source: .onDevice, now: t0.addingTimeInterval(30 * 60)))
    #expect(later.counts.checks == 2 && later.counts.fixed == 2 && later.fixes.count == 2)
    // Another sentence counts at once.
    let other = "Je prends le métro pour aller au travail."
    let next = try #require(RecordTally.note(first, presentation: present(other, corrected: other, []), sentence: other, source: .onDevice, now: t0.addingTimeInterval(60)))
    #expect(next.counts.checks == 2)
    #expect(RecordTally.recheckWindow == LedgerRules.recheckWindow)
  }

  @Test func theListsKeepTheLastFiveNewestFirst() throws {
    var state = RecordState()
    for n in 0 ..< 7 {
      let s = "Hier, j'ai réparé la garage \(n)."
      let p = present(s, corrected: "Hier, j'ai réparé le garage \(n).", [
        Mistake(span: "la garage", type: "gender", facts: [fact("gender", "garage", "féminin")], correction: "le garage", explanation: ""),
      ])
      state = try #require(RecordTally.note(state, presentation: p, sentence: s, source: .onDevice, now: t0.addingTimeInterval(Double(n) * 60)))
    }
    #expect(state.counts.fixed == 7)
    #expect(state.fixes.count == RecordState.listLimit)
    #expect(state.fixes.first?.sentence == "Hier, j'ai réparé la garage 6.")
    #expect(state.fixes.last?.sentence == "Hier, j'ai réparé la garage 2.")
  }

  @Test func longSentencesAreTrimmedAtAWord() {
    let long = "Ce matin, je suis allé au marché avec mes amis pour acheter des légumes, du pain et un peu de fromage."
    let short = RecordTally.trim(long)
    #expect(short.count <= RecordTally.sentenceLimit + 1)
    #expect(short.hasSuffix("…"))
    #expect(long.hasPrefix(String(short.dropLast())))
    #expect(RecordTally.trim("Je vais au travail.") == "Je vais au travail.")
  }

  @Test func percentOnThisIPhone() {
    #expect(RecordCounts().onDevicePercent == nil)
    #expect(RecordCounts(onDevice: 46, inCloud: 2).onDevicePercent == 96)
    #expect(RecordCounts(onDevice: 3, inCloud: 0).onDevicePercent == 100)
    #expect(RecordCounts(fixed: 4, turnedDown: 2).overruled == 6)
  }

  // The account

  @Test func theRecordStartsAgainWhenTheAccountIsReplaced() {
    var s = RecordState()
    s.counts.checks = 5
    // First sign-in: the record made before it is kept and adopted.
    let adopted = RecordTally.owned(s, by: "uid-a")
    #expect(adopted.owner == "uid-a" && adopted.counts.checks == 5)
    #expect(RecordTally.owned(adopted, by: "uid-a") == adopted)
    // Not signed in right now (offline launch): nothing changes.
    #expect(RecordTally.owned(adopted, by: nil) == adopted)
    // Firebase deleted the account after 30 days and a new one signed in: a new record.
    let fresh = RecordTally.owned(adopted, by: "uid-b")
    #expect(fresh == RecordState(owner: "uid-b"))
  }

  @Test func theRecordIsSavedOnThePhoneAndResetsWithTheAccount() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("record-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: file) }
    var uid: String? = "uid-a"
    let record = ProofRecord(file: file, uid: { uid })
    record.now = { self.t0 }
    let s = "Hier, j'ai réparé la garage."
    let p = present(s, corrected: "Hier, j'ai réparé le garage.", [
      Mistake(span: "la garage", type: "gender", facts: [fact("gender", "garage", "féminin")], correction: "le garage", explanation: ""),
    ])
    #expect(record.noteCheck(p, sentence: s, source: .onDevice))
    #expect(!record.noteCheck(p, sentence: s, source: .onDevice))
    #expect(record.state.counts.checks == 1)

    // A new launch reads the same record from the file.
    let reopened = ProofRecord(file: file, uid: { uid })
    #expect(reopened.state == record.state)
    #expect(reopened.state.owner == "uid-a")
    // The saved file holds a hash of the sentence for the re-check rule, not the sentence itself.
    #expect(reopened.state.recent.keys.allSatisfy { !$0.contains(" ") && $0.count == 16 })

    uid = "uid-b"
    reopened.refreshOwner()
    #expect(reopened.state == RecordState(owner: "uid-b"))
    #expect(ProofRecord(file: file, uid: { uid }).state == RecordState(owner: "uid-b"))
  }

  @Test func aCheckedAnswerIsCountedWithWhereItRan() {
    let record = ProofRecord(file: nil, uid: { nil })
    let s = "Je prends le métro pour aller au travail."
    let result = CheckResult(corrected: s, mistakes: [])
    let (checked, report) = AnswerChecker.check(result)
    let onDevice = CheckedAnswer(input: s, outcome: .init(result: result, checked: checked, report: report, modelVersion: SentenceChecker.onDeviceModelVersion, toolCalls: [], latency: .seconds(1), retried: false))
    let other = "Je vais au café avec mes amis."
    let r2 = CheckResult(corrected: other, mistakes: [])
    let (c2, rep2) = AnswerChecker.check(r2)
    let cloud = CheckedAnswer(input: other, outcome: .init(result: r2, checked: c2, report: rep2, modelVersion: "gemini-3.5-flash-lite", toolCalls: [], latency: .seconds(1), retried: false))
    record.noteCheck(onDevice)
    record.noteCheck(cloud)
    #expect(record.state.counts.onDevice == 1)
    #expect(record.state.counts.inCloud == 1)
    #expect(record.state.counts.checks == 2)
  }

  // Challenges

  @Test func challengeOutcomesAreCountedFromTheNotebook() {
    func challenge(_ n: Int, _ status: StoredChallenge.Status, _ outcome: ReviewDecision.Outcome?) -> StoredChallenge {
      StoredChallenge(id: "test-chal-\(n)", call: ReviewCall(sentence: "Je prends la bus.", corrected: "Je prends le bus.", wrong: "la bus", right: "le bus"),
                      mistakeId: "", status: status, outcome: outcome, settled: "", model: "", createdAt: t0, updatedAt: t0)
    }
    let tally = ChallengeTally([
      challenge(0, .decided, .overturned), challenge(1, .decided, .overturned),
      challenge(2, .decided, .stands), challenge(3, .decided, .inconclusive),
      challenge(4, .queued, nil), challenge(5, .reviewing, nil), challenge(6, .failed, nil),
    ])
    #expect(tally.sent == 7)
    #expect(tally.overturned == 2)
    #expect(tally.upheld == 1)
    #expect(tally.inconclusive == 1)
    #expect(tally.waiting == 2)
    #expect(tally.unfinished == 1)
    #expect(tally.overturned + tally.upheld + tally.inconclusive + tally.waiting + tally.unfinished == tally.sent)
    #expect(ChallengeTally([]) == ChallengeTally())
  }

  @Test func aDecidedChallengeChangesOnlyItsOutcomeCounter() {
    let queued = StoredChallenge(id: "test-chal-q", call: ReviewCall(sentence: "Je prends la bus.", corrected: "Je prends le bus.", wrong: "la bus", right: "le bus"),
                                 mistakeId: "", status: .queued, outcome: nil, settled: "", model: "", createdAt: t0, updatedAt: t0)
    var decided = queued
    decided.status = .decided
    decided.outcome = .stands
    // The same challenge, before and after its review: still one sent.
    #expect(ChallengeTally([queued]).sent == 1 && ChallengeTally([queued]).waiting == 1)
    #expect(ChallengeTally([decided]).sent == 1 && ChallengeTally([decided]).upheld == 1 && ChallengeTally([decided]).waiting == 0)
  }

  // Copy

  @Test func theScreenCopyHasNoMiddleDots() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Carnet/Record")
    for name in ["RecordView.swift", "ProofRecord.swift", "MeasuredResults.swift"] {
      let text = try String(contentsOf: app.appendingPathComponent(name), encoding: .utf8)
      #expect(!text.contains("\u{00B7}"), "\(name) has a middle dot")
      #expect(!text.contains("\u{2022}"), "\(name) has a bullet")
    }
  }
}

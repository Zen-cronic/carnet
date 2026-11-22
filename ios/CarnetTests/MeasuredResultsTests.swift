import Foundation
import Testing
@testable import Carnet

/// The measured section reads the committed score files shipped in the app. These tests read the same
/// files from the repository with plain JSON parsing and check every number the screen shows.
@Suite("Measured results")
struct MeasuredResultsTests {
  private var root: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }

  private func json(_ source: MeasuredResults.Source) throws -> [String: Any] {
    let data = try Data(contentsOf: root.appendingPathComponent(source.path))
    return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
  }

  private func int(_ any: Any?) -> Int? { (any as? NSNumber)?.intValue }
  private func double(_ any: Any?) -> Double? { (any as? NSNumber)?.doubleValue }

  @Test func theBundledFilesAreTheCommittedOnes() throws {
    for source in MeasuredResults.Sources.all {
      let committed = try Data(contentsOf: root.appendingPathComponent(source.path))
      let url = try #require(Bundle.main.url(forResource: source.file, withExtension: nil), "\(source.file) is not in the app")
      #expect(try Data(contentsOf: url) == committed, "\(source.file) in the app differs from \(source.path)")
      // The date on the screen is the date in the folder name.
      #expect(source.folder.hasPrefix("eval/results/" + source.date))
    }
    // The app's project lists each one, so a new build always ships the committed file.
    let project = try String(contentsOf: root.appendingPathComponent("ios/project.yml"), encoding: .utf8)
    for source in MeasuredResults.Sources.all {
      #expect(project.contains("../" + source.path), "ios/project.yml doesn't bundle \(source.path)")
    }
  }

  @Test func theSentenceCheckNumbersEqualTheScoreFiles() throws {
    let r = try MeasuredResults.bundled().sentences
    let k = try json(MeasuredResults.Sources.sentences)
    let shown = try #require((k["shown"] as? [String: Any])?["toolsOff"] as? [String: Any])
    let raw = try #require(k["toolsOff"] as? [String: Any])
    #expect(r.date == "2026-11-21")
    #expect(r.caught == int(shown["caught"]))
    #expect(r.planted == int(shown["plantedErrors"]))
    #expect(r.sentences == int(shown["sentences"]))
    #expect(r.wrongFactsShown == int(shown["wrongFacts"]))
    #expect(r.wrongFactsModelAlone == int(raw["wrongFacts"]))
    #expect(r.falseAlarmsShown == int(shown["falseAlarmsOnCleanSentences"]))
    #expect(r.medianMs == double(shown["medianLatencyMs"]))
    #expect(r.noAnswer == int(shown["failedCalls"]))
    #expect("\(r.answeredOnDevice)/\(r.sentences)" == shown["onDeviceShare"] as? String)

    let phone = try json(MeasuredResults.Sources.sentencesPhone)
    let checked = try #require((phone["checked"] as? [String: Any])?["toolsOff"] as? [String: Any])
    #expect(r.phoneDate == "2026-11-18")
    #expect(r.phoneCaught == int(checked["caught"]))
    #expect(r.phoneWrongFactsShown == int(checked["wrongFacts"]))
    #expect(r.phoneWrongFactsModelAlone == int((phone["toolsOff"] as? [String: Any])?["wrongFacts"]))
    #expect(r.phoneMedianMs == double(checked["medianLatencyMs"]))

    // The headline, as the README states it.
    #expect(r.wrongFactsShown == 0)
    #expect(r.wrongFactsModelAlone == 3)
    #expect(r.caught == 19 && r.planted == 25)
    #expect(r.cloudCalls == 0)
    #expect(r.correctSentences == 3)
    #expect(r.plantedByKind == ["gender": 11, "conjugation": 7, "auxiliary": 4, "agreement": 3])
    #expect(MeasuredResults.seconds(r.medianMs) == "3.5 s")
    #expect(MeasuredResults.seconds(r.phoneMedianMs) == "3.3 s")
  }

  @Test func theChallengeNumbersEqualTheScoreFiles() throws {
    let r = try MeasuredResults.bundled().challenge
    let first = try json(MeasuredResults.Sources.challenge)
    let cases = try #require(first["cases"] as? [[String: Any]])
    #expect(r.date == "2026-11-20")
    #expect(r.wrongCalls == cases.filter { $0["kind"] as? String == "wrong_call" }.count)
    #expect(r.rightCalls == cases.filter { $0["kind"] as? String == "right_call" }.count)
    #expect(r.overturned == int(first["overturned"]))
    #expect(r.upheld == int(first["upheld"]))
    #expect(r.wrongFacts == int(first["wrongFacts"]))

    let orders = try json(MeasuredResults.Sources.challengeOrders)
    let adopted = try #require((orders["decision"] as? [String: Any])?["adopted"] as? String)
    let order = try #require((orders["orders"] as? [[String: Any]])?.first { $0["order"] as? String == adopted })
    #expect(r.fasterDate == "2026-11-21")
    #expect(r.adoptedOrder == adopted)
    #expect(r.fasterOverturned == int(order["overturned"]))
    #expect(r.fasterUpheld == int(order["upheld"]))
    #expect(r.fasterWrongFacts == int(order["wrongFacts"]))
    #expect(r.fasterMedianMs == double(order["medianMs"]))
    // The app's own order is the one the test adopted.
    #expect(adopted == CallReviewer.defaultOrder.rawValue)

    #expect((r.overturned, r.upheld, r.wrongFacts) == (4, 5, 0))
    #expect((r.fasterOverturned, r.fasterUpheld, r.fasterWrongFacts) == (5, 5, 0))
    #expect(MeasuredResults.seconds(r.fasterMedianMs) == "0.9 s")
  }

  @Test func theWeeklyPlanNumbersEqualTheScoreFile() throws {
    let r = try MeasuredResults.bundled().plan
    let p = try json(MeasuredResults.Sources.plan)
    let runs = try #require(p["runs"] as? [[String: Any]]).filter { ($0["failed"] as? Bool) != true }
    #expect(r.date == "2026-11-20")
    #expect(r.runs == runs.count)
    #expect(r.notebookMistakes == int(p["mistakes"]))
    #expect(r.focusItems == runs.reduce(0) { $0 + (int($1["items"]) ?? 0) })
    #expect(r.focusFromNotebook == runs.reduce(0) { $0 + (int($1["items"]) ?? 0) - (($1["foreignRules"] as? [Any])?.count ?? 0) })
    #expect(r.wrongFactsShown == runs.reduce(0) { $0 + (($1["wrongFacts"] as? [Any])?.count ?? 0) })
    #expect(r.countMismatches == runs.reduce(0) { $0 + (($1["countMismatches"] as? [Any])?.count ?? 0) })
    #expect(r.medianMs == double(p["medianMs"]))
    #expect(r.fallbackRuns == runs.filter { $0["fallback"] as? Bool == true }.count)
    #expect(r.models == Array(Set(runs.compactMap { $0["model"] as? String })).sorted())

    #expect((r.runs, r.focusFromNotebook, r.focusItems, r.wrongFactsShown, r.countMismatches) == (3, 13, 13, 0, 0))
    #expect(MeasuredResults.seconds(r.medianMs) == "5.4 s")
  }

  @Test func loadingFromTheRepositoryGivesTheSameAsTheBundle() throws {
    let s = MeasuredResults.Sources.self
    func data(_ source: MeasuredResults.Source) throws -> Data { try Data(contentsOf: root.appendingPathComponent(source.path)) }
    let fromRepo = try MeasuredResults.load(
      sentences: data(s.sentences), sentencesPhone: data(s.sentencesPhone), challenge: data(s.challenge),
      challengeOrders: data(s.challengeOrders), plan: data(s.plan),
      sentenceSet: Data(contentsOf: root.appendingPathComponent("eval/killtest/sentences.json"))
    )
    #expect(try MeasuredResults.bundled() == fromRepo)
  }

  @Test func aBrokenFileIsAnErrorNotAZero() {
    #expect(throws: MeasuredResults.LoadError.self) {
      try MeasuredResults.load(sentences: Data("{}".utf8), sentencesPhone: Data(), challenge: Data(), challengeOrders: Data(), plan: Data(), sentenceSet: Data())
    }
  }

  @Test func plainFormats() {
    #expect(MeasuredResults.seconds(908) == "0.9 s")
    #expect(MeasuredResults.seconds(32147.5) == "32.1 s")
    #expect(MeasuredResults.day("2026-11-21") == "Nov 21, 2026")
    #expect(MeasuredResults.share("19/20") == 19)
  }
}

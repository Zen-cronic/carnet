#if DEBUG
  import SwiftUI

  /// The pre-registered challenge test (eval/prereg/var-challenge-2026-11-20.md), started from the command
  /// line with `-runChallengeTest`. Reads `Documents/challenge-cases.json` (a copy of
  /// eval/challenge/cases.json), sends each case through the same `CallReviewer` the Challenge button uses,
  /// one at a time, and writes `Documents/challenge-<time>.json` for `npm run eval:score-challenge`.
  enum ChallengeRun {
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains("-runChallengeTest") }

    static var casesURL: URL { URL.documentsDirectory.appending(path: "challenge-cases.json") }

    struct CaseFile: Decodable {
      struct Case: Decodable {
        struct Call: Decodable {
          let wrong: String
          let right: String
          let facts: [RefereeFact]
          let explanation: String
        }

        let id: String
        let kind: String
        let sentence: String
        let corrected: String
        let call: Call

        var reviewCall: ReviewCall {
          ReviewCall(
            sentence: sentence, corrected: corrected, wrong: call.wrong, right: call.right,
            reasons: call.facts.map { CheckPresentation.claim(kind: $0.kind, word: $0.word, value: $0.value, tense: $0.tense ?? "") },
            explanation: call.explanation
          )
        }

        /// The call as the on-device check would have answered, for the check screen (`-challengeFixture`).
        var answer: CheckResult {
          CheckResult(corrected: corrected, mistakes: [
            Mistake(span: call.wrong, type: "other", facts: call.facts.map(\.grammarFact), correction: call.right, explanation: call.explanation),
          ])
        }
      }

      let cases: [Case]
    }

    static func loadCases() throws -> [CaseFile.Case] {
      try JSONDecoder().decode(CaseFile.self, from: Data(contentsOf: casesURL)).cases
    }
  }

  struct ChallengeReport: Encodable {
    struct ShownFact: Encodable {
      let kind: String
      let word: String
      let value: String
      let tense: String?
      let person: Int?
      let status: String
      let text: String
    }

    struct Result: Encodable {
      let id: String
      let kind: String
      let outcome: String
      let reason: String?
      let shownRight: String?
      let shownFacts: [ShownFact]
      let shownExplanation: String?
      let hiddenExplanation: String?
      let model: String?
      let modelVersion: String?
      let attempts: [ModelAttempt]
      let milliseconds: Int?
      let raw: RefereeAnswer?
      let records: [FactCheckRecord]
      let error: String?
      let prompt: String
    }

    let project: String?
    let startedAt: Date
    let ladder: [String]
    var results: [Result] = []
  }

  @MainActor
  @Observable
  final class ChallengeRunner {
    private(set) var lines: [String] = []
    private(set) var finished = false

    func run() async {
      UIApplication.shared.isIdleTimerDisabled = true
      var report = ChallengeReport(project: FirebaseSetup.currentProjectID, startedAt: Date(), ladder: [CallReviewer.ladder.primary] + CallReviewer.ladder.fallbacks)
      say("Project \(report.project ?? "none")")
      let cases: [ChallengeRun.CaseFile.Case]
      do {
        cases = try ChallengeRun.loadCases()
      } catch {
        say("CHALLENGE_ERROR cannot read \(ChallengeRun.casesURL.lastPathComponent): \(error)")
        finished = true
        return
      }
      let reviewer = CallReviewer()
      for c in cases {
        let call = c.reviewCall
        do {
          let r = try await reviewer.review(call)
          let d = r.decision
          report.results.append(.init(
            id: c.id, kind: c.kind, outcome: d.outcome.rawValue, reason: Self.reason(d.reason),
            shownRight: d.outcome == .overturned ? d.settled : call.right,
            shownFacts: d.facts.map { Self.shown($0) },
            shownExplanation: d.showsExplanation ? d.explanation : nil,
            hiddenExplanation: d.showsExplanation ? nil : d.explanation,
            model: r.model, modelVersion: r.modelVersion, attempts: r.attempts, milliseconds: r.milliseconds,
            raw: r.answer, records: d.records, error: nil, prompt: CallReviewer.prompt(call)
          ))
          say("CHALLENGE_CASE \(c.id) \(d.outcome.rawValue) \(d.settled) \(r.model) \(r.milliseconds)ms")
        } catch {
          let attempts = (error as? LadderError)?.attempts ?? []
          let failure = (error as? LadderError)?.failure ?? CloudFailure.classify(error)
          report.results.append(.init(
            id: c.id, kind: c.kind, outcome: failure == .offline ? "queued" : "failed", reason: nil,
            shownRight: nil, shownFacts: [], shownExplanation: nil, hiddenExplanation: nil,
            model: nil, modelVersion: nil, attempts: attempts, milliseconds: nil, raw: nil, records: [],
            error: (error as? LadderError)?.underlying ?? String(describing: error), prompt: CallReviewer.prompt(call)
          ))
          say("CHALLENGE_CASE \(c.id) failed \(failure.label)")
        }
      }
      let stamp = ISO8601DateFormatter().string(from: report.startedAt).replacingOccurrences(of: ":", with: "-")
      let url = URL.documentsDirectory.appending(path: "challenge-\(stamp).json")
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
      encoder.dateEncodingStrategy = .iso8601
      do {
        try encoder.encode(report).write(to: url)
        say("CHALLENGE_DONE \(url.lastPathComponent)")
      } catch {
        say("CHALLENGE_ERROR write failed: \(error)")
      }
      finished = true
    }

    private func say(_ line: String) {
      print(line)
      lines.append(line)
    }

    static func reason(_ r: ReviewDecision.Reason) -> String? {
      switch r {
      case .none: nil
      case .refereeUnsure: "referee_unsure"
      case let .dictionaryDisagreed(claim): "dictionary_disagreed: \(claim)"
      case .sameAsCall: "same_as_call"
      case let .unknownWord(w): "unknown_word: \(w)"
      case .noCheckedFact: "no_checked_fact"
      }
    }

    static func shown(_ s: ReviewDecision.ShownFact) -> ChallengeReport.ShownFact {
      let status: String = switch s.line.status {
      case .checked: "checked"
      case .corrected: "corrected"
      case .removed: "removed"
      case .unchecked: "unchecked"
      case .fromDictionary: "from_dictionary"
      }
      return .init(kind: s.fact.kind, word: s.fact.word, value: s.fact.value, tense: s.fact.tense.isEmpty ? nil : s.fact.tense, person: s.fact.person == 0 ? nil : s.fact.person, status: status, text: s.line.text)
    }
  }

  struct ChallengeRunView: View {
    @State private var runner = ChallengeRunner()

    var body: some View {
      NavigationStack {
        List(runner.lines, id: \.self) { Text($0).font(.footnote.monospaced()) }
          .navigationTitle(runner.finished ? "Challenge test done" : "Challenge test")
      }
      .task { await runner.run() }
    }
  }
#endif

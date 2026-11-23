import Foundation

/// The pre-registered test results, read from the score files in `eval/results/` that ship inside the
/// app (no network). Every number on the record's "measured" section comes from these files; the
/// screen adds only plain words around them.
struct MeasuredResults: Equatable, Sendable {
  /// A committed score file: its folder under the repository and its name in the app bundle.
  struct Source: Equatable, Sendable {
    let folder: String
    let file: String

    /// The folder starts with the date the test ran (US Eastern), "2026-11-21".
    var date: String { String(folder.split(separator: "/").last?.prefix(10) ?? "") }
    var path: String { folder + "/" + file }
  }

  enum Sources {
    /// The 20-sentence accuracy test on the current build (Simulator).
    static let sentences = Source(folder: "eval/results/2026-11-21-review-fixes-2", file: "killtest-2026-11-21T17-20-11Z.json.score.json")
    /// The same test on an iPhone 17 Pro (run A of the past-mistakes test, no tools).
    static let sentencesPhone = Source(folder: "eval/results/2026-11-18-past-mistakes", file: "iphone-past_mistakes.score.json")
    /// The first Challenge test: 10 pre-registered calls, the newest model first.
    static let challenge = Source(folder: "eval/results/2026-11-20-var-challenge", file: "challenge.score.json")
    /// The same 10 calls in three model orders; the app uses the one adopted.
    static let challengeOrders = Source(folder: "eval/results/2026-11-21-var-latency", file: "latency.score.json")
    /// The weekly-plan check.
    static let plan = Source(folder: "eval/results/2026-11-20-weekly-plan", file: "plancheck.score.json")

    static let all = [sentences, sentencesPhone, challenge, challengeOrders, plan]
  }

  struct SentenceTest: Equatable, Sendable {
    var date: String
    var sentences: Int
    var planted: Int
    /// Planted errors by kind, from the bundled test set (gender 11, conjugation 7, auxiliary 4, agreement 3).
    var plantedByKind: [String: Int]
    var correctSentences: Int
    var caught: Int
    /// Wrong grammar facts on the screen after the dictionary check.
    var wrongFactsShown: Int
    /// Wrong grammar facts Apple's on-device model stated on its own, before the check.
    var wrongFactsModelAlone: Int
    /// Correct sentences the screen marked wrong.
    var falseAlarmsShown: Int
    var medianMs: Double
    var answeredOnDevice: Int
    /// Sentences the model gave no usable answer for (counted as missed).
    var noAnswer: Int
    /// Sentences answered in the cloud: every sentence that was neither answered on the device nor failed.
    var cloudCalls: Int { max(0, sentences - answeredOnDevice - noAnswer) }

    var phoneDate: String
    var phoneCaught: Int
    var phoneWrongFactsShown: Int
    var phoneWrongFactsModelAlone: Int
    var phoneMedianMs: Double
  }

  struct ChallengeTest: Equatable, Sendable {
    var date: String
    /// Of the 10 pre-registered calls, the ones the phone got wrong and right.
    var wrongCalls: Int
    var rightCalls: Int
    var overturned: Int
    var upheld: Int
    var wrongFacts: Int

    var fasterDate: String
    /// The model order the app uses ("C": the fast model first, the newest only as a second opinion).
    var adoptedOrder: String
    var fasterOverturned: Int
    var fasterUpheld: Int
    var fasterWrongFacts: Int
    var fasterMedianMs: Double
  }

  struct PlanTest: Equatable, Sendable {
    var date: String
    var runs: Int
    var notebookMistakes: Int
    var focusItems: Int
    /// Focus items that are a rule and word in the notebook (after code checked the plan).
    var focusFromNotebook: Int
    var wrongFactsShown: Int
    var countMismatches: Int
    var medianMs: Double
    /// Runs the fallback model wrote, and its name.
    var fallbackRuns: Int
    var models: [String]
  }

  var sentences: SentenceTest
  var challenge: ChallengeTest
  var plan: PlanTest

  enum LoadError: Error, Equatable {
    case missing(String)
    case unreadable(String)
  }

  /// The results bundled with the app.
  static func bundled(_ bundle: Bundle = .main) throws -> MeasuredResults {
    func data(_ source: Source) throws -> Data {
      guard let url = bundle.url(forResource: source.file, withExtension: nil) else { throw LoadError.missing(source.file) }
      return try Data(contentsOf: url)
    }
    func set(_ name: String) throws -> Data {
      guard let url = bundle.url(forResource: name, withExtension: "json") else { throw LoadError.missing(name + ".json") }
      return try Data(contentsOf: url)
    }
    return try load(
      sentences: data(Sources.sentences), sentencesPhone: data(Sources.sentencesPhone),
      challenge: data(Sources.challenge), challengeOrders: data(Sources.challengeOrders),
      plan: data(Sources.plan), sentenceSet: set("sentences")
    )
  }

  /// Built from the files' contents, so tests can pass the committed files read from the repository.
  static func load(sentences: Data, sentencesPhone: Data, challenge: Data, challengeOrders: Data, plan: Data, sentenceSet: Data) throws -> MeasuredResults {
    let d = JSONDecoder()
    func decode<T: Decodable>(_ type: T.Type, _ data: Data, _ name: String) throws -> T {
      do { return try d.decode(type, from: data) } catch { throw LoadError.unreadable(name) }
    }
    let k = try decode(KillScore.self, sentences, Sources.sentences.file)
    let phone = try decode(KillScore.self, sentencesPhone, Sources.sentencesPhone.file)
    let set = try decode(SentenceSet.self, sentenceSet, "sentences.json")
    let c = try decode(ChallengeScore.self, challenge, Sources.challenge.file)
    let orders = try decode(OrdersScore.self, challengeOrders, Sources.challengeOrders.file)
    let p = try decode(PlanScore.self, plan, Sources.plan.file)

    guard let shown = k.shown?.toolsOff else { throw LoadError.unreadable(Sources.sentences.file) }
    guard let phoneChecked = phone.checked?.toolsOff else { throw LoadError.unreadable(Sources.sentencesPhone.file) }
    guard let adopted = orders.orders.first(where: { $0.order == orders.decision.adopted }) else { throw LoadError.unreadable(Sources.challengeOrders.file) }

    var byKind: [String: Int] = [:]
    for s in set.sentences { for e in s.errors { byKind[e.type, default: 0] += 1 } }

    let sentenceTest = SentenceTest(
      date: Sources.sentences.date,
      sentences: shown.sentences,
      planted: shown.plantedErrors,
      plantedByKind: byKind,
      correctSentences: set.sentences.filter { $0.errors.isEmpty }.count,
      caught: shown.caught,
      wrongFactsShown: shown.wrongFacts,
      wrongFactsModelAlone: k.toolsOff.wrongFacts,
      falseAlarmsShown: shown.falseAlarmsOnCleanSentences,
      medianMs: shown.medianLatencyMs,
      answeredOnDevice: Self.share(shown.onDeviceShare),
      noAnswer: shown.failedCalls,
      phoneDate: Sources.sentencesPhone.date,
      phoneCaught: phoneChecked.caught,
      phoneWrongFactsShown: phoneChecked.wrongFacts,
      phoneWrongFactsModelAlone: phone.toolsOff.wrongFacts,
      phoneMedianMs: phoneChecked.medianLatencyMs
    )
    let challengeTest = ChallengeTest(
      date: Sources.challenge.date,
      wrongCalls: c.cases.filter { $0.kind == "wrong_call" }.count,
      rightCalls: c.cases.filter { $0.kind == "right_call" }.count,
      overturned: c.overturned, upheld: c.upheld, wrongFacts: c.wrongFacts,
      fasterDate: Sources.challengeOrders.date,
      adoptedOrder: adopted.order,
      fasterOverturned: adopted.overturned, fasterUpheld: adopted.upheld, fasterWrongFacts: adopted.wrongFacts,
      fasterMedianMs: adopted.medianMs
    )
    let done = p.runs.filter { !$0.failed }
    let planTest = PlanTest(
      date: Sources.plan.date,
      runs: done.count,
      notebookMistakes: p.mistakes,
      focusItems: done.reduce(0) { $0 + $1.items },
      focusFromNotebook: done.reduce(0) { $0 + max(0, $1.items - $1.foreignRules.count) },
      wrongFactsShown: done.reduce(0) { $0 + $1.wrongFacts.count },
      countMismatches: done.reduce(0) { $0 + $1.countMismatches.count },
      medianMs: p.medianMs,
      fallbackRuns: done.filter(\.fallback).count,
      models: Array(Set(done.map(\.model))).sorted()
    )
    return MeasuredResults(sentences: sentenceTest, challenge: challengeTest, plan: planTest)
  }

  /// "19/20" → 19.
  static func share(_ text: String) -> Int { Int(text.split(separator: "/").first ?? "") ?? 0 }

  /// 3456 → "3.5 s".
  static func seconds(_ ms: Double) -> String {
    let s = (ms / 100).rounded() / 10
    return String(format: "%.1f s", s)
  }

  /// "2026-11-21" → "Nov 21, 2026".
  static func day(_ iso: String) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "America/Toronto")
    f.dateFormat = "yyyy-MM-dd"
    guard let date = f.date(from: iso) else { return iso }
    f.dateFormat = "MMM d, yyyy"
    return f.string(from: date)
  }

  // The parts of each score file the record reads.

  private struct KillScore: Decodable {
    struct Run: Decodable {
      var sentences: Int
      var plantedErrors: Int
      var caught: Int
      var wrongFacts: Int
      var falseAlarmsOnCleanSentences: Int
      var medianLatencyMs: Double
      var onDeviceShare: String
      var failedCalls: Int
    }

    struct View: Decodable { var toolsOff: Run }
    var toolsOff: Run
    var shown: View?
    var checked: View?
  }

  private struct SentenceSet: Decodable {
    struct Sentence: Decodable {
      struct Error: Decodable { var type: String }
      var errors: [Error]
    }

    var sentences: [Sentence]
  }

  private struct ChallengeScore: Decodable {
    struct Case: Decodable { var kind: String }
    var cases: [Case]
    var overturned: Int
    var upheld: Int
    var wrongFacts: Int
  }

  private struct OrdersScore: Decodable {
    struct Order: Decodable {
      var order: String
      var overturned: Int
      var upheld: Int
      var wrongFacts: Int
      var medianMs: Double
    }

    struct Decision: Decodable { var adopted: String }
    var orders: [Order]
    var decision: Decision
  }

  private struct PlanScore: Decodable {
    struct Run: Decodable {
      var model: String
      var fallback: Bool
      var items: Int
      var foreignRules: [AnyJSON]
      var wrongFacts: [AnyJSON]
      var countMismatches: [AnyJSON]
      var failed: Bool
    }

    var mistakes: Int
    var runs: [Run]
    var medianMs: Double
  }

  /// Any JSON value: only the number of items in a list is read.
  private struct AnyJSON: Decodable {
    init(from decoder: any Decoder) throws {}
  }
}

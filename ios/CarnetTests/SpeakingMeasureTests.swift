import Foundation
import Testing
@testable import Carnet

/// The code measurers on the Speak tab: question forms, tu or vous, pace and pauses.
/// None of these sentences or their content words come from the kill-test sentences.
@Suite("Speaking measures")
struct SpeakingMeasureTests {
  private func form(_ s: String) -> QuestionForm? { QuestionMeasurer.form(of: s) }

  static let sentences = [
    "Est-ce que la piscine reste ouverte le lundi ?",
    "Qu'est-ce qu'il faut savoir pour l'entrevue ?",
    "Est ce que vous louez des raquettes.",
    "Acceptez-vous les paiements par téléphone ?",
    "Louez-vous des raquettes ?",
    "Avez vous des casiers",
    "Combien coûte la carte ?",
    "Où se trouve l'arrêt le plus proche ?",
    "Pourquoi le train part-il en retard ?",
    "A-t-il des places ?",
    "Peux-tu m'envoyer le lien ?",
    "Va-t-il pleuvoir ce soir ?",
    "Vous louez des raquettes ?",
    "Tu viens à la réunion jeudi ?",
    "Le cours commence quel jour ?",
    "Vous avez des casiers",
    "Asseyez-vous.",
    "J'ai un rendez-vous jeudi.",
    "Est-ce que vous avez ton horaire ?",
    "Bonjour. Avez-vous des casiers ? Merci",
    "Quelle cuisine vous préférez ?",
    "Quelle date tu préfères ?",
    "Quel guide vous recommandez ?",
    "Facturez-vous les serviettes ?",
    "Quelle est la date limite ?",
  ]

  @Test func estCeQueWithOrWithoutHyphenOrQuestionMark() {
    #expect(form(Self.sentences[0]) == .estCeQue)
    #expect(form(Self.sentences[1]) == .estCeQue)
    // Speech models sometimes end a spoken question with a full stop; est-ce que still makes it one.
    #expect(form(Self.sentences[2]) == .estCeQue)
  }

  @Test func inversionWithAPronounOrANounAfterTheQuestionWord() {
    #expect(form(Self.sentences[3]) == .inversion)
    // The dictionary confirms "louez" is the vous form of louer.
    #expect(form(Self.sentences[4]) == .inversion)
    // "facturer" isn't in the dictionary; the hyphen still marks the inversion.
    #expect(form(Self.sentences[23]) == .inversion)
    // After "quel", a form of être is the verb, with the noun subject after it.
    #expect(form(Self.sentences[24]) == .inversion)
    // Without a hyphen, the dictionary confirms "avez" is the vous form.
    #expect(form(Self.sentences[5]) == .inversion)
    #expect(form(Self.sentences[6]) == .inversion)
    #expect(form(Self.sentences[7]) == .inversion)
    #expect(form(Self.sentences[8]) == .inversion)
    #expect(form(Self.sentences[9]) == .inversion)
    #expect(form(Self.sentences[10]) == .inversion)
    #expect(form(Self.sentences[11]) == .inversion)
  }

  @Test func intonationNeedsTheQuestionMark() {
    #expect(form(Self.sentences[12]) == .intonation)
    #expect(form(Self.sentences[13]) == .intonation)
    #expect(form(Self.sentences[14]) == .intonation)
    // After "quel" comes its noun, even when a verb has that spelling (cuisiner, dater, guider); the
    // subject and verb after it are in statement order.
    #expect(form(Self.sentences[20]) == .intonation)
    #expect(form(Self.sentences[21]) == .intonation)
    #expect(form(Self.sentences[22]) == .intonation)
    // The same words with no question mark: a rising tone can't be seen in text, so it isn't counted.
    #expect(form(Self.sentences[15]) == nil)
  }

  @Test func ordersAndStatementsAreNotQuestions() {
    #expect(form(Self.sentences[16]) == nil)
    #expect(form(Self.sentences[17]) == nil)
  }

  @Test func registerFindsTuVousAndBoth() {
    #expect(QuestionMeasurer.register(of: Self.sentences[3]) == .vous)
    #expect(QuestionMeasurer.register(of: Self.sentences[10]) == .tu)
    #expect(QuestionMeasurer.register(of: Self.sentences[13]) == .tu)
    // The "t" of "va-t-il" is not "tu", and "rendez-vous" is not "vous".
    #expect(QuestionMeasurer.register(of: Self.sentences[11]) == .neither)
    #expect(QuestionMeasurer.register(of: Self.sentences[17]) == .neither)
    #expect(QuestionMeasurer.register(of: Self.sentences[18]) == .mixed)
  }

  @Test func reportCountsQuestionsAndFlagsTheWrongRegister() {
    let text = Self.sentences[19] + "\n" + Self.sentences[13] + " " + Self.sentences[0]
    let r = QuestionMeasurer.measure(text)
    #expect(r.questions.map(\.form) == [.inversion, .intonation, .estCeQue])
    #expect(r.statements == ["Bonjour.", "Merci"])
    #expect(r.count(.vous) == 1)
    #expect(r.count(.tu) == 1)
    // With the gym's front desk (vous), the tu question is the one flagged.
    #expect(r.offRegister(expected: .vous).map(\.text) == [Self.sentences[13]])
    #expect(r.offRegister(expected: .tu).map(\.text) == ["Avez-vous des casiers ?"])
  }

  @Test func paceAndLongestPauseComeFromWordTimings() throws {
    let words = [
      HeardWord(text: "Bonjour,", start: 0.0, end: 0.4),
      HeardWord(text: "avez-vous", start: 0.5, end: 0.9),
      HeardWord(text: "des", start: 3.0, end: 3.2),
      HeardWord(text: "casiers", start: 3.2, end: 3.6),
      // French typography puts the question mark apart; it is not a word and adds no pause.
      HeardWord(text: "?", start: 3.6, end: 3.6),
    ]
    let pace = try #require(SpeakingPace(words))
    #expect(pace.words == 4)
    #expect(abs(pace.seconds - 3.6) < 0.001)
    #expect(pace.wordsPerMinute == 67)
    #expect(abs(pace.longestPause - 2.1) < 0.001)
    #expect(pace.pauseAfter == "avez-vous")
  }

  @Test func theTimeBetweenTwoRecordingsIsNeitherSpeakingNorAPause() throws {
    // The learner asks one question, stops the microphone, then records the next. Each recording starts
    // its own clock; the gap between them is not a pause they made.
    let first = [
      HeardWord(text: "Avez-vous", start: 0.2, end: 0.7),
      HeardWord(text: "des", start: 1.0, end: 1.2),
      HeardWord(text: "horaires", start: 1.3, end: 1.8),
    ]
    let second = [
      HeardWord(text: "Quel", start: 0.9, end: 1.2),
      HeardWord(text: "est", start: 1.3, end: 1.5),
      HeardWord(text: "salaire", start: 1.9, end: 2.4),
    ]
    let pace = try #require(SpeakingPace(recordings: [first, second]))
    #expect(pace.words == 6)
    #expect(abs(pace.seconds - 3.1) < 0.001)
    #expect(pace.wordsPerMinute == 116)
    #expect(abs(pace.longestPause - 0.4) < 0.001)
    #expect(pace.pauseAfter == "est")
    // One recording measures as before.
    #expect(SpeakingPace(recordings: [first]) == SpeakingPace(first))
  }

  @Test func theFinishLimitFiresEvenWhenTheWorkIgnoresCancellation() async {
    // A speech session's finish can wait on work that never ends and doesn't stop when cancelled.
    final class Flag: @unchecked Sendable { var stopped = false }
    let flag = Flag()
    let clock = ContinuousClock()
    let start = clock.now
    do {
      _ = try await withSpeechTimeout(0.2, onTimeout: { flag.stopped = true }) {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
          DispatchQueue.global().asyncAfter(deadline: .now() + 3) { c.resume() }
        }
        return 1
      }
      Issue.record("expected a timeout")
    } catch {
      if case .timedOut = error as? SpeechEngineError {} else { Issue.record("unexpected error \(error)") }
    }
    #expect(clock.now - start < .seconds(1.5))
    #expect(flag.stopped)
    // A session that answers in time returns its value.
    let value = try? await withSpeechTimeout(2) { 7 }
    #expect(value == 7)
  }

  @Test func noPaceWithoutTimings() {
    #expect(SpeakingPace([]) == nil)
    #expect(SpeakingPace([HeardWord(text: "Bonjour", start: 0, end: 0.4)]) == nil)
  }

  @Test func everyScenarioHasACardAndARegister() {
    #expect(SpeakScenario.all.count >= 3)
    #expect(Set(SpeakScenario.all.map(\.id)).count == SpeakScenario.all.count)
    #expect(SpeakScenario.all.contains { $0.register == .tu })
    #expect(SpeakScenario.all.allSatisfy { $0.register == .tu || $0.register == .vous })
  }

  @Test func testSentencesStayOutOfTheKillTest() throws {
    let url = try #require(Bundle.main.url(forResource: "sentences", withExtension: "json"))
    let killTest = Set(QuestionMeasurer.tokens(String(decoding: try Data(contentsOf: url), as: UTF8.self)))
    let content = Self.sentences.flatMap(QuestionMeasurer.tokens).filter { $0.count >= 5 }
    #expect(content.filter(killTest.contains).isEmpty)
  }
}

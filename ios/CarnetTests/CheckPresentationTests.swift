import Testing
@testable import Carnet

/// What the check screen shows for an answer. None of these words come from the eval sentences.
@Suite("Check screen")
struct CheckPresentationTests {
  let input = "Hier, j'ai entré dans la garage."
  let corrected = "Hier, je suis entré dans le garage."

  private func fact(_ kind: String, _ word: String, _ value: String) -> GrammarFact {
    GrammarFact(kind: kind, word: word, value: value, tense: "", person: 0)
  }

  private func present(_ mistakes: [Mistake], corrected: String? = nil) -> CheckPresentation {
    let answer = CheckResult(corrected: corrected ?? self.corrected, mistakes: mistakes)
    let (checked, report) = AnswerChecker.check(answer)
    return CheckPresentation(input: input, checked: checked, report: report)
  }

  private let auxiliary = Mistake(span: "j'ai entré", type: "auxiliary", facts: [], correction: "je suis entré", explanation: "Entrer takes être.")

  @Test func marksEachMistakeInTheLearnersOwnWords() {
    let p = present([
      auxiliary,
      Mistake(span: "la garage", type: "gender", facts: [], correction: "le garage", explanation: "Garage is a masculine noun."),
    ])
    #expect(p.cards.map(\.wrong) == ["j'ai entré", "la garage"])
    #expect(p.cards.allSatisfy { $0.source == .model })
    // The sentence marks only the words that changed; the cards quote the listed mistakes.
    #expect(p.runs == [
      .text("Hier, "),
      .change(wrong: "j'ai", right: "je suis"),
      .text(" entré dans "),
      .change(wrong: "la", right: "le"),
      .text(" garage."),
    ])
  }

  @Test func quotesTheChangeWhenTheListedCorrectionIsNotInTheSentence() {
    // The model listed "entré → rentré" but wrote "je suis entré": the card shows what changed.
    let p = present([Mistake(span: "j'ai entré", type: "auxiliary", facts: [fact("auxiliary", "entrer", "avoir")], correction: "rentré", explanation: "Wrong.")], corrected: "Hier, je suis entré dans la garage.")
    #expect(p.cards.count == 1)
    #expect(p.cards.first?.wrong == "j'ai")
    #expect(p.cards.first?.right == "je suis")
    #expect(p.cards.first?.facts == [.init(text: "entrer takes être in the passé composé", status: .corrected(modelSaid: "avoir"))])
  }

  @Test func mergesMistakesThatDescribeTheSameChange() {
    let p = present([
      Mistake(span: "j'ai entré", type: "auxiliary", facts: [], correction: "je suis entré", explanation: "Entrer takes être."),
      Mistake(span: "j'ai", type: "auxiliary", facts: [fact("auxiliary", "entrer", "être")], correction: "je suis", explanation: ""),
    ], corrected: "Hier, je suis entré dans la garage.")
    #expect(p.cards.count == 1)
    #expect(p.cards.first?.wrong == "j'ai")
    #expect(p.cards.first?.explanation == "Entrer takes être.")
    #expect(p.cards.first?.facts.count == 1)
  }

  @Test func hidesAFormFactThatRepeatsTheWrongWord() {
    let answer = CheckResult(corrected: "Elle est entrée.", mistakes: [
      Mistake(span: "entré", type: "agreement", facts: [GrammarFact(kind: "agreement", word: "entrer", value: "entré", tense: "", person: 0)], correction: "entrée", explanation: ""),
    ])
    let (checked, report) = AnswerChecker.check(answer)
    let p = CheckPresentation(input: "Elle est entré.", checked: checked, report: report)
    #expect(p.cards.count == 1)
    #expect(p.cards.first?.facts.isEmpty == true)
  }

  @Test func leavesOutAListedMistakeTheCorrectedSentenceDidNotMake() {
    // The model listed "dans → vers" but its corrected sentence keeps "dans".
    let p = present([auxiliary, Mistake(span: "dans", type: "other", facts: [], correction: "vers", explanation: "")], corrected: "Hier, je suis entré dans la garage.")
    #expect(p.cards.map(\.wrong) == ["j'ai entré"])
    #expect(!p.runs.contains(.change(wrong: "dans", right: "vers")))
  }

  @Test func verdictIgnoresACorrectionOnAMistakeThatWasLeftOut() {
    // The corrected fact sits on a listed mistake the corrected sentence never made.
    let p = present([
      auxiliary,
      Mistake(span: "dans", type: "gender", facts: [fact("gender", "garage", "féminin")], correction: "vers", explanation: ""),
    ], corrected: "Hier, je suis entré dans la garage.")
    #expect(p.chip != .correctedByDictionary)
  }

  @Test func hidesACorrectionTheLearnerAlreadyWrote() {
    let p = present([Mistake(span: "entré", type: "other", facts: [], correction: "ai entré", explanation: "")], corrected: input)
    #expect(p.cards.isEmpty)
  }

  @Test func addsACardForAChangeNoMistakeExplains() {
    // The model fixed "la garage" in the corrected sentence but listed only the auxiliary.
    let p = present([auxiliary])
    let diff = p.cards.filter { $0.source == .diff }
    #expect(diff.count == 1)
    #expect(diff.first?.wrong == "la")
    #expect(diff.first?.right == "le")
    #expect(diff.first?.facts == [.init(text: "garage is masculine", status: .fromDictionary)])
    #expect(p.runs.contains(.change(wrong: "la", right: "le")))
  }

  @Test func explainsAnUnlistedAuxiliaryChangeFromTheDictionary() {
    let p = present([Mistake(span: "la garage", type: "gender", facts: [], correction: "le garage", explanation: "")])
    let diff = p.cards.first { $0.source == .diff }
    #expect(diff?.wrong == "j'ai")
    #expect(diff?.right == "je suis")
    #expect(diff?.facts.first?.text == "entrer takes être in the passé composé")
  }

  @Test func marksAChangeTheDictionaryCannotExplainAsFixedWithoutExplanation() {
    let p = present([], corrected: "Hier, j'ai entré dans la grande garage.")
    let card = p.cards.first
    #expect(card?.source == .diff)
    #expect(card?.wrong == "")
    #expect(card?.right == "grande")
    #expect(card?.facts.isEmpty == true)
    #expect(card?.explanation == nil)
  }

  @Test func hidesCorrectionsThatRepeatTheOriginal() {
    let p = present([Mistake(span: "dans", type: "other", facts: [], correction: "dans", explanation: "")], corrected: input)
    #expect(p.cards.isEmpty)
    #expect(p.isClean)
    #expect(p.runs == [.text(input)])
  }

  @Test func showsOnlyFactsTheDictionaryConfirmedOrCorrected() {
    let p = present([
      Mistake(span: "la garage", type: "gender", facts: [fact("gender", "garage", "féminin"), fact("gender", "zzzz", "masculin")], correction: "le garage", explanation: ""),
      auxiliary,
    ])
    let gender = p.cards.first { $0.wrong == "la garage" }
    // The unknown word is not shown; the wrong gender is shown with the dictionary's value and what the model said.
    #expect(gender?.facts == [.init(text: "garage is masculine", status: .corrected(modelSaid: "feminine"))])
    #expect(p.chip == .correctedByDictionary)
  }

  @Test func confirmedFactsAreMarkedChecked() {
    let p = present([Mistake(span: "j'ai entré", type: "auxiliary", facts: [fact("auxiliary", "entrer", "être")], correction: "je suis entré", explanation: "")])
    #expect(p.cards.first?.facts == [.init(text: "entrer takes être in the passé composé", status: .checked)])
    #expect(p.chip == .checked)
  }

  @Test func keepsASpaceAfterAReplacedElision() {
    let answer = CheckResult(corrected: "Il voit une arbre.", mistakes: [])
    let (checked, report) = AnswerChecker.check(answer)
    let p = CheckPresentation(input: "Il voit l'arbre.", checked: checked, report: report)
    #expect(p.runs == [.text("Il voit "), .change(wrong: "l'", right: "une "), .text("arbre.")])
  }

  @Test func aLigatureSpelledOutIsNotAChange() {
    let answer = CheckResult(corrected: "Ma soeur chante.", mistakes: [Mistake(span: "sœur", type: "other", facts: [], correction: "soeur", explanation: "")])
    let (checked, report) = AnswerChecker.check(answer)
    let p = CheckPresentation(input: "Ma sœur chante.", checked: checked, report: report)
    #expect(p.isClean)
  }

  @Test func addsTheDictionaryFactToAListedMistakeWithoutOne() {
    let p = present([Mistake(span: "j'ai", type: "auxiliary", facts: [], correction: "je suis", explanation: "Use the other auxiliary.")], corrected: "Hier, je suis entré dans la garage.")
    #expect(p.cards.first?.facts == [.init(text: "entrer takes être in the passé composé", status: .fromDictionary)])
  }

  @Test func tokenizerKeepsElisionsApart() {
    #expect(Tokenizer.tokens("J’ai vu l'arbre.").map(\.key) == ["j'", "ai", "vu", "l'", "arbre"])
    #expect(WordDiff.hunks(["a", "b", "c"], ["a", "x", "y", "c"]) == [WordDiff.Hunk(old: 1 ..< 2, new: 1 ..< 3)])
  }
}

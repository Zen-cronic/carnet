import Foundation
import Testing
@testable import Carnet

/// What the "Why?" sheet shows for one change. None of these words come from the eval sentences.
@Suite("Why sheet")
struct WhyPresentationTests {
  private func fact(_ kind: String, _ word: String, _ value: String, tense: String = "", person: Int = 0) -> GrammarFact {
    GrammarFact(kind: kind, word: word, value: value, tense: tense, person: person)
  }

  /// The real path minus the model: the dictionary check, then the sheet's view of it.
  private func present(sentence: String, corrected: String? = nil, wrong: String, right: String, facts: [GrammarFact], explanation: String = "") -> WhyPresentation {
    let (checked, report) = WhyExplainer.check(ChangeExplanation(facts: facts, explanation: explanation), sentence: sentence, corrected: corrected, wrong: wrong, right: right)
    return WhyPresentation(sentence: sentence, corrected: corrected, wrong: wrong, right: right, checked: checked, report: report)
  }

  @Test func showsAConfirmedFactAboutTheNounAfterTheArticle() {
    // The card changes only the article; the noun it agrees with comes right after it.
    let p = present(sentence: "Je coupe la fromage.", corrected: "Je coupe le fromage.", wrong: "la", right: "le", facts: [fact("gender", "fromage", "masculin")], explanation: "Fromage is masculine, so it takes le.")
    #expect(p.facts == [.init(text: "fromage is masculine", status: .checked)])
    #expect(!p.overruled)
    #expect(p.hidden == 0)
    #expect(p.explanation == "Fromage is masculine, so it takes le.")
  }

  @Test func showsTheDictionaryValueWhenItCorrectsTheModel() {
    let p = present(sentence: "Je coupe la fromage.", wrong: "la fromage", right: "le fromage", facts: [fact("gender", "fromage", "féminin")])
    #expect(p.facts == [.init(text: "fromage is masculine", status: .corrected(modelSaid: "feminine"))])
    #expect(p.overruled)
    #expect(!p.showsExplanation)
  }

  @Test func saysTheLearnerWasRightWhenTheCorrectedFactGoesAgainstTheChange() {
    // "la salle → le salle" explained with "salle is masculine": the dictionary says feminine, so the
    // change itself is wrong, as the check screen says.
    let p = present(sentence: "Je range la salle.", corrected: "Je range le salle.", wrong: "la", right: "le", facts: [fact("gender", "salle", "masculin")])
    #expect(p.upholdsLearner == .init(text: "salle is feminine", status: .corrected(modelSaid: "masculine")))
    #expect(p.upholdsLine == "This change goes against the dictionary. Your words were right: salle is feminine. The model said masculine.")
    #expect(!p.showsExplanation)
    // A corrected fact that still backs the change is only an overruled fact.
    let fix = present(sentence: "Je coupe la fromage.", wrong: "la fromage", right: "le fromage", facts: [fact("gender", "fromage", "féminin")])
    #expect(fix.overruled)
    #expect(fix.upholdsLearner == nil)
  }

  @Test func correctsAnAuxiliaryForTheParticipleAfterTheChange() {
    let p = present(sentence: "Hier, j'ai entré dans le garage.", corrected: "Hier, je suis entré dans le garage.", wrong: "j'ai", right: "je suis", facts: [fact("auxiliary", "entrer", "avoir")])
    #expect(p.facts == [.init(text: "entrer takes être in the passé composé", status: .corrected(modelSaid: "avoir"))])
    #expect(p.overruled)
    #expect(!p.showsExplanation)
  }

  @Test func hidesACorrectedFactAboutAnotherWord() {
    // The dictionary corrects "lune", but this card is about the cheese, so the correction is not shown here.
    let p = present(sentence: "Sous la lune, je coupe la fromage.", wrong: "la fromage", right: "le fromage", facts: [
      fact("gender", "fromage", "masculin"),
      fact("gender", "lune", "masculin"),
    ])
    #expect(p.facts == [.init(text: "fromage is masculine", status: .checked)])
    #expect(!p.overruled)
    #expect(p.hidden == 1)
  }

  @Test func hidesFactsTheDictionaryCannotCheck() {
    let p = present(sentence: "Je coupe la fromage.", wrong: "la fromage", right: "le fromage", facts: [
      fact("gender", "fromage", "masculin"),
      fact("gender", "brouzoufle", "féminin"),
      fact("form", "fromage", "coupe"),
    ])
    #expect(p.facts.map(\.text) == ["fromage is masculine"])
    #expect(p.facts.allSatisfy { $0.status == .checked })
    #expect(p.hidden == 2)
  }

  @Test func keepsAnExplanationWithNothingCheckedOutOfTheAnswer() {
    // Nothing the dictionary can rule on: the model's words are not presented as the reason.
    let p = present(sentence: "Je coupe la fromage.", wrong: "la", right: "le", facts: [fact("gender", "brouzoufle", "féminin")], explanation: "Because the cheese is soft.")
    #expect(p.facts.isEmpty)
    #expect(!p.showsExplanation)
    #expect(p.explanation == "Because the cheese is soft.")
    let checked = present(sentence: "Je coupe la fromage.", wrong: "la", right: "le", facts: [fact("gender", "fromage", "masculin")], explanation: "Fromage is masculine.")
    #expect(checked.showsExplanation)
  }

  @Test func countsARemovedFactAsHidden() {
    // An être participle that agrees with nobody: the dictionary disagrees with no single answer.
    let p = present(sentence: "Elles sont parti tôt.", wrong: "parti", right: "parties", facts: [fact("agreement", "partir", "partirent")])
    #expect(p.facts.isEmpty)
    #expect(p.hidden == 1)
  }

  @Test func showsAnExplanationClaimTheDictionaryCorrected() {
    let p = present(sentence: "Je gare la garage.", wrong: "la garage", right: "le garage", facts: [], explanation: "Garage is feminine, so use le.")
    #expect(p.facts == [.init(text: "garage is masculine", status: .corrected(modelSaid: "feminine"))])
    #expect(p.overruled)
    #expect(!p.showsExplanation)
    // The explanation itself carries the dictionary's word after the check.
    #expect(p.explanation == "Garage is masculine, so use le.")
  }

  @Test func showsAnExplanationClaimTheDictionaryConfirmed() {
    // The structured fact is one the dictionary can't rule on; the sentence in the explanation is.
    let p = present(sentence: "Je coupe la fromage.", corrected: "Je coupe le fromage.", wrong: "la", right: "le", facts: [fact("agreement", "fromage", "le")], explanation: "The noun 'fromage' is masculine, so use le.")
    #expect(p.facts == [.init(text: "fromage is masculine", status: .checked)])
    #expect(!p.overruled)
  }

  @Test func rulesOnAClaimAboutTheNounAfterTheArticle() {
    let p = present(sentence: "Je coupe la fromage.", corrected: "Je coupe le fromage.", wrong: "la", right: "le", facts: [], explanation: "Le fromage is feminine, so use la.")
    #expect(p.facts == [.init(text: "fromage is masculine", status: .corrected(modelSaid: "feminine"))])
    #expect(p.overruled)
    #expect(!p.showsExplanation)
  }

  @Test func correctsAnAuxiliaryTheExplanationSaysTheVerbRequires() {
    let p = present(sentence: "Le client a entré dans le garage.", corrected: "Le client est entré dans le garage.", wrong: "a", right: "est", facts: [], explanation: "The verb 'entrer' is in the passé composé, which requires the auxiliary 'avoir'.")
    #expect(p.facts == [.init(text: "entrer takes être in the passé composé", status: .corrected(modelSaid: "avoir"))])
    #expect(p.overruled)
    #expect(!p.showsExplanation)
    #expect(p.explanation == "The verb 'entrer' is in the passé composé, which requires the auxiliary 'être'.")
  }

  @Test func showsTheSameFactOnce() {
    let p = present(sentence: "Je gare la garage.", wrong: "la garage", right: "le garage", facts: [fact("gender", "garage", "féminin")], explanation: "Garage is feminine.")
    #expect(p.facts == [.init(text: "garage is masculine", status: .corrected(modelSaid: "feminine"))])
  }

  @Test func doesNotCorrectAnArticleNamedAsTheWord() {
    // "la" is also a noun (the musical note, masculine); a claim about the article must not become a correction.
    let p = present(sentence: "Je coupe la fromage.", wrong: "la", right: "le", facts: [fact("gender", "la", "féminin")])
    #expect(p.facts.isEmpty)
    #expect(!p.overruled)
  }

  @Test func hidesAFormThatRepeatsTheLearnersWrongWord() {
    let p = present(sentence: "La lune est monté.", wrong: "monté", right: "montée", facts: [fact("agreement", "monter", "monté")])
    #expect(p.facts.isEmpty)
    #expect(p.hidden == 1)
  }

  @Test func hidesAFormFixForATenseTheModelMislabelled() {
    // The model files the change's own participle as a present form; the dictionary's present form is not this change.
    let p = present(sentence: "Les garçons ont entré dans le garage.", corrected: "Les garçons sont entrés dans le garage.", wrong: "ont entré", right: "sont entrés", facts: [fact("form", "entrer", "entrés", tense: "present", person: 6)])
    #expect(p.facts.isEmpty)
    #expect(!p.overruled)
  }

  @Test func showsAFormFixThatTheChangeWrites() {
    let p = present(sentence: "Il faut que vous finissez ce gâteau.", corrected: "Il faut que vous finissiez ce gâteau.", wrong: "finissez", right: "finissiez", facts: [fact("form", "finir", "finissez", tense: "subjonctif", person: 5)])
    #expect(p.facts == [.init(text: "finir: finissiez (subjonctif)", status: .corrected(modelSaid: "finissez"))])
    #expect(p.overruled)
    #expect(!p.showsExplanation)
  }

  @Test func asksAboutTheOneChangeInTheSentence() {
    #expect(WhyExplainer.prompt(sentence: "Je coupe la fromage.", wrong: "la", right: "le") == "Sentence: Je coupe la fromage.\nChange: « la » → « le »")
    #expect(WhyExplainer.prompt(sentence: "Je coupe la fromage.", corrected: "Je coupe le fromage.", wrong: "la", right: "le")
      == "Sentence: Je coupe la fromage.\nCorrected sentence: Je coupe le fromage.\nChange: « la » → « le »")
    #expect(WhyExplainer.prompt(sentence: "Je coupe fromage.", wrong: "", right: "le").hasSuffix("Change: add « le »"))
    #expect(WhyExplainer.prompt(sentence: "Je le coupe le fromage.", wrong: "le", right: "").hasSuffix("Change: remove « le »"))
  }

  /// "Why?" in the app is the plain on-device model, with no tool calls: the dictionary rules on what it
  /// states afterwards. Only a Debug launch flag hands it the dictionary tools, for comparisons.
  @Test func theAppExplainsWithoutTools() throws {
    #expect(WhyExplainer().useTools == false)
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Carnet")
    let sheet = try String(contentsOf: app.appendingPathComponent("Views/WhySheet.swift"), encoding: .utf8)
    let lines = sheet.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    let turnsOn = try #require(lines.firstIndex { $0.contains("explainer.useTools = true") })
    // The only place that turns the tools on sits inside `#if DEBUG`.
    #expect(lines.filter { $0.contains("useTools = true") }.count == 1)
    let opened = try #require(lines[..<turnsOn].lastIndex { $0.contains("#if DEBUG") })
    #expect(!lines[opened ..< turnsOn].contains { $0.contains("#endif") })
  }
}

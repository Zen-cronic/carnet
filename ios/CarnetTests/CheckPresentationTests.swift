import Foundation
import SwiftUI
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

  private func present(_ input: String, corrected: String, _ mistakes: [Mistake] = []) -> CheckPresentation {
    let (checked, report) = AnswerChecker.check(CheckResult(corrected: corrected, mistakes: mistakes))
    return CheckPresentation(input: input, checked: checked, report: report)
  }

  @Test func onlyTheNounTheArticleGoesWithBacksAnArticleSwap() {
    let lexicon = Lexicon.shared
    // "la salle de bain" → "le salle de bain" is a wrong fix: "bain is masculine" further on doesn't back it.
    #expect(DiffExplainer.explain(wrong: ["la"], right: ["le"], following: ["salle", "de", "bain"], lexicon: lexicon) == nil)
    #expect(DiffExplainer.explain(wrong: ["une"], right: ["un"], following: ["carte", "de", "crédit"], lexicon: lexicon) == nil)
    // A noun of either gender settles nothing, so a later noun doesn't speak for it either.
    #expect(DiffExplainer.explain(wrong: ["le"], right: ["la"], following: ["livre", "de", "cuisine"], lexicon: lexicon) == nil)
    // The noun right after still decides, also past an adjective of either gender.
    #expect(DiffExplainer.explain(wrong: ["la"], right: ["le"], following: ["bus", "de", "nuit"], lexicon: lexicon) == "bus is masculine")
    #expect(DiffExplainer.explain(wrong: ["un"], right: ["une"], following: ["jeune", "fille", "du"], lexicon: lexicon) == "fille is feminine")

    let p = present("Je range la salle de bain.", corrected: "Je range le salle de bain.")
    #expect(p.cards.map(\.right) == ["le"])
    #expect(p.cards.first?.facts == [])
    #expect(p.chip == .unchecked)
  }

  @Test func aWordMostlyUsedAsAnAdjectiveNeverBacksAnArticleSwap() {
    let lexicon = Lexicon.shared
    // Lexique lists "autre" as a masculine noun, but "une autre fois" is about "fois".
    #expect(lexicon.isModifier("autre"))
    #expect(lexicon.isModifier("seules"))
    #expect(!lexicon.isModifier("salle"))
    #expect(DiffExplainer.explain(wrong: ["une"], right: ["un"], following: ["autre", "fois"], lexicon: lexicon) == nil)
    #expect(DiffExplainer.explain(wrong: ["un"], right: ["une"], following: ["autre", "chose"], lexicon: lexicon) == "chose is feminine")
    #expect(DiffExplainer.explain(wrong: ["la"], right: ["le"], following: ["seule", "chose", "qui"], lexicon: lexicon) == nil)
    #expect(DiffExplainer.firstNoun(in: ["propre", "chambre"], lexicon: lexicon)?.lemma == "chambre")
    // With no noun after it ("j'en veux une autre"), nothing settles the article.
    #expect(DiffExplainer.firstNoun(in: ["autre"], lexicon: lexicon) == nil)
    // Its noun entry is not a gender fact the dictionary stands behind.
    #expect(FactVerifier.gender(word: "autre", value: "masculin", lexicon: lexicon) == .unverifiable)

    // The model's own fact can't back the wrong fix either, on the card or in the notebook.
    let p = present("Je reviens une autre fois.", corrected: "Je reviens un autre fois.", [
      Mistake(span: "une autre", type: "gender", facts: [fact("gender", "autre", "masculin")], correction: "un autre", explanation: ""),
    ])
    #expect(p.cards.count == 1)
    #expect(p.cards.first?.facts == [])
    let (rule, lemma) = LedgerMapping.classify(wrong: "une", right: "un", facts: [], corrected: p.corrected)
    #expect(rule != .gender)
    #expect(lemma != "autre")
  }

  @Test func aChangeWhoseFactTheDictionaryCorrectsKeepsTheLearnersWords() throws {
    // The model wrote "le salle", saying salle is masculine; the dictionary says feminine.
    let p = present("Je range la salle.", corrected: "Je range le salle.", [
      Mistake(span: "la salle", type: "gender", facts: [fact("gender", "salle", "masculin")], correction: "le salle", explanation: "Salle is masculine."),
    ])
    #expect(p.corrected == "Je range la salle.")
    #expect(p.cards.isEmpty)
    let item = try #require(p.upheld.first)
    #expect(p.upheld.count == 1)
    #expect(item.words == "la salle")
    #expect(item.rejected == "le salle")
    #expect(item.fact == .init(text: "salle is feminine", status: .corrected(modelSaid: "masculine")))
    #expect(item.sentence == "Your words were right: salle is feminine. The model said masculine.")
    // The learner's words are highlighted, not struck; no correction was applied there.
    #expect(p.runs == [.text("Je range "), .kept("la salle"), .text(".")])
    #expect(p.chip == .checked)
    // Not the learner's mistake: nothing goes in the notebook, and the export counts no fix.
    #expect(LedgerMapping.drafts(for: p, sentence: "Je range la salle.").isEmpty)
    let shown = ExportOutput(p)
    #expect(shown.errors.isEmpty)
    #expect(shown.upheld?.map(\.span) == ["la salle"])
  }

  @Test func aTurnedDownChangeLeavesTheRealFixBesideIt() {
    // The auxiliary fix stands; the article change, backed only by a wrong claim in the explanation, goes.
    let p = present("Hier, j'ai entré dans la salle.", corrected: "Hier, je suis entré dans le salle.", [
      Mistake(span: "j'ai entré", type: "auxiliary", facts: [fact("auxiliary", "entrer", "être")], correction: "je suis entré", explanation: ""),
      Mistake(span: "la salle", type: "gender", facts: [], correction: "le salle", explanation: "Salle is masculine, so it takes le."),
    ])
    #expect(p.corrected == "Hier, je suis entré dans la salle.")
    #expect(p.cards.map(\.right) == ["je suis entré"])
    #expect(p.upheld.map(\.fact.text) == ["salle is feminine"])
    // The verdict follows the fix shown, which the dictionary confirmed.
    #expect(p.chip == .checked)
    #expect(LedgerMapping.drafts(for: p, sentence: "Hier, j'ai entré dans la salle.").map(\.draft.rule) == [.auxiliary])
  }

  @Test func aTurnedDownAuxiliarySwapKeepsTheLearnersAuxiliary() {
    let p = present("Le colis est arrivé hier.", corrected: "Le colis a arrivé hier.", [
      Mistake(span: "est arrivé", type: "auxiliary", facts: [fact("auxiliary", "arriver", "avoir")], correction: "a arrivé", explanation: ""),
    ])
    #expect(p.corrected == "Le colis est arrivé hier.")
    #expect(p.cards.isEmpty)
    #expect(p.upheld.first?.words == "est arrivé")
    #expect(p.upheld.first?.sentence == "Your words were right: arriver takes être in the passé composé. The model said avoir.")
  }

  @Test func aCorrectedFactIsNotATrustMomentWhenTheLearnerWasWrongToo() {
    // "un salle" → "le salle": both articles are masculine, so the learner's words don't fit either.
    let wrong = present("Je range un salle.", corrected: "Je range le salle.", [
      Mistake(span: "un salle", type: "gender", facts: [fact("gender", "salle", "masculin")], correction: "le salle", explanation: ""),
    ])
    #expect(wrong.upheld.isEmpty)
    #expect(wrong.corrected == "Je range le salle.")
    // A corrected fact that backs the change is an ordinary dictionary correction on the card.
    let fix = present("Je coupe la fromage.", corrected: "Je coupe le fromage.", [
      Mistake(span: "la fromage", type: "gender", facts: [fact("gender", "fromage", "féminin")], correction: "le fromage", explanation: ""),
    ])
    #expect(fix.upheld.isEmpty)
    #expect(fix.cards.first?.facts == [.init(text: "fromage is masculine", status: .corrected(modelSaid: "feminine"))])
    #expect(fix.chip == .correctedByDictionary)
  }

  @Test func leavesOutAnAccentChangeToAWordTheDictionaryDoesNotKnow() {
    let input = "Il ouvre la fenêtre."
    let p = present(input, corrected: "Il ouvre la fenétre.", [Mistake(span: "fenêtre", type: "other", facts: [], correction: "fenétre", explanation: "")])
    #expect(p.isClean)
    #expect(p.cards.isEmpty)
    #expect(p.corrected == input)
    #expect(p.runs == [.text(input)])
  }

  @Test func leavesOutAMisspeltSmallWord() {
    let input = "Il mange chez sa tante."
    let p = present(input, corrected: "Il mange chéz sa tante.")
    #expect(p.isClean)
    #expect(p.corrected == input)
  }

  @Test func leavesOutAnUnexplainedSwapForAnotherWord() {
    let input = "J'aime regarder les oiseaux."
    let p = present(input, corrected: "J'aime observer les oiseaux.")
    #expect(p.isClean)
    #expect(p.corrected == input)
    #expect(p.runs == [.text(input)])
  }

  @Test func leavesOutAnUnexplainedAccentChangeThatMakesAnotherWord() {
    // "sûr" is a word, but not the learner's word: the accent changed the meaning and nobody said why.
    let input = "Il pose la pomme sur la table."
    let p = present(input, corrected: "Il pose la pomme sûr la table.", [Mistake(span: "sur", type: "other", facts: [], correction: "sûr", explanation: "")])
    #expect(p.isClean)
    #expect(p.corrected == input)
  }

  @Test func leavesOutASwapEvenWhenTheModelGaveAReason() {
    // The model's reason is its own unchecked words; the dictionary has no grammar fact behind the swap.
    let input = "J'aime regarder les oiseaux."
    let p = present(input, corrected: "J'aime observer les oiseaux.", [
      Mistake(span: "regarder", type: "other", facts: [], correction: "observer", explanation: "Observer means to watch closely."),
    ])
    #expect(p.isClean)
    #expect(p.corrected == input)
  }

  @Test func keepsTheRealFixAndDropsTheNonWordBesideIt() {
    let p = present("Elle pose une pomme sur le table, près de la fenêtre.", corrected: "Elle pose une pomme sur la table, près de la fenétre.", [
      Mistake(span: "le table", type: "gender", facts: [fact("gender", "table", "féminin")], correction: "la table", explanation: "Table is feminine."),
      Mistake(span: "fenêtre", type: "other", facts: [], correction: "fenétre", explanation: "Spelling."),
    ])
    #expect(p.cards.count == 1)
    #expect(p.cards.first?.wrong == "le table")
    #expect(p.cards.first?.right == "la table")
    #expect(p.corrected == "Elle pose une pomme sur la table, près de la fenêtre.")
    #expect(p.runs == [.text("Elle pose une pomme sur "), .change(wrong: "le", right: "la"), .text(" table, près de la fenêtre.")])
  }

  @Test func keepsTheArticleFixInTheSameStretchAsANonWord() {
    // One changed stretch, "le fenêtre" → "la fenétre": the article fix stays, the spelling goes back.
    let p = present("Il ouvre le fenêtre.", corrected: "Il ouvre la fenétre.")
    #expect(p.cards.count == 1)
    #expect(p.cards.first?.wrong == "le")
    #expect(p.cards.first?.right == "la")
    #expect(p.cards.first?.facts == [.init(text: "fenêtre is feminine", status: .fromDictionary)])
    #expect(p.corrected == "Il ouvre la fenêtre.")
  }

  @Test func keepsAnAccentFixToAKnownWord() {
    let p = present("Il ferme la fenetre.", corrected: "Il ferme la fenêtre.")
    #expect(p.cards.map(\.wrong) == ["fenetre"])
    #expect(p.cards.map(\.right) == ["fenêtre"])
    #expect(p.corrected == "Il ferme la fenêtre.")
  }

  @Test func doesNotCallAnElisionSwapAGenderFix() {
    // "l'armoire" → "une armoire" is not about gender, so the dictionary has nothing to add.
    let p = present("Il ouvre l'armoire.", corrected: "Il ouvre une armoire.")
    #expect(p.cards.count == 1)
    #expect(p.cards.first?.facts.isEmpty == true)
  }

  @Test func putsBackAnElisionWithoutASpace() {
    let text = "Il ouvre une armoire."
    let range = text.range(of: "une")!
    #expect(CheckPresentation.replacing([(range, "l'")], in: text) == "Il ouvre l'armoire.")
  }

  // Agreement: a change away from a form that already agreed is left out.

  @Test func leavesOutAnAdjectiveMovedOutOfAgreementWithTheSubject() {
    let input = "La rivière est très glacée."
    let p = present(input, corrected: "La rivière est très glacé.", [
      Mistake(span: "glacée", type: "agreement", facts: [], correction: "glacé", explanation: "The adjective agrees with the subject."),
    ])
    #expect(p.isClean)
    #expect(p.corrected == input)
  }

  @Test func leavesOutAnAdjectiveMovedOutOfAgreementWithTheNounBeforeIt() {
    let input = "Elle commande une soupe chaude."
    let p = present(input, corrected: "Elle commande une soupe chaud.")
    #expect(p.isClean)
    #expect(p.corrected == input)
  }

  @Test func leavesOutAParticipleMovedOutOfAgreementWithAPronounSubject() {
    let input = "Elles sont fatiguées après le concert."
    let p = present(input, corrected: "Elles sont fatigués après le concert.")
    #expect(p.isClean)
  }

  @Test func keepsARealAgreementFix() {
    let p = present("La rivière n'est pas glacé.", corrected: "La rivière n'est pas glacée.")
    #expect(p.cards.map(\.right) == ["glacée"])
    let q = present("Ils sont fatigué.", corrected: "Ils sont fatigués.")
    #expect(q.cards.map(\.right) == ["fatigués"])
  }

  @Test func keepsAnAgreementChangeTheSentenceDoesNotSettle() {
    // Two nouns of different genders in the subject: the dictionary can't tell which one the adjective follows.
    let p = present("Le chat de ma voisine est noire.", corrected: "Le chat de ma voisine est noir.")
    #expect(p.cards.map(\.right) == ["noir"])
    // "je" has no gender.
    let q = present("Je suis fatiguée.", corrected: "Je suis fatigué.")
    #expect(q.cards.map(\.right) == ["fatigué"])
  }

  // Meaning: rewrites the dictionary can't explain as grammar are left out.

  @Test func leavesOutAPhraseReplacedByOtherWords() {
    let input = "Nous déjeunons à la cantine."
    let p = present(input, corrected: "Nous déjeunons chez nous.", [
      Mistake(span: "à la cantine", type: "other", facts: [], correction: "chez nous", explanation: "More natural."),
    ])
    #expect(p.isClean)
    #expect(p.corrected == input)
  }

  @Test func leavesOutDeletedWords() {
    let input = "Elle a quitté la boutique sans ses gants."
    let p = present(input, corrected: "Elle a quitté la boutique.")
    #expect(p.isClean)
    #expect(p.corrected == input)
  }

  @Test func keepsTheDeletionOfAWordTypedTwice() {
    let p = present("Il lit lit le journal.", corrected: "Il lit le journal.")
    #expect(p.cards.count == 1)
    #expect(p.corrected == "Il lit le journal.")
  }

  @Test func leavesOutAClippedWordWrittenOutInFull() {
    let input = "On va au ciné ce week-end."
    let p = present(input, corrected: "On va au cinéma ce week-end.", [
      Mistake(span: "ciné", type: "other", facts: [], correction: "cinéma", explanation: "Use the full word."),
    ])
    #expect(p.isClean)
    #expect(p.corrected == input)
  }

  @Test func keepsTheAuxiliaryFixBesideAWordSwapAndPutsTheWordBack() {
    let p = present("Le resto a devenu célèbre.", corrected: "Le restaurant est devenu célèbre.", [
      Mistake(span: "resto", type: "other", facts: [], correction: "restaurant", explanation: "Restaurant is the full word."),
    ])
    #expect(p.corrected == "Le resto est devenu célèbre.")
    #expect(p.cards.map(\.wrong) == ["a"])
    #expect(p.cards.map(\.right) == ["est"])
    #expect(p.cards.first?.facts == [.init(text: "devenir takes être in the passé composé", status: .fromDictionary)])
    #expect(p.runs == [.text("Le resto "), .change(wrong: "a", right: "est"), .text(" devenu célèbre.")])
  }

  @Test func dropsAFormChangeThatOnlyFitsADeletedPhrase() {
    // "saluer" → "salué" only makes sense once "ont filé sans" has gone.
    let input = "Les invités ont filé sans saluer l'hôte."
    let p = present(input, corrected: "Les invités ont salué l'hôte.", [
      Mistake(span: "saluer", type: "conjugation", facts: [], correction: "salué", explanation: "Past participle after avoir."),
    ])
    #expect(p.isClean)
    #expect(p.corrected == input)
  }

  @Test func leavesOutAPrepositionTurnedIntoAVerbWithNoVerbReading() {
    let input = "La boulangerie ouvre à sept heures."
    let p = present(input, corrected: "La boulangerie ouvre a sept heures.")
    #expect(p.isClean)
    #expect(p.corrected == input)
  }

  @Test func keepsTheAgreementFixBesideAPrepositionSwapThatWasLeftOut() {
    let p = present("Elle est descendu à la cave.", corrected: "Elle est descendue a la cave.")
    #expect(p.corrected == "Elle est descendue à la cave.")
    #expect(p.cards.map(\.right) == ["descendue"])
  }

  @Test func leavesOutASwapOfSubjectPronoun() {
    // "on" for "nous" is everyday French; the auxiliary change only follows the swap.
    let input = "On est allés au concert."
    let p = present(input, corrected: "Nous sommes allés au concert.")
    #expect(p.isClean)
    #expect(p.corrected == input)
  }

  @Test func keepsTheParticipleAgreementAfterAPossessiveAndAVerb() {
    // "est" next to "amie" is the verb, not a noun the participle could agree with.
    let p = present("Mon amie a devenu célèbre.", corrected: "Mon amie est devenue célèbre.")
    #expect(p.corrected == "Mon amie est devenue célèbre.")
  }

  @Test func keepsGrammarWordSwapsAndNonWordFixes() {
    #expect(present("Il à fini.", corrected: "Il a fini.").cards.map(\.right) == ["a"])
    #expect(present("La vendeuse à fermé la caisse.", corrected: "La vendeuse a fermé la caisse.").cards.map(\.right) == ["a"])
    #expect(present("Ils son descendus.", corrected: "Ils sont descendus.").cards.map(\.right) == ["sont"])
    #expect(present("Ils ont lisé le journal.", corrected: "Ils ont lu le journal.").cards.map(\.right) == ["lu"])
  }

  @Test func rewriteGuardRules() {
    let lexicon = Lexicon.shared
    #expect(RewriteGuard.isClipped("ciné", "cinéma", lexicon: lexicon))
    #expect(!RewriteGuard.isClipped("la", "laquelle", lexicon: lexicon))
    #expect(RewriteGuard.isRespelling("lisé", "lise"))
    #expect(!RewriteGuard.isRespelling("ado", "adolescent"))
    let a = Tokenizer.tokens("La vitrine est très sale")
    #expect(RewriteGuard.head(of: 4, tokens: a, text: "La vitrine est très sale", lexicon: lexicon) == .init(gender: "f", plural: false))
    let b = Tokenizer.tokens("Les gâteaux semblent bons")
    #expect(RewriteGuard.head(of: 3, tokens: b, text: "Les gâteaux semblent bons", lexicon: lexicon) == .init(gender: "m", plural: true))
    // A reflexive leaves it unsettled.
    let c = Tokenizer.tokens("Elle s'est levée tôt")
    #expect(RewriteGuard.head(of: 3, tokens: c, text: "Elle s'est levée tôt", lexicon: lexicon) == nil)
  }

  @Test func turningDownAWrongArticleKeepsTheRightAuxiliaryFixInTheSameMistake() {
    // One listed mistake makes two changes: a right "je suis" and a wrong "le salle".
    let input = "Hier, j'ai entré dans la salle."
    let answer = CheckResult(corrected: "Hier, je suis entré dans le salle.", mistakes: [
      Mistake(span: "j'ai entré dans la salle", type: "auxiliary", facts: [fact("auxiliary", "entrer", "être"), fact("gender", "salle", "masculin")], correction: "je suis entré dans le salle", explanation: ""),
    ])
    let (checked, report) = AnswerChecker.check(answer)
    let p = CheckPresentation(input: input, checked: checked, report: report)
    #expect(p.corrected == "Hier, je suis entré dans la salle.")
    #expect(p.upheld.map(\.words) == ["la salle"])
    #expect(p.upheld.map(\.rejected) == ["le salle"])
    #expect(p.cards.map(\.wrong) == ["j'ai"])
    #expect(p.cards.map(\.right) == ["je suis"])
    #expect(p.cards.first?.facts.map(\.text) == ["entrer takes être in the passé composé"])
  }

  @Test func theSourceLineNamesTheCloudModel() {
    // An iPhone without Apple Intelligence checks in the cloud; the line names the model, as the README says.
    let p = present([Mistake(span: "la garage", type: "gender", facts: [fact("gender", "garage", "masculin")], correction: "le garage", explanation: "")], corrected: "Hier, j'ai entré dans le garage.")
    #expect(!p.cards.isEmpty)
    func answer(_ version: String) -> CheckedAnswer {
      let result = CheckResult(corrected: "Hier, j'ai entré dans le garage.", mistakes: [Mistake(span: "la garage", type: "gender", facts: [fact("gender", "garage", "masculin")], correction: "le garage", explanation: "")])
      let (checked, report) = AnswerChecker.check(result)
      let outcome = SentenceChecker.Outcome(result: result, checked: checked, report: report, modelVersion: version, toolCalls: [], latency: .seconds(1), retried: false)
      return CheckedAnswer(input: input, outcome: outcome, cloudModel: "gemini-3.5-flash-lite")
    }
    #expect(SourceLine.text(for: answer("gemini-3.5-flash-lite-001")) == "Fixed in the cloud by gemini-3.5-flash-lite, checked against a French dictionary")
    #expect(SourceLine.text(for: answer(SentenceChecker.onDeviceModelVersion)) == "Fixed on this iPhone by Apple Foundation Models, checked against a French dictionary")
  }

  @Test func aModifierNounNeverHandsTheArticleToTheVerbAfterIt() {
    // "vidéo" and "voisine" are on the modifier list; "est" (east) and "sort" (fate) are masculine nouns
    // in the dictionary too. A wrong "la → le" must not be backed by "est is masculine".
    let input = "La vidéo est drôle."
    let (checked, report) = AnswerChecker.check(CheckResult(corrected: "Le vidéo est drôle.", mistakes: []))
    let p = CheckPresentation(input: input, checked: checked, report: report)
    #expect(p.cards.count == 1)
    #expect(p.cards.first?.facts.isEmpty == true)
    #expect(DiffExplainer.explain(wrong: ["ma"], right: ["mon"], following: ["voisine", "sort", "ce"], lexicon: .shared) == nil)
    #expect(DiffExplainer.explain(wrong: ["la"], right: ["le"], following: ["vidéo", "est", "drôle"], lexicon: .shared) == nil)
    // The notebook files it by its words, not as the gender of "est".
    let draft = LedgerMapping.draft(card: p.cards[0], sentence: input, corrected: p.corrected)
    #expect(draft.rule == .other)
    // An adjective before the noun is still passed over: "une petite fille".
    #expect(DiffExplainer.explain(wrong: ["un"], right: ["une"], following: ["petite", "fille"], lexicon: .shared) == "fille is feminine")
  }

  @Test func tokenizerKeepsElisionsApart() {
    #expect(Tokenizer.tokens("J’ai vu l'arbre.").map(\.key) == ["j'", "ai", "vu", "l'", "arbre"])
    #expect(WordDiff.hunks(["a", "b", "c"], ["a", "x", "y", "c"]) == [WordDiff.Hunk(old: 1 ..< 2, new: 1 ..< 3)])
  }

  // Error copy names the real cause

  /// Stand-in for the SDK's error when Apple's model can't start (its Context initializer is internal).
  private enum OnDeviceError: Error {
    case assetsUnavailable(String)
    case decodingFailure(String)
  }

  /// On the cloud-first route Apple's model only runs after the cloud call failed. On an iPhone without
  /// Apple Intelligence its "unavailable" error is what comes back, but the cause is the cloud call.
  @Test func aFailedCloudCheckDoesNotBlameApplesModel() {
    let standIn = OnDeviceError.assetsUnavailable("The Foundation Models `SystemLanguageModel` is unavailable: appleIntelligenceNotEnabled")
    let cloud = CheckView.plainError(standIn, route: .cloudFirst)
    #expect(!cloud.contains("Apple"), "\(cloud)")
    #expect(cloud.contains("cloud check didn't go through"))
    #expect(cloud.contains("internet connection"))
    // On the on-device route the same error is about Apple's model.
    #expect(CheckView.plainError(standIn, route: .onDeviceOnly) == "Apple's on-device model is not ready on this iPhone yet.")
  }

  @Test func cloudErrorsSayWhatWentWrongInTheCloud() {
    // A busy Gemini server answers 503 UNAVAILABLE: busy, not "Apple's model is not ready".
    let busy = CheckView.plainError(backendError(503, "The model is overloaded."), route: .cloudFirst)
    #expect(busy == "The cloud model was busy. Try again in a minute.")
    #expect(CheckView.plainError(URLError(.notConnectedToInternet), route: .cloudFirst) == "The cloud check needs an internet connection.")
    // The wait for the anonymous sign-in had no signal.
    #expect(CheckView.plainError(CloudSignInError.offline, route: .cloudFirst) == "The cloud check needs an internet connection.")
    #expect(CheckView.plainError(backendError(429, "Quota exceeded."), route: .cloudFirst) == "The cloud model couldn't take the check right now. Try again later.")
    for e: any Error in [backendError(503), URLError(.notConnectedToInternet), CloudSignInError.timedOut, backendError(403)] {
      #expect(!CheckView.plainError(e, route: .cloudFirst).contains("Apple"))
    }
  }

  @Test func onDeviceErrorsKeepTheirOwnWords() {
    #expect(CheckView.plainError(OnDeviceError.decodingFailure("partial"), route: .onDeviceOnly).hasPrefix("The model's answer came back incomplete"))
    // Apple's model standing in on the cloud-first route still speaks for its own answer.
    #expect(CheckView.plainError(OnDeviceError.decodingFailure("partial"), route: .cloudFirst).hasPrefix("The model's answer came back incomplete"))
    #expect(CheckView.plainError(URLError(.notConnectedToInternet), route: .onDeviceOnly) == "Something went wrong during the check. Try again.")
  }

  // The "Ready offline" chip

  /// Apple Intelligence turned off in Settings while Carnet is open: on return the chip reads again,
  /// and polling starts again until the model is back.
  @Test func theOfflineChipLooksAgainOnReturningToTheApp() {
    let off = "unavailable (appleIntelligenceNotEnabled)"
    #expect(OfflineReadyChip.availability(after: .active, current: "available") { off } == off)
    #expect(OfflineReadyChip.availability(after: .background, current: "available") { off } == "available")
    #expect(OfflineReadyChip.availability(after: .inactive, current: "available") { off } == "available")
    #expect(OfflineReadyChip.polls(off))
    #expect(!OfflineReadyChip.polls("available"))
  }

  // Gabarito follows Dynamic Type

  @Test func gabaritoIsScaledForTheViewsTextSize() {
    let large = Theme.displayPointSize(23, relativeTo: .title2, typeSize: .large)
    let xxxl = Theme.displayPointSize(23, relativeTo: .title2, typeSize: .xxxLarge)
    let ax5 = Theme.displayPointSize(23, relativeTo: .title2, typeSize: .accessibility5)
    #expect(abs(large - 23) < 0.5)
    #expect(xxxl > large)
    #expect(ax5 > xxxl)
  }

  /// A Gabarito font made in a view's body is fixed once made, so a text-size change made while the screen
  /// is open never reached it. Every view sets it with `.displayFont`, which reads the Dynamic Type size,
  /// and code that builds an AttributedString passes the size itself.
  @Test func everyGabaritoFontReadsTheTextSize() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Carnet")
    let walker = try #require(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
    var files = 0
    for case let url as URL in walker where url.pathExtension == "swift" && url.lastPathComponent != "Theme.swift" {
      files += 1
      let text = try String(contentsOf: url, encoding: .utf8)
      for (n, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() where line.contains("Theme.display(") {
        #expect(line.contains("typeSize: typeSize"), "\(url.lastPathComponent):\(n + 1) makes a Gabarito font that won't follow the text size")
      }
    }
    #expect(files > 20)
  }
}


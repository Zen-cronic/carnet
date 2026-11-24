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
    let p = present([], corrected: "Hier, j'ai entré à la garage.")
    let card = p.cards.first
    #expect(card?.source == .diff)
    #expect(card?.wrong == "dans")
    #expect(card?.right == "à")
    #expect(card?.facts.isEmpty == true)
    #expect(card?.explanation == nil)
    // An added word that carries meaning is no fix at all: the learner's sentence stays.
    #expect(present([], corrected: "Hier, j'ai entré dans la grande garage.").isClean)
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

  // False alarms seen on the iPhone (2026-11-22): changes the dictionary can't stand behind.

  @Test func leavesOutAnAccentDroppedFromAParticipleAfterAnAuxiliary() {
    // "tombe" and "marche" are words, but after "est" and "avons" the learner's participle was right.
    for (input, corrected) in [
      ("Il est tombé dans la rue.", "Il est tombe dans la rue."),
      ("Nous avons marché au parc.", "Nous avons marche au parc."),
      ("Ils sont passés au marché.", "Ils sont passes au marché."),
      ("Je ne suis pas monté au grenier.", "Je ne suis pas monte au grenier."),
    ] {
      let p = present(input, corrected: corrected)
      #expect(p.isClean, "\(input)")
      #expect(p.corrected == input)
    }
  }

  @Test func keepsARealAccentFixAfterAnAuxiliary() {
    // The learner's word is no participle, so the accent is the fix.
    #expect(present("Il a mange une pomme.", corrected: "Il a mangé une pomme.").cards.map(\.right) == ["mangé"])
    #expect(present("Le train est arrive tard.", corrected: "Le train est arrivé tard.").cards.map(\.right) == ["arrivé"])
    // Without avoir or être before it, the rule says nothing.
    let lexicon = Lexicon.shared
    let a = Tokenizer.tokens("Le vélo passé au garage"), b = Tokenizer.tokens("Le vélo passe au garage")
    #expect(!RewriteGuard.dropsParticipleAccent(.init(old: 2 ..< 3, new: 2 ..< 3), inputTokens: a, correctedTokens: b, lexicon: lexicon))
  }

  @Test func leavesOutANegationTakenOut() {
    for (input, corrected) in [
      ("Ma montre ne marche plus.", "Ma montre marche toujours."),
      ("Elle n'aime pas le froid.", "Elle aime le froid."),
      ("Je ne trouve pas mes clés.", "Je ne trouve plus mes clés."),
      ("Il ne boit jamais de café.", "Il boit souvent du café."),
    ] {
      let p = present(input, corrected: corrected)
      #expect(p.isClean, "\(input)")
      #expect(p.corrected == input)
    }
  }

  @Test func leavesOutAnAdverbSwappedForItsOpposite() {
    for (input, corrected) in [
      ("Nous partons tôt le matin.", "Nous partons tard le matin."),
      ("Il arrive toujours à l'heure.", "Il arrive jamais à l'heure."),
      ("Elle mange beaucoup de légumes.", "Elle mange peu de légumes."),
    ] {
      let p = present(input, corrected: corrected)
      #expect(p.isClean, "\(input)")
    }
  }

  @Test func keepsANegationFix() {
    // Adding the missing "ne" is written French, not a change of meaning.
    #expect(present("Je sais pas.", corrected: "Je ne sais pas.").cards.count == 1)
    #expect(present("Il mange pas de viande.", corrected: "Il ne mange pas de viande.").corrected == "Il ne mange pas de viande.")
  }

  @Test func leavesOutAPossessivePutForAnArticle() {
    let input = "Elle prend un café avec une collègue."
    let p = present(input, corrected: "Elle prend un café avec sa collègue.")
    #expect(p.isClean)
    #expect(p.corrected == input)
    #expect(present("Il a lu le journal.", corrected: "Il a lu son journal.").isClean)
  }

  @Test func keepsAGenderFixWrittenWithAPossessive() {
    let p = present("J'ai perdu un clé.", corrected: "J'ai perdu ma clé.")
    #expect(p.cards.map(\.right) == ["ma"])
    #expect(p.cards.first?.facts == [.init(text: "clé is feminine", status: .fromDictionary)])
  }

  @Test func leavesOutEnForTheStandardAWithAVehicleYouRide() {
    for (input, corrected) in [
      ("Il va au bureau à pied.", "Il va au bureau en pied."),
      ("Elle rentre à moto.", "Elle rentre en moto."),
    ] {
      let p = present(input, corrected: corrected)
      #expect(p.isClean, "\(input)")
      #expect(p.corrected == input)
    }
  }

  @Test func keepsPrepositionFixesTowardTheStandardForm() {
    #expect(present("Je vais au parc en vélo.", corrected: "Je vais au parc à vélo.").cards.map(\.right) == ["à"])
    #expect(present("Il part à voiture.", corrected: "Il part en voiture.").cards.map(\.right) == ["en"])
  }

  /// The six cards the iPhone showed on correct sentences on 2026-11-22
  /// (`eval/results/2026-11-22-iphone/hunt.json`), rebuilt from the model's answers there.
  @Test func theIPhoneFalseAlarmsAreLeftOut() {
    func m(_ span: String, _ correction: String, _ facts: [(String, String, String)]) -> Mistake {
      Mistake(span: span, type: "other", facts: facts.map { fact($0.0, $0.1, $0.2) }, correction: correction, explanation: "")
    }
    let cases: [(String, String, [Mistake])] = [
      ("J'ai traversé la forêt à vélo.", "J'ai traversé la forêt en vélo.", [m("forést", "forést", [("gender", "forést", "feminin")]), m("en", "en", [("auxiliary", "en", "avoir")]), m("bé", "bé", [("form", "bé", "avoir")])]),
      ("La souris de mon ordinateur ne marche plus.", "La souris de mon ordinateur marche toujours.", [m("ordinateur", "ordinateur", [("gender", "ordinateur", "masculin"), ("agreement", "marche", "present")]), m("ne", "marche", [("auxiliary", "ne", "avoir")])]),
      ("Nous sommes arrivés à la gare à midi.", "Nous sommes arrives à la gare à midi.", [m("nous", "nous", [("agreement", "nous", "nous")]), m("à", "à", [("auxiliary", "à", "à")])]),
      ("Je suis rentré du travail à dix-neuf heures.", "Je suis rentre du travail a dix-neuf heures.", [
        m("Je suis rentre du travail a dix-neuf heures.", "Je suis rentré du travail a dix-neuf heures.", [("auxiliary", "suis", "être"), ("form", "rentre", "rentrer")]),
        m("du travail a dix-neuf heures.", "du travail a dix-neuf heures.", [("gender", "travail", "masculin"), ("agreement", "heures", "feminine")]),
      ]),
      ("Elle est partie au travail à vélo.", "Elle est partie au travail en vélo.", [m("partie", "est", [("auxiliary", "être", "est"), ("agreement", "partie", "partie")]), m("en", "en", [("form", "en", "en")]), m("au", "au", [("form", "au", "au")])]),
      ("Hier, j'ai dormi chez un ami après la fête.", "Hier, j'ai dormi chez mon ami après la fête.", [m("ami", "mon", [("gender", "ami", "masculin"), ("agreement", "ami", "masculin")]), m("après", "après", [("auxiliary", "après", "avoir")])]),
    ]
    for (input, corrected, mistakes) in cases {
      let p = present(input, corrected: corrected, mistakes)
      #expect(p.isClean, "\(input): \(p.cards.map { "\($0.wrong) -> \($0.right)" })")
      #expect(p.corrected == input)
      #expect(p.upheld.isEmpty)
    }
  }

  /// The kill-test answers from the iPhone (2026-11-22) give the same screen on today's rules: the guards
  /// above remove no planted-error fix and add no card. Raw model answers in, the export's shown view out.
  /// Two screens change, on purpose: tools off, s15's "regardé une" → "regarde un" was half wrong (the
  /// learner's participle after "avons" was right), so only "une" → "un" is shown now; and tools on,
  /// s18 (a correct sentence) no longer shows "je suis" → "j'étais": that turned a passé composé into a
  /// plus-que-parfait nothing in the sentence calls for, so it was a false alarm.
  @Test func theKillTestScreenIsUnchangedByTheGuards() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let url = root.appendingPathComponent("eval/results/2026-11-22-iphone/killtest-2026-11-22T16-46-57Z.json")
    let export = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    let sentences = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("eval/killtest/sentences.json"))) as? [String: Any])
    let texts = Dictionary(uniqueKeysWithValues: try #require(sentences["sentences"] as? [[String: Any]]).map { ($0["id"] as! String, $0["text"] as! String) })
    func mistakes(_ out: [String: Any]) -> [Mistake] {
      (out["errors"] as? [[String: Any]] ?? []).map { e in
        let facts = (e["facts"] as? [[String: Any]] ?? []).map {
          GrammarFact(kind: $0["kind"] as? String ?? "", word: $0["word"] as? String ?? "", value: $0["value"] as? String ?? "", tense: $0["tense"] as? String ?? "", person: $0["person"] as? Int ?? 0)
        }
        return Mistake(span: e["span"] as? String ?? "", type: e["type"] as? String ?? "", facts: facts, correction: e["correction"] as? String ?? "", explanation: e["explanation"] as? String ?? "")
      }
    }
    var compared = 0
    for run in try #require(export["runs"] as? [[String: Any]]) {
      for item in try #require(run["items"] as? [[String: Any]]) {
        guard let output = item["output"] as? [String: Any], let shown = item["shown"] as? [String: Any] else { continue }
        let id = item["id"] as! String
        let raw = CheckResult(corrected: output["corrected"] as? String ?? "", mistakes: mistakes(output))
        let (checked, report) = AnswerChecker.check(raw)
        let p = CheckPresentation(input: try #require(texts[id]), checked: checked, report: report)
        var corrected = shown["corrected"] as? String
        var cards = (shown["errors"] as? [[String: Any]] ?? []).map { "\($0["span"] ?? "") -> \($0["correction"] ?? "")" }
        if run["mode"] as? String == "tools_off", id == "s15" {
          #expect(cards == ["regardé une -> regarde un"])
          (corrected, cards) = ("Hier soir, nous avons regardé un film à la maison.", ["une -> un"])
        }
        if run["mode"] as? String == "tools_on", id == "s18" {
          #expect(cards == ["je suis -> j'étais"])
          (corrected, cards) = (texts[id], [])
        }
        #expect(p.corrected == corrected, "\(run["mode"] ?? "") \(id)")
        #expect(p.cards.map { "\($0.wrong) -> \($0.right)" } == cards, "\(run["mode"] ?? "") \(id)")
        compared += 1
      }
    }
    #expect(compared == 39)
  }

  /// The latest iPhone kill test (2026-11-23, the build with today's check rules, the run the README quotes:
  /// 19/25 caught, 0 wrong facts shown, 0 false alarms with tools off) gives the very same screen on the
  /// current rules, sentence by sentence, so the measured numbers still hold. One screen changes, tools
  /// on only: s18, a correct sentence, no longer shows the tense change "je suis" → "j'étais" (a false
  /// alarm), so tools on shows 1 false alarm instead of 2.
  @Test func theLatestIPhoneKillTestScreenIsUnchanged() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let url = root.appendingPathComponent("eval/results/2026-11-22-guards-cx1/iphone-killtest-2026-11-23T03-20-27Z.json")
    let export = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    let sentences = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("eval/killtest/sentences.json"))) as? [String: Any])
    let texts = Dictionary(uniqueKeysWithValues: try #require(sentences["sentences"] as? [[String: Any]]).map { ($0["id"] as! String, $0["text"] as! String) })
    var compared = 0
    for run in try #require(export["runs"] as? [[String: Any]]) {
      for item in try #require(run["items"] as? [[String: Any]]) {
        guard let output = item["output"] as? [String: Any], let shown = item["shown"] as? [String: Any] else { continue }
        let id = item["id"] as! String
        let raw = CheckResult(corrected: output["corrected"] as? String ?? "", mistakes: recordedMistakes(output))
        let (checked, report) = AnswerChecker.check(raw)
        let p = CheckPresentation(input: try #require(texts[id]), checked: checked, report: report)
        var cards = (shown["errors"] as? [[String: Any]] ?? []).map { "\($0["span"] ?? "") -> \($0["correction"] ?? "")" }
        var corrected = shown["corrected"] as? String
        if run["mode"] as? String == "tools_on", id == "s18" {
          #expect(cards == ["je suis -> j'étais"])
          (corrected, cards) = (texts[id], [])
        }
        #expect(p.corrected == corrected, "\(run["mode"] ?? "") \(id)")
        #expect(p.cards.map { "\($0.wrong) -> \($0.right)" } == cards, "\(run["mode"] ?? "") \(id)")
        compared += 1
      }
    }
    #expect(compared == 39)
  }

  /// The latest iPhone kill test with each "shown" view rebuilt on the current rules, written to the path
  /// in `CARNET_REPLAY_OUT` when it is set, so `eval/scripts/score.ts` can score the rules on the same
  /// recorded answers. No model calls.
  @Test func theLatestIPhoneKillTestCanBeScoredOnTheCurrentRules() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let url = root.appendingPathComponent("eval/results/2026-11-22-guards-cx1/iphone-killtest-2026-11-23T03-20-27Z.json")
    var export = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    let sentences = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent("eval/killtest/sentences.json"))) as? [String: Any])
    let texts = Dictionary(uniqueKeysWithValues: try #require(sentences["sentences"] as? [[String: Any]]).map { ($0["id"] as! String, $0["text"] as! String) })
    var runs: [[String: Any]] = []
    for var run in try #require(export["runs"] as? [[String: Any]]) {
      var items: [[String: Any]] = []
      for var item in try #require(run["items"] as? [[String: Any]]) {
        if let output = item["output"] as? [String: Any], item["shown"] != nil {
          let raw = CheckResult(corrected: output["corrected"] as? String ?? "", mistakes: recordedMistakes(output))
          let (checked, report) = AnswerChecker.check(raw)
          let p = CheckPresentation(input: try #require(texts[item["id"] as! String]), checked: checked, report: report)
          item["shown"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(ExportOutput(p)))
        }
        items.append(item)
      }
      run["items"] = items
      runs.append(run)
    }
    export["runs"] = runs
    #expect(runs.count == 2)
    if let out = ProcessInfo.processInfo.environment["CARNET_REPLAY_OUT"] {
      try JSONSerialization.data(withJSONObject: export, options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: out))
    }
  }

  private func recordedMistakes(_ out: [String: Any]) -> [Mistake] {
    (out["errors"] as? [[String: Any]] ?? []).map { e in
      let facts = (e["facts"] as? [[String: Any]] ?? []).map {
        GrammarFact(kind: $0["kind"] as? String ?? "", word: $0["word"] as? String ?? "", value: $0["value"] as? String ?? "", tense: $0["tense"] as? String ?? "", person: $0["person"] as? Int ?? 0)
      }
      return Mistake(span: e["span"] as? String ?? "", type: e["type"] as? String ?? "", facts: facts, correction: e["correction"] as? String ?? "", explanation: e["explanation"] as? String ?? "")
    }
  }

  /// A model answer as recorded (the JSON the model wrote), through the dictionary check and the screen.
  private func replay(_ input: String, _ raw: String) throws -> CheckPresentation {
    let json = try #require(try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any])
    let mistakes = (json["mistakes"] as? [[String: Any]] ?? json["errors"] as? [[String: Any]] ?? []).map { e in
      Mistake(
        span: e["span"] as? String ?? "", type: e["type"] as? String ?? "",
        facts: (e["facts"] as? [[String: Any]] ?? []).map {
          GrammarFact(kind: $0["kind"] as? String ?? "", word: $0["word"] as? String ?? "", value: $0["value"] as? String ?? "", tense: $0["tense"] as? String ?? "", person: $0["person"] as? Int ?? 0)
        },
        correction: e["correction"] as? String ?? "", explanation: e["explanation"] as? String ?? ""
      )
    }
    let (checked, report) = AnswerChecker.check(CheckResult(corrected: json["corrected"] as? String ?? "", mistakes: mistakes))
    return CheckPresentation(input: input, checked: checked, report: report)
  }

  /// A browser's built-in model on 2026-11-22: it deleted the "le" of "sur le mur" and listed the change
  /// as "le → la" because "photo is feminine". The fact is true but about another noun; "mur" is masculine.
  @Test func aGenderFactBacksOnlyTheArticleOfItsOwnNoun() throws {
    let input = "La photo de classe est sur le mur."
    let p = try replay(input, #"{"corrected":"La photo de classe est sur mur.", "mistakes":[ {"span": "le", "type": "gender", "facts": [{"kind": "gender", "word": "photo", "value": "féminin", "tense": "", "person": 0}], "correction": "la", "explanation": "The noun 'photo' is feminine, so it needs the feminine definite article 'la'."}]}"#)
    #expect(p.isClean, "\(p.cards.map { "\($0.wrong) -> \($0.right) \($0.facts.map(\.text))" })")
    #expect(p.corrected == input)
    #expect(p.upheld.isEmpty)

    let lexicon = Lexicon.shared
    #expect(CheckPresentation.governedNoun(right: [], following: ["mur"], lexicon: lexicon) == "mur")
    #expect(CheckPresentation.governedNoun(right: ["de", "mon"], following: ["bureau"], lexicon: lexicon) == "bureau")

    // A fact about another noun never rides on a change the dictionary can explain: the card keeps the
    // change, with the dictionary's fact about the noun the article goes with.
    let q = present("Je mets la sac sur le lit.", corrected: "Je mets le sac sur le lit.", [
      Mistake(span: "la", type: "gender", facts: [fact("gender", "lit", "masculin")], correction: "le", explanation: ""),
    ])
    #expect(q.cards.map(\.right) == ["le"])
    #expect(q.cards.first?.facts == [.init(text: "sac is masculine", status: .fromDictionary)])
    // The fact about the noun itself still backs it.
    let r = present("Je mets la sac sur le lit.", corrected: "Je mets le sac sur le lit.", [
      Mistake(span: "la sac", type: "gender", facts: [fact("gender", "sac", "masculin")], correction: "le sac", explanation: ""),
    ])
    #expect(r.cards.first?.facts == [.init(text: "sac is masculine", status: .checked)])
  }

  /// The same model moved "à Montréal" to the end of a correct sentence. The screen used to put the
  /// learner's "à Montréal" back and keep the model's copy too, so it read "à Montréal" twice.
  @Test func aMovedPhraseGoesBackToItsPlaceAndIsNeverWrittenTwice() throws {
    let input = "L'été dernier, je suis resté à Montréal avec ma famille."
    let p = try replay(input, #"{"corrected":"L'été dernier, je suis resté avec ma famille à Montréal.","mistakes":[ {"span": "à Montréal", "type": "agreement", "facts": [ {"kind": "agreement", "word": "famille", "value": "féminin", "tense": "", "person": 0}, {"kind": "agreement", "word": "resté", "value": "féminin", "tense": "", "person": 3} ], "correction": "à Montréal", "explanation": "The preposition \"à\" needs to agree in gender with the noun it modifies, which is \"famille\" (feminine). Also, the past participle \"resté\" needs to agree with the subject \"je\"."}, {"span": "à Montréal", "type": "agreement", "facts": [ {"kind": "agreement", "word": "famille", "value": "féminin", "tense": "", "person": 0}, {"kind": "agreement", "word": "resté", "value": "féminin", "tense": "", "person": 3} ], "correction": "à Montréal", "explanation": "The preposition \"à\" needs to agree in gender with the noun it modifies, which is \"famille\" (feminine). Also, the past participle \"resté\" needs to agree with the subject \"je\"."}]}"#)
    #expect(p.isClean, "\(p.cards.map { "\($0.wrong) -> \($0.right)" })")
    #expect(p.corrected == input)

    // A move inside a sentence with a real fix: the fix stays, the phrase stays where the learner put it.
    let q = present("Hier, j'ai mangé un pizza avec mes amis au restaurant.", corrected: "Hier, j'ai mangé au restaurant une pizza avec mes amis.")
    #expect(q.corrected == "Hier, j'ai mangé une pizza avec mes amis au restaurant.")
    #expect(q.cards.map(\.right) == ["une"])
    // The diff can read a pronoun moved past its verb as the verb moved: still never written twice.
    #expect(present("Je le vais voir demain.", corrected: "Je vais le voir demain.").corrected == "Je le vais voir demain.")
    #expect(CheckPresentation.longestCommonRun(["à", "montréal"], ["avec", "à", "montréal"]) == ["à", "montréal"])
  }

  /// A colour or nationality goes after its noun in French ("une voiture rouge", never "une rouge
  /// voiture"). The model's fix used to read as a moved word and went back, so "une rouge voiture"
  /// showed no card.
  @Test func anAdjectiveThatOnlyGoesAfterItsNounIsMovedThere() {
    let p = present("J'ai acheté une rouge voiture.", corrected: "J'ai acheté une voiture rouge.")
    #expect(p.corrected == "J'ai acheté une voiture rouge.", "\(p.corrected)")
    #expect(!p.isClean, "\(p.cards.map { "\($0.wrong) -> \($0.right)" })")
    #expect(p.cards.map { "\($0.wrong) -> \($0.right)" } == ["rouge voiture -> voiture rouge"])
    #expect(present("Il a une canadienne amie.", corrected: "Il a une amie canadienne.").corrected == "Il a une amie canadienne.")
    #expect(present("Je porte les noires chaussures.", corrected: "Je porte les chaussures noires.").corrected == "Je porte les chaussures noires.")
    // Any colour or nationality, not only the commonest ones.
    let firm = present("Je travaille pour une québécoise entreprise.", corrected: "Je travaille pour une entreprise québécoise.")
    #expect(firm.cards.map { "\($0.wrong) -> \($0.right)" } == ["québécoise entreprise -> entreprise québécoise"])
    for (input, corrected) in [
      ("On mange dans un libanais restaurant.", "On mange dans un restaurant libanais."),
      ("Elle a une dorée montre.", "Elle a une montre dorée."),
      ("J'ai un suisse couteau.", "J'ai un couteau suisse."),
    ] {
      #expect(present(input, corrected: corrected).corrected == corrected, "\(input)")
    }
    // The learner's order goes back when it was right: an adjective that may come first, or a colour
    // already after its noun.
    #expect(present("J'ai vu un beau film.", corrected: "J'ai vu un film beau.").corrected == "J'ai vu un beau film.")
    #expect(present("J'ai acheté une voiture rouge.", corrected: "J'ai acheté une rouge voiture.").corrected == "J'ai acheté une voiture rouge.")
    // A colour moved further than past its own noun is still a move.
    #expect(present("Elle a une robe rouge pour la fête.", corrected: "Elle a une robe pour la fête rouge.").corrected == "Elle a une robe rouge pour la fête.")
  }

  /// When the swap also changes the word before the noun ("l'italienne cuisine" → "la cuisine
  /// italienne", "un rouge voiture" → "une voiture rouge"), the whole of the model's fix is written, and
  /// the card shows the whole change, never the determiner change alone. Each swap is written once, in
  /// its own place.
  @Test func aSwapThatAlsoChangesTheWordBeforeTheNounIsWrittenWhole() {
    for (input, corrected) in [
      ("J'adore l'italienne cuisine.", "J'adore la cuisine italienne."),
      ("On mange dans l'italien restaurant.", "On mange dans le restaurant italien."),
      ("J'ai acheté un rouge voiture.", "J'ai acheté une voiture rouge."),
    ] {
      let p = present(input, corrected: corrected)
      #expect(p.corrected == corrected, "\(input): \(p.corrected)")
      #expect(p.cards.count == 1, "\(input): \(p.cards.map { "\($0.wrong) -> \($0.right)" })")
      for card in p.cards { expectMade(card, input: input, corrected: p.corrected) }
    }
    #expect(present("J'adore l'italienne cuisine.", corrected: "J'adore la cuisine italienne.").cards.map { "\($0.wrong) -> \($0.right)" } == ["l'italienne cuisine -> la cuisine italienne"])
    let car = present("J'ai acheté un rouge voiture.", corrected: "J'ai acheté une voiture rouge.")
    #expect(car.cards.map { "\($0.wrong) -> \($0.right)" } == ["un rouge voiture -> une voiture rouge"])
    #expect(car.cards.first?.facts == [.init(text: "voiture is feminine", status: .fromDictionary)])

    // A listed mistake that names only the determiner is not quoted for the whole swap.
    let scarf = present("J'ai perdu ma bleue écharpe.", corrected: "J'ai perdu mon écharpe bleue.", [
      Mistake(span: "ma", type: "gender", facts: [fact("gender", "écharpe", "féminin")], correction: "mon", explanation: ""),
    ])
    #expect(scarf.corrected == "J'ai perdu mon écharpe bleue.", "\(scarf.corrected)")
    #expect(scarf.cards.map { "\($0.wrong) -> \($0.right)" } == ["ma bleue écharpe -> mon écharpe bleue"])

    let twice = present("J'ai vu une rouge voiture et une rouge voiture.", corrected: "J'ai vu une voiture rouge et une voiture rouge.")
    #expect(twice.corrected == "J'ai vu une voiture rouge et une voiture rouge.", "\(twice.corrected)")
    #expect(twice.cards.map { "\($0.wrong) -> \($0.right)" } == ["rouge voiture -> voiture rouge", "rouge voiture -> voiture rouge"])
  }

  /// A swap that puts a noun starting with a vowel right after "ma", "ta" or "sa" writes "mon", "ton" or
  /// "son" there: "sa noire écharpe" → "son écharpe noire", never "sa écharpe".
  @Test func aSwapNeverLeavesAPossessiveBeforeAVowel() {
    for (input, corrected, expected) in [
      ("Elle a perdu sa noire écharpe.", "Elle a perdu sa écharpe noire.", "Elle a perdu son écharpe noire."),
      ("J'ai rencontré sa canadienne amie.", "J'ai rencontré sa amie canadienne.", "J'ai rencontré son amie canadienne."),
      ("Sa noire écharpe est là.", "Sa écharpe noire est là.", "Son écharpe noire est là."),
    ] {
      let p = present(input, corrected: corrected)
      #expect(p.corrected == expected, "\(input): \(p.corrected)")
      #expect(p.cards.count == 1, "\(input): \(p.cards.map { "\($0.wrong) -> \($0.right)" })")
    }
    #expect(present("Elle a perdu sa noire écharpe.", corrected: "Elle a perdu sa écharpe noire.").cards.map { "\($0.wrong) -> \($0.right)" } == ["sa noire écharpe -> son écharpe noire"])
  }

  /// The same model wrote "du bureau" → "de mon bureau" on a correct sentence, with "bureau is
  /// masculine": true, but no reason to say whose office it is.
  @Test func aPossessivePutForAnArticleIsLeftOutWhateverTheWordCount() throws {
    let input = "J'ai oublié la clé du bureau."
    let p = try replay(input, #"{"corrected": "J'ai oublié la clé de mon bureau.", "mistakes": [ {"span": "du", "type": "gender", "facts": [ {"kind": "gender", "word": "bureau", "value": "masculin"  , "tense": "", "person": 0} ], "correction": "de mon", "explanation": "The preposition 'de' requires the possessive adjective 'mon' to agree in gender with the noun 'bureau'."}]}"#)
    #expect(p.isClean, "\(p.cards.map { "\($0.wrong) -> \($0.right)" })")
    #expect(p.corrected == input)

    #expect(present("Je vais au travail en bus.", corrected: "Je vais à mon travail en bus.").corrected == "Je vais au travail en bus.")
    #expect(present("Elle parle des voisins.", corrected: "Elle parle de ses voisins.").isClean)
    // A possessive that fixes the gender stays, as one word or two.
    #expect(present("J'ai perdu la clé du voiture.", corrected: "J'ai perdu la clé de ma voiture.").cards.first?.facts == [.init(text: "voiture is feminine", status: .fromDictionary)])
  }

  /// The same model deleted the "le" of "le jeudi" on a correct sentence: every Thursday became this
  /// Thursday. The article was grammar to the old rules, so the deletion was shown as a fix.
  @Test func anArticleBeforeADayOrTimeOfDayStays() throws {
    let input = "Mon équipe joue au hockey le jeudi."
    let p = try replay(input, #"{"corrected":"Mon équipe joue au hockey jeudi.", "mistakes": [{"span": "le jeudi", "type": "other", "facts": [{"kind": "form", "word": "jeudi", "value": "jeudi"  ,"tense": "", "person": 0}], "correction": "jeudi", "explanation": "In French, 'au' is a contraction of 'à le'. When specifying a day, you don't need the preposition 'à'."}]}"#)
    #expect(p.isClean, "\(p.cards.map { "\($0.wrong) -> \($0.right)" })")
    #expect(p.corrected == input)

    for (sentence, model) in [
      ("Je cours le matin avant le travail.", "Je cours matin avant le travail."),
      ("Elle travaille la nuit à l'hôpital.", "Elle travaille nuit à l'hôpital."),
      ("Le musée est fermé les lundis.", "Le musée est fermé lundis."),
      ("Je fais du sport l'après-midi.", "Je fais du sport après-midi."),
    ] {
      #expect(present(sentence, corrected: model).corrected == sentence, "\(sentence)")
    }
    // An article of the wrong gender there was a mistake; deleting it stays a fix.
    #expect(present("On se voit la jeudi.", corrected: "On se voit jeudi.").cards.map(\.wrong) == ["la"])
    // Deleting an article before another noun is judged as before.
    let tokens = Tokenizer.tokens("Je range le salon.")
    #expect(!RewriteGuard.dropsTimeArticle(at: 2, inputTokens: tokens))
  }

  /// The same "sur le mur" answer without its fact: the change made is "le" deleted, so the card shows
  /// that, never the listed "le → la" (the sentence's "La" is another word), and not the model's
  /// explanation of a change it didn't make.
  @Test func aCardNeverQuotesAListedChangeTheSentenceDidNotMake() throws {
    let input = "La photo de classe est sur le mur."
    let p = try replay(input, #"{"corrected":"La photo de classe est sur mur.", "mistakes":[ {"span": "le", "type": "gender", "facts": [], "correction": "la", "explanation": "The noun 'photo' is feminine, so it needs the feminine definite article 'la'."}]}"#)
    #expect(p.cards.map { "\($0.wrong) -> \($0.right)" } == ["le -> "])
    #expect(p.cards.first?.explanation == nil)
    for card in p.cards { expectMade(card, input: input, corrected: p.corrected) }
  }

  /// Every card is a change the corrected sentence made, in that place: its words are the learner's at
  /// `at`, and its replacement is what the corrected sentence wrote where they were.
  private func expectMade(_ card: CheckPresentation.Card, input: String, corrected: String, sourceLocation: SourceLocation = #_sourceLocation) {
    let a = Tokenizer.tokens(input), c = Tokenizer.tokens(corrected)
    let wrong = Tokenizer.tokens(card.wrong).map(\.key), right = Tokenizer.tokens(card.right).map(\.key)
    let label = "\(input): \(card.wrong) -> \(card.right)"
    guard let at = card.at, at >= 0, at + wrong.count <= a.count else {
      Issue.record("no place: \(label)", sourceLocation: sourceLocation)
      return
    }
    #expect(Array(a[at ..< at + wrong.count].map(\.key)) == wrong, "\(label)", sourceLocation: sourceLocation)
    let place = at ..< at + wrong.count
    let hunk = WordDiff.hunks(a.map(\.key), c.map(\.key)).first { h in
      place.isEmpty || h.old.isEmpty ? (h.old.lowerBound >= place.lowerBound && h.old.lowerBound <= place.upperBound) : h.old.overlaps(place)
    }
    guard let hunk else {
      Issue.record("the corrected sentence changes nothing there: \(label)", sourceLocation: sourceLocation)
      return
    }
    guard !right.isEmpty else { return }
    let written = c.count >= right.count && (0 ... c.count - right.count).contains { s in
      let r = s ..< s + right.count
      guard Array(c[r].map(\.key)) == right else { return false }
      return hunk.new.isEmpty ? (r.contains(hunk.new.lowerBound) || r.upperBound == hunk.new.lowerBound) : r.overlaps(hunk.new)
    }
    #expect(written, "not written there: \(label) in \(corrected)", sourceLocation: sourceLocation)
  }

  /// The invariant on every recorded answer in the repository's evaluation files: the iPhone kill test
  /// (tools off and on) and the 75 correct sentences of the iPhone hunt, which still show no card.
  @Test func everyCardOnRecordedAnswersIsAChangeTheSentenceMade() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    func json(_ path: String) throws -> Any { try JSONSerialization.jsonObject(with: Data(contentsOf: root.appendingPathComponent(path))) }
    let sentences = try #require(try json("eval/killtest/sentences.json") as? [String: Any])
    let texts = Dictionary(uniqueKeysWithValues: try #require(sentences["sentences"] as? [[String: Any]]).map { ($0["id"] as! String, $0["text"] as! String) })
    let export = try #require(try json("eval/results/2026-11-22-iphone/killtest-2026-11-22T16-46-57Z.json") as? [String: Any])
    var cards = 0
    for run in try #require(export["runs"] as? [[String: Any]]) {
      for item in try #require(run["items"] as? [[String: Any]]) {
        guard let output = item["output"] as? [String: Any], let input = texts[item["id"] as! String] else { continue }
        let raw = try JSONSerialization.data(withJSONObject: output)
        let p = try replay(input, String(decoding: raw, as: UTF8.self))
        for card in p.cards { expectMade(card, input: input, corrected: p.corrected) }
        cards += p.cards.count
      }
    }
    // 43 on the rules of 2026-11-23; s18's tense change (tools on, a correct sentence) is now left out.
    #expect(cards == 42)

    var hunted = 0
    for file in ["hunt-a-try-it-hunt-r3-2026-11-22T16-51-40Z.json", "hunt-b-try-it-hunt-r3-2026-11-22T16-53-13Z.json"] {
      for row in try #require(try json("eval/results/2026-11-22-iphone/\(file)") as? [[String: Any]]) {
        let input = try #require(row["sentence"] as? String)
        let (checked, report) = AnswerChecker.check(CheckResult(corrected: row["corrected"] as? String ?? "", mistakes: (row["mistakes"] as? [String] ?? []).map(huntMistake)))
        let p = CheckPresentation(input: input, checked: checked, report: report)
        #expect(p.isClean, "\(input): \(p.cards.map { "\($0.wrong) -> \($0.right)" })")
        #expect(p.corrected == input)
        hunted += 1
      }
    }
    #expect(hunted == 75)
  }

  /// The hunt files keep each mistake as "span -> correction [kind word value; …]" (no explanation).
  private func huntMistake(_ line: String) -> Mistake {
    var head = line, facts: [GrammarFact] = []
    if line.hasSuffix("]"), let open = line.range(of: " [", options: .backwards) {
      head = String(line[..<open.lowerBound])
      facts = line[open.upperBound ..< line.index(before: line.endIndex)].components(separatedBy: "; ").filter { !$0.isEmpty }.map { f in
        let bits = f.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: false).map(String.init) + ["", "", ""]
        return GrammarFact(kind: bits[0], word: bits[1], value: bits[2], tense: "", person: 0)
      }
    }
    let parts = head.components(separatedBy: " -> ")
    return Mistake(span: parts[0], type: "other", facts: facts, correction: parts.dropFirst().joined(separator: " -> "), explanation: "")
  }

  /// The 80 correct sentences the iPhone checked on 2026-11-23 (`eval/results/2026-11-23-heldout80-iphone/`)
  /// showed a card on 5. These rules were written while looking at those five, so this is in-sample: it
  /// shows the fixes do what they say, not how often the check is right on French it hasn't seen.
  @Test func theHeldOutEightyShowNoCardOnTheCurrentRules() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let url = root.appendingPathComponent("eval/results/2026-11-23-heldout80-iphone/iphone-heldout80-2026-11-23T21-53-58Z.json")
    let rows = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]])
    var checked = 0
    for row in rows where row["error"] == nil {
      let input = try #require(row["sentence"] as? String)
      let (answer, report) = AnswerChecker.check(CheckResult(corrected: row["corrected"] as? String ?? "", mistakes: (row["mistakes"] as? [String] ?? []).map(huntMistake)))
      let p = CheckPresentation(input: input, checked: answer, report: report)
      #expect(p.isClean, "\(input): \(p.cards.map { "\($0.wrong) -> \($0.right)" })")
      #expect(p.corrected == input, "\(input)")
      checked += 1
    }
    #expect(checked == 78)
  }

  /// The 80 new correct sentences, written before these rules and run once on the iPhone on the frozen
  /// rules (`eval/results/2026-11-23-heldout-new-iphone/`): the screen showed a card on 6 of 80, and the
  /// replay on those rules gave the same six. One of them wrote "sa amie"; the possessive rule written
  /// after that run puts it back, so the replay now shows five. That one is in-sample.
  @Test func theNewHeldOutSetShowsFiveCardsOnReplay() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let url = root.appendingPathComponent("eval/results/2026-11-23-heldout-new-iphone/iphone-heldout-r-2026-11-24T00-07-40Z.json")
    let rows = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]])
    var withCards: [String] = []
    for row in rows where row["error"] == nil {
      let input = try #require(row["sentence"] as? String)
      let (answer, report) = AnswerChecker.check(CheckResult(corrected: row["corrected"] as? String ?? "", mistakes: (row["mistakes"] as? [String] ?? []).map(huntMistake)))
      let p = CheckPresentation(input: input, checked: answer, report: report)
      let expected = input.contains("de son amie") ? 0 : row["cards"] as? Int
      #expect(p.cards.count == expected, "\(input)")
      if !p.isClean { withCards.append(p.corrected) }
    }
    print("NEW-HELDOUT screens:", withCards)
    #expect(withCards.count == 5)
  }

  /// Another form of the word that completes a negation is agreement, not a negation taken out:
  /// "aucun idée" → "aucune idée", "ces personne" → "ces personnes".
  @Test func aNegationWordInAnotherFormStaysAFix() {
    #expect(present("Je n'ai aucun idée.", corrected: "Je n'ai aucune idée.").corrected == "Je n'ai aucune idée.")
    #expect(present("Il ne connaît pas ces personne.", corrected: "Il ne connaît pas ces personnes.").corrected == "Il ne connaît pas ces personnes.")
    // A different word there still takes the negation out.
    #expect(present("Je ne trouve pas mes clés.", corrected: "Je ne trouve plus mes clés.").isClean)
  }

  /// When nothing after the changed word settles its noun (a pronoun before a verb, a noun with two
  /// genders), a gender fact about a noun is not shown to be about another one, so the change stays.
  @Test func aGenderFactStaysWhenNoNounSettlesTheArticle() {
    let pronoun = present("La pizza est bonne, je le mange.", corrected: "La pizza est bonne, je la mange.", [
      Mistake(span: "le", type: "gender", facts: [fact("gender", "pizza", "féminin")], correction: "la", explanation: ""),
    ])
    #expect(pronoun.cards.map(\.right) == ["la"])
    #expect(pronoun.cards.first?.facts.map(\.text) == ["pizza is feminine"])
    let homograph = present("J'ai lu la livre.", corrected: "J'ai lu le livre.", [
      Mistake(span: "la livre", type: "gender", facts: [fact("gender", "livre", "masculin")], correction: "le livre", explanation: ""),
    ])
    #expect(homograph.cards.map(\.right) == ["le livre"])
  }

  /// Every article change that stood only on a fact about another noun goes back, however many there
  /// are under one listed mistake: the sentence never keeps a change it doesn't mark.
  @Test func everyUnbackedArticleChangeGoesBack() {
    let input = "La photo est sur le mur et la table."
    let p = present(input, corrected: "La photo est sur mur et table.", [
      Mistake(span: "le mur et la table", type: "gender", facts: [fact("gender", "photo", "féminin")], correction: "mur et table", explanation: ""),
    ])
    #expect(p.corrected == input)
    #expect(p.isClean)
  }

  /// A doubled article before a day is a slip, and removing one is a fix.
  @Test func aDoubledArticleBeforeADayCanGo() {
    let p = present("On se voit le le jeudi.", corrected: "On se voit le jeudi.")
    #expect(p.corrected == "On se voit le jeudi.")
    #expect(p.cards.count == 1)
  }

  /// "Samedi dernier" and "lundi prochain" take no article: deleting one there is a fix.
  @Test func anArticleBeforeLastOrNextWeekdayCanGo() {
    #expect(present("Le samedi dernier, je suis allé au cinéma.", corrected: "Samedi dernier, je suis allé au cinéma.").cards.count == 1)
    #expect(present("Je pars le lundi prochain.", corrected: "Je pars lundi prochain.").corrected == "Je pars lundi prochain.")
    // With a time of day the article stays: "la nuit dernière", "le week-end prochain".
    #expect(present("J'ai mal dormi la nuit dernière.", corrected: "J'ai mal dormi nuit dernière.").isClean)
  }

  /// A change between two words the dictionary doesn't list is one it can't stand behind, synonym or
  /// non-word alike: the learner's word stays.
  @Test func aChangeBetweenTwoUnlistedWordsGoesBack() {
    let lexicon = Lexicon.shared
    #expect(!lexicon.knows("déconseillé") && !lexicon.knows("griffonné") && !lexicon.knows("gribouillé"))
    for (input, corrected) in [
      ("Le vendeur m'a déconseillé ce modèle.", "Le vendeur m'a déconseilli ce modèle."),
      ("Elle a griffonné une note sur un ticket.", "Elle a gribouillé une note sur un ticket."),
    ] {
      let p = present(input, corrected: corrected)
      #expect(p.isClean, "\(input): \(p.cards.map { "\($0.wrong) -> \($0.right)" })")
      #expect(p.corrected == input)
    }
    // A word the dictionary doesn't know, written as one it does, is still a fix.
    #expect(present("Vous faisez du bruit.", corrected: "Vous faites du bruit.").cards.map(\.right) == ["faites"])
  }

  /// Between two words the dictionary doesn't know, the same word spelt again is still a fix: another
  /// ending on the same stem ("révise" → "révises", "révisé"), an accent ("Montreal" → "Montréal"), or
  /// an adverb respelt ("courament" → "couramment"). A different word, or a non-word made from the
  /// learner's word, still goes back, in a stretch of any length.
  @Test func theSameUnlistedWordSpeltRightStaysAFix() {
    let lexicon = Lexicon.shared
    for word in ["courament", "couramment", "révise", "révises", "révisé", "malheuresement", "malheureusement", "montreal", "montréal", "quebec", "québec"] {
      #expect(!lexicon.knows(word), "\(word)")
    }
    for (input, corrected) in [
      ("Je parle courament français.", "Je parle couramment français."),
      ("Tu révise tes notes ce soir.", "Tu révises tes notes ce soir."),
      ("Malheuresement, il pleut.", "Malheureusement, il pleut."),
      ("Hier soir, je révise pour l'examen.", "Hier soir, j'ai révisé pour l'examen."),
      ("Je suis aller Montreal hier.", "Je suis allé à Montréal hier."),
      ("Je viens de le Quebec.", "Je viens du Québec."),
    ] {
      let p = present(input, corrected: corrected)
      #expect(p.corrected == corrected, "\(input): \(p.corrected)")
      #expect(!p.isClean, "\(input)")
    }
    #expect(CheckPresentation.isSameUnlistedWord("révise", "révises"))
    #expect(CheckPresentation.isSameUnlistedWord("courament", "couramment"))
    #expect(!CheckPresentation.isSameUnlistedWord("déconseillé", "déconseilli"))
    #expect(!CheckPresentation.isSameUnlistedWord("griffonné", "gribouillé"))
    // An accent the learner wrote and the model took away is the model's slip: the learner's word stays.
    for (input, corrected) in [
      ("J'ai demandé de l'aide à la bibliothécaire.", "J'ai demandé de l'aide à la bibliothecaire."),
      ("Hier soir, j'ai révisé pour l'examen.", "Hier soir, j'ai révise pour l'examen."),
      ("C'est évidemment vrai.", "C'est evidemment vrai."),
    ] {
      let p = present(input, corrected: corrected)
      #expect(p.isClean, "\(input): \(p.cards.map { "\($0.wrong) -> \($0.right)" })")
      #expect(p.corrected == input)
    }
    // A non-word written over an unlisted word goes back when the stretch has more words, too.
    let p = present("Le vendeur m'a déconseillé ce modèle.", corrected: "Le vendeur m'a déconseilli de ce modèle.")
    #expect(p.isClean, "\(p.cards.map { "\($0.wrong) -> \($0.right)" })")
    #expect(p.corrected == "Le vendeur m'a déconseillé ce modèle.")
  }

  /// The verb list covers everyday verbs beyond the 400 most frequent, so a synonym swap between two of
  /// them is a change of words, and a non-word made from one is a word the dictionary doesn't know.
  @Test func everydayVerbsAreInTheDictionary() {
    let lexicon = Lexicon.shared
    for word in ["conseillé", "fêté", "célébré", "imprimé", "déménagé", "augmenté"] {
      #expect(lexicon.knows(word), "\(word)")
    }
    #expect(present("On a fêté son départ au bureau.", corrected: "On a célébré son départ au bureau.").isClean)
    #expect(present("Le libraire m'a conseillé ce roman.", corrected: "Le libraire m'a conseilli ce roman.").isClean)
  }

  /// A verb form swapped for another tense of the same verb is a change of what the learner said, unless
  /// the sentence calls for that tense.
  @Test func aTenseTheSentenceDoesNotCallForGoesBack() {
    for (input, corrected) in [
      ("La piscine ouvre lundi.", "La piscine ouvrira lundi."),
      ("Nos collègues sont partis tôt.", "Nos collègues étaient partis tôt."),
      ("Il pleuvait quand nous sommes partis.", "Il pleuvait quand nous étions partis."),
      ("Je pense que le magasin ferme à midi.", "Je pense que le magasin fermera à midi."),
      ("Je veux un thé.", "Je voudrais un thé."),
    ] {
      let p = present(input, corrected: corrected)
      #expect(p.isClean, "\(input): \(p.cards.map { "\($0.wrong) -> \($0.right)" })")
      #expect(p.corrected == input)
    }
  }

  @Test func aTenseTheSentenceCallsForStaysAFix() {
    for (input, corrected, right) in [
      ("Si j'avais une voiture, je partirai plus souvent.", "Si j'avais une voiture, je partirais plus souvent.", "partirais"),
      ("Il faut que tu viens demain.", "Il faut que tu viennes demain.", "viennes"),
      ("Si j'aurais su, je serais venu.", "Si j'avais su, je serais venu.", "avais"),
      ("Quand j'étais jeune, je joue au tennis.", "Quand j'étais jeune, je jouais au tennis.", "jouais"),
      ("Ils parle trop vite.", "Ils parlent trop vite.", "parlent"),
    ] {
      let p = present(input, corrected: corrected)
      #expect(p.corrected == corrected, "\(input)")
      #expect(p.cards.map(\.right) == [right], "\(input)")
    }
  }

  /// Tense changes the sentence does call for: "-rai" and "-rais" mixed up, the futur after "quand" when
  /// the learner's sentence has one already, the imparfait after a past-time word or beside another
  /// imparfait (also for être with a participle of a verb that takes avoir: "est fermé" is a state),
  /// and the imparfait right after "si" at the head of a longer clause.
  @Test func aTenseTheSentenceCallsForStaysAFixWhereverItIs() {
    for (input, corrected, right) in [
      ("Je voudrai un thé.", "Je voudrais un thé.", "voudrais"),
      ("J'aimerai un café.", "J'aimerais un café.", "aimerais"),
      ("Demain, je serais à Paris.", "Demain, je serai à Paris.", "serai"),
      ("Quand j'arrive à Paris, je t'appellerai.", "Quand j'arriverai à Paris, je t'appellerai.", "arriverai"),
      ("Hier, il fait froid.", "Hier, il faisait froid.", "faisait"),
      ("L'année dernière, je travaille à Toronto.", "L'année dernière, je travaillais à Toronto.", "travaillais"),
      ("Quand il pleuvait, le magasin est fermé.", "Quand il pleuvait, le magasin était fermé.", "était"),
      ("Si ma petite sœur aurait le temps, elle viendrait.", "Si ma petite sœur avait le temps, elle viendrait.", "avait"),
      ("Il y a deux ans, je travaille à Paris.", "Il y a deux ans, je travaillais à Paris.", "travaillais"),
      ("Dès que tu arrives, on mangera.", "Dès que tu arriveras, on mangera.", "arriveras"),
      ("Je pense que tu viennes demain.", "Je pense que tu viens demain.", "viens"),
    ] {
      let p = present(input, corrected: corrected)
      #expect(p.corrected == corrected, "\(input): \(p.corrected)")
      #expect(p.cards.map(\.right) == [right], "\(input)")
    }
  }

  /// Tense changes on correct French go back: "s'il vous plaît" is no "if", "si" never makes a présent a
  /// futur, "que" doesn't call for a présent over the learner's futur, a present-time word turns the
  /// imparfait off, "les avions" is a noun, and the other verbs are read from the learner's sentence,
  /// not from the model's rewrite. "Je me suis levé" keeps its auxiliary: a pronominal verb takes être.
  @Test func aTenseChangeOnCorrectFrenchGoesBack() {
    for (input, corrected) in [
      ("Je veux un thé, s'il vous plaît.", "Je voudrais un thé, s'il vous plaît."),
      ("S'il pleut, je reste à la maison.", "S'il pleut, je resterai à la maison."),
      ("Il fait si beau que nous mangeons dehors.", "Il fait si beau que nous mangerons dehors."),
      ("Je pense que le magasin fermera à midi.", "Je pense que le magasin ferme à midi."),
      ("Le livre que je lirai demain est long.", "Le livre que je lis demain est long."),
      ("Hier il pleuvait, mais aujourd'hui il fait beau.", "Hier il pleuvait, mais aujourd'hui il faisait beau."),
      ("Les avions partent à l'heure.", "Les avions partaient à l'heure."),
      ("Je pense qu'il dort.", "Je pensais qu'il dormait."),
      ("Quand il pleuvait, je me suis levé tard.", "Quand il pleuvait, je m'étais levé tard."),
      ("Quand j'arrive au bureau, je prends un café.", "Quand j'arriverai au bureau, je prendrai un café."),
      ("Il y a un an que je travaille ici.", "Il y a un an que je travaillais ici."),
      ("Je lis le dernier livre de la série.", "Je lisais le dernier livre de la série."),
    ] {
      let p = present(input, corrected: corrected)
      #expect(p.isClean, "\(input): \(p.cards.map { "\($0.wrong) -> \($0.right)" })")
      #expect(p.corrected == input, "\(input): \(p.corrected)")
    }
  }

  /// A word the model only added stays when it is a small grammar word that was missing, and goes when
  /// it carries meaning or isn't a word at all.
  @Test func anAddedWordStaysOnlyWhenItIsGrammar() {
    for (input, corrected) in [
      ("Je suis passé chez le boulanger.", "Je suis passé ét chez le boulanger."),
      ("Le rendez-vous est dans la salle neuf.", "Le rendez-vous est dans la salle numéro neuf."),
      ("On mange au restaurant.", "On mange au restaurant italien."),
    ] {
      let p = present(input, corrected: corrected)
      #expect(p.isClean, "\(input): \(p.cards.map { "\($0.wrong) -> \($0.right)" })")
      #expect(p.corrected == input)
    }
    #expect(present("Je vais à école.", corrected: "Je vais à l'école.").corrected == "Je vais à l'école.")
    #expect(present("Il ne travaille demain.", corrected: "Il ne travaille pas demain.").corrected == "Il ne travaille pas demain.")
  }

  /// Words only added go with the punctuation around them, and the word that then opens the sentence
  /// takes the learner's capital: no leading comma, no ",,", and no half-fixed sentence such as "J'ai 20."
  @Test func takingOutAnAddedWordLeavesTheLearnersPunctuation() {
    for (input, corrected, expected) in [
      ("Je suis allé a la plage avec mes amis.", "Finalement, je suis allé à la plage avec mes amis.", "Je suis allé à la plage avec mes amis."),
      ("Je pense que c'est un bon film.", "Je pense, honnêtement, que c'est un bon film.", "Je pense que c'est un bon film."),
      ("Que tu fais ce soir ?", "Qu'est-ce que tu fais ce soir ?", "Que tu fais ce soir ?"),
      ("Hier, je suis resté chez moi.", "Hier, finalement, je suis resté chez moi.", "Hier, je suis resté chez moi."),
    ] {
      let p = present(input, corrected: corrected)
      #expect(p.corrected == expected, "\(input): \(p.corrected)")
    }
    // An age needs its "ans": the unit added right after the learner's bare number stays with the fix.
    let age = present("Je suis 20.", corrected: "J'ai 20 ans.")
    #expect(age.corrected == "J'ai 20 ans.", "\(age.corrected)")
    #expect(age.cards.map { "\($0.wrong) -> \($0.right)" } == ["Je suis -> J'ai", " -> ans"])
    // A number with its own noun is not bare, and the unit added there goes.
    #expect(present("Elle a trois chats.", corrected: "Elle a trois ans chats.").corrected == "Elle a trois chats.")
  }

  /// A word added after a fix ("jouent ensemble", "payer l'addition") goes on its own, and the fix
  /// beside it stays. A word added before a change can be what the change follows ("je mange" → "je
  /// vais manger"), so that change still goes back with it.
  @Test func aFixBesideAnAddedWordStays() {
    let kids = present("Les enfants joue au parc.", corrected: "Les enfants jouent ensemble au parc.")
    #expect(kids.corrected == "Les enfants jouent au parc.", "\(kids.corrected)")
    #expect(kids.cards.map { "\($0.wrong) -> \($0.right)" } == ["joue -> jouent"])
    let bill = present("Il est parti sans payé.", corrected: "Il est parti sans payer l'addition.")
    #expect(bill.corrected == "Il est parti sans payer.", "\(bill.corrected)")
    #expect(bill.cards.map { "\($0.wrong) -> \($0.right)" } == ["payé -> payer"])
    let apple = present("Je mange une pomme.", corrected: "Je vais manger une pomme.")
    #expect(apple.isClean, "\(apple.cards.map { "\($0.wrong) -> \($0.right)" })")
    #expect(apple.corrected == "Je mange une pomme.")
  }

  /// "Aller" or "pouvoir" before a noun phrase, or "falloir" before a bare noun, needs a verb: the one
  /// infinitive added there is a fix. A verb added where the learner's sentence already reads ("je veux
  /// un thé", "je vais au cinéma", "je vais la voir", "il faut du temps") changes what was said.
  @Test func aMissingInfinitiveIsAFix() {
    for (input, corrected, right) in [
      ("Je vais les courses demain.", "Je vais faire les courses demain.", "faire"),
      ("Il faut attention.", "Il faut faire attention.", "faire"),
      ("Tu peux la porte, s'il te plaît ?", "Tu peux fermer la porte, s'il te plaît ?", "fermer"),
    ] {
      let p = present(input, corrected: corrected)
      #expect(p.corrected == corrected, "\(input): \(p.corrected)")
      #expect(p.cards.map(\.right) == [right], "\(input)")
    }
    for (input, corrected) in [
      ("Je veux un thé.", "Je veux boire un thé."),
      ("Je vais au cinéma.", "Je vais aller au cinéma."),
      ("Je vais la voir.", "Je vais aller la voir."),
      ("Il faut du temps.", "Il faut prendre du temps."),
      ("Je vais à la plage.", "Je vais aller à la plage."),
      ("On va les voir au parc.", "On va aller les voir au parc."),
    ] {
      let p = present(input, corrected: corrected)
      #expect(p.isClean, "\(input): \(p.cards.map { "\($0.wrong) -> \($0.right)" })")
      #expect(p.corrected == input)
    }
  }

  /// "The" added before a number, and "en" rewritten with an article, change what the learner said.
  @Test func anArticleAddedBeforeANumberOrAfterEnGoesBack() {
    for (input, corrected) in [
      ("J'ai écrit à deux amis.", "J'ai écrit aux deux amis."),
      ("Elle parle de trois films.", "Elle parle des trois films."),
      ("Ils ont dîné en terrasse.", "Ils ont dîné sur la terrasse."),
      ("Nous sommes sortis en boîte.", "Nous sommes sortis dans une boîte."),
    ] {
      let p = present(input, corrected: corrected)
      #expect(p.isClean, "\(input): \(p.cards.map { "\($0.wrong) -> \($0.right)" })")
      #expect(p.corrected == input)
    }
    // An ordinal, a date or a street number takes the article: those stay fixes.
    for (input, corrected) in [
      ("Les vacances vont de 20 décembre à 3 janvier.", "Les vacances vont du 20 décembre au 3 janvier."),
      ("Il habite à 3e étage.", "Il habite au 3e étage."),
      ("J'habite à 12 rue Sherbrooke.", "J'habite au 12 rue Sherbrooke."),
      ("C'est un roman de 20e siècle.", "C'est un roman du 20e siècle."),
      ("Le magasin est fermé jusqu'à 1er juillet.", "Le magasin est fermé jusqu'au 1er juillet."),
      ("Le festival dure de 3 à 5 mai.", "Le festival dure du 3 au 5 mai."),
      ("C'est un château de dix-neuvième siècle.", "C'est un château du dix-neuvième siècle."),
    ] {
      let p = present(input, corrected: corrected)
      #expect(p.corrected == corrected, "\(input): \(p.corrected)")
      #expect(!p.isClean, "\(input)")
    }
    #expect(RewriteGuard.isOrdinal("3e") && RewriteGuard.isOrdinal("1er") && RewriteGuard.isOrdinal("2nde") && RewriteGuard.isOrdinal("3ᵉ"))
    #expect(RewriteGuard.isOrdinal("dix-neuvième") && !RewriteGuard.isOrdinal("trois") && !RewriteGuard.isOrdinal("12"))
    // The learner's own article, contracted or kept, is still a fix.
    #expect(present("Je parle à les clients.", corrected: "Je parle aux clients.").corrected == "Je parle aux clients.")
    #expect(present("Il va en le magasin.", corrected: "Il va dans le magasin.").corrected == "Il va dans le magasin.")
    #expect(present("Elle habite en Canada.", corrected: "Elle habite au Canada.").corrected == "Elle habite au Canada.")
  }

  /// "Ma", "ta" and "sa" never stand before a vowel or an h: a change that leaves one there goes back,
  /// even with a true gender fact beside it, and even when it is what is left of a larger rewrite.
  @Test func aPossessiveBeforeAVowelIsNeverWritten() {
    for (input, corrected) in [
      ("Je dîne avec son amie ce soir.", "Je dîne avec sa amie ce soir."),
      ("J'ai appelé son amie hier.", "J'ai appelé sa sœur hier."),
      ("Je vais à mon école à pied.", "Je vais à ma école à pied."),
      ("Tu as vu ton histoire préférée ?", "Tu as vu ta histoire préférée ?"),
      // A word deleted between "sa" and a vowel leaves the same clash.
      ("Je dîne avec sa très ancienne collègue.", "Je dîne avec sa ancienne collègue."),
    ] {
      let p = present(input, corrected: corrected, [
        Mistake(span: "son", type: "gender", facts: [fact("gender", "amie", "féminin")], correction: "sa", explanation: ""),
      ])
      #expect(p.isClean, "\(input): \(p.cards.map { "\($0.wrong) -> \($0.right)" })")
      #expect(p.corrected == input)
    }
    // Before a consonant the possessive still takes the gender, and that fix stays.
    let car = present("J'ai lavé mon voiture.", corrected: "J'ai lavé ma voiture.")
    #expect(car.corrected == "J'ai lavé ma voiture.")
    #expect(car.cards.map(\.right) == ["ma"])
    // The learner's own "sa amie", fixed to "son amie", stays a fix.
    let own = present("Je parle avec sa amie.", corrected: "Je parle avec son amie.")
    #expect(own.corrected == "Je parle avec son amie.")
    #expect(own.cards.map(\.right) == ["son"])
  }

  /// A change that writes "ma", "ta" or "sa" before a vowel loses only that word: the learner's word goes
  /// back in its place, and the other fixes in the same stretch stay.
  @Test func onlyThePossessiveBeforeAVowelGoesBack() {
    let p = present("Mes parents invite son amie à dîner.", corrected: "Mes parents invitent sa amie à dîner.")
    #expect(p.corrected == "Mes parents invitent son amie à dîner.", "\(p.corrected)")
    #expect(p.cards.map { "\($0.wrong) -> \($0.right)" } == ["invite -> invitent"])
    let q = present("J'ai visité son ancien école.", corrected: "J'ai visité sa ancienne école.")
    #expect(q.corrected == "J'ai visité son ancienne école.", "\(q.corrected)")
    #expect(q.cards.map { "\($0.wrong) -> \($0.right)" } == ["ancien -> ancienne"])
  }

  /// A word added where nothing was is drawn with the spaces around it: "travaille pas demain", never
  /// "pasdemain", and at the end of the sentence before its final punctuation ("comprends pas."), never
  /// after it. An added elision joins the word after it ("à l'école").
  @Test func anAddedWordIsDrawnWithItsSpaces() {
    // The sentence as the marks draw it: struck words, a space, then the fix; an added word alone.
    func drawn(_ runs: [CheckPresentation.Run]) -> String {
      runs.map { run in
        switch run {
        case let .text(t), let .kept(t): t
        case let .change(wrong, right): wrong.isEmpty ? right : "\(wrong) \(right)"
        }
      }.joined()
    }
    let p = present("Il ne travaille demain.", corrected: "Il ne travaille pas demain.")
    #expect(p.runs == [.text("Il ne travaille "), .change(wrong: "", right: "pas "), .text("demain.")])
    #expect(drawn(p.runs) == "Il ne travaille pas demain.")
    let q = present("Je ne comprends.", corrected: "Je ne comprends pas.")
    #expect(q.runs == [.text("Je ne comprends"), .change(wrong: "", right: " pas"), .text(".")])
    #expect(drawn(q.runs) == "Je ne comprends pas.")
    #expect(drawn(present("Je ne comprends", corrected: "Je ne comprends pas").runs) == "Je ne comprends pas")
    #expect(drawn(present("Je vais à école.", corrected: "Je vais à l'école.").runs) == "Je vais à l'école.")
  }

  /// A deletion listed with an empty correction keeps the model's explanation on its card.
  @Test func aDeletionListedWithAnEmptyCorrectionKeepsItsExplanation() {
    let p = present("Il est le professeur de maths.", corrected: "Il est professeur de maths.", [
      Mistake(span: "le", type: "other", facts: [], correction: "", explanation: "No article before a job after être."),
    ])
    #expect(p.cards.map(\.wrong) == ["le"])
    #expect(p.cards.first?.explanation == "No article before a job after être.")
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
    #expect(SourceLine.text(for: answer(SentenceChecker.onDeviceModelVersion)) == "Fixed on this iPhone by Apple's on-device model, checked against a French dictionary")
    // A prepared answer ("Try it") names no model: no model wrote it on this iPhone just now.
    #expect(SourceLine.text(for: answer(SentenceChecker.onDeviceModelVersion), prepared: true) == "A prepared answer, checked against a French dictionary on this iPhone")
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

  /// "Classe" and "fête" are verb forms too (classer, fêter). After a modifier that agrees with them
  /// ("autre classe", "petite fête") they are still the noun the article goes with, so a wrong gender
  /// change there is turned down. A modifier that disagrees with the word after it ("voisine sort"), or
  /// a form of être or avoir after it ("vidéo est"), still settles nothing.
  @Test func aModifierThatAgreesWithTheNextNounHandsItTheArticle() throws {
    let lexicon = Lexicon.shared
    #expect(DiffExplainer.isVerbForm("classe", lexicon: lexicon) && DiffExplainer.isVerbForm("fête", lexicon: lexicon))
    #expect(DiffExplainer.firstNoun(in: ["autre", "classe"], lexicon: lexicon)?.lemma == "classe")
    #expect(DiffExplainer.firstNoun(in: ["petite", "fête", "samedi"], lexicon: lexicon)?.lemma == "fête")
    #expect(DiffExplainer.firstNoun(in: ["autres", "classes"], lexicon: lexicon)?.lemma == "classe")
    #expect(DiffExplainer.firstNoun(in: ["voisine", "sort", "ce"], lexicon: lexicon) == nil)
    #expect(DiffExplainer.firstNoun(in: ["vidéo", "est", "drôle"], lexicon: lexicon) == nil)
    for (input, corrected, span, correction, noun) in [
      ("Mon cours est dans une autre classe.", "Mon cours est dans un autre classe.", "une autre classe", "un autre classe", "classe"),
      ("On organise une petite fête samedi.", "On organise un petite fête samedi.", "une petite fête", "un petite fête", "fête"),
    ] {
      let p = present(input, corrected: corrected, [
        Mistake(span: span, type: "gender", facts: [fact("gender", noun, "masculin")], correction: correction, explanation: ""),
      ])
      #expect(p.corrected == input, "\(input)")
      #expect(p.isClean, "\(input): \(p.cards.map { "\($0.wrong) -> \($0.right)" })")
      let item = try #require(p.upheld.first)
      #expect(item.words == span)
      #expect(item.fact == .init(text: "\(noun) is feminine", status: .corrected(modelSaid: "masculine")))
      #expect(p.chip == .checked)
    }
  }

  /// "Lui" is also the past participle of luire, but in "à lui" and "chez lui" it is the pronoun. A
  /// small grammar word is never read as a participle, and the dictionary's auxiliary fact is about the
  /// participle right after the auxiliary, never a word further on.
  @Test func aPronounIsNeverReadAsAParticiple() {
    let lexicon = Lexicon.shared
    // The check screen holds this on its own, whether or not the dictionary also leaves "lui" out of its participles.
    #expect(Lexicon.isClosedClass("lui"))
    #expect(!RewriteGuard.isParticiple("lui", lexicon: lexicon))
    #expect(RewriteGuard.isParticiple("arrivé", lexicon: lexicon))
    let p = present("Ce sac est à lui.", corrected: "Ce sac est a lui.")
    #expect(p.isClean, "\(p.cards.map { "\($0.wrong) -> \($0.right)" })")
    #expect(p.corrected == "Ce sac est à lui.")
    let q = present("Le colis est arrivé chez lui.", corrected: "Le colis a arrivé chez lui.")
    #expect(!q.cards.flatMap(\.facts).contains { $0.text.contains("luire") }, "\(q.cards.map(\.facts))")
    #expect(DiffExplainer.explain(wrong: ["est"], right: ["a"], following: ["arrivé", "chez", "lui"], lexicon: lexicon) == nil)
    // The participle after the auxiliary still speaks, past a negation or an adverb.
    #expect(DiffExplainer.explain(wrong: ["a"], right: ["est"], following: ["pas", "venu", "chez"], lexicon: lexicon) == "venir takes être in the passé composé")
    #expect(DiffExplainer.explain(wrong: ["j'", "ai"], right: ["je", "suis"], following: ["déjà", "parti", "en"], lexicon: lexicon) == "partir takes être in the passé composé")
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

  // The display face follows Dynamic Type

  @Test func displayFaceIsScaledForTheViewsTextSize() {
    let large = Theme.displayPointSize(23, relativeTo: .title2, typeSize: .large)
    let xxxl = Theme.displayPointSize(23, relativeTo: .title2, typeSize: .xxxLarge)
    let ax5 = Theme.displayPointSize(23, relativeTo: .title2, typeSize: .accessibility5)
    #expect(abs(large - 23) < 0.5)
    #expect(xxxl > large)
    #expect(ax5 > xxxl)
  }

  /// A display font made in a view's body is fixed once made, so a text-size change made while the screen
  /// is open never reached it. Every view sets it with `.displayFont`, which reads the Dynamic Type size,
  /// and code that builds an AttributedString passes the size itself.
  @Test func everyDisplayFontReadsTheTextSize() throws {
    let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Carnet")
    let walker = try #require(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
    var files = 0
    for case let url as URL in walker where url.pathExtension == "swift" && url.lastPathComponent != "Theme.swift" {
      files += 1
      let text = try String(contentsOf: url, encoding: .utf8)
      for (n, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() where line.contains("Theme.display(") {
        #expect(line.contains("typeSize: typeSize"), "\(url.lastPathComponent):\(n + 1) makes a display font that won't follow the text size")
      }
    }
    #expect(files > 20)
  }
}


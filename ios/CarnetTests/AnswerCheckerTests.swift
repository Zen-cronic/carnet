import Testing
@testable import Carnet

/// The checker against dictionary entries. None of these words come from the eval sentences.
@Suite("Answer checker")
struct AnswerCheckerTests {
  let lex = Lexicon.shared

  private func fact(_ kind: String, _ word: String, _ value: String, tense: String = "", person: Int = 0) -> GrammarFact {
    GrammarFact(kind: kind, word: word, value: value, tense: tense, person: person)
  }

  private func rule(_ f: GrammarFact) -> FactRuling { FactVerifier.verify(f, lexicon: lex) }

  @Test func nounGender() {
    #expect(rule(fact("gender", "lune", "masculin")) == .corrected("féminin"))
    #expect(rule(fact("gender", "soleil", "masculin")) == .confirmed)
    #expect(rule(fact("gender", "fenêtres", "m")) == .corrected("féminin"))
    #expect(rule(fact("gender", "la clé", "feminine")) == .confirmed)
    #expect(rule(fact("gender", "zzzz", "masculin")) == .unverifiable)
    // A value that is not a gender is not a claim the dictionary can rule on.
    #expect(rule(fact("gender", "cahier", "le")) == .unverifiable)
  }

  @Test func doubleGenderNounsAreNeverCorrected() {
    #expect(rule(fact("gender", "livre", "masculin")) == .confirmed)
    #expect(rule(fact("gender", "livre", "féminin")) == .confirmed)
    #expect(rule(fact("gender", "voile", "féminin")) == .confirmed)
  }

  @Test func genderFactsAreAboutNouns() {
    // An adjective form, or a pronoun that shares a participle's spelling, is not ruled on as a noun.
    #expect(rule(fact("gender", "heureuse", "masculin")) == .unverifiable)
    #expect(rule(fact("gender", "vous", "féminin")) == .unverifiable)
  }

  @Test func auxiliary() {
    #expect(rule(fact("auxiliary", "mourir", "avoir")) == .corrected("être"))
    #expect(rule(fact("auxiliary", "finir", "être")) == .corrected("avoir"))
    #expect(rule(fact("auxiliary", "entrer", "être")) == .confirmed)
    #expect(rule(fact("auxiliary", "se laver", "avoir")) == .corrected("être"))
    // A past participle stands for its verb when only one verb has it.
    #expect(rule(fact("auxiliary", "mort", "avoir")) == .corrected("être"))
    // Naming the auxiliary itself is not a claim about a verb.
    #expect(rule(fact("auxiliary", "avoir", "être")) == .unverifiable)
    // An agreement or form fact whose value is a bare auxiliary is an auxiliary claim.
    #expect(rule(fact("agreement", "boire", "être")) == .corrected("avoir"))
  }

  /// A verb used only in the pronominal form takes être, even when the fact names its bare infinitive or
  /// its participle ("méfier", "évanouie"). Débrouiller and balader also take avoir with an object
  /// ("débrouiller un fil", "balader son chien"), so either auxiliary stands for them.
  @Test func pronominalVerbsTakeEtreUnderTheirBareInfinitive() {
    #expect(rule(fact("auxiliary", "méfier", "être")) == .confirmed)
    #expect(rule(fact("auxiliary", "évanouie", "être")) == .confirmed)
    #expect(rule(fact("auxiliary", "envoler", "avoir")) == .corrected("être"))
    #expect(rule(fact("auxiliary", "débrouiller", "être")) == .confirmed)
    #expect(rule(fact("auxiliary", "balader", "avoir")) == .confirmed)
    #expect(rule(fact("agreement", "évanouir", "évanouie")) == .confirmed)
    // A verb with an everyday non-reflexive use keeps avoir.
    #expect(rule(fact("auxiliary", "laver", "être")) == .corrected("avoir"))
  }

  private func screen(_ input: String, corrected: String, _ mistakes: [Mistake]) -> CheckPresentation {
    let (checked, report) = AnswerChecker.check(CheckResult(corrected: corrected, mistakes: mistakes), lexicon: lex)
    return CheckPresentation(input: input, checked: checked, report: report, lexicon: lex)
  }

  private func cards(_ p: CheckPresentation) -> [String] { p.cards.map { "\($0.wrong) -> \($0.right)" } }

  /// The fix to être on a pronominal verb stays on the screen with the model's fact checked; it is not
  /// turned down as if the verb took avoir.
  @Test func theFixToEtreOnAPronominalVerbStays() {
    let p = screen("Je m'ai débrouillé seul.", corrected: "Je me suis débrouillé seul.", [
      Mistake(span: "m'ai", type: "auxiliary", facts: [fact("auxiliary", "débrouiller", "être")], correction: "me suis", explanation: "Se débrouiller se conjugue avec être."),
    ])
    #expect(p.corrected == "Je me suis débrouillé seul.")
    #expect(cards(p) == ["m'ai -> me suis"])
    #expect(p.cards.first?.facts == [.init(text: "débrouiller takes être in the passé composé", status: .checked)])
    #expect(p.cards.first?.explanation == "Se débrouiller se conjugue avec être.")
    #expect(p.upheld.isEmpty)

    let q = screen("Elle s'a évanouie dans le train.", corrected: "Elle s'est évanouie dans le train.", [
      Mistake(span: "s'a", type: "auxiliary", facts: [fact("auxiliary", "évanouie", "être")], correction: "s'est", explanation: ""),
    ])
    #expect(q.corrected == "Elle s'est évanouie dans le train.")
    #expect(cards(q) == ["s'a -> s'est"])
    #expect(q.cards.first?.facts == [.init(text: "évanouie takes être in the passé composé", status: .checked)])
    #expect(q.upheld.isEmpty)
  }

  /// A verb used reflexively in the sentence ("je me suis couché") takes être there, even when the fact
  /// names its bare infinitive and the verb takes avoir on its own ("coucher un enfant").
  @Test func aReflexiveUseTakesEtreWhenTheFactNamesTheBareInfinitive() {
    let p = screen("Je m'ai couché tard.", corrected: "Je me suis couché tard.", [
      Mistake(span: "m'ai", type: "auxiliary", facts: [fact("auxiliary", "coucher", "être")], correction: "me suis", explanation: "Se coucher se conjugue avec être."),
    ])
    #expect(p.corrected == "Je me suis couché tard.")
    #expect(cards(p) == ["m'ai -> me suis"])
    #expect(p.cards.first?.facts == [.init(text: "coucher takes être in the passé composé", status: .checked)])
    #expect(p.cards.first?.explanation == "Se coucher se conjugue avec être.")
    #expect(p.upheld.isEmpty)

    // The other way, the model's avoir is corrected and the learner's right words stay.
    let q = screen("Il s'est couché tard.", corrected: "Il s'a couché tard.", [
      Mistake(span: "s'est", type: "auxiliary", facts: [fact("auxiliary", "coucher", "avoir")], correction: "s'a", explanation: ""),
    ])
    #expect(q.corrected == "Il s'est couché tard.")
    #expect(q.isClean)
    #expect(q.upheld.map(\.fact) == [.init(text: "coucher takes être in the passé composé", status: .corrected(modelSaid: "avoir"))])

    // An object pronoun is not reflexive: "il m'a vu" keeps avoir.
    let r = screen("Il m'a vu au parc.", corrected: "Il m'est vu au parc.", [
      Mistake(span: "m'a", type: "auxiliary", facts: [fact("auxiliary", "voir", "être")], correction: "m'est", explanation: ""),
    ])
    #expect(r.corrected == "Il m'a vu au parc.")
    #expect(r.isClean)

    // In text alone, "se" before the verb makes the claim about the reflexive verb.
    let owner = mistake([fact("auxiliary", "lever", "être")])
    let (text, records) = AnswerChecker.checkExplanation("Se lever se conjugue avec être.", mistake: 0, about: owner, lexicon: lex)
    #expect(text == "Se lever se conjugue avec être.")
    #expect(records.map(\.status) == [.confirmed])
    let (plain, _) = AnswerChecker.checkExplanation("Lever se conjugue avec être.", mistake: 0, about: owner, lexicon: lex)
    #expect(plain == "Lever se conjugue avec avoir.")
  }

  /// "lui" after "à" is the pronoun, not luire's participle: "à lui" never reads as avoir and a
  /// participle, and no fact about luire is put on a change next to it.
  @Test func pronounsAreNotReadAsParticiples() {
    let p = screen("Ce sac est à lui.", corrected: "Ce sac est a lui.", [
      Mistake(span: "à lui", type: "other", facts: [], correction: "a lui", explanation: ""),
    ])
    #expect(p.corrected == "Ce sac est à lui.")
    #expect(p.isClean)

    let q = screen("Le facteur est entré chez lui.", corrected: "Le facteur a entré chez lui.", [])
    #expect(!q.cards.flatMap(\.facts).contains { $0.text.contains("luire") }, "\(q.cards.map(\.facts))")
  }

  /// Savoir's conditionnel and futur are read as savoir's: after "si" with a présent, "saurions" →
  /// "saurons" (conditionnel to futur) is the tense the sentence calls for and stays; and "saurais"
  /// is no imparfait, so it doesn't make "sais" → "savais" look called for.
  @Test func savoirsTensesAreReadAsSavoirs() {
    let p = screen("Si elle répond, nous saurions la vérité.", corrected: "Si elle répond, nous saurons la vérité.", [
      Mistake(span: "saurions", type: "form", facts: [], correction: "saurons", explanation: ""),
    ])
    #expect(p.corrected == "Si elle répond, nous saurons la vérité.")
    #expect(cards(p) == ["saurions -> saurons"])

    let q = screen("Je sais que tu saurais la réparer.", corrected: "Je savais que tu saurais la réparer.", [])
    #expect(q.corrected == "Je sais que tu saurais la réparer.")
    #expect(q.isClean)
  }

  /// The check reads "quelqu'un" as "quelqu'" and "un"; both are known words, so a fix that writes it
  /// stays.
  @Test func aFixToQuelquUnStays() {
    let p = screen("J'ai vu quelqun dans le jardin.", corrected: "J'ai vu quelqu'un dans le jardin.", [
      Mistake(span: "quelqun", type: "other", facts: [], correction: "quelqu'un", explanation: ""),
    ])
    #expect(p.corrected == "J'ai vu quelqu'un dans le jardin.")
    #expect(cards(p) == ["quelqun -> quelqu'un"])
  }

  /// An adjective is ruled on as one when the stated form is one of its forms, even when a verb that
  /// takes avoir has a participle spelt the same way (parfait from parfaire, déçu from décevoir).
  @Test func anAdjectiveIsRuledOnAsAnAdjective() {
    #expect(rule(fact("agreement", "parfait", "parfaite")) == .confirmed)
    #expect(rule(fact("agreement", "déçu", "déçues")) == .confirmed)
    // A form that is not one of the adjective's is still ruled on as the participle.
    #expect(rule(fact("agreement", "parfait", "parfaire")) == .contradicted)
    // Named by its infinitive, the verb keeps the participle rule.
    #expect(rule(fact("agreement", "décevoir", "déçues")) == .unverifiable)

    let p = screen("Elle est parfait.", corrected: "Elle est parfaite.", [
      Mistake(span: "parfait", type: "agreement", facts: [fact("agreement", "parfait", "parfaite")], correction: "parfaite", explanation: ""),
    ])
    #expect(cards(p) == ["parfait -> parfaite"])
    #expect(p.cards.first?.facts == [.init(text: "parfait: parfaite", status: .checked)])
  }

  /// In a heard line, an adjective or a noun keeps its own word in an agreement fact even when a verb has
  /// the same spelling in a simple tense ("contente", contenter; "célèbre", célébrer), so the agreement
  /// is checked as the adjective's. A stated participle still makes the fact about the verb.
  @Test func aHeardAdjectiveKeepsItsAgreementFact() {
    let facts = HeardFacts.prepare([
      fact("agreement", "contente", "contente"),
      fact("agreement", "célèbre", "célèbres"),
      fact("agreement", "arrive", "arrivée"),
    ], lexicon: lex)
    #expect(facts.map(\.word) == ["contente", "célèbre", "arriver"])

    let e = LineExplanation(meaning: "m", points: [], facts: [fact("agreement", "contente", "contente")])
    let (checked, report) = LineExplainer.check(e, line: "Elle est contente de sa journée.")
    #expect(checked.facts.map(\.word) == ["contente"])
    #expect(report.confirmed == 1)
  }

  @Test func verbsThatTakeEitherAuxiliaryAreNeverCorrected() {
    for verb in ["monter", "descendre", "rentrer"] {
      #expect(rule(fact("auxiliary", verb, "avoir")) == .confirmed)
      #expect(rule(fact("auxiliary", verb, "être")) == .confirmed)
    }
  }

  @Test func simpleTenseForms() {
    #expect(rule(fact("form", "finir", "nous finissez", tense: "présent", person: 4)) == .corrected("finissons"))
    #expect(rule(fact("form", "boire", "vous buvez", tense: "present", person: 5)) == .confirmed)
    #expect(rule(fact("form", "écrire", "j'écrivais", tense: "imparfait", person: 1)) == .confirmed)
    #expect(rule(fact("form", "vouloir", "que tu veuilles", tense: "subjonctif", person: 2)) == .confirmed)
    #expect(rule(fact("form", "vouloir", "que tu veux", tense: "subjonctif", person: 2)) == .corrected("veuilles"))
    // Without a person or a known tense there is nothing to compare.
    #expect(rule(fact("form", "boire", "buvez", tense: "present", person: 0)) == .unverifiable)
    #expect(rule(fact("form", "boire", "buvez", tense: "plus-que-parfait", person: 5)) == .unverifiable)
  }

  @Test func passeComposeForms() {
    #expect(rule(fact("form", "boire", "j'ai buvé", tense: "passé composé", person: 1)) == .corrected("ai bu"))
    #expect(rule(fact("form", "boire", "ai bu", tense: "passé composé", person: 1)) == .confirmed)
    // With être the participle agrees with a subject the fact does not name: any agreed form passes,
    // and a wrong one has no single correction, so it is dropped.
    #expect(rule(fact("form", "entrer", "elle est entrée", tense: "passé composé", person: 3)) == .confirmed)
    #expect(rule(fact("form", "entrer", "il a entré", tense: "passé composé", person: 3)) == .contradicted)
    #expect(rule(fact("form", "monter", "a monté", tense: "passé composé", person: 3)) == .confirmed)
    #expect(rule(fact("form", "monter", "est montée", tense: "passé composé", person: 3)) == .confirmed)
  }

  @Test func participleAgreement() {
    #expect(rule(fact("agreement", "mourir", "morte")) == .confirmed)
    #expect(rule(fact("agreement", "entrer", "entrés")) == .confirmed)
    #expect(rule(fact("agreement", "entrer", "entrer")) == .contradicted)
    #expect(rule(fact("agreement", "écrire", "écrit")) == .confirmed)
    // With avoir the participle may agree with a direct object placed before it: not checkable here.
    #expect(rule(fact("agreement", "écrire", "écrites")) == .unverifiable)
    #expect(rule(fact("agreement", "heureux", "heureuses")) == .confirmed)
    #expect(rule(fact("agreement", "heureux", "heureuxe")) == .contradicted)
    // A gender value on an agreement fact is a gender claim.
    #expect(rule(fact("agreement", "chanson", "masculin")) == .corrected("féminin"))
  }

  private func mistake(_ facts: [GrammarFact], span: String = "", correction: String = "") -> Mistake {
    Mistake(span: span, type: "other", facts: facts, correction: correction, explanation: "")
  }

  @Test func explanationClaims() {
    let both = mistake([fact("gender", "lune", "masculin"), fact("auxiliary", "mourir", "avoir")])
    let (text, records) = AnswerChecker.checkExplanation("Le mot lune est masculin, and mourir se conjugue avec avoir.", mistake: 0, about: both, lexicon: lex)
    #expect(text == "Le mot lune est féminin, and mourir se conjugue avec être.")
    #expect(records.map(\.status) == [.corrected, .corrected])
    let (english, _) = AnswerChecker.checkExplanation("'Jardin' is feminine here.", mistake: 0, about: mistake([], span: "la jardin", correction: "le jardin"), lexicon: lex)
    #expect(english == "'Jardin' is masculine here.")
    let (either, eitherRecords) = AnswerChecker.checkExplanation("Monter uses avoir with an object.", mistake: 0, about: mistake([], span: "est monté"), lexicon: lex)
    #expect(either == "Monter uses avoir with an object.")
    #expect(eitherRecords.map(\.status) == [.confirmed])
  }

  @Test func explanationClaimsAboutOtherWordsAreLeftAlone() {
    let owner = mistake([fact("gender", "cahiers", "masculin")], span: "les cahiers")
    let text = "Cahiers is feminine, so the article is feminine."
    let (out, records) = AnswerChecker.checkExplanation(text, mistake: 0, about: owner, lexicon: lex)
    #expect(out == "Cahiers is masculine, so the article is feminine.")
    #expect(records.count == 1)
  }

  @Test func wholeAnswer() {
    let answer = CheckResult(
      corrected: "Elle est morte et nous finissons la chanson.",
      mistakes: [
        Mistake(span: "a mort", type: "auxiliary", facts: [fact("auxiliary", "mourir", "avoir"), fact("agreement", "mourir", "mourir")], correction: "est morte", explanation: "Mourir takes être."),
        Mistake(span: "le chanson", type: "gender", facts: [fact("gender", "chanson", "féminin"), fact("gender", "zzzz", "m")], correction: "la chanson", explanation: "Le mot chanson est masculin."),
      ]
    )
    let (checked, report) = AnswerChecker.check(answer, lexicon: lex)
    // The model's sentence and corrections are kept; only the facts change.
    #expect(checked.corrected == answer.corrected)
    #expect(checked.mistakes.map(\.correction) == ["est morte", "la chanson"])
    #expect(checked.mistakes[0].facts.map(\.value) == ["être"])
    #expect(checked.mistakes[1].facts.map(\.value) == ["féminin", "m"])
    #expect(checked.mistakes[1].explanation == "Le mot chanson est féminin.")
    #expect(report.chip == .correctedByDictionary)
    #expect((report.confirmed, report.corrected, report.dropped, report.unverified) == (2, 2, 1, 1))
    #expect(report.status(mistake: 1, fact: 1)?.status == .unverified)
    #expect(report.status(mistake: 0, fact: 0)?.dictionary == "être")

    let clean = CheckResult(corrected: "Le soleil.", mistakes: [Mistake(span: "la soleil", type: "gender", facts: [fact("gender", "soleil", "masculin")], correction: "le soleil", explanation: "")])
    #expect(AnswerChecker.check(clean, lexicon: lex).report.chip == .checked)
    #expect(AnswerChecker.check(CheckResult(corrected: "Bonjour.", mistakes: []), lexicon: lex).report.chip == .unchecked)
  }
}

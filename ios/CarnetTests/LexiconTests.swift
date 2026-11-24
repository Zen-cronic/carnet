import Testing
@testable import Carnet

@Suite("Lexicon and fact checks")
struct LexiconTests {
  let lex = Lexicon.shared

  @Test func nounGender() {
    #expect(lex.lookupNoun("problème")?.gender == "m")
    #expect(lex.lookupNoun("la maison")?.gender == "f")
    #expect(lex.lookupNoun("voitures")?.lemma == "voiture")
    #expect(lex.lookupNoun("zzzz") == nil)
  }

  @Test func knowsEveryFormOfAWord() {
    #expect(lex.lemmas(of: "fenêtres") == ["fenêtre"])
    #expect(lex.lemmas(of: "ouvrent").contains("ouvrir"))
    #expect(lex.lemmas(of: "observées").contains("observer"))
    #expect(lex.lemmas(of: "regardant").contains("regarder"))
    #expect(lex.lemmas(of: "bleues").contains("bleu"))
    #expect(lex.lemmas(of: "Chez") == ["chez"])
    #expect(lex.lemmas(of: "cette") == ["ce"])
    #expect(lex.knows("2026"))
    #expect(!lex.knows("fenétre"))
    #expect(!lex.knows("chéz"))
    #expect(Lexicon.isClosedClass("l'"))
    #expect(!Lexicon.isClosedClass("fenêtre"))
  }

  @Test func knowsTheSmallWordsTheTokenizerSplitsOff() {
    // "quelqu'un" is read as "quelqu'" and "un", "presqu'île" as "presqu'" and "île".
    for word in ["quelqu'", "chacun", "chacune", "presque", "presqu'", "quoique", "quoiqu'"] {
      #expect(lex.knows(word), "\(word)")
      #expect(Lexicon.isClosedClass(word), "\(word)")
    }
  }

  @Test func savoirsFormsBelongToSavoirAlone() {
    // Lexique files savoir's futur and conditionnel under "saurer" (to smoke herring) as well; the
    // dictionary leaves that lemma out, so these forms have one verb.
    for form in ["saurions", "saurons", "saurez", "sauriez", "saurais", "saurait", "sauraient"] {
      #expect(lex.lemmas(of: form) == ["savoir"], "\(form)")
      #expect(HeardFacts.infinitiveForForm[form] == "savoir", "\(form)")
    }
    #expect(lex.verbs["saurer"] == nil)
    #expect(lex.tenses(of: "saurions", verb: "savoir") == [.conditionnel])
    // Of two verbs that share a form, the dictionary knows which is the more frequent.
    #expect(lex.mostFrequent(of: ["parer", "parier"]) == "parier")
    #expect(lex.mostFrequent(of: ["taire", "tuer"]) == "tuer")
  }

  @Test func pronounsAreNeverParticiples() {
    // "lui" is spelt like luire's participle and "tu" like taire's; as pronouns they are neither.
    #expect(!lex.isPastParticiple("lui"))
    #expect(lex.verb(forParticiple: "lui") == nil)
    #expect(!lex.isPastParticiple("tu"))
    #expect(lex.verb(forParticiple: "tu") == nil)
    #expect(lex.agreements(of: "lui").isEmpty)
    // Participles that are not small grammar words still read as participles.
    #expect(lex.isPastParticiple("lu"))
    #expect(lex.verb(forParticiple: "tuées") == "tuer")
    #expect(!lex.agreements(of: "venues").isEmpty)
  }

  @Test func auxiliaries() {
    #expect(lex.auxiliary(of: "aller") == "être")
    #expect(lex.auxiliary(of: "manger") == "avoir")
    #expect(lex.auxiliary(of: "se lever") == "être")
    // A verb used only in the pronominal form takes être under its bare infinitive too; débrouiller
    // also has a transitive use with avoir ("débrouiller un fil").
    #expect(lex.auxiliary(of: "évanouir") == "être")
    #expect(lex.auxiliary(of: "méfier") == "être")
    #expect(lex.auxiliary(of: "débrouiller") == "both")
  }

  @Test func conjugation() {
    #expect(lex.conjugate("faire", tense: .present, person: 5)?.form == "faites")
    #expect(lex.conjugate("lire", tense: .conditionnel, person: 1)?.form == "lirais")
    #expect(lex.conjugate("aller", tense: .passeCompose, person: 1)?.form == "suis allé")
    #expect(lex.conjugate("manger", tense: .passeCompose, person: 3)?.form == "a mangé")
  }

  @Test func agreement() {
    #expect(Lexicon.agree(participle: "allé", auxiliary: "être", feminine: true, plural: true) == "allées")
    #expect(Lexicon.agree(participle: "pris", auxiliary: "être", feminine: false, plural: true) == "pris")
    #expect(Lexicon.agree(participle: "mangé", auxiliary: "avoir", feminine: true, plural: false) == "mangé")
  }

  @Test func conjugateToolReturnsTheWholeTable() {
    let t = ConjugateTool.table(for: "aller", lexicon: lex)
    #expect(t.contains("auxiliaire être"))
    #expect(t.contains("présent: je vais"))
    #expect(t.contains("allées"))
    #expect(ConjugateTool.table(for: "diser", lexicon: lex).contains("not in the dictionary"))
  }

  @Test func verifierFlagsWrongFacts() {
    let wrong = GrammarFact(kind: "gender", word: "problème", value: "féminin", tense: "", person: 0)
    #expect(FactVerifier.verify(wrong) == .corrected("masculin"))
    let right = GrammarFact(kind: "auxiliary", word: "aller", value: "être", tense: "", person: 0)
    #expect(FactVerifier.verify(right) == .confirmed)
    let form = GrammarFact(kind: "form", word: "faire", value: "vous faisez", tense: "present", person: 5)
    #expect(FactVerifier.verify(form) == .corrected("faites"))
  }
}

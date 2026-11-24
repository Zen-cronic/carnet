import Foundation

/// Turns the cloud model's plan into what is shown. Code decides everything the learner relies on:
/// - a focus item is kept only when its ref, rule and word are an item in the summary of the notebook
///   (and not one a review overturned);
/// - the counts shown come from the notebook, and the model's reason is kept only when every number in
///   it matches the notebook; otherwise code writes the reason;
/// - every grammar fact goes through the dictionary checker (`AnswerChecker`): confirmed facts are shown,
///   wrong ones are shown corrected, anything it can't check is left out;
/// - gender and auxiliary claims in the prose are ruled on the same way;
/// - practice sentences are exercises, not facts, but a sentence that pairs a noun with an article of the
///   other gender, or the item's verb with the other auxiliary, or that mentions family, illness or death,
///   is left out;
/// - the listening link must name a pack (and scene) on the phone.
enum PlanGate {
  static let maxItems = 5
  static let maxFacts = 2
  static let maxPractice = 3
  static let tcfSections = ["Compréhension orale", "Compréhension écrite", "Expression écrite", "Expression orale"]

  static func check(_ draft: PlanDraft, summary: PlanSummary, packs: [PlanPackOption], lexicon: Lexicon = .shared) -> (focus: [PlanFocus], tcf: PlanTask?, checks: PlanChecks) {
    var checks = PlanChecks()
    checks.itemsProposed = draft.focus.count
    var kept: [PlanFocus] = []
    var used = Set<String>()
    for d in draft.focus {
      guard let item = summary.item(ref: d.ref) else {
        checks.itemsDropped += 1
        checks.notes.append("dropped \(d.ref): not in the notebook")
        continue
      }
      guard matches(d, item, lexicon: lexicon) else {
        checks.itemsDropped += 1
        checks.notes.append("dropped \(d.ref): said \(d.rule) \(d.word), notebook has \(item.rule.rawValue) \(item.word)")
        continue
      }
      guard !item.overturned else {
        checks.itemsDropped += 1
        checks.notes.append("dropped \(d.ref): overturned")
        continue
      }
      guard used.insert(item.ref).inserted, kept.count < maxItems else {
        checks.itemsDropped += 1
        checks.notes.append("dropped \(d.ref): repeated or past \(maxItems)")
        continue
      }
      kept.append(focus(d, item, summary: summary, packs: packs, checks: &checks, lexicon: lexicon))
    }
    return (kept, task(draft.tcf, checks: &checks, lexicon: lexicon), checks)
  }

  /// The model's rule and word are the notebook item's (a plural or a conjugated form of the same word
  /// counts as the same word; an other fix is matched on its ref and rule only).
  static func matches(_ d: PlanDraft.Focus, _ item: PlanSummary.Item, lexicon: Lexicon) -> Bool {
    guard Lexicon.normalize(d.rule) == item.rule.rawValue else { return false }
    if item.rule == .other { return true }
    let w = Lexicon.normalize(d.word)
    if w == item.word { return true }
    if lexicon.lookupNoun(w)?.lemma == item.word { return true }
    if let verb = FactVerifier.resolveVerb(w, lexicon: lexicon), Lexicon.stripReflexive(verb).verb == item.word { return true }
    return lexicon.lemmas(of: w).contains(item.word)
  }

  static func focus(_ d: PlanDraft.Focus, _ item: PlanSummary.Item, summary: PlanSummary, packs: [PlanPackOption], checks: inout PlanChecks, lexicon: Lexicon) -> PlanFocus {
    // Counts: the model's number against the notebook's.
    if let count = d.count, count != item.count { checks.countsWrong += 1 }
    var why = d.why.trimmingCharacters(in: .whitespacesAndNewlines)
    var whyByCode = false
    let cited = citedCounts(in: why)
    checks.countsWrong += cited.filter { $0 != item.count }.count
    let allowed: Set<Int> = [item.count, item.lastSeenDaysAgo, PlanSummary.windowDays, summary.total]
    if why.isEmpty || why.count > 400 || cited.contains(where: { $0 != item.count }) || !numbers(in: why).isSubset(of: allowed) || bannedTopic(why) {
      why = codeWhy(item)
      whyByCode = true
      checks.whysRewritten += 1
      checks.notes.append("\(item.ref): reason rewritten by code")
    }
    let (checkedWhy, corrected) = checkClaims(why, lexicon: lexicon)
    why = checkedWhy
    checks.textClaimsCorrected += corrected

    let facts = self.facts(d.facts, item: item, checks: &checks, lexicon: lexicon)
    let practice = self.practice(d.practice, item: item, checks: &checks, lexicon: lexicon)
    let listen = self.listen(pack: d.pack, scene: d.scene, packs: packs, checks: &checks)
    let (wrong, right) = split(item.change)
    var title = LedgerMapping.clip(d.title, 80)
    if title.isEmpty || bannedTopic(title) { title = codeTitle(item) }
    let (checkedTitle, titleFixes) = checkClaims(title, lexicon: lexicon)
    checks.textClaimsCorrected += titleFixes
    return PlanFocus(
      ref: item.ref, rule: item.rule, word: item.word, title: checkedTitle, count: item.count,
      lastSeenDaysAgo: item.lastSeenDaysAgo, sources: item.sources, wrong: wrong, right: right,
      why: why, whyByCode: whyByCode, facts: facts, practice: practice, listen: listen
    )
  }

  // Facts

  static func facts(_ stated: [RefereeFact], item: PlanSummary.Item, checks: inout PlanChecks, lexicon: Lexicon) -> [PlanFact] {
    var out: [PlanFact] = []
    func add(_ fact: PlanFact) {
      guard out.count < maxFacts, !out.contains(where: { $0.text.lowercased() == fact.text.lowercased() }) else { return }
      out.append(fact)
    }
    if item.rule == .other {
      checks.factsLeftOut += stated.count
    } else {
      // Pronouns named as the word go; conjugated forms become infinitives (the "Why?" path's rule).
      let prepared = HeardFacts.prepare(stated.map(\.grammarFact), lexicon: lexicon)
      checks.factsLeftOut += stated.count - prepared.count
      let (checked, report) = AnswerChecker.check(
        CheckResult(corrected: "", mistakes: [Mistake(span: item.word, type: "other", facts: prepared, correction: item.word, explanation: "")]),
        lexicon: lexicon
      )
      checks.factsLeftOut += report.dropped
      for (i, fact) in checked.mistakes[0].facts.enumerated() {
        let record = report.status(mistake: 0, fact: i)
        guard about(fact.word, item: item, lexicon: lexicon) else {
          checks.factsLeftOut += 1
          continue
        }
        let line = CheckPresentation.factLine(fact, record: record)
        switch record?.status {
        case .confirmed:
          checks.factsConfirmed += 1
          add(PlanFact(kind: fact.kind, word: fact.word, value: fact.value, tense: fact.tense, person: fact.person, text: line.text, mark: .checked))
        case .corrected:
          checks.factsCorrected += 1
          let said = CheckPresentation.valueWord(kind: fact.kind, value: record?.stated ?? "")
          add(PlanFact(kind: fact.kind, word: fact.word, value: fact.value, tense: fact.tense, person: fact.person, text: line.text, mark: .corrected, modelSaid: said))
        default:
          checks.factsLeftOut += 1
        }
      }
    }
    if out.isEmpty, let looked = dictionaryFact(item, lexicon: lexicon) {
      checks.factsAdded += 1
      add(looked)
    }
    return out
  }

  /// A fact is about the item when its word is the item's word, or a form of it.
  static func about(_ word: String, item: PlanSummary.Item, lexicon: Lexicon) -> Bool {
    let w = Lexicon.normalize(word)
    if w == item.word || lexicon.lookupNoun(w)?.lemma == item.word { return true }
    if let verb = FactVerifier.resolveVerb(w, lexicon: lexicon) { return Lexicon.stripReflexive(verb).verb == item.word }
    return lexicon.adjectiveForms(of: w)?.contains(item.word) ?? false
  }

  /// The dictionary's own fact for a gender or auxiliary item.
  static func dictionaryFact(_ item: PlanSummary.Item, lexicon: Lexicon) -> PlanFact? {
    switch item.rule {
    case .gender:
      guard let noun = lexicon.lookupNoun(item.word), noun.gender != "mf" else { return nil }
      let value = FactVerifier.genderWord(noun.gender)
      return PlanFact(kind: "gender", word: noun.lemma, value: value, tense: "", person: 0, text: CheckPresentation.claim(kind: "gender", word: noun.lemma, value: value), mark: .fromDictionary)
    case .auxiliary:
      guard let aux = lexicon.auxiliary(of: item.word), aux != "both" else { return nil }
      return PlanFact(kind: "auxiliary", word: item.word, value: aux, tense: "", person: 0, text: CheckPresentation.claim(kind: "auxiliary", word: item.word, value: aux), mark: .fromDictionary)
    default:
      return nil
    }
  }

  /// Gender and auxiliary claims in free text, about any word in it, ruled on by the dictionary. Returns
  /// the text with wrong claims corrected and how many were corrected.
  static func checkClaims(_ text: String, lexicon: Lexicon) -> (String, Int) {
    guard !text.isEmpty else { return (text, 0) }
    let owner = Mistake(span: text, type: "other", facts: [], correction: "", explanation: text)
    let (fixed, records) = AnswerChecker.checkExplanation(text, mistake: 0, about: owner, lexicon: lexicon)
    return (fixed, records.filter { $0.status == .corrected }.count)
  }

  // Counts

  private static let numberWords: [String: Int] = [
    "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
    "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirty": 30,
  ]
  private static let multiples: [String: Int] = ["once": 1, "twice": 2, "thrice": 3]

  /// Counts of mistakes the text cites: "3 times", "three times", "twice", "3 fois".
  static func citedCounts(in text: String) -> [Int] {
    let words = Lexicon.normalize(text).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    var out: [Int] = []
    for (i, w) in words.enumerated() {
      if let n = multiples[w] { out.append(n); continue }
      guard i + 1 < words.count, ["time", "times", "fois"].contains(words[i + 1]) else { continue }
      if let n = Int(w) ?? numberWords[w] { out.append(n) }
    }
    return out
  }

  /// Every number in the text, in digits or as an English word.
  static func numbers(in text: String) -> Set<Int> {
    let words = Lexicon.normalize(text).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    var out = Set<Int>()
    for (i, w) in words.enumerated() {
      if let n = Int(w) { out.insert(n) }
      else if let n = multiples[w] { out.insert(n) }
      else if let n = numberWords[w], w != "one" || (i + 1 < words.count && ["time", "day", "week"].contains(words[i + 1])) {
        // "one" alone is usually a pronoun ("this one"); it counts only before a unit.
        out.insert(n)
      }
    }
    return out
  }

  static func codeWhy(_ item: PlanSummary.Item) -> String {
    let times = item.count == 1 ? "once" : item.count == 2 ? "twice" : "\(item.count) times"
    let when = item.lastSeenDaysAgo == 0 ? "today" : item.lastSeenDaysAgo == 1 ? "yesterday" : "\(item.lastSeenDaysAgo) days ago"
    return "It came up \(times) in the last \(PlanSummary.windowDays) days, most recently \(when)."
  }

  static func codeTitle(_ item: PlanSummary.Item) -> String {
    item.rule == .other ? "Other fixes: \(item.word)" : "\(item.rule.title): \(item.word)"
  }

  static func split(_ change: String) -> (String, String) {
    guard let r = change.range(of: " → ") else { return ("", "") }
    let wrong = String(change[..<r.lowerBound]), right = String(change[r.upperBound...])
    return (wrong == "(missing)" ? "" : wrong, right == "(remove)" ? "" : right)
  }

  // Practice sentences

  static func practice(_ sentences: [String], item: PlanSummary.Item, checks: inout PlanChecks, lexicon: Lexicon) -> [String] {
    var out: [String] = []
    for raw in sentences {
      let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !s.isEmpty else { continue }
      if out.count >= maxPractice || s.count > 160 || bannedTopic(s) || out.contains(s)
        || articleClash(s, lexicon: lexicon) != nil || auxiliaryClash(s, item: item, lexicon: lexicon) {
        checks.practiceDropped += 1
        checks.notes.append("\(item.ref): practice left out: \(s.prefix(60))")
        continue
      }
      out.append(s)
    }
    return out
  }

  private static let masculine: Set<String> = ["le", "un", "ce", "cet", "du", "au"]
  private static let feminine: Set<String> = ["la", "une", "cette", "ma", "ta", "sa"]
  /// mon, ton, son go before any noun that starts with a vowel sound (mon amie), so only a consonant noun counts.
  private static let possessives: Set<String> = ["mon", "ton", "son"]
  private static let subjectPronouns: Set<String> = ["je", "j'", "tu", "il", "elle", "on", "nous", "vous", "ils", "elles", "ne", "n'"]

  /// The first noun preceded by an article of the other gender ("une ordinateur"), if any.
  static func articleClash(_ sentence: String, lexicon: Lexicon) -> String? {
    let tokens = Tokenizer.tokens(sentence).map(\.key)
    for i in tokens.indices.dropLast() {
      let det = tokens[i]
      let isMasc = masculine.contains(det) || possessives.contains(det)
      guard isMasc || feminine.contains(det) else { continue }
      let word = tokens[i + 1]
      // A pronoun object ("je la prends") is followed by a verb, not a noun.
      // Singular nouns only: "les" is not in either list, and a plural after "le" is not a gender claim.
      guard let noun = lexicon.lookupNoun(word), noun.lemma == word, noun.gender != "mf" else { continue }
      if possessives.contains(det), let first = word.first, "aeiouyhâàéèêîïôûœ".contains(first) { continue }
      // After a subject pronoun, le and la are object pronouns before a verb ("il le ferme"), not articles.
      if det == "le" || det == "la", i > 0, subjectPronouns.contains(tokens[i - 1]) { continue }
      if (noun.gender == "m") != isMasc { return "\(det) \(word)" }
    }
    return nil
  }

  private static let avoirForms: Set<String> = ["ai", "as", "a", "avons", "avez", "ont"]
  private static let etreForms: Set<String> = ["suis", "es", "est", "sommes", "êtes", "sont"]

  /// For an auxiliary item: the item's verb in the passé composé with the other auxiliary.
  static func auxiliaryClash(_ sentence: String, item: PlanSummary.Item, lexicon: Lexicon) -> Bool {
    guard item.rule == .auxiliary, let aux = lexicon.auxiliary(of: item.word), aux != "both" else { return false }
    let tokens = Tokenizer.tokens(sentence).map(\.key)
    for (i, t) in tokens.enumerated() where lexicon.verb(forParticiple: t) == item.word {
      // The auxiliary is just before the participle, or a word or two before ("ne suis pas arrivé").
      for back in 1 ... 3 where i - back >= 0 {
        let w = tokens[i - back]
        if avoirForms.contains(w) { return aux == "être" }
        if etreForms.contains(w) { return aux == "avoir" }
      }
    }
    return false
  }

  // Content

  private static let banned: Set<String> = [
    "mère", "père", "maman", "papa", "frère", "sœur", "soeur", "fils", "fille", "filles", "mari", "épouse", "femme",
    "enfant", "enfants", "bébé", "grand-mère", "grand-père", "grands-parents", "parents", "oncle", "tante", "cousin",
    "cousine", "neveu", "nièce", "famille", "mort", "morte", "morts", "mourir", "meurt", "décès", "décédé", "décédée",
    "funérailles", "enterrement", "cimetière", "malade", "maladie", "hôpital",
    "mother", "father", "mom", "dad", "brother", "sister", "daughter", "husband", "wife", "child", "children",
    "kid", "kids", "baby", "grandmother", "grandfather", "grandparents", "uncle", "aunt", "nephew",
    "niece", "family", "death", "dead", "die", "died", "dying", "funeral", "illness", "sick", "hospital",
  ]

  /// English "son" and "sons" are also French words (the possessive "son livre", "les sons" = sounds), so
  /// they count only after an English word that marks the family noun ("your son", "her sons", "her only
  /// son", "the eldest son", "she has a son"). Each word here is English only, never French; French "a"
  /// ("il a son vélo") counts only after "has", "have" or "had".
  private static let englishSon: Set<String> = ["son", "sons"]
  private static let beforeEnglishSon: Set<String> = [
    "my", "your", "his", "her", "our", "their", "the", "only", "eldest", "oldest", "youngest", "younger",
    "older", "elder", "little", "grown", "adult", "teenage", "newborn", "firstborn", "first",
  ]
  /// Number words mark the family noun only before the plural "sons" ("they had four sons"): "four" is
  /// French too (an oven), and "au four, son ami arrive" is about a friend.
  private static let beforeEnglishSons: Set<String> = ["two", "three", "four", "five", "seven", "eight", "nine", "ten", "several", "many"]
  private static let englishHave: Set<String> = ["has", "have", "had"]

  /// Family members, illness or death: never in a practice sentence or a task.
  static func bannedTopic(_ text: String) -> Bool {
    let words = Lexicon.normalize(text).split(whereSeparator: { !$0.isLetter && $0 != "-" }).map(String.init)
    if words.contains(where: { forms($0).contains(where: banned.contains) }) { return true }
    return words.indices.dropFirst().contains { i in
      guard englishSon.contains(words[i]) else { return false }
      if beforeEnglishSon.contains(words[i - 1]) { return true }
      if words[i] == "sons", beforeEnglishSons.contains(words[i - 1]) { return true }
      return i >= 2 && (words[i - 1] == "a" || words[i - 1] == "an") && englishHave.contains(words[i - 2])
    }
  }

  /// A word, the parts of a compound ("belle-sœur" → "sœur"), and each of them without a final "s" or
  /// "x" ("frères" → "frère", "neveux" → "neveu", "sisters" → "sister").
  private static func forms(_ word: String) -> [String] {
    let parts = word.contains("-") ? [word] + word.split(separator: "-").map(String.init) : [word]
    return parts.flatMap { p in p.count > 3 && (p.hasSuffix("s") || p.hasSuffix("x")) ? [p, String(p.dropLast())] : [p] }
  }

  // Listening and the TCF task

  static func listen(pack: String, scene: String, packs: [PlanPackOption], checks: inout PlanChecks) -> PlanListen? {
    guard let p = packs.first(where: { $0.pack == pack.trimmingCharacters(in: .whitespaces) }) else {
      if !pack.isEmpty || !packs.isEmpty { checks.listenLinksDropped += 1 }
      return nil
    }
    let s = p.scenes.first { $0.scene == scene.trimmingCharacters(in: .whitespaces) }
    return PlanListen(packID: p.pack, packTitle: p.title, sceneID: s?.scene, sceneTitle: s?.title)
  }

  static let standardTask = PlanTask(
    section: "Expression écrite",
    task: "Write a message of 60 to 120 words to a friend about your plans for Saturday: where you are going, when, and how you will get there.",
    tip: "Use the words from your focus items, and check each sentence on the Write tab.",
    byCode: true
  )

  static func task(_ t: PlanDraft.Task?, checks: inout PlanChecks, lexicon: Lexicon) -> PlanTask {
    guard let t else {
      checks.tcfReplaced = true
      return standardTask
    }
    let task = t.task.trimmingCharacters(in: .whitespacesAndNewlines)
    let tip = t.tip.trimmingCharacters(in: .whitespacesAndNewlines)
    guard tcfSections.contains(t.section), !task.isEmpty, task.count <= 500, tip.count <= 240,
          !bannedTopic(task), !bannedTopic(tip) else {
      checks.tcfReplaced = true
      checks.notes.append("tcf task replaced by code")
      return standardTask
    }
    let (checkedTask, a) = checkClaims(task, lexicon: lexicon)
    let (checkedTip, b) = checkClaims(tip, lexicon: lexicon)
    checks.textClaimsCorrected += a + b
    return PlanTask(section: t.section, task: checkedTask, tip: checkedTip, byCode: false)
  }
}

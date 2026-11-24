import Foundation

/// What code measures in a learner's task-2 questions: how many questions, which form each one uses,
/// *tu* or *vous*, and, for spoken text with word timings, pace and the longest pause.
/// No model is involved, so the same text always gives the same numbers.
enum QuestionForm: String, CaseIterable, Sendable {
  /// "Est-ce que vous acceptez les cartes ?"
  case estCeQue = "est_ce_que"
  /// "Acceptez-vous les cartes ?"
  case inversion
  /// "Vous acceptez les cartes ?" (only the question mark, or the rising tone, makes it a question)
  case intonation

  var label: String {
    switch self {
    case .estCeQue: "est-ce que"
    case .inversion: "inversion"
    case .intonation: "intonation"
    }
  }
}

enum Register: String, Sendable {
  case vous
  case tu
  /// Both in one question.
  case mixed
  /// Neither (a question with no "you" in it).
  case neither
}

struct MeasuredQuestion: Equatable, Sendable {
  let text: String
  let form: QuestionForm
  let register: Register
}

struct QuestionReport: Equatable, Sendable {
  let questions: [MeasuredQuestion]
  /// Sentences that aren't questions (no question mark, no est-ce que, no inversion at the start).
  let statements: [String]

  func count(_ form: QuestionForm) -> Int { questions.filter { $0.form == form }.count }

  /// Questions whose register is not the one the role-play asks for (mixed counts as wrong).
  func offRegister(expected: Register) -> [MeasuredQuestion] {
    questions.filter { $0.register != expected && $0.register != .neither }
  }

  func count(_ register: Register) -> Int { questions.filter { $0.register == register }.count }
}

enum QuestionMeasurer {
  static func measure(_ text: String, lexicon: Lexicon = .shared) -> QuestionReport {
    var questions: [MeasuredQuestion] = []
    var statements: [String] = []
    for sentence in sentences(text) {
      if let form = form(of: sentence, lexicon: lexicon) {
        questions.append(MeasuredQuestion(text: sentence, form: form, register: register(of: sentence)))
      } else {
        statements.append(sentence)
      }
    }
    return QuestionReport(questions: questions, statements: statements)
  }

  /// Splits on . ? ! and line breaks, keeping each sentence's own end mark.
  static func sentences(_ text: String) -> [String] {
    var out: [String] = []
    var current = ""
    func close() {
      let s = current.trimmingCharacters(in: .whitespacesAndNewlines)
      if s.rangeOfCharacter(from: .letters) != nil { out.append(s) }
      current = ""
    }
    for ch in text {
      if ch.isNewline {
        close()
        continue
      }
      current.append(ch)
      // An ellipsis doesn't end a sentence here, so "Et le prix… ?" stays one question.
      if "?!.".contains(ch), !current.hasSuffix("..") { close() }
    }
    close()
    return out
  }

  /// The question form, or nil for a sentence that isn't a question.
  /// A sentence counts as a question when it ends with "?", or uses est-ce que, or starts with an
  /// inversion: recognisers often end a spoken question with a full stop. A rising tone with no
  /// question mark can't be seen in text, so a plain statement with a full stop is not counted.
  static func form(of sentence: String, lexicon: Lexicon = .shared) -> QuestionForm? {
    let words = tokens(sentence)
    let endsWithQuestionMark = sentence.trimmingCharacters(in: .whitespaces).hasSuffix("?")
    if hasEstCeQue(words) { return .estCeQue }
    if hasInversion(sentence, words, lexicon: lexicon) { return .inversion }
    return endsWithQuestionMark ? .intonation : nil
  }

  static func register(of sentence: String) -> Register {
    let words = tokens(sentence)
    var tu = false
    var vous = false
    for (i, w) in words.enumerated() {
      // The "t" of "va-t-il" is only there for the sound.
      if tuWords.contains(w), !(w == "t" && i + 1 < words.count && ["il", "elle", "on"].contains(words[i + 1])) { tu = true }
      if vousWords.contains(w) {
        // "rendez-vous" is a noun, not "you".
        if w == "vous", i > 0, words[i - 1] == "rendez", hyphenated(sentence, "rendez", "vous") { continue }
        vous = true
      }
    }
    switch (tu, vous) {
    case (true, true): return .mixed
    case (true, false): return .tu
    case (false, true): return .vous
    default: return .neither
    }
  }

  // Words

  static let subjectPronouns: [String: Int] = ["je": 1, "j": 1, "tu": 2, "il": 3, "elle": 3, "on": 3, "nous": 4, "vous": 5, "ils": 6, "elles": 6]
  static let tuWords: Set<String> = ["tu", "te", "t", "toi", "ton", "ta", "tes"]
  static let vousWords: Set<String> = ["vous", "votre", "vos"]
  /// Words that can open a question before an inversion: "À quelle heure ouvrez-vous ?"
  static let questionWords: Set<String> = ["à", "de", "pour", "avec", "dans", "en", "par", "chez", "combien", "comment", "où", "quand", "pourquoi", "quel", "quelle", "quels", "quelles", "que", "qu", "qui", "quoi", "lequel", "laquelle", "lesquels", "lesquelles", "heure", "jour", "temps", "type", "genre", "sorte"]
  /// Imperatives of pronominal verbs look like an inversion ("Asseyez-vous.") but are not questions.
  static let imperatives: Set<String> = [
    "asseyez", "assieds", "dépêchez", "dépêche", "dépêchons", "taisez", "tais", "calmez", "calme", "amusez", "amuse",
    "reposez", "repose", "levez", "lève", "couchez", "couche", "souvenez", "souviens", "renseignez", "renseigne",
    "excusez", "excuse", "inscrivez", "inscris", "installez", "installe", "servez", "sers",
  ]

  /// Lower-case words, with elisions split ("qu'il" → "qu", "il") and hyphens split ("avez-vous" → "avez", "vous").
  static func tokens(_ text: String) -> [String] {
    Lexicon.normalize(text)
      .replacingOccurrences(of: "’", with: "'")
      .split { !($0.isLetter || $0.isNumber) }
      .map(String.init)
  }

  static func hasEstCeQue(_ words: [String]) -> Bool {
    guard words.count >= 3 else { return false }
    for i in 0 ..< words.count - 2 where words[i] == "est" && words[i + 1] == "ce" && (words[i + 2] == "que" || words[i + 2] == "qu") {
      return true
    }
    return false
  }

  /// Question words proper (not the prepositions and nouns that can come with them).
  static let interrogatives: Set<String> = ["combien", "comment", "où", "quand", "pourquoi", "quel", "quelle", "quels", "quelles", "que", "qu", "quoi", "lequel", "laquelle", "lesquels", "lesquelles"]

  /// The subject after the verb, near the start of the sentence:
  /// - a pronoun after its verb: "Avez-vous", "À quelle heure ouvrez-vous", "Le train part-il", "Va-t-il";
  /// - a noun after the verb, right after a question word: "Combien coûte la carte", "Où se trouve l'arrêt".
  /// Written with a hyphen, the pronoun pair counts unless the dictionary says the word is not that
  /// person's verb form; without a hyphen (as some speech models write it), the dictionary must confirm
  /// it, so "Vous avez" and "Le cours commence" never count.
  static func hasInversion(_ sentence: String, _ words: [String], lexicon: Lexicon) -> Bool {
    var i = 0
    var asked = false
    while i < words.count, questionWords.contains(words[i]) {
      if interrogatives.contains(words[i]) { asked = true }
      i += 1
    }
    let flat = Lexicon.normalize(sentence).replacingOccurrences(of: "’", with: "'")
    // A noun subject can sit between the question word and the inversion; look a few words ahead.
    let end = min(words.count - 1, i + 4)
    var j = i
    while j < end {
      let verb = words[j]
      var k = j + 1
      if words[k] == "t", k + 1 < words.count { k += 1 } // "va-t-il"
      if let person = subjectPronouns[words[k]], !(j == 0 && imperatives.contains(verb)) {
        // "Asseyez-vous." at the start of a sentence is an order, not a question.
        let pronoun = words[k]
        let hyphen = flat.contains("\(verb)-\(pronoun)") || flat.contains("\(verb)-t-\(pronoun)")
        // "un rendez-vous" is a noun.
        if verb == "rendez", pronoun == "vous", hyphen {
          j += 1
          continue
        }
        if isForm(verb, person: person, lexicon: lexicon) { return true }
        if hyphen, !lexicon.knows(verb), verb != "rendez", verb != "est" { return true }
      }
      j += 1
    }
    // "Combien coûte la carte ?": a third-person verb straight after the question word.
    if asked, i < words.count {
      var v = i
      if ["se", "s"].contains(words[v]), v + 1 < words.count { v += 1 }
      let verb = words[v]
      // Straight after "quel" comes its noun, even one a verb shares ("Quelle cuisine vous préférez ?",
      // cuisiner); of the verbs, only être goes there ("Quelle est la date ?").
      let afterQuel = v == i && i > 0 && ["quel", "quelle", "quels", "quelles"].contains(words[i - 1])
      let quelNoun = afterQuel && lexicon.lookupNoun(verb) != nil && !lexicon.lemmas(of: verb).contains("être")
      if !quelNoun, subjectPronouns[verb] == nil, isForm(verb, person: 3, lexicon: lexicon) || isForm(verb, person: 6, lexicon: lexicon) { return true }
    }
    return false
  }

  /// Whether `word` is a present, imperfect, future or conditional form for `person` of a verb the
  /// dictionary has.
  static func isForm(_ word: String, person: Int, lexicon: Lexicon) -> Bool {
    if extraForms[word]?.contains(person) == true { return true }
    for lemma in lexicon.lemmas(of: word) {
      for tense in [Lexicon.Tense.present, .imparfait, .futur, .conditionnel] {
        if let fact = lexicon.conjugate(lemma, tense: tense, person: person), Lexicon.normalize(fact.form) == word { return true }
      }
    }
    return false
  }

  /// Inverted forms the conjugation tables don't list.
  static let extraForms: [String: Set<Int>] = ["puis": [1], "faut": [3]]

  private static func hyphenated(_ sentence: String, _ a: String, _ b: String) -> Bool {
    Lexicon.normalize(sentence).contains("\(a)-\(b)")
  }
}

/// Speaking pace and the longest pause, from the word timings of one or more recordings.
struct SpeakingPace: Equatable, Sendable {
  let words: Int
  /// From the first word's start to the last word's end, summed over the recordings.
  let seconds: Double
  let wordsPerMinute: Int
  let longestPause: Double
  /// The word just before the longest pause.
  let pauseAfter: String?

  /// Nil without timings for at least two words: typed and keyboard-dictated text has none, and a pace
  /// is never guessed for it.
  init?(_ heard: [HeardWord]) {
    self.init(recordings: [heard])
  }

  /// Each recording keeps its own clock. The time between two recordings (the learner stopped the
  /// microphone and started it again) is neither speaking time nor a pause, so it counts as neither.
  init?(recordings: [[HeardWord]]) {
    // Punctuation the model writes as its own piece ("libre ?" gives "?") is not a word.
    let timed = recordings.map { words in
      words.filter { $0.end >= $0.start && $0.text.contains { $0.isLetter || $0.isNumber } }.sorted { $0.start < $1.start }
    }.filter { !$0.isEmpty }
    let count = timed.reduce(0) { $0 + $1.count }
    let span = timed.reduce(0.0) { $0 + ($1.last!.end - $1.first!.start) }
    guard count >= 2, span > 0 else { return nil }
    words = count
    seconds = span
    wordsPerMinute = Int((Double(count) / span * 60).rounded())
    var longest = 0.0
    var after: String?
    for recording in timed {
      for (a, b) in zip(recording, recording.dropFirst()) where b.start - a.end > longest {
        longest = b.start - a.end
        after = a.text
      }
    }
    longestPause = longest
    pauseAfter = after
  }
}

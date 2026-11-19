import Foundation

/// What the check screen shows for one answer, built from the checked answer and the dictionary report.
///
/// It quotes the learner's own text back with each changed span marked, gives one card per change,
/// and adds a card for any change in the corrected sentence that no mistake explains. Changes the
/// dictionary shows to be wrong are left out, and the learner's own words stay in the corrected
/// sentence there: a word the dictionary doesn't know written over one it does ("problème" →
/// "probléme"), an accent change to a form it doesn't know, and an unexplained swap of one word for
/// another ("voir" → "regarder"). Pure data: no SwiftUI, so tests can build it from a hand-written answer.
struct CheckPresentation: Equatable {
  /// A run of the learner's text: unchanged, or a marked change with the words that replace it.
  enum Run: Equatable {
    case text(String)
    /// `wrong` is struck through and `right` is written beside it. An empty `wrong` is a missing word.
    case change(wrong: String, right: String)
  }

  struct FactLine: Equatable {
    enum Status: Equatable {
      /// The dictionary agrees with what the model said.
      case checked
      /// The dictionary disagreed and its value is shown instead of the model's.
      case corrected(modelSaid: String)
      /// The dictionary disagreed with no single answer, so the claim was removed.
      case removed
      /// The dictionary cannot rule on it.
      case unchecked
      /// Looked up by the app for a change the model did not explain.
      case fromDictionary

      var isCorrection: Bool { if case .corrected = self { true } else { false } }
    }

    /// "lune is feminine", "mourir takes être".
    let text: String
    let status: Status
  }

  struct Card: Equatable, Identifiable {
    enum Source: Equatable {
      /// One of the mistakes the model listed.
      case model
      /// A change in the corrected sentence that no listed mistake covers.
      case diff
    }

    let id: Int
    let wrong: String
    let right: String
    /// The model's explanation after the dictionary check; nil for a change found only in the diff.
    let explanation: String?
    let facts: [FactLine]
    let source: Source
  }

  let runs: [Run]
  let cards: [Card]
  let corrected: String
  let chip: CheckReport.Chip

  var isClean: Bool { cards.isEmpty }

  /// One listed mistake after the dictionary check, located in the learner's text.
  private struct Listed {
    let span: String
    let correction: String
    let explanation: String
    let facts: [FactLine]
    let range: Range<String.Index>?
    /// The correction appears in the corrected sentence, so the card can quote it as written.
    let consistent: Bool
  }

  init(input: String, checked: CheckResult, report: CheckReport, lexicon: Lexicon = .shared) {
    let inputTokens = Tokenizer.tokens(input)
    // The learner's words go back where the model wrote a word the dictionary doesn't know.
    let repaired = Self.keepingKnownWords(input: input, inputTokens: inputTokens, corrected: checked.corrected, lexicon: lexicon)
    let correctedTokens = Tokenizer.tokens(repaired)
    let hunks = WordDiff.hunks(inputTokens.map(\.key), correctedTokens.map(\.key))

    // The listed mistakes the screen can show.
    var listed: [Listed] = []
    for (i, mistake) in checked.mistakes.enumerated() {
      // A correction that repeats the original words is not a mistake.
      guard Tokenizer.tokens(mistake.span).map(\.key) != Tokenizer.tokens(mistake.correction).map(\.key) else { continue }
      let range = Tokenizer.find(mistake.span, in: input)
      // A correction the learner already wrote in that place ("appelé" → "avons appelé" after "nous avons") is not a change.
      if let range, let already = Tokenizer.find(mistake.correction, in: input), already.overlaps(range) { continue }
      let correctionWords = Set(Tokenizer.tokens(mistake.correction).map(\.key))
      let spanWords = Set(Tokenizer.tokens(mistake.span).map(\.key))
      var facts = checked.mistakes[i].facts.enumerated().compactMap { j, fact -> FactLine? in
        // A verb form that is the learner's own wrong word ("tombé" for "tombé → tombée") reads as a contradiction.
        let k = Lexicon.normalize(fact.kind)
        if k == "form" || k == "agreement", let last = Tokenizer.tokens(fact.value).last?.key,
           spanWords.contains(last), !correctionWords.contains(last) { return nil }
        return Self.factLine(fact, record: report.status(mistake: i, fact: j))
      }
      for record in report.records where record.mistake == i && record.source == .explanation && record.status == .corrected {
        let line = FactLine(text: Self.claim(kind: record.kind, word: record.word, value: record.dictionary ?? record.stated), status: .corrected(modelSaid: Self.valueWord(kind: record.kind, value: record.stated)))
        if !facts.contains(where: { $0.text == line.text }) { facts.append(line) }
      }
      // Only facts the dictionary confirmed or corrected are shown. Unchecked and removed claims stay in the report.
      facts = facts.filter { $0.status == .checked || $0.status.isCorrection }
      let consistent = Tokenizer.find(mistake.correction, in: repaired) != nil
      listed.append(Listed(span: mistake.span, correction: mistake.correction, explanation: mistake.explanation, facts: facts, range: range, consistent: consistent))
    }

    // Each change in the corrected sentence is one card. Listed mistakes that touch it give it
    // their explanation and facts; a change no mistake touches gets what the dictionary can say.
    var cards: [(position: String.Index, card: Card)] = []
    var marks: [(range: Range<String.Index>, right: String)] = []
    // Changes that are left out, as the place in the corrected sentence and the learner's words for it.
    var reverts: [(range: Range<String.Index>, with: String)] = []
    var used = Set<Int>()
    for hunk in hunks {
      let wrongTokens = Array(inputTokens[hunk.old])
      let rightTokens = Array(correctedTokens[hunk.new])
      let wrong = Tokenizer.text(of: wrongTokens, in: input)
      let right = Tokenizer.text(of: rightTokens, in: repaired)
      let range: Range<String.Index>
      if let first = wrongTokens.first, let last = wrongTokens.last {
        range = first.range.lowerBound ..< last.range.upperBound
      } else {
        let at = hunk.old.lowerBound < inputTokens.count ? inputTokens[hunk.old.lowerBound].range.lowerBound : input.endIndex
        range = at ..< at
      }
      // A change nobody explains that swaps a word for a different one is a change of meaning, not a fix.
      let swapsWord = Self.swapsForAnotherWord(wrong: wrongTokens.map(\.key), right: rightTokens.map(\.key), lexicon: lexicon)
      func revert() {
        if let first = rightTokens.first, let last = rightTokens.last {
          reverts.append((first.range.lowerBound ..< last.range.upperBound, wrong))
        }
      }

      let touching = listed.indices.filter { k in
        guard !used.contains(k), let r = listed[k].range else { return false }
        return r.overlaps(range) || (range.isEmpty && (r.contains(range.lowerBound) || r.upperBound == range.lowerBound))
      }
      if touching.isEmpty {
        let context = Array(correctedTokens[hunk.new.upperBound...].prefix(3)).map(\.key)
        let fact = DiffExplainer.explain(wrong: wrongTokens.map(\.key), right: rightTokens.map(\.key), following: context, lexicon: lexicon)
        if fact == nil, swapsWord { revert(); continue }
        marks.append((range, right))
        cards.append((range.lowerBound, Card(id: 0, wrong: wrong, right: right, explanation: nil, facts: fact.map { [FactLine(text: $0, status: .fromDictionary)] } ?? [], source: .diff)))
        continue
      }
      used.formUnion(touching)
      let mistakes = touching.map { listed[$0] }
      var facts: [FactLine] = []
      for f in mistakes.flatMap(\.facts) where !facts.contains(where: { $0.text.lowercased() == f.text.lowercased() }) { facts.append(f) }
      // Quote the shortest listed mistake that matches the corrected sentence; otherwise the change itself.
      if facts.isEmpty {
        // The model gave no fact the dictionary could confirm; say what the dictionary knows about this change.
        let context = Array(correctedTokens[hunk.new.upperBound...].prefix(3)).map(\.key)
        if let fact = DiffExplainer.explain(wrong: wrongTokens.map(\.key), right: rightTokens.map(\.key), following: context, lexicon: lexicon) {
          facts.append(FactLine(text: fact, status: .fromDictionary))
        }
      }
      let quote = mistakes.filter(\.consistent).min { $0.span.count < $1.span.count }
      let explanation = mistakes.map(\.explanation).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
      if explanation == nil, facts.isEmpty, swapsWord { revert(); continue }
      marks.append((range, right))
      cards.append((range.lowerBound, Card(id: 0, wrong: quote?.span ?? wrong, right: quote?.correction ?? right, explanation: explanation, facts: facts, source: .model)))
    }

    // A listed mistake that touches no change is one the model's own corrected sentence did not make
    // (or a span that isn't in the text). Showing it would contradict the corrected sentence, so it is left out.

    var runs: [Run] = []
    var cursor = input.startIndex
    for edit in marks.sorted(by: { $0.range.lowerBound < $1.range.lowerBound }) where edit.range.lowerBound >= cursor {
      if cursor < edit.range.lowerBound { runs.append(.text(String(input[cursor ..< edit.range.lowerBound]))) }
      let wrong = String(input[edit.range])
      // "l'heure" → "une heure": the elided word had no space after it, the replacement needs one.
      let elided = wrong.hasSuffix("'") || wrong.hasSuffix("’")
      let needsSpace = elided && !(edit.right.hasSuffix("'") || edit.right.hasSuffix("’")) && edit.range.upperBound < input.endIndex && !input[edit.range.upperBound].isWhitespace
      runs.append(.change(wrong: wrong, right: needsSpace ? edit.right + " " : edit.right))
      cursor = edit.range.upperBound
    }
    if cursor < input.endIndex { runs.append(.text(String(input[cursor...]))) }

    self.runs = runs
    // Cards follow the order of the sentence.
    self.cards = cards.enumerated().sorted { ($0.element.position, $0.offset) < ($1.element.position, $1.offset) }.enumerated().map { n, item in
      let c = item.element.card
      return Card(id: n, wrong: c.wrong, right: c.right, explanation: c.explanation, facts: c.facts, source: c.source)
    }
    corrected = Self.replacing(reverts, in: repaired)
    // The verdict follows what the learner can see: "Corrected by dictionary" only when a corrected
    // fact is on a card shown here, never for one on a mistake that was left out.
    let shown = self.cards.flatMap(\.facts)
    if shown.contains(where: { $0.status.isCorrection }) {
      chip = .correctedByDictionary
    } else if shown.contains(where: { $0.status == .checked || $0.status == .fromDictionary }) || report.confirmed > 0 {
      chip = .checked
    } else {
      chip = .unchecked
    }
  }

  /// The corrected sentence with the learner's words put back wherever the model wrote a word the
  /// dictionary doesn't know over one it does, or changed only an accent to a form it doesn't know.
  static func keepingKnownWords(input: String, inputTokens: [Tokenizer.Token], corrected: String, lexicon: Lexicon) -> String {
    let correctedTokens = Tokenizer.tokens(corrected)
    var edits: [(range: Range<String.Index>, with: String)] = []
    for hunk in WordDiff.hunks(inputTokens.map(\.key), correctedTokens.map(\.key)) where !hunk.old.isEmpty && !hunk.new.isEmpty {
      let wrong = Array(inputTokens[hunk.old])
      let right = Array(correctedTokens[hunk.new])
      if wrong.count == right.count {
        // Word for word ("la problème" → "le probléme"): keep the fixes, put back the unknown words.
        for (w, r) in zip(wrong, right) where w.key != r.key && !lexicon.knows(r.key) {
          if lexicon.knows(w.key) || isAccentOnly(w.key, r.key) { edits.append((r.range, w.text)) }
        }
      } else if wrong.allSatisfy({ lexicon.knows($0.key) }), right.contains(where: { !lexicon.knows($0.key) }),
                let first = right.first, let last = right.last {
        edits.append((first.range.lowerBound ..< last.range.upperBound, Tokenizer.text(of: wrong, in: input)))
      }
    }
    return replacing(edits, in: corrected)
  }

  /// Whether two words differ only in accents ("fenêtre", "fenétre").
  static func isAccentOnly(_ a: String, _ b: String) -> Bool {
    a != b && a.folding(options: .diacriticInsensitive, locale: nil) == b.folding(options: .diacriticInsensitive, locale: nil)
  }

  /// Whether a change drops a word the dictionary knows and brings in a different noun, adjective or
  /// verb, not another form of the same one: "allé voir" → "regardé", "à" → "a", but not "mange" →
  /// "mangé", "la" → "le", or a word added where nothing was.
  static func swapsForAnotherWord(wrong: [String], right: [String], lexicon: Lexicon) -> Bool {
    guard !wrong.isEmpty, !right.isEmpty, wrong.allSatisfy({ lexicon.knows($0) }) else { return false }
    let wrongLemmas = wrong.map { lexicon.lemmas(of: $0) }
    let rightLemmas = right.map { lexicon.lemmas(of: $0) }
    let allWrong = wrongLemmas.reduce(into: Set<String>()) { $0.formUnion($1) }
    let allRight = rightLemmas.reduce(into: Set<String>()) { $0.formUnion($1) }
    let dropsAWord = wrongLemmas.contains { $0.isDisjoint(with: allRight) }
    let bringsAWord = zip(right, rightLemmas).contains { word, lemmas in
      !Lexicon.isClosedClass(word) && !lemmas.isEmpty && lemmas.isDisjoint(with: allWrong)
    }
    return dropsAWord && bringsAWord
  }

  /// `text` with each range replaced, keeping the spacing right around an elision ("une heure" → "l'heure").
  static func replacing(_ edits: [(range: Range<String.Index>, with: String)], in text: String) -> String {
    guard !edits.isEmpty else { return text }
    func isApostrophe(_ c: Character?) -> Bool { c == "'" || c == "’" }
    var out = ""
    var cursor = text.startIndex
    for edit in edits.sorted(by: { $0.range.lowerBound < $1.range.lowerBound }) where edit.range.lowerBound >= cursor {
      out += text[cursor ..< edit.range.lowerBound]
      out += edit.with
      cursor = edit.range.upperBound
      let wasElided = isApostrophe(text[edit.range].last)
      let isElided = isApostrophe(edit.with.last)
      if isElided, !wasElided {
        while cursor < text.endIndex, text[cursor] == " " { cursor = text.index(after: cursor) }
      } else if wasElided, !isElided, cursor < text.endIndex, !text[cursor].isWhitespace {
        out += " "
      }
    }
    out += text[cursor...]
    return out
  }

  static func factLine(_ fact: GrammarFact, record: FactCheckRecord?) -> FactLine {
    let text = claim(kind: fact.kind, word: fact.word, value: fact.value, tense: fact.tense)
    switch record?.status {
    case .confirmed: return FactLine(text: text, status: .checked)
    case .corrected: return FactLine(text: text, status: .corrected(modelSaid: valueWord(kind: fact.kind, value: record?.stated ?? "")))
    case .dropped: return FactLine(text: text, status: .removed)
    case .unverified, .none: return FactLine(text: text, status: .unchecked)
    }
  }

  /// One plain sentence for a grammar fact: "lune is feminine", "mourir takes être", "venir: veniez".
  static func claim(kind: String, word: String, value: String, tense: String = "") -> String {
    let k = Lexicon.normalize(kind)
    let v = valueWord(kind: kind, value: value)
    if k == "gender" || FactVerifier.statedGender(value) != nil { return "\(word) is \(v)" }
    if k == "auxiliary" || ["être", "etre", "avoir"].contains(Lexicon.normalize(value)) { return "\(word) takes \(v) in the passé composé" }
    let tenseText = tense.isEmpty ? "" : " (\(tense))"
    return "\(word): \(v)\(tenseText)"
  }

  /// The English word for a gender value; other values unchanged.
  static func valueWord(kind: String, value: String) -> String {
    switch FactVerifier.statedGender(value) {
    case "m": "masculine"
    case "f": "feminine"
    default: FactVerifier.statedAuxiliary(value) ?? value
    }
  }
}

/// Words of a text with their place in it, compared without case, accents kept.
enum Tokenizer {
  struct Token: Equatable {
    let text: String
    let key: String
    let range: Range<String.Index>
  }

  /// Splits on spaces and keeps elisions apart ("j'ai" → "j'", "ai") so "j'ai" against "je suis" diffs by word.
  static func tokens(_ text: String) -> [Token] {
    var out: [Token] = []
    var start: String.Index?
    func close(_ end: String.Index) {
      guard var s = start else { return }
      start = nil
      // The token's range leaves out punctuation at either end ("garage." covers "garage").
      var e = end
      while s < e, isEdgePunctuation(text[s]) { s = text.index(after: s) }
      while s < e, isEdgePunctuation(text[text.index(before: e)]) { e = text.index(before: e) }
      guard s < e else { return }
      let piece = String(text[s ..< e])
      // "sœur" and "soeur" are the same word typed two ways; neither is a change.
      let key = Lexicon.normalize(piece).replacingOccurrences(of: "œ", with: "oe").replacingOccurrences(of: "æ", with: "ae")
      if !key.isEmpty { out.append(Token(text: piece, key: key, range: s ..< e)) }
      start = nil
    }
    var i = text.startIndex
    while i < text.endIndex {
      let c = text[i]
      let next = text.index(after: i)
      if c.isWhitespace {
        close(i)
      } else {
        if start == nil { start = i }
        if c == "'" || c == "’" {
          close(next)
        }
      }
      i = next
    }
    close(text.endIndex)
    // Drop tokens that are only punctuation (a lone comma or dash).
    return out.filter { $0.key.contains(where: \.isLetter) || $0.key.contains(where: \.isNumber) }
  }

  private static func isEdgePunctuation(_ c: Character) -> Bool {
    guard c != "'", c != "’", c != "-" else { return false }
    return c.unicodeScalars.allSatisfy { CharacterSet.punctuationCharacters.contains($0) || CharacterSet.symbols.contains($0) }
  }

  /// The original words a run of tokens covers.
  static func text(of tokens: [Token], in source: String) -> String {
    guard let first = tokens.first, let last = tokens.last else { return "" }
    return String(source[first.range.lowerBound ..< last.range.upperBound])
  }

  /// The range of `phrase` in `text`, matched word by word without case.
  static func find(_ phrase: String, in text: String) -> Range<String.Index>? {
    let needle = tokens(phrase).map(\.key)
    guard !needle.isEmpty else { return nil }
    let hay = tokens(text)
    guard hay.count >= needle.count else { return nil }
    for start in 0 ... (hay.count - needle.count) where hay[start ..< start + needle.count].map(\.key) == needle {
      return hay[start].range.lowerBound ..< hay[start + needle.count - 1].range.upperBound
    }
    return nil
  }
}

/// Word-level diff (longest common subsequence), returned as the changed stretches.
enum WordDiff {
  struct Hunk: Equatable {
    let old: Range<Int>
    let new: Range<Int>
  }

  static func hunks(_ a: [String], _ b: [String]) -> [Hunk] {
    let n = a.count, m = b.count
    var lcs = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
    for i in stride(from: n - 1, through: 0, by: -1) {
      for j in stride(from: m - 1, through: 0, by: -1) {
        lcs[i][j] = a[i] == b[j] ? lcs[i + 1][j + 1] + 1 : max(lcs[i + 1][j], lcs[i][j + 1])
      }
    }
    var out: [Hunk] = []
    var i = 0, j = 0
    var oldStart: Int?, newStart: Int?
    func flush() {
      if let o = oldStart, let s = newStart { out.append(Hunk(old: o ..< i, new: s ..< j)) }
      oldStart = nil
      newStart = nil
    }
    while i < n || j < m {
      if i < n, j < m, a[i] == b[j] {
        flush()
        i += 1
        j += 1
      } else {
        if oldStart == nil { oldStart = i; newStart = j }
        if j < m, i == n || lcs[i][j + 1] >= lcs[i + 1][j] { j += 1 } else { i += 1 }
      }
    }
    flush()
    return out
  }
}

/// Explains a change the model did not, using only the dictionary: a gendered word in front of a noun,
/// or avoir swapped for être in front of a past participle.
enum DiffExplainer {
  private static let masculine: Set<String> = ["le", "un", "mon", "ton", "son", "ce", "cet", "du", "au"]
  private static let feminine: Set<String> = ["la", "une", "ma", "ta", "sa", "cette"]
  private static let avoirForms: Set<String> = ["ai", "as", "a", "avons", "avez", "ont"]
  private static let etreForms: Set<String> = ["suis", "es", "est", "sommes", "êtes", "sont"]

  static func explain(wrong: [String], right: [String], following: [String], lexicon: Lexicon) -> String? {
    let w = Set(wrong), r = Set(right)
    // Gender: the corrected words switch the article or possessive in front of the next noun.
    if !w.isDisjoint(with: masculine.union(feminine)) || !r.isDisjoint(with: masculine.union(feminine)) {
      for candidate in following {
        guard let noun = lexicon.lookupNoun(candidate), noun.gender != "mf" else { continue }
        let usesRightGender = noun.gender == "m" ? !r.isDisjoint(with: masculine) : !r.isDisjoint(with: feminine)
        // Only a fix of the other gender (or a missing article) is about gender: "la garage" → "le garage",
        // not "l'heure" → "une heure".
        let hadOtherGender = wrong.isEmpty || (noun.gender == "m" ? !w.isDisjoint(with: feminine) : !w.isDisjoint(with: masculine))
        if usesRightGender, hadOtherGender { return "\(noun.lemma) is \(noun.gender == "m" ? "masculine" : "feminine")" }
      }
    }
    // Auxiliary: avoir became être (or the other way) before a past participle.
    let toEtre = !w.isDisjoint(with: avoirForms) && !r.isDisjoint(with: etreForms)
    let toAvoir = !w.isDisjoint(with: etreForms) && !r.isDisjoint(with: avoirForms)
    if toEtre || toAvoir {
      for candidate in following + right {
        guard let verb = lexicon.verb(forParticiple: candidate), let aux = lexicon.auxiliary(of: verb) else { continue }
        if (toEtre && aux == "être") || (toAvoir && aux == "avoir") {
          return "\(verb) takes \(aux) in the passé composé"
        }
      }
    }
    return nil
  }
}

import Foundation

/// What the check screen shows for one answer, built from the checked answer and the dictionary report.
///
/// It quotes the learner's own text back with each changed span marked, gives one card per change,
/// and adds a card for any change in the corrected sentence that no mistake explains. Changes the
/// dictionary shows to be wrong are left out, and the learner's own words stay in the corrected
/// sentence there: a word the dictionary doesn't know written over one it does ("problème" →
/// "probléme") or over another unlisted word, an accent change to a form it doesn't know, a change of
/// meaning the dictionary can't explain as grammar (see `RewriteGuard`: a different word, a tense the
/// sentence doesn't call for, an added word that carries meaning), and an adjective or participle moved
/// out of the agreement the sentence already had. A change whose own fact the dictionary corrected,
/// when the correction shows the learner's words were right ("la salle" → "le salle", "salle is
/// masculine"; the dictionary says feminine), is not a fix either: the learner's words stay, and it is
/// shown as an `Upheld` item instead of a card. Pure data: no SwiftUI, so tests can build it from a
/// hand-written answer.
struct CheckPresentation: Equatable {
  /// A run of the learner's text: unchanged, or a marked change with the words that replace it.
  enum Run: Equatable {
    case text(String)
    /// `wrong` is struck through and `right` is written beside it. An empty `wrong` is a missing word.
    case change(wrong: String, right: String)
    /// The learner's words where the model's change was turned down by the dictionary (highlighted).
    case kept(String)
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
    /// Where `wrong` starts in the learner's sentence, as a word index (`Tokenizer.tokens`), so a
    /// challenge edits this place even when the same words appear twice.
    var at: Int? = nil
  }

  /// A change the model made and the dictionary turned down: its fact was wrong, and the learner's words
  /// fit the dictionary. The corrected sentence keeps the learner's words there, nothing is counted as
  /// a fix or noted as a mistake, and the screen says so: "Your words were right: salle is feminine.
  /// The model said masculine."
  struct Upheld: Equatable, Identifiable {
    let id: Int
    /// The learner's words, kept ("la salle").
    let words: String
    /// The model's change, turned down ("le salle").
    let rejected: String
    /// The dictionary's fact, with what the model said instead.
    let fact: FactLine
    /// Where `words` starts in the learner's sentence, as a word index.
    var at: Int? = nil

    /// "Your words were right: salle is feminine. The model said masculine."
    var sentence: String {
      if case let .corrected(modelSaid) = fact.status { return "Your words were right: \(fact.text). The model said \(modelSaid)." }
      return "Your words were right: \(fact.text)."
    }
  }

  let runs: [Run]
  /// The fixes: one card per change in the corrected sentence.
  let cards: [Card]
  /// Changes the dictionary turned down, with the learner's words kept.
  let upheld: [Upheld]
  let corrected: String
  /// The verdict on the fixes shown. A change the dictionary turned down is not a fix, so it never
  /// makes this "corrected by dictionary".
  let chip: CheckReport.Chip

  var isClean: Bool { cards.isEmpty }

  /// One listed mistake after the dictionary check, located in the learner's text.
  private struct Listed {
    let span: String
    let correction: String
    let explanation: String
    let facts: [ListedFact]
    let range: Range<String.Index>?
    /// The correction appears in the corrected sentence, so the card can quote it as written.
    let consistent: Bool
  }

  /// A fact line with the noun it names when it is a gender claim ("photo is feminine" names photo).
  private struct ListedFact {
    let line: FactLine
    let noun: String?
  }

  /// The cards and marks for one corrected sentence, and the changes no fact on them stands behind.
  private struct Built {
    var cards: [(position: String.Index, card: Card)] = []
    var marks: [(range: Range<String.Index>, right: String)] = []
    /// Article changes whose only facts named another noun: they go back to the learner's words.
    var unbacked: [WordDiff.Hunk] = []
  }

  init(input: String, checked: CheckResult, report: CheckReport, lexicon: Lexicon = .shared) {
    let inputTokens = Tokenizer.tokens(input)
    // First, the changes the dictionary showed to be wrong go back to the learner's words.
    let turnedDown = Self.turnedDown(input: input, inputTokens: inputTokens, checked: checked, report: report, lexicon: lexicon)
    // A phrase the model only moved goes back to where the learner put it.
    let ordered = Self.keepingWordOrder(input: input, inputTokens: inputTokens, corrected: turnedDown.corrected, lexicon: lexicon)
    // The learner's words go back where the model wrote a word the dictionary doesn't know, changed
    // the meaning, or broke an agreement that was right.
    let known = Self.keepingKnownWords(input: input, inputTokens: inputTokens, corrected: ordered, lexicon: lexicon)
    let meaning = Self.keepingLearnersMeaning(input: input, inputTokens: inputTokens, corrected: known, lexicon: lexicon)
    // Last, a change that leaves "ma", "ta" or "sa" before a vowel or an h goes back: that is never French.
    let possessives = Self.keepingVowelPossessives(input: input, inputTokens: inputTokens, corrected: meaning)
    // A colour or nationality the model put after its noun stays there, whatever the rules above did to it.
    var repaired = Self.keepingAdjectiveAfterNoun(input: input, inputTokens: inputTokens, model: turnedDown.corrected, corrected: possessives, lexicon: lexicon)
    var built = Self.build(input: input, inputTokens: inputTokens, repaired: repaired, checked: checked, report: report, excluded: turnedDown.mistakes, lexicon: lexicon)
    // An article change backed only by a gender fact about another noun is no fix: "sur le mur" → "sur
    // mur" with "photo is feminine" puts "le" back. Putting one back frees its listed mistake for the next
    // change, which can then stand on the same fact alone, so this repeats until none is left: the
    // sentence never keeps a change that has no card.
    var rounds = 0
    while !built.unbacked.isEmpty, rounds < 8 {
      let restored = Self.restoring(built.unbacked, input: input, inputTokens: inputTokens, corrected: repaired)
      guard restored != repaired else { break }
      repaired = restored
      built = Self.build(input: input, inputTokens: inputTokens, repaired: repaired, checked: checked, report: report, excluded: turnedDown.mistakes, lexicon: lexicon)
      rounds += 1
    }
    let cards = built.cards
    let marks = built.marks

    // The learner's words the dictionary kept are highlighted where no change is marked.
    let kept = turnedDown.items.compactMap(\.range).filter { k in !marks.contains { $0.range.overlaps(k) } }
    let allMarks: [(range: Range<String.Index>, right: String?)] = marks.map { ($0.range, $0.right) } + kept.map { ($0, nil) }

    var runs: [Run] = []
    var cursor = input.startIndex
    for edit in allMarks.sorted(by: { $0.range.lowerBound < $1.range.lowerBound }) where edit.range.lowerBound >= cursor {
      if cursor < edit.range.lowerBound { runs.append(.text(String(input[cursor ..< edit.range.lowerBound]))) }
      let wrong = String(input[edit.range])
      guard let right = edit.right else {
        runs.append(.kept(wrong))
        cursor = edit.range.upperBound
        continue
      }
      // "l'heure" → "une heure": the elided word had no space after it, the replacement needs one.
      let elided = wrong.hasSuffix("'") || wrong.hasSuffix("’")
      let rightElided = right.hasSuffix("'") || right.hasSuffix("’")
      let needsSpace = elided && !rightElided && edit.range.upperBound < input.endIndex && !input[edit.range.upperBound].isWhitespace
      if wrong.isEmpty {
        // A word added where nothing was: a space after it before the next word ("pas demain"), and one
        // before it right after a word ("comprends pas."). An added elision joins the next word ("l'école").
        let at = edit.range.lowerBound
        let afterWord = at > input.startIndex && (input[input.index(before: at)].isLetter || input[input.index(before: at)].isNumber)
        let beforeWord = at < input.endIndex && (input[at].isLetter || input[at].isNumber)
        runs.append(.change(wrong: "", right: (afterWord ? " " : "") + right + (beforeWord && !rightElided ? " " : "")))
      } else {
        runs.append(.change(wrong: wrong, right: needsSpace ? right + " " : right))
      }
      cursor = edit.range.upperBound
    }
    if cursor < input.endIndex { runs.append(.text(String(input[cursor...]))) }

    self.runs = runs
    // Cards follow the order of the sentence.
    self.cards = cards.enumerated().sorted { ($0.element.position, $0.offset) < ($1.element.position, $1.offset) }.enumerated().map { n, item in
      let c = item.element.card
      return Card(id: n, wrong: c.wrong, right: c.right, explanation: c.explanation, facts: c.facts, source: c.source, at: c.at)
    }
    corrected = repaired
    upheld = turnedDown.items.sorted { ($0.at ?? 0) < ($1.at ?? 0) }.enumerated().map { n, item in
      Upheld(id: n, words: item.words, rejected: item.rejected, fact: item.fact, at: item.at)
    }
    // The verdict follows what the learner can see: "Corrected by dictionary" only when a corrected
    // fact is on a card shown here, never for one on a mistake that was left out, and never for a change
    // the dictionary turned down (no correction was applied there; the learner's words stand).
    let shown = self.cards.flatMap(\.facts)
    if shown.contains(where: { $0.status.isCorrection }) {
      chip = .correctedByDictionary
    } else if shown.contains(where: { $0.status == .checked || $0.status == .fromDictionary }) || report.confirmed > 0 || !upheld.isEmpty {
      chip = .checked
    } else {
      chip = .unchecked
    }
  }

  /// The listed mistakes the screen can show, with the facts the dictionary confirmed or corrected.
  private static func listedMistakes(input: String, repaired: String, checked: CheckResult, report: CheckReport, excluded: Set<Int>, lexicon: Lexicon) -> [Listed] {
    var listed: [Listed] = []
    for (i, mistake) in checked.mistakes.enumerated() where !excluded.contains(i) {
      // A correction that repeats the original words is not a mistake.
      guard Tokenizer.tokens(mistake.span).map(\.key) != Tokenizer.tokens(mistake.correction).map(\.key) else { continue }
      let range = Tokenizer.find(mistake.span, in: input)
      // A correction the learner already wrote in that place ("appelé" → "avons appelé" after "nous avons") is not a change.
      if let range, let already = Tokenizer.find(mistake.correction, in: input), already.overlaps(range) { continue }
      let correctionWords = Set(Tokenizer.tokens(mistake.correction).map(\.key))
      let spanWords = Set(Tokenizer.tokens(mistake.span).map(\.key))
      var facts = checked.mistakes[i].facts.enumerated().compactMap { j, fact -> ListedFact? in
        // A verb form that is the learner's own wrong word ("tombé" for "tombé → tombée") reads as a contradiction.
        let k = Lexicon.normalize(fact.kind)
        if k == "form" || k == "agreement", let last = Tokenizer.tokens(fact.value).last?.key,
           spanWords.contains(last), !correctionWords.contains(last) { return nil }
        let line = Self.factLine(fact, record: report.status(mistake: i, fact: j))
        return ListedFact(line: line, noun: genderNoun(kind: fact.kind, word: fact.word, value: fact.value, lexicon: lexicon))
      }
      for record in report.records where record.mistake == i && record.source == .explanation && record.status == .corrected {
        let value = record.dictionary ?? record.stated
        let line = FactLine(text: Self.claim(kind: record.kind, word: record.word, value: value), status: .corrected(modelSaid: Self.valueWord(kind: record.kind, value: record.stated)))
        if !facts.contains(where: { $0.line.text == line.text }) {
          facts.append(ListedFact(line: line, noun: genderNoun(kind: record.kind, word: record.word, value: value, lexicon: lexicon)))
        }
      }
      // Only facts the dictionary confirmed or corrected are shown. Unchecked and removed claims stay in the report.
      facts = facts.filter { $0.line.status == .checked || $0.line.status.isCorrection }
      let consistent = Tokenizer.find(mistake.correction, in: repaired) != nil
      listed.append(Listed(span: mistake.span, correction: mistake.correction, explanation: mistake.explanation, facts: facts, range: range, consistent: consistent))
    }
    return listed
  }

  /// The noun a gender claim is about ("photo is feminine" → photo), as the dictionary's singular; nil
  /// for a claim that is not about a gender.
  static func genderNoun(kind: String, word: String, value: String, lexicon: Lexicon) -> String? {
    guard Lexicon.normalize(kind) == "gender" || FactVerifier.statedGender(value) != nil else { return nil }
    return lexicon.lookupNoun(word)?.lemma ?? Lexicon.normalize(word)
  }

  /// Words that take the gender of the noun after them: articles, possessives and demonstratives.
  static let gendered: Set<String> = DiffExplainer.masculine.union(DiffExplainer.feminine)

  /// The noun a change's article goes with: the first noun after the last gendered word the change
  /// writes, or after the change when it writes none (the article was deleted). Nil when nothing settles it.
  static func governedNoun(right: [String], following: [String], lexicon: Lexicon) -> String? {
    let after = right.lastIndex(where: { gendered.contains($0) }).map { Array(right[($0 + 1)...]) } ?? []
    return DiffExplainer.firstNoun(in: after + following, lexicon: lexicon)?.lemma
  }

  /// One card per change in the corrected sentence. Listed mistakes that touch it give it their
  /// explanation and facts; a change no mistake touches gets what the dictionary can say.
  private static func build(input: String, inputTokens: [Tokenizer.Token], repaired: String, checked: CheckResult, report: CheckReport, excluded: Set<Int>, lexicon: Lexicon) -> Built {
    let listed = listedMistakes(input: input, repaired: repaired, checked: checked, report: report, excluded: excluded, lexicon: lexicon)
    let correctedTokens = Tokenizer.tokens(repaired)
    let hunks = joiningAdjectiveSwaps(WordDiff.hunks(inputTokens.map(\.key), correctedTokens.map(\.key)),
                                      input: inputTokens.map(\.key), corrected: correctedTokens.map(\.key))
    var built = Built()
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
        // Words added at the end go after the last word, before the final punctuation.
        let at = hunk.old.lowerBound < inputTokens.count ? inputTokens[hunk.old.lowerBound].range.lowerBound : inputTokens.last?.range.upperBound ?? input.endIndex
        range = at ..< at
      }
      let touching = listed.indices.filter { k in
        guard !used.contains(k), let r = listed[k].range else { return false }
        return r.overlaps(range) || (range.isEmpty && (r.contains(range.lowerBound) || r.upperBound == range.lowerBound))
      }
      let wrongKeys = wrongTokens.map(\.key), rightKeys = rightTokens.map(\.key)
      let context = Array(correctedTokens[hunk.new.upperBound...].prefix(3)).map(\.key)
      // A colour or nationality moved after its noun with the word before it changed ("un rouge voiture"
      // → "une voiture rouge"): the dictionary speaks to that word, with the noun after it.
      let swap = isAdjectiveSwap(wrongKeys, rightKeys)
      func explained() -> String? {
        if swap, wrongKeys.count == 3 {
          return DiffExplainer.explain(wrong: [wrongKeys[0]], right: [rightKeys[0]], following: Array(rightKeys.dropFirst()) + context, lexicon: lexicon)
        }
        return DiffExplainer.explain(wrong: wrongKeys, right: rightKeys, following: context, lexicon: lexicon)
      }
      if touching.isEmpty {
        let fact = explained()
        built.marks.append((range, right))
        built.cards.append((range.lowerBound, Card(id: 0, wrong: wrong, right: right, explanation: nil, facts: fact.map { [FactLine(text: $0, status: .fromDictionary)] } ?? [], source: .diff, at: hunk.old.lowerBound)))
        continue
      }
      used.formUnion(touching)
      let mistakes = touching.map { listed[$0] }
      var listedFacts = mistakes.flatMap(\.facts)
      // A gender fact backs an article change only when it names the noun that article goes with: "photo
      // is feminine" says nothing about "le" in "sur le mur". When nothing after the change settles its
      // noun (a pronoun before its verb, "je la mange"; a noun with two genders, "livre"), no fact is
      // shown to be about another noun.
      var namedAnotherNoun = false
      if !Set(wrongKeys + rightKeys).isDisjoint(with: gendered),
         let governed = governedNoun(right: rightKeys, following: context, lexicon: lexicon) {
        let before = listedFacts.count
        listedFacts.removeAll { $0.noun != nil && $0.noun != governed }
        namedAnotherNoun = listedFacts.count < before
      }
      var facts: [FactLine] = []
      for f in listedFacts.map(\.line) where !facts.contains(where: { $0.text.lowercased() == f.text.lowercased() }) { facts.append(f) }
      if facts.isEmpty {
        // The model gave no fact the dictionary could confirm; say what the dictionary knows about this change.
        if let fact = explained() {
          facts.append(FactLine(text: fact, status: .fromDictionary))
        }
      }
      // With no fact left, a change of small words alone ("le" → nothing) stood only on a fact about
      // another noun, so it is no fix: the learner's words go back.
      if namedAnotherNoun, facts.isEmpty, (wrongKeys + rightKeys).allSatisfy({ Lexicon.isClosedClass($0) }) {
        built.unbacked.append(hunk)
        continue
      }
      // Quote the shortest listed mistake the corrected sentence makes here: its words at this change in
      // the learner's sentence, its correction at this change in the corrected one. "le → la" is not
      // quoted for "sur le mur" → "sur mur" because the sentence starts with "La". Otherwise the card
      // shows the change itself, and the model's explanation of a change it didn't make stays off it.
      let quotable = mistakes.filter { m in
        guard writes(m.span, at: hunk.old, in: inputTokens) else { return false }
        // A swap is quoted only by a listed mistake that names all of it, never by the determiner alone.
        if swap {
          let s = start(of: m.span, in: inputTokens, near: hunk.old)
          guard s <= hunk.old.lowerBound, s + Tokenizer.tokens(m.span).count >= hunk.old.upperBound else { return false }
        }
        // A deletion listed with an empty correction is made where the change deletes those very words.
        if Tokenizer.tokens(m.correction).isEmpty {
          return hunk.new.isEmpty && Tokenizer.tokens(m.span).map(\.key) == wrongKeys
        }
        return m.consistent && writes(m.correction, at: hunk.new, in: correctedTokens)
      }
      let quote = quotable.min { $0.span.count < $1.span.count }
      let explanation = quotable.map(\.explanation).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
      built.marks.append((range, right))
      let at = quote.map { Self.start(of: $0.span, in: inputTokens, near: hunk.old) } ?? hunk.old.lowerBound
      built.cards.append((range.lowerBound, Card(id: 0, wrong: quote?.span ?? wrong, right: quote?.correction ?? right, explanation: explanation, facts: facts, source: .model, at: at)))
    }

    // A listed mistake that touches no change is one the model's own corrected sentence did not make
    // (or a span that isn't in the text). Showing it would contradict the corrected sentence, so it is left out.
    return built
  }

  /// Whether `phrase` is written in `tokens` at the change `change` covers: an occurrence that overlaps
  /// it, or for an empty change (words deleted or added there), one that touches its place.
  static func writes(_ phrase: String, at change: Range<Int>, in tokens: [Tokenizer.Token]) -> Bool {
    let needle = Tokenizer.tokens(phrase).map(\.key)
    guard !needle.isEmpty else { return false }
    let s = start(of: phrase, in: tokens, near: change)
    guard s >= 0, s + needle.count <= tokens.count, tokens[s ..< s + needle.count].map(\.key) == needle else { return false }
    let r = s ..< s + needle.count
    return change.isEmpty ? (r.contains(change.lowerBound) || r.upperBound == change.lowerBound) : r.overlaps(change)
  }

  /// `corrected` with the learner's own words back in place of each of `hunks` (changes between the
  /// learner's tokens and `corrected`'s): replaced words go back, added words go, deleted words return.
  static func restoring(_ hunks: [WordDiff.Hunk], input: String, inputTokens: [Tokenizer.Token], corrected: String) -> String {
    let correctedTokens = Tokenizer.tokens(corrected)
    var edits: [(range: Range<String.Index>, with: String)] = []
    for h in hunks {
      let text = Tokenizer.text(of: Array(inputTokens[h.old]), in: input)
      if let first = h.new.first, let last = h.new.last, !text.isEmpty {
        edits.append((correctedTokens[first].range.lowerBound ..< correctedTokens[last].range.upperBound, text))
      } else if !h.new.isEmpty {
        // Added words go with the space before them (after them at the start of the sentence).
        edits.append((removal(of: h.new, in: correctedTokens, text: corrected), ""))
      } else if !text.isEmpty {
        // Deleted words go back in front of the word that followed them.
        let elided = text.hasSuffix("'") || text.hasSuffix("’")
        if h.new.lowerBound < correctedTokens.count {
          let at = correctedTokens[h.new.lowerBound].range.lowerBound
          edits.append((at ..< at, elided ? text : text + " "))
        } else if let previous = correctedTokens.last {
          let at = previous.range.upperBound
          edits.append((at ..< at, " " + text))
        } else {
          return input
        }
      }
    }
    return replacing(edits, in: corrected)
  }

  /// The corrected sentence with the learner's words put back wherever a change leaves "ma", "ta" or
  /// "sa" right before a word that starts with a vowel or an h: "de son amie" → "de sa amie". Before a
  /// vowel French takes "mon", "ton", "son" whatever the gender, so the change writes wrong French, even
  /// when the fact beside it is true ("amie is feminine"). Rules after other put-backs: "son amie" →
  /// "sa sœur" with "sœur" put back leaves "sa amie". No list of h-aspiré words: putting the learner's
  /// words back is always safe, and at worst leaves "ma hache" unmarked. The learner's own "sa amie"
  /// fixed to "son amie" stays a fix. Only the possessive goes back, so the other fixes in the same
  /// stretch stay ("invite son amie" → "invitent sa amie" reads "invitent son amie"): the learner's word
  /// in its place, or "mon", "ton" or "son" where the stretch has no word for word match. When the
  /// learner's own "ma", "ta" or "sa" is left before a changed word, or before a vowel once the words
  /// between were deleted ("sa très ancienne collègue" → "sa ancienne collègue"), that change goes back
  /// whole.
  static func keepingVowelPossessives(input: String, inputTokens: [Tokenizer.Token], corrected: String) -> String {
    func clash(_ i: Int, _ keys: [String]) -> Bool {
      i >= 0 && i + 1 < keys.count && ["ma", "ta", "sa"].contains(keys[i]) && startsWithVowelOrH(keys[i + 1])
    }
    // First the possessive alone, where the word that goes back in its place fits before the vowel.
    let tokens = Tokenizer.tokens(corrected), keys = tokens.map(\.key)
    var edits: [(range: Range<String.Index>, with: String)] = []
    for h in WordDiff.hunks(inputTokens.map(\.key), keys) where h.new.contains(where: { clash($0, keys) }) {
      let words = h.new.filter { clash($0, keys) }.map { i in
        (i, h.old.count == h.new.count ? inputTokens[h.old.lowerBound + i - h.new.lowerBound].text : possessive(tokens[i].text, before: keys[i + 1]))
      }
      guard !words.contains(where: { ["ma", "ta", "sa"].contains(Lexicon.normalize($0.1)) }) else { continue }
      edits += words.map { (tokens[$0.0].range, $0.1) }
    }
    let text = replacing(edits, in: corrected)
    // Then any change still leaving "ma", "ta" or "sa" before a vowel goes back whole: one that writes the
    // word after it, or one that deletes the words between ("sa très ancienne" → "sa ancienne").
    let mended = Tokenizer.tokens(text).map(\.key)
    let bad = WordDiff.hunks(inputTokens.map(\.key), mended).filter { h in
      h.new.contains { clash($0, mended) } || clash(h.new.lowerBound - 1, mended)
    }
    return bad.isEmpty ? text : restoring(bad, input: input, inputTokens: inputTokens, corrected: text)
  }

  /// The model's fix of a colour or nationality written before its noun ("une rouge voiture" → "une
  /// voiture rouge"). The rules that put back dropped, added or moved words read the two halves of that
  /// swap as separate changes, so the swap is written again here when the model made it and the sentence
  /// still has the learner's order at the same place. The word before the noun is matched as the same
  /// small word in any form ("l'" and "la", "un" and "une", "ma" and "mon"), because the swap often
  /// changes it ("l'italienne cuisine" → "la cuisine italienne"), and it is written with the swap, so
  /// the determiner change never stands alone. Before a noun that starts with a vowel or an h, "ma",
  /// "ta" and "sa" become "mon", "ton" and "son" ("sa noire écharpe" → "son écharpe noire"). Each swap
  /// is matched to its own place, so the same words twice are fixed twice.
  static func keepingAdjectiveAfterNoun(input: String, inputTokens: [Tokenizer.Token], model: String, corrected: String, lexicon: Lexicon) -> String {
    let modelTokens = Tokenizer.tokens(model), m = modelTokens.map(\.key)
    let correctedTokens = Tokenizer.tokens(corrected), c = correctedTokens.map(\.key)
    let k = inputTokens.map(\.key)
    var edits: [(range: Range<String.Index>, with: String)] = []
    var usedInModel = Set<Int>(), usedInCorrected = Set<Int>()
    for i in k.indices.dropLast() where afterNounOnly.contains(k[i]) {
      let noun = k[i + 1]
      guard lexicon.lookupNoun(noun) != nil, !lexicon.isModifier(noun) else { continue }
      let before = i > 0 ? k[i - 1] : nil
      guard let j = m.indices.dropLast().first(where: { j in
        guard !usedInModel.contains(j), m[j] == noun, m[j + 1] == k[i] else { return false }
        guard let before else { return j == 0 }
        return j > 0 && isSameSmallWord(m[j - 1], before)
      }) else { continue }
      // The model's word before the noun; the sentence so far may have it or the learner's.
      let anchor = before == nil ? nil : j - 1
      func anchored(_ at: Int) -> Bool {
        guard let before, let anchor else { return at == 0 }
        return at > 0 && (c[at - 1] == before || c[at - 1] == m[anchor])
      }
      let first = anchor ?? j
      // The model's words from the one before the noun, with a possessive that fits the noun.
      var words = Tokenizer.text(of: Array(modelTokens[first ... j + 1]), in: model)
      if let anchor {
        let written = possessive(modelTokens[anchor].text, before: noun)
        words = written + words.dropFirst(modelTokens[anchor].text.count)
      }
      if let at = c.indices.dropLast().first(where: { !usedInCorrected.contains($0) && c[$0] == k[i] && c[$0 + 1] == noun && anchored($0) }) {
        usedInModel.insert(j)
        usedInCorrected.insert(at)
        let from = anchor == nil ? at : at - 1
        edits.append((correctedTokens[from].range.lowerBound ..< correctedTokens[at + 1].range.upperBound, words))
      } else if let anchor, let at = c.indices.dropLast().first(where: { !usedInCorrected.contains($0) && c[$0] == noun && c[$0 + 1] == k[i] && anchored($0) }) {
        // The swap is already written; only "ma", "ta" or "sa" before a vowel needs mending.
        usedInModel.insert(j)
        usedInCorrected.insert(at)
        let written = possessive(correctedTokens[at - 1].text, before: noun)
        if written != correctedTokens[at - 1].text, c[at - 1] == m[anchor] { edits.append((correctedTokens[at - 1].range, written)) }
      }
    }
    return replacing(edits, in: corrected)
  }

  /// Whether two small words are the same word in any form ("l'" and "la", "un" and "une", "ma" and "mon").
  static func isSameSmallWord(_ a: String, _ b: String) -> Bool {
    a == b || Lexicon.closedClass[a].map { $0 == Lexicon.closedClass[b] } == true
  }

  /// "Ma", "ta" or "sa" as written before `next`: "mon", "ton" or "son" when it starts with a vowel or an
  /// h, keeping a capital. Any other word is returned as it is.
  static func possessive(_ word: String, before next: String) -> String {
    let masculine = ["ma": "mon", "ta": "ton", "sa": "son"]
    guard let form = masculine[word.lowercased()], startsWithVowelOrH(next) else { return word }
    return word.first?.isUppercase == true ? form.prefix(1).uppercased() + form.dropFirst() : form
  }

  /// Whether a change is the swap of a colour or nationality from before its noun to after it, alone
  /// ("rouge voiture" → "voiture rouge") or with the word before the noun in another form ("l'italienne
  /// cuisine" → "la cuisine italienne").
  static func isAdjectiveSwap(_ old: [String], _ new: [String]) -> Bool {
    guard old.count == new.count, old.count == 2 || old.count == 3 else { return false }
    let pair = Array(old.suffix(2)), moved = Array(new.suffix(2))
    guard afterNounOnly.contains(pair[0]), moved == Array(pair.reversed()) else { return false }
    return old.count == 2 || isSameSmallWord(old[0], new[0]) && Lexicon.isClosedClass(old[0])
  }

  /// The diff reads "rouge voiture" → "voiture rouge" as a word added and a word dropped (and "l'italienne
  /// cuisine" → "la cuisine italienne" as "l'" → "la cuisine" and "cuisine" dropped); one card for the
  /// swap reads better ("rouge voiture" → "voiture rouge").
  static func joiningAdjectiveSwaps(_ hunks: [WordDiff.Hunk], input: [String], corrected: [String]) -> [WordDiff.Hunk] {
    var out: [WordDiff.Hunk] = []
    var i = 0
    while i < hunks.count {
      if i + 1 < hunks.count {
        let a = hunks[i], b = hunks[i + 1]
        let old = a.old.lowerBound ..< b.old.upperBound, new = a.new.lowerBound ..< b.new.upperBound
        if isAdjectiveSwap(Array(input[old]), Array(corrected[new])) {
          out.append(WordDiff.Hunk(old: old, new: new))
          i += 2
          continue
        }
      }
      out.append(hunks[i])
      i += 1
    }
    return out
  }

  /// Whether a word starts with a vowel (any accent, "y", "œ") or an "h".
  static func startsWithVowelOrH(_ word: String) -> Bool {
    guard let first = word.lowercased().folding(options: .diacriticInsensitive, locale: nil).first else { return false }
    return "aeiouyhœæ".contains(first)
  }

  /// A change the dictionary turned down, found in the model's corrected sentence.
  struct TurnedDown {
    let words: String
    let rejected: String
    let fact: FactLine
    let at: Int
    /// The learner's words in the input.
    let range: Range<String.Index>?
  }

  /// The model's corrected sentence with the learner's words put back wherever a listed mistake's own
  /// fact was corrected by the dictionary in a way that shows the change wrong and the learner right
  /// (`ChangeRefutation`), with those mistakes and what to show for each.
  static func turnedDown(input: String, inputTokens: [Tokenizer.Token], checked: CheckResult, report: CheckReport, lexicon: Lexicon) -> (corrected: String, mistakes: Set<Int>, items: [TurnedDown]) {
    let corrected = checked.corrected
    let correctedTokens = Tokenizer.tokens(corrected)
    let hunks = WordDiff.hunks(inputTokens.map(\.key), correctedTokens.map(\.key)).filter { !$0.old.isEmpty && !$0.new.isEmpty }
    var edits: [(range: Range<String.Index>, with: String)] = []
    var reverted = Set<Int>()
    var mistakes = Set<Int>()
    var items: [TurnedDown] = []
    for (i, mistake) in checked.mistakes.enumerated() {
      let wrong = Tokenizer.tokens(mistake.span).map(\.key)
      let right = Tokenizer.tokens(mistake.correction).map(\.key)
      guard !wrong.isEmpty, wrong != right, let spanRange = Tokenizer.find(mistake.span, in: input) else { continue }
      // The words after the change: in the corrected sentence, or in the learner's when the model's
      // correction isn't written there as listed.
      var following: [String] = []
      if let r = Tokenizer.find(mistake.correction, in: corrected) {
        following = Array(Tokenizer.tokens(String(corrected[r.upperBound...])).prefix(3).map(\.key))
      } else {
        following = Array(Tokenizer.tokens(String(input[spanRange.upperBound...])).prefix(3).map(\.key))
      }
      let refuting = report.records.first { record in
        record.mistake == i && record.status == .corrected && record.dictionary != nil
          && ChangeRefutation.refutes(kind: record.kind, word: record.word, dictionary: record.dictionary!, wrong: wrong, right: right, following: following, lexicon: lexicon)
      }
      guard let record = refuting else { continue }
      // The changes in the corrected sentence that write this correction over these words.
      let added = Set(right).subtracting(wrong)
      let made = hunks.indices.filter { k in
        let h = hunks[k]
        let old = inputTokens[h.old.lowerBound].range.lowerBound ..< inputTokens[h.old.upperBound - 1].range.upperBound
        return old.overlaps(spanRange) && !Set(correctedTokens[h.new].map(\.key)).isDisjoint(with: added)
      }
      // Only the changes the fact refutes go back. One listed mistake can make two changes ("j'ai entré dans
      // la salle" → "je suis entré dans le salle"): a wrong "le" doesn't undo the right "je suis", which
      // stays in the sentence as a change of its own.
      let refuted = made.filter { k in
        let h = hunks[k]
        let after = Array(correctedTokens[h.new.upperBound...].prefix(3).map(\.key))
        return ChangeRefutation.refutes(kind: record.kind, word: record.word, dictionary: record.dictionary!, wrong: inputTokens[h.old].map(\.key), right: correctedTokens[h.new].map(\.key), following: after, lexicon: lexicon)
      }
      let reverting = refuted.isEmpty ? made : refuted
      guard let first = reverting.first else { continue }
      mistakes.insert(i)
      for k in reverting where reverted.insert(k).inserted {
        let h = hunks[k]
        edits.append((correctedTokens[h.new.lowerBound].range.lowerBound ..< correctedTokens[h.new.upperBound - 1].range.upperBound, Tokenizer.text(of: Array(inputTokens[h.old]), in: input)))
      }
      // What the item quotes: the change, carried on over the listed words after it ("la" → "la salle").
      let h = hunks[first]
      var oldEnd = h.old.upperBound, newEnd = h.new.upperBound
      while oldEnd < inputTokens.count, newEnd < correctedTokens.count, inputTokens[oldEnd].key == correctedTokens[newEnd].key,
            spanRange.contains(inputTokens[oldEnd].range.lowerBound) {
        oldEnd += 1
        newEnd += 1
      }
      let words = Tokenizer.text(of: Array(inputTokens[h.old.lowerBound ..< oldEnd]), in: input)
      let rejected = Tokenizer.text(of: Array(correctedTokens[h.new.lowerBound ..< newEnd]), in: corrected)
      let fact = FactLine(
        text: claim(kind: record.kind, word: ChangeRefutation.subject(record.word, gender: FactVerifier.statedGender(record.dictionary!) != nil, lexicon: lexicon), value: record.dictionary!),
        status: .corrected(modelSaid: valueWord(kind: record.kind, value: record.stated))
      )
      let range = inputTokens[h.old.lowerBound].range.lowerBound ..< inputTokens[oldEnd - 1].range.upperBound
      items.append(TurnedDown(words: words, rejected: rejected, fact: fact, at: h.old.lowerBound, range: range))
    }
    return (replacing(edits, in: corrected), mistakes, items)
  }

  /// The word index where `phrase` starts in the learner's text at the change `near` covers (the same
  /// words can appear twice); the change's own start when no occurrence touches it.
  static func start(of phrase: String, in tokens: [Tokenizer.Token], near change: Range<Int>) -> Int {
    let needle = Tokenizer.tokens(phrase).map(\.key)
    guard !needle.isEmpty, tokens.count >= needle.count else { return change.lowerBound }
    let starts = (0 ... tokens.count - needle.count).filter { tokens[$0 ..< $0 + needle.count].map(\.key) == needle }
    let touches = { (s: Int) -> Bool in
      let r = s ..< s + needle.count
      return change.isEmpty ? (r.contains(change.lowerBound) || r.upperBound == change.lowerBound) : r.overlaps(change)
    }
    return starts.first(where: touches) ?? change.lowerBound
  }

  /// The corrected sentence with the learner's word order back wherever the model only moved a phrase
  /// ("resté à Montréal avec ma famille" → "resté avec ma famille à Montréal"). A move is a change of
  /// style or emphasis, not a grammar fix, so both ends of it go back: the words return to their place
  /// and the copy the model wrote elsewhere goes, so restoring them never writes the phrase twice. Any
  /// other words the model wrote at either end stay, for the rules below to judge. A
  /// move is a stretch the model took out in one place and wrote in another, word for word, holding at
  /// least one word that is not a small grammar word; one side of it is the whole moved stretch. Small
  /// words moved alone are left to the rules below.
  static func keepingWordOrder(input: String, inputTokens: [Tokenizer.Token], corrected: String, lexicon: Lexicon) -> String {
    let correctedTokens = Tokenizer.tokens(corrected)
    let hunks = WordDiff.hunks(inputTokens.map(\.key), correctedTokens.map(\.key))
    var edits: [(range: Range<String.Index>, with: String)] = []
    var touched = Set<Int>()
    for a in hunks.indices where !hunks[a].old.isEmpty && !touched.contains(a) {
      let taken = inputTokens[hunks[a].old].map(\.key)
      for b in hunks.indices where b != a && !hunks[b].new.isEmpty && !touched.contains(b) {
        let put = correctedTokens[hunks[b].new].map(\.key)
        let run = longestCommonRun(taken, put)
        guard !run.isEmpty, run == taken || run == put,
              run.contains(where: { !RewriteGuard.isGrammarWord($0, lexicon: lexicon) }),
              let from = firstIndex(of: run, in: taken), let to = firstIndex(of: run, in: put) else { continue }
        // A colour or nationality the model moved from before its noun to right after it is French word
        // order, not style: "une rouge voiture" → "une voiture rouge" stays.
        if movesAdjectiveAfterItsNoun(run, from: hunks[a].old.lowerBound + from, in: inputTokens,
                                      to: hunks[b].new.lowerBound + to, in: correctedTokens, lexicon: lexicon) {
          touched.formUnion([a, b])
          break
        }
        // The copy the model wrote goes; the rest of that change stays.
        let copy = hunks[b].new.lowerBound + to ..< hunks[b].new.lowerBound + to + run.count
        edits.append((removal(of: copy, in: correctedTokens, text: corrected), ""))
        // The learner's words return where they were, beside what the model wrote in their stretch.
        let h = hunks[a]
        let words = Tokenizer.text(of: Array(inputTokens[h.old.lowerBound + from ..< h.old.lowerBound + from + run.count]), in: input)
        if let first = h.new.first, let last = h.new.last {
          if from == 0 {
            let at = correctedTokens[first].range.lowerBound
            edits.append((at ..< at, words + " "))
          } else if from + run.count == taken.count {
            let at = correctedTokens[last].range.upperBound
            edits.append((at ..< at, " " + words))
          } else {
            edits.append((correctedTokens[first].range.lowerBound ..< correctedTokens[last].range.upperBound, Tokenizer.text(of: Array(inputTokens[h.old]), in: input)))
          }
        } else if h.new.lowerBound < correctedTokens.count {
          let at = correctedTokens[h.new.lowerBound].range.lowerBound
          edits.append((at ..< at, words + " "))
        } else if let previous = correctedTokens.last {
          let at = previous.range.upperBound
          edits.append((at ..< at, " " + words))
        }
        touched.formUnion([a, b])
        break
      }
    }
    return replacing(edits, in: corrected)
  }

  /// Adjectives that go after their noun in French and never before it: colours and nationalities.
  static let afterNounOnly: Set<String> = [
    "rouge", "rouges", "bleu", "bleue", "bleus", "bleues", "vert", "verte", "verts", "vertes", "jaune", "jaunes",
    "noir", "noire", "noirs", "noires", "blanc", "blanche", "blancs", "blanches", "gris", "grise", "grises",
    "rose", "roses", "orange", "oranges", "violet", "violette", "violets", "violettes", "marron", "brun", "brune",
    "bruns", "brunes", "beige", "beiges",
    "français", "française", "françaises", "anglais", "anglaise", "anglaises", "canadien", "canadienne",
    "canadiens", "canadiennes", "américain", "américaine", "américains", "américaines", "italien", "italienne",
    "italiens", "italiennes", "espagnol", "espagnole", "espagnols", "espagnoles", "allemand", "allemande",
    "allemands", "allemandes", "chinois", "chinoise", "chinoises", "japonais", "japonaise", "japonaises",
    "mexicain", "mexicaine", "mexicains", "mexicaines", "portugais", "portugaise", "portugaises",
    "québécois", "québécoise", "québécoises", "belge", "belges", "suisse", "suisses", "russe", "russes",
    "marocain", "marocaine", "marocains", "marocaines", "libanais", "libanaise", "libanaises",
    "sénégalais", "sénégalaise", "sénégalaises", "haïtien", "haïtienne", "haïtiens", "haïtiennes",
    "vietnamien", "vietnamienne", "vietnamiens", "vietnamiennes", "coréen", "coréenne", "coréens", "coréennes",
    "algérien", "algérienne", "algériens", "algériennes", "tunisien", "tunisienne", "tunisiens", "tunisiennes",
    "indien", "indienne", "indiens", "indiennes", "brésilien", "brésilienne", "brésiliens", "brésiliennes",
    "doré", "dorée", "dorés", "dorées", "argenté", "argentée", "argentés", "argentées", "turquoise", "turquoises",
  ]

  /// Whether a one-word move takes a colour or nationality from right before a noun to right after the
  /// same noun. The learner's order was wrong French, so the move is a fix. The other way round, or a
  /// move past more than its own noun, is still a move.
  static func movesAdjectiveAfterItsNoun(_ run: [String], from i: Int, in input: [Tokenizer.Token],
                                          to j: Int, in corrected: [Tokenizer.Token], lexicon: Lexicon) -> Bool {
    guard run.count == 1, afterNounOnly.contains(run[0]), i + 1 < input.count, j >= 1 else { return false }
    let noun = input[i + 1].key
    return corrected[j - 1].key == noun && lexicon.lookupNoun(noun) != nil && !lexicon.isModifier(noun)
  }

  /// Where a run of tokens starts in a list of words.
  static func firstIndex(of run: [String], in words: [String]) -> Int? {
    guard !run.isEmpty, words.count >= run.count else { return nil }
    return (0 ... words.count - run.count).first { Array(words[$0 ..< $0 + run.count]) == run }
  }

  /// The text range that removes a run of tokens with the space before it (after it at the start).
  static func removal(of run: Range<Int>, in tokens: [Tokenizer.Token], text: String) -> Range<String.Index> {
    var lower = tokens[run.lowerBound].range.lowerBound, upper = tokens[run.upperBound - 1].range.upperBound
    while lower > text.startIndex, text[text.index(before: lower)] == " " { lower = text.index(before: lower) }
    if lower == text.startIndex {
      while upper < text.endIndex, text[upper] == " " { upper = text.index(after: upper) }
    }
    return lower ..< upper
  }

  /// The longest stretch of words found, in order and unbroken, in both lists.
  static func longestCommonRun(_ a: [String], _ b: [String]) -> [String] {
    var best = (end: 0, length: 0)
    var row = Array(repeating: 0, count: b.count + 1)
    for i in a.indices {
      var next = Array(repeating: 0, count: b.count + 1)
      for j in b.indices where a[i] == b[j] {
        next[j + 1] = row[j] + 1
        if next[j + 1] > best.length { best = (i + 1, next[j + 1]) }
      }
      row = next
    }
    return Array(a[(best.end - best.length) ..< best.end])
  }

  /// How many times a stretch of words appears in a list of words.
  static func occurrences(of run: [String], in words: [String]) -> Int {
    guard !run.isEmpty, words.count >= run.count else { return 0 }
    return (0 ... words.count - run.count).filter { Array(words[$0 ..< $0 + run.count]) == run }.count
  }

  /// The corrected sentence with the learner's words put back wherever the model wrote a word the
  /// dictionary doesn't know: over one it does ("problème" → "probléme"), or over another word it
  /// doesn't know either ("fêté" → "célébré" when neither verb is listed, "déconseillé" →
  /// "déconseilli"). The dictionary can stand behind neither change, so the learner's words stay. The
  /// same unlisted word spelt again is a fix, though (`isSameUnlistedWord`: "révise" → "révises",
  /// "courament" → "couramment", "Montreal" → "Montréal").
  static func keepingKnownWords(input: String, inputTokens: [Tokenizer.Token], corrected: String, lexicon: Lexicon) -> String {
    let correctedTokens = Tokenizer.tokens(corrected)
    var edits: [(range: Range<String.Index>, with: String)] = []
    func respells(_ w: Tokenizer.Token, _ r: Tokenizer.Token) -> Bool {
      !lexicon.knows(w.key) && isSameUnlistedWord(w.key, r.key)
    }
    for hunk in WordDiff.hunks(inputTokens.map(\.key), correctedTokens.map(\.key)) where !hunk.old.isEmpty && !hunk.new.isEmpty {
      let wrong = Array(inputTokens[hunk.old])
      let right = Array(correctedTokens[hunk.new])
      if wrong.count == right.count {
        // Word for word ("la problème" → "le probléme"): keep the fixes, put back the unknown words.
        for (w, r) in zip(wrong, right) where w.key != r.key && !lexicon.knows(r.key) && !respells(w, r) {
          edits.append((r.range, w.text))
        }
      } else if right.contains(where: { r in !lexicon.knows(r.key) && !wrong.contains { $0.key == r.key || respells($0, r) } }),
                let first = right.first, let last = right.last {
        edits.append((first.range.lowerBound ..< last.range.upperBound, Tokenizer.text(of: wrong, in: input)))
      }
    }
    return replacing(edits, in: corrected)
  }

  /// Whether the model's word is the learner's word spelt right, when the dictionary knows neither:
  /// accents added where the learner wrote none ("Montreal" → "Montréal"), another ending on the same
  /// stem ("révise" → "révises", "révisé"), or an adverb in -ment respelt inside ("courament" →
  /// "couramment"). A respelling never takes away an accent the learner wrote: "bibliothécaire" →
  /// "bibliothecaire" and "révisé" → "révise" go back, as a correct word the model got wrong. Two
  /// different words ("griffonné" → "gribouillé") are not one, and neither is a word and a non-word made
  /// from it by changing its ending ("déconseillé" → "déconseilli").
  static func isSameUnlistedWord(_ learner: String, _ model: String) -> Bool {
    func plain(_ s: String) -> String { s.folding(options: .diacriticInsensitive, locale: nil) }
    if isAccentOnly(learner, model) {
      return zip(learner, model).allSatisfy { a, b in a == b || String(a) == plain(String(b)) }
    }
    func accents(_ s: String) -> Int { s.filter { String($0) != plain(String($0)) }.count }
    guard accents(model) >= accents(learner) else { return false }
    if stem(learner) == stem(model) { return true }
    return learner.hasSuffix("ment") && model.hasSuffix("ment") && RewriteGuard.isRespelling(learner, model)
  }

  /// A word without its ending: -e, -es, -ent, -ez, -ons, -s, -é, -ée, -és, -ées or -er ("révises" →
  /// "révis"). An adverb in -amment, -emment or -ment is read as its adjective first ("couramment" →
  /// "courant", "heureusement" → "heureuse" → "heureus").
  static func stem(_ word: String) -> String {
    var w = word
    if w.hasSuffix("amment") {
      w = String(w.dropLast(6)) + "ant"
    } else if w.hasSuffix("emment") {
      w = String(w.dropLast(6)) + "ent"
    } else if w.hasSuffix("ment"), w.count > 6 {
      w = String(w.dropLast(4))
    }
    for ending in ["ées", "ent", "ons", "ez", "es", "ée", "és", "er", "e", "s", "é"] where w.hasSuffix(ending) && w.count - ending.count >= 3 {
      return String(w.dropLast(ending.count))
    }
    return w
  }

  /// Whether two words differ only in accents ("fenêtre", "fenétre").
  static func isAccentOnly(_ a: String, _ b: String) -> Bool {
    a != b && a.folding(options: .diacriticInsensitive, locale: nil) == b.folding(options: .diacriticInsensitive, locale: nil)
  }

  /// The corrected sentence with the learner's own words put back wherever a change is not a fix the
  /// dictionary can stand behind: a change of meaning (`RewriteGuard.changesMeaning`), a standard
  /// preposition swapped for a looser one (`RewriteGuard.replacesStandardPreposition`), or an adjective
  /// or participle moved away from the agreement the sentence fixes (`RewriteGuard.breaksAgreement`).
  /// A grammar fix in the same stretch as a change of meaning stays only when the dictionary explains
  /// it on its own: "le resto a devenu" → "le restaurant est devenu" keeps "est" (devenir takes être)
  /// and puts "resto" back.
  static func keepingLearnersMeaning(input: String, inputTokens: [Tokenizer.Token], corrected: String, lexicon: Lexicon) -> String {
    let correctedTokens = Tokenizer.tokens(corrected)
    var edits: [(range: Range<String.Index>, with: String)] = []
    for hunk in WordDiff.hunks(inputTokens.map(\.key), correctedTokens.map(\.key)) {
      let pieces = RewriteGuard.pieces(old: hunk.old, new: hunk.new, inputTokens: inputTokens, correctedTokens: correctedTokens, lexicon: lexicon)
      let meaning = pieces.map {
        RewriteGuard.changesMeaning($0, inputTokens: inputTokens, correctedTokens: correctedTokens, corrected: corrected, lexicon: lexicon)
          || RewriteGuard.replacesStandardPreposition($0, inputTokens: inputTokens, correctedTokens: correctedTokens)
      }
      // A word only added after the other changes ("jouent ensemble", "payer l'addition") goes on its own
      // and leaves them be. One added before another change may be what that change follows ("je mange"
      // → "je vais manger"), so it makes the stretch mixed.
      let mixed = pieces.indices.contains { k in
        meaning[k] && (!pieces[k].old.isEmpty || pieces[(k + 1)...].contains { !$0.old.isEmpty })
      }
      let keep = pieces.indices.map { k -> Bool in
        let piece = pieces[k]
        if meaning[k] { return false }
        if mixed {
          let following = Array(correctedTokens[piece.new.upperBound...].prefix(3)).map(\.key)
          let fact = DiffExplainer.explain(wrong: inputTokens[piece.old].map(\.key), right: correctedTokens[piece.new].map(\.key), following: following, lexicon: lexicon)
          // In a word-for-word stretch, an adjective or participle changing its agreement stands on its
          // own ("arrivé à" → "arrivée a" keeps "arrivée"; the agreement check below still applies). A
          // verb form may only fit the rewrite ("on est" → "nous sommes", "sans payer" → "payé").
          let wordForWord = hunk.old.count == hunk.new.count
          let agreementOnly = piece.old.count == 1 && piece.new.count == 1
            && !lexicon.lemmas(of: inputTokens[piece.old.lowerBound].key).isDisjoint(with: lexicon.lemmas(of: correctedTokens[piece.new.lowerBound].key))
            && !lexicon.agreements(of: inputTokens[piece.old.lowerBound].key).isEmpty
            && !lexicon.agreements(of: correctedTokens[piece.new.lowerBound].key).isEmpty
          if fact == nil, !(wordForWord && agreementOnly) { return false }
        }
        return !RewriteGuard.breaksAgreement(piece, inputTokens: inputTokens, correctedTokens: correctedTokens, corrected: corrected, lexicon: lexicon)
      }
      guard keep.contains(false) else { continue }

      // The stretch as it will read: the kept fixes, and the learner's words everywhere else.
      var text = ""
      if keep.contains(true) {
        for (k, piece) in pieces.enumerated() {
          let segment = keep[k] ? Tokenizer.text(of: Array(correctedTokens[piece.new]), in: corrected) : Tokenizer.text(of: Array(inputTokens[piece.old]), in: input)
          guard !segment.isEmpty else { continue }
          if !text.isEmpty, !(text.hasSuffix("'") || text.hasSuffix("’")) { text += " " }
          text += segment
        }
      } else {
        text = Tokenizer.text(of: Array(inputTokens[hunk.old]), in: input)
      }
      let right = Array(correctedTokens[hunk.new])
      if !right.isEmpty, text.isEmpty {
        // Words the model only added go, with the punctuation around them ("allé ét chez" → "allé chez").
        edits.append(removingAdded(hunk.new, at: hunk.old.lowerBound, in: correctedTokens, text: corrected, input: input, inputTokens: inputTokens))
      } else if let first = right.first, let last = right.last {
        edits.append((first.range.lowerBound ..< last.range.upperBound, text))
      } else if !text.isEmpty {
        // Words the model deleted go back in front of the word that followed them, unless the model
        // wrote them elsewhere: putting them back would then write the phrase more often than the learner did.
        // The words counted are the ones going back, which may be only part of the deleted stretch.
        let words = Tokenizer.tokens(text).map(\.key)
        if occurrences(of: words, in: correctedTokens.map(\.key)) + 1 > occurrences(of: words, in: inputTokens.map(\.key)) { continue }
        let elided = text.hasSuffix("'") || text.hasSuffix("’")
        if hunk.new.lowerBound < correctedTokens.count {
          let at = correctedTokens[hunk.new.lowerBound].range.lowerBound
          edits.append((at ..< at, elided ? text : text + " "))
        } else if let previous = correctedTokens.last {
          let at = previous.range.upperBound
          edits.append((at ..< at, " " + text))
        } else {
          return input
        }
      }
    }
    return replacing(edits, in: corrected)
  }

  /// The edit that takes out words the model only added (`run` in `tokens`, at the learner's word index
  /// `at`), with the space and punctuation around them: between two words the learner's own spacing
  /// comes back ("pense, honnêtement, que" → "pense que"), and at the start the word that now opens the
  /// sentence takes the learner's capital ("Finalement, je suis allé" → "Je suis allé"). At the end the
  /// sentence keeps its final punctuation ("au restaurant italien." → "au restaurant.").
  static func removingAdded(_ run: Range<Int>, at p: Int, in tokens: [Tokenizer.Token], text: String, input: String, inputTokens: [Tokenizer.Token]) -> (range: Range<String.Index>, with: String) {
    let lower = run.lowerBound > 0 ? tokens[run.lowerBound - 1].range.upperBound : text.startIndex
    guard run.upperBound < tokens.count, p < inputTokens.count else {
      return (lower ..< tokens[run.upperBound - 1].range.upperBound, "")
    }
    let next = tokens[run.upperBound]
    var upper = next.range.lowerBound
    var with = String(input[(p > 0 ? inputTokens[p - 1].range.upperBound : input.startIndex) ..< inputTokens[p].range.lowerBound])
    if run.lowerBound == 0, p == 0, next.key == inputTokens[0].key, let first = next.text.first, first.isLowercase,
       inputTokens[0].text.first?.isUppercase == true {
      upper = text.index(after: upper)
      with += String(first).uppercased()
    }
    return (lower ..< upper, with)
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

/// Where one change sits in the corrected sentence. A card or a challenge names its words ("la" → "le"),
/// and a short word such as an article can appear several times, so the first match can be another
/// place ("Il a le stylo et la clé" → "… et le clé": the first "le" is before "stylo"). The change's own
/// place in the learner's sentence finds the right one.
enum ChangeSite {
  /// Up to `limit` words after `right` in `corrected`, for the change of `wrong` at word index `at` of
  /// `sentence`. Without `at`, the first place `wrong` appears where the corrected sentence differs; with
  /// no such place, the first place `right` appears.
  static func following(wrong: String, right: String, sentence: String, corrected: String, at: Int?, limit: Int = 3) -> [Tokenizer.Token] {
    let s = Tokenizer.tokens(sentence), c = Tokenizer.tokens(corrected)
    let w = Tokenizer.tokens(wrong).map(\.key), r = Tokenizer.tokens(right).map(\.key)
    let hunks = WordDiff.hunks(s.map(\.key), c.map(\.key))
    func hunk(at place: Int) -> WordDiff.Hunk? {
      let span = place ..< place + w.count
      return hunks.first { h in
        span.isEmpty ? h.old.lowerBound == place : (h.old.overlaps(span) || (h.old.isEmpty && span.contains(h.old.lowerBound)))
      }
    }
    var found: WordDiff.Hunk?
    if let at, at >= 0, at + w.count <= s.count, s[at ..< at + w.count].map(\.key) == w { found = hunk(at: at) }
    if found == nil, !w.isEmpty, s.count >= w.count {
      for start in 0 ... s.count - w.count where s[start ..< start + w.count].map(\.key) == w {
        if let h = hunk(at: start) { found = h; break }
      }
    }
    guard let h = found else {
      guard !right.isEmpty, let range = Tokenizer.find(right, in: corrected) else { return [] }
      return Array(c.filter { $0.range.lowerBound >= range.upperBound }.prefix(limit))
    }
    var end = h.new.upperBound
    if !r.isEmpty {
      let start = CheckPresentation.start(of: right, in: c, near: h.new)
      if start + r.count <= c.count, c[start ..< start + r.count].map(\.key) == r { end = start + r.count }
    }
    return Array(c[end...].prefix(limit))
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

/// Rules that tell a grammar fix from a rewrite. Generic: they read the dictionary and the shape of the
/// change, nothing about particular sentences.
enum RewriteGuard {
  /// One aligned part of a changed stretch, as token positions in the learner's text and the corrected one.
  struct Piece: Equatable {
    let old: Range<Int>
    let new: Range<Int>
  }

  /// Splits a changed stretch into parts: word for word when both sides have as many words, otherwise
  /// by matching forms of the same word ("parti sans payer" → "payé" pairs "payer" with "payé"), with
  /// what is left between the matches as its own part.
  static func pieces(old: Range<Int>, new: Range<Int>, inputTokens: [Tokenizer.Token], correctedTokens: [Tokenizer.Token], lexicon: Lexicon) -> [Piece] {
    if old.count == new.count {
      return zip(old, new).map { Piece(old: $0 ..< $0 + 1, new: $1 ..< $1 + 1) }
    }
    let a = old.map { lemmaKeys(inputTokens[$0].key, lexicon: lexicon) }
    let b = new.map { lemmaKeys(correctedTokens[$0].key, lexicon: lexicon) }
    let n = a.count, m = b.count
    var lcs = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
    for i in stride(from: n - 1, through: 0, by: -1) {
      for j in stride(from: m - 1, through: 0, by: -1) {
        lcs[i][j] = !a[i].isDisjoint(with: b[j]) ? lcs[i + 1][j + 1] + 1 : max(lcs[i + 1][j], lcs[i][j + 1])
      }
    }
    var out: [Piece] = []
    var i = 0, j = 0, gapI = 0, gapJ = 0
    func flush() {
      if gapI < i || gapJ < j { out.append(Piece(old: old.lowerBound + gapI ..< old.lowerBound + i, new: new.lowerBound + gapJ ..< new.lowerBound + j)) }
    }
    while i < n || j < m {
      if i < n, j < m, !a[i].isDisjoint(with: b[j]), lcs[i][j] == lcs[i + 1][j + 1] + 1 {
        flush()
        out.append(Piece(old: old.lowerBound + i ..< old.lowerBound + i + 1, new: new.lowerBound + j ..< new.lowerBound + j + 1))
        i += 1
        j += 1
        gapI = i
        gapJ = j
      } else if j < m, i == n || lcs[i][j + 1] >= lcs[i + 1][j] {
        j += 1
      } else {
        i += 1
      }
    }
    flush()
    return out
  }

  /// Whether a part changes what the learner said rather than how it is written. With no grammar fact
  /// from the dictionary behind it, it is left out:
  /// - words deleted that carry meaning (a noun, verb, adjective, number, or a negation such as "pas");
  /// - the article before a day or time of day deleted ("le jeudi" → "jeudi": every Thursday becomes this one);
  /// - a word swapped for a different word, including a clipped or informal word written out in full
  ///   ("ciné" → "cinéma" is a change of register, not a mistake);
  /// - a phrase replaced by a phrase built from other words ("à la cantine" → "chez nous").
  /// - one subject pronoun swapped for another person ("on" → "nous", "tu" → "vous");
  /// - a small word swapped for a form of avoir or être it sounds like ("à" → "a", "et" → "est") where
  ///   the sentence gives no verb reading: no subject pronoun before it and no past participle after it;
  /// - a negation taken out: "ne" or "n'" deleted, or the word that completes it ("pas", "plus",
  ///   "jamais", "rien", "personne") swapped for another word ("ne marche plus" → "marche toujours");
  /// - an adverb or preposition swapped for its opposite ("toujours" → "jamais", "tôt" → "tard");
  /// - a possessive put where the learner wrote an article, with no gender fix behind it ("un ami" →
  ///   "mon ami" says whose friend it is, and so does "du bureau" → "de mon bureau");
  /// - a past participle after avoir or être swapped for a form that differs only in its accents and is
  ///   no participle ("je suis rentré" → "je suis rentre", "sommes arrivés" → "sommes arrives"): the
  ///   learner's passé composé was right, and the change makes it another tense.
  /// - a verb form swapped for another tense or mood of the same verb that the sentence doesn't call
  ///   for (`changesTense`: "ouvre" → "ouvrira", "sont partis" → "étaient partis");
  /// - "the" added between "à" or "de" and a number ("à trois entreprises" → "aux trois entreprises");
  /// - "en" before a bare noun rewritten as "dans" or "sur" with an article ("en boîte" → "dans une boîte");
  /// - a word added where nothing was that is not a small grammar word, or that the dictionary doesn't
  ///   know ("salle douze" → "salle numéro douze", "allé ét chez"). Two added words are grammar all the
  ///   same: "ans" or "heures" right after the learner's bare number ("j'ai 20" → "j'ai 20 ans"), and
  ///   the one infinitive a verb needs before the learner's noun (`addsMissingInfinitive`).
  /// Articles, prepositions, pronouns and the forms of avoir and être are otherwise grammar, so swapping
  /// them is a fix ("la" → "le", "a" → "est", "il à fini" → "il a fini"), and so is adding one where it
  /// was missing ("à école" → "à l'école", "ne mange" → "ne mange pas"). So is another form of the same
  /// word in the same tense ("allé" → "allée", "ils parle" → "ils parlent"), and a respelling of a word
  /// the dictionary doesn't know into one it does.
  static func changesMeaning(_ piece: Piece, inputTokens: [Tokenizer.Token], correctedTokens: [Tokenizer.Token], corrected: String, lexicon: Lexicon) -> Bool {
    let w = inputTokens[piece.old].map(\.key)
    let r = correctedTokens[piece.new].map(\.key)
    if w.isEmpty {
      if addsUnitAfterNumber(piece, inputTokens: inputTokens, correctedTokens: correctedTokens, lexicon: lexicon) { return false }
      if addsMissingInfinitive(piece, inputTokens: inputTokens, correctedTokens: correctedTokens, lexicon: lexicon) { return false }
      return r.contains { !lexicon.knows($0) || !isGrammarWord($0, lexicon: lexicon) }
    }
    if r.isEmpty {
      if piece.old.contains(where: { dropsTimeArticle(at: $0, inputTokens: inputTokens) }) { return true }
      return piece.old.contains { i in
        let k = inputTokens[i].key
        // A word the learner typed twice in a row can go.
        let repeated = (i > 0 && inputTokens[i - 1].key == k) || (i + 1 < inputTokens.count && inputTokens[i + 1].key == k)
        return !repeated && (!isGrammarWord(k, lexicon: lexicon) || negations.contains(k) || negationMarkers.contains(k))
      }
    }
    if addsPossessive(piece, inputTokens: inputTokens, correctedTokens: correctedTokens, lexicon: lexicon) { return true }
    if addsArticleBeforeNumber(piece, inputTokens: inputTokens, correctedTokens: correctedTokens) { return true }
    if rewritesEn(piece, inputTokens: inputTokens, correctedTokens: correctedTokens) { return true }
    if w.count == 1, r.count == 1 {
      if takesOutNegation(piece, inputTokens: inputTokens, correctedTokens: correctedTokens, lexicon: lexicon) { return true }
      if opposites.contains(where: { $0 == [w[0], r[0]] || $0 == [r[0], w[0]] }) { return true }
      if dropsParticipleAccent(piece, inputTokens: inputTokens, correctedTokens: correctedTokens, lexicon: lexicon) { return true }
      if changesTense(piece, inputTokens: inputTokens, correctedTokens: correctedTokens, corrected: corrected, lexicon: lexicon) { return true }
    }
    let wl = w.map { lemmaKeys($0, lexicon: lexicon) }
    let rl = r.map { lemmaKeys($0, lexicon: lexicon) }
    if w.count == 1, r.count == 1, !wl[0].isDisjoint(with: rl[0]) { return false }
    if w.count == 1, r.count == 1, isClipped(w[0], r[0], lexicon: lexicon) { return true }
    if w.count == 1, r.count == 1, let a = Lexicon.closedClass[w[0]], let b = Lexicon.closedClass[r[0]], a != b,
       personalPronouns.contains(a), personalPronouns.contains(b) { return true }
    if w.count == 1, r.count == 1, Lexicon.isClosedClass(w[0]), !Lexicon.isClosedClass(r[0]), isAuxiliaryForm(r[0], lexicon: lexicon) {
      let at = piece.new.lowerBound
      let afterSubject = at > 0 && subjectWords.contains(correctedTokens[at - 1].key)
      let beforeParticiple = at + 1 < correctedTokens.count && isParticiple(correctedTokens[at + 1].key, lexicon: lexicon)
      if !afterSubject, !beforeParticiple { return true }
    }
    let allW = wl.reduce(into: Set<String>()) { $0.formUnion($1) }
    let allR = rl.reduce(into: Set<String>()) { $0.formUnion($1) }
    let unknown = w.filter { !lexicon.knows($0) }
    // One lower-case word the dictionary doesn't know, replaced by one it does, is a fix of a word that
    // doesn't exist ("lisé" → "lu"); a capitalised one may be a name, so it only counts when respelt.
    let fixesANonWord = w.count == 1 && r.count == 1 && unknown.count == 1 && lexicon.knows(r[0])
      && inputTokens[piece.old.lowerBound].text.first.map { !$0.isUppercase } == true
    let drops = zip(w, wl).contains { word, lemmas in
      guard !isGrammarWord(word, lexicon: lexicon), lemmas.isDisjoint(with: allR) else { return false }
      return lexicon.knows(word) || !(fixesANonWord || r.contains { isRespelling(word, $0) })
    }
    let brings = zip(r, rl).contains { word, lemmas in
      guard !isGrammarWord(word, lexicon: lexicon), lemmas.isDisjoint(with: allW) else { return false }
      return !(fixesANonWord || unknown.contains { isRespelling($0, word) })
    }
    return drops || brings
  }

  /// Whether a part puts a possessive where the learner wrote an article, with no gender fix behind it,
  /// whatever the number of words on either side: "un ami" → "mon ami", "du bureau" → "de mon bureau",
  /// "au travail" → "à mon travail". The possessive says whose it is, which the learner didn't say. A
  /// possessive that fixes the gender stays ("un clé" → "ma clé"), and so does one that replaces another.
  static func addsPossessive(_ piece: Piece, inputTokens: [Tokenizer.Token], correctedTokens: [Tokenizer.Token], lexicon: Lexicon) -> Bool {
    let w = inputTokens[piece.old].map(\.key), r = correctedTokens[piece.new].map(\.key)
    guard !w.isEmpty, !Set(r).isDisjoint(with: possessives), Set(w).isDisjoint(with: possessives),
          !Set(w).isDisjoint(with: articles.union(contractedArticles)) else { return false }
    let following = Array(correctedTokens[piece.new.upperBound...].prefix(3)).map(\.key)
    return DiffExplainer.explain(wrong: w, right: r, following: following, lexicon: lexicon) == nil
  }

  /// Whether a part adds "ans" or "heures" right after a bare number the learner wrote (no noun after
  /// it): "j'ai 20" → "j'ai 20 ans", "il est 8" → "il est 8 heures". French needs the word there;
  /// without it the rest of the fix ("je suis 20" → "j'ai 20") would be half a sentence.
  static func addsUnitAfterNumber(_ piece: Piece, inputTokens: [Tokenizer.Token], correctedTokens: [Tokenizer.Token], lexicon: Lexicon) -> Bool {
    let r = correctedTokens[piece.new].map(\.key)
    let p = piece.old.lowerBound
    guard piece.old.isEmpty, r.count == 1, ["an", "ans", "heure", "heures"].contains(r[0]), p > 0, isNumber(inputTokens[p - 1].key) else { return false }
    guard p < inputTokens.count else { return true }
    let next = inputTokens[p].key
    return Lexicon.isClosedClass(next) || lexicon.lookupNoun(next) == nil
  }

  /// Whether a part adds the one infinitive a verb needs before the learner's noun: "je vais les
  /// courses" → "je vais faire les courses", "il faut attention" → "il faut faire attention". It counts
  /// only when the learner's words after it hold no infinitive, and either a form of aller or pouvoir
  /// comes before it with a noun phrase after it and no place (à, au, aux, en, chez, dans, y) further
  /// on, or a form of falloir comes before it with a noun after it and no determiner. "Je vais au
  /// cinéma", "je vais la voir" and "il faut du temps" already read, so a verb added there is meaning.
  static func addsMissingInfinitive(_ piece: Piece, inputTokens: [Tokenizer.Token], correctedTokens: [Tokenizer.Token], lexicon: Lexicon) -> Bool {
    let r = correctedTokens[piece.new].map(\.key)
    let p = piece.old.lowerBound
    guard piece.old.isEmpty, r.count == 1, lexicon.verbs[r[0]] != nil, piece.new.lowerBound > 0, p < inputTokens.count else { return false }
    let after = inputTokens[p...].map(\.key)
    guard !after.contains(where: { lexicon.verbs[$0] != nil }) else { return false }
    let verb = correctedTokens[piece.new.lowerBound - 1].key
    func isFinite(_ infinitive: String) -> Bool {
      lexicon.lemmas(of: verb).contains(infinitive) && !lexicon.tenses(of: verb, verb: infinitive).isEmpty
    }
    if isFinite("aller") || isFinite("pouvoir") {
      return nounPhraseOpeners.contains(after[0]) && !after.contains { placeWords.contains($0) }
    }
    if isFinite("falloir") {
      return inputTokens[p].text.first?.isLowercase == true && !Lexicon.isClosedClass(after[0]) && lexicon.lookupNoun(after[0]) != nil
    }
    return false
  }

  /// Whether a part puts "the" between a bare "à" or "de" and a number: "à trois entreprises" → "aux
  /// trois entreprises", "de deux amis" → "des deux amis". Three companies become the three companies,
  /// which the learner didn't say. "À le parc" → "au parc" keeps its article and stays a fix. So does
  /// the article before an ordinal ("au 3e étage", "du dix-neuvième siècle"), a date ("du 20 décembre",
  /// "du 3 au 5 mai") or a street number ("au 12 rue Sherbrooke"): French takes it there.
  static func addsArticleBeforeNumber(_ piece: Piece, inputTokens: [Tokenizer.Token], correctedTokens: [Tokenizer.Token]) -> Bool {
    let w = inputTokens[piece.old].map(\.key), r = correctedTokens[piece.new].map(\.key)
    guard w.count == 1, ["à", "de", "d'"].contains(w[0]) else { return false }
    let addsThe = (r.count == 1 && ["au", "aux", "du", "des"].contains(r[0]))
      || (r.count == 2 && r[0] == w[0] && ["le", "la", "l'", "les"].contains(r[1]))
    let after = correctedTokens[piece.new.upperBound...].map(\.key)
    guard addsThe, let number = after.first, isNumber(number) else { return false }
    if isOrdinal(number) { return false }
    if after.count > 1, streetWords.contains(after[1]) { return false }
    // A date: a month after the number, past more numbers and "au", "à", "et" or "ou" ("du 3 au 5 mai").
    let word = after.dropFirst().first { !isNumber($0) && !["au", "à", "et", "ou"].contains($0) }
    return !(word.map(months.contains) ?? false)
  }

  /// An ordinal number: figures with an ordinal ending ("3e", "1er", "2nde", "20ᵉ", "3èmes"), or a word
  /// in -ième ("troisième", "dix-neuvième").
  static func isOrdinal(_ word: String) -> Bool {
    let digits = word.prefix { $0.isNumber }
    guard !digits.isEmpty else { return word.hasSuffix("ième") || word.hasSuffix("ieme") }
    var ending = String(word.dropFirst(digits.count))
    if ending.count > 1, ending.hasSuffix("s") { ending.removeLast() }
    return ["e", "er", "re", "ère", "ème", "eme", "nd", "nde", "ᵉ", "ᵉʳ"].contains(ending)
  }

  /// A number written in figures or in words ("12", "trois", "dix-neuf"); "un" and "une" are left out,
  /// since they are articles too.
  static func isNumber(_ word: String) -> Bool {
    if word.contains(where: \.isNumber) { return true }
    return word.split(separator: "-").first.map { numberWords.contains(String($0)) } ?? false
  }

  /// Whether a part rewrites "en" before a noun with no article as "dans" or "sur" with one: "en boîte de
  /// nuit" → "dans une boîte de nuit", "en terrasse" → "sur la terrasse". "En" takes no article, so the
  /// learner wrote a set phrase and the rewrite says something else. "En le magasin" → "dans le magasin"
  /// keeps the learner's article and stays a fix, and so does "en Canada" → "au Canada".
  static func rewritesEn(_ piece: Piece, inputTokens: [Tokenizer.Token], correctedTokens: [Tokenizer.Token]) -> Bool {
    let w = inputTokens[piece.old].map(\.key), r = correctedTokens[piece.new].map(\.key)
    guard w == ["en"], r.count >= 2, ["dans", "sur"].contains(r[0]),
          r.dropFirst().contains(where: { articles.contains($0) }) else { return false }
    let next = piece.old.upperBound < inputTokens.count ? inputTokens[piece.old.upperBound].key : ""
    return !articles.contains(next) && !contractedArticles.contains(next)
  }

  /// Whether a one-word part swaps a verb form for another tense or mood of the same verb when nothing in
  /// the sentence calls for it: "la piscine ouvre lundi" → "ouvrira", "ils sont partis" → "étaient
  /// partis". The learner's tense was a choice the dictionary can't fault. A change the sentence does
  /// call for stays a fix (`tenseCalledFor`), and so does the futur and the conditionnel mixed up where
  /// their forms differ only by a final "s" ("je voudrai un thé" → "je voudrais", "demain je serais" →
  /// "serai"): that is a slip of spelling. Another person or number in the same tense is agreement, not
  /// a tense change ("ils parle" → "parlent").
  static func changesTense(_ piece: Piece, inputTokens: [Tokenizer.Token], correctedTokens: [Tokenizer.Token], corrected: String, lexicon: Lexicon) -> Bool {
    guard piece.old.count == 1, piece.new.count == 1 else { return false }
    let w = inputTokens[piece.old.lowerBound].key, r = correctedTokens[piece.new.lowerBound].key
    guard w != r else { return false }
    let at = piece.new.lowerBound
    for verb in lexicon.lemmas(of: w).intersection(lexicon.lemmas(of: r)).sorted() where lexicon.verbs[verb] != nil {
      let had = lexicon.tenses(of: w, verb: verb), now = lexicon.tenses(of: r, verb: verb)
      guard !had.isEmpty, !now.isEmpty, had.isDisjoint(with: now) else { continue }
      let futureOrConditional: Set<Lexicon.Tense> = [.futur, .conditionnel]
      if w + "s" == r || r + "s" == w, !had.isDisjoint(with: futureOrConditional), !now.isDisjoint(with: futureOrConditional) { return false }
      let auxiliary = isAuxiliary(verb, at: at, tokens: correctedTokens, lexicon: lexicon)
      return !tenseCalledFor(now, had: had, at: at, tokens: correctedTokens, text: corrected,
                             learner: inputTokens.map(\.key), learnerAt: piece.old.lowerBound, auxiliary: auxiliary, lexicon: lexicon)
    }
    return false
  }

  /// Whether a form of avoir or être at `at` is the auxiliary of a passé composé: a participle follows,
  /// past adverbs or a negation. Être is one only before the participle of a verb that takes être (or
  /// either), or after a reflexive pronoun ("je me suis levé"); before another participle it says how
  /// something is ("le magasin est fermé").
  static func isAuxiliary(_ verb: String, at: Int, tokens: [Tokenizer.Token], lexicon: Lexicon) -> Bool {
    let keys = tokens.map(\.key)
    guard ["être", "avoir"].contains(verb), let p = participle(after: at, in: keys, lexicon: lexicon) else { return false }
    guard verb == "être" else { return true }
    if at > 0, ["me", "m'", "te", "t'", "se", "s'", "nous", "vous"].contains(keys[at - 1]) { return true }
    guard let participleOf = lexicon.verb(forParticiple: keys[p]), let aux = lexicon.auxiliary(of: participleOf) else { return true }
    return aux != "avoir"
  }

  /// Whether the sentence calls for the new tense (`changesTense`). `at` is the verb's place in the
  /// corrected sentence (`tokens`, `text`), `learnerAt` its place in the learner's sentence. The other
  /// verbs and the time words are read from the learner's own sentence, never the model's rewrite.
  /// - the subjonctif after "que" ("il faut que tu fais" → "fasses"), and the présent there when the
  ///   learner's form reads as présent or subjonctif (not "fermera" → "ferme"). A form that is présent
  ///   and subjonctif alike ("ferme") counts as the présent;
  /// - in a sentence with "si": the futur and the conditionnel swapped ("si j'avais le temps, je lirai"
  ///   → "lirais"), or the conditionnel beside an imparfait; never a présent made futur ("s'il pleut, je
  ///   reste" stays). "S'il vous plaît" and "s'il te plaît" are no "si";
  /// - the imparfait or the présent at the head of a clause opened by "si" ("si j'aurais su" → "si
  ///   j'avais su", "si ma petite sœur aurait le temps" → "avait");
  /// - the futur for a présent in a clause opened by "quand", "lorsque", "dès que" or "aussitôt que",
  ///   when the learner's sentence has another verb in the futur ("quand j'arrive, je t'appellerai");
  /// - the imparfait for a présent beside another verb in the imparfait ("quand j'étais petite, je vais"
  ///   → "j'allais"), or after a past-time word ("hier", "avant-hier", "autrefois", "l'année dernière",
  ///   "il y a deux ans"), unless a present-time word is there too ("maintenant", "actuellement",
  ///   "aujourd'hui"). Not for an auxiliary: a passé composé beside an imparfait is plain French ("il
  ///   pleuvait quand nous sommes sortis"), and "étions sortis" says something else.
  static func tenseCalledFor(_ now: Set<Lexicon.Tense>, had: Set<Lexicon.Tense>, at: Int, tokens: [Tokenizer.Token], text: String,
                             learner: [String], learnerAt: Int, auxiliary: Bool, lexicon: Lexicon) -> Bool {
    let keys = tokens.map(\.key)
    let que = keys[..<at].contains { $0 == "que" || $0 == "qu'" }
    if que, now.contains(.subjonctif), !now.contains(.present) { return true }
    if que, now.contains(.present), !had.isDisjoint(with: [.present, .subjonctif]) { return true }
    if keys.indices.contains(where: { isSi(at: $0, keys: keys) }) {
      if now.contains(.conditionnel) && had.contains(.futur) || now.contains(.futur) && had.contains(.conditionnel) { return true }
      if now.contains(.conditionnel), hasOtherVerb(in: .imparfait, learner, except: learnerAt, lexicon: lexicon) { return true }
    }
    let opener = clauseOpener(of: at, tokens: tokens, text: text)
    if let o = opener, isSi(at: o, keys: keys), now.contains(.imparfait) || now.contains(.present) { return true }
    if let o = opener, opensTimeClause(at: o, keys: keys), now.contains(.futur), had.contains(.present),
       hasOtherVerb(in: .futur, learner, except: learnerAt, lexicon: lexicon) { return true }
    if !auxiliary, now.contains(.imparfait), had.contains(.present), !learner.contains(where: presentTimeWords.contains) {
      return hasOtherVerb(in: .imparfait, learner, except: learnerAt, lexicon: lexicon) || hasPastTimeWord(learner)
    }
    return false
  }

  /// "si" as "if" ("si j'avais"), and "s'" before "il" or "ils" ("s'il pleut"), but not "s'il vous plaît"
  /// or "s'il te plaît".
  private static func isSi(at i: Int, keys: [String]) -> Bool {
    if keys[i] == "si" { return true }
    guard keys[i] == "s'", i + 1 < keys.count, ["il", "ils"].contains(keys[i + 1]) else { return false }
    return !(i + 3 < keys.count && ["vous", "te"].contains(keys[i + 2]) && ["plaît", "plait"].contains(keys[i + 3]))
  }

  /// The word that opens the clause of the word at `index` ("si", "quand", "que"): the nearest one
  /// before it with no punctuation between; nil when the clause starts after a comma or with the sentence.
  static func clauseOpener(of index: Int, tokens: [Tokenizer.Token], text: String) -> Int? {
    let keys = tokens.map(\.key)
    var j = index - 1
    while j >= 0 {
      if breaks(between: tokens[j], tokens[j + 1], in: text) { return nil }
      if clauseWords.contains(keys[j]) || isSi(at: j, keys: keys) { return j }
      j -= 1
    }
    return nil
  }

  /// "quand", "lorsque", "dès que" and "aussitôt que": a clause about when something will happen.
  private static func opensTimeClause(at i: Int, keys: [String]) -> Bool {
    if ["quand", "lorsque", "lorsqu'"].contains(keys[i]) { return true }
    return ["que", "qu'"].contains(keys[i]) && i > 0 && ["dès", "aussitôt"].contains(keys[i - 1])
  }

  /// Whether the learner's sentence has a verb in `tense` besides the one at `except`. A word the
  /// dictionary has as a noun right after a determiner is the noun ("les avions", not "nous avions").
  static func hasOtherVerb(in tense: Lexicon.Tense, _ words: [String], except: Int, lexicon: Lexicon) -> Bool {
    words.indices.contains { i in
      guard i != except else { return false }
      if i > 0, determiners[words[i - 1]] != nil, lexicon.lookupNoun(words[i]) != nil { return false }
      return lexicon.lemmas(of: words[i]).contains { lexicon.tenses(of: words[i], verb: $0).contains(tense) }
    }
  }

  /// Whether the sentence names a past time: "hier", "avant-hier", "autrefois", "dernier" beside a time
  /// word ("l'année dernière", "la dernière fois"), or "il y a" with a span of time ("il y a deux ans";
  /// not "il y a un an que", which runs up to now).
  static func hasPastTimeWord(_ words: [String]) -> Bool {
    words.indices.contains { i in
      let w = words[i]
      if ["hier", "avant-hier", "autrefois"].contains(w) { return true }
      if ["dernier", "dernière", "derniers", "dernières"].contains(w) {
        return (i > 0 && timeWords.contains(words[i - 1])) || (i + 1 < words.count && timeWords.contains(words[i + 1]))
      }
      guard w == "il", i + 3 < words.count, words[i + 1] == "y", words[i + 2] == "a" else { return false }
      guard let span = (i + 3 ... min(i + 4, words.count - 1)).first(where: { spanWords.contains(words[$0]) }) else { return false }
      return !(span + 1 < words.count && ["que", "qu'"].contains(words[span + 1]))
    }
  }

  /// Whether a past participle follows the word at `index`, with only adverbs or a negation between:
  /// the word is then an auxiliary ("sont venus", "n'avait pas fini").
  static func participleFollows(_ index: Int, tokens: [Tokenizer.Token], lexicon: Lexicon) -> Bool {
    participle(after: index, in: tokens.map(\.key), lexicon: lexicon) != nil
  }

  /// Where the past participle after the word at `index` is, with only adverbs or a negation between
  /// ("est venu", "n'a pas fini"); nil when the next other word is no participle.
  static func participle(after index: Int, in words: [String], lexicon: Lexicon) -> Int? {
    var j = index + 1
    while j < words.count, adverbs.contains(words[j]) || negationMarkers.contains(words[j]) { j += 1 }
    return j < words.count && isParticiple(words[j], lexicon: lexicon) ? j : nil
  }

  /// Whether a word is a past participle. A small grammar word never is: "lui" is the participle of
  /// luire too, but in "à lui" and "chez lui" it is the pronoun.
  static func isParticiple(_ word: String, lexicon: Lexicon) -> Bool {
    !Lexicon.isClosedClass(word) && lexicon.isPastParticiple(word)
  }

  /// Whether the word at `i` is an article the learner wrote right before a day or a time of day, in
  /// the form that noun takes: "le jeudi" (every Thursday), "la nuit", "les lundis", "l'après-midi".
  /// Deleting it changes the meaning ("jeudi" is this Thursday), so the learner's words stay. An article
  /// of the wrong form there ("la jeudi") is a mistake, and deleting it stays a fix. So is deleting one
  /// of a doubled article ("le le jeudi"), and the article before a weekday with "dernier" or "prochain"
  /// ("le samedi dernier" → "samedi dernier": that one takes no article).
  static func dropsTimeArticle(at i: Int, inputTokens: [Tokenizer.Token]) -> Bool {
    guard i + 1 < inputTokens.count else { return false }
    let article = inputTokens[i].key, noun = inputTokens[i + 1].key
    if i > 0, inputTokens[i - 1].key == article { return false }
    if weekdays.contains(noun), i + 2 < inputTokens.count, ["dernier", "prochain"].contains(inputTokens[i + 2].key) { return false }
    switch article {
    case "le": return timeNouns[noun] == "m"
    case "la": return timeNouns[noun] == "f"
    case "l'": return timeNouns[noun] != nil && noun.first.map { "aeiouéèêh".contains($0) } == true
    case "les":
      guard noun.hasSuffix("s") else { return false }
      return timeNouns[String(noun.dropLast())] != nil
    default: return false
    }
  }

  /// Whether a one-word part swaps the word that completes a negation ("pas", "plus", "jamais", "rien",
  /// "personne") for another word, where the learner's sentence has "ne" or "n'" shortly before it.
  /// Another form of the same word is agreement, not a negation taken out: "aucun idée" → "aucune
  /// idée", "ces personne" → "ces personnes".
  static func takesOutNegation(_ piece: Piece, inputTokens: [Tokenizer.Token], correctedTokens: [Tokenizer.Token], lexicon: Lexicon) -> Bool {
    guard piece.old.count == 1, piece.new.count == 1 else { return false }
    let i = piece.old.lowerBound
    let w = inputTokens[i].key, r = correctedTokens[piece.new.lowerBound].key
    guard w != r, negations.contains(w), lemmaKeys(w, lexicon: lexicon).isDisjoint(with: lemmaKeys(r, lexicon: lexicon)) else { return false }
    return inputTokens[max(0, i - 4) ..< i].contains { negationMarkers.contains($0.key) }
  }

  /// Whether a one-word part is a past participle the learner wrote after a form of avoir or être
  /// (adverbs and "ne" may sit between), swapped for a known word that differs only in its accents and
  /// is not a participle: "je suis rentré" → "rentre". A real accent fix goes the other way ("il a
  /// mange" → "mangé": the learner's word is no participle) and stays.
  static func dropsParticipleAccent(_ piece: Piece, inputTokens: [Tokenizer.Token], correctedTokens: [Tokenizer.Token], lexicon: Lexicon) -> Bool {
    guard piece.old.count == 1, piece.new.count == 1 else { return false }
    let i = piece.old.lowerBound
    let w = inputTokens[i].key, r = correctedTokens[piece.new.lowerBound].key
    guard CheckPresentation.isAccentOnly(w, r), !Lexicon.isClosedClass(w), lexicon.isPastParticiple(w),
          !lexicon.isPastParticiple(r), lexicon.knows(r) else { return false }
    var j = i - 1
    while j >= 0, adverbs.contains(inputTokens[j].key) || negationMarkers.contains(inputTokens[j].key) { j -= 1 }
    guard j >= 0 else { return false }
    let before = inputTokens[j].key
    return !Lexicon.isClosedClass(before) && isAuxiliaryForm(before, lexicon: lexicon)
  }

  /// Whether a one-word part swaps "à" for "en" before a vehicle you ride on or before "pied" ("à vélo"
  /// → "en vélo", "à pied" → "en pied"). "À" is the standard form there, so the learner's words were
  /// right; "en vélo" → "à vélo" stays a fix, and so does "à voiture" → "en voiture".
  static func replacesStandardPreposition(_ piece: Piece, inputTokens: [Tokenizer.Token], correctedTokens: [Tokenizer.Token]) -> Bool {
    guard piece.old.count == 1, piece.new.count == 1 else { return false }
    let i = piece.old.lowerBound, j = piece.new.lowerBound
    guard inputTokens[i].key == "à", correctedTokens[j].key == "en",
          i + 1 < inputTokens.count, j + 1 < correctedTokens.count else { return false }
    let next = inputTokens[i + 1].key
    return next == correctedTokens[j + 1].key && ridden.contains(next)
  }

  /// Whether a one-word part moves an adjective or past participle away from the gender and number the
  /// sentence fixes for it, when the learner's form already agreed: "la route est glacée" → "glacé".
  /// The head is the noun right before it with its determiner ("une route glacée"), or the subject of
  /// être, sembler, devenir, rester or paraître ("la route est glacée", "elles sont devenues"). When the
  /// sentence doesn't settle it (two nouns that disagree, a pronoun like "je", a reflexive), the change stays.
  static func breaksAgreement(_ piece: Piece, inputTokens: [Tokenizer.Token], correctedTokens: [Tokenizer.Token], corrected: String, lexicon: Lexicon) -> Bool {
    guard piece.old.count == 1, piece.new.count == 1 else { return false }
    let w = inputTokens[piece.old.lowerBound].key
    let r = correctedTokens[piece.new.lowerBound].key
    guard w != r, !lexicon.lemmas(of: w).isDisjoint(with: lexicon.lemmas(of: r)) else { return false }
    let had = lexicon.agreements(of: w), now = lexicon.agreements(of: r)
    guard !had.isEmpty, !now.isEmpty,
          let head = head(of: piece.new.lowerBound, tokens: correctedTokens, text: corrected, lexicon: lexicon) else { return false }
    return had.contains(head) && !now.contains(head)
  }

  /// The gender and number the word at `index` must agree with, when the sentence settles it.
  static func head(of index: Int, tokens: [Tokenizer.Token], text: String, lexicon: Lexicon) -> Lexicon.Agreement? {
    guard index > 0 else { return nil }
    func joined(_ a: Int) -> Bool { !breaks(between: tokens[a], tokens[a + 1], in: text) }
    // Attributive: right after a noun and its determiner.
    if joined(index - 1), let np = nounPhrase(endingAt: index - 1, tokens: tokens, text: text, lexicon: lexicon) { return np }
    // Predicative: after a linking verb, with only adverbs between.
    var j = index - 1
    while j >= 0, joined(j), adverbs.contains(tokens[j].key) { j -= 1 }
    guard j >= 0, joined(j), !lexicon.lemmas(of: tokens[j].key).isDisjoint(with: linkingVerbs) else { return nil }
    // The subject, past "ne", adverbs and an auxiliary ("n'est pas", "a été", "est devenue").
    var s = j - 1
    while s >= 0, joined(s), skippedBeforeVerb(tokens[s].key, lexicon: lexicon) { s -= 1 }
    guard s >= 0, joined(s) else { return nil }
    if let pronoun = subjectPronouns[tokens[s].key] { return pronoun }
    guard nounPhrase(endingAt: s, tokens: tokens, text: text, lexicon: lexicon) != nil else { return nil }
    // Every noun in the subject must agree the same way: "le chat de ma voisine" doesn't settle it.
    var start = s
    while start > 0, joined(start - 1), !clauseWords.contains(tokens[start - 1].key) { start -= 1 }
    let found = Set((start ... s).compactMap { nounPhrase(endingAt: $0, tokens: tokens, text: text, lexicon: lexicon) })
    return found.count == 1 ? found.first : nil
  }

  /// A noun with its determiner (and at most one adjective between): "la route", "une petite route".
  static func nounPhrase(endingAt k: Int, tokens: [Tokenizer.Token], text: String, lexicon: Lexicon) -> Lexicon.Agreement? {
    // "est" and "été" are nouns too, but next to a determiner they are far more often the verb.
    guard k > 0, !isGrammarWord(tokens[k].key, lexicon: lexicon), let noun = lexicon.lookupNoun(tokens[k].key) else { return nil }
    var d = k - 1
    if determiners[tokens[d].key] == nil, !lexicon.agreements(of: tokens[d].key).isEmpty, d > 0,
       !breaks(between: tokens[d], tokens[d + 1], in: text) { d -= 1 }
    guard !breaks(between: tokens[d], tokens[d + 1], in: text), let det = determiners[tokens[d].key] else { return nil }
    // An epicene noun takes the determiner's gender; a determiner that disagrees with the dictionary
    // leaves it unsettled (a gender mistake, or a noun with two genders).
    let gender: String
    switch (noun.gender, det.gender) {
    case ("mf", nil): return nil
    case let ("mf", g?): gender = g
    case let (g, nil): gender = g
    case let (g, dg?): if g != dg { return nil }; gender = g
    }
    return Lexicon.Agreement(gender: gender, plural: det.plural)
  }

  /// Whether punctuation separates two neighbouring tokens.
  static func breaks(between a: Tokenizer.Token, _ b: Tokenizer.Token, in text: String) -> Bool {
    guard a.range.upperBound <= b.range.lowerBound else { return true }
    return text[a.range.upperBound ..< b.range.lowerBound].contains { ",;:.!?()«»\"".contains($0) }
  }

  /// Articles, prepositions, pronouns, conjunctions and the forms of avoir and être.
  static func isGrammarWord(_ word: String, lexicon: Lexicon) -> Bool {
    Lexicon.isClosedClass(word) || isAuxiliaryForm(word, lexicon: lexicon)
  }

  /// A form of avoir or être ("a", "est", "sont").
  static func isAuxiliaryForm(_ word: String, lexicon: Lexicon) -> Bool {
    !lexicon.lemmas(of: word).isDisjoint(with: ["être", "avoir"])
  }

  /// A word and the lemmas it is a form of.
  static func lemmaKeys(_ word: String, lexicon: Lexicon) -> Set<String> {
    lexicon.lemmas(of: word).union([word])
  }

  /// "ciné" → "cinéma", "appli" → "application": the short form written out.
  static func isClipped(_ short: String, _ long: String, lexicon: Lexicon) -> Bool {
    let s = short.folding(options: .diacriticInsensitive, locale: nil)
    let l = long.folding(options: .diacriticInsensitive, locale: nil)
    return s.count >= 2 && l.count >= s.count + 2 && l.hasPrefix(s)
      && !isGrammarWord(short, lexicon: lexicon) && !isGrammarWord(long, lexicon: lexicon)
  }

  /// A word the dictionary doesn't know, spelt right: the accents, or one or two letters.
  static func isRespelling(_ a: String, _ b: String) -> Bool {
    let x = Array(a.folding(options: .diacriticInsensitive, locale: nil))
    let y = Array(b.folding(options: .diacriticInsensitive, locale: nil))
    if x == y { return true }
    guard !x.isEmpty, !y.isEmpty else { return false }
    // Edit distance, one row at a time.
    var row = Array(0 ... y.count)
    for i in 1 ... x.count {
      var next = [i] + Array(repeating: 0, count: y.count)
      for j in 1 ... y.count {
        next[j] = min(row[j] + 1, next[j - 1] + 1, row[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
      }
      row = next
    }
    let distance = row[y.count]
    return distance <= 2 && distance < min(x.count, y.count)
  }

  private static let personalPronouns: Set<String> = ["je", "tu", "il", "elle", "on", "nous", "vous"]
  private static let subjectWords: Set<String> = ["je", "j'", "tu", "il", "elle", "on", "nous", "vous", "ils", "elles", "c'", "ce", "qui"]
  private static let negations: Set<String> = ["pas", "jamais", "plus", "rien", "personne", "aucun", "aucune", "ni"]
  private static let negationMarkers: Set<String> = ["ne", "n'"]
  /// Pairs of words with opposite meanings that the closed-class list would otherwise treat as grammar.
  private static let opposites: [[String]] = [
    ["toujours", "jamais"], ["souvent", "jamais"], ["souvent", "rarement"], ["tôt", "tard"], ["hier", "demain"],
    ["avant", "après"], ["plus", "moins"], ["beaucoup", "peu"], ["bien", "mal"], ["oui", "non"],
    ["devant", "derrière"], ["avec", "sans"], ["sur", "sous"], ["ici", "là-bas"], ["près", "loin"],
  ]
  private static let articles: Set<String> = ["le", "la", "l'", "les", "un", "une", "des"]
  private static let numberWords: Set<String> = [
    "deux", "trois", "quatre", "cinq", "six", "sept", "huit", "neuf", "dix", "onze", "douze", "treize",
    "quatorze", "quinze", "seize", "vingt", "trente", "quarante", "cinquante", "soixante", "cent", "mille",
  ]
  /// Days and times of day, with their gender: after "le", "la" or "les" they say "every" or "in the".
  private static let timeNouns: [String: String] = [
    "lundi": "m", "mardi": "m", "mercredi": "m", "jeudi": "m", "vendredi": "m", "samedi": "m", "dimanche": "m",
    "matin": "m", "midi": "m", "après-midi": "m", "soir": "m", "week-end": "m", "weekend": "m",
    "nuit": "f", "matinée": "f", "soirée": "f", "journée": "f", "semaine": "f",
  ]
  private static let weekdays: Set<String> = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]
  private static let months: Set<String> = [
    "janvier", "février", "fevrier", "mars", "avril", "mai", "juin", "juillet", "août", "aout", "septembre", "octobre",
    "novembre", "décembre", "decembre",
  ]
  /// Words of an address after a street number ("12 rue", "4 bis"); not "cours", which is a lesson too.
  private static let streetWords: Set<String> = ["rue", "avenue", "boulevard", "chemin", "place", "route", "allée", "impasse", "quai", "bis", "ter"]
  /// Words that put a sentence in the present: an imparfait there is no fix.
  private static let presentTimeWords: Set<String> = ["maintenant", "actuellement", "aujourd'"]
  /// Times that "dernier" makes past: "l'année dernière", "lundi dernier", "la dernière fois".
  private static let timeWords: Set<String> = weekdays.union([
    "an", "année", "mois", "semaine", "week-end", "weekend", "été", "hiver", "printemps", "automne", "soir", "nuit",
    "matin", "fois", "jour", "siècle",
  ])
  /// Spans of time after "il y a": "il y a deux ans", "il y a longtemps".
  private static let spanWords: Set<String> = [
    "an", "ans", "année", "années", "mois", "semaine", "semaines", "jour", "jours", "heure", "heures", "minute", "minutes",
    "siècle", "siècles", "longtemps",
  ]
  /// "de" or "à" joined with an article: "du bureau" is "de le bureau".
  private static let contractedArticles: Set<String> = ["du", "au", "aux"]
  private static let possessives: Set<String> = ["mon", "ma", "mes", "ton", "ta", "tes", "son", "sa", "ses", "notre", "nos", "votre", "vos", "leur", "leurs"]
  /// Words that open a noun phrase: articles, possessives and demonstratives ("au" and "aux" say where).
  private static let nounPhraseOpeners: Set<String> = articles.union(["du"]).union(possessives).union(["ce", "cet", "cette", "ces"])
  /// Words that say where: after "je vais" they make it a trip, not a missing verb.
  private static let placeWords: Set<String> = ["à", "au", "aux", "en", "chez", "dans", "y"]
  /// Vehicles you sit on, and "pied": "à" is the standard preposition before them.
  private static let ridden: Set<String> = ["vélo", "pied", "cheval", "moto", "scooter", "trottinette"]
  private static let adverbs: Set<String> = ["très", "trop", "assez", "si", "plus", "moins", "aussi", "bien", "vraiment", "toujours", "encore", "déjà", "pas", "jamais", "tellement", "souvent", "parfois", "un", "peu"]
  private static let linkingVerbs: Set<String> = ["être", "sembler", "devenir", "rester", "paraître"]
  private static let clauseWords: Set<String> = ["que", "qu'", "qui", "et", "mais", "ou", "car", "quand", "si", "comme", "parce", "puisque", "puisqu'", "lorsque", "lorsqu'", "où", "dont", "donc"]
  private static let subjectPronouns: [String: Lexicon.Agreement] = [
    "il": .init(gender: "m", plural: false), "elle": .init(gender: "f", plural: false),
    "ils": .init(gender: "m", plural: true), "elles": .init(gender: "f", plural: true),
  ]
  private static let determiners: [String: (gender: String?, plural: Bool)] = [
    "le": ("m", false), "la": ("f", false), "l'": (nil, false), "les": (nil, true),
    "un": ("m", false), "une": ("f", false), "des": (nil, true), "du": ("m", false), "au": ("m", false), "aux": (nil, true),
    "mon": ("m", false), "ma": ("f", false), "mes": (nil, true), "ton": ("m", false), "ta": ("f", false), "tes": (nil, true),
    "son": ("m", false), "sa": ("f", false), "ses": (nil, true), "ce": ("m", false), "cet": ("m", false), "cette": ("f", false),
    "ces": (nil, true), "notre": (nil, false), "votre": (nil, false), "nos": (nil, true), "vos": (nil, true),
    "leur": (nil, false), "leurs": (nil, true), "chaque": (nil, false), "quelques": (nil, true), "plusieurs": (nil, true),
  ]

  /// "ne", adverbs and the forms of avoir and être between a subject and a linking verb.
  private static func skippedBeforeVerb(_ word: String, lexicon: Lexicon) -> Bool {
    ["ne", "n'"].contains(word) || adverbs.contains(word) || !lexicon.lemmas(of: word).isDisjoint(with: ["être", "avoir"]) && !Lexicon.isClosedClass(word)
  }
}

/// Explains a change the model did not, using only the dictionary: a gendered word in front of a noun,
/// or avoir swapped for être in front of a past participle.
enum DiffExplainer {
  static let masculine: Set<String> = ["le", "un", "mon", "ton", "son", "ce", "cet", "du", "au"]
  static let feminine: Set<String> = ["la", "une", "ma", "ta", "sa", "cette"]
  static let avoirForms: Set<String> = ["ai", "as", "a", "avons", "avez", "ont"]
  static let etreForms: Set<String> = ["suis", "es", "est", "sommes", "êtes", "sont"]

  static func explain(wrong: [String], right: [String], following: [String], lexicon: Lexicon) -> String? {
    let w = Set(wrong), r = Set(right)
    // Gender: the corrected words switch the article or possessive in front of the next noun.
    if !w.isDisjoint(with: masculine.union(feminine)) || !r.isDisjoint(with: masculine.union(feminine)) {
      // The first noun after the article is the one it goes with: "la salle de bain" → "le salle de bain"
      // is not backed by "bain is masculine" further on.
      if let noun = firstNoun(in: following, lexicon: lexicon) {
        let usesRightGender = noun.gender == "m" ? !r.isDisjoint(with: masculine) : !r.isDisjoint(with: feminine)
        // Only a fix of the other gender (or a missing article) is about gender: "la garage" → "le garage",
        // not "l'heure" → "une heure".
        let hadOtherGender = wrong.isEmpty || (noun.gender == "m" ? !w.isDisjoint(with: feminine) : !w.isDisjoint(with: masculine))
        if usesRightGender, hadOtherGender { return "\(noun.lemma) is \(noun.gender == "m" ? "masculine" : "feminine")" }
      }
    }
    // Auxiliary: avoir became être (or the other way) before a past participle. Only the participle
    // right after the new auxiliary counts, past adverbs or a negation: in "est arrivé chez lui" the
    // fact is about arriver, never about a word further on.
    let toEtre = !w.isDisjoint(with: avoirForms) && !r.isDisjoint(with: etreForms)
    let toAvoir = !w.isDisjoint(with: etreForms) && !r.isDisjoint(with: avoirForms)
    if toEtre || toAvoir {
      let words = right + following
      for k in right.indices where (toEtre ? etreForms : avoirForms).contains(right[k]) {
        guard let p = RewriteGuard.participle(after: k, in: words, lexicon: lexicon),
              let verb = lexicon.verb(forParticiple: words[p]), let aux = lexicon.auxiliary(of: verb) else { continue }
        if (toEtre && aux == "être") || (toAvoir && aux == "avoir") {
          return "\(verb) takes \(aux) in the passé composé"
        }
      }
    }
    return nil
  }

  /// The noun an article goes with: the first noun among `words`, so a later noun never speaks for the
  /// article. An adjective of either gender before it (jeune) is passed over; a noun of either gender
  /// (élève, livre) settles nothing, so there is none. A noun Lexique uses mostly as an adjective or
  /// determiner (`Lexicon.isModifier`: autre, seul, petite) is the adjective of the word after it, so
  /// "une autre fois" is about "fois"; with no noun or adjective after it, nothing settles the article.
  /// The word after it must not be a verb form either: "est" and "sort" are nouns too (east, fate), so
  /// in "la vidéo est drôle" the modifier list would otherwise hand the article to "est". A verb form
  /// the modifier agrees with is still its noun ("une autre classe", "une petite fête": classer and fêter
  /// are verbs too), unless it is a form of avoir or être.
  static func firstNoun(in words: [String], lexicon: Lexicon) -> Lexicon.NounFact? {
    for (i, word) in words.enumerated() {
      guard let noun = lexicon.lookupNoun(word) else { continue }
      if lexicon.isModifier(word) {
        let next = i + 1 < words.count ? words[i + 1] : nil
        if let next, lexicon.lookupNoun(next) != nil || lexicon.adjectiveForms(of: next) != nil,
           !isVerbForm(next, lexicon: lexicon) || agrees(word, withNoun: next, lexicon: lexicon) { continue }
        return nil
      }
      if noun.gender != "mf" { return noun }
      if lexicon.adjectiveForms(of: word) == nil { return nil }
    }
    return nil
  }

  /// A form of a verb the dictionary conjugates ("est", "sort", "porte"), or its past participle.
  static func isVerbForm(_ word: String, lexicon: Lexicon) -> Bool {
    lexicon.lemmas(of: word).contains { lexicon.verbs[$0] != nil }
  }

  /// Whether a modifier has the gender and number of the noun after it ("petite fête", "autres
  /// classes"), so that word reads as its noun even when it is a verb form too. A form of avoir or être
  /// never does ("la vidéo est drôle"), and neither does a word of the other gender ("ma voisine sort").
  static func agrees(_ modifier: String, withNoun word: String, lexicon: Lexicon) -> Bool {
    guard let noun = lexicon.lookupNoun(word), !RewriteGuard.isAuxiliaryForm(word, lexicon: lexicon) else { return false }
    let singular = Lexicon.formKey(word) == Lexicon.formKey(noun.lemma)
    // A noun whose plural is spelt like its singular ("bras") can be either.
    let plural = !singular || noun.plural.map { Lexicon.formKey($0) == Lexicon.formKey(noun.lemma) } == true
    return lexicon.agreements(of: modifier).contains { a in
      (noun.gender == "mf" || a.gender == noun.gender) && (a.plural ? plural : singular)
    }
  }
}

/// Whether the dictionary's correction of a fact shows that the change built on it is wrong and the
/// learner's words were right. Two shapes, both read from the dictionary and the words of the change:
/// - gender: the fact names the noun the changed article goes with (`DiffExplainer.firstNoun`), the
///   learner's article has the dictionary's gender, and the change writes the other one ("la salle" →
///   "le salle" when the dictionary says salle is feminine);
/// - auxiliary: the fact names the verb whose participle follows, the learner wrote the dictionary's
///   auxiliary, and the change swaps it for the other ("est arrivé" → "a arrivé", arriver takes être).
/// The check screen, "Why?" and the notebook use it the same way.
enum ChangeRefutation {
  static func refutes(kind: String, word: String, dictionary: String, wrong: [String], right: [String], following: [String], lexicon: Lexicon = .shared) -> Bool {
    let hunks = WordDiff.hunks(wrong, right).filter { !$0.old.isEmpty && !$0.new.isEmpty }
    if let gender = FactVerifier.statedGender(dictionary) {
      guard let noun = lexicon.lookupNoun(word), noun.gender == gender else { return false }
      let (fits, other) = gender == "m" ? (DiffExplainer.masculine, DiffExplainer.feminine) : (DiffExplainer.feminine, DiffExplainer.masculine)
      return hunks.contains { h in
        let after = Array(right[h.new.upperBound...]) + following
        guard DiffExplainer.firstNoun(in: after, lexicon: lexicon)?.lemma == noun.lemma else { return false }
        return !Set(wrong[h.old]).isDisjoint(with: fits) && !Set(right[h.new]).isDisjoint(with: other)
      }
    }
    if let aux = FactVerifier.statedAuxiliary(dictionary), let verb = FactVerifier.resolveVerb(word, lexicon: lexicon) {
      let base = Lexicon.stripReflexive(verb).verb
      let (fits, other) = aux == "être" ? (DiffExplainer.etreForms, DiffExplainer.avoirForms) : (DiffExplainer.avoirForms, DiffExplainer.etreForms)
      return hunks.contains { h in
        guard !Set(wrong[h.old]).isDisjoint(with: fits), !Set(right[h.new]).isDisjoint(with: other) else { return false }
        let near = Array(right[h.new.lowerBound...]) + following + Array(wrong[h.old.upperBound...])
        return near.contains { lexicon.verb(forParticiple: $0).map { Lexicon.stripReflexive($0).verb == base } ?? false }
      }
    }
    return false
  }

  /// The word a shown fact names: a noun's singular for a gender, a verb's infinitive for an auxiliary.
  static func subject(_ word: String, gender: Bool, lexicon: Lexicon = .shared) -> String {
    if gender, let noun = lexicon.lookupNoun(word) { return noun.lemma }
    if !gender, let verb = FactVerifier.resolveVerb(word, lexicon: lexicon) { return Lexicon.stripReflexive(verb).verb }
    return Lexicon.normalize(word)
  }
}

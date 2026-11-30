import SwiftUI

/// One checked answer: where it ran, the dictionary's verdict, your sentence marked in blue ink,
/// and a card per change with the grammar facts behind it.
struct ResultView: View {
  let answer: CheckedAnswer
  var mood: Mascot.Mood = .spotted
  /// "You wrote this last week too", by card id.
  var seenNotes: [Int: String] = [:]
  /// A prepared answer ("Try it"): no model wrote it just now, so the source line doesn't name one.
  var prepared = false
  @State private var showDetails = false
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.colorScheme) private var colorScheme

  private var p: CheckPresentation { answer.presentation }
  /// White on the blue banner, ink on the lime one (both modes).
  private var bannerText: Color { p.isClean ? Theme.onHighlighter : Theme.onFill }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      // The headline and the mascot share a row; the source line runs the full width under them. Both sit
      // on a banner, as in the Chrome extension: blue with white text when there is something to fix,
      // lime with ink text when there is nothing to fix.
      VStack(alignment: .leading, spacing: 8) {
        HStack(alignment: .bottom, spacing: 12) {
          Text(p.isClean ? (p.upheld.isEmpty ? "Nothing flagged" : "Nothing to fix") : (p.cards.count == 1 ? "1 thing to fix" : "\(p.cards.count) things to fix"))
            .displayFont(34)
            .foregroundStyle(bannerText)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .padding(.bottom, 4)
          Spacer(minLength: 0)
          if !p.isClean || !p.upheld.isEmpty, !typeSize.isAccessibilitySize {
            Mascot(mood: mood)
              .frame(width: 76)
              .padding(.top, -12)
              // On the blue banner the drop takes its light edge, so it stands out from the blue.
              .environment(\.colorScheme, p.isClean ? colorScheme : .dark)
          }
        }
        SourceLine(answer: answer, prepared: prepared, color: bannerText)
      }
      .padding(.horizontal, 16)
      .padding(.top, 16)
      .padding(.bottom, 14)
      .background(p.isClean ? Theme.highlighter : Theme.fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
      .padding(.top, 14)
      NotebookPage {
        VStack(alignment: .leading, spacing: 14) {
          MarkedSentence(runs: p.runs)
            .accessibilityIdentifier("markedSentence")
          if p.isClean {
            Text(p.upheld.isEmpty
              ? "The model suggested no fixes. The dictionary only checks the fixes it suggests, so a mistake can still slip through."
              : "The dictionary turned down the model's change, so your sentence stays as you wrote it. It only checks the fixes the model suggests, so a mistake can still slip through.")
              .font(.footnote)
              .foregroundStyle(Theme.muted)
              .fixedSize(horizontal: false, vertical: true)
              .accessibilityIdentifier("checkChip")
          } else {
            // The clean sentence, in every result, so the learner can copy it whole.
            VStack(alignment: .leading, spacing: 4) {
              Text("Corrected")
                .displayFont(15, weight: 800, relativeTo: .subheadline)
                .foregroundStyle(Theme.ink)
              Text(p.corrected)
                .font(.body.weight(.medium))
                .foregroundStyle(Theme.ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 12)
            .overlay(alignment: .top) { Rectangle().fill(Theme.ruling).frame(height: 1) }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("correctedSentence")
            VerdictNote(chip: p.chip)
          }
        }
      }

      if p.isClean, p.upheld.isEmpty {
        MascotScene(kind: .clean)
          .scaleEffect(0.8)
          .frame(height: 112)
      }

      ForEach(p.cards) { card in
        // The sentence above already marks each change, and a fact names its word ("bus is
        // masculine"), so only a card without a fact repeats its strike-and-replace.
        MistakeCard(card: card, showsChange: p.cards.count > 1 && card.facts.isEmpty, seenNote: seenNotes[card.id])
          .id(card.id == 0 ? "cards" : "card-\(card.id)")
      }

      // Changes the dictionary turned down: the learner's words stand, with the fact that settles it.
      ForEach(p.upheld) { item in
        UpheldCard(item: item)
          .id(item.id == 0 && p.cards.isEmpty ? "cards" : "upheld-\(item.id)")
      }

      DisclosureGroup(isExpanded: $showDetails) {
        VStack(alignment: .leading, spacing: 6) {
          Text("Took \(String(format: "%.1f", answer.seconds)) seconds")
          if !lookedUp.isEmpty {
            Text("Words the model looked up in the dictionary: \(lookedUp.joined(separator: ", "))")
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .font(.footnote)
        .foregroundStyle(Theme.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
      } label: {
        Text("Details")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(Theme.ink)
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .background(Theme.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
      .accessibilityIdentifier("details")
    }
    .whyContext(answer, prepared: prepared)
  }

  /// Each word the model asked the dictionary about, once, in the order asked.
  private var lookedUp: [String] {
    var seen = Set<String>()
    return answer.toolCalls.flatMap { $0.args.values.sorted() }.filter { seen.insert(Lexicon.normalize($0)).inserted }
  }
}

/// One line for where the answer came from: which model made the fixes, and that a French
/// dictionary checked them. Each fact on a card then says what the dictionary found.
struct SourceLine: View {
  let answer: CheckedAnswer
  var prepared = false
  /// The text colour: secondary grey on the desk, or the banner's own text colour.
  var color: Color = Theme.muted

  private var text: String { Self.text(for: answer, prepared: prepared) }

  /// "Fixed on this iPhone by Apple's on-device model, checked against a French dictionary", or in the
  /// cloud "Fixed in the cloud by gemini-3.5-flash-lite, …": every answer names the model that produced it.
  /// A prepared answer names no model: only the dictionary check on it ran.
  static func text(for answer: CheckedAnswer, prepared: Bool = false) -> String {
    if prepared { return "A prepared answer, checked against a French dictionary on this iPhone" }
    let p = answer.presentation
    let place = answer.ranOnDevice ? "on this iPhone by Apple's on-device model" : "in the cloud by \(answer.cloudModel)"
    if p.isClean { return p.upheld.isEmpty ? "Checked \(place)" : "Checked \(place), then against a French dictionary" }
    if p.chip == .unchecked { return "Fixed \(place)" }
    return "Fixed \(place), checked against a French dictionary"
  }

  var body: some View {
    Label {
      Text(text)
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: prepared ? "doc.text" : answer.ranOnDevice ? "iphone" : "cloud")
    }
    // Where the answer came from is metadata under the headline: footnote size, secondary grey.
    .font(.footnote.weight(.semibold))
    .foregroundStyle(color)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("modelBadge")
  }
}

/// The learner's words in ink on a ruled page; each change struck through in blue with the fix written beside it.
struct MarkedSentence: View {
  let runs: [CheckPresentation.Run]
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    Text(attributed)
      .displayFont(23, weight: 560, relativeTo: .title2)
      .lineSpacing(1)
      .frame(maxWidth: .infinity, alignment: .leading)
      .baselineRuling(23, weight: 560, relativeTo: .title2, lineSpacing: 1)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityLabel(spoken)
  }

  private var attributed: AttributedString {
    var out = AttributedString()
    for run in runs {
      switch run {
      case let .text(t):
        var a = AttributedString(t)
        a.foregroundColor = Theme.ink
        out += a
      case let .kept(t):
        // The learner's words the dictionary kept, on the highlighter like the fact that kept them.
        var a = AttributedString(t)
        a.foregroundColor = Theme.onHighlighter
        a.backgroundColor = Theme.highlighter
        out += a
      case let .change(wrong, right):
        if !wrong.isEmpty {
          var w = AttributedString(wrong)
          w.foregroundColor = Theme.muted
          w.strikethroughStyle = Text.LineStyle(pattern: .solid, color: Theme.pen)
          out += w
          out += AttributedString(" ")
        }
        var r = AttributedString(right)
        r.foregroundColor = Theme.pen
        r.font = Theme.display(23, weight: 800, relativeTo: .title2, typeSize: typeSize)
        out += r
      }
    }
    return out
  }

  private var spoken: String {
    runs.map {
      switch $0 {
      case let .text(t): t
      case let .kept(t): " \(t), kept "
      case let .change(wrong, right):
        // The spaces drawn around a fix are not read out.
        wrong.isEmpty ? " add \(right.trimmingCharacters(in: .whitespaces)) " : " \(wrong), corrected to \(right.trimmingCharacters(in: .whitespaces)) "
      }
    }.joined()
  }
}

/// One change as a single line of text that wraps like a sentence: the struck words, then the fix.
/// Used wherever a change is quoted (cards, Why?, Challenge, My mistakes, the plan), so it reads the
/// same everywhere and never splits into two narrow columns at large text sizes.
struct ChangeText: View {
  let wrong: String
  let right: String
  var size: CGFloat = 17
  var relativeTo: Font.TextStyle = .body
  /// The learner's words stand (a review or the dictionary put them back): ink, not struck.
  var wrongKept = false
  /// The fix was taken back: muted and struck in ink, not blue.
  var rightWithdrawn = false
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    Text(attributed)
      .fixedSize(horizontal: false, vertical: true)
  }

  private var attributed: AttributedString {
    var out = AttributedString()
    if !wrong.isEmpty {
      var w = AttributedString(wrong)
      w.font = Theme.display(size, weight: wrongKept ? 850 : 600, relativeTo: relativeTo, typeSize: typeSize)
      w.foregroundColor = wrongKept ? Theme.ink : Theme.muted
      if !wrongKept { w.strikethroughStyle = Text.LineStyle(pattern: .solid, color: Theme.pen) }
      out += w
      out += AttributedString("  ")
    }
    var r = AttributedString(right.isEmpty ? "remove" : right)
    r.font = Theme.display(size, weight: rightWithdrawn ? 600 : 850, relativeTo: relativeTo, typeSize: typeSize)
    r.foregroundColor = rightWithdrawn ? Theme.muted : Theme.pen
    if rightWithdrawn { r.strikethroughStyle = Text.LineStyle(pattern: .solid, color: Theme.ink) }
    out += r
    return out
  }
}

/// Said only when none of the fixes is a fact the dictionary can look up. Otherwise the source line
/// and each fact's own mark (a tick, or the highlighter where the dictionary overruled the model)
/// already say what the dictionary found.
struct VerdictNote: View {
  let chip: CheckReport.Chip

  var body: some View {
    if chip == .unchecked {
      Text("The dictionary had nothing to check here. It looks up noun genders, verb forms and être or avoir.")
        .font(.footnote)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("checkChip")
    }
  }
}

struct MistakeCard: View {
  let card: CheckPresentation.Card
  /// With several changes, each card names its change; with one, the sentence above already shows it.
  var showsChange = true
  /// From the notebook, when the same word and rule came up before: "You wrote this last week too".
  var seenNote: String? = nil
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    NotebookPage(margin: false) {
      VStack(alignment: .leading, spacing: 10) {
        if showsChange {
          ChangeText(wrong: card.wrong, right: card.right)
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(card.wrong.isEmpty ? "Add \(card.right)" : "\(card.wrong), corrected to \(card.right)")
        }

        // The reason leads, in large type; what the dictionary found sits under it.
        ForEach(Array(card.facts.enumerated()), id: \.offset) { _, fact in
          FactRow(fact: fact, prominent: true)
        }
        if card.facts.isEmpty {
          if let explanation = card.explanation, !explanation.isEmpty {
            // No fact the dictionary can check: the model's words, marked as its own.
            VStack(alignment: .leading, spacing: 4) {
              Text("What the model wrote (not checked)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.muted)
              Text(explanation)
                .font(.callout)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
          } else {
            Text("The model gave no reason for this change.")
              .font(.callout)
              .foregroundStyle(Theme.muted)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        if let seenNote {
          SeenBeforeLine(text: seenNote)
        }
        // Side by side, or one under the other at the accessibility text sizes.
        let buttons = typeSize.isAccessibilitySize
          ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
          : AnyLayout(HStackLayout(spacing: 8))
        buttons {
          WhyButton(card: card)
          // Sends this one correction to a cloud model for review; its answer passes the dictionary too.
          ChallengeButton(card: card)
        }
        // The outlined pills sit 4 pt past the text edge, so their labels read as aligned with the text above.
        .padding(.leading, -4)
      }
    }
    .accessibilityIdentifier("mistakeCard")
  }
}

/// A change the dictionary turned down. The model's fact was wrong and the learner's words fit the
/// dictionary, so the sentence keeps them: "Your words were right: salle is feminine. The model said
/// masculine." Not a fix, so it has no Why or Challenge and is not noted in the notebook.
struct UpheldCard: View {
  let item: CheckPresentation.Upheld

  private var modelSaid: String? {
    if case let .corrected(said) = item.fact.status { return said }
    return nil
  }

  var body: some View {
    NotebookPage(margin: false) {
      VStack(alignment: .leading, spacing: 10) {
        Text("Your words were right")
          .displayFont(20, weight: 850, relativeTo: .title3)
          .foregroundStyle(Theme.ink)
          .fixedSize(horizontal: false, vertical: true)
        // The learner's words in ink; the model's change struck through.
        ChangeText(wrong: item.words, right: item.rejected, wrongKept: true, rightWithdrawn: true)
        VStack(alignment: .leading, spacing: 4) {
          Text(item.fact.text)
            .displayFont(22, weight: 800, relativeTo: .title3)
            .foregroundStyle(Theme.onHighlighter)
            .padding(.horizontal, 4)
            .background(Theme.highlighter, in: RoundedRectangle(cornerRadius: 3))
            .padding(.leading, -4)
            .fixedSize(horizontal: false, vertical: true)
          if let modelSaid {
            Label {
              Text("The model said \(modelSaid).")
                .fixedSize(horizontal: false, vertical: true)
            } icon: {
              Image(systemName: "highlighter")
                .fontWeight(.bold)
            }
            .labelStyle(TightLabelStyle())
            .font(.footnote)
            .foregroundStyle(Theme.ink)
          }
        }
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(item.sentence) \(item.words) stays; the change to \(item.rejected) was turned down.")
    .accessibilityIdentifier("upheldCard")
  }
}

/// A small line on a card: this word and rule are in the notebook already.
struct SeenBeforeLine: View {
  let text: String

  var body: some View {
    Label {
      Text(text)
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: "book.closed")
        .fontWeight(.bold)
    }
    .labelStyle(TightLabelStyle())
    .font(.footnote.weight(.semibold))
    .foregroundStyle(Theme.ink)
    .padding(.top, 2)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("seenBefore")
  }
}

/// One grammar fact and what the dictionary found, on one left edge: the fact, then a small line
/// with the dictionary's mark.
struct FactRow: View {
  let fact: CheckPresentation.FactLine
  /// On a result card the fact is the reason for the change, so it is the largest text on the card.
  var prominent = false
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(fact.text)
        .font(prominent ? Theme.display(22, weight: 800, relativeTo: .title3, typeSize: typeSize) : .headline)
        .foregroundStyle(fact.status.isCorrection ? Theme.onHighlighter : Theme.ink)
        .padding(.horizontal, fact.status.isCorrection ? 4 : 0)
        .background(fact.status.isCorrection ? Theme.highlighter : .clear, in: RoundedRectangle(cornerRadius: 3))
        .padding(.leading, fact.status.isCorrection ? -4 : 0)
        .strikethrough(fact.status == .removed, color: Theme.pen)
        .fixedSize(horizontal: false, vertical: true)
      Label {
        Text(label)
          .fixedSize(horizontal: false, vertical: true)
      } icon: {
        Image(systemName: icon)
          .fontWeight(.bold)
          .foregroundStyle(iconColor)
          // A dictionary tick sits on a lime disc, as in the Chrome extension.
          .background {
            if fact.status.hasTick { Circle().fill(Theme.highlighter).frame(width: 20, height: 20) }
          }
          .padding(.horizontal, fact.status.hasTick ? 3 : 0)
      }
      .labelStyle(TightLabelStyle())
      // The dictionary's verdict is the proof on the card, so it is footnote size, not caption.
      .font(.footnote)
      .foregroundStyle(fact.status.isCorrection ? Theme.ink : Theme.muted)
    }
    .accessibilityElement(children: .combine)
  }

  private var icon: String {
    switch fact.status {
    case .checked, .fromDictionary: "checkmark"
    case .corrected: "highlighter"
    case .removed: "xmark"
    case .unchecked: "questionmark.circle"
    }
  }

  private var iconColor: Color {
    switch fact.status {
    case .removed: Theme.pen
    case .unchecked: Theme.muted
    case .checked, .fromDictionary: Theme.onHighlighter
    default: Theme.ink
    }
  }

  private var label: String {
    switch fact.status {
    case .checked: "Matches the French dictionary"
    case .fromDictionary: "Looked up in the French dictionary"
    case let .corrected(modelSaid): "Corrected by dictionary. The model said \(modelSaid)."
    case .removed: "Removed. The dictionary disagrees and has no single answer."
    case .unchecked: "Not checked. This word isn't in the dictionary."
    }
  }
}

/// An icon and its text with a small gap, so the text starts close to the left edge.
struct TightLabelStyle: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 5) {
      configuration.icon
      configuration.title
    }
  }
}

extension CheckPresentation.FactLine.Status {
  /// The dictionary agreed or supplied the fact: its tick sits on a lime disc.
  var hasTick: Bool { self == .checked || self == .fromDictionary }
}

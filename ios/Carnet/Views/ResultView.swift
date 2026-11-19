import SwiftUI

/// One checked answer: where it ran, the dictionary's verdict, your sentence marked in red pen,
/// and a card per change with the grammar facts behind it.
struct ResultView: View {
  let answer: CheckedAnswer
  var mood: Goutte.Mood = .spotted
  @State private var showDetails = false

  private var p: CheckPresentation { answer.presentation }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(p.isClean ? "Nothing flagged" : (p.cards.count == 1 ? "1 thing to fix" : "\(p.cards.count) things to fix"))
        .font(Theme.display(34))
        .foregroundStyle(Theme.ink)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
        .padding(.top, 14)
      HStack(alignment: .bottom, spacing: 12) {
        WhereItRanBadge(answer: answer)
          .padding(.bottom, 8)
        Spacer(minLength: 0)
        if !p.isClean {
          Goutte(mood: mood)
            .frame(width: 84)
            .padding(.top, -40)
            .padding(.bottom, -6)
        }
      }
      NotebookPage {
        VStack(alignment: .leading, spacing: 14) {
          MarkedSentence(runs: p.runs)
            .accessibilityIdentifier("markedSentence")
          // With several changes the marked sentence gets busy, so the clean version follows it.
          if p.cards.count > 1 {
            VStack(alignment: .leading, spacing: 4) {
              Text("Corrected")
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.muted)
                .textCase(.uppercase)
              Text(p.corrected)
                .font(.body.weight(.medium))
                .foregroundStyle(Theme.ink)
                .textSelection(.enabled)
            }
          }
          VerdictChip(chip: p.chip, nothingShown: p.isClean)
        }
      }

      if p.isClean {
        GoutteScene(kind: .clean)
          .padding(.vertical, 6)
      }

      ForEach(p.cards) { card in
        MistakeCard(card: card)
          .id(card.id == 0 ? "cards" : "card-\(card.id)")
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
    .whyContext(answer)
  }

  /// Each word the model asked the dictionary about, once, in the order asked.
  private var lookedUp: [String] {
    var seen = Set<String>()
    return answer.toolCalls.flatMap { $0.args.values.sorted() }.filter { seen.insert(Lexicon.normalize($0)).inserted }
  }
}

/// Where the answer came from, in plain words: this iPhone or the cloud, the model, and how long it took.
struct WhereItRanBadge: View {
  let answer: CheckedAnswer

  var body: some View {
    Label {
      Text(answer.ranOnDevice ? "Checked on this iPhone with Apple Foundation Models" : "Checked in the cloud with Gemini (\(answer.modelVersion))")
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: answer.ranOnDevice ? "iphone" : "cloud")
    }
    .font(.subheadline.weight(.semibold))
    .foregroundStyle(Theme.ink)
    .accessibilityIdentifier("modelBadge")
  }
}

/// The learner's words in blue ink; each change struck through in red with the fix written beside it.
struct MarkedSentence: View {
  let runs: [CheckPresentation.Run]

  var body: some View {
    Text(attributed)
      .font(Theme.display(23, weight: 560, relativeTo: .title2))
      .lineSpacing(1)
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
        r.font = Theme.display(23, weight: 800, relativeTo: .title2)
        out += r
      }
    }
    return out
  }

  private var spoken: String {
    runs.map {
      switch $0 {
      case let .text(t): t
      case let .change(wrong, right): wrong.isEmpty ? " add \(right) " : " \(wrong), corrected to \(right) "
      }
    }.joined()
  }
}

/// The answer's verdict from the dictionary check, with its reason.
struct VerdictChip: View {
  let chip: CheckReport.Chip
  var nothingShown = false

  private var verdictText: (String, String, String) {
    if nothingShown {
      return ("Nothing flagged", "The model suggested no fixes here. The dictionary checks only the fixes shown, so a mistake can still slip through.", "minus.circle")
    }
    switch chip {
    case .correctedByDictionary: return ("Corrected by dictionary", "The dictionary fixed a grammar fact the model got wrong.", "highlighter")
    case .checked: return ("Checked by dictionary", "Every grammar fact shown here matches the French dictionary.", "checkmark")
    case .unchecked: return ("Unchecked", "Nothing here is a fact the dictionary can look up.", "questionmark.circle")
    }
  }

  var body: some View {
    let (title, reason, icon) = verdictText
    VStack(alignment: .leading, spacing: 4) {
      Label {
        Text(title)
      } icon: {
        Image(systemName: icon)
          .foregroundStyle(nothingShown ? Theme.muted : chip == .checked ? Theme.ink : chip == .correctedByDictionary ? Theme.onHighlighter : Theme.muted)
      }
        .font(.subheadline.weight(.heavy))
        .foregroundStyle(chip == .correctedByDictionary ? Theme.onHighlighter : Theme.ink)
        .padding(.horizontal, chip == .correctedByDictionary ? 8 : 0)
        .padding(.vertical, chip == .correctedByDictionary ? 3 : 0)
        .background(chipFill, in: RoundedRectangle(cornerRadius: 3))
      Text(reason)
        .font(.footnote)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("checkChip")
  }

  private var chipFill: Color {
    switch chip {
    case .correctedByDictionary: Theme.highlighter
    case .checked, .unchecked: .clear
    }
  }
}

struct MistakeCard: View {
  let card: CheckPresentation.Card

  var body: some View {
    NotebookPage(margin: false) {
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
          if !card.wrong.isEmpty {
            Text(card.wrong)
              .font(Theme.display(22, weight: 600, relativeTo: .title3))
              .foregroundStyle(Theme.muted)
              .strikethrough(true, color: Theme.pen)
          }
          Text(card.right.isEmpty ? "remove" : card.right)
            .font(Theme.display(22, weight: 850, relativeTo: .title3))
            .foregroundStyle(Theme.pen)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.wrong.isEmpty ? "Add \(card.right)" : "\(card.wrong), corrected to \(card.right)")

        // The grammar fact leads; the model's own words and where the change came from follow.
        ForEach(Array(card.facts.enumerated()), id: \.offset) { _, fact in
          FactRow(fact: fact)
        }
        if let body = bodyText {
          Text(body)
            .font(.callout)
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        if card.source == .diff {
          Text("The model made this change without listing it.")
            .font(.footnote)
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        WhyButton(card: card)
      }
    }
    .accessibilityIdentifier("mistakeCard")
  }

  /// One plain sentence under the change. When the dictionary overruled a fact, the model's own
  /// explanation is likely wrong too, so the corrected fact speaks for itself.
  private var bodyText: String? {
    if card.source == .diff {
      return card.facts.isEmpty ? "Fixed, no explanation given." : nil
    }
    if let explanation = card.explanation, !explanation.isEmpty, !card.facts.contains(where: { $0.status.isCorrection }) {
      return explanation
    }
    return card.facts.isEmpty ? "Fixed, no explanation given." : nil
  }
}

struct FactRow: View {
  let fact: CheckPresentation.FactLine

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Image(systemName: icon)
        .font(.footnote.weight(.bold))
        .foregroundStyle(iconColor)
        .frame(width: 16)
      VStack(alignment: .leading, spacing: 2) {
        Text(fact.text)
          .font(.headline)
          .foregroundStyle(fact.status.isCorrection ? Theme.onHighlighter : Theme.ink)
          .padding(.horizontal, fact.status.isCorrection ? 4 : 0)
          .background(fact.status.isCorrection ? Theme.highlighter : .clear, in: RoundedRectangle(cornerRadius: 3))
          .strikethrough(fact.status == .removed, color: Theme.pen)
        Text(label)
          .font(.caption)
          .foregroundStyle(fact.status.isCorrection ? Theme.ink : Theme.muted)
          .fixedSize(horizontal: false, vertical: true)
      }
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
    case .checked, .fromDictionary: Theme.ink
    case .unchecked: Theme.muted
    default: Theme.ink
    }
  }

  private var label: String {
    switch fact.status {
    case .checked: "Checked by dictionary"
    case .fromDictionary: "From the dictionary"
    case let .corrected(modelSaid): "Corrected by dictionary. The model said \(modelSaid)."
    case .removed: "Removed. The dictionary disagrees and has no single answer."
    case .unchecked: "Unchecked. This word isn't in the dictionary."
    }
  }
}

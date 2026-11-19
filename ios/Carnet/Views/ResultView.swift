import SwiftUI

/// One checked answer: where it ran, the dictionary's verdict, your sentence marked in red pen,
/// and a card per change with the grammar facts behind it.
struct ResultView: View {
  let answer: CheckedAnswer
  var mood: Piaf.Mood = .spotted
  @State private var showDetails = false

  private var p: CheckPresentation { answer.presentation }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .bottom, spacing: 12) {
        VStack(alignment: .leading, spacing: 10) {
          Text(p.isClean ? "No mistakes found" : (p.cards.count == 1 ? "1 thing to fix" : "\(p.cards.count) things to fix"))
            .font(Theme.display(34))
            .foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
          InferenceBadge(answer: answer)
        }
        Spacer(minLength: 0)
        Piaf(mood: mood)
          .frame(width: 76)
          .padding(.bottom, -4)
      }
      NotebookPage {
        VStack(alignment: .leading, spacing: 14) {
          MarkedSentence(runs: p.runs)
            .accessibilityIdentifier("markedSentence")
          if !p.isClean {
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
          VerdictChip(chip: p.chip)
        }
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
        .padding(.top, 6)
      } label: {
        Text("Details")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(Theme.muted)
      }
      .padding(.horizontal, 4)
      .accessibilityIdentifier("details")
    }
  }

  /// Each word the model asked the dictionary about, once, in the order asked.
  private var lookedUp: [String] {
    var seen = Set<String>()
    return answer.toolCalls.flatMap { $0.args.values.sorted() }.filter { seen.insert(Lexicon.normalize($0)).inserted }
  }
}

/// Where the answer came from, in plain words: this iPhone or the cloud, the model, and how long it took.
struct InferenceBadge: View {
  let answer: CheckedAnswer

  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: answer.ranOnDevice ? "iphone" : "cloud")
        .font(.title3.weight(.semibold))
        .frame(width: 34, height: 34)
        .background(answer.ranOnDevice ? Theme.action : Theme.page, in: Circle())
        .foregroundStyle(answer.ranOnDevice ? Theme.onAction : Theme.ink)
      VStack(alignment: .leading, spacing: 1) {
        Text(answer.ranOnDevice ? "Checked on this iPhone" : "Checked in the cloud")
          .font(.subheadline.weight(.bold))
          .foregroundStyle(Theme.ink)
        Text(answer.ranOnDevice ? "Apple Foundation Models, works offline" : "Gemini, \(answer.modelVersion)")
          .font(.footnote)
          .foregroundStyle(Theme.muted)
      }
      Spacer(minLength: 0)
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("modelBadge")
  }
}

/// The learner's words in blue ink; each change struck through in red with the fix written beside it.
struct MarkedSentence: View {
  let runs: [CheckPresentation.Run]

  var body: some View {
    Text(attributed)
      .font(Theme.display(23, weight: 560, relativeTo: .title2))
      .lineSpacing(6)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityLabel(spoken)
  }

  private var attributed: AttributedString {
    var out = AttributedString()
    for run in runs {
      switch run {
      case let .text(t):
        var a = AttributedString(t)
        a.foregroundColor = Theme.blueInk
        out += a
      case let .change(wrong, right):
        if !wrong.isEmpty {
          var w = AttributedString(wrong)
          w.foregroundColor = Theme.blueInk.opacity(0.55)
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

  var body: some View {
    let (title, reason, icon): (String, String, String) = switch chip {
    case .correctedByDictionary: ("Corrected by dictionary", "The model got a grammar fact wrong. The dictionary's answer is shown instead.", "highlighter")
    case .checked: ("Checked by dictionary", "Every grammar fact below matches the French dictionary.", "checkmark.seal.fill")
    case .unchecked: ("Unchecked", "Nothing here is a fact the dictionary can look up.", "questionmark.circle")
    }
    VStack(alignment: .leading, spacing: 4) {
      Label(title, systemImage: icon)
        .font(.subheadline.weight(.heavy))
        .foregroundStyle(chip == .correctedByDictionary ? Theme.onHighlighter : chip == .checked ? Theme.onAction : Theme.ink)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(chipFill, in: Capsule())
        .overlay { if chip == .unchecked { Capsule().strokeBorder(Theme.muted, lineWidth: 1.5) } }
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
    case .checked: Theme.action
    case .unchecked: .clear
    }
  }
}

struct MistakeCard: View {
  let card: CheckPresentation.Card

  var body: some View {
    NotebookPage {
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
          if !card.wrong.isEmpty {
            Text(card.wrong)
              .font(Theme.display(22, weight: 600, relativeTo: .title3))
              .foregroundStyle(Theme.blueInk.opacity(0.6))
              .strikethrough(true, color: Theme.pen)
          }
          Text(card.right.isEmpty ? "remove" : card.right)
            .font(Theme.display(22, weight: 850, relativeTo: .title3))
            .foregroundStyle(Theme.pen)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.wrong.isEmpty ? "Add \(card.right)" : "\(card.wrong), corrected to \(card.right)")

        if card.source == .diff {
          Text("The model made this change without listing it.")
            .font(.footnote)
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        // When the dictionary overruled a fact, the model's own explanation is likely wrong too, so the fact replaces it.
        if let explanation = card.explanation, !explanation.isEmpty, !card.facts.contains(where: { $0.status.isCorrection }) {
          Text(explanation)
            .font(.callout)
            .foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
        } else if card.facts.isEmpty {
          Text("Fixed, no explanation given.")
            .font(.callout)
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
        }

        ForEach(Array(card.facts.enumerated()), id: \.offset) { _, fact in
          FactRow(fact: fact)
        }
      }
    }
    .accessibilityIdentifier("mistakeCard")
  }
}

struct FactRow: View {
  let fact: CheckPresentation.FactLine

  var body: some View {
    switch fact.status {
    case let .corrected(modelSaid):
      VStack(alignment: .leading, spacing: 6) {
        Text(fact.text)
          .font(.subheadline.weight(.bold))
          .foregroundStyle(Theme.onHighlighter)
          .padding(.horizontal, 6)
          .padding(.vertical, 2)
          .background(Theme.highlighter, in: RoundedRectangle(cornerRadius: 3))
        Text("Corrected by dictionary. The model said \(modelSaid). The dictionary disagrees, so its answer is shown.")
          .font(.footnote.weight(.medium))
          .foregroundStyle(Theme.ink)
          .fixedSize(horizontal: false, vertical: true)
      }
      .accessibilityElement(children: .combine)
    default:
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Image(systemName: icon)
          .font(.footnote.weight(.bold))
          .foregroundStyle(iconColor)
          .frame(width: 16)
        VStack(alignment: .leading, spacing: 1) {
          Text(fact.text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .strikethrough(fact.status == .removed, color: Theme.pen)
          Text(label)
            .font(.caption)
            .foregroundStyle(Theme.muted)
        }
      }
      .accessibilityElement(children: .combine)
    }
  }

  private var icon: String {
    switch fact.status {
    case .checked, .fromDictionary: "checkmark.seal.fill"
    case .removed: "xmark"
    default: "questionmark.circle"
    }
  }

  private var iconColor: Color {
    switch fact.status {
    case .checked, .fromDictionary: Theme.ink
    case .removed: Theme.pen
    default: Theme.muted
    }
  }

  private var label: String {
    switch fact.status {
    case .checked: "Checked by dictionary"
    case .fromDictionary: "From the dictionary"
    case .removed: "Removed. The dictionary disagrees and has no single answer."
    case .unchecked: "Unchecked. This word isn't in the dictionary."
    case .corrected: ""
    }
  }
}

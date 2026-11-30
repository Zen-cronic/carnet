import SwiftUI

/// "Explain this line": Apple's on-device model explains, the dictionary checks, the badge says where it ran.
/// What the dictionary checked comes first, then the lesson's meaning; the model's own words are shown as
/// its words, never as the answer (see `LineExplainPresentation`).
struct LineExplainSheet: View {
  let line: String
  let gloss: String?
  let scene: ListeningScene
  /// False inside "Try it": the explained line isn't noted.
  var notesToNotebook = true

  @State private var outcome: LineExplainer.Outcome?
  @State private var errorText: String?

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          Text(line)
            .displayFont(22, weight: 700, relativeTo: .title3)
            .foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
          if let outcome {
            LineExplainAnswer(
              outcome: outcome,
              presentation: LineExplainPresentation(line: outcome.line, gloss: gloss, explanation: outcome.explanation, report: outcome.report)
            )
          } else if let errorText {
            Label(errorText, systemImage: "exclamationmark.triangle")
              .font(.callout)
              .foregroundStyle(Theme.ink)
              .fixedSize(horizontal: false, vertical: true)
              .padding(16)
              .frame(maxWidth: .infinity, alignment: .leading)
              .background(Theme.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
              .accessibilityIdentifier("explainError")
          } else {
            HStack(spacing: 10) {
              ProgressView()
              Text("Explaining on this iPhone…").font(.callout).foregroundStyle(Theme.ink)
            }
            .padding(.vertical, 8)
          }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .background(Theme.desk.ignoresSafeArea())
      .navigationTitle("Explain this line")
      .navigationBarTitleDisplayMode(.inline)
    }
    .tint(Theme.pen)
    .task { await run() }
  }

  private func run() async {
    guard LineExplainer.onDeviceReady else {
      errorText = "Explanations need Apple Intelligence on this iPhone, and its on-device model isn't ready yet. The transcript and the English meanings still work."
      noteLine(nil)
      return
    }
    do {
      let o = try await LineExplainer().explain(line: line, gloss: gloss, scene: scene)
      outcome = o
      noteLine(o)
      ListeningLibrary.log("explain on \(o.modelVersion) \(o.latency) facts \(o.report.records.map { "\($0.kind) \($0.word): \($0.stated) -> \($0.status.rawValue) \($0.dictionary ?? "")" })")
      #if DEBUG
        let p = LineExplainPresentation(line: o.line, gloss: gloss, explanation: o.explanation, report: o.report)
        ListeningLibrary.log("explain shown: facts \(p.facts.map(\.text)) gloss \(p.gloss ?? "none") modelTextUnchecked \(p.modelTextIsUnchecked) hidden \(p.hidden) meaning \(o.explanation.meaning) points \(o.explanation.points.map { "\($0.phrase): \($0.note)" })")
      #endif
    } catch {
      errorText = Self.plainError(error)
      noteLine(nil)
    }
  }

  /// Plain words for a failed explanation, as on the other screens; the full error stays in the console.
  /// The explanation runs once, on Apple's on-device model, and the learner can't edit the heard line,
  /// so the advice differs from the check's.
  static func plainError(_ error: any Error) -> String {
    let text = String(describing: error)
    print("Explain failed: \(text)")
    let what: String
    if text.contains("guardrailViolation") {
      what = "Apple's on-device model declined to explain this line."
    } else if text.contains("decodingFailure") || text.contains("exceededContextWindowSize") {
      what = "The on-device model's explanation came back incomplete. Close this and try again."
    } else if text.contains("assetsUnavailable") || text.contains("unavailable") {
      what = "Apple's on-device model is not ready on this iPhone yet."
    } else {
      what = "Something went wrong while explaining this line. Close this and try again."
    }
    return what + " The transcript and the English meanings still work."
  }

  /// Asking about a line means it was missed: it goes into the notebook, filed under the rule of the first
  /// fact the dictionary stands behind.
  private func noteLine(_ o: LineExplainer.Outcome?) {
    guard notesToNotebook else { return }
    let draft: MistakeDraft
    if let o {
      let shown = LineExplainPresentation(line: o.line, gloss: gloss, explanation: o.explanation, report: o.report).facts
      draft = LedgerMapping.explainedLine(line, facts: o.explanation.facts, report: o.report, shown: shown)
    } else {
      draft = LedgerMapping.explainedLine(line, facts: [], report: CheckReport(records: []), shown: [])
    }
    MistakeLedger.shared.note(draft)
  }
}

/// The finished explanation of a heard line.
struct LineExplainAnswer: View {
  let outcome: LineExplainer.Outcome
  let presentation: LineExplainPresentation

  var body: some View {
    let p = presentation
    VStack(alignment: .leading, spacing: 14) {
      InferenceBadge(onDevice: outcome.ranOnDevice, modelVersion: outcome.modelVersion, factsChecked: !p.facts.isEmpty)

      NotebookPage(margin: false) {
        VStack(alignment: .leading, spacing: 14) {
          if !p.facts.isEmpty {
            if p.chip != .checked {
              DictionaryChip(chip: p.chip)
            }
            ForEach(Array(p.facts.enumerated()), id: \.offset) { _, fact in
              FactRow(fact: fact, prominent: true)
                .accessibilityIdentifier("explainFact")
            }
            if p.overruled {
              Text("The dictionary overruled the model on the highlighted fact.")
                .font(.callout)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            }
          }
          if let gloss = p.gloss {
            VStack(alignment: .leading, spacing: 4) {
              Text("Meaning, from the lesson")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.muted)
              Text(gloss)
                .font(.body)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("explainGloss")
          }
          if p.modelTextIsUnchecked {
            Text(p.gloss == nil
              ? "The dictionary couldn't check anything in the model's explanation, so it isn't shown as fact."
              : "The dictionary couldn't check anything in the model's explanation, so the lesson's meaning is shown instead.")
              .font(.callout)
              .foregroundStyle(Theme.ink)
              .fixedSize(horizontal: false, vertical: true)
            if hasModelText {
              DisclosureGroup("The model's unchecked words") {
                modelText.padding(.top, 6)
              }
              .font(.footnote.weight(.semibold))
              .foregroundStyle(Theme.ink)
              .accessibilityIdentifier("explainUnchecked")
            }
          } else if hasModelText {
            VStack(alignment: .leading, spacing: 6) {
              Text(p.overruled ? "What the model wrote" : "What the model wrote (not checked)")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.muted)
              modelText
            }
            .accessibilityIdentifier("explainModelText")
          }
        }
      }

      Text(details)
        .font(.caption)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("explainDetails")
    }
  }

  private var hasModelText: Bool { !meaning.isEmpty || !presentation.points.isEmpty }

  /// The model's meaning, left out when it only repeats the lesson's.
  private var meaning: String {
    let m = presentation.meaning.trimmingCharacters(in: .whitespacesAndNewlines)
    let g = (presentation.gloss ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return m.compare(g, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame ? "" : m
  }

  /// The model's meaning and "listen for" notes, in muted type: its words, not the app's.
  private var modelText: some View {
    VStack(alignment: .leading, spacing: 8) {
      if !meaning.isEmpty {
        Text(meaning)
      }
      ForEach(Array(presentation.points.enumerated()), id: \.offset) { _, point in
        VStack(alignment: .leading, spacing: 2) {
          Text(point.phrase)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Theme.ink)
          Text(point.note)
        }
      }
    }
    .font(.footnote)
    .foregroundStyle(Theme.muted)
    .fixedSize(horizontal: false, vertical: true)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var details: String {
    let seconds = Double(outcome.latency.components.seconds) + Double(outcome.latency.components.attoseconds) / 1e18
    var parts = ["Took \(String(format: "%.1f", seconds)) s"]
    if presentation.hidden > 0 {
      parts.append(presentation.hidden == 1 ? "1 fact the dictionary couldn't confirm was left out" : "\(presentation.hidden) facts the dictionary couldn't confirm were left out")
    }
    return parts.joined(separator: ". ") + "."
  }
}

struct DictionaryChip: View {
  let chip: CheckReport.Chip
  var body: some View {
    let (text, icon, color): (String, String, Color) = switch chip {
    case .correctedByDictionary: ("Corrected by dictionary", "highlighter", Theme.onHighlighter)
    case .checked: ("Checked by dictionary", "checkmark", Theme.ink)
    case .unchecked: ("No fact the dictionary can check", "questionmark.circle", Theme.muted)
    }
    Label {
      Text(text).foregroundStyle(chip == .correctedByDictionary ? Theme.onHighlighter : Theme.ink)
    } icon: {
      if chip == .checked { LimeTick() } else { Image(systemName: icon).foregroundStyle(color) }
    }
      .font(.subheadline.weight(.heavy))
      .padding(.horizontal, chip == .correctedByDictionary ? 8 : 0)
      .padding(.vertical, chip == .correctedByDictionary ? 3 : 0)
      .background(chip == .correctedByDictionary ? Theme.highlighter : .clear, in: RoundedRectangle(cornerRadius: 3))
      .accessibilityIdentifier("dictionaryChip")
  }
}

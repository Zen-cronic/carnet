import SwiftUI

/// "Explain this line": Apple's on-device model explains, the dictionary checks, the badge says where it ran.
struct LineExplainSheet: View {
  let line: String
  let gloss: String?
  let scene: ListeningScene

  @State private var outcome: LineExplainer.Outcome?
  @State private var errorText: String?

  var body: some View {
    NavigationStack {
      List {
        Section {
          Text(line).font(Theme.display(22, weight: 700, relativeTo: .title3)).foregroundStyle(Theme.ink)
        }
        .listRowBackground(Theme.page)
        if let outcome {
          Section {
            InferenceBadge(onDevice: outcome.ranOnDevice, modelVersion: outcome.modelVersion)
            Text(outcome.explanation.meaning).foregroundStyle(Theme.ink)
          }
          .listRowBackground(Theme.page)
          if !outcome.explanation.points.isEmpty {
            Section("Listen for") {
              ForEach(Array(outcome.explanation.points.enumerated()), id: \.offset) { _, p in
                VStack(alignment: .leading, spacing: 2) {
                  Text(p.phrase).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                  Text(p.note).font(.callout).foregroundStyle(Theme.muted)
                }
              }
            }
            .listRowBackground(Theme.page)
          }
          Section {
            DictionaryChip(report: outcome.report)
            ForEach(Array(outcome.explanation.facts.enumerated()), id: \.offset) { i, fact in
              ExplainedFactRow(fact: fact, record: outcome.report.status(mistake: 0, fact: i))
            }
            ForEach(Array(outcome.report.records.filter { $0.source == .explanation && $0.status == .corrected }.enumerated()), id: \.offset) { _, r in
              Label("In the note: \(r.word) is \(r.dictionary ?? "?"), not \(r.stated) (dictionary)", systemImage: "highlighter")
                .font(.caption.weight(.semibold)).foregroundStyle(Theme.onHighlighter)
                .padding(.horizontal, 4)
                .background(Theme.highlighter, in: RoundedRectangle(cornerRadius: 3))
            }
            ForEach(Array(outcome.report.records.filter { $0.status == .dropped }.enumerated()), id: \.offset) { _, r in
              Label("Removed: \(r.word): \(r.stated) (the dictionary disagrees)", systemImage: "minus.circle")
                .font(.caption).foregroundStyle(Theme.pen)
            }
          } header: {
            Text("Grammar facts")
          }
          .listRowBackground(Theme.page)
        } else if let errorText {
          Section {
            Label(errorText, systemImage: "exclamationmark.triangle")
              .font(.callout)
              .foregroundStyle(Theme.ink)
              .accessibilityIdentifier("explainError")
          }
          .listRowBackground(Theme.page)
        } else {
          Section {
            HStack(spacing: 10) {
              ProgressView()
              Text("Explaining on this phone…").font(.callout).foregroundStyle(Theme.ink)
            }
          }
          .listRowBackground(Theme.page)
        }
      }
      .scrollContentBackground(.hidden)
      .background(Theme.desk)
      .tint(Theme.pen)
      .navigationTitle("Explain this line")
      .navigationBarTitleDisplayMode(.inline)
    }
    .task { await run() }
  }

  private func run() async {
    guard LineExplainer.onDeviceReady else {
      errorText = "Explanations need Apple Intelligence on this phone (the on-device model is not ready). The transcript and glosses still work."
      return
    }
    do {
      let o = try await LineExplainer().explain(line: line, gloss: gloss, scene: scene)
      outcome = o
      ListeningLibrary.log("explain on \(o.modelVersion) \(o.latency) facts \(o.report.records.map { "\($0.kind) \($0.word): \($0.stated) -> \($0.status.rawValue) \($0.dictionary ?? "")" })")
    } catch {
      errorText = "Couldn't explain this line: \(error)"
    }
  }
}

struct DictionaryChip: View {
  let report: CheckReport
  var body: some View {
    let (text, icon, color): (String, String, Color) = switch report.chip {
    case .correctedByDictionary: ("Corrected by dictionary", "highlighter", Theme.onHighlighter)
    case .checked: ("Checked by dictionary", "checkmark", Theme.pen)
    case .unchecked: ("No fact the dictionary can check", "questionmark.circle", Theme.muted)
    }
    Label {
      Text(text).foregroundStyle(report.chip == .correctedByDictionary ? Theme.onHighlighter : Theme.ink)
    } icon: {
      Image(systemName: icon).foregroundStyle(color)
    }
      .font(.subheadline.weight(.heavy))
      .padding(.horizontal, report.chip == .correctedByDictionary ? 8 : 0)
      .padding(.vertical, report.chip == .correctedByDictionary ? 3 : 0)
      .background(report.chip == .correctedByDictionary ? Theme.highlighter : .clear, in: RoundedRectangle(cornerRadius: 3))
      .accessibilityIdentifier("dictionaryChip")
  }
}

struct ExplainedFactRow: View {
  let fact: GrammarFact
  let record: FactCheckRecord?
  var body: some View {
    HStack(spacing: 6) {
      switch record?.status {
      case .confirmed:
        Image(systemName: "checkmark").foregroundStyle(Theme.pen)
        Text("\(fact.word): \(fact.value), checked by dictionary")
      case .corrected:
        Image(systemName: "highlighter").foregroundStyle(Theme.ink)
        Text("\(fact.word): \(fact.value), corrected by dictionary (the model said \(record?.stated ?? "?"))")
          .padding(.horizontal, 4)
          .background(Theme.highlighter, in: RoundedRectangle(cornerRadius: 3))
          .foregroundStyle(Theme.onHighlighter)
      default:
        Image(systemName: "questionmark.circle").foregroundStyle(Theme.muted)
        Text("\(fact.word): \(fact.value)\(fact.tense.isEmpty ? "" : " (\(fact.tense))"), not in the dictionary")
      }
    }
    .foregroundStyle(Theme.ink)
    .font(.caption)
  }
}

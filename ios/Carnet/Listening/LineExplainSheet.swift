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
          Text(line).font(.title3.weight(.semibold))
        }
        if let outcome {
          Section {
            HStack(spacing: 8) {
              InferenceBadge(onDevice: outcome.ranOnDevice, modelVersion: outcome.modelVersion)
              Text(String(format: "%.1f s", Double(outcome.latency.components.seconds) + Double(outcome.latency.components.attoseconds) / 1e18))
                .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
            Text(outcome.explanation.meaning)
          }
          if !outcome.explanation.points.isEmpty {
            Section("Listen for") {
              ForEach(Array(outcome.explanation.points.enumerated()), id: \.offset) { _, p in
                VStack(alignment: .leading, spacing: 2) {
                  Text(p.phrase).font(.body.weight(.semibold))
                  Text(p.note).font(.callout).foregroundStyle(.secondary)
                }
              }
            }
          }
          Section {
            DictionaryChip(report: outcome.report)
            ForEach(Array(outcome.explanation.facts.enumerated()), id: \.offset) { i, fact in
              ExplainedFactRow(fact: fact, record: outcome.report.status(mistake: 0, fact: i))
            }
            ForEach(Array(outcome.report.records.filter { $0.source == .explanation && $0.status == .corrected }.enumerated()), id: \.offset) { _, r in
              Label("In the note: \(r.word) is \(r.dictionary ?? "?"), not \(r.stated) (dictionary)", systemImage: "book.closed.fill")
                .font(.caption).foregroundStyle(.orange)
            }
            ForEach(Array(outcome.report.records.filter { $0.status == .dropped }.enumerated()), id: \.offset) { _, r in
              Label("Removed: \(r.word): \(r.stated) (the dictionary disagrees)", systemImage: "minus.circle")
                .font(.caption).foregroundStyle(.orange)
            }
          } header: {
            Text("Grammar facts")
          }
        } else if let errorText {
          Section {
            Label(errorText, systemImage: "exclamationmark.triangle")
              .font(.callout)
              .foregroundStyle(.orange)
              .accessibilityIdentifier("explainError")
          }
        } else {
          Section {
            HStack(spacing: 10) {
              ProgressView()
              Text("Explaining on this phone…").font(.callout)
            }
          }
        }
      }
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
    case .correctedByDictionary: ("Corrected by dictionary", "book.closed.fill", .orange)
    case .checked: ("Checked by dictionary", "checkmark.seal.fill", .green)
    case .unchecked: ("No fact the dictionary can check", "questionmark.circle", .secondary)
    }
    Label(text, systemImage: icon)
      .font(.caption.weight(.semibold))
      .foregroundStyle(color)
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
        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        Text("\(fact.word): \(fact.value) · dictionary ✓")
      case .corrected:
        Image(systemName: "book.closed.fill").foregroundStyle(.orange)
        Text("\(fact.word): \(fact.value) · corrected by dictionary (model said \(record?.stated ?? "?"))")
      default:
        Image(systemName: "questionmark.circle").foregroundStyle(.secondary)
        Text("\(fact.word): \(fact.value)\(fact.tense.isEmpty ? "" : " (\(fact.tense))") · not in the dictionary")
      }
    }
    .font(.caption)
  }
}

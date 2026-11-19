import SwiftUI

struct CheckView: View {
  @State private var text = "Hier, j'ai allé voir la problème avec mon propriétaire."
  @State private var useTools = SentenceChecker.Tools.default.contains(.dictionary)
  @State private var route: SentenceChecker.Route = .onDeviceOnly
  @State private var outcome: SentenceChecker.Outcome?
  @State private var errorText: String?
  @State private var isChecking = false

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          OfflineReadyChip()
          FrenchTextView(text: $text)
            .frame(minHeight: 120)

          Toggle("Look up facts in the dictionary", isOn: $useTools)
            .accessibilityIdentifier("toolsToggle")
          Picker("Where it runs", selection: $route) {
            Text("On this phone only").tag(SentenceChecker.Route.onDeviceOnly)
            Text("Phone first").tag(SentenceChecker.Route.hybrid)
            Text("Cloud first").tag(SentenceChecker.Route.cloudFirst)
          }
          .pickerStyle(.segmented)

          Button {
            Task { await check() }
          } label: {
            Label(isChecking ? "Checking…" : "Vérifier", systemImage: "checkmark.seal")
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.borderedProminent)
          .disabled(isChecking || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          .accessibilityIdentifier("checkButton")

          if let errorText {
            Text(errorText).foregroundStyle(.red).font(.callout)
          }
          if let outcome {
            ResultView(outcome: outcome)
          }
        }
        .padding()
      }
      .navigationTitle("Carnet")
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          NavigationLink {
            KillTestView()
          } label: {
            Image(systemName: "gauge.with.dots.needle.33percent")
          }
          .accessibilityLabel("Measure")
          .accessibilityIdentifier("killTestLink")
        }
      }
    }
  }

  private func check() async {
    isChecking = true
    errorText = nil
    defer { isChecking = false }
    do {
      outcome = try await SentenceChecker(route: route, useTools: useTools).check(text)
    } catch {
      outcome = nil
      errorText = String(describing: error)
    }
  }
}

/// Shows whether Apple's on-device model is ready, so the learner knows checks will work offline.
struct OfflineReadyChip: View {
  @State private var availability = SentenceChecker.onDeviceAvailability

  var body: some View {
    let ready = availability == "available"
    Label(ready ? "Ready offline" : "Not ready offline: \(availability)", systemImage: ready ? "airplane.circle.fill" : "icloud.and.arrow.down")
      .font(.caption.weight(.semibold))
      .padding(.horizontal, 10)
      .padding(.vertical, 5)
      .background(ready ? Color.green.opacity(0.2) : Color.orange.opacity(0.2), in: Capsule())
      .accessibilityIdentifier("offlineReadyChip")
      .task {
        // The model can finish downloading while the screen is open; check again every few seconds until ready.
        while !Task.isCancelled, availability != "available" {
          try? await Task.sleep(for: .seconds(3))
          availability = SentenceChecker.onDeviceAvailability
        }
      }
  }
}

struct ModelBadge: View {
  let modelVersion: String
  var body: some View {
    let onDevice = modelVersion == SentenceChecker.onDeviceModelVersion
    Text(onDevice ? "ON-DEVICE · Apple model" : "CLOUD · \(modelVersion)")
      .font(.caption.weight(.semibold))
      .padding(.horizontal, 8)
      .padding(.vertical, 4)
      .background(onDevice ? Color.green.opacity(0.2) : Color.blue.opacity(0.2), in: Capsule())
      .accessibilityIdentifier("modelBadge")
  }
}

struct ResultView: View {
  let outcome: SentenceChecker.Outcome

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        ModelBadge(modelVersion: outcome.modelVersion)
        Spacer()
        Text(String(format: "%.1f s", Double(outcome.latency.components.seconds) + Double(outcome.latency.components.attoseconds) / 1e18))
          .font(.caption).foregroundStyle(.secondary)
      }
      CheckChip(report: outcome.report)
      Text(outcome.checked.corrected).font(.body.weight(.medium))
      let shown = outcome.checked.mistakes.enumerated().filter { Lexicon.normalize($0.element.span) != Lexicon.normalize($0.element.correction) }
      if shown.isEmpty {
        Text("No mistakes found.").foregroundStyle(.secondary)
      }
      ForEach(shown, id: \.offset) { i, m in
        VStack(alignment: .leading, spacing: 4) {
          Text("\(m.span) → \(m.correction)").font(.headline)
          Text(m.explanation).font(.callout)
          ForEach(Array(m.facts.enumerated()), id: \.offset) { j, f in
            FactRow(fact: f, record: outcome.report.status(mistake: i, fact: j))
          }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
      }
      if !outcome.toolCalls.isEmpty {
        Text("Dictionary lookups").font(.subheadline.weight(.semibold))
        ForEach(outcome.toolCalls, id: \.self) { call in
          Text("\(call.tool)(\(call.args.sorted { $0.key < $1.key }.map(\.value).joined(separator: ", "))) → \(call.result)")
            .font(.caption.monospaced())
        }
      }
    }
  }
}

/// "Checked by dictionary" when every checkable fact agreed with it, "Corrected by dictionary" when it changed something.
struct CheckChip: View {
  let report: CheckReport
  var body: some View {
    let (text, icon, color): (String, String, Color) = switch report.chip {
    case .correctedByDictionary: ("Corrected by dictionary", "book.closed.fill", .orange)
    case .checked: ("Checked by dictionary", "checkmark.seal.fill", .green)
    case .unchecked: ("Nothing to check", "questionmark.circle", .secondary)
    }
    Label(text, systemImage: icon)
      .font(.caption.weight(.semibold))
      .foregroundStyle(color)
      .accessibilityIdentifier("checkChip")
  }
}

struct FactRow: View {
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
        Text("\(fact.word): \(fact.value) · not checked")
      }
    }
    .font(.caption)
  }
}

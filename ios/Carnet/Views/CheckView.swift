import SwiftUI

struct CheckView: View {
  @State private var text = "Hier, j'ai allé voir la problème avec mon propriétaire."
  @State private var useTools = true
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
      Text(outcome.result.corrected).font(.body.weight(.medium))
      if outcome.result.realMistakes.isEmpty {
        Text("No mistakes found.").foregroundStyle(.secondary)
      }
      ForEach(Array(outcome.result.realMistakes.enumerated()), id: \.offset) { _, m in
        VStack(alignment: .leading, spacing: 4) {
          Text("\(m.span) → \(m.correction)").font(.headline)
          Text(m.explanation).font(.callout)
          ForEach(Array(m.facts.enumerated()), id: \.offset) { _, f in
            FactRow(fact: f)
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

struct FactRow: View {
  let fact: GrammarFact
  var body: some View {
    let status = FactVerifier.verify(fact)
    HStack(spacing: 6) {
      switch status {
      case .confirmed:
        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        Text("\(fact.word): \(fact.value) · dictionary ✓")
      case let .corrected(value):
        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        Text("\(fact.word): \(fact.value) → dictionary says \(value)")
      case .notInDictionary:
        Image(systemName: "questionmark.circle").foregroundStyle(.secondary)
        Text("\(fact.word): \(fact.value) · not in the dictionary")
      }
    }
    .font(.caption)
  }
}

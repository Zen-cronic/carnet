import SwiftUI
import UIKit

/// The checked sentence the mistake cards belong to, so a card's "Why?" can explain its change in context.
struct WhyContext: Equatable {
  let sentence: String
  let corrected: String
  /// The cloud model that made the corrections, or nil when Apple's on-device model made them. A card's
  /// challenge carries it (`ReviewCall.correctedBy`).
  let correctedBy: String?
  /// A prepared answer ("Try it"): no model made these corrections just now.
  let prepared: Bool

  /// The context of a finished check.
  init(_ answer: CheckedAnswer, prepared: Bool = false) {
    self.init(sentence: answer.input, corrected: answer.presentation.corrected, correctedBy: answer.ranOnDevice ? nil : answer.cloudModel, prepared: prepared)
  }

  init(sentence: String, corrected: String, correctedBy: String? = nil, prepared: Bool = false) {
    self.sentence = sentence
    self.corrected = corrected
    self.correctedBy = correctedBy
    self.prepared = prepared
  }
}

extension EnvironmentValues {
  @Entry var whyContext: WhyContext?
}

extension View {
  /// Lets the mistake cards under this view offer "Why?" for the checked answer.
  func whyContext(_ answer: CheckedAnswer, prepared: Bool = false) -> some View {
    modifier(WhyContextModifier(answer: answer, prepared: prepared))
  }
}

private struct WhyContextModifier: ViewModifier {
  let answer: CheckedAnswer
  let prepared: Bool

  func body(content: Content) -> some View {
    content
      .environment(\.whyContext, WhyContext(answer, prepared: prepared))
    #if DEBUG
      .onAppear { WhyDebug.checked(answer) }
      .task {
        // `-checkShot name` saves the result screen (cards and badge) before any sheet opens.
        if let name = UserDefaults.standard.string(forKey: "checkShot") {
          try? await Task.sleep(for: .seconds(0.8))
          WhyDebug.capture(name)
        }
      }
    #endif
  }
}

/// The small "Why?" button on a mistake card and the sheet it opens.
struct WhyButton: View {
  let card: CheckPresentation.Card
  @Environment(\.whyContext) private var context
  @State private var model = WhyModel()
  @State private var showing = false
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    if let context {
      Button {
        showing = true
      } label: {
        Label("Why?", systemImage: "questionmark.bubble")
      }
      .buttonStyle(ChipButtonStyle())
      .accessibilityLabel("Why is \(card.wrong.isEmpty ? "adding \(card.right)" : "\(card.wrong) corrected to \(card.right)")?")
      .accessibilityIdentifier("whyButton")
      .sheet(isPresented: $showing) {
        WhySheet(card: card, context: context, model: model)
          // Full height at the accessibility text sizes, where half a screen holds only the change.
          .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
      }
      #if DEBUG
      .task { await debugAuto(context) }
      #endif
    }
  }

  #if DEBUG
    /// `-autoWhy N` opens card N's sheet; `-autoWhy all` explains every card in turn, logs each
    /// result, and opens the first one the dictionary corrected.
    private func debugAuto(_ context: WhyContext) async {
      guard let flag = UserDefaults.standard.string(forKey: "autoWhy") else { return }
      UIApplication.shared.isIdleTimerDisabled = true
      if flag == "all" {
        await model.run(card: card, context: context)
        WhyDebug.explained(card: card, context: context, model: model)
        if case let .done(_, p) = model.phase, p.overruled, WhyDebug.claimSheet() {
          showing = true
        }
      } else if Int(flag) == card.id {
        try? await Task.sleep(for: .seconds(1))
        showing = true
        await model.run(card: card, context: context)
        WhyDebug.explained(card: card, context: context, model: model)
      }
    }
  #endif
}

@MainActor
@Observable
final class WhyModel {
  enum Phase {
    case idle
    case running
    case unavailable
    case failed(String)
    case done(WhyExplainer.Outcome, WhyPresentation)
  }

  var phase: Phase = .idle
  private var inflight: Task<Void, Never>?

  /// Explains the card's change once; later calls wait for that run or keep its result.
  func run(card: CheckPresentation.Card, context: WhyContext) async {
    switch phase {
    case .done: return
    case .running:
      await inflight?.value
      return
    case .idle, .unavailable, .failed: break
    }
    let task = Task { await explain(card: card, context: context) }
    inflight = task
    await task.value
  }

  private func explain(card: CheckPresentation.Card, context: WhyContext) async {
    guard WhyExplainer.onDeviceReady else {
      phase = .unavailable
      return
    }
    phase = .running
    let (sentence, corrected, wrong, right) = (context.sentence, context.corrected, card.wrong, card.right)
    var explainer = WhyExplainer()
    #if DEBUG
      // `-whyTools on` hands the model the dictionary tools, for comparisons; the app runs without them.
      if UserDefaults.standard.string(forKey: "whyTools") == "on" { explainer.useTools = true }
    #endif
    let chosen = explainer
    let result: Result<WhyExplainer.Outcome, any Error> = await WhyQueue.run {
      do {
        return .success(try await chosen.explain(sentence: sentence, corrected: corrected, wrong: wrong, right: right))
      } catch {
        return .failure(error)
      }
    }
    switch result {
    case let .success(outcome):
      let p = WhyPresentation(sentence: sentence, corrected: context.corrected, wrong: wrong, right: right, checked: outcome.checked, report: outcome.report)
      phase = .done(outcome, p)
    case let .failure(error):
      phase = .failed(CheckView.plainError(error, route: .onDeviceOnly).replacingOccurrences(of: "during the check", with: "while explaining"))
    }
  }
}

struct WhySheet: View {
  let card: CheckPresentation.Card
  let context: WhyContext
  let model: WhyModel

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          change
          content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .background(Theme.desk.ignoresSafeArea())
      .navigationTitle("Why?")
      .navigationBarTitleDisplayMode(.inline)
    }
    .tint(Theme.ink)
    .task {
      await model.run(card: card, context: context)
      #if DEBUG
        // `-whyShot name` saves Documents/name.png once the explanation is on screen.
        if let name = UserDefaults.standard.string(forKey: "whyShot") {
          try? await Task.sleep(for: .seconds(1.5))
          WhyDebug.capture(name)
        }
      #endif
    }
    .accessibilityIdentifier("whySheet")
  }

  private var change: some View {
    ChangeText(wrong: card.wrong, right: card.right, size: 24, relativeTo: .title3)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(card.wrong.isEmpty ? "Add \(card.right)" : "\(card.wrong), corrected to \(card.right)")
  }

  @ViewBuilder private var content: some View {
    switch model.phase {
    case .idle, .running:
      HStack(spacing: 10) {
        ProgressView()
        Text("Explaining on this iPhone…").font(.callout).foregroundStyle(Theme.ink)
      }
      .padding(.vertical, 8)
    case .unavailable:
      message(
        title: "Explanations need Apple Intelligence",
        body: "Apple's on-device model is not ready on this iPhone, and explanations never leave the phone. The card's own fix and facts still stand."
      )
    case let .failed(text):
      VStack(alignment: .leading, spacing: 12) {
        message(title: "Couldn't explain this change", body: text)
        Button("Try again") { Task { await model.run(card: card, context: context) } }
          .buttonStyle(OutlinePillStyle())
          .accessibilityIdentifier("whyRetry")
      }
    case let .done(outcome, p):
      WhyAnswer(outcome: outcome, presentation: p)
    }
  }

  private func message(title: String, body: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.headline).foregroundStyle(Theme.ink)
      Text(body).font(.subheadline).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Theme.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("whyError")
  }
}

/// The finished explanation: where it ran, what the model said, and each fact as the dictionary ruled.
struct WhyAnswer: View {
  let outcome: WhyExplainer.Outcome
  let presentation: WhyPresentation

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Label {
        Text(outcome.ranOnDevice ? "Explained on this iPhone by Apple's on-device model" : "Explained by \(outcome.modelVersion)")
          .fixedSize(horizontal: false, vertical: true)
      } icon: {
        Image(systemName: outcome.ranOnDevice ? "iphone" : "cloud")
      }
      .font(.footnote.weight(.semibold))
      .foregroundStyle(Theme.muted)
      .accessibilityIdentifier("whyBadge")

      NotebookPage(margin: false) {
        VStack(alignment: .leading, spacing: 12) {
          if presentation.showsExplanation {
            Text(presentation.explanation)
              .font(.body)
              .foregroundStyle(Theme.ink)
              .fixedSize(horizontal: false, vertical: true)
              .accessibilityIdentifier("whyExplanation")
          }
          if let line = presentation.upholdsLine {
            // The corrected fact shows the change itself is wrong: say so, as the check screen does.
            Text(line)
              .font(.callout.weight(.semibold))
              .foregroundStyle(Theme.ink)
              .fixedSize(horizontal: false, vertical: true)
              .accessibilityIdentifier("whyUpholds")
          } else if presentation.overruled {
            Text("The dictionary overruled the model on the highlighted fact.")
              .font(.callout)
              .foregroundStyle(Theme.ink)
              .fixedSize(horizontal: false, vertical: true)
          }
          ForEach(Array(presentation.facts.enumerated()), id: \.offset) { _, fact in
            FactRow(fact: fact)
              .accessibilityIdentifier("whyFact")
          }
          if !presentation.showsExplanation {
            if !presentation.overruled {
              Text("The dictionary couldn't check anything in the model's explanation, so it isn't shown as fact.")
                .font(.callout)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            }
            if !presentation.explanation.isEmpty {
              DisclosureGroup(presentation.overruled ? "What the model wrote" : "The model's unchecked words") {
                Text(presentation.explanation)
                  .font(.footnote)
                  .foregroundStyle(Theme.muted)
                  .fixedSize(horizontal: false, vertical: true)
                  .frame(maxWidth: .infinity, alignment: .leading)
                  .padding(.top, 6)
              }
              .font(.footnote.weight(.semibold))
              .foregroundStyle(Theme.ink)
              .accessibilityIdentifier("whyUnchecked")
            }
          }
        }
      }

      Text(details)
        .font(.caption)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("whyDetails")
    }
  }

  private var details: String {
    var parts = ["Took \(String(format: "%.1f", outcome.seconds)) s"]
    var seen = Set<String>()
    // The nouns and verbs the model looked up, not the agreement tool's gender and number settings.
    let looked = outcome.toolCalls.compactMap { $0.args["noun"] ?? $0.args["verb"] }.filter { seen.insert(Lexicon.normalize($0)).inserted }
    if !looked.isEmpty { parts.append("Looked up \(looked.joined(separator: ", ")) in the dictionary") }
    if presentation.hidden > 0 {
      parts.append(presentation.hidden == 1 ? "1 fact the dictionary couldn't confirm was left out" : "\(presentation.hidden) facts the dictionary couldn't confirm were left out")
    }
    return parts.joined(separator: ". ") + "."
  }
}

#if DEBUG
  /// Console lines for scripted runs on a device or the Simulator (one JSON object per line).
  @MainActor
  enum WhyDebug {
    private static var expected = 0
    private static var finished = 0
    private static var sheetClaimed = false

    struct CardLine: Encodable {
      let id: Int
      let wrong: String
      let right: String
      let source: String
    }

    struct CheckLine: Encodable {
      let sentence: String
      let corrected: String
      let modelVersion: String
      let latencyMs: Int
      let chip: String
      let cards: [CardLine]
    }

    struct FactLine: Encodable {
      let text: String
      let status: String
      let modelSaid: String?
    }

    struct ResultLine: Encodable {
      let sentence: String
      let card: CardLine
      let outcome: String
      let error: String?
      let modelVersion: String?
      let latencyMs: Int?
      let retried: Bool?
      let raw: ExportMistake?
      let checkedExplanation: String?
      let records: [FactCheckRecord]?
      let toolCalls: [ToolCallRecord]?
      let shown: [FactLine]?
      let overruled: Bool?
      let hidden: Int?
      /// The model's explanation is shown as the answer (not behind a disclosure).
      var explanationShown: Bool? = nil
      /// Whether the model was handed the dictionary tools.
      var tools: Bool? = nil
    }

    static func checked(_ answer: CheckedAnswer) {
      expected = answer.presentation.cards.count
      finished = 0
      sheetClaimed = false
      let ms = Int(answer.seconds * 1000)
      emit("WHY_CHECK", CheckLine(sentence: answer.input, corrected: answer.presentation.corrected, modelVersion: answer.modelVersion, latencyMs: ms, chip: answer.presentation.chip.rawValue, cards: answer.presentation.cards.map(card)))
      if expected == 0, UserDefaults.standard.string(forKey: "autoWhy") != nil { print("WHY_DONE 0") }
    }

    static func claimSheet() -> Bool {
      defer { sheetClaimed = true }
      return !sheetClaimed
    }

    static func explained(card c: CheckPresentation.Card, context: WhyContext, model: WhyModel) {
      let line: ResultLine
      switch model.phase {
      case let .done(o, p):
        line = ResultLine(
          sentence: context.sentence, card: card(c), outcome: "done", error: nil,
          modelVersion: o.modelVersion, latencyMs: Int(o.seconds * 1000), retried: o.retried,
          raw: ExportMistake(Mistake(span: c.wrong, type: "other", facts: o.raw.facts, correction: c.right, explanation: o.raw.explanation)),
          checkedExplanation: o.checked.explanation, records: o.report.records, toolCalls: o.toolCalls,
          shown: p.facts.map { FactLine(text: $0.text, status: status($0.status), modelSaid: modelSaid($0.status)) },
          overruled: p.overruled, hidden: p.hidden, explanationShown: p.showsExplanation,
          tools: UserDefaults.standard.string(forKey: "whyTools") == "on"
        )
      case let .failed(text):
        line = ResultLine(sentence: context.sentence, card: card(c), outcome: "failed", error: text, modelVersion: nil, latencyMs: nil, retried: nil, raw: nil, checkedExplanation: nil, records: nil, toolCalls: nil, shown: nil, overruled: nil, hidden: nil)
      case .unavailable:
        line = ResultLine(sentence: context.sentence, card: card(c), outcome: "unavailable", error: nil, modelVersion: nil, latencyMs: nil, retried: nil, raw: nil, checkedExplanation: nil, records: nil, toolCalls: nil, shown: nil, overruled: nil, hidden: nil)
      case .idle, .running:
        return
      }
      emit("WHY_RESULT", line)
      finished += 1
      if finished == expected { print("WHY_DONE \(finished)") }
    }

    private static func card(_ c: CheckPresentation.Card) -> CardLine {
      CardLine(id: c.id, wrong: c.wrong, right: c.right, source: c.source == .model ? "model" : "diff")
    }

    private static func status(_ s: CheckPresentation.FactLine.Status) -> String {
      switch s {
      case .checked: "checked"
      case .corrected: "corrected"
      case .removed: "removed"
      case .unchecked: "unchecked"
      case .fromDictionary: "from_dictionary"
      }
    }

    private static func modelSaid(_ s: CheckPresentation.FactLine.Status) -> String? {
      if case let .corrected(said) = s { return said }
      return nil
    }

    /// Draws the app's windows (sheets included) into Documents/name.png, for runs on a device
    /// where no screenshot tool can reach the screen.
    static func capture(_ name: String) {
      guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
            let bounds = scene.windows.first?.bounds else { return }
      let format = UIGraphicsImageRendererFormat()
      format.scale = scene.traitCollection.displayScale
      let image = UIGraphicsImageRenderer(bounds: bounds, format: format).image { _ in
        for window in scene.windows where !window.isHidden {
          window.drawHierarchy(in: window.frame, afterScreenUpdates: true)
        }
      }
      let url = URL.documentsDirectory.appending(path: "\(name).png")
      do {
        try image.pngData()?.write(to: url)
        print("WHY_SHOT \(url.lastPathComponent)")
      } catch {
        print("WHY_SHOT failed \(error)")
      }
    }

    private static func emit(_ tag: String, _ value: some Encodable) {
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
      guard let data = try? encoder.encode(value), let text = String(data: data, encoding: .utf8) else { return }
      print("\(tag) \(text)")
    }
  }
#endif

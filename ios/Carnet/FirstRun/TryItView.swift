import SwiftUI

/// "New to French? Try it in 60 seconds": five guided steps, one tap each. Live steps run the real
/// check, review, player and measures; a prepared or recorded example is labelled as one.
/// Nothing here is added to the learner's notebook.
struct TryItView: View {
  var onClose: () -> Void

  @State private var step: TryItStep = .gender
  @State private var states: [TryItStep: TryItRun] = [:]
  @State private var availability = SentenceChecker.onDeviceAvailability
  @State private var library = ListeningLibrary()
  @State private var path: [ListenRoute] = []

  private var onDeviceReady: Bool {
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("-simulateModelUnavailable") { return false }
    #endif
    return availability == "available"
  }

  var body: some View {
    NavigationStack(path: $path) {
      ScrollViewReader { scroller in
        ScrollView {
          VStack(alignment: .leading, spacing: 16) {
            StepProgress(current: step)
              .padding(.top, 8)
              .id("top")
            Text("Step \(step.number) of \(TryItStep.allCases.count)")
              .font(.caption.weight(.bold))
              .foregroundStyle(Theme.muted)
              .textCase(.uppercase)
            Text(step.title)
              .font(Theme.display(30))
              .foregroundStyle(Theme.ink)
              .fixedSize(horizontal: false, vertical: true)
              .accessibilityAddTraits(.isHeader)
              .accessibilityIdentifier("tryItTitle")
            Text(step.intro)
              .font(.subheadline)
              .foregroundStyle(Theme.muted)
              .fixedSize(horizontal: false, vertical: true)

            if step == .speak, let scenario = SpeakScenario.all.first(where: { $0.id == TryItContent.speakScenarioID }) {
              ScenarioCard(scenario: scenario, canChange: false) {}
            }
            FrenchCard(french: step.french, gloss: step.gloss, caption: step == .listen ? "A line from the scene" : nil)

            stepBody
              .id("result")
            Color.clear.frame(height: 1).id("bottom")
          }
          .padding(.horizontal, 16)
          .padding(.bottom, 24)
          .animation(.easeOut(duration: 0.2), value: states[step])
        }
        .onChange(of: step) { _, _ in scroller.scrollTo("top", anchor: .top) }
        .onChange(of: states[step]) { _, new in
          #if DEBUG
            // Screenshots of a finished step: `-tryItScroll result|bottom`.
            if let target = UserDefaults.standard.string(forKey: "tryItScroll"), (new ?? .idle) != .running {
              Task {
                try? await Task.sleep(for: .seconds(1))
                withAnimation { scroller.scrollTo(target, anchor: target == "bottom" ? .bottom : .top) }
              }
            }
          #endif
        }
      }
      .safeAreaInset(edge: .top, spacing: 0) { topBar }
      .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
      .background(Theme.desk.ignoresSafeArea())
      .toolbar(.hidden, for: .navigationBar)
      .navigationDestination(for: ListenRoute.self) { route in
        if case let .scene(id, sceneID) = route, let pack = library.pack(id: id),
           let scene = pack.scenes.first(where: { $0.id == sceneID }) {
          SceneView(pack: pack, scene: scene, store: library.store)
            .navigationTitle(scene.title)
            .toolbar(.visible, for: .navigationBar)
        }
      }
    }
    .tint(Theme.ink)
    .task {
      library.load()
      #if DEBUG
        await debugStart()
      #endif
    }
  }

  // Bars

  private var topBar: some View {
    HStack {
      Text("Try Carnet")
        .font(Theme.display(22, relativeTo: .headline))
        .foregroundStyle(Theme.ink)
      Spacer()
      Button("Close", action: onClose)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Theme.ink)
        .accessibilityIdentifier("tryItClose")
    }
    .padding(.horizontal, 16)
    .padding(.top, 6)
    .padding(.bottom, 8)
    .background(Theme.desk)
    .overlay(alignment: .bottom) { Rectangle().fill(Theme.ink.opacity(0.08)).frame(height: 0.5) }
  }

  private var bottomBar: some View {
    HStack(spacing: 12) {
      if let previous = TryItStep(rawValue: step.rawValue - 1) {
        Button("Back") { step = previous }
          .buttonStyle(OutlinePillStyle())
          .frame(width: 110)
          .accessibilityIdentifier("tryItBack")
      }
      let label = Text(step == .speak ? "Done, start writing" : "Next step")
        .font(.headline)
        .frame(maxWidth: .infinity, minHeight: 50)
      let next = {
        if let next = TryItStep(rawValue: step.rawValue + 1) { step = next } else { onClose() }
      }
      // One red button at a time: the step's own action until it has run, then "Next step".
      if (states[step] ?? .idle) == .idle {
        Button(action: next) { label.font(.headline) }
          .buttonStyle(OutlinePillStyle())
          .accessibilityIdentifier("tryItNext")
      } else {
        Button(action: next) { label }
          .buttonStyle(FilledPillStyle())
          .accessibilityIdentifier("tryItNext")
      }
    }
    .padding(.horizontal, 16)
    .padding(.top, 10)
    .padding(.bottom, 6)
    .background(Theme.desk)
    .overlay(alignment: .top) { Rectangle().fill(Theme.ink.opacity(0.08)).frame(height: 0.5) }
  }

  // Step body

  @ViewBuilder private var stepBody: some View {
    let run = states[step] ?? .idle
    switch run {
    case .idle:
      VStack(alignment: .leading, spacing: 10) {
        if step == .challenge {
          WhereLine(text: TryItWhere.challengeBefore, systemImage: "doc.text")
        }
        Button { start(step) } label: {
          Text(step.buttonTitle)
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 52)
        }
        .buttonStyle(FilledPillStyle())
        .accessibilityIdentifier("tryItRun")
        Text("Try-it checks aren't added to your notebook.")
          .font(.caption)
          .foregroundStyle(Theme.muted)
      }
    case .running:
      HStack(spacing: 10) {
        ProgressView()
        Text(onDeviceReady ? "Checking on this iPhone…" : "Checking in the cloud…")
          .font(.callout)
          .foregroundStyle(Theme.ink)
      }
      .accessibilityIdentifier("tryItRunning")
    case let .failed(message):
      VStack(alignment: .leading, spacing: 10) {
        FailurePanel(message: message)
        Button("Try again") { start(step) }
          .buttonStyle(OutlinePillStyle())
      }
    case let .checked(answer, recorded):
      checkedBody(answer: answer, recorded: recorded)
    case let .prepared(answer):
      VStack(alignment: .leading, spacing: 10) {
        ExampleLabel(
          title: "Prepared example, not a live check",
          detail: "Apple's on-device model mixed up viens and venez in our accuracy test; this card shows that kind of wrong call. The dictionary check on it ran on this iPhone just now, and the review you start is live, in the cloud."
        )
        ResultView(answer: answer, mood: Self.mood(answer))
      }
    case .listen:
      VStack(alignment: .leading, spacing: 10) {
        WhereLine(text: TryItWhere.listen, systemImage: "airplane")
        Button { openScene() } label: {
          Text("Open the scene again")
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 50)
        }
        .buttonStyle(OutlinePillStyle())
      }
    case let .spoken(check):
      VStack(alignment: .leading, spacing: 12) {
        WhereLine(text: TryItWhere.speak(onDevice: check.answer.ranOnDevice), systemImage: check.answer.ranOnDevice ? "iphone" : "cloud")
        SpokenFeedback(check: check)
        ResultView(answer: check.answer, mood: Self.mood(check.answer))
      }
    }
  }

  @ViewBuilder private func checkedBody(answer: CheckedAnswer, recorded: CheckedAnswer?) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      WhereLine(text: TryItWhere.check(onDevice: answer.ranOnDevice), systemImage: answer.ranOnDevice ? "iphone" : "cloud")
      if step == .wordsWereRight, answer.presentation.upheld.isEmpty {
        // The live model didn't make the change this time: say so, then show the recorded answer.
        Text("This time the model didn't change salle, so there was nothing for the dictionary to turn down. Here is the live result, then a prepared answer that shows what happens when it does.")
          .font(.subheadline)
          .foregroundStyle(Theme.ink)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityIdentifier("tryItNoRepro")
      } else {
        Label("Live result", systemImage: "dot.radiowaves.left.and.right")
          .labelStyle(TightLabelStyle())
          .font(.footnote.weight(.semibold))
          .foregroundStyle(Theme.muted)
          .accessibilityIdentifier("tryItLive")
      }
      ResultView(answer: answer, mood: Self.mood(answer))
      if let recorded {
        ExampleLabel(
          title: "Prepared example, not a live check",
          detail: "We wrote this model answer to show the turned-down card: it calls salle masculine. The dictionary check on it ran on this iPhone just now. In our Simulator test the live model didn't make a change like this on 45 everyday sentences, so it's rare."
        )
        .padding(.top, 8)
        ResultView(answer: recorded, mood: Self.mood(recorded))
      }
    }
  }

  // Actions

  private func start(_ step: TryItStep) {
    switch step {
    case .gender, .wordsWereRight:
      states[step] = .running
      Task { await check(step) }
    case .challenge:
      let (checked, report) = AnswerChecker.check(TryItContent.challengeAnswer)
      states[step] = .prepared(CheckedAnswer(input: step.french, outcome: .init(
        result: TryItContent.challengeAnswer, checked: checked, report: report,
        modelVersion: SentenceChecker.onDeviceModelVersion, toolCalls: [], latency: .zero, retried: false
      )))
    case .listen:
      states[step] = .listen
      openScene()
    case .speak:
      states[step] = .running
      Task { await speak() }
    }
  }

  private var route: SentenceChecker.Route { onDeviceReady ? .onDeviceOnly : .cloudFirst }

  private func check(_ step: TryItStep) async {
    let route = self.route
    do {
      let outcome = try await SentenceChecker(route: route, tools: .default).checkSignedIn(step.french)
      let answer = CheckedAnswer(input: step.french, outcome: outcome)
      Self.log(step, outcome)
      var recorded: CheckedAnswer?
      if step == .wordsWereRight, answer.presentation.upheld.isEmpty {
        let (checked, report) = AnswerChecker.check(TryItContent.preparedTurnedDown)
        recorded = CheckedAnswer(input: step.french, outcome: .init(
          result: TryItContent.preparedTurnedDown, checked: checked, report: report,
          modelVersion: SentenceChecker.onDeviceModelVersion, toolCalls: [], latency: .zero, retried: false
        ))
      }
      states[step] = .checked(answer, recorded: recorded)
    } catch {
      states[step] = .failed(CheckView.plainError(error, route: route))
    }
  }

  private func speak() async {
    let input = TryItStep.speak.french
    guard let scenario = SpeakScenario.all.first(where: { $0.id == TryItContent.speakScenarioID }) else { return }
    let report = QuestionMeasurer.measure(input)
    let route = self.route
    do {
      var checker = SentenceChecker(route: route, tools: .default)
      checker.traceFeature = .speak
      let outcome = try await checker.checkSignedIn(input)
      Self.log(.speak, outcome)
      states[.speak] = .spoken(SpokenCheck(answer: CheckedAnswer(input: input, outcome: outcome), report: report, pace: nil, scenario: scenario, source: .keyboard))
    } catch {
      states[.speak] = .failed(CheckView.plainError(error, route: route))
    }
  }

  private func openScene() {
    let pack = library.pack(id: TryItContent.listenPackID) ?? library.packs.first
    guard let pack else { return }
    let scene = pack.scenes.first { $0.id == TryItContent.listenSceneID && pack.id == TryItContent.listenPackID } ?? pack.scenes.first
    guard let scene else { return }
    path = [.scene(pack.id, scene.id)]
  }

  static func mood(_ answer: CheckedAnswer) -> Mascot.Mood {
    if answer.presentation.chip == .correctedByDictionary || !answer.presentation.upheld.isEmpty { return .highlighting }
    return answer.presentation.isClean ? .happy : .spotted
  }

  /// The model's raw answer, in the console, so a recorded example can be checked against a live one.
  private static func log(_ step: TryItStep, _ outcome: SentenceChecker.Outcome) {
    let mistakes = outcome.result.mistakes.map { m in
      "{span: \(m.span), correction: \(m.correction), type: \(m.type), facts: \(m.facts.map { "\($0.kind) \($0.word) \($0.value)" })}"
    }
    print("[try-it] step \(step.number) model \(outcome.modelVersion) corrected: \(outcome.result.corrected) mistakes: \(mistakes) upheld: \(CheckPresentation(input: step.french, checked: outcome.checked, report: outcome.report).upheld.count)")
  }

  #if DEBUG
    /// `-tryItStep N` opens step N (1 to 5); `-tryItRun` taps its button; `-tryItScroll result` scrolls to it.
    private func debugStart() async {
      if TryItHunt.isRequested {
        await TryItHunt.run()
        return
      }
      let defaults = UserDefaults.standard
      let n = defaults.integer(forKey: "tryItStep")
      if n >= 1, let s = TryItStep(rawValue: n - 1) { step = s }
      if ProcessInfo.processInfo.arguments.contains("-tryItRun") {
        try? await Task.sleep(for: .seconds(0.5))
        start(step)
      }
    }
  #endif
}

/// Where a Try-it step is.
enum TryItRun: Equatable {
  case idle
  case running
  case failed(String)
  /// A live check; `recorded` is step 2's labelled prepared answer, shown when the live check has no turned-down change.
  case checked(CheckedAnswer, recorded: CheckedAnswer?)
  /// Step 3's prepared call, through the live dictionary check.
  case prepared(CheckedAnswer)
  case listen
  case spoken(SpokenCheck)
}

/// Five short bars: ink for steps done and the current one.
struct StepProgress: View {
  let current: TryItStep

  var body: some View {
    HStack(spacing: 6) {
      ForEach(TryItStep.allCases) { s in
        Capsule()
          .fill(s.rawValue <= current.rawValue ? Theme.ink : Theme.ruling)
          .frame(height: 4)
      }
    }
    .accessibilityElement()
    .accessibilityLabel("Step \(current.number) of \(TryItStep.allCases.count)")
  }
}

/// The step's French on a notebook page, with its English meaning under it.
struct FrenchCard: View {
  let french: String
  let gloss: String
  var caption: String? = nil

  var body: some View {
    NotebookPage {
      VStack(alignment: .leading, spacing: 8) {
        if let caption {
          Text(caption)
            .font(.caption.weight(.bold))
            .foregroundStyle(Theme.muted)
            .textCase(.uppercase)
        }
        Text(french)
          .font(Theme.display(22, weight: 700, relativeTo: .title3))
          .foregroundStyle(Theme.ink)
          .fixedSize(horizontal: false, vertical: true)
          .environment(\.locale, Locale(identifier: "fr-CA"))
          .accessibilityIdentifier("tryItFrench")
        Text(gloss)
          .font(.subheadline)
          .foregroundStyle(Theme.muted)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityIdentifier("tryItGloss")
      }
    }
    .accessibilityElement(children: .combine)
  }
}

/// One plain line saying where a step ran.
struct WhereLine: View {
  let text: String
  let systemImage: String

  var body: some View {
    Label {
      Text(text).fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: systemImage)
    }
    .labelStyle(TightLabelStyle())
    .font(.subheadline.weight(.semibold))
    .foregroundStyle(Theme.ink)
    .accessibilityIdentifier("tryItWhere")
  }
}

/// The label over a prepared or recorded example, so it is never mistaken for a live result.
struct ExampleLabel: View {
  let title: String
  let detail: String

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Label(title, systemImage: "doc.text")
        .labelStyle(TightLabelStyle())
        .font(.subheadline.weight(.bold))
        .foregroundStyle(Theme.ink)
      Text(detail)
        .font(.footnote)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(14)
    .frame(maxWidth: .infinity, alignment: .leading)
    // A plain page, like the other status panels: only buttons get outlines.
    .background(Theme.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("exampleLabel")
  }
}

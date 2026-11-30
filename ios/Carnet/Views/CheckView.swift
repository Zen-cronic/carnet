import SwiftUI

/// The check screen: write or dictate French, check it on this iPhone, and see each mistake
/// marked in your own words, with the grammar facts the dictionary checked.
struct CheckView: View {
  enum Phase: Equatable {
    case editing
    case checking
    case done(CheckedAnswer)
    case failed(String)
  }

  @State private var text = ""
  @State private var phase: Phase = .editing
  @State private var availability = SentenceChecker.onDeviceAvailability
  @FocusState private var editorFocused: Bool
  @State private var showMeasure = false
  @State private var showMistakes = false
  /// The "seen before" line for each card of the current result, from the notebook as it was before it.
  @State private var seenNotes: [Int: String] = [:]
  /// The text Apple's on-device model couldn't answer, when its failure offers to check that text in the
  /// cloud (`offersCloudRetry`). The button shows, and sends this text, only while the editor holds it.
  @State private var cloudRetryText: String?
  /// The route of the check that is running, so the busy button says where it runs.
  @State private var checkingRoute: SentenceChecker.Route = .onDeviceOnly
  @Environment(\.dynamicTypeSize) private var typeSize

  static let example = "Je pense que tu as pris la bus ce matin."

  private var onDeviceReady: Bool {
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("-simulateModelUnavailable") { return false }
    #endif
    return availability == "available"
  }

  private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

  private var mood: Mascot.Mood {
    switch phase {
    case .editing: onDeviceReady ? .idle : .asleep
    case .checking: .thinking
    case let .done(answer):
      // When the dictionary overruled the model, the mascot holds up the highlighter.
      if answer.presentation.chip == .correctedByDictionary || !answer.presentation.upheld.isEmpty { .highlighting }
      else if answer.presentation.isClean { .happy }
      else { .spotted }
    case .failed: .failed
    }
  }

  var body: some View {
    NavigationStack {
      ScrollViewReader { scroller in
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          if case let .done(answer) = phase {
            // After a check the learner's own sentence, marked up, takes the editor's place.
            ResultView(answer: answer, mood: mood, seenNotes: seenNotes)
              .transition(.opacity)
            resultActions
              .id("bottom")
          } else {
            header
            editor
            // The reason sits right above the Check button, which is also the retry.
            if case let .failed(message) = phase {
              FailurePanel(message: message)
              if let input = Self.cloudRetryInput(failed: cloudRetryText, editor: text) {
                cloudRetry(input)
              }
            }
            actions
            // Without the on-device model, the cloud button stays in reach; the mascot sleeps below it.
            if !onDeviceReady {
              UnavailablePanel(reason: availability)
            }
            if phase == .editing, text.isEmpty {
              FirstRunLinks()
            }
            if showsWaitingScene {
              MascotScene(kind: .waiting)
                .padding(.top, 18)
            }
          }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 32)
        .animation(.easeOut(duration: 0.2), value: phase)
      }
      .onChange(of: phase) { _, new in
        #if DEBUG
          // Screenshots of the lower part of a result: -scrollTo cards|bottom.
          let args = ProcessInfo.processInfo.arguments
          if case .done = new, let i = args.firstIndex(of: "-scrollTo"), i + 1 < args.count {
            let target = args[i + 1]
            Task {
              try? await Task.sleep(for: .seconds(1))
              scroller.scrollTo(target, anchor: .top)
            }
          }
        #endif
      }
      }
      .safeAreaInset(edge: .top, spacing: 0) {
        // The wordmark and offline status stay put while the result scrolls under them.
        topBar
          .padding(.horizontal, 16)
          .padding(.bottom, 8)
          .background(Theme.desk)
          .overlay(alignment: .bottom) { Rectangle().fill(Theme.ink.opacity(0.08)).frame(height: 0.5) }
      }
      // Room for the floating tab bar, so the last button never sits under it.
      .contentMargins(.bottom, Theme.tabBarClearance, for: .scrollContent)
      .scrollDismissesKeyboard(.interactively)
      .background(Theme.desk.ignoresSafeArea())
      .toolbar(.hidden, for: .navigationBar)
      .navigationDestination(isPresented: $showMistakes) { MistakesView() }
      .navigationDestination(isPresented: $showMeasure) {
        #if DEBUG
          KillTestView()
        #endif
      }
      .task { await debugAutoplay() }
    }
    .tint(Theme.pen)
    #if DEBUG
      .overlay {
        if ProcessInfo.processInfo.arguments.contains("-mascotSheet") { MascotSheet() }
      }
    #endif
  }

  /// The wordmark and the offline status. In debug builds a long press on the wordmark opens the
  /// measurement screen, so no unexplained icon sits in the header.
  private var topBar: some View {
    CarnetHeader(availability: $availability, forceUnavailable: !onDeviceReady && availability == "available", onMistakes: { showMistakes = true }) {
      #if DEBUG
        showMeasure = true
      #endif
    }
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Check your French")
        .displayFont(34)
        .foregroundStyle(Theme.ink)
        .fixedSize(horizontal: false, vertical: true)
      HStack(alignment: .bottom, spacing: 12) {
        Text("Noun gender, verb forms and être or avoir, checked on this iPhone against a French dictionary.")
          .font(.subheadline)
          .foregroundStyle(Theme.muted)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.bottom, 6)
        Spacer(minLength: 0)
        // When the mascot has the stage below (empty or asleep), it isn't repeated up here,
        // but its slot stays, so the line above keeps the same width in every state.
        if typeSize.isAccessibilitySize {
          // At the largest text sizes the line gets the full width; the mascot is decoration.
          EmptyView()
        } else if onDeviceReady, !showsWaitingScene {
          Mascot(mood: mood)
            .frame(width: 84)
            .padding(.top, -40)
            .padding(.bottom, -2)
        } else {
          Color.clear.frame(width: 84, height: 1)
        }
      }
    }
    .padding(.top, 14)
  }

  private var showsWaitingScene: Bool { onDeviceReady && phase == .editing && text.isEmpty }

  private var editor: some View {
    NotebookPage {
      ZStack(alignment: .topLeading) {
        if text.isEmpty {
          Text("Type or dictate a sentence or a short paragraph in French.")
            .font(.title3.weight(.medium))
            .foregroundStyle(Theme.muted)
            .allowsHitTesting(false)
            .padding(.top, 4)
        }
        FrenchTextView(text: $text, accessibilityLabel: "Your French")
          .focused($editorFocused)
          .frame(minHeight: 168)
      }
    }
  }

  @ViewBuilder private var actions: some View {
    VStack(spacing: 10) {
      Button {
        Task { await check(route: onDeviceReady ? .onDeviceOnly : .cloudFirst) }
      } label: {
        HStack(spacing: 8) {
          if phase == .checking {
            ProgressView().tint(Theme.onAction)
          }
          Text(buttonTitle)
        }
        .font(.headline)
        .frame(maxWidth: .infinity, minHeight: 52)
      }
      .buttonStyle(FilledPillStyle(busy: phase == .checking))
      .disabled(phase == .checking || trimmed.isEmpty)
      .accessibilityIdentifier("checkButton")

      if text.isEmpty, phase == .editing {
        Button("Try an example sentence") { text = Self.example }
          .buttonStyle(OutlinePillStyle())
          .accessibilityIdentifier("exampleButton")
      }
    }
  }

  /// Offered only after Apple's on-device model couldn't answer: the same text, checked by the cloud model
  /// of the check's cloud route, and only when the learner taps. Nothing is sent without the tap, and the
  /// tap sends the text the on-device model tried (`cloudRetryInput`), never an edited one.
  private func cloudRetry(_ input: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Button {
        Task { await check(route: .cloudOnly, input: input) }
      } label: {
        Text("Check it in the cloud instead")
          .frame(maxWidth: .infinity)
      }
      .buttonStyle(OutlinePillStyle())
      .disabled(phase == .checking)
      .accessibilityIdentifier("cloudRetryButton")
      Text("Sends this text to \(CloudModelConfig.checkCloudModel) through Firebase AI Logic. Nothing is sent unless you tap.")
        .font(.footnote)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private var resultActions: some View {
    VStack(spacing: 10) {
      Button {
        text = ""
        phase = .editing
        editorFocused = true
      } label: {
        Text("Check another sentence")
          .font(.headline)
          .frame(maxWidth: .infinity, minHeight: 52)
      }
      .buttonStyle(FilledPillStyle())
      .accessibilityIdentifier("clearButton")
      Button("Edit this sentence") {
        phase = .editing
        editorFocused = true
      }
      .buttonStyle(OutlinePillStyle())
      .accessibilityIdentifier("editButton")
    }
    .padding(.top, 4)
  }

  private var buttonTitle: String {
    Self.buttonTitle(checking: phase == .checking ? checkingRoute : nil, onDeviceReady: onDeviceReady)
  }

  /// The Check button's title. While a check runs (`route` is the route it took) it says where: in the
  /// cloud on the cloud-first and cloud-only routes, on this iPhone otherwise. A cloud check can run on an
  /// iPhone where Apple's model is ready ("Check it in the cloud instead"), so readiness doesn't decide it.
  nonisolated static func buttonTitle(checking route: SentenceChecker.Route?, onDeviceReady: Bool) -> String {
    switch route {
    case .cloudOnly?, .cloudFirst?: "Checking in the cloud…"
    case .onDeviceOnly?, .hybrid?: "Checking on this iPhone…"
    case nil: onDeviceReady ? "Check" : "Check in the cloud"
    }
  }

  /// Checks `input`, or the editor's text when it is nil.
  private func check(route: SentenceChecker.Route, input: String? = nil) async {
    let input = input ?? trimmed
    guard !input.isEmpty else { return }
    editorFocused = false
    cloudRetryText = nil
    checkingRoute = route
    phase = .checking
    do {
      let outcome = try await SentenceChecker(route: route, tools: .default).checkSignedIn(input)
      show(CheckedAnswer(input: input, outcome: outcome))
    } catch {
      phase = .failed(Self.plainError(error, route: route))
      cloudRetryText = Self.offersCloudRetry(error, route: route, enabled: CloudModelConfig.cloudRetryEnabled) ? input : nil
    }
  }

  /// The text "Check it in the cloud instead" sends: the text Apple's on-device model couldn't answer,
  /// offered only while the editor still holds it (spaces around it aside). The failure messages ask the
  /// learner to shorten or reword the text; once they do, the button goes, so a tap never sends a text
  /// the on-device model didn't try. Putting the same text back brings the button back.
  nonisolated static func cloudRetryInput(failed: String?, editor: String) -> String? {
    guard let failed, !failed.isEmpty, editor.trimmingCharacters(in: .whitespacesAndNewlines) == failed else { return nil }
    return failed
  }

  /// Whether a failed check offers "Check it in the cloud instead": only when Apple's on-device model ran
  /// and couldn't answer this text (an incomplete answer even after the retry, a text it declined through
  /// a guardrail or its own refusal, a text too long for it), never when the model isn't on this iPhone
  /// (the Check button already goes to the cloud there), never after a cloud check, and never when Remote
  /// Config `check_cloud_retry` is off.
  nonisolated static func offersCloudRetry(_ error: any Error, route: SentenceChecker.Route, enabled: Bool) -> Bool {
    guard enabled, route == .onDeviceOnly else { return false }
    let text = String(describing: error)
    return isRefusal(text) || ["decodingFailure", "guardrailViolation", "exceededContextWindowSize"].contains { text.contains($0) }
  }

  /// Whether an error's description is Apple's model refusing the text
  /// (`LanguageModelSession.GenerationError.refusal`), which reads
  /// "refusal(FoundationModels.LanguageModelSession.GenerationError.Refusal(…), …)".
  nonisolated static func isRefusal(_ description: String) -> Bool {
    description.hasPrefix("refusal(") || description.contains("GenerationError.Refusal(")
  }

  /// Shows a finished check. Each card is noted in the notebook; a card whose lemma and rule were seen
  /// before gets a small line saying when. The notebook is read here, in code, and never sent to a model.
  private func show(_ answer: CheckedAnswer) {
    seenNotes = MistakeLedger.shared.noteCheck(answer.presentation, sentence: answer.input)
    ProofRecord.shared.noteCheck(answer)
    phase = .done(answer)
  }

  /// One plain sentence for the learner that names the real cause; the full error stays in the console.
  ///
  /// `route` is the route the check took. On the cloud-first route Apple's model only stands in after the
  /// cloud call failed, so its "not available" error there means the cloud didn't answer and this iPhone
  /// can't check offline, not that the on-device model is the problem. A cloud error that says
  /// "UNAVAILABLE" (a busy server) is read as a cloud error, never as Apple's model.
  nonisolated static func plainError(_ error: any Error, route: SentenceChecker.Route) -> String {
    let text = String(describing: error)
    print("Check failed: \(text)")
    // Gemini stopped before a complete answer: the text was too long for one answer, or it declined it.
    switch CloudFailure.stop(error) {
    case .tooLong?: return "The text is too long for one cloud check. Check a few sentences at a time."
    case .declined?: return "The cloud model declined to check this text. Try rewording it."
    case nil: break
    }
    // What Apple's on-device model says about its own answer.
    if text.contains("exceededContextWindowSize") { return "The text is too long for the on-device model. Check one or two sentences at a time." }
    if text.contains("guardrailViolation") || isRefusal(text) { return "The on-device model declined to read this text. Try rewording it." }
    if text.contains("decodingFailure") { return "The model's answer came back incomplete, twice. Try again, or shorten the text." }
    if route == .onDeviceOnly {
      if text.contains("assetsUnavailable") || text.contains("unavailable") { return "Apple's on-device model is not ready on this iPhone yet." }
      return "Something went wrong during the check. Try again."
    }
    // The cloud asked first and failed, then Apple's model couldn't stand in.
    if text.contains("assetsUnavailable") {
      return "The cloud check didn't go through, and this iPhone can't check offline. Check the internet connection and try again."
    }
    switch CloudFailure.classify(error) {
    case .offline: return "The cloud check needs an internet connection."
    case .transient: return "The cloud model was busy. Try again in a minute."
    case .modelUnavailable: return "The cloud model couldn't take the check right now. Try again later."
    case .fatal: return "Something went wrong during the check. Try again."
    }
  }

  private func debugAutoplay() async {
    #if DEBUG
      let args = ProcessInfo.processInfo.arguments
      // `-openMistakes` opens "My mistakes", for screenshots of the notebook.
      if args.contains("-openMistakes") { showMistakes = true }
      if let i = args.firstIndex(of: "-demoText"), i + 1 < args.count { text = args[i + 1] }
      // Renders the failure state without breaking the model, for screenshots of that state.
      if args.contains("-simulateCheckFailure") {
        phase = .failed(Self.plainError(SimulatedFailure.decodingFailure, route: .onDeviceOnly))
        cloudRetryText = Self.offersCloudRetry(SimulatedFailure.decodingFailure, route: .onDeviceOnly, enabled: CloudModelConfig.cloudRetryEnabled) ? trimmed : nil
        return
      }
      // Renders a dictionary correction without waiting for the model to misstate a fact: a fixed
      // model answer that calls "garage" feminine goes through the real dictionary check.
      if args.contains("-simulateDictionaryCorrection") {
        let input = "Hier, j'ai réparé la garage."
        let answer = CheckResult(corrected: "Hier, j'ai réparé le garage.", mistakes: [
          Mistake(span: "la garage", type: "gender", facts: [GrammarFact(kind: "gender", word: "garage", value: "féminin", tense: "", person: 0)], correction: "le garage", explanation: ""),
        ])
        let (checked, report) = AnswerChecker.check(answer)
        text = input
        show(CheckedAnswer(input: input, outcome: .init(result: answer, checked: checked, report: report, modelVersion: SentenceChecker.onDeviceModelVersion, toolCalls: [], latency: .seconds(2), retried: false)))
        return
      }
      // `-simulateTurnedDown` (or `-simulateTurnedDown mixed`) renders a change the dictionary turns down:
      // a fixed model answer calls "salle" masculine and writes "le salle", through the real check.
      if let i = args.firstIndex(of: "-simulateTurnedDown") {
        let mixed = i + 1 < args.count && args[i + 1] == "mixed"
        let salle = Mistake(span: "la salle", type: "gender", facts: [GrammarFact(kind: "gender", word: "salle", value: "masculin", tense: "", person: 0)], correction: "le salle", explanation: "Salle is masculine.")
        let input = mixed ? "Hier, j'ai entré dans la salle de classe." : "Après le cours, je range la salle."
        let answer = mixed
          ? CheckResult(corrected: "Hier, je suis entré dans le salle de classe.", mistakes: [
            Mistake(span: "j'ai entré", type: "auxiliary", facts: [GrammarFact(kind: "auxiliary", word: "entrer", value: "être", tense: "", person: 0)], correction: "je suis entré", explanation: "Entrer takes être."),
            salle,
          ])
          : CheckResult(corrected: "Après le cours, je range le salle.", mistakes: [salle])
        let (checked, report) = AnswerChecker.check(answer)
        text = input
        show(CheckedAnswer(input: input, outcome: .init(result: answer, checked: checked, report: report, modelVersion: SentenceChecker.onDeviceModelVersion, toolCalls: [], latency: .seconds(2), retried: false)))
        return
      }
      // `-challengeFixture w4` shows a case from Documents/challenge-cases.json as if the on-device check
      // had made that call, so the Challenge button can be filmed on a known wrong call. The cloud review
      // it starts is real.
      if let i = args.firstIndex(of: "-challengeFixture"), i + 1 < args.count,
         let c = try? ChallengeRun.loadCases().first(where: { $0.id == args[i + 1] }) {
        let (checked, report) = AnswerChecker.check(c.answer)
        text = c.sentence
        show(CheckedAnswer(input: c.sentence, outcome: .init(result: c.answer, checked: checked, report: report, modelVersion: SentenceChecker.onDeviceModelVersion, toolCalls: [], latency: .seconds(3), retried: false)))
        return
      }
      if args.contains("-autoCheck") {
        try? await Task.sleep(for: .seconds(1))
        await check(route: onDeviceReady ? .onDeviceOnly : .cloudFirst)
      }
    #endif
  }
}

#if DEBUG
  private enum SimulatedFailure: Error { case decodingFailure }
#endif

/// A finished check, with the text exactly as it was sent.
struct CheckedAnswer: Equatable {
  let input: String
  let modelVersion: String
  let latency: Duration
  let toolCalls: [ToolCallRecord]
  let presentation: CheckPresentation
  /// The cloud model the check's cloud routes ask (Remote Config `check_cloud_model`). When the answer came
  /// from the cloud, the source line names it and a card's challenge carries it (`WhyContext`).
  let cloudModel: String

  init(input: String, outcome: SentenceChecker.Outcome, cloudModel: String = SentenceChecker.cloudModelName) {
    self.input = input
    modelVersion = outcome.modelVersion
    latency = outcome.latency
    toolCalls = outcome.toolCalls
    presentation = CheckPresentation(input: input, checked: outcome.checked, report: outcome.report)
    self.cloudModel = cloudModel
  }

  var ranOnDevice: Bool { modelVersion == SentenceChecker.onDeviceModelVersion }
  var seconds: Double { Double(latency.components.seconds) + Double(latency.components.attoseconds) / 1e18 }
}

/// The wordmark and whether checks work offline, at the top of both tabs.
struct CarnetHeader: View {
  @Binding var availability: String
  var forceUnavailable = false
  /// The link to "My mistakes", the same on every tab.
  var onMistakes: (() -> Void)? = nil
  /// Debug builds only: a long press on the wordmark opens the measurement screen.
  var onDebugLongPress: () -> Void = {}

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    // From XXXL up the wordmark takes its own row and the actions sit under it, so nothing is cut off
    // and the wordmark never wraps. The header is pinned, so it stops growing at the first accessibility size.
    let stacked = Self.stacks(at: typeSize)
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 10) {
        wordmark
        Spacer(minLength: 0)
        if !stacked { actions }
      }
      if stacked {
        HStack(spacing: 12) { actions }
      }
    }
    .frame(minHeight: 36)
    // A blue band, as in the Chrome extension: white wordmark and white chips on the blue fill.
    .padding(.leading, 16)
    .padding(.trailing, 12)
    .padding(.vertical, 6)
    .background(Theme.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    .padding(.top, 6)
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
  }

  /// Whether the actions go on a row under the wordmark: at XXXL and up, where one row runs out of width.
  nonisolated static func stacks(at size: DynamicTypeSize) -> Bool { size >= .xxxLarge }

  private var wordmark: some View {
    Text("Carnet")
      .displayFont(22, relativeTo: .headline)
      .foregroundStyle(Theme.onFill)
      .lineLimit(1)
      .fixedSize()
      .accessibilityAddTraits(.isHeader)
    #if DEBUG
      .onLongPressGesture(minimumDuration: 0.8) { onDebugLongPress() }
      .accessibilityAction(named: "Measure (debug build)") { onDebugLongPress() }
      .accessibilityIdentifier("killTestLink")
    #endif
  }

  @ViewBuilder private var actions: some View {
    if let onMistakes {
      Button(action: onMistakes) {
        Label("My mistakes", systemImage: "book.closed")
          .fixedSize()
      }
      .buttonStyle(ChipButtonStyle(font: .footnote.weight(.bold), onFill: true))
      .accessibilityIdentifier("myMistakesButton")
    }
    OfflineReadyChip(availability: $availability, forceUnavailable: forceUnavailable)
  }
}

/// Shows whether Apple's on-device model is ready, so the learner knows checks work offline.
struct OfflineReadyChip: View {
  @Binding var availability: String
  var forceUnavailable = false
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    let ready = availability == "available" && !forceUnavailable
    Label(ready ? "Ready offline" : "Not ready offline", systemImage: ready ? "airplane" : "moon.zzz")
      .font(.caption.weight(.bold))
      // White on the header band in both states (the icon and the words tell them apart): 6.8 to 1, dark 5.1.
      .foregroundStyle(Theme.onFill)
      .fixedSize()
      .accessibilityIdentifier("offlineReadyChip")
      // Restarts whenever readiness flips, so polling resumes if the model stops being available.
      .task(id: Self.polls(availability)) {
        // The model can finish downloading while the screen is open; check again every few seconds until ready.
        while !Task.isCancelled, Self.polls(availability) {
          try? await Task.sleep(for: .seconds(3))
          availability = SentenceChecker.onDeviceAvailability
        }
      }
      // Apple Intelligence is turned off in Settings, outside the app: look again on coming back.
      .onChange(of: scenePhase) { _, phase in
        let now = Self.availability(after: phase, current: availability) { SentenceChecker.onDeviceAvailability }
        if now != availability { availability = now }
      }
  }

  /// Whether to keep asking every few seconds: until the model is ready.
  static func polls(_ availability: String) -> Bool { availability != "available" }

  /// The availability to show after the app's scene phase changes: read again on return to the foreground.
  static func availability(after phase: ScenePhase, current: String, read: () -> String) -> String {
    phase == .active ? read() : current
  }
}

/// Shown when Apple's on-device model can't run here: why, and what to do.
struct UnavailablePanel: View {
  let reason: String

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      // The mascot asleep, next to the reason: the on-device model isn't running.
      MascotScene(kind: .asleep)
        .frame(width: 92)
      VStack(alignment: .leading, spacing: 6) {
        Text("Checking on this iPhone needs Apple Intelligence")
          .font(.headline)
          .foregroundStyle(Theme.ink)
        Text(explanation)
          .font(.subheadline)
          .foregroundStyle(Theme.muted)
          .fixedSize(horizontal: false, vertical: true)
        Text("You can still check in the cloud with Gemini. That needs an internet connection.")
          .font(.subheadline)
          .foregroundStyle(Theme.muted)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Theme.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    .accessibilityIdentifier("unavailablePanel")
  }

  private var explanation: String {
    if reason.contains("appleIntelligenceNotEnabled") { return "Turn it on in Settings, Apple Intelligence & Siri." }
    if reason.contains("modelNotReady") { return "Apple's model is still downloading. Keep the iPhone on Wi-Fi and power for a while." }
    if reason.contains("deviceNotEligible") { return "This iPhone can't run Apple's on-device model." }
    return "Apple's on-device model is not available on this iPhone right now."
  }
}

struct FailurePanel: View {
  let message: String

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("The check didn't finish")
        .font(.headline)
        .foregroundStyle(Theme.ink)
      Text(message)
        .font(.subheadline)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Theme.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    .accessibilityIdentifier("failurePanel")
  }
}

struct FilledPillStyle: ButtonStyle {
  /// A running action stays full strength; only an action that can't run yet fades.
  var busy = false
  @Environment(\.isEnabled) private var isEnabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .foregroundStyle(isEnabled || busy ? Theme.onAction : Theme.muted)
      // Waiting for text: neutral grey, so the filled pill means an action that can run.
      .background(isEnabled || busy ? Theme.action.opacity(configuration.isPressed ? 0.8 : 1) : Theme.disabled, in: Capsule())
  }
}

struct OutlinePillStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(Theme.pen)
      .frame(maxWidth: .infinity, minHeight: 44)
      .background(Theme.page.opacity(configuration.isPressed ? 0.6 : 1), in: Capsule())
      // Blue ink outline, the secondary partner of the blue main button.
      .overlay(Capsule().strokeBorder(Theme.pen, lineWidth: 1.5))
  }
}

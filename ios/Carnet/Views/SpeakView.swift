import SwiftUI

/// Which speech model the Speak tab's microphone uses, picked by the pre-registered measurement
/// (eval/prereg/speaking-2026-11-21.md; results in eval/results/2026-11-21-speaking/): SpeechTranscriber
/// and DictationTranscriber both passed on the Mac; the rule takes the lower word error rate (0.0% vs 3.1%).
enum SpeakingConfig {
  static let engine: SpeechEngineKind = .transcriber
  static let locale = "fr-CA"
  static let localeName = "French (Canada)"
}

/// The Speak tab: TCF speaking task 2. The learner asks questions in a role-play, by voice or by
/// typing; code counts the questions, their forms, tu or vous, pace and pauses, and the on-device
/// check marks the grammar like the Write tab.
struct SpeakView: View {
  enum Phase: Equatable {
    case editing
    case checking
    case done(SpokenCheck)
    case failed(String)
  }

  enum Source: Equatable {
    case none
    /// Heard by the in-app microphone (possibly edited afterwards).
    case microphone(edited: Bool)
    /// Typed, or dictated with the keyboard's own microphone key.
    case keyboard
  }

  enum MicStatus: Equatable {
    case checking
    case ready
    case needsDownload
    case downloading
    case unavailable(String)
  }

  @AppStorage("speakScenario") private var scenarioIndex = 0
  @State private var text = ""
  /// Word timings, one list per recording, each on its own clock.
  @State private var recordings: [[HeardWord]] = []
  @State private var heardText = ""
  @State private var phase: Phase = .editing
  @State private var mic = MicRecorder()
  @State private var micStatus: MicStatus = .checking
  @State private var micError: String?
  @State private var availability = SentenceChecker.onDeviceAvailability
  @State private var seenNotes: [Int: String] = [:]
  @State private var showMistakes = false
  @FocusState private var editorFocused: Bool
  @Environment(\.dynamicTypeSize) private var typeSize

  private var scenario: SpeakScenario { SpeakScenario.all[scenarioIndex % SpeakScenario.all.count] }
  private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

  private var source: Source {
    if trimmed.isEmpty { return .none }
    if heardText.isEmpty { return .keyboard }
    return .microphone(edited: trimmed != heardText.trimmingCharacters(in: .whitespacesAndNewlines))
  }

  private var onDeviceReady: Bool {
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("-simulateModelUnavailable") { return false }
    #endif
    return availability == "available"
  }

  private var mood: Mascot.Mood {
    switch phase {
    case .editing: onDeviceReady ? (mic.state == .listening ? .writing : .idle) : .asleep
    case .checking: .thinking
    case let .done(check):
      if check.answer.presentation.chip == .correctedByDictionary || !check.answer.presentation.upheld.isEmpty { .highlighting }
      else if check.answer.presentation.isClean, check.offRegister.isEmpty { .happy }
      else { .spotted }
    case .failed: .failed
    }
  }

  var body: some View {
    NavigationStack {
      ScrollViewReader { scroller in
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          header
          ScenarioCard(scenario: scenario, canChange: phase == .editing && mic.state == .idle) {
            scenarioIndex = (scenarioIndex + 1) % SpeakScenario.all.count
          }
          if case let .done(check) = phase {
            SpokenFeedback(check: check)
              .transition(.opacity)
              .id("feedback")
            ResultView(answer: check.answer, mood: mood, seenNotes: seenNotes)
              .id("grammar")
            resultActions
              .id("bottom")
          } else {
            // The microphone first: speaking is the point of this tab; the page below shows what it heard.
            micPanel
            inputPage
            if case let .failed(message) = phase {
              FailurePanel(message: message)
            }
            checkButton
            if !onDeviceReady {
              UnavailablePanel(reason: availability)
            }
          }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 32)
        .animation(.easeOut(duration: 0.2), value: phase)
      }
      .onChange(of: phase) { _, new in
        #if DEBUG
          // Screenshots of the lower part of a result: -scrollTo feedback|questions|grammar|bottom.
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
        CarnetHeader(availability: $availability, forceUnavailable: !onDeviceReady && availability == "available", onMistakes: { showMistakes = true })
          .padding(.horizontal, 16)
          .padding(.bottom, 8)
          .background(Theme.desk)
          .overlay(alignment: .bottom) { Rectangle().fill(Theme.ink.opacity(0.08)).frame(height: 0.5) }
      }
      .contentMargins(.bottom, Theme.tabBarClearance, for: .scrollContent)
      .scrollDismissesKeyboard(.interactively)
      .background(Theme.desk.ignoresSafeArea())
      .toolbar(.hidden, for: .navigationBar)
      .navigationDestination(isPresented: $showMistakes) { MistakesView() }
      // My mistakes is pushed inside this tab, so `onDisappear` below doesn't fire: stop the microphone here too.
      .onChange(of: showMistakes) { _, open in if open { mic.cancel() } }
      .task { await refreshMic() }
      .task { await debugAutoplay() }
    }
    .tint(Theme.ink)
    // Leaving the Speak tab cancels a recording in progress, so the microphone never stays on behind another tab.
    .onDisappear { mic.cancel() }
  }

  // Header

  private var header: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Ask the questions")
        .displayFont(34)
        .foregroundStyle(Theme.ink)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
      HStack(alignment: .bottom, spacing: 12) {
        Text("TCF speaking task 2: you ask the questions. Measured and checked on this iPhone.")
          .font(.subheadline)
          .foregroundStyle(Theme.muted)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.bottom, 6)
        Spacer(minLength: 0)
        if !typeSize.isAccessibilitySize {
          Mascot(mood: mood)
            .frame(width: 84)
            .padding(.top, -40)
            .padding(.bottom, -2)
        }
      }
    }
    .padding(.top, 14)
  }

  // Input

  private var inputPage: some View {
    NotebookPage {
      VStack(alignment: .leading, spacing: 12) {
        ZStack(alignment: .topLeading) {
          if text.isEmpty, mic.state != .listening {
            Text("Say or type your questions in French, one after another.")
              .font(.title3.weight(.medium))
              .foregroundStyle(Theme.muted)
              .allowsHitTesting(false)
              .padding(.top, 4)
          }
          if mic.state == .listening || mic.state == .finishing {
            Text(mic.partial.isEmpty ? "Listening…" : mic.partial)
              .font(.title3.weight(.medium))
              .foregroundStyle(mic.partial.isEmpty ? Theme.muted : Theme.ink)
              .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
              .padding(.top, 4)
              .accessibilityIdentifier("partialTranscript")
          } else {
            FrenchTextView(text: $text, accessibilityLabel: "Your questions", grows: true)
              .focused($editorFocused)
              .frame(minHeight: 110)
          }
        }
        if source != .none {
          SourceBadge(source: source)
        }
      }
    }
  }

  @ViewBuilder private var micPanel: some View {
    switch micStatus {
    case .ready:
      MicButtonRow(recorder: mic, error: micError, toggle: toggleMic)
    case .checking:
      EmptyView()
    case .needsDownload, .downloading:
      VStack(alignment: .leading, spacing: 10) {
        Text("The microphone needs Apple's \(SpeakingConfig.localeName) speech model on this iPhone. It downloads once, then works offline.")
          .font(.subheadline)
          .foregroundStyle(Theme.muted)
          .fixedSize(horizontal: false, vertical: true)
        Button {
          Task { await downloadModel() }
        } label: {
          HStack(spacing: 8) {
            if micStatus == .downloading { ProgressView() }
            Text(micStatus == .downloading ? "Downloading the speech model…" : "Download the speech model")
          }
        }
        .buttonStyle(OutlinePillStyle())
        .disabled(micStatus == .downloading)
        KeyboardDictationHint()
      }
      .accessibilityIdentifier("micDownload")
    case let .unavailable(reason):
      VStack(alignment: .leading, spacing: 6) {
        Text("The in-app microphone isn't available here")
          .font(.headline)
          .foregroundStyle(Theme.ink)
        Text(reason)
          .font(.subheadline)
          .foregroundStyle(Theme.muted)
          .fixedSize(horizontal: false, vertical: true)
        KeyboardDictationHint()
      }
      .padding(16)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(Theme.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
      .accessibilityIdentifier("micUnavailable")
    }
  }

  private var checkButton: some View {
    Button {
      Task { await check() }
    } label: {
      HStack(spacing: 8) {
        if phase == .checking { ProgressView().tint(Theme.onAction) }
        Text(phase == .checking ? (onDeviceReady ? "Checking on this iPhone…" : "Checking in the cloud…") : (onDeviceReady ? "Check my questions" : "Check in the cloud"))
      }
      .font(.headline)
      .frame(maxWidth: .infinity, minHeight: 52)
    }
    .buttonStyle(FilledPillStyle(busy: phase == .checking))
    .disabled(phase == .checking || trimmed.isEmpty || mic.state != .idle)
    .accessibilityIdentifier("checkQuestionsButton")
  }

  private var resultActions: some View {
    VStack(spacing: 10) {
      Button {
        clear()
        scenarioIndex = (scenarioIndex + 1) % SpeakScenario.all.count
      } label: {
        Text("Next role-play")
          .font(.headline)
          .frame(maxWidth: .infinity, minHeight: 52)
      }
      .buttonStyle(FilledPillStyle())
      .accessibilityIdentifier("nextScenarioButton")
      Button("Try this role-play again") { clear() }
        .buttonStyle(OutlinePillStyle())
      Button("Edit my questions") { phase = .editing }
        .buttonStyle(OutlinePillStyle())
    }
    .padding(.top, 4)
  }

  // Actions

  private func clear() {
    text = ""
    recordings = []
    heardText = ""
    phase = .editing
  }

  private func refreshMic() async {
    let a = await SpeechEngines.availability(SpeakingConfig.engine, locale: SpeakingConfig.locale)
    if a.installed { micStatus = .ready }
    else if a.supported { micStatus = .needsDownload }
    else { micStatus = .unavailable("This iPhone has no on-device \(SpeakingConfig.localeName) speech model for apps.") }
    #if DEBUG
      // The Simulator can't run Apple's speech models; this shows the iPhone's ready state for screenshots.
      if ProcessInfo.processInfo.arguments.contains("-simulateMicReady") { micStatus = .ready }
      if ProcessInfo.processInfo.arguments.contains("-simulateMicUnavailable") {
        micStatus = .unavailable("This iPhone has no on-device \(SpeakingConfig.localeName) speech model for apps.")
      }
    #endif
  }

  private func downloadModel() async {
    micStatus = .downloading
    do {
      try await SpeechEngines.install(SpeakingConfig.engine, locale: SpeakingConfig.locale)
    } catch {
      micError = "The download didn't finish. Try again on Wi-Fi."
    }
    await refreshMic()
  }

  private func toggleMic() {
    micError = nil
    Task {
      if mic.state == .listening {
        do {
          let result = try await mic.stop()
          // A new recording is added after what is already written.
          let joined = [trimmed, result.text].filter { !$0.isEmpty }.joined(separator: " ")
          // Its timings stay apart from the earlier recordings', so the gap between two recordings is never a pause.
          recordings.append(result.words)
          text = joined
          heardText = joined
        } catch MicRecorder.MicError.cancelled {
          // Cancelled by leaving the tab: nothing to say.
        } catch {
          micError = "Nothing came through. Try again, a little closer to the microphone."
        }
      } else if mic.state == .idle {
        editorFocused = false
        do {
          try await mic.start(engine: SpeakingConfig.engine, locale: SpeakingConfig.locale)
        } catch MicRecorder.MicError.cancelled {
          // Cancelled by leaving the tab while the microphone was starting.
        } catch MicRecorder.MicError.microphoneDenied {
          micError = "Carnet can't use the microphone. Allow it in Settings, Carnet."
        } catch {
          micError = "The microphone didn't start. You can still dictate with the keyboard."
          print("Mic failed: \(error)")
        }
      }
    }
  }

  private func check() async {
    let input = trimmed
    guard !input.isEmpty else { return }
    editorFocused = false
    phase = .checking
    let report = QuestionMeasurer.measure(input)
    let pace = source == .keyboard ? nil : SpeakingPace(recordings: recordings)
    let route: SentenceChecker.Route = onDeviceReady ? .onDeviceOnly : .cloudFirst
    do {
      var checker = SentenceChecker(route: route, tools: .default)
      checker.traceFeature = .speak
      let outcome = try await checker.checkSignedIn(input)
      let answer = CheckedAnswer(input: input, outcome: outcome)
      // The one notebook call: each correction card goes into "My mistakes", as on the Write tab.
      seenNotes = MistakeLedger.shared.noteCheck(answer.presentation, sentence: input)
      ProofRecord.shared.noteCheck(answer)
      phase = .done(SpokenCheck(answer: answer, report: report, pace: pace, scenario: scenario, source: source))
    } catch {
      phase = .failed(CheckView.plainError(error, route: route))
    }
  }

  private func debugAutoplay() async {
    #if DEBUG
      let args = ProcessInfo.processInfo.arguments
      if let i = args.firstIndex(of: "-speakScenario"), i + 1 < args.count,
         let k = SpeakScenario.all.firstIndex(where: { $0.id == args[i + 1] }) {
        scenarioIndex = k
      }
      // `-speakFixture <file in Documents>`: a transcript with word timings, as the microphone would
      // hand it over (the Simulator can't run Apple's speech models). The check that follows is real.
      if let i = args.firstIndex(of: "-speakFixture"), i + 1 < args.count,
         let data = try? Data(contentsOf: URL.documentsDirectory.appending(path: args[i + 1])),
         let fixture = try? JSONDecoder().decode(SpeakFixture.self, from: data) {
        text = fixture.text
        heardText = fixture.text
        recordings = [fixture.words]
      }
      if let i = args.firstIndex(of: "-speakText"), i + 1 < args.count { text = args[i + 1] }
      if args.contains("-speakAutoCheck") {
        try? await Task.sleep(for: .seconds(1))
        await check()
      }
    #endif
  }
}

#if DEBUG
  /// A recorded transcript for screenshots: text and word timings from a speech model.
  struct SpeakFixture: Decodable {
    let text: String
    let words: [HeardWord]
  }
#endif

/// One finished speaking check: the code measures and the grammar check, for one role-play.
struct SpokenCheck: Equatable {
  let answer: CheckedAnswer
  let report: QuestionReport
  let pace: SpeakingPace?
  let scenario: SpeakScenario
  let source: SpeakView.Source

  var offRegister: [MeasuredQuestion] { report.offRegister(expected: scenario.register) }
}

/// The role-play card, in French as on the exam, with what to do in English.
struct ScenarioCard: View {
  let scenario: SpeakScenario
  var canChange = true
  let next: () -> Void

  var body: some View {
    NotebookPage(margin: false) {
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .firstTextBaseline) {
          Text("Role-play")
            .font(.caption.weight(.bold))
            .foregroundStyle(Theme.muted)
            .textCase(.uppercase)
          Spacer(minLength: 0)
          if canChange {
            Button(action: next) {
              Label("Another role-play", systemImage: "arrow.trianglehead.2.clockwise")
            }
            .buttonStyle(ChipButtonStyle(font: .footnote.weight(.bold)))
            .accessibilityIdentifier("anotherScenarioButton")
          }
        }
        Text(scenario.title)
          .displayFont(22, weight: 800, relativeTo: .title3)
          .foregroundStyle(Theme.ink)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityIdentifier("scenarioTitle")
        Text(scenario.card)
          .font(.callout)
          .foregroundStyle(Theme.ink)
          .fixedSize(horizontal: false, vertical: true)
          .environment(\.locale, Locale(identifier: "fr-CA"))
        Label("You're talking to \(scenario.partner)", systemImage: "person.fill.questionmark")
          .labelStyle(TightLabelStyle())
          .font(.footnote.weight(.semibold))
          .foregroundStyle(Theme.muted)
      }
    }
  }
}

/// Where the text came from: the in-app microphone or the keyboard.
struct SourceBadge: View {
  let source: SpeakView.Source

  var body: some View {
    Label {
      Text(text).fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: icon)
    }
    .labelStyle(TightLabelStyle())
    .font(.footnote.weight(.semibold))
    .foregroundStyle(Theme.muted)
    .accessibilityIdentifier("transcriptSource")
  }

  private var text: String {
    switch source {
    case .none: ""
    case .microphone(edited: false): "Heard on this iPhone by Apple's speech model, \(SpeakingConfig.localeName)"
    case .microphone(edited: true): "Heard on this iPhone by Apple's speech model, then edited"
    case .keyboard: "Typed, or dictated with the keyboard's microphone key"
    }
  }

  private var icon: String {
    switch source {
    case .microphone: "iphone"
    default: "keyboard"
    }
  }
}

/// The record button, the level meter and the time.
struct MicButtonRow: View {
  let recorder: MicRecorder
  let error: String?
  let toggle: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var listening: Bool { recorder.state == .listening }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 14) {
        Button(action: toggle) {
          ZStack {
            if listening, !reduceMotion {
              Circle()
                .stroke(Theme.pen.opacity(0.35), lineWidth: 6)
                .scaleEffect(1 + CGFloat(recorder.level) * 0.35)
                .animation(.easeOut(duration: 0.1), value: recorder.level)
            }
            Circle().fill(Theme.action)
            if recorder.state == .starting || recorder.state == .finishing {
              ProgressView().tint(Theme.onAction)
            } else {
              Image(systemName: listening ? "stop.fill" : "mic.fill")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Theme.onAction)
            }
          }
          .frame(width: 68, height: 68)
          .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(recorder.state == .starting || recorder.state == .finishing)
        .accessibilityLabel(listening ? "Stop recording" : "Record your questions")
        .accessibilityIdentifier("micButton")

        VStack(alignment: .leading, spacing: 2) {
          Text(listening ? "Listening on this iPhone" : "Tap and ask your questions")
            .font(.headline)
            .foregroundStyle(Theme.ink)
          if listening, let started = recorder.startedAt {
            Text(timerInterval: started ... started.addingTimeInterval(3600), countsDown: false)
              .font(.subheadline.monospacedDigit())
              .foregroundStyle(Theme.muted)
          } else {
            Text("Nothing leaves the phone. Tap again to stop.")
              .font(.subheadline)
              .foregroundStyle(Theme.muted)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        Spacer(minLength: 0)
      }
      if let error {
        Text(error)
          .font(.subheadline)
          .foregroundStyle(Theme.ink)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityIdentifier("micError")
      }
    }
  }
}

/// The fallback when the in-app microphone can't run: the keyboard's own dictation.
struct KeyboardDictationHint: View {
  var body: some View {
    Label {
      Text("You can still dictate: tap the page below, then the microphone key on the keyboard. Say « point d'interrogation » to end a question.")
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: "keyboard")
    }
    .labelStyle(TightLabelStyle())
    .font(.subheadline)
    .foregroundStyle(Theme.ink)
    .accessibilityIdentifier("keyboardDictationHint")
  }
}

/// What code measured in the learner's questions. No model is involved in any of these numbers.
struct SpokenFeedback: View {
  let check: SpokenCheck

  /// One short question in each form, the same question each time.
  static func example(_ form: QuestionForm) -> String {
    switch form {
    case .estCeQue: "Est-ce que vous ouvrez ?"
    case .inversion: "Ouvrez-vous ?"
    case .intonation: "Vous ouvrez ?"
    }
  }

  private var r: QuestionReport { check.report }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(r.questions.count == 1 ? "1 question asked" : "\(r.questions.count) questions asked")
        .displayFont(34)
        .foregroundStyle(Theme.ink)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("questionCount")
      Label("Counted on this iPhone by code, not by the model", systemImage: "number")
        .labelStyle(TightLabelStyle())
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Theme.muted)

      NotebookPage(margin: false) {
        VStack(alignment: .leading, spacing: 16) {
          // One ruled row per question form, the count on the right like a teacher's tally, each with a
          // short example so the name of the form needs no grammar lesson.
          VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(QuestionForm.allCases.enumerated()), id: \.element) { n, form in
              HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                  Text(form.label)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                  Text(Self.example(form))
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .environment(\.locale, Locale(identifier: "fr-CA"))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text("\(r.count(form))")
                  .displayFont(26, weight: 850, relativeTo: .title2)
                  .foregroundStyle(Theme.ink)
              }
              .padding(.vertical, 9)
              .overlay(alignment: .top) { if n > 0 { Rectangle().fill(Theme.ruling).frame(height: 1) } }
              .accessibilityElement(children: .combine)
            }
          }
          .padding(.vertical, -6)
          .accessibilityIdentifier("formTally")

          Divider().overlay(Theme.ruling)
          registerLine

          if let pace = check.pace {
            Divider().overlay(Theme.ruling)
            MeasureLine(title: "Pace", value: "\(pace.wordsPerMinute) words a minute", detail: "\(pace.words) words in \(String(format: "%.0f", pace.seconds)) seconds of speaking")
              .accessibilityIdentifier("paceLine")
            MeasureLine(title: "Longest pause", value: String(format: "%.1f seconds", pace.longestPause), detail: pace.pauseAfter.map { "after « \(Self.bare($0)) »" })
              .accessibilityIdentifier("pauseLine")
          } else {
            Divider().overlay(Theme.ruling)
            Text("Pace and pauses need the in-app microphone: typed or keyboard-dictated text has no timings, so they aren't guessed.")
              .font(.footnote)
              .foregroundStyle(Theme.muted)
              .fixedSize(horizontal: false, vertical: true)
              .accessibilityIdentifier("noPaceNote")
          }
        }
      }

      NotebookPage(margin: false) {
        VStack(alignment: .leading, spacing: 12) {
          Text("Your questions")
            .id("questions")
            .font(.caption.weight(.bold))
            .foregroundStyle(Theme.muted)
            .textCase(.uppercase)
          ForEach(Array(r.questions.enumerated()), id: \.offset) { i, q in
            QuestionRow(number: i + 1, question: q, off: check.offRegister.contains(q))
          }
          if !r.statements.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
              Text("Not counted as questions")
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.muted)
                .textCase(.uppercase)
              ForEach(Array(r.statements.enumerated()), id: \.offset) { _, s in
                Text(s)
                  .font(.callout)
                  .foregroundStyle(Theme.muted)
                  .fixedSize(horizontal: false, vertical: true)
              }
              Text("A question needs est-ce que, an inversion or a question mark.")
                .font(.footnote)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 4)
            .accessibilityIdentifier("statements")
          }
        }
      }
    }
  }

  @ViewBuilder private var registerLine: some View {
    let expected = check.scenario.register
    let off = check.offRegister
    let matching = r.count(expected)
    let word = expected == .vous ? "vous" : "tu"
    if off.isEmpty {
      MeasureLine(
        title: "Tu or vous",
        value: matching == 0 ? "No tu or vous yet" : "\(word) in \(matching) of \(r.questions.count)",
        detail: "\(word.capitalized) is right with \(check.scenario.partner).",
        mark: matching == 0 ? nil : .tick
      )
      .accessibilityIdentifier("registerLine")
    } else {
      MeasureLine(
        title: "Tu or vous",
        value: off.count == 1 ? "1 question doesn't use \(word)" : "\(off.count) questions don't use \(word)",
        detail: "Use \(word) with \(check.scenario.partner).",
        mark: .cross
      )
      .accessibilityIdentifier("registerLine")
    }
  }

  static func bare(_ word: String) -> String {
    word.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
  }
}

/// One measured line: a label, the value in large type, and a small detail under it.
struct MeasureLine: View {
  enum Mark { case tick, cross }

  let title: String
  let value: String
  var detail: String? = nil
  var mark: Mark? = nil

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(title)
        .font(.caption.weight(.bold))
        .foregroundStyle(Theme.muted)
        .textCase(.uppercase)
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        if let mark {
          Image(systemName: mark == .tick ? "checkmark" : "xmark")
            .fontWeight(.bold)
            .foregroundStyle(mark == .tick ? Theme.ink : Theme.pen)
        }
        Text(value)
          .displayFont(20, weight: 800, relativeTo: .title3)
          .foregroundStyle(Theme.ink)
          .fixedSize(horizontal: false, vertical: true)
      }
      if let detail {
        Text(detail)
          .font(.footnote)
          .foregroundStyle(Theme.muted)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .accessibilityElement(children: .combine)
  }
}

/// One question as heard, with its form and register; a register that doesn't fit is struck in blue.
struct QuestionRow: View {
  let number: Int
  let question: MeasuredQuestion
  let off: Bool

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 10) {
      Text("\(number)")
        .displayFont(17, weight: 850, relativeTo: .body)
        .foregroundStyle(Theme.muted)
        .frame(width: 18, alignment: .trailing)
      VStack(alignment: .leading, spacing: 3) {
        Text(question.text)
          .font(.body.weight(.medium))
          .foregroundStyle(Theme.ink)
          .fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 6) {
          Text(question.form.label)
          if question.register == .tu || question.register == .vous || question.register == .mixed {
            Text(registerLabel)
              .strikethrough(off, color: Theme.pen)
          }
          if off {
            Image(systemName: "xmark")
              .fontWeight(.bold)
              .foregroundStyle(Theme.pen)
          }
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Theme.muted)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("questionRow")
  }

  private var registerLabel: String {
    switch question.register {
    case .tu: "tu"
    case .vous: "vous"
    case .mixed: "tu and vous"
    case .neither: ""
    }
  }
}

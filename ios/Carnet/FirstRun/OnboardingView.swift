import SwiftUI

/// Four short welcome screens, shown once: the exam and level, where this iPhone checks French, what
/// works with no signal and what is stored, then "Try it" or start writing. Skippable on every screen.
struct OnboardingView: View {
  var state = OnboardingState()
  var onFinish: (_ tryIt: Bool) -> Void

  enum Page: Int, CaseIterable {
    case goal, device, offline, ready
  }

  @State private var page: Page = .goal
  @State private var exam: Exam?
  @State private var level: TargetLevel?
  @State private var availability = SentenceChecker.onDeviceAvailability
  @State private var showStored = false
  @Environment(\.dynamicTypeSize) private var typeSize

  private var effectiveAvailability: String {
    #if DEBUG
      if let forced = UserDefaults.standard.string(forKey: "simulateAvailability") { return forced }
      if ProcessInfo.processInfo.arguments.contains("-simulateModelUnavailable") { return "unavailable (appleIntelligenceNotEnabled)" }
    #endif
    return availability
  }

  private var device: DeviceLine.Copy { DeviceLine.copy(for: effectiveAvailability) }
  private var goal: LearnerGoal? { exam.map { LearnerGoal(exam: $0, level: level) } }

  var body: some View {
    ScrollViewReader { scroller in
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          Color.clear.frame(height: 0).id("top")
          switch page {
          case .goal: goalPage
          case .device: devicePage
          case .offline: offlinePage
          case .ready: readyPage
          }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 24)
      }
      .onChange(of: page) { _, _ in scroller.scrollTo("top", anchor: .top) }
    }
    .safeAreaInset(edge: .top, spacing: 0) { topBar }
    .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
    .background(Theme.desk.ignoresSafeArea())
    .sheet(isPresented: $showStored) { StoredSheet() }
    .onAppear {
      if let saved = state.goal {
        exam = saved.exam
        level = saved.level
      }
      #if DEBUG
        let n = UserDefaults.standard.integer(forKey: "onboardingPage")
        if n >= 1, let p = Page(rawValue: n - 1) { page = p }
        if let e = UserDefaults.standard.string(forKey: "onboardingExam") { exam = Exam(rawValue: e) }
        if let l = UserDefaults.standard.string(forKey: "onboardingLevel") { level = TargetLevel(rawValue: l) }
      #endif
    }
  }

  // Bars

  private var topBar: some View {
    HStack(spacing: 10) {
      Text("Carnet")
        .font(Theme.display(22, relativeTo: .headline))
        .foregroundStyle(Theme.ink)
        .accessibilityAddTraits(.isHeader)
      Spacer()
      PageDots(count: Page.allCases.count, current: page.rawValue)
      Spacer()
      if page != .ready {
        Button("Skip") {
          state.skip()
          onFinish(false)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Theme.ink)
        .accessibilityIdentifier("onboardingSkip")
      } else {
        Color.clear.frame(width: 34, height: 1)
      }
    }
    .padding(.horizontal, 20)
    .padding(.top, 6)
    .padding(.bottom, 8)
    .background(Theme.desk)
  }

  private var bottomBar: some View {
    HStack(spacing: 12) {
      if let previous = Page(rawValue: page.rawValue - 1) {
        Button("Back") { page = previous }
          .buttonStyle(OutlinePillStyle())
          .frame(width: 110)
          .accessibilityIdentifier("onboardingBack")
      }
      Button {
        if let next = Page(rawValue: page.rawValue + 1) {
          page = next
        } else {
          state.finish(goal: goal)
          onFinish(false)
        }
      } label: {
        Text(page == .ready ? "Start writing" : "Next")
          .font(.headline)
          .frame(maxWidth: .infinity, minHeight: 52)
      }
      .buttonStyle(FilledPillStyle())
      .accessibilityIdentifier("onboardingNext")
    }
    .padding(.horizontal, 20)
    .padding(.top, 10)
    .padding(.bottom, 6)
    .background(Theme.desk)
  }

  // Pages

  private var goalPage: some View {
    VStack(alignment: .leading, spacing: 16) {
      PageTitle(title: "French practice for your exam", line: "Write, speak and listen. Carnet never shows you a gender or verb rule that a French dictionary contradicts.", mood: .writing)
      SectionCaption("Which exam are you preparing for?")
      VStack(spacing: 8) {
        ForEach(Exam.allCases) { e in
          ChoiceRow(title: e.name, detail: e.line, selected: exam == e) { exam = e }
            .accessibilityIdentifier("exam-\(e.rawValue)")
        }
      }
      SectionCaption("The level you're aiming for")
      VStack(spacing: 8) {
        ForEach(TargetLevel.allCases) { l in
          ChoiceRow(title: l.rawValue, detail: l.line, selected: level == l, compact: true) { level = l }
            .accessibilityIdentifier("level-\(l.rawValue)")
        }
      }
      Text("Kept on this iPhone to label your plan and pick your first speaking role-play. It's never sent to an AI model.")
        .font(.footnote)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private var devicePage: some View {
    VStack(alignment: .leading, spacing: 18) {
      SectionCaption("Where your French is checked")
      HStack(alignment: .bottom, spacing: 12) {
        Text(device.headline)
          .font(Theme.display(30))
          .foregroundStyle(Theme.ink)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityIdentifier("deviceHeadline")
        Spacer(minLength: 0)
        if !typeSize.isAccessibilitySize {
          Mascot(mood: device.onDevice ? .idle : .asleep)
            .frame(width: 84)
        }
      }
      Text(device.detail)
        .font(.body)
        .foregroundStyle(Theme.ink)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("deviceDetail")
      NotebookPage(margin: false) {
        VStack(alignment: .leading, spacing: 12) {
          InfoRow(systemImage: "book.closed", text: "Then a French dictionary in the app checks every gender, verb form and être or avoir the model states. A rule the dictionary contradicts is never shown as right.")
          InfoRow(systemImage: "cloud", text: "Big jobs go to Google's Gemini in the cloud through Firebase: writing this week's listening scenes, planning your week from a month of mistakes, and reviewing a correction you challenge.")
        }
      }
    }
  }

  private var offlinePage: some View {
    let lists = DeviceLine.offlineLists(onDevice: device.onDevice)
    return VStack(alignment: .leading, spacing: 16) {
      PageTitle(title: "What works with no signal", line: "On the subway or in airplane mode.", mood: nil)
      NotebookPage(margin: false) {
        VStack(alignment: .leading, spacing: 12) {
          SectionCaption("Works offline")
          ForEach(lists.offline, id: \.self) { InfoRow(systemImage: "airplane", text: $0) }
        }
      }
      .accessibilityIdentifier("offlineList")
      NotebookPage(margin: false) {
        VStack(alignment: .leading, spacing: 12) {
          SectionCaption("Needs a signal")
          ForEach(lists.online, id: \.self) { InfoRow(systemImage: "antenna.radiowaves.left.and.right", text: $0) }
        }
      }
      .accessibilityIdentifier("onlineList")
      NotebookPage(margin: false) {
        VStack(alignment: .leading, spacing: 12) {
          SectionCaption("What's stored")
          ForEach(StoredCopy.summary, id: \.self) { InfoRow(systemImage: "lock", text: $0) }
          Button("Read the full list") { showStored = true }
            .buttonStyle(OutlinePillStyle())
            .accessibilityIdentifier("storedFullList")
        }
      }
    }
  }

  private var readyPage: some View {
    VStack(alignment: .leading, spacing: 18) {
      PageTitle(title: "Ready when you are", line: goal?.headerLine.map { "\($0). You can change it from the Write tab." } ?? "You can pick your exam later from the Write tab.", mood: .idle)
      TryItCard {
        state.finish(goal: goal)
        onFinish(true)
      }
    }
  }
}

/// A heavy title, one plain line and, when given, the mascot beside them.
private struct PageTitle: View {
  let title: String
  let line: String
  let mood: Mascot.Mood?
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    HStack(alignment: .bottom, spacing: 12) {
      VStack(alignment: .leading, spacing: 8) {
        Text(title)
          .font(Theme.display(32))
          .foregroundStyle(Theme.ink)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.isHeader)
        Text(line)
          .font(.subheadline)
          .foregroundStyle(Theme.muted)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
      // At the accessibility text sizes the title gets the full width; the mascot is decoration.
      if let mood, !typeSize.isAccessibilitySize {
        Mascot(mood: mood).frame(width: 84)
      }
    }
    .padding(.top, 8)
  }
}

private struct SectionCaption: View {
  let text: String
  init(_ text: String) { self.text = text }

  var body: some View {
    Text(text)
      .font(.caption.weight(.bold))
      .foregroundStyle(Theme.muted)
      .textCase(.uppercase)
  }
}

/// A choice on a page: a ring that fills with an ink tick when picked.
private struct ChoiceRow: View {
  let title: String
  let detail: String
  let selected: Bool
  var compact = false
  let pick: () -> Void

  var body: some View {
    Button(action: pick) {
      HStack(alignment: compact ? .center : .top, spacing: 12) {
        ZStack {
          Circle().strokeBorder(Theme.ink.opacity(selected ? 1 : 0.45), lineWidth: selected ? 2 : 1)
          if selected {
            Image(systemName: "checkmark")
              .font(.system(size: 11, weight: .heavy))
              .foregroundStyle(Theme.ink)
          }
        }
        .frame(width: 22, height: 22)
        .padding(.top, compact ? 0 : 2)
        if compact {
          HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title)
              .font(Theme.display(19, weight: 800, relativeTo: .headline))
              .foregroundStyle(Theme.ink)
              .frame(width: 30, alignment: .leading)
            Text(detail)
              .font(.subheadline)
              .foregroundStyle(Theme.muted)
              .fixedSize(horizontal: false, vertical: true)
          }
        } else {
          VStack(alignment: .leading, spacing: 3) {
            Text(title)
              .font(Theme.display(19, weight: 800, relativeTo: .headline))
              .foregroundStyle(Theme.ink)
            Text(detail)
              .font(.footnote)
              .foregroundStyle(Theme.muted)
              .fixedSize(horizontal: false, vertical: true)
              .multilineTextAlignment(.leading)
          }
        }
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 14)
      .padding(.vertical, compact ? 10 : 12)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(Theme.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

private struct InfoRow: View {
  let systemImage: String
  let text: String

  var body: some View {
    Label {
      Text(text).fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: systemImage)
        .foregroundStyle(Theme.ink)
        .frame(width: 22)
    }
    .labelStyle(TightLabelStyle())
    .font(.subheadline)
    .foregroundStyle(Theme.ink)
  }
}

private struct PageDots: View {
  let count: Int
  let current: Int

  var body: some View {
    HStack(spacing: 6) {
      ForEach(0 ..< count, id: \.self) { i in
        Capsule()
          .fill(i == current ? Theme.ink : Theme.ink.opacity(0.2))
          .frame(width: i == current ? 18 : 7, height: 7)
      }
    }
    .accessibilityElement()
    .accessibilityLabel("Screen \(current + 1) of \(count)")
  }
}

/// What Carnet stores, in the README's "What's stored" wording.
enum StoredCopy {
  static let summary = [
    "An anonymous account id. No name, email or phone number.",
    "Each mistake: your words, the fix and the rule, in Firebase (Toronto region) and on this iPhone.",
    "Only \"Plan my week\" sends a summary of your notebook to Gemini.",
  ]

  static let full = [
    "An anonymous account id that Firebase makes for this install. No name, email, phone number or sign-in with another service.",
    "For each mistake: the words you wrote and the fix, the rule and the word it is about, the dictionary fact shown on the card, your sentence (or the heard line), how many times it came up, and when (the last 30 times).",
    "For each challenge: the sentence, the fix you challenged, its reasons, and the review's result and model name.",
    "For each weekly plan: the plan as it was shown, which model wrote it, and how many mistakes it read.",
    "Nothing else. The data stays in the Firebase project's Cloud Firestore database (Toronto region) and in the app's cache on the phone. Deleting the app loses the anonymous account, and with it the way back to that notebook.",
    "Anonymous accounts are deleted 30 days after they were created. After that nobody can read that account's mistake log, and the app starts a new, empty notebook under a new account.",
    "What goes to a model: only when you tap \"Plan my week\", a summary of the last 30 days of the notebook, built in code, goes to Gemini through Firebase AI Logic. Nothing else from the notebook is ever sent.",
    "Your exam and level stay in this iPhone's settings and never go to a model.",
  ]
}

struct StoredSheet: View {
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          ForEach(StoredCopy.full, id: \.self) { line in
            InfoRow(systemImage: "lock", text: line)
          }
        }
        .padding(20)
      }
      .background(Theme.desk.ignoresSafeArea())
      .navigationTitle("What's stored")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
      }
    }
    .tint(Theme.ink)
  }
}

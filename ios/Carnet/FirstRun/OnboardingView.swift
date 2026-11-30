import SwiftUI

/// Four short welcome screens, shown once: what Carnet does, the exam and level, what works with no
/// signal, then "Try it" or start writing. Each screen is a heavy title, one line and one picture; the
/// details (where checking runs, what's stored, the exams) sit behind a small button. Skippable throughout.
struct OnboardingView: View {
  var state = OnboardingState()
  var onFinish: (_ tryIt: Bool) -> Void

  enum Page: Int, CaseIterable {
    case welcome, goal, offline, ready
  }

  @State private var page: Page = .welcome
  @State private var exam: Exam?
  @State private var level: TargetLevel?
  @State private var availability = SentenceChecker.onDeviceAvailability
  @State private var details: DetailsSheet.Section?
  @Environment(\.dynamicTypeSize) private var typeSize

  private var effectiveAvailability: String {
    #if DEBUG
      if let forced = UserDefaults.standard.string(forKey: "simulateAvailability") { return forced }
      if ProcessInfo.processInfo.arguments.contains("-simulateModelUnavailable") { return "unavailable (appleIntelligenceNotEnabled)" }
    #endif
    return availability
  }

  private var device: DeviceLine.Copy { DeviceLine.copy(for: effectiveAvailability) }
  private var goal: LearnerGoal? { LearnerGoal.picked(exam: exam, level: level) }

  var body: some View {
    GeometryReader { viewport in
      ScrollViewReader { scroller in
        ScrollView {
          // At least as tall as the screen, so each page's picture sits in the middle of the space
          // under the title instead of leaving the bottom half empty.
          VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 0).id("top")
            switch page {
            case .welcome: welcomePage
            case .goal: goalPage
            case .offline: offlinePage
            case .ready: readyPage
            }
          }
          .padding(.horizontal, 20)
          .padding(.bottom, 24)
          .frame(minHeight: viewport.size.height, alignment: .top)
        }
        .onChange(of: page) { _, _ in scroller.scrollTo("top", anchor: .top) }
      }
    }
    .safeAreaInset(edge: .top, spacing: 0) { topBar }
    .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
    .background(Theme.desk.ignoresSafeArea())
    .sheet(item: $details) { DetailsSheet(start: $0, device: device) }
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
        // `-onboardingDetails checking|offline|stored|exams` opens the details sheet at that section.
        if let s = UserDefaults.standard.string(forKey: "onboardingDetails") { details = DetailsSheet.Section(rawValue: s) }
      #endif
    }
  }

  // Bars

  private var topBar: some View {
    HStack(spacing: 10) {
      Text("Carnet")
        .displayFont(22, relativeTo: .headline)
        .foregroundStyle(Theme.onFill)
        .lineLimit(1)
        .fixedSize()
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
        .foregroundStyle(Theme.onFill)
        .frame(minHeight: 36)
        .accessibilityIdentifier("onboardingSkip")
      } else {
        Color.clear.frame(width: 34, height: 1)
      }
    }
    // The blue band, as on the tabs' header.
    .padding(.leading, 16)
    .padding(.trailing, 14)
    .padding(.vertical, 6)
    .background(Theme.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    .padding(.horizontal, 16)
    .padding(.top, 6)
    .padding(.bottom, 8)
    .background(Theme.desk)
    // Pinned like the tabs' header: it stops growing at the first accessibility size.
    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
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

  private var welcomePage: some View {
    VStack(alignment: .leading, spacing: 0) {
      PageTitle(title: OnboardingCopy.welcomeTitle, line: OnboardingCopy.welcomeLine)
      Spacer(minLength: 28)
      RedPenSnippet()
      // One spacer above and one below, so the example sits in the middle of the free space.
      Spacer(minLength: 28)
    }
  }

  private var goalPage: some View {
    VStack(alignment: .leading, spacing: 20) {
      PageTitle(title: OnboardingCopy.goalTitle, line: OnboardingCopy.goalLine)
      VStack(spacing: 8) {
        ForEach(Exam.allCases) { e in
          ExamRow(title: e.name, selected: exam == e) { exam = e }
            .accessibilityIdentifier("exam-\(e.rawValue)")
        }
      }
      VStack(alignment: .leading, spacing: 10) {
        SectionCaption("Level you're aiming for")
        LevelPicker(level: $level)
        Text(level.map { "\($0.rawValue): \($0.line)" } ?? "Pick one, or leave it for later.")
          .font(.subheadline)
          .foregroundStyle(Theme.muted)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityIdentifier("levelLine")
      }
      MoreButton(title: "About these exams") { details = .exams }
    }
  }

  private var offlinePage: some View {
    VStack(alignment: .leading, spacing: 0) {
      PageTitle(title: device.headline, line: device.line)
        .accessibilityIdentifier("deviceHeadline")
      Spacer(minLength: 24)
      VStack(alignment: .leading, spacing: 14) {
        SignalCard(labels: DeviceLine.signalLabels(onDevice: device.onDevice))
        HStack(spacing: 10) {
          MoreButton(title: "How it works") { details = .checking }
          MoreButton(title: "What's stored") { details = .stored }
            .accessibilityIdentifier("storedFullList")
        }
      }
      Spacer(minLength: 24)
      Spacer(minLength: 0)
    }
  }

  private var readyPage: some View {
    VStack(alignment: .leading, spacing: 0) {
      PageTitle(title: OnboardingCopy.readyTitle, line: OnboardingCopy.readyLine(goal))
      Spacer(minLength: 28)
      Mascot(mood: .writing)
        .frame(width: typeSize.isAccessibilitySize ? 96 : 210)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
      Spacer(minLength: 28)
      Button {
        state.finish(goal: goal)
        onFinish(true)
      } label: {
        Label(OnboardingCopy.tryIt, systemImage: "play.fill")
          .font(.headline)
          .multilineTextAlignment(.center)
          .padding(.vertical, 8)
      }
      .buttonStyle(OutlinePillStyle())
      .accessibilityIdentifier("tryItStart")
      .padding(.bottom, 8)
    }
  }
}

/// The welcome screens' words, in one place so tests can hold them to the house rules.
enum OnboardingCopy {
  static let welcomeTitle = "French practice for your exam"
  static let welcomeLine = "A French dictionary checks each gender and verb rule before you see it."
  static let goalTitle = "Which exam are you taking?"
  static let goalLine = "Your pick stays on this iPhone. Never sent to an AI."
  static let readyTitle = "Ready when you are"
  static let tryIt = "New to French? Try it in 60 seconds"
  /// Under the Try-it title on the Write tab's card.
  static let tryItLine = "Five quick steps, with English for every French line."

  /// The Write tab's link back to the welcome screens.
  static func replayTitle(_ goal: LearnerGoal?) -> String {
    goal?.headerLine.map { "\($0). Change it" } ?? "Pick your exam and see the intro"
  }

  static func readyLine(_ goal: LearnerGoal?) -> String {
    goal?.headerLine.map { "\($0)." } ?? "Pick an exam any time on the Write tab."
  }

  /// Every title and line on the four screens (both device cases), for the word-count and house-rule tests.
  static var all: [String] {
    var texts = [welcomeTitle, welcomeLine, goalTitle, goalLine, readyTitle, tryIt, readyLine(nil)]
    for availability in ["available", "unavailable (appleIntelligenceNotEnabled)", "unavailable (deviceNotEligible)", "unavailable (modelNotReady)", "unavailable (x)"] {
      let copy = DeviceLine.copy(for: availability)
      texts += [copy.headline, copy.line]
    }
    return texts
  }
}

/// A heavy title and one plain line.
private struct PageTitle: View {
  let title: String
  let line: String

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title)
        .displayFont(34)
        .foregroundStyle(Theme.ink)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
      Text(line)
        .font(.body)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.top, 12)
  }
}

/// The welcome picture: one sentence marked in blue ink, its rule and the dictionary's tick, with the
/// mascot peeking over the page. The same marks a real check makes.
private struct RedPenSnippet: View {
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    NotebookPage {
      VStack(alignment: .leading, spacing: 14) {
        Text("Je prends \(Text("la").strikethrough(true, color: Theme.pen)) \(Text("le").foregroundStyle(Theme.pen)) bus.")
          .displayFont(27, weight: 750, relativeTo: .title2)
          .foregroundStyle(Theme.ink)
          .environment(\.locale, Locale(identifier: "fr-CA"))
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)
          .baselineRuling(27, weight: 750, relativeTo: .title2)
        Text("I take the bus.")
          .font(.subheadline)
          .foregroundStyle(Theme.muted)
        Rectangle().fill(Theme.ruling).frame(height: 1)
        VStack(alignment: .leading, spacing: 4) {
          Text("bus is masculine")
            .displayFont(20, weight: 800, relativeTo: .headline)
            .foregroundStyle(Theme.ink)
          Label { Text("Matches the French dictionary") } icon: { LimeTick() }
            .labelStyle(TightLabelStyle())
            .font(.footnote)
            .foregroundStyle(Theme.muted)
        }
      }
    }
    // A metro ticket on the desk beside the example, for "Je prends le bus."
    .overlay(alignment: .topLeading) {
      if !typeSize.isAccessibilitySize {
        Prop(kind: .ticket)
          .frame(width: 96)
          .offset(x: 6, y: -54)
      }
    }
    .overlay(alignment: .topTrailing) {
      if !typeSize.isAccessibilitySize {
        Mascot(mood: .spotted)
          .frame(width: 124)
          .offset(x: -4, y: -116)
          .accessibilityHidden(true)
      }
    }
    .padding(.top, typeSize.isAccessibilitySize ? 0 : 104)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Example: Je prends la bus, corrected to le bus. bus is masculine. Matches the French dictionary.")
  }
}

/// What works with no signal and what needs one: two short columns.
private struct SignalCard: View {
  let labels: (offline: [String], online: [String])
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    NotebookPage(margin: false) {
      let layout = typeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
        : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
      layout {
        column(title: "No signal", systemImage: "airplane", items: labels.offline)
          .accessibilityIdentifier("offlineList")
        column(title: "Needs a signal", systemImage: "antenna.radiowaves.left.and.right", items: labels.online)
          .accessibilityIdentifier("onlineList")
      }
    }
  }

  private func column(title: String, systemImage: String, items: [String]) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(title, systemImage: systemImage)
        .labelStyle(TightLabelStyle())
        .font(.subheadline.weight(.bold))
        .foregroundStyle(Theme.ink)
      ForEach(items, id: \.self) { item in
        Text(item)
          .font(.subheadline)
          .foregroundStyle(Theme.ink)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}

private struct SectionCaption: View {
  let text: String
  init(_ text: String) { self.text = text }

  var body: some View {
    Text(text)
      .font(.caption.weight(.bold))
      .foregroundStyle(Theme.pen)
      .textCase(.uppercase)
  }
}

/// An exam on the list: a ring that fills with an ink tick when picked.
private struct ExamRow: View {
  let title: String
  let selected: Bool
  let pick: () -> Void

  var body: some View {
    Button(action: pick) {
      HStack(spacing: 12) {
        ZStack {
          Circle().strokeBorder(Theme.ink.opacity(selected ? 1 : 0.45), lineWidth: selected ? 2 : 1)
          if selected {
            Image(systemName: "checkmark")
              .font(.system(size: 11, weight: .heavy))
              .foregroundStyle(Theme.ink)
          }
        }
        .frame(width: 22, height: 22)
        Text(title)
          .displayFont(19, weight: 800, relativeTo: .headline)
          .foregroundStyle(Theme.ink)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 14)
      .padding(.vertical, 6)
      .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
      .background(Theme.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

/// A2 to C1 in one row, one tap each. The picked level is filled with ink.
private struct LevelPicker: View {
  @Binding var level: TargetLevel?
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 2 : 4)
    LazyVGrid(columns: columns, spacing: 8) {
      ForEach(TargetLevel.allCases) { l in
        let selected = level == l
        Button { level = l } label: {
          Text(l.rawValue)
            .displayFont(20, weight: 850, relativeTo: .headline)
            .foregroundStyle(selected ? Theme.page : Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(selected ? Theme.ink : Theme.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(l.rawValue), \(l.line)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("level-\(l.rawValue)")
      }
    }
  }
}

/// The small outlined button that opens the details sheet.
private struct MoreButton: View {
  let title: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label(title, systemImage: "info.circle")
        .labelStyle(TightLabelStyle())
    }
    .buttonStyle(ChipButtonStyle())
  }
}

private struct PageDots: View {
  let count: Int
  let current: Int

  var body: some View {
    HStack(spacing: 6) {
      ForEach(0 ..< count, id: \.self) { i in
        Capsule()
          .fill(i == current ? Theme.onFill : Theme.onFill.opacity(0.55))
          .frame(width: i == current ? 18 : 7, height: 7)
      }
    }
    .accessibilityElement()
    .accessibilityLabel("Screen \(current + 1) of \(count)")
  }
}

/// What Carnet stores, in the README's "What's stored" wording.
enum StoredCopy {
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

/// The details behind the welcome screens' small buttons: where checking runs, what works with no
/// signal, what's stored and what the exams are. Opens at the section that was asked for.
struct DetailsSheet: View {
  enum Section: String, Identifiable, CaseIterable {
    case checking, offline, stored, exams
    var id: String { rawValue }

    var title: String {
      switch self {
      case .checking: "Where your French is checked"
      case .offline: "What works with no signal"
      case .stored: "What's stored"
      case .exams: "The exams"
      }
    }
  }

  let start: Section
  let device: DeviceLine.Copy
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      ScrollViewReader { scroller in
        ScrollView {
          VStack(alignment: .leading, spacing: 28) {
            ForEach(Section.allCases) { section in
              VStack(alignment: .leading, spacing: 12) {
                Text(section.title)
                  .displayFont(22, weight: 850, relativeTo: .title3)
                  .foregroundStyle(Theme.ink)
                  .accessibilityAddTraits(.isHeader)
                content(section)
              }
              .id(section)
            }
          }
          .padding(20)
        }
        .onAppear { scroller.scrollTo(start, anchor: .top) }
      }
      .background(Theme.desk.ignoresSafeArea())
      .navigationTitle("How Carnet works")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
      }
    }
    .tint(Theme.pen)
  }

  @ViewBuilder private func content(_ section: Section) -> some View {
    switch section {
    case .checking:
      InfoRow(systemImage: device.onDevice ? "iphone" : "cloud", text: device.detail)
      InfoRow(systemImage: "book.closed", text: DeviceLine.dictionaryDetail)
      InfoRow(systemImage: "cloud", text: DeviceLine.cloudJobsDetail)
    case .offline:
      let lists = DeviceLine.offlineLists(onDevice: device.onDevice)
      SectionCaption("No signal needed")
      ForEach(lists.offline, id: \.self) { InfoRow(systemImage: "airplane", text: $0) }
      SectionCaption("Needs a signal")
        .padding(.top, 4)
      ForEach(lists.online, id: \.self) { InfoRow(systemImage: "antenna.radiowaves.left.and.right", text: $0) }
    case .stored:
      ForEach(StoredCopy.full, id: \.self) { InfoRow(systemImage: "lock", text: $0) }
    case .exams:
      ForEach(Exam.allCases) { e in
        VStack(alignment: .leading, spacing: 2) {
          Text(e.name).font(.subheadline.weight(.bold)).foregroundStyle(Theme.ink)
          Text(e.line).font(.subheadline).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        }
      }
    }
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

import SwiftUI

/// "My mistakes": the notebook, grouped by rule, with how often each one came up. Read in code from
/// Cloud Firestore's local cache, so it opens with no signal.
struct MistakesView: View {
  @State private var ledger = MistakeLedger.shared
  @State private var queue = ChallengeQueue.shared
  #if DEBUG
    @State private var openPlan = false
  #endif

  var body: some View {
    ScrollViewReader { scroller in
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        // What the dictionary caught on this iPhone, and the measured test results.
        RecordLink()
        // A challenge that couldn't finish comes first, so it is never missed.
        if !queue.unfinished.isEmpty {
          unfinishedSection
        }
        if ledger.mistakes.isEmpty {
          empty
        } else {
          summary
          planLink
          ForEach(ledger.groups, id: \.rule) { group in
            section(group.rule, total: group.total, entries: group.entries)
          }
        }
        if !ledger.overturned.isEmpty {
          overturnedSection
        }
        SyncFooter(place: ledger.place, pending: ledger.pendingSync, account: ledger.account)
          .padding(.top, 4)
          .id("footer")
      }
      .padding(.horizontal, 16)
      .padding(.top, 8)
    }
    #if DEBUG
      .task {
        // `-mistakesScrollTo footer`, for a screenshot of the end of the list.
        guard let target = UserDefaults.standard.string(forKey: "mistakesScrollTo") else { return }
        try? await Task.sleep(for: .seconds(1.5))
        scroller.scrollTo(target, anchor: .bottom)
      }
    #endif
    }
    .contentMargins(.bottom, Theme.tabBarClearance, for: .scrollContent)
    .background(Theme.desk.ignoresSafeArea())
    .navigationTitle("My mistakes")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.visible, for: .navigationBar)
    .accessibilityIdentifier("mistakesView")
    #if DEBUG
      // `-openPlan YES` opens the plan, for screenshots. The real path is the "Plan my week" link above.
      .navigationDestination(isPresented: $openPlan) { WeeklyPlanView() }
      .task {
        if UserDefaults.standard.bool(forKey: "openPlan") {
          try? await Task.sleep(for: .seconds(1))
          openPlan = true
        }
      }
    #endif
  }

  /// The weekly plan: Gemini in the cloud reads a summary of this notebook and picks what to practise.
  private var planLink: some View {
    VStack(alignment: .leading, spacing: 8) {
      NavigationLink {
        WeeklyPlanView()
      } label: {
        Label(ledger.latestPlan?.weekId == PlanSummary.weekId(Date()) ? PlanCopy.openButton : PlanCopy.button, systemImage: "calendar")
          .font(.headline)
          .frame(maxWidth: .infinity, minHeight: 52)
      }
      .buttonStyle(FilledPillStyle())
      .accessibilityIdentifier("planMyWeekButton")
      Text("Gemini in the cloud reads a summary of these and picks 3 to 5 things to practise this week.")
        .font(.footnote)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private var total: Int { ledger.mistakes.reduce(0) { $0 + $1.count } }

  private var summary: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(total == 1 ? "1 mistake noted" : "\(total) mistakes noted")
        .font(Theme.display(32))
        .foregroundStyle(Theme.ink)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
      Text("Grouped by rule, most frequent first. The same word and rule share one line, so the number says how often it came back.")
        .font(.subheadline)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(.top, 6)
  }

  private var empty: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Nothing noted yet")
        .font(Theme.display(32))
        .foregroundStyle(Theme.ink)
        .accessibilityAddTraits(.isHeader)
      Text("Each fix from a check, each listening question you miss and each line you ask about is noted here, with how often it comes back.")
        .font(.subheadline)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
      MascotScene(kind: .waiting)
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
    }
    .padding(.top, 6)
    .accessibilityIdentifier("mistakesEmpty")
  }

  private func section(_ rule: RuleKind, total: Int, entries: [LedgerEntry]) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline) {
        Text(rule.title)
          .font(Theme.display(20, weight: 800, relativeTo: .title3))
          .foregroundStyle(Theme.ink)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: 8)
        Text(Self.times(total))
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(Theme.muted)
      }
      .padding(.top, 6)
      NotebookPage(margin: false) {
        VStack(alignment: .leading, spacing: 0) {
          ForEach(Array(entries.enumerated()), id: \.element.id) { n, entry in
            MistakeRow(entry: entry)
              .padding(.vertical, 12)
              .overlay(alignment: .top) { if n > 0 { Rectangle().fill(Theme.ruling).frame(height: 1) } }
          }
        }
        .padding(.vertical, -6)
      }
    }
    .accessibilityIdentifier("mistakeGroup")
  }

  /// Challenges whose review failed after their card was gone (both cloud models busy, or refused).
  private var unfinishedSection: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(ReviewCopy.unfinishedTitle)
        .font(Theme.display(20, weight: 800, relativeTo: .title3))
        .foregroundStyle(Theme.ink)
        .accessibilityAddTraits(.isHeader)
        .padding(.top, 6)
      NotebookPage(margin: false) {
        VStack(alignment: .leading, spacing: 0) {
          ForEach(Array(queue.unfinished.enumerated()), id: \.element.id) { n, challenge in
            UnfinishedRow(challenge: challenge) { queue.retry(id: challenge.id) }
              .padding(.vertical, 12)
              .overlay(alignment: .top) { if n > 0 { Rectangle().fill(Theme.ruling).frame(height: 1) } }
          }
        }
        .padding(.vertical, -6)
      }
    }
    .accessibilityIdentifier("unfinishedReviews")
  }

  private var overturnedSection: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("You were right")
        .font(Theme.display(20, weight: 800, relativeTo: .title3))
        .foregroundStyle(Theme.ink)
        .padding(.top, 6)
      Text("A challenge review put your own words back, so these don't count.")
        .font(.footnote)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
      NotebookPage(margin: false) {
        VStack(alignment: .leading, spacing: 8) {
          ForEach(ledger.overturned) { entry in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
              Text(entry.wrong)
                .font(Theme.display(17, weight: 800, relativeTo: .body))
                .foregroundStyle(Theme.ink)
              Text(entry.right)
                .font(Theme.display(17, weight: 600, relativeTo: .body))
                .foregroundStyle(Theme.muted)
                .strikethrough(true, color: Theme.ink)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(entry.wrong) was right; the correction to \(entry.right) was withdrawn")
          }
        }
      }
    }
  }

  static func times(_ n: Int) -> String {
    n == 1 ? "once" : n == 2 ? "twice" : "\(n) times"
  }
}

/// A challenged correction whose review couldn't finish, with a way to send it again.
struct UnfinishedRow: View {
  let challenge: StoredChallenge
  let retry: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        if !challenge.call.wrong.isEmpty {
          Text(challenge.call.wrong)
            .font(Theme.display(18, weight: 600, relativeTo: .body))
            .foregroundStyle(Theme.muted)
            .strikethrough(true, color: Theme.pen)
        }
        Text(challenge.call.right.isEmpty ? "remove" : challenge.call.right)
          .font(Theme.display(18, weight: 850, relativeTo: .body))
          .foregroundStyle(Theme.pen)
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(challenge.call.wrong.isEmpty ? "Add \(challenge.call.right)" : "\(challenge.call.wrong), corrected to \(challenge.call.right)")
      Label {
        Text(ReviewCopy.unfinished).fixedSize(horizontal: false, vertical: true)
      } icon: {
        Image(systemName: "exclamationmark.triangle").fontWeight(.bold)
      }
      .labelStyle(TightLabelStyle())
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(Theme.ink)
      Text("\u{201C}\(challenge.call.sentence)\u{201D}")
        .font(.footnote)
        .foregroundStyle(Theme.muted)
        .lineLimit(2)
      Button(ReviewCopy.retry, action: retry)
        .buttonStyle(OutlinePillStyle())
        .accessibilityIdentifier("unfinishedRetry")
        .padding(.top, 2)
    }
    .accessibilityIdentifier("unfinishedReview")
  }
}

/// One notebook line: the change in red pen, the dictionary fact, where it came from, and how often.
struct MistakeRow: View {
  let entry: LedgerEntry

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      VStack(alignment: .leading, spacing: 5) {
        change
        if !entry.fact.isEmpty {
          Label {
            Text(entry.fact).fixedSize(horizontal: false, vertical: true)
          } icon: {
            Image(systemName: "checkmark").fontWeight(.bold)
          }
          .labelStyle(TightLabelStyle())
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(Theme.ink)
        }
        if showsSentence {
          Text("\u{201C}\(entry.sentence)\u{201D}")
            .font(.footnote)
            .foregroundStyle(Theme.muted)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
        }
        Text(origin)
          .font(.caption)
          .foregroundStyle(Theme.muted)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      VStack(spacing: 0) {
        Text("\(entry.count)")
          .font(Theme.display(26, relativeTo: .title2))
          .foregroundStyle(Theme.ink)
        Text(entry.count == 1 ? "time" : "times")
          .font(.caption2.weight(.semibold))
          .foregroundStyle(Theme.muted)
      }
      .frame(minWidth: 40)
      .accessibilityElement(children: .combine)
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("mistakeRow")
  }

  /// An explained line has no change: the line itself is the entry.
  @ViewBuilder private var change: some View {
    if entry.wrong.isEmpty, entry.right.isEmpty {
      Text(entry.sentence)
        .font(Theme.display(17, weight: 700, relativeTo: .body))
        .foregroundStyle(Theme.ink)
        .fixedSize(horizontal: false, vertical: true)
    } else {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        if !entry.wrong.isEmpty {
          Text(entry.wrong)
            .font(Theme.display(18, weight: 600, relativeTo: .body))
            .foregroundStyle(Theme.muted)
            .strikethrough(true, color: Theme.pen)
        }
        Text(entry.right.isEmpty ? "remove" : entry.right)
          .font(Theme.display(18, weight: 850, relativeTo: .body))
          .foregroundStyle(Theme.pen)
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(entry.wrong.isEmpty ? "Add \(entry.right)" : "\(entry.wrong), corrected to \(entry.right)")
    }
  }

  private var showsSentence: Bool {
    !(entry.wrong.isEmpty && entry.right.isEmpty) && !entry.sentence.isEmpty
  }

  private var origin: String {
    let when = Self.when(entry.lastSeenAt)
    switch entry.source {
    case .write: return "In your writing, last seen \(when)"
    case .listen: return entry.wrong.isEmpty ? "Asked about in Listen, last seen \(when)" : "Missed in Listen, last seen \(when)"
    case .challenge: return "Changed by a review, last seen \(when)"
    }
  }

  /// "today", "yesterday", or "on Nov 18".
  static func when(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
    if calendar.isDate(date, inSameDayAs: now) { return "today" }
    if let y = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: y) { return "yesterday" }
    return "on " + date.formatted(.dateTime.month(.abbreviated).day().locale(Locale(identifier: "en_US")))
  }
}

/// Where the notebook is kept, in plain words, and what of it goes to a model (only the weekly plan's summary).
struct SyncFooter: View {
  let place: LedgerPlace
  let pending: Bool
  let account: MistakeLedger.Account

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Label {
        Text(status).fixedSize(horizontal: false, vertical: true)
      } icon: {
        Image(systemName: icon)
      }
      .labelStyle(TightLabelStyle())
      .font(.footnote.weight(.semibold))
      .foregroundStyle(Theme.ink)
      .accessibilityIdentifier("syncStatus")
      Text("It holds no name or email. The everyday check never reads it. Only when you ask for a weekly plan does a short summary go to Gemini in the cloud.")
        .font(.footnote)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private var status: String { Self.statusText(place: place, pending: pending, account: account) }

  /// The footer's first line. Plain states only: a refused account is fixed quietly, never shown.
  static func statusText(place: LedgerPlace, pending: Bool, account: MistakeLedger.Account) -> String {
    switch place {
    case .firestore:
      return pending
        ? "Saved on this iPhone. It goes to Cloud Firestore when you're back online."
        : "Saved in Cloud Firestore under an anonymous account."
    case .device:
      return account == .signInDisabled
        ? "Saved on this iPhone. Cloud sync isn't turned on for this app yet."
        : "Saved on this iPhone. It moves to Cloud Firestore once this iPhone is online."
    }
  }

  private var icon: String {
    switch place {
    case .firestore: pending ? "arrow.triangle.2.circlepath" : "checkmark.icloud"
    case .device: "iphone"
    }
  }
}

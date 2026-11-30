import SwiftUI

/// The dictionary record: what the dictionary did on this iPhone, counted in code from what the check
/// screen showed, and the pre-planned test results shipped with the app. No model writes any of it.
struct RecordView: View {
  @State private var record = ProofRecord.shared
  @State private var ledger = MistakeLedger.shared
  private var measured: MeasuredResults? { Self.bundledResults }
  /// Read and decoded once: the files never change while the app runs, and a view struct is made often.
  private static let bundledResults: MeasuredResults? = try? MeasuredResults.bundled()

  var body: some View {
    ScrollViewReader { scroller in
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          live
          if let measured {
            MeasuredSection(results: measured)
              .padding(.top, 18)
          }
          storageNote
            .id("footer")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
      }
      #if DEBUG
        .task {
          // `-recordScrollTo fixes|challenges|measured|sentenceTest|challengeTest|plan|footer`, for screenshots of the lower parts.
          guard let target = UserDefaults.standard.string(forKey: "recordScrollTo") else { return }
          try? await Task.sleep(for: .seconds(1.2))
          scroller.scrollTo(target, anchor: .top)
        }
      #endif
    }
    .contentMargins(.bottom, Theme.pageEndClearance, for: .scrollContent)
    .background(Theme.desk.ignoresSafeArea())
    .navigationTitle("Dictionary record")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.visible, for: .navigationBar)
    // A drill-down from the header: the floating tab bar steps aside so it never covers the last lines.
    .toolbar(.hidden, for: .tabBar)
    .accessibilityIdentifier("recordView")
    .onAppear { record.refreshOwner() }
  }

  private var counts: RecordCounts { record.state.counts }
  private var challenges: ChallengeTally { ChallengeTally(ledger.challenges.values) }

  // On this iPhone

  private var live: some View {
    VStack(alignment: .leading, spacing: 14) {
      SectionLabel(text: "On this iPhone")
      BigNumber(
        value: counts.overruled,
        label: counts.overruled == 1 ? "time the dictionary overruled the model" : "times the dictionary overruled the model",
        note: liveNote,
        marked: true
      )
      NotebookPage(margin: false) {
        VStack(alignment: .leading, spacing: 0) {
          StatRow(label: "Checks run", value: "\(counts.checks)")
          StatRow(label: "Ran on this iPhone", value: counts.onDevicePercent.map { "\($0)%" } ?? "None yet", detail: whereRan, ruled: true)
          StatRow(label: "Grammar facts the dictionary confirmed", value: "\(counts.confirmed + counts.lookedUp)", detail: factsDetail, ruled: true)
          StatRow(label: "Facts the model got wrong, fixed by the dictionary", value: "\(counts.fixed)", ruled: true)
          StatRow(label: "Changes turned down, your words kept", value: "\(counts.turnedDown)", ruled: true)
          StatRow(label: "Checks with nothing flagged", value: "\(counts.nothingFlagged)", ruled: true)
        }
        .padding(.vertical, -6)
      }
      .accessibilityIdentifier("recordCounts")
      Text("The dictionary only checks the fixes the model suggests; a mistake can still slip through.")
        .font(.footnote)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)

      if !record.state.fixes.isEmpty {
        OverruleList(title: "Fixed by the dictionary", note: "The last \(record.state.fixes.count == 1 ? "one" : "\(record.state.fixes.count)"), newest first.", items: record.state.fixes)
          .id("fixes")
      }
      if !record.state.turnedDown.isEmpty {
        OverruleList(title: "Your words were right", note: "The model's change rested on a fact the dictionary contradicts, so your words stayed.", items: record.state.turnedDown)
      }
      challengeBlock
        .id("challenges")
    }
  }

  private var liveNote: String {
    if counts.checks == 0 { return "Nothing checked yet. Every grammar fact the model states is looked up in a French dictionary before you see it." }
    let checks = counts.checks == 1 ? "1 check" : "\(counts.checks) checks"
    return "In \(checks). Every grammar fact the model states is looked up in a French dictionary before you see it."
  }

  /// "58 the model stated, 3 looked up for a fix it didn't explain".
  private var factsDetail: String? {
    guard counts.confirmed + counts.lookedUp > 0 else { return nil }
    return "\(counts.confirmed) the model stated, \(counts.lookedUp) looked up for a fix it didn't explain"
  }

  private var whereRan: String? {
    guard counts.onDevice + counts.inCloud > 0 else { return nil }
    return "\(counts.onDevice) on this iPhone, \(counts.inCloud) in the cloud"
  }

  private var challengeBlock: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Challenges")
        .displayFont(20, weight: 800, relativeTo: .title3)
        .foregroundStyle(Theme.ink)
        .accessibilityAddTraits(.isHeader)
        .padding(.top, 6)
      Text("A challenge asks a cloud AI for a second opinion on one correction. The app decides, with a fact the dictionary confirms.")
        .font(.footnote)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
      NotebookPage(margin: false) {
        VStack(alignment: .leading, spacing: 0) {
          StatRow(label: "Sent", value: "\(challenges.sent)")
          StatRow(label: "Overturned: the correction was taken back", value: "\(challenges.overturned)", ruled: true)
          StatRow(label: "Upheld: the correction stood", value: "\(challenges.upheld)", ruled: true)
          StatRow(label: "Inconclusive: no fact settled it, so the correction stayed", value: "\(challenges.inconclusive)", ruled: true)
          if challenges.waiting > 0 {
            // Queued for a signal, or under review right now (`ChallengeTally.waiting` counts both).
            StatRow(label: "Waiting for a signal or under review", value: "\(challenges.waiting)", ruled: true)
          }
          if challenges.unfinished > 0 {
            StatRow(label: "Couldn't finish (try again in My mistakes)", value: "\(challenges.unfinished)", ruled: true)
          }
        }
        .padding(.vertical, -6)
      }
      .accessibilityIdentifier("recordChallenges")
    }
  }

  private var storageNote: some View {
    VStack(alignment: .leading, spacing: 6) {
      Label {
        Text("Counted on this iPhone, from what the check screen showed. No model writes these numbers.")
          .fixedSize(horizontal: false, vertical: true)
      } icon: {
        Image(systemName: "iphone")
      }
      .labelStyle(TightLabelStyle())
      .font(.footnote.weight(.semibold))
      .foregroundStyle(Theme.ink)
      Text("Challenges are read from your notebook in Cloud Firestore. The rest is kept in a file on this iPhone and never sent anywhere. Both belong to the same anonymous account as your notebook: Firebase deletes that account 30 days after it was made, and this record then starts again with your new notebook. A re-check of the same sentence within 30 minutes isn't counted twice.")
        .font(.footnote)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(.top, 10)
    .accessibilityIdentifier("recordStorageNote")
  }
}

/// The measured section: the pre-planned tests, with the date and how each was measured.
struct MeasuredSection: View {
  let results: MeasuredResults

  private var s: MeasuredResults.SentenceTest { results.sentences }
  private var c: MeasuredResults.ChallengeTest { results.challenge }
  private var p: MeasuredResults.PlanTest { results.plan }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      SectionLabel(text: "Measured before you got it")
        .id("measured")
      BigNumber(
        value: s.wrongFactsShown,
        label: s.wrongFactsShown == 1 ? "wrong grammar fact shown" : "wrong grammar facts shown",
        note: "On the same \(s.sentences) test sentences, Apple's on-device model on its own stated \(s.wrongFactsModelAlone) wrong \(s.wrongFactsModelAlone == 1 ? "fact" : "facts"). The dictionary corrected or removed each one."
      )
      TestCard(
        title: "The sentence check",
        date: MeasuredResults.day(s.date),
        rows: [
          ("Test mistakes caught", "\(s.caught) of \(s.planted)"),
          ("Correct sentences marked wrong", "\(s.falseAlarmsShown) of \(s.correctSentences)"),
          ("Typical time per sentence", MeasuredResults.seconds(s.medianMs)),
          ("Sentences sent to the cloud", "\(s.cloudCalls)"),
        ],
        how: "A test written down before it ran: \(s.sentences) everyday sentences with \(s.planted) mistakes put in on purpose (\(kinds)) and \(s.correctSentences) correct sentences. Every right answer in the test was confirmed in a published French dictionary (Lexique 3.83), not by our own judgement. Run on the current app in the iPhone Simulator.",
        notes: [
          "On an iPhone 17 Pro (\(MeasuredResults.day(s.phoneDate))): \(s.phoneCaught) of \(s.planted) caught, \(s.phoneWrongFactsShown) wrong facts shown, \(MeasuredResults.seconds(s.phoneMedianMs)) per sentence.",
          "Missed: \(s.planted - s.caught) of \(s.planted). The model didn't flag them, and the dictionary only checks the fixes the model suggests.\(s.noAnswer > 0 ? " \(s.noAnswer) of the \(s.sentences) sentences got no usable answer and counts as missed." : "")",
        ]
      )
      .id("sentenceTest")
      TestCard(
        title: "Challenge a correction",
        date: MeasuredResults.day(c.fasterDate),
        rows: [
          ("Wrong corrections taken back", "\(c.fasterOverturned) of \(c.wrongCalls)"),
          ("Right corrections upheld", "\(c.fasterUpheld) of \(c.rightCalls)"),
          ("Wrong grammar facts shown", "\(c.fasterWrongFacts)"),
          ("Typical time per challenge", MeasuredResults.seconds(c.fasterMedianMs)),
        ],
        how: "\(c.wrongCalls + c.rightCalls) corrections written down before the test: \(c.wrongCalls) the phone got wrong and \(c.rightCalls) it got right. Each was challenged against the live cloud models, and code ruled on the answer with the dictionary.",
        notes: [
          "The first run (\(MeasuredResults.day(c.date))), with the newest model asked first: \(c.overturned) of \(c.wrongCalls) taken back, \(c.upheld) of \(c.rightCalls) upheld, \(c.wrongFacts) wrong facts. The app now asks the fast model first, which took back \(c.fasterOverturned) of \(c.wrongCalls).",
        ]
      )
      .id("challengeTest")
      TestCard(
        title: "The weekly plan",
        date: MeasuredResults.day(p.date),
        rows: [
          ("Things to practise taken from your notebook", "\(p.focusFromNotebook) of \(p.focusItems)"),
          ("Wrong grammar facts shown", "\(p.wrongFactsShown)"),
          ("Counts that didn't match the notebook", "\(p.countMismatches)"),
          ("Typical time per plan", MeasuredResults.seconds(p.medianMs)),
        ],
        how: "A made-up notebook of \(p.notebookMistakes) everyday mistakes, planned \(p.runs) times in the cloud. Code checked each plan before it was scored.",
        notes: [
          p.fallbackRuns == p.runs
            ? "All \(p.runs) plans were written by the backup model (\(p.models.joined(separator: ", "))): the newest model was busy or over its free daily limit."
            : "\(p.fallbackRuns) of \(p.runs) plans were written by the backup model.",
        ]
      )
      .id("plan")
      Text("These test results are read from files shipped inside the app, not fetched from the internet. The full results are in the eval folder of Carnet's source code.")
        .font(.footnote)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
    .accessibilityIdentifier("measuredSection")
  }

  /// "11 noun genders, 7 verb forms, 4 être or avoir, 3 agreements".
  private var kinds: String {
    let names: [(String, String, String)] = [
      ("gender", "noun gender", "noun genders"), ("conjugation", "verb form", "verb forms"),
      ("auxiliary", "être or avoir", "être or avoir"), ("agreement", "agreement", "agreements"),
    ]
    return names.compactMap { key, one, many in
      guard let n = s.plantedByKind[key], n > 0 else { return nil }
      return "\(n) \(n == 1 ? one : many)"
    }.joined(separator: ", ")
  }
}

/// A small heading above a part of the screen.
private struct SectionLabel: View {
  let text: String

  var body: some View {
    Text(text)
      .displayFont(17, weight: 800, relativeTo: .headline)
      .foregroundStyle(Theme.ink)
      .accessibilityAddTraits(.isHeader)
      .padding(.top, 6)
  }
}

/// The one loud number of a section, in the notebook's display face.
private struct BigNumber: View {
  let value: Int
  let label: String
  let note: String
  /// The dictionary's overrules sit on the highlighter, like every fact the dictionary corrected.
  var marked = false
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(alignment: .bottom, spacing: 10) {
      Text("\(value)")
        .displayFont(112, relativeTo: .largeTitle)
        .foregroundStyle(marked ? Theme.onHighlighter : Theme.ink)
        .minimumScaleFactor(0.5)
        .lineLimit(1)
        .padding(.horizontal, marked ? 14 : 0)
        .padding(.top, marked ? -6 : -14)
        .padding(.bottom, marked ? -6 : -14)
        .background(marked ? Theme.highlighter : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .padding(.vertical, marked ? 6 : 0)
        // Beside the count: the bottle of ink and the drop holding up the highlighter.
        if marked, !typeSize.isAccessibilitySize {
          Spacer(minLength: 0)
          Prop(kind: .inkBottle)
            .frame(width: 40)
            .padding(.bottom, 6)
          Mascot(mood: .highlighting)
            .frame(width: 70)
        }
      }
      Text(label)
        .displayFont(26, weight: 850, relativeTo: .title2)
        .foregroundStyle(Theme.ink)
        .fixedSize(horizontal: false, vertical: true)
      Text(note)
        .font(.subheadline)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 2)
    }
    .accessibilityElement(children: .combine)
  }
}

/// A label with its number at the right, on a notebook page.
private struct StatRow: View {
  let label: String
  let value: String
  var detail: String? = nil
  var ruled = false

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(label)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(Theme.ink)
          .fixedSize(horizontal: false, vertical: true)
        if let detail {
          Text(detail)
            .font(.footnote)
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Text(value)
        .displayFont(22, weight: 850, relativeTo: .title3)
        .foregroundStyle(Theme.ink)
        .multilineTextAlignment(.trailing)
    }
    .padding(.vertical, 11)
    .overlay(alignment: .top) { if ruled { Rectangle().fill(Theme.ruling).frame(height: 1) } }
    .accessibilityElement(children: .combine)
  }
}

/// The last few times the dictionary overruled the model, with the learner's sentence.
private struct OverruleList: View {
  let title: String
  let note: String
  let items: [Overrule]

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title)
        .displayFont(20, weight: 800, relativeTo: .title3)
        .foregroundStyle(Theme.ink)
        .accessibilityAddTraits(.isHeader)
        .padding(.top, 6)
      Text(note)
        .font(.footnote)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
      NotebookPage(margin: false) {
        VStack(alignment: .leading, spacing: 0) {
          // By position: two overrules from one check can share a fact and a time, so their ids can match.
          ForEach(Array(items.enumerated()), id: \.offset) { n, item in
            OverruleRow(item: item)
              .frame(maxWidth: .infinity, alignment: .leading)
              .padding(.vertical, 12)
              .overlay(alignment: .top) { if n > 0 { Rectangle().fill(Theme.ruling).frame(height: 1) } }
          }
        }
        .padding(.vertical, -6)
      }
    }
    .accessibilityIdentifier("overruleList")
  }
}

private struct OverruleRow: View {
  let item: Overrule

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      if !item.modelSaid.isEmpty {
        Text("The model said \(item.modelSaid).")
          .font(.subheadline)
          .foregroundStyle(Theme.muted)
          .strikethrough(true, color: Theme.pen)
      }
      HStack(alignment: .firstTextBaseline, spacing: 5) {
        Image(systemName: "highlighter").fontWeight(.bold)
          .font(.caption)
          .foregroundStyle(Theme.ink)
        Text(item.kind == .fixed ? "The dictionary says \(item.dictionarySays)." : "Your words were right: \(item.dictionarySays).")
          .font(.headline)
          .foregroundStyle(Theme.onHighlighter)
          .padding(.horizontal, 4)
          .background(Theme.highlighter, in: RoundedRectangle(cornerRadius: 3))
          .padding(.leading, -4)
          .fixedSize(horizontal: false, vertical: true)
      }
      Text("\u{201C}\(item.sentence)\u{201D}")
        .font(.footnote)
        .foregroundStyle(Theme.muted)
        .lineLimit(2)
      Text(MistakeRow.when(item.at).prefix(1).uppercased() + MistakeRow.when(item.at).dropFirst())
        .font(.caption)
        .foregroundStyle(Theme.muted)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(item.line) In: \(item.sentence)")
  }
}

/// One measured test: its numbers, when it ran and how it was measured, in plain words.
private struct TestCard: View {
  let title: String
  let date: String
  let rows: [(String, String)]
  let how: String
  var notes: [String] = []

  var body: some View {
    NotebookPage(margin: false) {
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .firstTextBaseline) {
          Text(title)
            .displayFont(20, weight: 800, relativeTo: .title3)
            .foregroundStyle(Theme.ink)
            .accessibilityAddTraits(.isHeader)
          Spacer(minLength: 8)
          Text(date)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.muted)
        }
        VStack(alignment: .leading, spacing: 0) {
          ForEach(Array(rows.enumerated()), id: \.offset) { n, row in
            StatRow(label: row.0, value: row.1, ruled: n > 0)
          }
        }
        VStack(alignment: .leading, spacing: 4) {
          Text("How this was measured")
            .font(.caption.weight(.heavy))
            .foregroundStyle(Theme.ink)
          Text(how)
            .font(.footnote)
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 2)
        ForEach(notes, id: \.self) { note in
          Text(note)
            .font(.footnote)
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .accessibilityIdentifier("testCard")
  }
}

/// The way in, at the top of My mistakes: one line on what the dictionary did, and the record behind it.
struct RecordLink: View {
  @State private var record = ProofRecord.shared
  @State private var open = false
  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    Button { open = true } label: {
      HStack(alignment: .center, spacing: 12) {
        VStack(alignment: .leading, spacing: 3) {
          Text("Dictionary record")
            .displayFont(18, weight: 850, relativeTo: .headline)
            .foregroundStyle(Theme.onHighlighter)
          Text(summary)
            .font(.footnote)
            .foregroundStyle(Theme.onHighlighter)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Image(systemName: "chevron.right")
          .font(.footnote.weight(.bold))
          .foregroundStyle(Theme.onHighlighter)
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 14)
      // Lime, the dictionary's own colour: this is what the dictionary caught.
      .background(Theme.highlighter, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
      // A paperclip holding the top of the page.
      .overlay(alignment: .topTrailing) {
        if !typeSize.isAccessibilitySize {
          Prop(kind: .paperclip)
            .frame(width: 16)
            .offset(x: -44, y: -14)
        }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("recordLink")
    .navigationDestination(isPresented: $open) { RecordView() }
    #if DEBUG
      .task {
        RecordSeed.seedChallengesIfRequested(MistakeLedger.shared)
        // `-openRecord YES` opens the record, for screenshots.
        if UserDefaults.standard.bool(forKey: "openRecord") {
          try? await Task.sleep(for: .seconds(0.8))
          open = true
        }
      }
    #endif
  }

  private var summary: String {
    let n = record.state.counts.overruled
    let times = n == 1 ? "1 time" : "\(n) times"
    return "What the dictionary caught on this iPhone (\(times) so far), and the test results behind the app."
  }
}

#if DEBUG
  extension RecordSeed {
    /// With `-seedRecord`, a few decided challenges go into the notebook (none queued, so nothing runs).
    @MainActor
    static func seedChallengesIfRequested(_ ledger: MistakeLedger) {
      guard ProcessInfo.processInfo.arguments.contains("-seedRecord"), ledger.challenges.isEmpty else { return }
      let now = Date()
      let cases: [(String, String, String, String, ReviewDecision.Outcome)] = [
        ("La mer est très froide ce matin.", "La mer est très froid ce matin.", "froide", "froid", .overturned),
        ("Je suis arrivé à l'heure au bureau.", "Je suis arrivé à une heure au bureau.", "l'heure", "une heure", .overturned),
        ("J'ai acheté un nouveau téléphone.", "J'ai acheté une nouvelle téléphone.", "un nouveau téléphone", "une nouvelle téléphone", .overturned),
        ("Je pense que tu as pris la bus ce matin.", "Je pense que tu as pris le bus ce matin.", "la bus", "le bus", .stands),
        ("J'ai acheté une ordinateur pour le travail.", "J'ai acheté un ordinateur pour le travail.", "une ordinateur", "un ordinateur", .stands),
        ("Le train a arrivé en retard.", "Le train est arrivé en retard.", "a arrivé", "est arrivé", .stands),
        ("Vous faisez quoi samedi soir ?", "Vous faites quoi samedi soir ?", "faisez", "faites", .inconclusive),
      ]
      for (n, c) in cases.enumerated() {
        let at = now.addingTimeInterval(-Double(n + 1) * 86400)
        let call = ReviewCall(sentence: c.0, corrected: c.1, wrong: c.2, right: c.3)
        ledger.put(StoredChallenge(id: "seed-record-\(n)", call: call, mistakeId: "", status: .decided, outcome: c.4, settled: c.4 == .overturned ? c.2 : c.3, model: "gemini-3.5-flash-lite", createdAt: at, updatedAt: at))
      }
    }
  }
#endif

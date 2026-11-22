import SwiftUI

/// "This week": a plan made in the cloud from the notebook, checked in code, and cached in Cloud Firestore
/// so it opens offline.
struct WeeklyPlanView: View {
  @State private var model = PlanModel(ledger: .shared)
  @State private var connectivity = Connectivity.shared

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        if case let .planning(name, read, fallback) = model.phase {
          PlanningPanel(model: name, read: read, first: fallback ? model.askedFirst : nil)
        } else if let plan = model.plan {
          if model.phase == .offline || model.phase == .failed { notice }
          PlanResult(plan: plan, offline: !connectivity.online)
          againButton
          privacy
        } else {
          intro
        }
      }
      .padding(.horizontal, 16)
      .padding(.top, 8)
      .animation(.easeOut(duration: 0.2), value: model.phase)
    }
    .contentMargins(.bottom, Theme.tabBarClearance, for: .scrollContent)
    .background(Theme.desk.ignoresSafeArea())
    .navigationTitle(PlanCopy.title)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(.visible, for: .navigationBar)
    .navigationDestination(for: ListenRoute.self) { route in
      PlanListenDestination(route: route)
    }
    .accessibilityIdentifier("weeklyPlanView")
    #if DEBUG
      .task {
        // `-autoPlan YES` starts a plan on open, for screenshots of the loading state and the plan check.
        if UserDefaults.standard.bool(forKey: "autoPlan"), !model.isPlanning {
          try? await Task.sleep(for: .seconds(1))
          await model.makePlan()
        }
      }
    #endif
  }

  // Before the first plan

  private var intro: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Plan my week")
        .font(Theme.display(32))
        .foregroundStyle(Theme.ink)
        .accessibilityAddTraits(.isHeader)
        .padding(.top, 6)
      Text(PlanCopy.intro)
        .font(.subheadline)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
      if model.mistakesToRead == 0 {
        Text(PlanCopy.empty)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(Theme.ink)
          .fixedSize(horizontal: false, vertical: true)
        MascotScene(kind: .waiting).padding(.top, 12)
      } else {
        Label(PlanCopy.ready(model.mistakesToRead), systemImage: "list.bullet.clipboard")
          .labelStyle(TightLabelStyle())
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(Theme.ink)
        if model.phase == .offline || model.phase == .failed { notice }
        planButton(PlanCopy.button)
        privacy
        HStack {
          Spacer()
          Mascot(mood: model.phase == .failed ? .failed : model.phase == .offline ? .asleep : .idle)
            .frame(width: 110)
          Spacer()
        }
        .padding(.top, 12)
      }
    }
  }

  private func planButton(_ title: String) -> some View {
    Button {
      Task { await model.makePlan() }
    } label: {
      Text(title)
        .font(.headline)
        .frame(maxWidth: .infinity, minHeight: 52)
    }
    .buttonStyle(FilledPillStyle(busy: model.isPlanning))
    .disabled(model.isPlanning || model.mistakesToRead == 0)
    .accessibilityIdentifier("planButton")
  }

  private var againButton: some View {
    Button(PlanCopy.again) { Task { await model.makePlan() } }
      .buttonStyle(OutlinePillStyle())
      .disabled(model.isPlanning || model.mistakesToRead == 0)
      .accessibilityIdentifier("planAgainButton")
      .padding(.top, 4)
  }

  /// Offline or a failed run: said once, above the button that retries.
  private var notice: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(model.phase == .offline ? "No signal" : "Couldn't plan just now")
        .font(.headline)
        .foregroundStyle(Theme.ink)
      Text(model.phase == .offline ? PlanCopy.offline : PlanCopy.failed)
        .font(.subheadline)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Theme.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    .accessibilityIdentifier("planNotice")
  }

  private var privacy: some View {
    Text(PlanCopy.privacy)
      .font(.footnote)
      .foregroundStyle(Theme.muted)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.top, 4)
  }
}

/// While the cloud model plans: which model, and how much of the notebook it read.
struct PlanningPanel: View {
  let model: String
  let read: Int
  /// The model that was asked first, once it gave up.
  let first: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Spacer()
        Mascot(mood: .thinking).frame(width: 120)
        Spacer()
      }
      .padding(.top, 24)
      Text(PlanCopy.planning(model))
        .font(Theme.display(28))
        .foregroundStyle(Theme.ink)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("planningTitle")
      Label(PlanCopy.read(read), systemImage: "cloud")
        .labelStyle(TightLabelStyle())
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Theme.ink)
      if let first {
        Text(PlanCopy.busy(first: first, now: model))
          .font(.subheadline)
          .foregroundStyle(Theme.muted)
          .fixedSize(horizontal: false, vertical: true)
      }
      Text(PlanCopy.wait)
        .font(.footnote)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
      ProgressView()
        .tint(Theme.ink)
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }
    .accessibilityElement(children: .combine)
  }
}

/// A plan as it is shown: where it came from, what code checked, the focus pages and the TCF task.
struct PlanResult: View {
  let plan: WeeklyPlan
  let offline: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      header
      ForEach(Array(plan.focus.enumerated()), id: \.element.id) { n, focus in
        FocusPage(number: n + 1, focus: focus)
      }
      if let task = plan.tcf { TaskPage(task: task) }
    }
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .bottom, spacing: 12) {
        VStack(alignment: .leading, spacing: 4) {
          Text("Your week")
            .font(Theme.display(32))
            .foregroundStyle(Theme.ink)
            .accessibilityAddTraits(.isHeader)
          GoalLine()
          Text(PlanCopy.planned(plan))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.muted)
        }
        Spacer(minLength: 0)
        Mascot(mood: .writing).frame(width: 64)
      }
      .padding(.top, 6)
      Label {
        Text(PlanCopy.source(plan)).fixedSize(horizontal: false, vertical: true)
      } icon: {
        Image(systemName: "cloud")
      }
      .labelStyle(TightLabelStyle())
      .font(.subheadline.weight(.semibold))
      .foregroundStyle(Theme.ink)
      .accessibilityIdentifier("planSource")
      ForEach(PlanCopy.checks(plan.checks), id: \.self) { line in
        Label {
          Text(line).fixedSize(horizontal: false, vertical: true)
        } icon: {
          Image(systemName: "checkmark").fontWeight(.bold)
        }
        .labelStyle(TightLabelStyle())
        .font(.footnote)
        .foregroundStyle(Theme.muted)
      }
      .accessibilityIdentifier("planChecks")
      if offline {
        Label(PlanCopy.savedOffline, systemImage: "iphone")
          .labelStyle(TightLabelStyle())
          .font(.footnote.weight(.semibold))
          .foregroundStyle(Theme.ink)
          .accessibilityIdentifier("planSavedOffline")
      }
    }
  }
}

/// One focus: the learner's own slip in red pen, the notebook's count, the checked facts, the reason,
/// exercises and a listening scene.
struct FocusPage: View {
  let number: Int
  let focus: PlanFocus

  var body: some View {
    NotebookPage {
      VStack(alignment: .leading, spacing: 12) {
        HStack(alignment: .top, spacing: 12) {
          VStack(alignment: .leading, spacing: 4) {
            Text("\(number). \(focus.title)")
              .font(Theme.display(20, weight: 800, relativeTo: .title3))
              .foregroundStyle(Theme.ink)
              .fixedSize(horizontal: false, vertical: true)
              .accessibilityAddTraits(.isHeader)
            Text("\(PlanCopy.count(focus)). \(PlanCopy.sources(focus)).")
              .font(.caption)
              .foregroundStyle(Theme.muted)
              .fixedSize(horizontal: false, vertical: true)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          VStack(spacing: 0) {
            Text("\(focus.count)")
              .font(Theme.display(26, relativeTo: .title2))
              .foregroundStyle(Theme.ink)
            Text(focus.count == 1 ? "time" : "times")
              .font(.caption2.weight(.semibold))
              .foregroundStyle(Theme.muted)
          }
          .frame(minWidth: 40)
          .accessibilityElement(children: .combine)
        }
        if !focus.wrong.isEmpty || !focus.right.isEmpty {
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            if !focus.wrong.isEmpty {
              Text(focus.wrong)
                .font(Theme.display(18, weight: 600, relativeTo: .body))
                .foregroundStyle(Theme.muted)
                .strikethrough(true, color: Theme.pen)
            }
            Text(focus.right.isEmpty ? "remove" : focus.right)
              .font(Theme.display(18, weight: 850, relativeTo: .body))
              .foregroundStyle(Theme.pen)
          }
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(focus.wrong.isEmpty ? "Add \(focus.right)" : "You wrote \(focus.wrong); it is \(focus.right)")
        }
        ForEach(focus.facts, id: \.text) { fact in
          FactRow(fact: Self.line(fact))
        }
        Text(focus.why)
          .font(.subheadline)
          .foregroundStyle(Theme.ink)
          .fixedSize(horizontal: false, vertical: true)
        if !focus.practice.isEmpty {
          practice
        }
        if let listen = focus.listen {
          listenRow(listen)
        }
      }
    }
    .accessibilityIdentifier("focusPage")
  }

  private var practice: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(PlanCopy.practiseHeading)
        .font(.headline)
        .foregroundStyle(Theme.ink)
      Text(PlanCopy.practiseNote)
        .font(.caption)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
      ForEach(Array(focus.practice.enumerated()), id: \.offset) { _, sentence in
        Text(sentence)
          .font(Theme.display(17, weight: 600, relativeTo: .body))
          .foregroundStyle(Theme.ink)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.vertical, 2)
          .textSelection(.enabled)
      }
    }
    .padding(.top, 2)
  }

  private func listenRow(_ listen: PlanListen) -> some View {
    NavigationLink(value: listen.sceneID.map { ListenRoute.scene(listen.packID, $0) } ?? ListenRoute.pack(listen.packID)) {
      HStack(spacing: 10) {
        Image(systemName: "headphones")
          .font(.body.weight(.semibold))
          .frame(width: 24)
        VStack(alignment: .leading, spacing: 2) {
          Text("Listen: \(listen.sceneTitle ?? listen.packTitle)")
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.leading)
          if listen.sceneTitle != nil {
            Text(listen.packTitle)
              .font(.caption)
              .foregroundStyle(Theme.muted)
          }
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.right")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(Theme.muted)
      }
      .foregroundStyle(Theme.ink)
      .padding(.top, 10)
      .contentShape(Rectangle())
      .overlay(alignment: .top) { Rectangle().fill(Theme.ruling).frame(height: 1) }
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("planListenLink")
  }

  static func line(_ fact: PlanFact) -> CheckPresentation.FactLine {
    switch fact.mark {
    case .checked: .init(text: fact.text, status: .checked)
    case .corrected: .init(text: fact.text, status: .corrected(modelSaid: fact.modelSaid ?? ""))
    case .fromDictionary: .init(text: fact.text, status: .fromDictionary)
    }
  }
}

/// The week's TCF Canada task.
struct TaskPage: View {
  let task: PlanTask

  var body: some View {
    NotebookPage(margin: false) {
      VStack(alignment: .leading, spacing: 8) {
        Text(PlanCopy.tcfHeading)
          .font(Theme.display(20, weight: 800, relativeTo: .title3))
          .foregroundStyle(Theme.ink)
          .accessibilityAddTraits(.isHeader)
        Text(task.section)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(Theme.muted)
        Text(task.task)
          .font(.body)
          .foregroundStyle(Theme.ink)
          .fixedSize(horizontal: false, vertical: true)
        if !task.tip.isEmpty {
          Text(task.tip)
            .font(.footnote)
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .accessibilityIdentifier("tcfTask")
  }
}

/// A listening pack or scene opened from the plan, read from the packs on the phone.
struct PlanListenDestination: View {
  let route: ListenRoute
  private let store = PackStore.standard

  var body: some View {
    switch route {
    case let .pack(id):
      if let pack = try? store.load(id: id) { PackDetailView(pack: pack, store: store) }
    case let .scene(id, sceneID):
      if let pack = try? store.load(id: id), let scene = pack.scenes.first(where: { $0.id == sceneID }) {
        SceneView(pack: pack, scene: scene, store: store)
      }
    }
  }
}

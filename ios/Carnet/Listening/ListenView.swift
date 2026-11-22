import SwiftUI

/// Listening tab: this week's packs, made in the cloud while online, played and explained offline.
struct ListenView: View {
  @State private var library = ListeningLibrary()
  @State private var path: [ListenRoute] = []
  @State private var availability = SentenceChecker.onDeviceAvailability
  @Environment(\.dynamicTypeSize) private var typeSize
  @State private var showMistakes = false

  var body: some View {
    NavigationStack(path: $path) {
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          header
          if !library.isOnline {
            Label("Offline. Your saved packs still play, and explanations run on this iPhone.", systemImage: "wifi.slash")
              .font(.footnote)
              .foregroundStyle(Theme.muted)
              .fixedSize(horizontal: false, vertical: true)
              .accessibilityIdentifier("offlineNote")
          }
          if !library.loaded {
            ProgressView().frame(maxWidth: .infinity)
          } else if library.packs.isEmpty {
            NotebookPage(margin: false) {
              VStack(spacing: 10) {
                Mascot(mood: .idle)
                  .frame(width: 110)
                Text("No listening pack yet")
                  .font(Theme.display(24, relativeTo: .title2))
                  .foregroundStyle(Theme.ink)
                Text("Make this week's pack while you're online. It plays with no signal afterwards.")
                  .font(.subheadline)
                  .foregroundStyle(Theme.muted)
                  .multilineTextAlignment(.center)
              }
              .frame(maxWidth: .infinity)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("emptyPacks")
          } else {
            // One page with a ruled line between packs, like the scene list inside a pack.
            NotebookPage(margin: false) {
              VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(library.packs.enumerated()), id: \.element.id) { n, pack in
                  NavigationLink(value: ListenRoute.pack(pack.id)) { PackRow(pack: pack) }
                    .buttonStyle(.plain)
                    .overlay(alignment: .top) { if n > 0 { Rectangle().fill(Theme.ruling).frame(height: 1) } }
                }
              }
              .padding(.vertical, -6)
            }
          }
          MakePackSection(library: library)
            .padding(.top, 4)
        }
        .padding(.horizontal, 16)
      }
      .safeAreaInset(edge: .top, spacing: 0) {
        // The same header as the Write and Speak tabs: the wordmark, My mistakes and whether checks work offline.
        CarnetHeader(availability: $availability, onMistakes: { showMistakes = true })
          .padding(.horizontal, 16)
          .padding(.bottom, 8)
          .background(Theme.desk)
          .overlay(alignment: .bottom) { Rectangle().fill(Theme.ink.opacity(0.08)).frame(height: 0.5) }
      }
      .contentMargins(.bottom, Theme.tabBarClearance, for: .scrollContent)
      .background(Theme.desk.ignoresSafeArea())
      .toolbar(.hidden, for: .navigationBar)
      .navigationTitle("Listen")
      .navigationDestination(isPresented: $showMistakes) { MistakesView() }
      .navigationDestination(for: ListenRoute.self) { route in
        switch route {
        case let .pack(id):
          if let pack = library.pack(id: id) { PackDetailView(pack: pack, store: library.store) }
        case let .scene(id, sceneID):
          if let pack = library.pack(id: id), let scene = pack.scenes.first(where: { $0.id == sceneID }) {
            SceneView(pack: pack, scene: scene, store: library.store)
          }
        }
      }
    }
    .tint(Theme.ink)
    .task {
      library.load()
      #if DEBUG
        await debugLaunch()
      #endif
    }
  }

  /// A heavy title, one plain line, and the mascot, as on the Write tab.
  private var header: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Listen to French")
        .font(Theme.display(34))
        .foregroundStyle(Theme.ink)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
      HStack(alignment: .bottom, spacing: 12) {
        Text("Short everyday Canadian scenes with questions. Each week's pack downloads once, then plays with no signal.")
          .font(.subheadline)
          .foregroundStyle(Theme.muted)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.bottom, 6)
        Spacer(minLength: 0)
        if !library.packs.isEmpty, !typeSize.isAccessibilitySize {
          Mascot(mood: .idle)
            .frame(width: 84)
            .padding(.top, -40)
            .padding(.bottom, -2)
        }
      }
    }
    .padding(.top, 14)
  }

  #if DEBUG
    /// Launch arguments for Simulator runs: `-generateSeedPack YES` makes a real pack (keeping the WAVs);
    /// `-listenOpen s1` opens a scene of the newest pack (or `-listenOpen pack`).
    private func debugLaunch() async {
      let defaults = UserDefaults.standard
      if defaults.bool(forKey: "generateSeedPack") {
        await library.makePack(keepOriginalWAV: true)
      }
      if let open = defaults.string(forKey: "listenOpen"), let pack = library.packs.first {
        path = [.pack(pack.id)]
        if open != "pack" { path.append(.scene(pack.id, open)) }
      }
    }
  #endif
}

enum ListenRoute: Hashable {
  case pack(String)
  case scene(String, String)
}

struct PackRow: View {
  let pack: ListeningPack
  var body: some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 4) {
        // The card-title level, below the page title, so a list of packs doesn't read as a stack of headlines.
        Text(pack.displayTitle)
          .font(Theme.display(20, weight: 800, relativeTo: .title3))
          .foregroundStyle(Theme.ink)
          .multilineTextAlignment(.leading)
        if let week = pack.weekSubtitle {
          Text(week)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.muted)
        }
        // Where packs come from is said once, in the tab's intro and on the pack page, not on every row.
        Text(pack.summary)
          .font(.subheadline)
          .foregroundStyle(Theme.ink)
      }
      Spacer(minLength: 0)
      Image(systemName: "chevron.right")
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Theme.muted)
    }
    .padding(.vertical, 14)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }
}

extension ListeningPack {
  /// "Week of Nov 18": short enough for a navigation title. The writer's long title stays in the data.
  var shortTitle: String { "Week of \(createdAt.formatted(.dateTime.month(.abbreviated).day()))" }

  /// The pack's name in the list and on its page: the theme ("Class and transit") when it has one, since
  /// packs made the same week share a date; otherwise the week.
  var displayTitle: String { themeName ?? shortTitle }

  /// The week under a themed pack's name; nil when the week is already the title.
  var weekSubtitle: String? { themeName == nil ? nil : shortTitle }

  /// "6 scenes, about 3 minutes of audio".
  var summary: String {
    let seconds = scenes.compactMap(\.audio?.seconds).reduce(0, +)
    let scenesText = "\(scenes.count) scene\(scenes.count == 1 ? "" : "s")"
    guard seconds > 0 else { return scenesText }
    let minutes = max(1, Int((seconds / 60).rounded()))
    return "\(scenesText), about \(minutes) minute\(minutes == 1 ? "" : "s") of audio"
  }

  /// The models that made the pack, in one small line.
  var modelsLine: String {
    "Written by \(writer.model)\(writer.usedFallback ? " (backup model)" : ""), voiced by \(voice.model)"
  }

  /// "Kore, Canadian French": the same voice label on the pack page and the player.
  static func voiceLabel(name: String, languageCode: String) -> String {
    let language = switch languageCode {
    case "fr-CA": "Canadian French"
    case "fr-FR": "French from France"
    default: languageCode
    }
    return "\(name), \(language)"
  }
}

struct MakePackSection: View {
  let library: ListeningLibrary

  var body: some View {
    switch library.build {
    case let .running(stage):
      HStack(spacing: 10) {
        ProgressView()
        Text(Self.text(for: stage)).font(.callout).foregroundStyle(Theme.ink)
      }
      .accessibilityIdentifier("buildProgress")
    case let .failed(message):
      VStack(alignment: .leading, spacing: 8) {
        Label("Couldn't make the pack", systemImage: "exclamationmark.triangle.fill")
          .foregroundStyle(Theme.ink).font(.callout.weight(.semibold))
        Text(message).font(.caption).foregroundStyle(Theme.muted)
        makeButton(title: "Try again")
      }
      .accessibilityIdentifier("buildError")
    case .idle:
      makeButton(title: "Make this week's pack")
    }
  }

  private func makeButton(title: String) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Button {
        Task { await library.makePack() }
      } label: {
        Text(title)
          .font(.headline)
          .frame(maxWidth: .infinity, minHeight: 50)
      }
      .buttonStyle(FilledPillStyle())
      .disabled(!library.isOnline)
      .accessibilityIdentifier("makePack")
      Text(library.isOnline
        ? "Gemini writes \(PackBuilder.defaultSceneCount) everyday Canadian scenes in the cloud and voices them in Canadian French. Takes about a minute."
        : "Needs the internet once. Connect, then make the pack.")
        .font(.caption).foregroundStyle(Theme.muted)
    }
  }

  static func text(for stage: PackBuilder.Stage) -> String {
    switch stage {
    case let .writing(model): "Writing scenes with \(model)…"
    case .reviewing: "Checking the scenes…"
    case let .voicing(n, total): "Voicing scene \(n) of \(total)…"
    case .saving: "Saving for offline…"
    }
  }
}

/// One line for where an explanation came from, the same shape as the Write tab's source line.
struct InferenceBadge: View {
  let onDevice: Bool
  let modelVersion: String
  var factsChecked = false
  var body: some View {
    let place = onDevice ? "Explained on this iPhone by Apple Foundation Models" : "Explained in the cloud by Gemini"
    Label(factsChecked ? "\(place), grammar facts checked against a French dictionary" : place, systemImage: onDevice ? "iphone" : "cloud")
      .font(.caption.weight(.semibold))
      .foregroundStyle(Theme.ink)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityIdentifier("inferenceBadge")
  }
}

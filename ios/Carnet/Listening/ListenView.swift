import SwiftUI

/// Listening tab: this week's packs, made in the cloud while online, played and explained offline.
struct ListenView: View {
  @State private var library = ListeningLibrary()
  @State private var path: [ListenRoute] = []

  var body: some View {
    NavigationStack(path: $path) {
      List {
        Section {
          MadeInCloudChip()
          if !library.isOnline {
            Label("Offline. Your saved packs still play, and explanations run on this phone.", systemImage: "wifi.slash")
              .font(.footnote)
              .foregroundStyle(Theme.muted)
              .accessibilityIdentifier("offlineNote")
          }
        }
        .listRowBackground(Theme.page)
        Section("Your packs") {
          if !library.loaded {
            ProgressView()
          } else if library.packs.isEmpty {
            VStack(spacing: 10) {
              Piaf(mood: .idle)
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
            .padding(.vertical, 12)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("emptyPacks")
          } else {
            ForEach(library.packs) { pack in
              NavigationLink(value: ListenRoute.pack(pack.id)) { PackRow(pack: pack) }
            }
          }
        }
        .listRowBackground(Theme.page)
        Section {
          MakePackSection(library: library)
        }
        .listRowBackground(Theme.page)
      }
      .scrollContentBackground(.hidden)
      .background(Theme.desk)
      .tint(Theme.pen)
      .navigationTitle("Listen")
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
    .task {
      library.load()
      #if DEBUG
        await debugLaunch()
      #endif
    }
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
    VStack(alignment: .leading, spacing: 4) {
      Text(pack.title).font(Theme.display(19, weight: 800, relativeTo: .headline)).foregroundStyle(Theme.ink)
      Text("\(pack.scenes.count) scenes, \(pack.createdAt.formatted(date: .abbreviated, time: .omitted))")
        .font(.subheadline).foregroundStyle(Theme.muted)
      WriterBadge(writer: pack.writer)
    }
    .padding(.vertical, 2)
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
          .foregroundStyle(Theme.pen).font(.callout.weight(.semibold))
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
        ? "\(ModelLadder.sceneWriter.primary) writes \(PackBuilder.defaultSceneCount) Montréal scenes; \(FirebaseSpeechMaker.model) voices them in \(PackBuilder.requestedLanguageCode). Takes about a minute."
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

/// The promise of the pack: the cloud made it, the phone plays it with no signal.
struct MadeInCloudChip: View {
  var body: some View {
    Label("Made in the cloud, plays offline", systemImage: "icloud.and.arrow.down")
      .font(.caption.weight(.bold))
      .foregroundStyle(Theme.ink)
      .accessibilityIdentifier("madeInCloudChip")
  }
}

/// "Written in the cloud by gemini-4-hydrogen", or the fallback model with a label, from what really produced the pack.
struct WriterBadge: View {
  let writer: WriterProvenance
  var body: some View {
    Label(writer.usedFallback ? "Written in the cloud by \(writer.model) (fallback)" : "Written in the cloud by \(writer.model)",
          systemImage: "cloud.fill")
      .font(.caption2.weight(.semibold))
      .foregroundStyle(writer.usedFallback ? Theme.muted : Theme.ink)
      .accessibilityIdentifier("writerBadge")
  }
}

struct InferenceBadge: View {
  let onDevice: Bool
  let modelVersion: String
  var body: some View {
    Label(onDevice ? "Explained on this iPhone with Apple Foundation Models" : "Explained in the cloud with Gemini (\(modelVersion))", systemImage: onDevice ? "iphone" : "cloud.fill")
      .font(.caption.weight(.semibold))
      .foregroundStyle(Theme.ink)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityIdentifier("inferenceBadge")
  }
}

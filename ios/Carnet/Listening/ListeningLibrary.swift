import Foundation
import Network
import Observation

/// The packs on this phone, and the one cloud job that makes a new pack.
@MainActor
@Observable
final class ListeningLibrary {
  enum BuildState: Equatable {
    case idle
    case running(PackBuilder.Stage)
    case failed(String)
  }

  private(set) var packs: [ListeningPack] = []
  private(set) var build: BuildState = .idle
  private(set) var isOnline = true
  private(set) var loaded = false
  let store: PackStore
  private let monitor = NWPathMonitor()

  init(store: PackStore = .standard) {
    self.store = store
    #if DEBUG
      // Screenshot runs on the Simulator, which shares the Mac's network: show the offline state on request.
      if UserDefaults.standard.bool(forKey: "simulateOffline") {
        isOnline = false
        return
      }
    #endif
    monitor.pathUpdateHandler = { [weak self] path in
      let online = path.status == .satisfied
      Task { @MainActor in self?.isOnline = online }
    }
    monitor.start(queue: DispatchQueue(label: "listening.network"))
  }

  deinit { monitor.cancel() }

  /// Installs the pack shipped with the app (first launch) and reads everything on disk. No network.
  func load() {
    store.installSeeds(from: PackStore.bundledSeedRoot)
    packs = store.list()
    loaded = true
  }

  func pack(id: String) -> ListeningPack? { packs.first { $0.id == id } }

  var isBuilding: Bool { if case .running = build { true } else { false } }

  func makePack(keepOriginalWAV: Bool = false) async {
    guard !isBuilding else { return }
    build = .running(.writing(model: ModelLadder.sceneWriter.primary))
    var builder = PackBuilder(store: store)
    builder.keepOriginalWAV = keepOriginalWAV
    do {
      let pack = try await builder.build { stage in
        Task { @MainActor [weak self] in
          // A late update must not bring back a finished job.
          if let self, self.isBuilding { self.build = .running(stage) }
        }
      }
      packs = store.list()
      build = .idle
      Self.log("pack \(pack.id) notes \(pack.checks.notes) written by \(pack.writer.model) attempts \(pack.writer.attempts.map { "\($0.model)=\($0.outcome) \($0.milliseconds)ms" }) voice \(pack.voice.languageCode) calls \(pack.voice.calls) failures \(pack.voice.failures) \(pack.voice.totalMilliseconds)ms")
    } catch {
      build = .failed(Self.plainFailure(error))
      Self.log("pack failed: \(error) underlying: \((error as? LadderError)?.underlying ?? "")")
    }
  }

  /// One plain sentence under "Couldn't make the pack". Model names and HTTP codes stay in the log.
  static func plainFailure(_ error: any Error) -> String {
    if let ladder = error as? LadderError {
      return ladder.failure == .offline ? ladder.description : "The cloud models were busy or couldn't finish it. Try again in a minute."
    }
    return "Something went wrong while making the pack. Try again."
  }

  func delete(_ pack: ListeningPack) {
    try? store.delete(id: pack.id)
    packs = store.list()
  }

  static func log(_ s: String) { print("[listening] \(s)") }
}

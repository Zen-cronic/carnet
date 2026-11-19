import Foundation

/// Packs on disk: `<root>/<pack id>/manifest.json` plus the scene audio files. Reading never touches the network.
struct PackStore: Sendable {
  static let manifestName = "manifest.json"
  /// Folder in the app bundle that holds the pack shipped with the app.
  static let seedFolderName = "ListeningSeed"

  let root: URL

  static var standard: PackStore {
    let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
      ?? FileManager.default.temporaryDirectory
    return PackStore(root: base.appendingPathComponent("ListeningPacks", isDirectory: true))
  }

  static let encoder: JSONEncoder = {
    let e = JSONEncoder()
    e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    e.dateEncodingStrategy = .iso8601
    return e
  }()

  static let decoder: JSONDecoder = {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .iso8601
    return d
  }()

  func folder(for packID: String) -> URL { root.appendingPathComponent(packID, isDirectory: true) }

  /// All readable packs, newest first. A folder with a missing or unreadable manifest is skipped.
  func list() -> [ListeningPack] {
    let fm = FileManager.default
    guard let dirs = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return [] }
    return dirs.compactMap { try? load(from: $0) }.sorted { $0.createdAt > $1.createdAt }
  }

  func load(id: String) throws -> ListeningPack { try load(from: folder(for: id)) }

  private func load(from dir: URL) throws -> ListeningPack {
    let data = try Data(contentsOf: dir.appendingPathComponent(Self.manifestName))
    let pack = try Self.decoder.decode(ListeningPack.self, from: data)
    guard pack.format <= ListeningPack.currentFormat else { throw StoreError.newerFormat(pack.format) }
    return pack
  }

  /// The scene's audio file if it is on disk.
  func audioURL(for scene: ListeningScene, in pack: ListeningPack) -> URL? {
    guard let audio = scene.audio else { return nil }
    let url = folder(for: pack.id).appendingPathComponent(audio.file)
    return FileManager.default.fileExists(atPath: url.path) ? url : nil
  }

  func writeManifest(_ pack: ListeningPack) throws {
    let dir = folder(for: pack.id)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try Self.encoder.encode(pack).write(to: dir.appendingPathComponent(Self.manifestName), options: .atomic)
  }

  func delete(id: String) throws {
    try FileManager.default.removeItem(at: folder(for: id))
  }

  /// Copies any pack shipped in the app bundle into the store, once, so the app has a pack before
  /// it has ever been online. Returns the ids it installed.
  @discardableResult
  func installSeeds(from bundleRoot: URL?) -> [String] {
    guard let bundleRoot else { return [] }
    let fm = FileManager.default
    guard let packs = try? fm.contentsOfDirectory(at: bundleRoot, includingPropertiesForKeys: nil) else { return [] }
    var installed: [String] = []
    try? fm.createDirectory(at: root, withIntermediateDirectories: true)
    for source in packs where fm.fileExists(atPath: source.appendingPathComponent(Self.manifestName).path) {
      let target = root.appendingPathComponent(source.lastPathComponent, isDirectory: true)
      guard !fm.fileExists(atPath: target.path) else { continue }
      if (try? fm.copyItem(at: source, to: target)) != nil { installed.append(source.lastPathComponent) }
    }
    return installed
  }

  static var bundledSeedRoot: URL? { Bundle.main.url(forResource: seedFolderName, withExtension: nil) }

  enum StoreError: Error { case newerFormat(Int) }
}

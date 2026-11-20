import FirebaseCore
import Foundation
import Testing
@testable import Carnet

@Suite("Firebase config switch")
struct FirebaseSetupTests {
  let docs = URL(fileURLWithPath: "/tmp/docs", isDirectory: true)
  let present: (String) -> Bool = { _ in true }
  let missing: (String) -> Bool = { _ in false }

  @Test func noArgumentUsesTheBundledConfig() {
    #expect(FirebaseSetup.choose(arguments: ["Carnet"], documents: docs, allowOverride: true, fileExists: present) == .bundled)
  }

  @Test func debugLoadsTheNamedFileFromDocuments() {
    let choice = FirebaseSetup.choose(arguments: ["Carnet", "-firebaseConfig", "quota"], documents: docs, allowOverride: true, fileExists: present)
    #expect(choice == .file(docs.appendingPathComponent("GoogleService-Info-quota.plist")))
  }

  /// Release builds compile with overrides off: the argument is ignored even when the file is there.
  @Test func releaseIgnoresTheArgument() {
    let choice = FirebaseSetup.choose(arguments: ["Carnet", "-firebaseConfig", "quota"], documents: docs, allowOverride: false, fileExists: present)
    #expect(choice == .bundled)
  }

  @Test func overridesAreOnlyAllowedInDebugBuilds() {
    #if DEBUG
      #expect(FirebaseSetup.overridesAllowed)
    #else
      #expect(!FirebaseSetup.overridesAllowed)
    #endif
  }

  @Test func aMissingFileFallsBackToTheBundledConfig() {
    let choice = FirebaseSetup.choose(arguments: ["-firebaseConfig", "quota"], documents: docs, allowOverride: true, fileExists: missing)
    guard case let .fallback(reason) = choice else { Issue.record("expected a fallback, got \(choice)"); return }
    #expect(reason.contains("GoogleService-Info-quota.plist"))
  }

  @Test func aNameThatIsAPathIsRefused() {
    for name in ["../secret", "a/b", "", "x.plist"] {
      let choice = FirebaseSetup.choose(arguments: ["-firebaseConfig", name], documents: docs, allowOverride: true, fileExists: present)
      guard case .fallback = choice else { Issue.record("\(name) was accepted: \(choice)"); continue }
    }
    guard case .fallback = FirebaseSetup.choose(arguments: ["-firebaseConfig"], documents: docs, allowOverride: true, fileExists: present) else {
      Issue.record("a missing name was accepted"); return
    }
  }

  /// A config file is read as Firebase options with its own project id (no network).
  @Test func aConfigFileReadsItsProject() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("cfg-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appendingPathComponent(FirebaseSetup.fileName(for: "test"))
    let plist: [String: Any] = [
      "API_KEY": "test-key", "GCM_SENDER_ID": "123", "BUNDLE_ID": "com.kaungzinhein.carnet",
      "PROJECT_ID": "second-project-test", "GOOGLE_APP_ID": "1:123:ios:abc", "STORAGE_BUCKET": "second-project-test.appspot.com",
    ]
    try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0).write(to: file)
    #expect(FirebaseSetup.choose(arguments: ["-firebaseConfig", "test"], documents: dir, allowOverride: true) == .file(file))
    let options = try #require(FirebaseOptions(contentsOfFile: file.path))
    #expect(options.projectID == "second-project-test")
  }

  /// Only the default config is ever packaged; a second project's file must never be in the app.
  @Test func theAppBundleHoldsNoOtherConfig() throws {
    let files = try FileManager.default.contentsOfDirectory(atPath: Bundle.main.bundlePath)
    #expect(files.filter { $0.hasPrefix("GoogleService-Info") } == ["GoogleService-Info.plist"].filter { files.contains($0) })
  }
}

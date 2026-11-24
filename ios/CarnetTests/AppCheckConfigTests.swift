import Foundation
import Testing
@testable import Carnet

/// Once App Check is enforced for Firebase AI Logic, the TestFlight build (a Release build) reaches the
/// models only if it attests with App Attest in Apple's production environment. These tests read the
/// sources and the project settings, because a Release-only path can't run inside a Debug test run.
@Suite("App Check")
struct AppCheckConfigTests {
  private var ios: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent() }

  private func read(_ path: String) throws -> String {
    try String(contentsOf: ios.appendingPathComponent(path), encoding: .utf8)
  }

  /// Every Swift file under ios/Carnet, with its path relative to ios/.
  private func appSources() throws -> [(path: String, text: String)] {
    let root = ios.appendingPathComponent("Carnet")
    let walker = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
    var files: [(String, String)] = []
    for case let url as URL in walker where url.pathExtension == "swift" {
      files.append((url.path.replacingOccurrences(of: ios.path + "/", with: ""), try String(contentsOf: url, encoding: .utf8)))
    }
    #expect(files.count > 20)
    return files
  }

  /// The lines of `text` that a Release build compiles: drops `#if DEBUG` blocks (keeping their
  /// `#else` half) and handles nested `#if`s.
  static func releaseLines(_ text: String) -> [String] {
    var stack: [(debug: Bool, inElse: Bool)] = []
    var kept: [String] = []
    for line in text.components(separatedBy: "\n") {
      let t = line.trimmingCharacters(in: .whitespaces)
      if t.hasPrefix("#if ") {
        stack.append((debug: t == "#if DEBUG", inElse: false))
        continue
      }
      if t.hasPrefix("#else") || t.hasPrefix("#elseif"), !stack.isEmpty {
        stack[stack.count - 1].inElse = true
        continue
      }
      if t.hasPrefix("#endif"), !stack.isEmpty {
        stack.removeLast()
        continue
      }
      let hidden = stack.contains { $0.debug && !$0.inElse }
      if !hidden { kept.append(line) }
    }
    return kept
  }

  @Test func theReleaseFilterDropsDebugBlocksAndKeepsTheirElse() {
    let text = "a\n#if DEBUG\nb\n#if os(iOS)\nc\n#endif\n#else\nd\n#endif\ne"
    #expect(Self.releaseLines(text) == ["a", "d", "e"])
  }

  @Test func releaseBuildsInstallAppAttestAndNeverTheDebugProvider() throws {
    let config = try read("Carnet/Setup/AppCheckConfig.swift")
    let release = Self.releaseLines(config).joined(separator: "\n")
    #expect(release.contains("AppCheck.setAppCheckProviderFactory(CarnetAppCheckProviderFactory())"))
    #expect(release.contains("AppAttestProvider(app: app)"))
    #expect(!release.contains("AppCheckDebugProviderFactory"))
    #expect(!release.contains("DeviceCheckProvider"))
    // The debug provider is still there for Debug builds.
    #expect(config.contains("AppCheck.setAppCheckProviderFactory(AppCheckDebugProviderFactory())"))
  }

  @Test func noReleaseCodeAnywhereMentionsTheDebugProvider() throws {
    for file in try appSources() {
      let release = Self.releaseLines(file.text).joined(separator: "\n")
      #expect(!release.contains("AppCheckDebugProvider"), "\(file.path) reaches the debug provider in Release")
    }
  }

  @Test func theProviderIsInstalledInOnePlaceBeforeFirebaseStarts() throws {
    let setters = try appSources().filter { $0.text.contains("setAppCheckProviderFactory") }.map(\.path)
    #expect(setters == ["Carnet/Setup/AppCheckConfig.swift"])
    let app = try read("Carnet/CarnetApp.swift")
    let install = try #require(app.range(of: "AppCheckConfig.installProvider()"))
    let configure = try #require(app.range(of: "FirebaseSetup.configure()"))
    #expect(install.lowerBound < configure.lowerBound)
  }

  @Test func everyFirebaseAIInstanceComesFromAppCheckConfig() throws {
    let makers = try appSources().filter { $0.text.contains("FirebaseAI.firebaseAI(") }.map(\.path)
    #expect(makers == ["Carnet/Setup/AppCheckConfig.swift"])
    let config = try read("Carnet/Setup/AppCheckConfig.swift")
    #expect(config.contains("useLimitedUseAppCheckTokens: limitedUse"))
  }

  @Test func limitedUseTokensStayOffUnlessSwitchedOnExplicitly() {
    #expect(AppCheckConfig.defaultLimitedUse == false)
    #expect(AppCheckConfig.limitedUse == false)
    for on in ["true", " TRUE ", "on", "1", "yes"] { #expect(AppCheckConfig.switchedOn(on), "\(on)") }
    for off in [nil, "", "false", "0", "off", "no", "ture", "enabled"] { #expect(!AppCheckConfig.switchedOn(off), "\(off ?? "nil")") }
    let d = CloudModelConfig.defaults.mapValues { "\($0)" }
    #expect(d[AppCheckConfig.limitedUseKey] == "false")
  }

  // Entitlements

  private func entitlements(_ name: String) throws -> [String: Any] {
    let data = try Data(contentsOf: ios.appendingPathComponent("Carnet/\(name)"))
    return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
  }

  static let appAttestKey = "com.apple.developer.devicecheck.appattest-environment"

  @Test func releaseAttestsInProductionAndDebugInTheSandbox() throws {
    let release = try entitlements("Carnet-Release.entitlements")
    let debug = try entitlements("Carnet-Debug.entitlements")
    #expect(release[Self.appAttestKey] as? String == "production")
    #expect(debug[Self.appAttestKey] as? String == "development")
    // Nothing else rides along (no file sharing, no extra capabilities).
    #expect(release.keys.sorted() == [Self.appAttestKey])
    #expect(debug.keys.sorted() == [Self.appAttestKey])
  }

  @Test func eachConfigurationSignsWithItsOwnEntitlements() throws {
    let spec = try read("project.yml")
    #expect(spec.contains("        Debug:\n          INFOPLIST_PREPROCESSOR_DEFINITIONS: CARNET_FILE_SHARING=1\n          CODE_SIGN_ENTITLEMENTS: Carnet/Carnet-Debug.entitlements"))
    #expect(spec.contains("        Release:\n          CODE_SIGN_ENTITLEMENTS: Carnet/Carnet-Release.entitlements"))

    // The generated project agrees: each XCBuildConfiguration that names an entitlements file is the
    // configuration of the same name.
    let pbx = try read("Carnet.xcodeproj/project.pbxproj")
    let blocks = pbx.components(separatedBy: "isa = XCBuildConfiguration;").dropFirst()
    var seen: [String: String] = [:]
    for block in blocks {
      let body = block.components(separatedBy: "\n\t\t};").first ?? ""
      guard let file = body.firstMatch(of: /CODE_SIGN_ENTITLEMENTS = "?([^";]+)"?;/)?.1 else { continue }
      let name = try #require(body.firstMatch(of: /\n\t\t\tname = ([A-Za-z]+);/)?.1)
      seen[String(name)] = String(file)
    }
    #expect(seen == ["Debug": "Carnet/Carnet-Debug.entitlements", "Release": "Carnet/Carnet-Release.entitlements"])
  }
}

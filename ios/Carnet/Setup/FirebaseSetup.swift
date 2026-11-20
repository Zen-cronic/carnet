import FirebaseCore
import Foundation

/// Which Firebase project the app talks to.
///
/// Release builds always use the bundled `GoogleService-Info.plist`. Debug builds can be pointed at a
/// second Firebase project (used to generate content) with the launch argument `-firebaseConfig <name>`:
/// the app then loads `GoogleService-Info-<name>.plist` from its own Documents folder. That file is
/// copied in by hand on a test device or Simulator; it is never in the repository or the app bundle.
enum FirebaseSetup {
  enum Choice: Equatable {
    /// The `GoogleService-Info.plist` shipped in the app.
    case bundled
    /// A config file named on the command line (Debug only).
    case file(URL)
    /// A config file was asked for but can't be used, so the bundled one is used instead.
    case fallback(reason: String)
  }

  static let argument = "-firebaseConfig"

  #if DEBUG
    static let overridesAllowed = true
  #else
    static let overridesAllowed = false
  #endif

  /// File name for a named config: `quota` → `GoogleService-Info-quota.plist`.
  static func fileName(for name: String) -> String { "GoogleService-Info-\(name).plist" }

  /// Decides which config to use. Pure, so both build types can be tested from one test run.
  static func choose(
    arguments: [String],
    documents: URL?,
    allowOverride: Bool = overridesAllowed,
    fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
  ) -> Choice {
    guard allowOverride, let i = arguments.firstIndex(of: argument) else { return .bundled }
    guard arguments.indices.contains(i + 1) else { return .fallback(reason: "no config name after \(argument)") }
    let name = arguments[i + 1]
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
    guard !name.isEmpty, name.unicodeScalars.allSatisfy(allowed.contains) else {
      return .fallback(reason: "config name must be letters, digits, - or _")
    }
    guard let documents else { return .fallback(reason: "no Documents folder") }
    let url = documents.appendingPathComponent(fileName(for: name))
    guard fileExists(url.path) else { return .fallback(reason: "\(url.lastPathComponent) is not in Documents") }
    return .file(url)
  }

  /// Configures the default Firebase app and returns what was used. Call once, at launch.
  @discardableResult
  static func configure(arguments: [String] = ProcessInfo.processInfo.arguments) -> Choice {
    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
    var choice = choose(arguments: arguments, documents: documents)
    if case let .file(url) = choice {
      if let options = FirebaseOptions(contentsOfFile: url.path), options.projectID != nil {
        FirebaseApp.configure(options: options)
      } else {
        choice = .fallback(reason: "\(url.lastPathComponent) is not a Firebase config")
        FirebaseApp.configure()
      }
    } else {
      FirebaseApp.configure()
    }
    if choice != .bundled { print("[firebase] \(describe(choice)); project \(currentProjectID ?? "none")") }
    return choice
  }

  /// The project the default app is configured for (recorded with everything generated in the cloud).
  static var currentProjectID: String? { FirebaseApp.app()?.options.projectID }

  static func describe(_ choice: Choice) -> String {
    switch choice {
    case .bundled: "bundled config"
    case let .file(url): "config from \(url.lastPathComponent)"
    case let .fallback(reason): "bundled config (\(reason))"
    }
  }
}

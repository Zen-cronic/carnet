import Foundation
import Testing

/// File sharing opens the app's Documents folder in Finder and the Files app. It is for copying test
/// exports off a Debug build, so the keys must stay inside the Debug-only block of Info.plist.
struct InfoPlistTests {
  private var ios: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent() }

  @Test func fileSharingIsOnlyInTheDebugBlock() throws {
    let plist = try String(contentsOf: ios.appendingPathComponent("Carnet/Info.plist"), encoding: .utf8)
    let open = try #require(plist.range(of: "#if CARNET_FILE_SHARING"))
    let close = try #require(plist.range(of: "#endif", range: open.upperBound ..< plist.endIndex))
    let block = plist[open.upperBound ..< close.lowerBound]
    let outside = plist[..<open.lowerBound] + plist[close.upperBound...]
    for key in ["UIFileSharingEnabled", "LSSupportsOpeningDocumentsInPlace"] {
      #expect(block.contains(key))
      #expect(!outside.contains(key))
    }
  }

  @Test func onlyDebugDefinesTheFileSharingFlag() throws {
    let spec = try String(contentsOf: ios.appendingPathComponent("project.yml"), encoding: .utf8)
    #expect(spec.components(separatedBy: "CARNET_FILE_SHARING=1").count == 2)
    let debug = try #require(spec.range(of: "        Debug:\n          INFOPLIST_PREPROCESSOR_DEFINITIONS: CARNET_FILE_SHARING=1"))
    #expect(!debug.isEmpty)
    #expect(spec.contains("INFOPLIST_PREPROCESS: true"))
  }
}

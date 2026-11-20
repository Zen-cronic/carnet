import SwiftUI

/// Which Firebase project a pack's cloud calls went through, from its manifest. Plain text, so it takes
/// the style of the details block it sits in.
struct ProjectLine: View {
  let writer: WriterProvenance

  nonisolated static func text(for writer: WriterProvenance) -> String? {
    writer.project.map { "Made through Firebase project \($0)" }
  }

  var body: some View {
    if let text = Self.text(for: writer) {
      Text(text).accessibilityIdentifier("projectLine")
    }
  }
}

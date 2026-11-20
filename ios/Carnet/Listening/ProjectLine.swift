import SwiftUI

/// Which Firebase project a pack's cloud calls went through, from its manifest.
struct ProjectLine: View {
  let writer: WriterProvenance

  static func text(for writer: WriterProvenance) -> String? {
    writer.project.map { "Made through Firebase project \($0)" }
  }

  var body: some View {
    if let text = Self.text(for: writer) {
      Label(text, systemImage: "server.rack")
        .font(.caption2)
        .foregroundStyle(Theme.muted)
        .accessibilityIdentifier("projectLine")
    }
  }
}

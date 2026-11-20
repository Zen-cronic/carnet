import SwiftUI

/// Where a pack's cloud calls ran, for the details block. The manifest keeps the Firebase project ID as
/// internal provenance; people see only the service, never the ID. Plain text, so it takes the style of
/// the details block it sits in.
struct ProjectLine: View {
  let writer: WriterProvenance

  nonisolated static let madeInCloud = "Made in the cloud with Firebase AI Logic"

  /// The line for packs whose manifest records the project; nil for packs saved before that.
  nonisolated static func text(for writer: WriterProvenance) -> String? {
    writer.project == nil ? nil : madeInCloud
  }

  var body: some View {
    if let text = Self.text(for: writer) {
      Text(text).accessibilityIdentifier("projectLine")
    }
  }
}

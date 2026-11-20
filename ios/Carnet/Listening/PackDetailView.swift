import SwiftUI

struct PackDetailView: View {
  let pack: ListeningPack
  let store: PackStore

  private var voiceName: String? { pack.scenes.compactMap(\.audio).first?.voiceName }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        VStack(alignment: .leading, spacing: 6) {
          if let week = pack.weekSubtitle {
            Text(week)
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(Theme.muted)
          }
          Text(pack.summary)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.ink)
          Label("Made in the cloud, plays offline", systemImage: "icloud.and.arrow.down")
            .font(.subheadline)
            .foregroundStyle(Theme.muted)
            .accessibilityIdentifier("madeInCloudChip")
        }
        .padding(.top, 8)

        NotebookPage(margin: false) {
          VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(pack.scenes.enumerated()), id: \.element.id) { n, scene in
              NavigationLink(value: ListenRoute.scene(pack.id, scene.id)) {
                HStack(spacing: 12) {
                  Image(systemName: SceneView.icon(for: scene.kind))
                    .font(.body.weight(.semibold))
                    .frame(width: 28)
                    .foregroundStyle(Theme.ink)
                  VStack(alignment: .leading, spacing: 2) {
                    Text(scene.title)
                      .font(Theme.display(18, weight: 750, relativeTo: .body))
                      .foregroundStyle(Theme.ink)
                      .multilineTextAlignment(.leading)
                    Text(scene.audio.map { "\(SceneView.clock($0.seconds)), \(scene.questions.count) questions" } ?? "Transcript only, \(scene.questions.count) questions")
                      .font(.caption.monospacedDigit())
                      .foregroundStyle(Theme.muted)
                  }
                  Spacer(minLength: 0)
                  Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.muted)
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .overlay(alignment: .top) {
                if n > 0 { Rectangle().fill(Theme.ruling).frame(height: 1).padding(.leading, 40) }
              }
            }
          }
          .padding(.vertical, -6)
        }

        VStack(alignment: .leading, spacing: 4) {
          Text("Details")
            .font(.caption.weight(.bold))
            .foregroundStyle(Theme.muted)
            .textCase(.uppercase)
          if let voiceName {
            Text("Voice: \(ListeningPack.voiceLabel(name: voiceName, languageCode: pack.voice.languageCode))\(pack.voice.usedLocaleFallback ? " (Canadian French was unavailable)" : "")")
          }
          Text(pack.modelsLine)
            .accessibilityIdentifier("writerBadge")
          ProjectLine(writer: pack.writer)
          if pack.writer.attempts.count > 1 {
            ForEach(Array(pack.writer.attempts.enumerated()), id: \.offset) { _, a in
              Text("\(a.model): \(a.outcome), \(Self.seconds(a.milliseconds))")
            }
            .accessibilityIdentifier("attempts")
          }
          if pack.checks.total > 0 {
            Text("Code removed \(pack.checks.total) item\(pack.checks.total == 1 ? "" : "s") the model got wrong (\(Self.checkSummary(pack.checks))).")
          }
        }
        .font(.caption)
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
      }
      .padding(.horizontal, 16)
    }
    .contentMargins(.bottom, Theme.tabBarClearance, for: .scrollContent)
    .background(Theme.desk.ignoresSafeArea())
    .navigationTitle(pack.displayTitle)
    .navigationBarTitleDisplayMode(.inline)
  }

  static func seconds(_ ms: Int) -> String { String(format: "%.1f s", Double(ms) / 1000) }

  static func checkSummary(_ c: PackChecks) -> String {
    var parts: [String] = []
    if c.keyLinesDropped > 0 { parts.append("\(c.keyLinesDropped) misquoted line\(c.keyLinesDropped == 1 ? "" : "s")") }
    if c.questionsDropped > 0 { parts.append("\(c.questionsDropped) malformed question\(c.questionsDropped == 1 ? "" : "s")") }
    if c.scenesDropped > 0 { parts.append("\(c.scenesDropped) empty scene\(c.scenesDropped == 1 ? "" : "s")") }
    return parts.joined(separator: ", ")
  }
}

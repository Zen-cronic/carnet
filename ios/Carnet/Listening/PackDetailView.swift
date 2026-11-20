import SwiftUI

struct PackDetailView: View {
  let pack: ListeningPack
  let store: PackStore

  var body: some View {
    List {
      Section {
        MadeInCloudChip()
        WriterBadge(writer: pack.writer)
        ProjectLine(writer: pack.writer)
        LabeledContent("Voice", value: "\(pack.voice.model), \(pack.voice.languageCode)\(pack.voice.usedLocaleFallback ? " (\(pack.voice.requestedLanguageCode) unavailable)" : "")")
          .font(.footnote)
        if pack.writer.attempts.count > 1 {
          VStack(alignment: .leading, spacing: 2) {
            Text("Cloud attempts").font(.footnote.weight(.semibold))
            ForEach(Array(pack.writer.attempts.enumerated()), id: \.offset) { _, a in
              Text("\(a.model): \(a.outcome), \(Self.seconds(a.milliseconds))").font(.caption.monospaced())
            }
          }
          .accessibilityIdentifier("attempts")
        }
        if pack.checks.total > 0 {
          Label("Code removed \(pack.checks.total) item\(pack.checks.total == 1 ? "" : "s") the model got wrong (\(Self.checkSummary(pack.checks)))",
                systemImage: "checkmark.shield")
            .font(.caption).foregroundStyle(Theme.muted)
        }
      }
      .listRowBackground(Theme.page)
      Section("Scenes") {
        ForEach(pack.scenes) { scene in
          NavigationLink(value: ListenRoute.scene(pack.id, scene.id)) {
            HStack(spacing: 12) {
              Image(systemName: SceneView.icon(for: scene.kind))
                .frame(width: 28)
                .foregroundStyle(Theme.pen)
              VStack(alignment: .leading, spacing: 2) {
                Text(scene.title).font(Theme.display(17, weight: 750, relativeTo: .body)).foregroundStyle(Theme.ink)
                Text(scene.audio.map { "\(Int($0.seconds.rounded())) s, \(scene.questions.count) questions" } ?? "Transcript only, \(scene.questions.count) questions")
                  .font(.caption).foregroundStyle(Theme.muted)
              }
            }
          }
        }
      }
      .listRowBackground(Theme.page)
    }
    .scrollContentBackground(.hidden)
    .background(Theme.desk)
    .contentMargins(.bottom, 96, for: .scrollContent)
    .navigationTitle(pack.title)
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

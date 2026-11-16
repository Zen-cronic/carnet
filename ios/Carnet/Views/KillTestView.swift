import SwiftUI

/// Measures the on-device model on the bundled eval sentences, tools off then on,
/// and exports the raw results as JSON (Files app, Finder, or the share sheet).
struct KillTestView: View {
  @State private var runner = KillTestRunner()

  var body: some View {
    List {
      Section {
        LabeledContent("On-device model", value: SentenceChecker.onDeviceAvailability)
        LabeledContent("Device", value: KillTestRunner.deviceDescription)
      }
      Section {
        Button(runner.isRunning ? "Running…" : "Run 20 sentences, tools off then on") {
          Task { await runner.run() }
        }
        .disabled(runner.isRunning)
        .accessibilityIdentifier("runKillTest")
        if runner.progress.total > 0 {
          ProgressView(value: Double(runner.progress.done), total: Double(runner.progress.total))
        }
        Text(runner.status).font(.footnote).accessibilityIdentifier("killTestStatus")
        ForEach(runner.summary, id: \.self) { Text($0).font(.footnote.monospaced()) }
      }
      if let url = runner.lastExportURL {
        Section("Results") {
          ShareLink(item: url) {
            Label("Share \(url.lastPathComponent)", systemImage: "square.and.arrow.up")
          }
          .accessibilityIdentifier("shareResults")
          Text("Also in the Files app: On My iPhone › Carnet.").font(.footnote).foregroundStyle(.secondary)
        }
      }
    }
    .navigationTitle("Measure")
    .task {
      #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-autorunKillTest") {
          await runner.run()
        }
      #endif
    }
  }
}

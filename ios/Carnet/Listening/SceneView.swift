import AVFoundation
import Observation
import SwiftUI

/// Plays one scene, asks its questions (graded in code), and explains any line on the phone.
struct SceneView: View {
  let pack: ListeningPack
  let scene: ListeningScene
  let store: PackStore

  @State private var player = ScenePlayer()
  @State private var picks: [Int: Int] = [:]
  @State private var showTranscript = false
  @State private var explaining: ExplainRequest?
  @State private var detent: PresentationDetent = .medium

  var body: some View {
    ScrollViewReader { scroller in
    List {
      Section {
        Text(scene.situation).font(.callout).foregroundStyle(Theme.ink)
        Text(scene.speaker).font(.caption).foregroundStyle(Theme.muted)
        playerRow
      }
      .listRowBackground(Theme.page)

      Section("Questions") {
        ForEach(Array(scene.questions.enumerated()), id: \.offset) { qi, q in
          QuestionBlock(question: q, picked: picks[qi]) { picks[qi] = $0 }
        }
        if allAnswered {
          let right = scene.questions.indices.filter { picks[$0] == scene.questions[$0].answer }.count
          HStack(alignment: .bottom) {
            Text("\(right) of \(scene.questions.count) right")
              .font(Theme.display(22, relativeTo: .headline))
              .foregroundStyle(Theme.ink)
              .accessibilityIdentifier("sceneScore")
            Spacer(minLength: 0)
            // The same ink drop as the Write tab: pleased with a full score, pen raised at a miss.
            Goutte(mood: right == scene.questions.count ? .happy : .spotted)
              .frame(width: 58)
          }
          .id("score")
        }
      }
      .listRowBackground(Theme.page)

      if allAnswered || showTranscript {
        Section {
          ForEach(scene.keyLines) { line in
            LineRow(text: line.text, gloss: line.gloss) { explaining = ExplainRequest(line: line.text, gloss: line.gloss) }
          }
        } header: {
          Text("Lines people miss")
        } footer: {
          Text("Explanations run on this phone with Apple's model. A dictionary checks every grammar fact.")
        }
        .listRowBackground(Theme.page)
      }

      Section {
        Button(showTranscript ? "Hide transcript" : "Show transcript") { showTranscript.toggle() }
          .accessibilityIdentifier("transcriptToggle")
        if showTranscript {
          ForEach(scene.sentences, id: \.self) { sentence in
            LineRow(text: sentence, gloss: nil) { explaining = ExplainRequest(line: sentence, gloss: nil) }
          }
        }
      }
      .listRowBackground(Theme.page)
    }
    .scrollContentBackground(.hidden)
    .background(Theme.desk)
    .tint(Theme.pen)
    .contentMargins(.bottom, 96, for: .scrollContent)
    .navigationTitle(scene.title)
    .navigationBarTitleDisplayMode(.inline)
    .sheet(item: $explaining) { request in
      LineExplainSheet(line: request.line, gloss: request.gloss, scene: scene)
        .presentationDetents([.medium, .large], selection: $detent)
    }
    .onAppear {
      player.load(store.audioURL(for: scene, in: pack))
      #if DEBUG
        debugLaunch()
        // Screenshots of the graded score: -listenScrollTo score.
        if let target = UserDefaults.standard.string(forKey: "listenScrollTo") {
          Task {
            try? await Task.sleep(for: .seconds(1))
            scroller.scrollTo(target, anchor: .center)
          }
        }
      #endif
    }
    }
    .onDisappear { player.stop() }
  }

  private var allAnswered: Bool { picks.count == scene.questions.count }

  @ViewBuilder private var playerRow: some View {
    if player.isLoaded {
      HStack(spacing: 14) {
        Button {
          player.toggle()
        } label: {
          Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
            .font(.system(size: 44))
            .foregroundStyle(Theme.action)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
        .accessibilityIdentifier("playButton")
        VStack(alignment: .leading, spacing: 4) {
          ProgressView(value: player.progress)
          HStack {
            Text("\(Self.clock(player.currentTime)) / \(Self.clock(player.duration))")
            Spacer()
            if let audio = scene.audio {
              Text("\(audio.voiceName), \(audio.languageCode)")
            }
          }
          .font(.caption.monospacedDigit())
          .foregroundStyle(Theme.muted)
        }
        Button {
          player.replay(seconds: 5)
        } label: {
          Image(systemName: "gobackward.5")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back 5 seconds")
      }
      .padding(.vertical, 4)
    } else {
      Label("No audio for this scene. Read the transcript instead.", systemImage: "speaker.slash")
        .font(.footnote).foregroundStyle(Theme.muted)
    }
  }

  static func clock(_ t: TimeInterval) -> String {
    let s = Int(t.rounded(.down))
    return String(format: "%d:%02d", s / 60, s % 60)
  }

  static func icon(for kind: String) -> String {
    switch kind.lowercased() {
    case "metro": "tram.fill"
    case "cafe": "cup.and.saucer.fill"
    case "voicemail": "recordingtape"
    case "clinic": "cross.case.fill"
    case "meeting": "person.3.fill"
    case "weather": "cloud.snow.fill"
    case "pharmacy": "pills.fill"
    case "school": "backpack.fill"
    default: "waveform"
    }
  }

  #if DEBUG
    /// `-listenAnswers 1,0` picks answers; `-listenTranscript YES` opens the transcript;
    /// `-listenExplain 0` explains that key line.
    private func debugLaunch() {
      let d = UserDefaults.standard
      if let answers = d.string(forKey: "listenAnswers") {
        for (i, a) in answers.split(separator: ",").compactMap({ Int($0) }).enumerated() where i < scene.questions.count {
          picks[i] = a
        }
      }
      if d.bool(forKey: "listenTranscript") { showTranscript = true }
      if let n = d.string(forKey: "listenExplain").flatMap(Int.init), scene.keyLines.indices.contains(n) {
        explaining = ExplainRequest(line: scene.keyLines[n].text, gloss: scene.keyLines[n].gloss)
        if d.bool(forKey: "listenExplainLarge") { detent = .large }
      }
    }
  #endif
}

struct ExplainRequest: Identifiable {
  let line: String
  let gloss: String?
  var id: String { line }
}

struct QuestionBlock: View {
  let question: ComprehensionQuestion
  let picked: Int?
  let pick: (Int) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(question.prompt).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
      ForEach(Array(question.choices.enumerated()), id: \.offset) { i, choice in
        Button {
          if picked == nil { pick(i) }
        } label: {
          HStack(alignment: .top) {
            Text(["A", "B", "C", "D", "E"][min(i, 4)]).font(.callout.monospaced().weight(.bold))
            // Marked like a teacher would: a tick on the right answer, a red line through a wrong pick.
            Text(choice).frame(maxWidth: .infinity, alignment: .leading)
              .strikethrough(picked == i && i != question.answer, color: Theme.pen)
            if let picked {
              if i == picked {
                Text("Your answer").font(.caption.weight(.bold)).foregroundStyle(Theme.muted)
              }
              if i == question.answer {
                Image(systemName: "checkmark").font(.body.weight(.black)).foregroundStyle(Theme.ink)
              } else if i == picked {
                Image(systemName: "xmark").font(.body.weight(.bold)).foregroundStyle(Theme.pen)
              }
            }
          }
          .foregroundStyle(Theme.ink)
          .padding(8)
          .background(background(for: i), in: RoundedRectangle(cornerRadius: 8))
          .overlay { if picked != nil, i == question.answer { RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.ink, lineWidth: 1.5) } }
        }
        .buttonStyle(.plain)
        // Answered choices stay readable (no disabled dimming); the tap is ignored once picked.
        .allowsHitTesting(picked == nil)
      }
      if picked != nil {
        Text(question.why).font(.caption).foregroundStyle(Theme.muted)
      }
    }
    .padding(.vertical, 4)
  }

  private func background(for i: Int) -> Color {
    guard picked != nil else { return Theme.desk }
    if i == question.answer { return Theme.page }
    return Theme.desk.opacity(0.6)
  }
}

struct LineRow: View {
  let text: String
  let gloss: String?
  let explain: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(text).font(.body).foregroundStyle(Theme.ink)
      if let gloss { Text(gloss).font(.caption).foregroundStyle(Theme.muted) }
      Button(action: explain) {
        Label("Explain this line", systemImage: "text.magnifyingglass")
          .font(.caption.weight(.semibold))
      }
      .buttonStyle(.borderless)
      .accessibilityIdentifier("explainLine")
    }
    .padding(.vertical, 2)
  }
}

/// AVAudioPlayer with the state the screen needs. Plays from the pack folder; no network.
@MainActor
@Observable
final class ScenePlayer {
  private(set) var isLoaded = false
  private(set) var isPlaying = false
  private(set) var currentTime: TimeInterval = 0
  private(set) var duration: TimeInterval = 0
  private var player: AVAudioPlayer?
  private var timer: Timer?

  var progress: Double { duration > 0 ? min(1, currentTime / duration) : 0 }

  func load(_ url: URL?) {
    guard let url, let p = try? AVAudioPlayer(contentsOf: url) else { isLoaded = false; return }
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
    p.prepareToPlay()
    player = p
    duration = p.duration
    isLoaded = true
  }

  func toggle() {
    guard let player else { return }
    if player.isPlaying {
      player.pause()
      isPlaying = false
      timer?.invalidate()
    } else {
      try? AVAudioSession.sharedInstance().setActive(true)
      player.play()
      isPlaying = true
      timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
        Task { @MainActor in self?.tick() }
      }
    }
  }

  func replay(seconds: TimeInterval) {
    guard let player else { return }
    player.currentTime = max(0, player.currentTime - seconds)
    currentTime = player.currentTime
  }

  func stop() {
    player?.stop()
    timer?.invalidate()
    isPlaying = false
  }

  private func tick() {
    guard let player else { return }
    currentTime = player.currentTime
    if !player.isPlaying {
      isPlaying = false
      timer?.invalidate()
      if currentTime == 0 { currentTime = duration }
    }
  }
}

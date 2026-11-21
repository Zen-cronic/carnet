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
  @State private var detent: PresentationDetent = .large

  var body: some View {
    ScrollViewReader { scroller in
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          NotebookPage {
            VStack(alignment: .leading, spacing: 10) {
              Text(scene.situation)
                .font(.callout)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
              Text(scene.speaker)
                .font(.caption)
                .foregroundStyle(Theme.muted)
              playerRow
            }
          }
          .padding(.top, 8)

          sectionTitle("Questions")
          ForEach(Array(scene.questions.enumerated()), id: \.offset) { qi, q in
            NotebookPage {
              QuestionBlock(question: q, picked: picks[qi]) { pick(qi, $0) }
            }
            .id("q\(qi)")
          }
          if allAnswered {
            let right = scene.questions.indices.filter { picks[$0] == scene.questions[$0].answer }.count
            HStack(alignment: .bottom) {
              Text("\(right) of \(scene.questions.count) right")
                .font(Theme.display(30, relativeTo: .title))
                .foregroundStyle(Theme.ink)
                .accessibilityIdentifier("sceneScore")
                .padding(.bottom, 10)
              Spacer(minLength: 0)
              // The same mascot as the Write tab: pleased with a full score, pen raised at a miss.
              Mascot(mood: right == scene.questions.count ? .happy : .spotted)
                .frame(width: 84)
            }
            .id("score")
          }

          if allAnswered || showTranscript {
            sectionTitle("Lines people miss")
            NotebookPage(margin: false) {
              VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(scene.keyLines.enumerated()), id: \.element.id) { n, line in
                  LineRow(text: line.text, gloss: line.gloss) { explaining = ExplainRequest(line: line.text, gloss: line.gloss) }
                    .padding(.vertical, 12)
                    .overlay(alignment: .top) { if n > 0 { Rectangle().fill(Theme.ruling).frame(height: 1) } }
                }
              }
              .padding(.vertical, -6)
            }
            .id("lines")
            Text("Explanations run on this iPhone with Apple's model. Grammar facts in them are checked against a French dictionary.")
              .font(.caption)
              .foregroundStyle(Theme.muted)
              .fixedSize(horizontal: false, vertical: true)
          }

          Button(showTranscript ? "Hide transcript" : "Show transcript") { showTranscript.toggle() }
            .buttonStyle(OutlinePillStyle())
            .accessibilityIdentifier("transcriptToggle")
          if showTranscript {
            NotebookPage(margin: false) {
              VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(scene.sentences.enumerated()), id: \.offset) { n, sentence in
                  LineRow(text: sentence, gloss: nil) { explaining = ExplainRequest(line: sentence, gloss: nil) }
                    .padding(.vertical, 12)
                    .overlay(alignment: .top) { if n > 0 { Rectangle().fill(Theme.ruling).frame(height: 1) } }
                }
              }
              .padding(.vertical, -6)
            }
          }
        }
        .padding(.horizontal, 16)
      }
      .contentMargins(.bottom, Theme.tabBarClearance, for: .scrollContent)
      .background(Theme.desk.ignoresSafeArea())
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

  private func sectionTitle(_ text: String) -> some View {
    Text(text)
      .font(Theme.display(20, weight: 800, relativeTo: .title3))
      .foregroundStyle(Theme.ink)
      .accessibilityAddTraits(.isHeader)
      .padding(.top, 6)
  }

  private var allAnswered: Bool { picks.count == scene.questions.count }

  /// Grades a pick in code; a wrong one goes into the notebook with the right answer.
  private func pick(_ question: Int, _ choice: Int) {
    guard picks[question] == nil else { return }
    picks[question] = choice
    let q = scene.questions[question]
    guard choice != q.answer, q.choices.indices.contains(choice), q.choices.indices.contains(q.answer) else { return }
    MistakeLedger.shared.note(LedgerMapping.missedQuestion(prompt: q.prompt, picked: q.choices[choice], answer: q.choices[q.answer]))
  }

  @ViewBuilder private var playerRow: some View {
    if player.isLoaded {
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 14) {
          Button {
            player.toggle()
          } label: {
            Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
              .font(.system(size: 46))
              .foregroundStyle(Theme.ink)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
          .accessibilityIdentifier("playButton")
          VStack(alignment: .leading, spacing: 4) {
            ProgressView(value: player.progress)
              .tint(Theme.ink)
            Text("\(Self.clock(player.currentTime)) / \(Self.clock(scene.audio?.seconds ?? player.duration))")
              .font(.caption.monospacedDigit())
              .foregroundStyle(Theme.muted)
          }
          Button {
            player.replay(seconds: 5)
          } label: {
            Image(systemName: "gobackward.5")
              .font(.title3.weight(.semibold))
              .foregroundStyle(Theme.ink)
              .frame(width: 44, height: 44)
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Back 5 seconds")
        }
        if let audio = scene.audio {
          Text("Voice: \(ListeningPack.voiceLabel(name: audio.voiceName, languageCode: audio.languageCode))")
            .font(.caption)
            .foregroundStyle(Theme.muted)
        }
      }
      .padding(.top, 4)
    } else {
      Label("No audio for this scene. Read the transcript instead.", systemImage: "speaker.slash")
        .font(.footnote).foregroundStyle(Theme.muted)
    }
  }

  /// "0:24", rounded to the nearest second, for the scene list and the player alike.
  static func clock(_ t: TimeInterval) -> String {
    let s = Int(t.rounded())
    return String(format: "%d:%02d", s / 60, s % 60)
  }

  /// The symbol for a scene kind, drawn in ink. Every kind a theme or the default set can ask for has one;
  /// `fallbackIcon` is only for a kind the writer made up.
  nonisolated static func icon(for kind: String) -> String {
    switch kind.lowercased() {
    case "metro": "tram.fill"
    case "train": "tram.fill"
    case "bus": "bus.fill"
    case "cafe": "cup.and.saucer.fill"
    case "restaurant": "fork.knife"
    case "store": "cart.fill"
    case "event": "ticket.fill"
    case "voicemail": "recordingtape"
    case "clinic": "cross.case.fill"
    case "salon": "scissors"
    case "meeting": "person.3.fill"
    case "office": "building.2.fill"
    case "weather": "cloud.snow.fill"
    case "pharmacy": "pills.fill"
    case "school": "backpack.fill"
    default: fallbackIcon
    }
  }

  nonisolated static let fallbackIcon = "waveform"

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
      Text(question.prompt)
        .font(.body.weight(.semibold))
        .foregroundStyle(Theme.ink)
        .fixedSize(horizontal: false, vertical: true)
      ForEach(Array(question.choices.enumerated()), id: \.offset) { i, choice in
        if picked == nil {
          // Before an answer, each choice is a button.
          Button {
            pick(i)
          } label: {
            choiceRow(i, choice)
              .padding(.horizontal, 10)
              .padding(.vertical, 9)
              .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.ink.opacity(0.3), lineWidth: 1))
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
        } else {
          // After it, marked like a teacher would: an ink tick on the right answer, red through a wrong pick.
          choiceRow(i, choice)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .accessibilityElement(children: .combine)
        }
      }
      if picked != nil {
        Text(question.why)
          .font(.footnote)
          .foregroundStyle(Theme.muted)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.top, 2)
      }
    }
  }

  private func choiceRow(_ i: Int, _ choice: String) -> some View {
    let isAnswer = i == question.answer
    let isWrongPick = picked == i && !isAnswer
    return HStack(alignment: .firstTextBaseline, spacing: 10) {
      Text(["A", "B", "C", "D", "E"][min(i, 4)])
        .font(.callout.monospaced().weight(.bold))
        .foregroundStyle(picked == nil || isAnswer ? Theme.ink : Theme.muted)
      VStack(alignment: .leading, spacing: 2) {
        Text(choice)
          .font(picked != nil && isAnswer ? .body.weight(.semibold) : .body)
          .foregroundStyle(picked == nil || isAnswer ? Theme.ink : Theme.muted)
          .strikethrough(isWrongPick, color: Theme.pen)
          .fixedSize(horizontal: false, vertical: true)
        if picked == i {
          Text("Your answer").font(.caption.weight(.bold)).foregroundStyle(Theme.muted)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if picked != nil {
        if isAnswer {
          Image(systemName: "checkmark").font(.body.weight(.black)).foregroundStyle(Theme.ink)
            .accessibilityLabel("Right answer")
        } else if isWrongPick {
          Image(systemName: "xmark").font(.body.weight(.bold)).foregroundStyle(Theme.pen)
            .accessibilityLabel("Wrong")
        }
      }
    }
  }
}

struct LineRow: View {
  let text: String
  let gloss: String?
  let explain: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(text).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
        .fixedSize(horizontal: false, vertical: true)
      if let gloss {
        Text(gloss).font(.footnote).foregroundStyle(Theme.muted)
          .fixedSize(horizontal: false, vertical: true)
      }
      Button(action: explain) {
        Label("Explain this line", systemImage: "text.magnifyingglass")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(Theme.ink)
          .padding(.horizontal, 12)
          .padding(.vertical, 6)
          .overlay(Capsule().strokeBorder(Theme.ink.opacity(0.6), lineWidth: 1))
          .contentShape(Capsule())
      }
      .buttonStyle(.plain)
      .padding(.top, 2)
      .accessibilityIdentifier("explainLine")
    }
    .frame(maxWidth: .infinity, alignment: .leading)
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

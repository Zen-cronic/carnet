import Foundation
import Testing
@testable import Carnet

/// Situations stay in daily life: no family members, no deaths. English for the briefs, French for transcripts
/// (kept apart because some English words are ordinary French ones, like "son").
let offTopicEnglish = [
  "parent", "parents", "mother", "father", "child", "children", "kid", "kids", "daughter", "son", "wife", "husband",
  "family", "funeral", "death", "died", "baby", "daycare", "grandmother", "grandfather",
]
let offTopicFrench = [
  "mère", "père", "enfant", "enfants", "fils", "fille", "famille", "décès", "funérailles", "mort", "morte",
  "bébé", "garderie", "grand-mère", "grand-père", "mari",
]

func offTopic(_ text: String, words list: [String]) -> [String] {
  let words = Set(text.lowercased().components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "-")).inverted))
  return list.filter(words.contains)
}

@Suite("Listening pack: themes and provenance")
struct PackThemeTests {
  func tempStore() -> PackStore {
    PackStore(root: FileManager.default.temporaryDirectory.appendingPathComponent("packs-\(UUID().uuidString)/ListeningPacks"))
  }

  @Test func themesAreDistinctAndFull() {
    #expect(Set(PackTheme.all.map(\.id)).count == PackTheme.all.count)
    for theme in PackTheme.all {
      #expect(theme.situations.count >= PackBuilder.defaultSceneCount, "\(theme.id)")
      #expect(PackTheme.named(theme.id) == theme)
    }
  }

  @Test func themeSituationsStayInDailyLife() {
    for theme in PackTheme.all {
      for s in theme.situations { #expect(offTopic(s.brief, words: offTopicEnglish).isEmpty, "\(theme.id): \(s.brief)") }
    }
    for s in SceneDraft.situations { #expect(offTopic(s.brief, words: offTopicEnglish).isEmpty, "default: \(s.brief)") }
  }

  /// Scenes are framed as everyday Canadian French, set across francophone Canada, not in one province.
  @Test func promptsFrameCanadianFrench() {
    let briefs = (SceneDraft.situations + PackTheme.all.flatMap(\.situations)).map(\.brief)
    for text in [SceneDraft.instructions, LineExplainer.instructions] + briefs {
      for word in ["Québec", "Quebec", "Montréal", "Montreal"] { #expect(!text.contains(word), "\(word) in: \(text)") }
    }
    #expect(SceneDraft.instructions.contains("Canadian French"))
    for place in ["Ottawa", "Moncton", "Sudbury", "Saint-Boniface"] { #expect(SceneDraft.instructions.contains(place)) }
  }

  /// The shipped packs' titles, scene set-ups, speakers and glosses don't advertise one city or province.
  /// (A transcript may still name a place; the audio is left as it was recorded.)
  @Test func bundledPackLabelsStayCanadian() throws {
    guard let root = PackStore.bundledSeedRoot else { return }
    let packs = PackStore(root: root).list()
    #expect(!packs.isEmpty)
    for pack in packs {
      let labels = [pack.title] + pack.scenes.flatMap { [$0.title, $0.situation, $0.speaker] + $0.keyLines.map(\.gloss) }
      for text in labels {
        for word in ["Québec", "Quebec", "Montréal", "Montreal", "STM", "RAMQ"] { #expect(!text.contains(word), "\(pack.id): \(text)") }
      }
    }
  }

  @Test func themedPromptListsTheThemesSituations() {
    let theme = PackTheme.workAndAppointments
    let prompt = SceneDraft.prompt(sceneCount: 6, week: "week of November 20, 2026", theme: theme)
    #expect(prompt.contains(theme.summary))
    for s in theme.situations { #expect(prompt.contains(s.brief)) }
    #expect(!prompt.contains(SceneDraft.situations[0].brief))
    // No theme: the default set, as before.
    #expect(SceneDraft.prompt(sceneCount: 6, week: "w").contains(SceneDraft.situations[0].brief))
  }

  @Test func aThemedPackRecordsItsThemeAndProject() async throws {
    let store = tempStore()
    defer { try? FileManager.default.removeItem(at: store.root.deletingLastPathComponent()) }
    let writer = Script<String>([.success(sampleDraftJSON)])
    let speech = Script<Data>([.success(toneWAV())])
    var b = PackBuilder(writer: FakeWriter(script: writer), speech: FakeSpeech(script: speech), store: store, clock: NoSleep())
    b.theme = .classAndTransit
    b.project = "second-project-test"
    let pack = try await b.build()
    #expect(pack.id.hasSuffix("-class-transit"))
    #expect(pack.theme == "class-transit")
    #expect(pack.writer.project == "second-project-test")
    let loaded = try store.load(id: pack.id)
    #expect(loaded.theme == "class-transit")
    #expect(loaded.writer.project == "second-project-test")
    #expect(loaded.themeName == "Class and transit")
    // People see the service, never the project ID; the ID stays in the manifest.
    #expect(ProjectLine.text(for: loaded.writer) == "Made in the cloud with Firebase AI Logic")
    #expect(!(ProjectLine.text(for: loaded.writer) ?? "").contains("second-project-test"))
  }

  /// A themed pack is named by its theme with the week under it; a pack on the default set keeps the week.
  @Test func aThemedPackIsTitledByItsTheme() throws {
    let created = try #require(ISO8601DateFormatter().date(from: "2026-11-20T16:49:00Z"))
    var pack = ListeningPack(format: 1, id: "week-x", title: "A long writer title", createdAt: created,
                             writer: WriterProvenance(model: "m", requestedModel: "m", attempts: []),
                             voice: VoiceProvenance(model: "v", requestedLanguageCode: "fr-CA", languageCode: "fr-CA",
                                                    calls: 0, failures: 0, totalMilliseconds: 0),
                             checks: PackChecks(keyLinesDropped: 0, questionsDropped: 0, scenesDropped: 0, notes: []),
                             scenes: [])
    #expect(pack.displayTitle == pack.shortTitle)
    #expect(pack.displayTitle.hasPrefix("Week of "))
    #expect(pack.weekSubtitle == nil)

    for (id, name) in [("class-transit", "Class and transit"), ("work-appointments", "Work and appointments"),
                       ("errands-friends", "Errands and friends")] {
      pack.theme = id
      #expect(pack.displayTitle == name)
      #expect(pack.weekSubtitle == pack.shortTitle)
    }

    // An unknown theme id falls back to the week, as before.
    pack.theme = "no-such-theme"
    #expect(pack.displayTitle == pack.shortTitle)
    #expect(pack.weekSubtitle == nil)
  }

  /// The bundled packs made the same week have different titles in the list.
  @Test func bundledPacksHaveDistinctTitles() throws {
    guard let root = PackStore.bundledSeedRoot else { return }
    let titles = PackStore(root: root).list().map(\.displayTitle)
    #expect(titles.count > 1)
    #expect(Set(titles).count == titles.count, "\(titles)")
  }

  /// Every scene kind the app can ask for, or has shipped, gets its own icon, not the fallback.
  @Test func everySceneKindHasAnIcon() throws {
    var kinds = Set(SceneDraft.situations.map(\.kind))
    for theme in PackTheme.all { kinds.formUnion(theme.situations.map(\.kind)) }
    if let root = PackStore.bundledSeedRoot {
      let bundled = PackStore(root: root).list().flatMap { $0.scenes.map(\.kind) }
      #expect(!bundled.isEmpty)
      kinds.formUnion(bundled)
    }
    for kind in kinds.sorted() {
      #expect(SceneView.icon(for: kind) != SceneView.fallbackIcon, "no icon for scene kind \(kind)")
    }
    #expect(SceneView.icon(for: "something-new") == SceneView.fallbackIcon)
    #expect(SceneView.icon(for: "store") == "cart.fill")
    #expect(SceneView.icon(for: "Restaurant") == "fork.knife")
  }

  /// When review drops every scene, the error says how many were drafted and why they were dropped.
  @Test func aPackWithNoUsableScenesSaysWhy() async throws {
    let store = tempStore()
    defer { try? FileManager.default.removeItem(at: store.root.deletingLastPathComponent()) }
    let empty = #"{"title":"x","scenes":[{"kind":"cafe","title":"t","situation":"s","speaker":"p","voice":"male","transcript":"Bonjour.","questions":[],"keyLines":[]}]}"#
    let b = PackBuilder(writer: FakeWriter(script: Script<String>([.success(empty)])), speech: FakeSpeech(script: Script<Data>([])),
                        store: store, clock: NoSleep())
    do {
      _ = try await b.build()
      Issue.record("expected no usable scenes")
    } catch let SceneDraft.DecodeError.noScenes(why) {
      #expect(why.hasPrefix("1 drafted"))
      #expect(why.contains("no transcript or no usable question"))
    }
  }

  /// Packs saved before the theme and project were recorded still load.
  @Test func anOlderManifestWithoutThemeOrProjectLoads() throws {
    let json = """
    {"format":1,"id":"week-old","title":"Old","createdAt":"2026-11-18T22:32:00Z",
     "writer":{"model":"gemini-4-hydrogen","requestedModel":"gemini-4-hydrogen","attempts":[]},
     "voice":{"model":"gemini-3.8-flash-tts","requestedLanguageCode":"fr-CA","languageCode":"fr-CA","calls":0,"failures":0,"totalMilliseconds":0},
     "checks":{"keyLinesDropped":0,"questionsDropped":0,"scenesDropped":0,"notes":[]},"scenes":[]}
    """
    let pack = try PackStore.decoder.decode(ListeningPack.self, from: Data(json.utf8))
    #expect(pack.theme == nil)
    #expect(pack.writer.project == nil)
    #expect(ProjectLine.text(for: pack.writer) == nil)
  }

  /// The packs shipped with the app: each names the project that made it, themes don't repeat,
  /// transcripts stay in daily life, and together they stay small.
  @Test func bundledPacksAreLabelledVariedAndSmall() throws {
    guard let root = PackStore.bundledSeedRoot else { return }
    let packs = PackStore(root: root).list()
    #expect(!packs.isEmpty)
    for pack in packs {
      #expect(!(pack.writer.project ?? "").isEmpty, "\(pack.id) has no project")
      if let theme = pack.theme { #expect(PackTheme.named(theme) != nil, "\(pack.id): unknown theme \(theme)") }
      for scene in pack.scenes {
        #expect(offTopic(scene.transcript, words: offTopicFrench).isEmpty, "\(pack.id)/\(scene.id): \(offTopic(scene.transcript, words: offTopicFrench))")
      }
    }
    let themes = packs.compactMap(\.theme)
    #expect(Set(themes).count == themes.count)
    let bytes = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey])?
      .compactMap { ($0 as? URL).flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize } }
      .reduce(0, +) ?? 0
    #expect(bytes <= 6_000_000, "bundled packs are \(bytes) bytes")
  }
}

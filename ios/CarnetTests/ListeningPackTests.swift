import FirebaseAILogic
import Foundation
import Testing
@testable import Carnet

/// A server error shaped like Firebase AI Logic's (`GenerateContentError.internalError` around an
/// NSError in the BackendError domain whose code is the HTTP status).
func backendError(_ code: Int, _ message: String = "") -> any Error {
  let status = [500: "INTERNAL", 503: "UNAVAILABLE", 429: "RESOURCE_EXHAUSTED", 400: "INVALID_ARGUMENT", 403: "PERMISSION_DENIED"][code] ?? "UNKNOWN"
  let ns = NSError(domain: CloudFailure.firebaseErrorDomain, code: code, userInfo: [
    NSLocalizedDescriptionKey: "\(message) (\(CloudFailure.firebaseErrorDomain) - HTTP \(code) \(status))",
  ])
  return GenerateContentError.internalError(underlying: ns)
}

struct NoSleep: ClockSleeping {
  func sleep(for duration: Duration) async throws {}
}

/// Replays a scripted list of results, one per call, and records which model each call asked for.
actor Script<T: Sendable> {
  private var steps: [Result<T, any Error>]
  private(set) var calls: [String] = []
  init(_ steps: [Result<T, any Error>]) { self.steps = steps }
  func next(_ label: String) throws -> T {
    calls.append(label)
    guard !steps.isEmpty else { throw backendError(500, "script exhausted") }
    return try steps.removeFirst().get()
  }
}

let sampleDraftJSON = """
{"title":"Getting around the city","scenes":[
 {"kind":"metro","title":"Green line stopped","situation":"You are on a métro platform.","speaker":"Station announcer","voice":"female",
  "transcript":"Votre attention, s'il vous plaît. Le service est interrompu sur la ligne verte entre Berri-UQAM et Lionel-Groulx. Des autobus remplacent le métro. Le service devrait reprendre vers dix-huit heures.",
  "questions":[{"prompt":"Quelle ligne est interrompue ?","choices":["La ligne orange","La ligne verte","La ligne jaune","La ligne bleue"],"answer":1,"why":"She says « sur la ligne verte »."},
               {"prompt":"Quand le service reprend-il ?","choices":["Vers 16 h","Vers 17 h","Vers 18 h","Demain"],"answer":7,"why":"Out of range on purpose."}],
  "keyLines":[{"text":"Des autobus remplacent le métro.","gloss":"Buses replace the metro."},
              {"text":"Le métro est fermé toute la fin de semaine.","gloss":"Not in the transcript."}]},
 {"kind":"cafe","title":"Empty","situation":"x","speaker":"y","voice":"male","transcript":"  ","questions":[],"keyLines":[]}
]}
"""

@Suite("Listening pack: manifest and review")
struct ListeningPackManifestTests {
  @Test func draftDecodesEvenInsideACodeFence() throws {
    let draft = try SceneDraft.decode("```json\n" + sampleDraftJSON + "\n```")
    #expect(draft.scenes.count == 2)
    #expect(draft.title == "Getting around the city")
  }

  @Test func codeDropsMisquotedLinesBadQuestionsAndEmptyScenes() throws {
    let (scenes, voices, checks) = PackValidator.clean(try SceneDraft.decode(sampleDraftJSON))
    #expect(scenes.count == 1)
    #expect(voices == ["female"])
    #expect(scenes[0].id == "s1")
    #expect(scenes[0].keyLines.map(\.text) == ["Des autobus remplacent le métro."])
    #expect(scenes[0].questions.count == 1)
    #expect(checks.keyLinesDropped == 1)
    #expect(checks.questionsDropped == 1)
    #expect(checks.scenesDropped == 1)
  }

  @Test func keyLineMatchIgnoresPunctuationAndApostropheStyle() {
    #expect(PackValidator.normalize("S’il vous plaît,") == PackValidator.normalize("s'il vous plaît"))
  }

  @Test func manifestRoundTripsAndListsNewestFirst() throws {
    let store = PackStore(root: FileManager.default.temporaryDirectory.appendingPathComponent("packs-\(UUID().uuidString)"))
    defer { try? FileManager.default.removeItem(at: store.root) }
    let older = makePack(id: "week-a", created: Date(timeIntervalSince1970: 1_000))
    let newer = makePack(id: "week-b", created: Date(timeIntervalSince1970: 2_000))
    try store.writeManifest(older)
    try store.writeManifest(newer)
    let listed = store.list()
    #expect(listed.map(\.id) == ["week-b", "week-a"])
    #expect(listed[0] == newer)
    #expect(try store.load(id: "week-a").writer.usedFallback == true)
  }

  @Test func brokenManifestIsSkippedNotFatal() throws {
    let store = PackStore(root: FileManager.default.temporaryDirectory.appendingPathComponent("packs-\(UUID().uuidString)"))
    defer { try? FileManager.default.removeItem(at: store.root) }
    try store.writeManifest(makePack(id: "good", created: Date()))
    let bad = store.folder(for: "bad")
    try FileManager.default.createDirectory(at: bad, withIntermediateDirectories: true)
    try Data("{not json".utf8).write(to: bad.appendingPathComponent(PackStore.manifestName))
    #expect(store.list().map(\.id) == ["good"])
  }

  @Test func sentencesSplitTheTranscript() {
    let scene = makePack(id: "x", created: Date()).scenes[0]
    #expect(scene.sentences.count == 2)
  }

  @Test func wavHeaderWrapsRawPCM() {
    let pcm = Data(repeating: 0, count: 480)
    let wav = AudioFiles.wavData(from: pcm, mimeType: "audio/L16;codec=pcm;rate=24000")
    #expect(wav.count == 44 + 480)
    #expect(wav.prefix(4) == Data("RIFF".utf8))
    // Already a WAV: unchanged.
    #expect(AudioFiles.wavData(from: wav, mimeType: "audio/wav") == wav)
  }
}

func makePack(id: String, created: Date, audioFile: String? = nil) -> ListeningPack {
  ListeningPack(
    format: ListeningPack.currentFormat,
    id: id,
    title: "Test pack",
    createdAt: created,
    writer: WriterProvenance(model: "gemini-3.5-flash-lite", requestedModel: "gemini-4-hydrogen", servedVersion: nil,
                             attempts: [ModelAttempt(model: "gemini-4-hydrogen", outcome: "http 503", milliseconds: 10)]),
    voice: VoiceProvenance(model: "gemini-3.8-flash-tts", requestedLanguageCode: "fr-CA", languageCode: "fr-CA", calls: 1, failures: 0, totalMilliseconds: 100),
    checks: PackChecks(),
    scenes: [ListeningScene(
      id: "s1", kind: "metro", title: "T", situation: "S", speaker: "Announcer",
      transcript: "Le service est interrompu. Il reprend à dix-huit heures.",
      questions: [ComprehensionQuestion(prompt: "Quand ?", choices: ["16 h", "17 h", "18 h", "19 h"], answer: 2, why: "dix-huit heures")],
      keyLines: [KeyLine(text: "Il reprend à dix-huit heures.", gloss: "It resumes at 6 pm.")],
      audio: audioFile.map { SceneAudio(file: $0, voiceName: "Kore", languageCode: "fr-CA", seconds: 1, bytes: 10, sourceBytes: 100, milliseconds: 5) }
    )]
  )
}

@Suite("Listening pack: cloud fallback")
struct ListeningFallbackTests {
  let ladder = ModelLadder(primary: "gemini-4-hydrogen", fallbacks: ["gemini-3.5-flash-lite"], primaryRetries: 1, backoff: .seconds(4))

  @Test func classifiesServerErrors() {
    #expect(CloudFailure.classify(backendError(503, "This model is currently experiencing high demand")) == .transient("http 503"))
    #expect(CloudFailure.classify(backendError(500)) == .transient("http 500"))
    #expect(CloudFailure.classify(backendError(429)) == .modelUnavailable("http 429"))
    #expect(CloudFailure.classify(backendError(400)) == .modelUnavailable("http 400"))
    #expect(CloudFailure.classify(backendError(403)) == .fatal("http 403"))
    #expect(CloudFailure.classify(URLError(.timedOut)) == .transient("timeout"))
    #expect(CloudFailure.classify(URLError(.notConnectedToInternet)) == .offline)
    #expect(CloudFailure.classify(SceneDraft.DecodeError.badJSON("x")) == .modelUnavailable("bad json"))
  }

  @Test func a503IsRetriedOnceOnTheSameModel() async throws {
    let script = Script<String>([.failure(backendError(503, "high demand")), .success("pack")])
    let r = try await ModelLadderRunner.run(ladder, clock: NoSleep()) { try await script.next($0) }
    #expect(r.value == "pack")
    #expect(r.model == "gemini-4-hydrogen")
    #expect(await script.calls == ["gemini-4-hydrogen", "gemini-4-hydrogen"])
    #expect(r.attempts.map(\.outcome) == ["http 503", "ok"])
  }

  @Test func twoServerErrorsFallBackToFlashLite() async throws {
    let script = Script<String>([.failure(backendError(500)), .failure(backendError(503)), .success("pack")])
    let r = try await ModelLadderRunner.run(ladder, clock: NoSleep()) { try await script.next($0) }
    #expect(r.model == "gemini-3.5-flash-lite")
    #expect(await script.calls == ["gemini-4-hydrogen", "gemini-4-hydrogen", "gemini-3.5-flash-lite"])
    #expect(r.attempts.count == ladder.maxCalls)
    let writer = WriterProvenance(model: r.model, requestedModel: ladder.primary, servedVersion: nil, attempts: r.attempts)
    #expect(writer.usedFallback)
  }

  @Test func timeoutCountsAsTransient() async throws {
    let script = Script<String>([.failure(URLError(.timedOut)), .failure(URLError(.timedOut)), .success("pack")])
    let r = try await ModelLadderRunner.run(ladder, clock: NoSleep()) { try await script.next($0) }
    #expect(r.model == "gemini-3.5-flash-lite")
  }

  @Test func quotaSkipsTheRetryAndGoesStraightToTheFallback() async throws {
    let script = Script<String>([.failure(backendError(429)), .success("pack")])
    let r = try await ModelLadderRunner.run(ladder, clock: NoSleep()) { try await script.next($0) }
    #expect(r.model == "gemini-3.5-flash-lite")
    #expect(await script.calls == ["gemini-4-hydrogen", "gemini-3.5-flash-lite"])
  }

  @Test func appCheckRejectionStopsWithoutBurningCalls() async {
    let script = Script<String>([.failure(backendError(403)), .success("pack")])
    await #expect(throws: LadderError.self) {
      _ = try await ModelLadderRunner.run(ladder, clock: NoSleep()) { try await script.next($0) }
    }
    #expect(await script.calls.count == 1)
  }

  @Test func offlineStopsImmediately() async {
    let script = Script<String>([.failure(URLError(.notConnectedToInternet))])
    do {
      _ = try await ModelLadderRunner.run(ladder, clock: NoSleep()) { try await script.next($0) }
      Issue.record("expected an error")
    } catch let e as LadderError {
      #expect(e.failure == .offline)
    } catch {
      Issue.record("unexpected \(error)")
    }
  }

  @Test func theLadderErrorFitsEveryJobItRuns() {
    // Packs, challenge reviews and weekly plans share the ladder, so its text names no one job.
    let attempts = [ModelAttempt(model: "gemini-3.5-flash-lite", outcome: "http 503", milliseconds: 10)]
    for failure in [CloudFailure.offline, .transient("http 503"), .modelUnavailable("http 429"), .fatal("http 403")] {
      let text = LadderError(failure: failure, attempts: attempts, underlying: "").description
      #expect(!text.contains("write a pack"))
      #expect(!text.contains("Making a pack"))
    }
    #expect(LadderError(failure: .transient("http 503"), attempts: attempts, underlying: "").description.contains("gemini-3.5-flash-lite: http 503"))
  }

  @Test func neverMoreThanThreeWriterCalls() async {
    let script = Script<String>(Array(repeating: .failure(backendError(503)), count: 10))
    _ = try? await ModelLadderRunner.run(ladder, clock: NoSleep()) { try await script.next($0) }
    #expect(await script.calls.count == 3)
  }
}

/// Fakes for the whole builder: no network, real files.
struct FakeWriter: SceneWriting {
  let script: Script<String>
  func write(model: String, prompt: String) async throws -> (text: String, servedVersion: String?) {
    (try await script.next(model), model + "-served")
  }
}

struct FakeSpeech: SpeechMaking {
  let script: Script<Data>
  /// Records the speech model each call asked for, when set.
  var models: ModelLog? = nil
  func speak(_ text: String, model: String, voiceName: String, languageCode: String) async throws -> (data: Data, mimeType: String) {
    await models?.add(model)
    return (try await script.next(languageCode), "audio/wav")
  }
}

/// The models a fake was asked for, in order.
actor ModelLog {
  private(set) var all: [String] = []
  func add(_ model: String) { all.append(model) }
}

/// A short real WAV (a quiet tone) so compression runs for real.
func toneWAV(seconds: Double = 0.5) -> Data {
  let rate = 24000
  var pcm = Data()
  for i in 0 ..< Int(Double(rate) * seconds) {
    let v = Int16(sin(Double(i) * 2 * .pi * 440 / Double(rate)) * 3000)
    withUnsafeBytes(of: v.littleEndian) { pcm.append(contentsOf: $0) }
  }
  return AudioFiles.wavHeader(pcmBytes: pcm.count, sampleRate: rate) + pcm
}

@Suite("Listening pack: build and offline load")
struct ListeningBuildTests {
  func tempStore() -> PackStore {
    PackStore(root: FileManager.default.temporaryDirectory.appendingPathComponent("packs-\(UUID().uuidString)/ListeningPacks"))
  }

  @Test func buildsAfterHydrogenOverloadAndLabelsTheFallback() async throws {
    let store = tempStore()
    defer { try? FileManager.default.removeItem(at: store.root.deletingLastPathComponent()) }
    let writer = Script<String>([.failure(backendError(503, "high demand")), .failure(backendError(500)), .success(sampleDraftJSON)])
    let speech = Script<Data>([.success(toneWAV(seconds: 4))])
    var b = PackBuilder(writer: FakeWriter(script: writer), speech: FakeSpeech(script: speech), store: store, clock: NoSleep())
    b.sceneCount = 2
    let pack = try await b.build()
    #expect(pack.writer.model == "gemini-3.5-flash-lite")
    #expect(pack.writer.usedFallback)
    #expect(pack.writer.attempts.map(\.outcome) == ["http 503", "http 500", "ok"])
    #expect(pack.voice.languageCode == "fr-CA")
    #expect(pack.scenes.count == 1)
    let audio = try #require(pack.scenes[0].audio)
    #expect(audio.seconds > 3.9)
    #expect(audio.bytes < audio.sourceBytes)
    #expect(store.audioURL(for: pack.scenes[0], in: pack) != nil)
  }

  @Test func rejectedFrCAFallsBackToFrFRAndSaysSo() async throws {
    let store = tempStore()
    defer { try? FileManager.default.removeItem(at: store.root.deletingLastPathComponent()) }
    let writer = Script<String>([.success(sampleDraftJSON)])
    let speech = Script<Data>([.failure(backendError(400, "Unsupported language code fr-CA")), .success(toneWAV())])
    let b = PackBuilder(writer: FakeWriter(script: writer), speech: FakeSpeech(script: speech), store: store, clock: NoSleep())
    let pack = try await b.build()
    #expect(pack.writer.usedFallback == false)
    #expect(await speech.calls == ["fr-CA", "fr-FR"])
    #expect(pack.voice.languageCode == "fr-FR")
    #expect(pack.voice.usedLocaleFallback)
    #expect(pack.scenes[0].audio?.languageCode == "fr-FR")
  }

  @Test func everySceneIsVoicedByTheModelTheManifestNames() async throws {
    let store = tempStore()
    defer { try? FileManager.default.removeItem(at: store.root.deletingLastPathComponent()) }
    let writer = Script<String>([.success(sampleDraftJSON)])
    // fr-CA rejected, then fr-FR: two speech calls in one build.
    let speech = Script<Data>([.failure(backendError(400, "Unsupported language code fr-CA")), .success(toneWAV())])
    let models = ModelLog()
    var b = PackBuilder(writer: FakeWriter(script: writer), speech: FakeSpeech(script: speech, models: models), store: store, clock: NoSleep())
    // The model is read once, when the builder is made: the configured one, unless set.
    #expect(b.speechModelName == CloudModelConfig.ttsModel)
    b.speechModelName = "gemini-3.9-flash-tts"
    let pack = try await b.build()
    #expect(await models.all == ["gemini-3.9-flash-tts", "gemini-3.9-flash-tts"])
    #expect(pack.voice.model == "gemini-3.9-flash-tts")
    #expect(try store.load(id: pack.id).voice.model == "gemini-3.9-flash-tts")
    // The speech call asks for the model it is given, never Remote Config again.
    let cloud = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Carnet/Listening/PackCloud.swift"), encoding: .utf8)
    #expect(!cloud.contains("Self.model"))
  }

  @Test func speechFailureKeepsTheSceneAsTranscriptOnly() async throws {
    let store = tempStore()
    defer { try? FileManager.default.removeItem(at: store.root.deletingLastPathComponent()) }
    let writer = Script<String>([.success(sampleDraftJSON)])
    let speech = Script<Data>([.failure(backendError(503)), .failure(backendError(503))])
    let b = PackBuilder(writer: FakeWriter(script: writer), speech: FakeSpeech(script: speech), store: store, clock: NoSleep())
    let pack = try await b.build()
    #expect(pack.scenes[0].audio == nil)
    #expect(pack.voice.failures == 1)
    #expect(pack.voice.calls == 2)
    #expect(try store.load(id: pack.id) == pack)
  }

  @Test func savedPackLoadsAndPlaysFromDiskWithNoCloud() async throws {
    let store = tempStore()
    defer { try? FileManager.default.removeItem(at: store.root.deletingLastPathComponent()) }
    let writer = Script<String>([.success(sampleDraftJSON)])
    let speech = Script<Data>([.success(toneWAV())])
    let built = try await PackBuilder(writer: FakeWriter(script: writer), speech: FakeSpeech(script: speech), store: store, clock: NoSleep()).build()
    // A fresh store over the same folder, with no writer or speech at all: everything comes from disk.
    let offline = PackStore(root: store.root)
    let loaded = try #require(offline.list().first)
    #expect(loaded == built)
    let url = try #require(offline.audioURL(for: loaded.scenes[0], in: loaded))
    #expect(AudioFiles.duration(of: url) ?? 0 > 0.4)
  }

  @Test func seedFolderInstallsOnceAndLoadsOffline() throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("seed-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: base) }
    let bundleSeed = PackStore(root: base.appendingPathComponent("bundle/ListeningSeed"))
    let pack = makePack(id: "week-seed", created: Date(), audioFile: "s1.m4a")
    try bundleSeed.writeManifest(pack)
    try toneWAV().write(to: bundleSeed.folder(for: pack.id).appendingPathComponent("s1.m4a"))
    let store = PackStore(root: base.appendingPathComponent("support/ListeningPacks"))
    #expect(store.installSeeds(from: bundleSeed.root) == ["week-seed"])
    #expect(store.installSeeds(from: bundleSeed.root) == [])
    let loaded = try #require(store.list().first)
    #expect(loaded.id == "week-seed")
    #expect(store.audioURL(for: loaded.scenes[0], in: loaded) != nil)
  }

  /// The pack shipped in the app decodes, and every scene it says has audio has its file.
  @Test func bundledSeedPackIsComplete() throws {
    guard let root = PackStore.bundledSeedRoot else { return }
    let seed = PackStore(root: root)
    let packs = seed.list()
    #expect(!packs.isEmpty)
    for pack in packs {
      for scene in pack.scenes where scene.audio != nil {
        #expect(seed.audioURL(for: scene, in: pack) != nil, "missing audio for \(pack.id)/\(scene.id)")
      }
      for scene in pack.scenes {
        for line in scene.keyLines {
          #expect(PackValidator.normalize(scene.transcript).contains(PackValidator.normalize(line.text)))
        }
        for q in scene.questions { #expect(q.choices.indices.contains(q.answer)) }
      }
    }
  }
}

@Suite("Listening: line explanations are checked")
struct LineExplanationCheckTests {
  @Test func wrongGenderFactAboutAWordInTheLineIsCorrected() {
    let e = LineExplanation(
      meaning: "The problem is fixed.",
      points: [LinePoint(phrase: "le problème", note: "problème is feminine here.")],
      facts: [GrammarFact(kind: "gender", word: "problème", value: "féminin", tense: "", person: 0)]
    )
    let (checked, report) = LineExplainer.check(e, line: "Le problème est réglé.")
    #expect(checked.facts[0].value == "masculin")
    #expect(checked.points[0].note.contains("masculine"))
    #expect(report.chip == .correctedByDictionary)
  }

  @Test func anInfinitiveIsNotCorrectedToAConjugatedForm() {
    // Seen on the Simulator: the on-device model filed "pour manger" as a present-tense form.
    let e = LineExplanation(
      meaning: "Do you want that for here or to go?",
      points: [],
      facts: [GrammarFact(kind: "form", word: "manger", value: "manger", tense: "present", person: 2)]
    )
    let (checked, report) = LineExplainer.check(e, line: "Vous voulez-tu ça pour manger ici ou pour emporter?")
    #expect(checked.facts.isEmpty)
    #expect(report.corrected == 0)
  }

  @Test func pronounsAreNotRuledOnAsNouns() {
    // Seen on the Simulator: "moi: féminin" was corrected as the noun "le moi".
    let e = LineExplanation(meaning: "m", points: [], facts: [
      GrammarFact(kind: "gender", word: "moi", value: "féminin", tense: "", person: 0),
      GrammarFact(kind: "auxiliary", word: "qui", value: "avoir", tense: "", person: 0),
    ])
    let (checked, report) = LineExplainer.check(e, line: "Rappelle-moi, c'est moi qui appelle.")
    #expect(checked.facts.isEmpty)
    #expect(report.records.isEmpty)
  }

  @Test func heardFormsAreCheckedAsTheirInfinitive() {
    #expect(HeardFacts.dropInvertedSubject("voulez-tu") == "voulez")
    let e = LineExplanation(meaning: "m", points: [], facts: [
      GrammarFact(kind: "auxiliary", word: "arrivez", value: "avoir", tense: "", person: 0),
      GrammarFact(kind: "auxiliary", word: "voulez-tu", value: "avoir", tense: "", person: 0),
    ])
    let (checked, report) = LineExplainer.check(e, line: "Vous voulez-tu arriver? Arrivez tôt.")
    #expect(checked.facts.map(\.word) == ["arriver", "vouloir"])
    #expect(checked.facts[0].value == "être")
    #expect(report.corrected == 1)
    #expect(report.confirmed == 1)
  }

  @Test func rightAuxiliaryIsConfirmed() {
    let e = LineExplanation(
      meaning: "The technician will come.",
      points: [],
      facts: [GrammarFact(kind: "auxiliary", word: "venir", value: "être", tense: "", person: 0)]
    )
    let (_, report) = LineExplainer.check(e, line: "Le technicien est venu hier.")
    #expect(report.chip == .checked)
  }
}

/// "Explain this line" follows the Why? rule: the model's prose is never shown as the answer on its own.
@Suite("Listening: what the explain sheet shows")
struct LineExplainPresentationTests {
  let line = "La navette est arrivée au terminus."
  let gloss = "The shuttle has reached the last stop."

  private func present(_ e: LineExplanation, gloss: String? = nil) -> LineExplainPresentation {
    let (checked, report) = LineExplainer.check(e, line: line)
    return LineExplainPresentation(line: line, gloss: gloss, explanation: checked, report: report)
  }

  private func fact(_ kind: String, _ word: String, _ value: String, tense: String = "", person: Int = 0) -> GrammarFact {
    GrammarFact(kind: kind, word: word, value: value, tense: tense, person: person)
  }

  @Test func withNothingCheckedTheLessonMeaningLeadsAndTheModelTextIsUnchecked() {
    // A wrong claim in prose that no dictionary rule can reach.
    let p = present(LineExplanation(meaning: "'est' is a preposition here.", points: [LinePoint(phrase: "est", note: "Not a verb.")], facts: []), gloss: gloss)
    #expect(p.facts.isEmpty)
    #expect(p.modelTextIsUnchecked)
    #expect(p.gloss == gloss)
    #expect(p.chip == .unchecked)
    #expect(p.meaning == "'est' is a preposition here.")
  }

  @Test func checkedFactsComeFirstAndTheModelTextStaysVisible() {
    let p = present(LineExplanation(meaning: "The shuttle got to the end of the line.", points: [], facts: [fact("gender", "navette", "féminin")]), gloss: gloss)
    #expect(p.facts == [.init(text: "navette is feminine", status: .checked)])
    #expect(!p.modelTextIsUnchecked)
    #expect(p.chip == .checked)
  }

  @Test func aCorrectedAuxiliaryIsShownAsTheDictionarysValue() {
    let p = present(LineExplanation(meaning: "m", points: [], facts: [fact("auxiliary", "arriver", "avoir")]))
    #expect(p.facts == [.init(text: "arriver takes être in the passé composé", status: .corrected(modelSaid: "avoir"))])
    #expect(p.overruled)
    #expect(p.chip == .correctedByDictionary)
  }

  @Test func leavesOutFactsAboutWordsNotInTheLineAndFormsTheLineDoesNotSay() {
    let p = present(LineExplanation(meaning: "m", points: [], facts: [
      fact("gender", "guichet", "masculin"),
      fact("form", "arriver", "arrive", tense: "present", person: 3),
      fact("gender", "zzzz", "féminin"),
    ]))
    #expect(p.facts.isEmpty)
    #expect(p.hidden == 3)
    #expect(p.modelTextIsUnchecked)
  }

  @Test func aBlankGlossIsNoGloss() {
    let p = present(LineExplanation(meaning: "m", points: [], facts: []), gloss: "  ")
    #expect(p.gloss == nil)
  }

  /// A failed explanation reads like the other screens: plain words, never the raw error.
  @Test func aFailedExplanationIsShownInPlainWords() {
    enum Stand: Error { case decodingFailure(String), guardrailViolation(String), weird(code: Int) }
    let raw = Stand.weird(code: 42)
    let generic = LineExplainSheet.plainError(raw)
    #expect(!generic.contains("weird") && !generic.contains("42"), "\(generic)")
    #expect(generic == "Something went wrong while explaining this line. Close this and try again. The transcript and the English meanings still work.")
    let partial = LineExplainSheet.plainError(Stand.decodingFailure("{\"meaning\": \"I"))
    #expect(partial.hasPrefix("The on-device model's explanation came back incomplete."))
    #expect(!partial.contains("{") && !partial.contains("twice"))
    #expect(LineExplainSheet.plainError(Stand.guardrailViolation("x")).hasPrefix("Apple's on-device model declined to explain this line."))
    for text in [generic, partial] { #expect(!text.contains("·") && !text.contains(":")) }
  }
}
